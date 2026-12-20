# Runbook: a plan wants to REPLACE a database (or another stateful resource)

## What this means
Some attributes cannot change in place: they are "ForceNew". Changing the RDS `identifier`, `storage_encrypted`, the engine, or the S3 bucket name makes Terraform delete the resource and create a new, **empty** one.
Terraform prints `# forces replacement` next to the attribute. For a database that is data loss presented as a tidy diff.

## Check
1. `make plan-local` or the plan job: `scripts/check_plan.py` fails with the address and the attribute that forces replacement (for example `forced by: identifier`).
2. Is the change really needed? Often it came from a refactor, a renamed variable or a module upgrade, and should be reverted.
3. If it is needed, plan the data path: snapshot, restore into the new instance, or `terraform import`/`moved` for a rename.

## Fix
- Accidental: revert the change; the plan is clean again.
- Intentional rename: use a `moved` block (same resource, new address) or `terraform state mv`; for an identifier change, restore from a snapshot into the new name and import it.
- Intentional replacement with a data plan: re-run the plan check with `--allow <address>` so the exception is explicit in the PR.

## Verify
`make drill-forcenew` shows the whole path on a real plan with a bucket as the stand-in (renaming it forces replacement): Terraform says "must be replaced", the guard refuses and names the attribute, `--allow` lets it through, and the live bucket is untouched by planning.
