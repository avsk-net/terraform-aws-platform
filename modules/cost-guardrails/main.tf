# A monthly budget with alerts on ACTUAL spend (80%, 100%) and FORECAST spend (100%): the forecast alert is the one that gives
# time to react. Not applied in the lab (LocalStack Community has no Budgets); validated and mock-tested only.
variable "name" { type = string }
variable "monthly_limit_usd" {
  type = number
  validation {
    condition     = var.monthly_limit_usd > 0 && var.monthly_limit_usd <= 5000
    error_message = "monthly_limit_usd must be between 1 and 5000; above that needs a reviewed change to this validation."
  }
}
variable "notification_emails" {
  type = list(string)
  validation {
    condition     = length(var.notification_emails) > 0
    error_message = "A budget nobody is told about is not a guardrail: give at least one email."
  }
}
variable "tags" {
  type    = map(string)
  default = {}
}

resource "aws_budgets_budget" "monthly" {
  name         = "${var.name}-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_limit_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  dynamic "notification" {
    for_each = {
      actual_80  = { threshold = 80, type = "ACTUAL" }
      actual_100 = { threshold = 100, type = "ACTUAL" }
      forecast   = { threshold = 100, type = "FORECASTED" }
    }
    content {
      comparison_operator        = "GREATER_THAN"
      threshold                  = notification.value.threshold
      threshold_type             = "PERCENTAGE"
      notification_type          = notification.value.type
      subscriber_email_addresses = var.notification_emails
    }
  }
  tags = var.tags
}

output "budget_name" { value = aws_budgets_budget.monthly.name }
