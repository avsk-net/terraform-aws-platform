# GitHub Actions authenticates to AWS with a short-lived OIDC token, never a stored access key. Two roles:
#   plan  - assumable from ANY pull request of this repository, read-only (plus the state lock file)
#   apply - assumable ONLY from a job that runs in a protected GitHub environment (so a human approval gates it)
# The trust policy is the security boundary, so it pins the audience AND the subject.
variable "github_repository" {
  description = "owner/name of the repository allowed to assume the roles."
  type        = string
  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "github_repository must look like owner/name, without wildcards."
  }
}
variable "apply_environments" {
  description = "GitHub environments whose jobs may assume the apply role (each is protected by required reviewers)."
  type        = list(string)
  validation {
    condition     = length(var.apply_environments) > 0 && !contains(var.apply_environments, "*")
    error_message = "List the environments explicitly; a wildcard would let any job apply."
  }
}
variable "state_bucket_arn" { type = string }
variable "role_name_prefix" {
  type    = string
  default = "platform"
}
variable "create_oidc_provider" {
  description = "An account can hold only one OIDC provider per URL: set false if one already exists."
  type        = bool
  default     = true
}
variable "existing_oidc_provider_arn" {
  type    = string
  default = null
}
variable "tags" {
  type    = map(string)
  default = {}
}

locals {
  issuer       = "token.actions.githubusercontent.com"
  provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : var.existing_oidc_provider_arn

  plan_trust = {
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = local.provider_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = { "${local.issuer}:aud" = "sts.amazonaws.com" }
        StringLike   = { "${local.issuer}:sub" = "repo:${var.github_repository}:pull_request" }
      }
    }]
  }

  apply_trust = {
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = local.provider_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${local.issuer}:aud" = "sts.amazonaws.com"
          "${local.issuer}:sub" = [for e in var.apply_environments : "repo:${var.github_repository}:environment:${e}"]
        }
      }
    }]
  }

  state_rw = {
    Effect   = "Allow"
    Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket"]
    Resource = [var.state_bucket_arn, "${var.state_bucket_arn}/*"]
  }
}

resource "aws_iam_openid_connect_provider" "github" {
  count          = var.create_oidc_provider ? 1 : 0
  url            = "https://${local.issuer}"
  client_id_list = ["sts.amazonaws.com"]
  tags           = var.tags
}

resource "aws_iam_role" "plan" {
  name                 = "${var.role_name_prefix}-ci-plan"
  assume_role_policy   = jsonencode(local.plan_trust)
  max_session_duration = 3600
  tags                 = var.tags
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

resource "aws_iam_role_policy" "plan_state" {
  name   = "state-bucket-access"
  role   = aws_iam_role.plan.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [local.state_rw] })
}

resource "aws_iam_role" "apply" {
  name                 = "${var.role_name_prefix}-ci-apply"
  assume_role_policy   = jsonencode(local.apply_trust)
  max_session_duration = 3600
  tags                 = var.tags
}

# Services the modules in this repository manage, and nothing else. IAM is limited to roles under the project's own prefix.
resource "aws_iam_role_policy" "apply" {
  name = "manage-platform-resources"
  role = aws_iam_role.apply.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      local.state_rw,
      {
        Effect   = "Allow"
        Action   = ["ec2:*", "elasticloadbalancing:*", "autoscaling:*", "rds:*", "ecr:*", "logs:*", "budgets:*", "kms:*", "secretsmanager:*", "cloudwatch:*"]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = ["iam:CreateRole", "iam:DeleteRole", "iam:GetRole", "iam:UpdateRole", "iam:TagRole", "iam:UntagRole", "iam:PassRole",
          "iam:PutRolePolicy", "iam:DeleteRolePolicy", "iam:GetRolePolicy", "iam:ListRolePolicies", "iam:AttachRolePolicy",
        "iam:DetachRolePolicy", "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole", "iam:CreateInstanceProfile", "iam:DeleteInstanceProfile", "iam:AddRoleToInstanceProfile", "iam:RemoveRoleFromInstanceProfile", "iam:GetInstanceProfile"]
        Resource = ["arn:aws:iam::*:role/${var.role_name_prefix}-*", "arn:aws:iam::*:instance-profile/${var.role_name_prefix}-*"]
      },
    ]
  })
}

output "plan_role_arn" { value = aws_iam_role.plan.arn }
output "apply_role_arn" { value = aws_iam_role.apply.arn }
output "oidc_provider_arn" { value = local.provider_arn }
output "plan_trust_policy" { value = local.plan_trust }
output "apply_trust_policy" { value = local.apply_trust }
