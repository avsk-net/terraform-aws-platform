# Check it yourself, step by step

Needs Docker, Terraform 1.14+, Python 3.10+, `make`. No AWS account. The Terraform AWS provider download is about 700 MB (cached in `.lab/`).

## A. Without any cloud or emulator (about 5 minutes)
```bash
make venv
make check
```
What each part does: `terraform fmt -check`, `validate` for every module and environment, `terraform test` (mock provider) for every module and environment, the plan-checker unit tests, tflint, Checkov.
To see a test work, open `modules/vpc/tests/vpc.tftest.hcl`, change `"10.0.0.0/24"` to `"10.0.0.0/16"` in the test `rejects_a_cidr_that_is_not_a_slash_16` and run `make test`: it fails, because the module no longer refuses what the test says it must refuse.

## B. LocalStack: really apply it (about 4 minutes)
```bash
make localstack-up apply-local      # the state bucket, then dev (41 resources) through the S3 backend
make verify-local                   # 26 assertions about what exists, asked of LocalStack rather than Terraform
make plan-local                     # the plan, then scripts/check_plan.py on it
make idempotence                    # a second plan must show no changes
```
Look at the state: `source scripts/lib.sh; aws --endpoint-url $AWS_ENDPOINT_URL s3 ls s3://platform-tfstate-local/ --recursive` (or use boto3). It holds `dev/terraform.tfstate`; during an apply a `.tflock` object appears beside it.

## C. The four failure scenarios
```bash
make drill-state-lock    # a crashed job's lock blocks the plan; force-unlock releases it
make drill-forcenew      # renaming a stateful resource: terraform, the guard and --allow
make drill-drift         # a hand edit is detected (exit 2), named and reverted
make drill-moved         # a refactor with and without moved blocks
```
Read the matching runbook in `docs/runbooks/` first, run the drill, compare.

## D. Clean up
```bash
make destroy-local && make clean
```
