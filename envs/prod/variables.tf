variable "region" {
  type    = string
  default = "eu-west-1"
}
variable "localstack" {
  type    = bool
  default = false
}
variable "owner" {
  description = "Mandatory tag: the team accountable for this environment."
  type        = string
  validation {
    condition     = length(trimspace(var.owner)) > 0
    error_message = "owner is a mandatory tag and must not be empty."
  }
}
variable "cost_center" {
  description = "Mandatory tag: where the bill goes."
  type        = string
  validation {
    condition     = length(trimspace(var.cost_center)) > 0
    error_message = "cost_center is a mandatory tag and must not be empty."
  }
}
variable "github_repository" {
  type    = string
  default = "avsk-net/terraform-aws-platform"
}
variable "state_bucket_name" { type = string }
variable "certificate_arn" {
  description = "ACM certificate for the load balancer. Not needed when enable_compute is false."
  type        = string
  default     = ""
}
variable "budget_emails" {
  type    = list(string)
  default = ["platform@example.com"]
}
variable "create_oidc_provider" {
  type    = bool
  default = true
}

# What LocalStack Community cannot emulate (RDS, ECR, ELBv2, Auto Scaling, Budgets) is behind a switch. Real AWS: all true.
variable "enable_ci_roles" {
  type    = bool
  default = true
}
variable "enable_registry" {
  type    = bool
  default = true
}
variable "enable_database" {
  type    = bool
  default = true
}
variable "enable_compute" {
  type    = bool
  default = true
}
variable "enable_cost_guardrails" {
  type    = bool
  default = true
}

variable "artifacts_bucket_suffix" {
  description = "Part of the artifacts bucket name. Changing it renames the bucket, which Terraform can only do by REPLACING it (scripts/check_plan.py refuses that)."
  type        = string
  default     = "artifacts"
}

variable "availability_zones" {
  description = "Pinned on purpose: a data source would silently add a zone when AWS opens one, and re-plan every subnet."
  type        = list(string)
  default     = ["eu-west-1a", "eu-west-1b", "eu-west-1c"]
  validation {
    condition     = length(var.availability_zones) == 3
    error_message = "prod spans exactly 3 availability zones."
  }
}

variable "encrypt_flow_logs" {
  type    = bool
  default = true
}
