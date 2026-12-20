mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_ssm_parameter" {
    defaults = { value = "ami-0123456789abcdef0" }
  }
}

variables {
  owner             = "platform"
  cost_center       = "lab"
  state_bucket_name = "platform-tfstate-test"
  certificate_arn   = "arn:aws:acm:eu-west-1:123456789012:certificate/abc"
}

run "network_matches_the_environment_profile" {
  command = plan
  assert {
    condition     = length(module.vpc.public_subnet_ids) == 3 && length(module.vpc.app_subnet_ids) == 3 && length(module.vpc.db_subnet_ids) == 3
    error_message = "prod must span 3 availability zones in every tier"
  }
  assert {
    condition     = length(module.vpc.nat_gateway_ids) == 3
    error_message = "prod must have 3 NAT gateway(s)"
  }
}

run "database_matches_the_environment_profile" {
  command = plan
  assert {
    condition     = module.database[0].multi_az == true && module.database[0].deletion_protection == true && module.database[0].backup_retention_period == 14
    error_message = "prod database: multi_az=true, deletion_protection=true, backups=14 days"
  }
}

run "everything_is_switched_off_cleanly_for_localstack" {
  command = plan
  variables {
    enable_registry        = false
    enable_database        = false
    enable_compute         = false
    enable_cost_guardrails = false
  }
  assert {
    condition     = length(module.database) == 0 && length(module.compute) == 0 && length(module.registry) == 0 && length(module.cost) == 0
    error_message = "the feature flags must remove the modules LocalStack cannot run"
  }
}

run "mandatory_tags_cannot_be_empty" {
  command = plan
  variables { owner = " " }
  expect_failures = [var.owner]
}

run "cost_center_is_mandatory_too" {
  command = plan
  variables { cost_center = "" }
  expect_failures = [var.cost_center]
}
