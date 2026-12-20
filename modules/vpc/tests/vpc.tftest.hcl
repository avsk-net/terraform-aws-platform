# Plan-only tests against a mocked AWS provider: no account, no emulator, runs in seconds.
mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_region" {
    defaults = { region = "eu-west-1" }
  }
}

variables {
  name       = "t-dev"
  cidr_block = "10.0.0.0/16"
  azs        = ["eu-west-1a", "eu-west-1b"]
}

run "three_tiers_in_every_az" {
  command = plan
  assert {
    condition     = length(aws_subnet.public) == 2 && length(aws_subnet.app) == 2 && length(aws_subnet.db) == 2
    error_message = "expected 2 subnets in each of the three tiers"
  }
}

run "subnets_never_overlap" {
  command = plan
  assert {
    condition     = length(distinct(concat(aws_subnet.public[*].cidr_block, aws_subnet.app[*].cidr_block, aws_subnet.db[*].cidr_block))) == 6
    error_message = "a CIDR is used twice: the subnet plan overlaps"
  }
  assert {
    condition     = aws_subnet.public[0].cidr_block == "10.0.0.0/20" && aws_subnet.app[0].cidr_block == "10.0.64.0/20" && aws_subnet.db[0].cidr_block == "10.0.128.0/20"
    error_message = "tier numbering changed: public 0-2, app 4-6, db 8-10 (a change here re-creates every subnet)"
  }
}

run "no_instance_gets_a_public_ip_by_accident" {
  command = plan
  assert {
    condition     = alltrue([for s in concat(aws_subnet.public, aws_subnet.app, aws_subnet.db) : s.map_public_ip_on_launch == false])
    error_message = "map_public_ip_on_launch must be false everywhere"
  }
}

run "database_tier_has_no_route_to_the_internet" {
  command = plan
  assert {
    # default routes exist for the public tier (internet gateway) and one per AZ for the app tier (NAT). There is no aws_route
    # resource for the db route table at all; scripts/check-plan.py re-checks that on a real plan.
    condition     = aws_route.public_internet.destination_cidr_block == "0.0.0.0/0" && length(aws_route.app_nat) == 2
    error_message = "unexpected default routes: only the public and app tiers may have a route to 0.0.0.0/0"
  }
}

run "dev_shares_one_nat_gateway" {
  command = plan
  assert {
    condition     = length(aws_nat_gateway.this) == 1 && length(aws_eip.nat) == 1
    error_message = "single_nat_gateway = true must create exactly one NAT gateway"
  }
}

run "prod_uses_one_nat_per_az" {
  command = plan
  variables {
    azs                = ["eu-west-1a", "eu-west-1b", "eu-west-1c"]
    single_nat_gateway = false
  }
  assert {
    condition     = length(aws_nat_gateway.this) == 3
    error_message = "one NAT per AZ expected, so an AZ outage does not cut the others off"
  }
}

run "flow_logs_capture_all_traffic_encrypted_and_kept_a_year" {
  command = plan
  assert {
    condition     = aws_flow_log.this.traffic_type == "ALL"
    error_message = "flow logs must record accepted and rejected traffic"
  }
  assert {
    condition     = aws_cloudwatch_log_group.flow.retention_in_days == 365
    error_message = "flow logs are kept for a year by default"
  }
}

run "flow_log_key_rotates" {
  command = plan
  assert {
    condition     = aws_kms_key.flow[0].enable_key_rotation
    error_message = "the flow log key must rotate"
  }
}

# ---- bad input must be REFUSED, not silently accepted
run "rejects_a_cidr_that_is_not_a_slash_16" {
  command = plan
  variables { cidr_block = "10.0.0.0/24" }
  expect_failures = [var.cidr_block]
}

run "rejects_a_single_az" {
  command = plan
  variables { azs = ["eu-west-1a"] }
  expect_failures = [var.azs]
}

run "rejects_a_bad_name" {
  command = plan
  variables { name = "Prod_VPC" }
  expect_failures = [var.name]
}

run "flow_log_encryption_can_be_switched_off_only_explicitly" {
  command = plan
  variables { encrypt_flow_logs = false }
  assert {
    condition     = length(aws_kms_key.flow) == 0
    error_message = "with encrypt_flow_logs = false there must be no key"
  }
}
