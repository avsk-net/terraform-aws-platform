SHELL := /bin/bash
VENV  ?= $(CURDIR)/.venv
export PYTHON := $(VENV)/bin/python
include versions.env
export TF_PLUGIN_CACHE_DIR := $(CURDIR)/.lab/plugin-cache
# Terraform refuses a plugin cache directory that does not exist (a fresh CI checkout has none)
$(shell mkdir -p $(TF_PLUGIN_CACHE_DIR) $(CURDIR)/.lab/tflint-plugins)
export TF_IN_AUTOMATION := 1
TF_DIRS := modules/vpc modules/iam-oidc modules/ecr modules/rds modules/alb-asg modules/state-bucket modules/cost-guardrails modules/kms-key envs/bootstrap envs/dev envs/prod
TF_TEST_DIRS := $(filter-out envs/bootstrap,$(TF_DIRS))
TFLINT := docker run --rm -v $(CURDIR):/data -e TFLINT_PLUGIN_DIR=/data/.lab/tflint-plugins -w /data --user $(shell id -u):$(shell id -g) $(TFLINT_IMAGE)
CHECKOV := docker run --rm -v $(CURDIR):/tf:ro $(CHECKOV_IMAGE) --config-file /tf/.checkov.yaml -d /tf

.DEFAULT_GOAL := help
help:        ## list targets
	@grep -hE '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-16s %s\n", $$1, $$2}'

venv:        ## virtualenv with boto3 and pytest (for the checks and LocalStack verification)
	python3 -m venv $(VENV) && $(VENV)/bin/pip install -q -r requirements-dev.txt

# ---- no cloud, no emulator ---------------------------------------------------------------------------------------
fmt:         ## rewrite formatting
	terraform fmt -recursive
validate:    ## terraform init -backend=false + validate for every module and environment
	@mkdir -p $(TF_PLUGIN_CACHE_DIR)
	@for d in $(TF_DIRS); do echo "== $$d"; (cd $$d && terraform init -backend=false -input=false >/dev/null && terraform validate) || exit 1; done
test:        ## terraform test (mock provider) for every module and environment
	@for d in $(TF_TEST_DIRS); do echo "== $$d"; (cd $$d && terraform init -backend=false -input=false >/dev/null && terraform test) || exit 1; done
pytest:      ## unit tests of the plan checker
	$(PYTHON) -m pytest -q tests
tflint:      ## tflint with the AWS ruleset, every directory
	@mkdir -p .lab/tflint-plugins
	$(TFLINT) --init >/dev/null
	$(TFLINT) --recursive --format compact
checkov:     ## Checkov security scan (exceptions are listed in .checkov.yaml and ADR 0004)
	$(CHECKOV)
	@echo "checkov: no failed checks (accepted exceptions: .checkov.yaml, docs/adr/0004)"
check:       ## everything that needs neither cloud nor emulator
	terraform fmt -check -recursive
	$(MAKE) validate test pytest tflint checkov

# ---- LocalStack (free Community image, no account, no token) ---------------------------------------------------------
localstack-up:   ## start LocalStack on localhost:14566
	./scripts/localstack.sh up
localstack-down: ## remove the LocalStack container (and with it everything applied to it)
	./scripts/localstack.sh down
bootstrap:   ## create the state bucket (local state; see ADR 0001)
	bash -c 'source scripts/lib.sh && cd envs/bootstrap && terraform init -input=false >/dev/null && terraform apply -auto-approve -input=false -var localstack=true -var state_bucket_name=platform-tfstate-local'
apply-local: bootstrap ## apply envs/dev to LocalStack, using the S3 backend with native locking
	bash -c 'source scripts/lib.sh && backend_init dev && cd envs/dev && terraform apply -auto-approve -input=false -var-file=localstack.tfvars'
plan-local:  ## plan dev against LocalStack and run the policy checks on the plan
	bash -c 'source scripts/lib.sh && backend_init dev && cd envs/dev && terraform plan -input=false -var-file=localstack.tfvars -out=../../.lab/dev.tfplan >/dev/null && terraform show -json ../../.lab/dev.tfplan > ../../.lab/dev.json'
	$(PYTHON) scripts/check_plan.py .lab/dev.json
verify-local: ## ask LocalStack what really exists and compare it to the design
	bash -c 'source scripts/lib.sh && $(PYTHON) scripts/verify_local.py'
idempotence: ## a second plan must show no changes
	bash -c 'source scripts/lib.sh && backend_init dev && cd envs/dev && terraform plan -input=false -var-file=localstack.tfvars -detailed-exitcode >/dev/null && echo "idempotent: no changes"'
drift:       ## drift detection (exit 2 on drift): what the scheduled CI job runs
	bash -c 'source scripts/lib.sh && backend_init dev' && ./scripts/drift.sh dev -var-file=localstack.tfvars
drill-state-lock: ## failure scenario: a crashed job leaves the state lock behind
	./scripts/drills.sh state-lock
drill-forcenew: ## failure scenario: a change forces replacement of a stateful resource
	./scripts/drills.sh forcenew
drill-drift: ## failure scenario: someone edits infrastructure by hand
	./scripts/drills.sh drift
drill-moved: ## refactor with moved blocks, with and without
	./scripts/drills.sh moved
drills:      ## all four drills, each asserting its outcome
	./scripts/drills.sh all
destroy-local: ## terraform destroy of dev (the state bucket is protected by prevent_destroy)
	bash -c 'source scripts/lib.sh && backend_init dev && cd envs/dev && terraform destroy -auto-approve -input=false -var-file=localstack.tfvars'
all-local:   ## the full clean-room run: LocalStack up, apply, verify, idempotence, drills, destroy
	$(MAKE) localstack-down localstack-up apply-local verify-local plan-local idempotence drills destroy-local
clean:       ## remove local state, caches and the emulator
	$(MAKE) localstack-down
	rm -rf .lab $(foreach d,$(TF_DIRS),$(d)/.terraform) envs/bootstrap/terraform.tfstate*

.PHONY: help venv fmt validate test pytest tflint checkov check localstack-up localstack-down bootstrap apply-local plan-local verify-local idempotence drift drill-state-lock drill-forcenew drill-drift drill-moved drills destroy-local all-local clean
