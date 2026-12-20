# ADR 0002: Modules, and environments as directories

Status: accepted.

## Decision
- **Modules are small and single-purpose** (`vpc`, `rds`, `alb-asg` ...), take explicit inputs with `validation` blocks, never configure a provider, and expose only the outputs others need.
  A module is tested without any cloud: `terraform test` with `mock_provider` runs in seconds, including negative cases (`expect_failures`) that prove bad input is refused.
- **Environments are directories** (`envs/dev`, `envs/prod`) that compose the modules with different numbers, instead of Terraform workspaces or a single root with a big tfvars matrix.
  The cost is a little duplication; the benefit is that the difference between dev and prod is visible in a diff, each has its own state and backend key, and a change to prod's profile cannot be made by selecting the wrong workspace.
- **Feature flags for emulator gaps** (`enable_database`, `enable_compute`, ...): all `true` on real AWS, switched off in `envs/dev/localstack.tfvars` for what LocalStack Community cannot run.
  The composition test turns them all on, so the real wiring is still checked.
- **Refactoring uses `moved` blocks.** Moving resources into a module without them makes Terraform plan to destroy and recreate; with them it plans no change. `make drill-moved` shows both.

## What the environment composition test found that module tests did not
`for_each = toset(var.allowed_security_group_ids)` in the `rds` module passed every module test but failed in the dev composition: on a first apply the app tier's security group id is not
known yet, and `for_each` keys must be known at plan time. A real first `terraform apply` would have failed. It is now `count`, which only needs the list's length.

## Consequences
- Module inputs are an API: renaming a variable is a breaking change for both environments.
- Provider default tags apply to resources, but not to instances an Auto Scaling group launches (found by Checkov, CKV_AWS_153), so tags are also passed into `alb-asg` and propagated.
