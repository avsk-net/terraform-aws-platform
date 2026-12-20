#!/usr/bin/env python3
"""Ask LocalStack (not Terraform) what actually exists after `make apply-local`, and assert it matches the design.

Terraform saying "apply complete" proves it sent the requests; this proves the resulting resources have the properties the
modules promise: tiers, isolation, tags, trust policies, state bucket settings."""
import json
import sys

import boto3

REGION = "eu-west-1"
failures = 0


def check(desc, ok, detail=""):
    global failures
    print(f"  {'PASS' if ok else 'FAIL'}  {desc}{(' (' + str(detail) + ')') if detail and not ok else ''}")
    if not ok:
        failures += 1


def main():
    ec2 = boto3.client("ec2", region_name=REGION)
    iam = boto3.client("iam", region_name=REGION)
    s3 = boto3.client("s3", region_name=REGION)

    vpcs = ec2.describe_vpcs(Filters=[{"Name": "tag:Name", "Values": ["platform-dev"]}])["Vpcs"]
    check("exactly one VPC named platform-dev", len(vpcs) == 1)
    vpc = vpcs[0]
    vid = vpc["VpcId"]
    check("VPC CIDR is 10.10.0.0/16", vpc["CidrBlock"] == "10.10.0.0/16", vpc["CidrBlock"])
    tags = {t["Key"]: t["Value"] for t in vpc.get("Tags", [])}
    for key in ("Environment", "Owner", "CostCenter", "ManagedBy", "Repository"):
        check(f"VPC carries the mandatory tag {key}", bool(tags.get(key)), tags)

    subnets = ec2.describe_subnets(Filters=[{"Name": "vpc-id", "Values": [vid]}])["Subnets"]
    by_tier = {}
    for s in subnets:
        t = {x["Key"]: x["Value"] for x in s.get("Tags", [])}.get("Tier")
        by_tier.setdefault(t, []).append(s)
    check("two subnets in each of the three tiers", {k: len(v) for k, v in by_tier.items()} == {"public": 2, "app": 2, "db": 2},
          {k: len(v) for k, v in by_tier.items()})
    check("no subnet assigns public IPs on launch", not any(s["MapPublicIpOnLaunch"] for s in subnets))
    check("subnets use two different availability zones per tier",
          all(len({s["AvailabilityZone"] for s in v}) == 2 for v in by_tier.values()))
    cidrs = [s["CidrBlock"] for s in subnets]
    check("subnet CIDRs are all different", len(cidrs) == len(set(cidrs)))

    nats = ec2.describe_nat_gateways(Filter=[{"Name": "vpc-id", "Values": [vid]}])["NatGateways"]
    check("dev has exactly one NAT gateway", len([n for n in nats if n["State"] != "deleted"]) == 1, len(nats))

    def default_routes(subnet):
        rts = ec2.describe_route_tables(Filters=[{"Name": "association.subnet-id", "Values": [subnet["SubnetId"]]}])["RouteTables"]
        return [r for rt in rts for r in rt["Routes"] if r.get("DestinationCidrBlock") == "0.0.0.0/0"]

    check("public subnets route 0.0.0.0/0 to the internet gateway",
          all(any(r.get("GatewayId", "").startswith("igw-") for r in default_routes(s)) for s in by_tier["public"]))
    check("app subnets route 0.0.0.0/0 to a NAT gateway",
          all(any(r.get("NatGatewayId") for r in default_routes(s)) for s in by_tier["app"]))
    check("db subnets have NO route to 0.0.0.0/0 at all", all(default_routes(s) == [] for s in by_tier["db"]),
          [default_routes(s) for s in by_tier["db"]])

    default_sg = ec2.describe_security_groups(Filters=[{"Name": "vpc-id", "Values": [vid]}, {"Name": "group-name", "Values": ["default"]}])["SecurityGroups"][0]
    check("the default security group has no rules", not default_sg["IpPermissions"] and not default_sg["IpPermissionsEgress"])

    flows = ec2.describe_flow_logs(Filters=[{"Name": "resource-id", "Values": [vid]}])["FlowLogs"]
    check("flow logs record ALL traffic", len(flows) == 1 and flows[0]["TrafficType"] == "ALL")

    plan_role = iam.get_role(RoleName="platform-dev-ci-plan")["Role"]
    apply_role = iam.get_role(RoleName="platform-dev-ci-apply")["Role"]
    ptrust = plan_role["AssumeRolePolicyDocument"]["Statement"][0]["Condition"]
    atrust = apply_role["AssumeRolePolicyDocument"]["Statement"][0]["Condition"]
    check("plan role is bound to pull requests of this repository",
          ptrust["StringLike"]["token.actions.githubusercontent.com:sub"] == "repo:avsk-net/terraform-aws-platform:pull_request")
    check("apply role is bound to the dev GitHub environment only",
          atrust["StringEquals"]["token.actions.githubusercontent.com:sub"] == ["repo:avsk-net/terraform-aws-platform:environment:dev"])
    check("both roles pin the audience to sts.amazonaws.com",
          ptrust["StringEquals"]["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
          and atrust["StringEquals"]["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com")
    check("role sessions are limited to one hour", plan_role["MaxSessionDuration"] == 3600 and apply_role["MaxSessionDuration"] == 3600)
    check("no IAM users exist, so there are no long-lived access keys to leak", iam.list_users()["Users"] == [])

    state = "platform-tfstate-local"
    check("state bucket versioning is enabled", s3.get_bucket_versioning(Bucket=state).get("Status") == "Enabled")
    pab = s3.get_public_access_block(Bucket=state)["PublicAccessBlockConfiguration"]
    check("state bucket blocks all public access", all(pab.values()))
    objs = [o["Key"] for o in s3.list_objects_v2(Bucket=state).get("Contents", [])]
    check("dev state is stored in the bucket", "dev/terraform.tfstate" in objs, objs)
    check("no stale lock file is left behind", not any(k.endswith(".tflock") for k in objs), objs)

    print(f"{failures} failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
