#!/usr/bin/env bash
# The failure scenarios, each asserting its outcome (non-zero exit if reality differs from what the runbook says).
# Needs `make apply-local` first.   Usage: drills.sh state-lock|forcenew|drift|moved|all
set -uo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
set +e  # lib.sh turns -e on; drills and drift capture non-zero exit codes on purpose
FAILS=0
VARS=(-var-file=localstack.tfvars)

state_lock() {
  echo "DRILL state-lock: a CI job crashed and left the state lock behind"
  backend_init dev
  local id; id="$(cat /proc/sys/kernel/random/uuid)"
  "${PY}" - "${id}" <<'PYEOF'
import boto3, json, sys, datetime
lock = {"ID": sys.argv[1], "Operation": "OperationTypeApply", "Info": "", "Who": "runner@ci-job-4711",
        "Version": "1.17.3", "Created": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
        "Path": "platform-tfstate-local/dev/terraform.tfstate"}
boto3.client("s3", region_name="eu-west-1").put_object(Bucket="platform-tfstate-local", Key="dev/terraform.tfstate.tflock",
                                                       Body=json.dumps(lock).encode())
PYEOF
  local out rc; out="$(tf dev plan -input=false -lock-timeout=5s "${VARS[@]}" 2>&1)"; rc=$?
  expect "plan is blocked (rc=${rc})" test "${rc}" -ne 0
  expect "the error says the state is locked" has "Error acquiring the state lock" "${out}"
  expect "the error names the lock ID" has "${id}" "${out}"
  expect "the error names who holds the lock" has "runner@ci-job-4711" "${out}"
  expect "force-unlock with the ID releases it" tf dev force-unlock -force "${id}"
  expect "plan works again and shows no changes" tf dev plan -input=false -lock-timeout=5s -detailed-exitcode "${VARS[@]}"
  expect "no lock object remains in the bucket" not "${PY}" -c '
import boto3,sys
keys=[o["Key"] for o in boto3.client("s3",region_name="eu-west-1").list_objects_v2(Bucket="platform-tfstate-local").get("Contents",[])]
sys.exit(0 if any(k.endswith(".tflock") for k in keys) else 1)'
}

forcenew() {
  echo "DRILL forcenew: a one-word change forces REPLACEMENT of a stateful resource (the lab's stand-in for an RDS identifier change)"
  backend_init dev
  local plan="${ROOT}/.lab/forcenew.tfplan" json="${ROOT}/.lab/forcenew.json"
  mkdir -p "${ROOT}/.lab"
  local out; out="$(tf dev plan -input=false "${VARS[@]}" -var artifacts_bucket_suffix=artifacts-v2 -out="${plan}" 2>&1)"
  expect "terraform itself says the bucket must be replaced" has "must be replaced" "${out}"
  tf dev show -json "${plan}" > "${json}"
  local g rc; g="$("${PY}" "${ROOT}/scripts/check_plan.py" "${json}" 2>&1)"; rc=$?
  expect "the plan guard refuses it (rc=${rc})" test "${rc}" -eq 1
  expect "it names the resource" has "aws_s3_bucket.artifacts" "${g}"
  expect "it names the attribute that forces replacement" has "forced by: bucket" "${g}"
  expect "an explicit --allow of that exact address lets it pass" "${PY}" "${ROOT}/scripts/check_plan.py" "${json}" --allow aws_s3_bucket.artifacts
  expect "the live bucket was NOT touched by planning" "${PY}" -c '
import boto3; boto3.client("s3",region_name="eu-west-1").head_bucket(Bucket="platform-dev-artifacts")'
  rm -f "${plan}" "${json}"
}

