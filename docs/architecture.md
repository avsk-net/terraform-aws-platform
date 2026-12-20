# Architecture

```mermaid
flowchart TB
  subgraph GitHub
    PR[pull request] -->|plan role via OIDC, read-only| PLAN[plan + policy checks + PR comment]
    MAIN[merge to main] -->|apply role via OIDC, only from a protected environment| APPLY[apply dev, then prod after approval]
    CRON[daily schedule] -->|plan -detailed-exitcode| DRIFT[drift issue]
  end
  subgraph "AWS account (per environment)"
    S3[(S3 state bucket: versioned, KMS, TLS only, native lock file)]
    subgraph VPC
      PUB[public tier: ALB, NAT]
      APP[app tier: Auto Scaling group]
      DB[db tier: RDS PostgreSQL, no route to the internet]
    end
    ECR[ECR: immutable tags, scan on push]
    KMS[KMS key: rotation]
    BUD[Budget: actual 80/100 + forecast 100]
  end
  PLAN --> S3
  APPLY --> S3
  PUB --> APP --> DB
```

## Layout
| Path | What it is |
|---|---|
| `modules/vpc` | three-tier VPC across 2-3 AZs, NAT per AZ or shared, isolated db route table, closed default SG, KMS-encrypted flow logs |
| `modules/iam-oidc` | GitHub OIDC provider and two roles: `plan` (pull requests, read-only) and `apply` (protected environment only) |
| `modules/state-bucket` | the versioned, encrypted, private state bucket |
| `modules/ecr`, `modules/rds`, `modules/alb-asg`, `modules/kms-key`, `modules/cost-guardrails` | the rest of the platform, see each module's `tests/` |
| `envs/bootstrap` | creates the state bucket (local state, once) |
| `envs/dev`, `envs/prod` | the same modules composed with different numbers (see ADR 0002) |
| `scripts/` | LocalStack control, plan policy checker, drift detection, verification, drills |

## What each environment looks like
| | dev | prod |
|---|---|---|
| AZs | 2 | 3 |
| NAT gateways | 1 (shared) | 3 (one per AZ) |
| App instances | t4g.micro, 1 to 2 | m7g.large, 3 to 6 |
| Database | db.t4g.micro, single AZ, 7-day backups, deletion protection off | db.m7g.large, Multi-AZ, 14-day backups, deletion protection on |
| Budget | 50 USD/month | 800 USD/month |

## Tiers and what may talk to what
- Internet to the ALB on 80 (redirect) and 443 only.
- ALB to the app tier on the app port only (security group to security group, never a CIDR).
- App tier to the database on 5432 only (the database accepts security groups, never a CIDR).
- The database tier has a route table with no default route: it can neither be reached from, nor reach, the internet.
