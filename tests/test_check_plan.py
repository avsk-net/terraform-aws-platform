import importlib.util
import pathlib

spec = importlib.util.spec_from_file_location("check_plan", pathlib.Path(__file__).resolve().parent.parent / "scripts/check_plan.py")
cp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cp)

GOOD_TAGS = {"Environment": "dev", "Owner": "platform", "CostCenter": "lab", "ManagedBy": "terraform"}


def rc(addr, typ, actions, after=None, unknown=None, replace_paths=None):
    return {"address": addr, "type": typ, "change": {"actions": actions, "after": after or {}, "after_unknown": unknown or {},
                                                    "replace_paths": replace_paths}}


def test_replacing_a_database_is_refused_with_the_forcing_attribute():
    plan = {"resource_changes": [rc("module.database[0].aws_db_instance.this", "aws_db_instance", ["delete", "create"],
                                    replace_paths=[["identifier"]])]}
    out = cp.check_guard(plan, set())
    assert len(out) == 1 and "REPLACED (forced by: identifier)" in out[0] and "--allow" in out[0]


def test_an_explicit_allow_lets_the_replacement_through():
    plan = {"resource_changes": [rc("aws_s3_bucket.artifacts", "aws_s3_bucket", ["delete", "create"], replace_paths=[["bucket"]])]}
    assert cp.check_guard(plan, {"aws_s3_bucket.artifacts"}) == []


def test_deleting_a_stateful_resource_is_refused_even_without_a_create():
    plan = {"resource_changes": [rc("aws_ecr_repository.r", "aws_ecr_repository", ["delete"])]}
    assert "DELETED" in cp.check_guard(plan, set())[0]


def test_in_place_updates_and_stateless_replacements_are_fine():
    plan = {"resource_changes": [rc("aws_db_instance.d", "aws_db_instance", ["update"]),
                                 rc("aws_subnet.s", "aws_subnet", ["delete", "create"])]}
    assert cp.check_guard(plan, set()) == []


def test_missing_mandatory_tags_are_reported_per_tag():
    plan = {"resource_changes": [rc("aws_vpc.this", "aws_vpc", ["create"], after={"tags_all": {"Environment": "dev"}})]}
    out = cp.check_tags(plan)
    assert len(out) == 1 and "Owner" in out[0] and "CostCenter" in out[0] and "ManagedBy" in out[0]


def test_complete_tags_pass_and_untaggable_resources_are_ignored():
    plan = {"resource_changes": [rc("aws_vpc.this", "aws_vpc", ["create"], after={"tags_all": GOOD_TAGS}),
                                 rc("aws_route.r", "aws_route", ["create"], after={"destination_cidr_block": "0.0.0.0/0"})]}
    assert cp.check_tags(plan) == []


def test_empty_tag_value_counts_as_missing():
    plan = {"resource_changes": [rc("aws_vpc.this", "aws_vpc", ["create"], after={"tags_all": {**GOOD_TAGS, "Owner": ""}})]}
    assert "Owner" in cp.check_tags(plan)[0]


def test_a_route_into_the_database_route_table_is_refused():
    plan = {"configuration": {"root_module": {"module_calls": {"vpc": {"module": {"resources": [
        {"address": "aws_route.sneaky", "type": "aws_route",
         "expressions": {"route_table_id": {"references": ["aws_route_table.db.id", "aws_route_table.db"]}}},
        {"address": "aws_route.ok", "type": "aws_route",
         "expressions": {"route_table_id": {"references": ["aws_route_table.app[count.index].id"]}}}]}}}}}}
    out = cp.check_network(plan)
    assert len(out) == 1 and "module.vpc.aws_route.sneaky" in out[0]


def test_ssh_open_to_the_world_is_refused_but_https_is_fine():
    def rule(port):
        return rc(f"aws_vpc_security_group_ingress_rule.p{port}", "aws_vpc_security_group_ingress_rule", ["create"],
                  after={"cidr_ipv4": "0.0.0.0/0", "from_port": port})
    assert len(cp.check_ingress({"resource_changes": [rule(22), rule(443), rule(80)]})) == 1