drift() {
  echo "DRILL drift: someone edits infrastructure by hand (a classic console change)"
  backend_init dev
  expect "starting point: no drift" "${ROOT}/scripts/drift.sh" dev "${VARS[@]}"
  "${PY}" - <<'PYEOF'
import boto3
ec2 = boto3.client("ec2", region_name="eu-west-1")
vpc = ec2.describe_vpcs(Filters=[{"Name": "tag:Name", "Values": ["platform-dev"]}])["Vpcs"][0]["VpcId"]
sg = ec2.describe_security_groups(Filters=[{"Name": "vpc-id", "Values": [vpc]}, {"Name": "group-name", "Values": ["default"]}])["SecurityGroups"][0]["GroupId"]
ec2.authorize_security_group_ingress(GroupId=sg, IpPermissions=[{"IpProtocol": "tcp", "FromPort": 22, "ToPort": 22, "IpRanges": [{"CidrIp": "0.0.0.0/0"}]}])
ec2.create_tags(Resources=[vpc], Tags=[{"Key": "Owner", "Value": "someone-else"}])
PYEOF
  local out rc; out="$("${ROOT}/scripts/drift.sh" dev "${VARS[@]}" 2>&1)"; rc=$?
  expect "drift detection exits 2 (rc=${rc})" test "${rc}" -eq 2
  expect "it names the default security group that was opened" has "aws_default_security_group" "${out}"
  expect "it names the VPC whose tag was changed" has "module.vpc.aws_vpc.this" "${out}"
  tf dev apply -auto-approve -input=false "${VARS[@]}" >/dev/null 2>&1
  expect "apply reverts the console edit: no drift again" "${ROOT}/scripts/drift.sh" dev "${VARS[@]}"
  expect "the port 22 rule is gone from the default security group" "${PY}" -c '
import boto3,sys
ec2=boto3.client("ec2",region_name="eu-west-1")
vpc=ec2.describe_vpcs(Filters=[{"Name":"tag:Name","Values":["platform-dev"]}])["Vpcs"][0]["VpcId"]
sg=ec2.describe_security_groups(Filters=[{"Name":"vpc-id","Values":[vpc]},{"Name":"group-name","Values":["default"]}])["SecurityGroups"][0]
sys.exit(1 if sg["IpPermissions"] else 0)'
}

moved() {
  echo "DRILL moved: refactor resources into a module without destroying them"
  local dir; dir="$(mktemp -d)"; local bucket="moved-demo-$RANDOM$RANDOM"
  mkdir -p "${dir}/storage"; cp "${ROOT}/tests/moved/storage/main.tf" "${dir}/storage/"
  cp "${ROOT}/tests/moved/v1.tf" "${dir}/main.tf"
  ( cd "${dir}" && terraform init -input=false >/dev/null && terraform apply -auto-approve -input=false -var "bucket_name=${bucket}" >/dev/null )
  expect "version 1 created the bucket" "${PY}" -c "import boto3;boto3.client('s3',region_name='eu-west-1').head_bucket(Bucket='${bucket}')"
  cp "${ROOT}/tests/moved/v2_no_moved.tf" "${dir}/main.tf"
  local bad; bad="$(cd "${dir}" && terraform init -input=false >/dev/null && terraform plan -input=false -var "bucket_name=${bucket}" 2>&1)"
  expect "WITHOUT moved blocks the refactor plans to destroy the bucket" has "2 to destroy" "${bad}"
  cp "${ROOT}/tests/moved/v2_moved.tf" "${dir}/main.tf"
  local good; good="$(cd "${dir}" && terraform plan -input=false -var "bucket_name=${bucket}" 2>&1)"
  expect "WITH moved blocks it plans 0 to add, 0 to change, 0 to destroy" has "0 to add, 0 to change, 0 to destroy" "${good}"
  expect "and says the resources only moved" has "has moved to module.storage" "${good}"
  ( cd "${dir}" && terraform apply -auto-approve -input=false -var "bucket_name=${bucket}" >/dev/null 2>&1 )
  expect "the bucket survived the refactor" "${PY}" -c "import boto3;boto3.client('s3',region_name='eu-west-1').head_bucket(Bucket='${bucket}')"
  ( cd "${dir}" && terraform destroy -auto-approve -input=false -var "bucket_name=${bucket}" >/dev/null 2>&1 )
  rm -rf "${dir}"
}

case "${1:-}" in
  state-lock) state_lock ;; forcenew) forcenew ;; drift) drift ;; moved) moved ;;
  all) state_lock; forcenew; drift; moved ;;
  *) echo "usage: $0 state-lock|forcenew|drift|moved|all" >&2; exit 2 ;;
esac
if [[ ${FAILS} -ne 0 ]]; then echo "DRILL FAILED: ${FAILS} expectation(s) not met"; exit 1; fi
echo "drill ok"
