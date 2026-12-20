# ADR 0001: State strategy

Status: accepted.

## Context
Terraform state holds the mapping from code to real resources. Lose it and Terraform no longer knows what it owns; corrupt it and the next apply can destroy things;
let two runs write it at once and it is corrupted. State can also contain sensitive values.

## Decision
- **Remote state in S3**, one bucket per account, **one state file per environment** (`dev/terraform.tfstate`, `prod/terraform.tfstate`). Environments therefore fail and lock independently: a stuck
  dev apply cannot block prod, and a bad dev state cannot damage prod. This also bounds the blast radius of any single `terraform apply` to one environment.
- The bucket (`modules/state-bucket`) is **versioned** (the undo button for a bad write), **KMS-encrypted**, blocks all public access, denies non-TLS requests and has `prevent_destroy`.
- **Locking uses the S3 backend's native lock file** (`use_lockfile = true`): a `<key>.tflock` object created with a conditional write. There is no DynamoDB table to create, pay for or forget,
  and a stuck lock is one visible object. A crashed job leaves it behind; `terraform force-unlock <id>` clears it (drill and runbook: `make drill-state-lock`).
- **Bootstrap**: the state bucket cannot hold its own state before it exists, so `envs/bootstrap` uses local state once. The local file is git-ignored; after creation it can be migrated into the
  bucket with `terraform init -migrate-state`. This was proven against LocalStack, not on AWS.
- **No credentials in the backend config**: real AWS uses the CI role (OIDC) or a human's SSO session; `backend/localstack.hcl` contains LocalStack's throw-away `test` keys only.

## Consequences
- State is only as safe as access to the bucket. The plan role can read and write it (it needs the lock), so it can in principle corrupt state: the mitigation is bucket versioning, not trust.
- Splitting by environment duplicates code between `envs/dev` and `envs/prod` (ADR 0002).
- Splitting further (network, data, compute as separate states) would shrink the blast radius more, at the cost of cross-state references; not done here, and called out as a next step.
