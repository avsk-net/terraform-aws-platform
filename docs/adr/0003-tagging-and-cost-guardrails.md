# ADR 0003: Tagging policy and cost guardrails

Status: accepted.

## Tagging policy
Mandatory on every taggable resource: `Environment`, `Owner`, `CostCenter`, `ManagedBy`, plus `Repository`.
- **Set at the provider** (`default_tags` in each environment): no module has to remember them, and a new resource type is tagged without code changes.
- **Required at the input**: `owner` and `cost_center` are variables with validation that rejects empty values, so an environment cannot be planned without them.
- **Proved on the plan**: `scripts/check_plan.py` reads `terraform show -json` and fails if any taggable resource's `tags_all` lacks a mandatory tag, and `scripts/verify_local.py` checks the tags on the
  resource that actually exists in LocalStack. Gaps default_tags cannot cover (instances launched by an Auto Scaling group) are handled explicitly.

## Cost guardrails
- **Budget** (`modules/cost-guardrails`): monthly limit with alerts at 80% and 100% of **actual** spend and 100% of **forecast** spend. The forecast alert is the one that leaves time to act. Validation rejects a limit above 5000 USD
  and an empty recipient list ("a budget nobody is told about is not a guardrail").
- **Allowlists in code**: instance and DB classes and Auto Scaling `max_size` have validations, so a typo such as `p5.48xlarge` or `max_size = 100` fails at plan time instead of on the invoice.
- **Environment shape**: dev uses one NAT gateway (about 32 USD per month each plus data), prod one per AZ. That choice is the largest fixed cost line and is visible in `envs/*/main.tf`.
- The budget resource is **not applied** in the lab (LocalStack Community has no Budgets): validated, Checkov-scanned and mock-tested only.

## Consequences
- Allowlists need maintenance: a new instance family needs a reviewed change to the validation.
- Tags help allocate cost only if the account has them activated as cost allocation tags (an organisation setting, not code).
