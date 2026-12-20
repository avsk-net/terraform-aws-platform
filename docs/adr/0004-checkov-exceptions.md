# ADR 0004: Security scanning and the exceptions

Status: accepted.

Checkov runs in CI on every change with `.checkov.yaml`. At the time of writing: **195 checks passed, 0 failed**. Twenty checks failed on the first run; ten were fixed in code, the rest are accepted risks listed here.
A new skip needs an entry in this table.

## Fixed in code (the first scan found them)
KMS encryption for the artifacts bucket, RDS Performance Insights and ECR (a key module with rotation); lifecycle rules on S3; flow logs encrypted and kept 365 days; RDS enhanced monitoring; tags propagated to
Auto Scaling instances; Availability Zones pinned instead of read from a data source that could change under us.

## Accepted risks
| Check | Why it is skipped | Compensating control or next step |
|---|---|---|
| CKV_AWS_18, CKV_AWS_144, CKV2_AWS_62 (S3 access logs, cross-region replication, notifications) | Need a log bucket, a second region and a consumer per account | Next step for production; the state bucket is versioned and private |
| CKV_AWS_157, CKV_AWS_293 (RDS Multi-AZ, deletion protection) | Per-environment inputs; dev is deliberately single-AZ and destroyable | `envs/prod/tests` asserts Multi-AZ, protection on and 14-day backups |
| CKV_AWS_260 (port 80 open to the world) | It is the HTTP to HTTPS redirect listener | `modules/alb-asg/tests` asserts port 80 only redirects |
| CKV2_AWS_28, CKV_AWS_91 (WAF on the ALB, ALB access logs) | Production hardening not built yet | Listed under "next" in the README |
| CKV_AWS_287, 288, 289, 290, 355 (the CI apply role's IAM policy) | A role that applies these modules must be able to create what they create (`ec2:*`, `rds:*` ...) | Trust limited to a protected GitHub environment, one-hour sessions, IAM actions limited to project-prefixed roles; the plan role is read-only; a permissions boundary and per-module roles are the next tightening |

## Threats the controls address
| Threat | Control |
|---|---|
| A leaked long-lived CI key | None exists: GitHub OIDC, one-hour sessions, no IAM users (`verify_local.py` checks the account has none) |
| A fork or another repository assuming the role | Trust pins audience and an exact subject; tests refuse wildcards |
| An unreviewed apply to prod | The apply role's subject requires the protected `prod` environment (required reviewers) |
| Replacing a database or bucket by accident | `check_plan.py` refuses delete or replace of stateful resource types; `deletion_protection`; `prevent_destroy` on the state bucket |
| State corruption by concurrent runs | Native lock; per-environment state files; versioned bucket |
| Open ports and public databases | `check_plan.py` ingress check, security-group-only database ingress, isolated db route table, Checkov |
