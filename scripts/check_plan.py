#!/usr/bin/env python3
"""Policy checks on a Terraform plan in JSON form (`terraform show -json tfplan`).

  tags     every taggable resource carries the mandatory tags (the tagging policy), checked on tags_all
  guard    no stateful resource is deleted or REPLACED (ForceNew) unless the address is explicitly allowed
  network  nothing routes the database tier to the internet
  ingress  nothing is opened to 0.0.0.0/0 except ports 80 and 443

Usage: check_plan.py plan.json [--allow ADDRESS]...     Exit 1 on any violation, with the reason and the way out.
"""
import json
import sys

MANDATORY_TAGS = ("Environment", "Owner", "CostCenter", "ManagedBy")
# Losing any of these loses data or identity that cannot be rebuilt from code. Replacement = delete + create.
STATEFUL = {
    "aws_db_instance": "a replaced database is a NEW EMPTY database (the old one is deleted, final snapshot or not)",
    "aws_s3_bucket": "a replaced bucket is deleted with its objects (or the delete fails if it is not empty)",
    "aws_ecr_repository": "a replaced repository loses every image",
    "aws_kms_key": "a deleted key makes everything encrypted with it unreadable",
    "aws_secretsmanager_secret": "a replaced secret loses its value",
    "aws_dynamodb_table": "a replaced table loses its items",
}


def resource_changes(plan):
    return plan.get("resource_changes", [])


def check_guard(plan, allowed):
    problems = []
    for rc in resource_changes(plan):
        kinds = set(rc["change"]["actions"])
        if rc["type"] in STATEFUL and "delete" in kinds and rc["address"] not in allowed:
            replace = "create" in kinds
            why = ", ".join(".".join(map(str, p)) for p in rc["change"].get("replace_paths") or []) or "n/a"
            problems.append(
                f"guard: {rc['address']} would be {'REPLACED (forced by: ' + why + ')' if replace else 'DELETED'}: "
                f"{STATEFUL[rc['type']]}. If this is intended, re-run with --allow {rc['address']}."
            )
    return problems


def check_tags(plan):
    problems = []
    for rc in resource_changes(plan):
        if "delete" in rc["change"]["actions"] and "create" not in rc["change"]["actions"]:
            continue
        after = rc["change"].get("after") or {}
        unknown = rc["change"].get("after_unknown") or {}
        if "tags_all" not in after and "tags_all" not in unknown:
            continue  # this resource type has no tags
        if unknown.get("tags_all") is True:
            continue  # computed at apply; the provider's default_tags cover it
        have = after.get("tags_all") or {}
        missing = [t for t in MANDATORY_TAGS if not have.get(t)]
        if missing:
            problems.append(f"tags: {rc['address']} is missing mandatory tag(s) {', '.join(missing)}")
    return problems


def walk_config(module, prefix=""):
    for res in module.get("resources", []):
        yield prefix + res["address"], res
    for name, call in (module.get("module_calls") or {}).items():
        yield from walk_config(call.get("module", {}), f"{prefix}module.{name}.")


def check_network(plan):
    problems = []
    root = plan.get("configuration", {}).get("root_module", {})
    for address, res in walk_config(root):
        if res["type"] not in ("aws_route", "aws_vpc_endpoint_route_table_association"):
            continue
        refs = res.get("expressions", {}).get("route_table_id", {}).get("references", [])
        if any(r.startswith("aws_route_table.db") for r in refs):
            problems.append(f"network: {address} adds a route to the database route table: the db tier must stay isolated")
    return problems


def check_ingress(plan):
    problems = []
    for rc in resource_changes(plan):
        if rc["type"] != "aws_vpc_security_group_ingress_rule" or "create" not in rc["change"]["actions"]:
            continue
        after = rc["change"].get("after") or {}
        if after.get("cidr_ipv4") == "0.0.0.0/0" and after.get("from_port") not in (80, 443):
            problems.append(f"ingress: {rc['address']} opens port {after.get('from_port')} to the whole internet")
    return problems


def main(argv):
    if not argv:
        print(__doc__)
        return 2
    allowed = {argv[i + 1] for i, a in enumerate(argv) if a == "--allow"}
    with open(argv[0], encoding="utf-8") as fh:
        plan = json.load(fh)
    problems = check_tags(plan) + check_guard(plan, allowed) + check_network(plan) + check_ingress(plan)
    for p in problems:
        print("FAIL", p)
    n = len(resource_changes(plan))
    print(f"checked {n} resource change(s): {len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
