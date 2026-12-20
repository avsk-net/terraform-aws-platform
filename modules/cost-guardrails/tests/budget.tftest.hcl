mock_provider "aws" {}
variables {
  name                = "platform-dev"
  monthly_limit_usd   = 50
  notification_emails = ["platform@example.com"]
}

run "alerts_on_actual_and_forecast_spend" {
  command = plan
  assert {
    condition     = length(aws_budgets_budget.monthly.notification) == 3
    error_message = "expected 80% actual, 100% actual and 100% forecast"
  }
  assert {
    condition     = length([for n in aws_budgets_budget.monthly.notification : n if n.notification_type == "FORECASTED"]) == 1
    error_message = "the forecast alert is the one that gives time to react"
  }
}

run "rejects_a_budget_nobody_is_told_about" {
  command = plan
  variables { notification_emails = [] }
  expect_failures = [var.notification_emails]
}

run "rejects_a_runaway_limit" {
  command = plan
  variables { monthly_limit_usd = 100000 }
  expect_failures = [var.monthly_limit_usd]
}
