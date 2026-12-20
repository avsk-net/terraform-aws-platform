# The trust policy is the security boundary of CI. These tests pin it.
mock_provider "aws" {}

variables {
  github_repository  = "avsk-net/terraform-aws-platform"
  apply_environments = ["dev"]
  state_bucket_arn   = "arn:aws:s3:::state"
}

run "plan_role_trusts_pull_requests_of_this_repository_only" {
  command = plan
  assert {
    condition     = output.plan_trust_policy.Statement[0].Condition.StringLike["token.actions.githubusercontent.com:sub"] == "repo:avsk-net/terraform-aws-platform:pull_request"
    error_message = "the plan role must be bound to this repository's pull_request subject"
  }
  assert {
    condition     = output.plan_trust_policy.Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    error_message = "the audience must be pinned to sts.amazonaws.com"
  }
  assert {
    condition     = !strcontains(output.plan_trust_policy.Statement[0].Condition.StringLike["token.actions.githubusercontent.com:sub"], "*")
    error_message = "no wildcard in the subject: that would trust every repository"
  }
}

run "apply_role_needs_a_protected_environment" {
  command = plan
  variables { apply_environments = ["dev", "prod"] }
  assert {
    condition = output.apply_trust_policy.Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == [
      "repo:avsk-net/terraform-aws-platform:environment:dev",
      "repo:avsk-net/terraform-aws-platform:environment:prod",
    ]
    error_message = "the apply role may only be assumed from the listed GitHub environments"
  }
  assert {
    condition     = !contains(keys(output.apply_trust_policy.Statement[0].Condition), "StringLike")
    error_message = "the apply trust must use exact matches only"
  }
}

run "sessions_are_short" {
  command = plan
  assert {
    condition     = aws_iam_role.plan.max_session_duration == 3600 && aws_iam_role.apply.max_session_duration == 3600
    error_message = "role sessions must be one hour at most"
  }
}

run "plan_role_is_read_only" {
  command = plan
  assert {
    condition     = aws_iam_role_policy_attachment.plan_readonly.policy_arn == "arn:aws:iam::aws:policy/ReadOnlyAccess"
    error_message = "the plan role must carry ReadOnlyAccess, not a write policy"
  }
}

run "rejects_a_wildcard_environment" {
  command = plan
  variables { apply_environments = ["*"] }
  expect_failures = [var.apply_environments]
}

run "rejects_an_empty_environment_list" {
  command = plan
  variables { apply_environments = [] }
  expect_failures = [var.apply_environments]
}

run "rejects_a_repository_with_a_wildcard" {
  command = plan
  variables { github_repository = "avsk-net/*" }
  expect_failures = [var.github_repository]
}
