# terraform-aws-platform

[![ci](https://github.com/avsk-net/terraform-aws-platform/actions/workflows/ci.yml/badge.svg)](https://github.com/avsk-net/terraform-aws-platform/actions/workflows/ci.yml)

A three-tier AWS platform in Terraform: VPC, GitHub OIDC roles for CI, ECR, RDS PostgreSQL, ALB plus Auto Scaling, KMS and a cost budget, as small tested
modules composed into `dev` and `prod`, with S3 remote state and native locking. **It was built without an AWS account**: the parts LocalStack Community can run were
really applied to it; the rest is validated, scanned and tested against a mocked provider and **has never been applied anywhere**. The table below says which is which.

```
GitHub: PR --> plan (OIDC, read-only) + policy checks + comment     merge --> apply dev --> approval --> apply prod     daily --> drift check
                                    |                                              |
                                    +----------------- S3 state (versioned, KMS, native lock file) ----------------+
VPC:  public (ALB, NAT)  -->  app (Auto Scaling, via NAT)  -->  db (RDS, no route to the internet)
```
More in [docs/architecture.md](docs/architecture.md).

## What was actually run, and where (read this first)

| Module | Applied to LocalStack | Mock-provider tests | tflint, Checkov | Real AWS |
|---|---|---|---|---|
| `state-bucket` (S3 state, versioning, KMS, policy) | **yes** | yes | yes | not run |
| `vpc` (3 tiers, NAT, routes, flow logs) | **yes** (flow-log encryption switched off: LocalStack returns 501) | yes | yes | not run |
| `iam-oidc` (OIDC provider, plan and apply roles) | **yes** | yes (trust policy pinned) | yes | not run |
| `kms-key` | **yes** | yes | yes | not run |
| `ecr`, `rds`, `alb-asg`, `cost-guardrails` | no (not in LocalStack Community) | **yes** | yes | **not run** |

Nothing here proves IAM policy *evaluation*, real RDS behaviour, ALB health checks, Multi-AZ failover or what the bill would be.

## What it proves, and how you can check it

| Requirement | How it is met | How to see it |
|---|---|---|
| Modules for vpc, iam-oidc, ecr, rds, alb-asg; envs dev and prod | `modules/`, `envs/` ([ADR 0002](docs/adr/0002-modules-and-environments.md)) | `make validate` |
| S3 remote state with locking | one state file per environment, native `.tflock` ([ADR 0001](docs/adr/0001-state-strategy.md)) | `make apply-local`, `make drill-state-lock` |
| 3-tier VPC, no static keys | db route table has no default route; OIDC only, no IAM users | `make verify-local` (26 assertions on what exists) |
| OIDC role for CI | plan role: pull requests, read-only; apply role: protected environment only; wildcard subjects rejected | `modules/iam-oidc/tests`, `verify-local` |
| Tagging policy | provider `default_tags` + mandatory inputs + a plan check ([ADR 0003](docs/adr/0003-tagging-and-cost-guardrails.md)) | `scripts/check_plan.py` |
| Cost guardrails | budget with actual and forecast alerts, allowlisted instance classes, `max_size` cap | `modules/cost-guardrails/tests`, [ADR 0003](docs/adr/0003-tagging-and-cost-guardrails.md) |
| `terraform test`, tflint, Checkov in CI | 57 mock-provider tests, tflint (AWS ruleset), Checkov 195 passed / 0 failed | `make check` |
| Plan on PR, apply on merge with approval, drift job | `plan.yml`, `apply.yml`, `drift.yml` (gated on repository variables, **not run**: no AWS account) | `.github/workflows/` |
| Failure scenarios | four asserting drills: stuck lock, ForceNew on a stateful resource, hand edit (drift), `moved` refactor | `make drills` |

## Quick start
```bash
make venv && make check          # no cloud, no emulator: format, validate, 57 tests, tflint, Checkov (about 5 minutes)
make all-local                   # LocalStack: apply, verify, idempotence, four drills, destroy (about 4 minutes)
```
Needs Terraform 1.14+, Docker, Python 3.10+, make. Step-by-step guide: [docs/local-review.md](docs/local-review.md).

## Measured
| | Result |
|---|---|
| `make check` | 57 `terraform test` runs pass across 10 directories (including 20 negative cases that must be refused), 9 plan-checker tests, tflint clean, Checkov 195 passed / 0 failed |
| GitHub Actions | `static` (fmt, validate, 57 tests, tflint, Checkov) **123 s**; `localstack` (the whole `make all-local` cycle on a runner) **298 s**, both green. The plan/apply/drift workflows are separate and have never run |
| `make all-local` | clean-room run in **250 s**: bootstrap 6 resources, dev **41 resources applied** through the S3 backend, `verify-local` 26/26, plan checks 0 problems, second plan **no changes**, all four drills pass (24 assertions), `destroy` removes all 41 |
| Stuck state lock | plan blocked with the lock ID and holder named; `force-unlock` clears it; no lock object left |
| ForceNew | a bucket rename: Terraform says "must be replaced", the guard refuses and names `forced by: bucket`, `--allow <address>` lets it through, planning never touched the live bucket |
| Hand edit | opening port 22 on the default security group and changing a tag: detection exits 2 and names both; apply reverts; rule gone |
| `moved` | without it the refactor plans **2 to destroy**; with it **0 to add, 0 to change, 0 to destroy** and the bucket survives |

## What the build found (bugs in my own work)
- **`for_each` on security group ids** passed every module test and failed in the dev composition: on a first apply the id is unknown and `for_each` keys must be known. A real first apply would have broken. Now `count`.
- **The "closed" default security group was not enforced.** Leaving `ingress`/`egress` out of `aws_default_security_group` strips rules once, on adoption; a rule someone adds later is never reported as drift. The drift drill showed it; the lists are now explicit and empty.
- **Provider `default_tags` do not reach instances launched by an Auto Scaling group** (Checkov CKV_AWS_153), so the tags are passed in and propagated.
- **LocalStack gap**: CloudWatch Logs `AssociateKmsKey` returns HTTP 501, so flow-log encryption has a switch, off only in `localstack.tfvars`.
- **Three assertion mistakes** (a `length()` on a single resource, a set indexed like a list, ANSI colour codes breaking text matches) were caught by the tests failing, then fixed.
- **CI found what my laptop hid**: the `.gitignore` pattern `.checkov*` also excluded `.checkov.yaml`, so the Checkov config never reached GitHub and the first run failed; the plugin cache directory also has to be created on a fresh checkout.
- Checkov's first scan reported 20 failing checks: ten fixed in code, the rest are listed, with reasons, in [ADR 0004](docs/adr/0004-checkov-exceptions.md).

## Design decisions
[0001 state strategy](docs/adr/0001-state-strategy.md) | [0002 modules and environments](docs/adr/0002-modules-and-environments.md) | [0003 tagging and cost guardrails](docs/adr/0003-tagging-and-cost-guardrails.md) | [0004 Checkov exceptions and threats](docs/adr/0004-checkov-exceptions.md)

Runbooks: [stuck state lock](docs/runbooks/state-lock-stuck.md), [plan wants to replace a stateful resource](docs/runbooks/replace-of-a-stateful-resource.md), [console drift](docs/runbooks/console-drift.md).

## Security notes
No secrets anywhere: CI authenticates with GitHub OIDC; the LocalStack credentials are the emulator's `test`/`test`. The RDS master password is generated by RDS and kept in Secrets Manager, never in code or state. State is versioned, encrypted and private.
The apply role's IAM policy is broad by necessity (Checkov flags it; accepted with compensating controls in ADR 0004).

## Cost and teardown
Running this lab costs **$0**: LocalStack runs in a container. `make clean` removes the emulator, local state and caches. **Real AWS was never used, so no cost figure here is measured.** From the design, the fixed costs to expect are
NAT gateways (one per AZ in prod), the ALB, RDS (Multi-AZ doubles it) and flow-log storage; the budget module exists to alarm on them.

## Honest limits
- No real AWS: see the first table. IAM evaluation, RDS, ALB, Auto Scaling, ECR and Budgets are **unproven beyond plan-time tests and scans**.
- The plan, apply and drift workflows are written and linted but have **never run** (they stay inert until repository variables name a role).
- Provider lock files contain hashes for the CI platform (linux/amd64) only.
- State is split per environment, not per layer; a bad apply can still touch everything in one environment.
- Bootstrap state migration into the bucket and the OIDC provider uniqueness (one per account) were not exercised on AWS.

## Next
WAF and access logs on the ALB, S3 access logging and replication, a permissions boundary and per-module apply roles, Infracost on PRs, state split into network/data/compute layers, and running the whole thing in a real sandbox account for one afternoon and destroying it.
