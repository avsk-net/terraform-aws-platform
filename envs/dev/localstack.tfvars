# LocalStack Community: no RDS, ECR, ELBv2, Auto Scaling or Budgets, so those modules are switched off here.
# Real AWS runs with the defaults (everything on). Values are placeholders, not secrets.
localstack             = true
owner                  = "platform"
cost_center            = "lab"
state_bucket_name      = "platform-tfstate-local"
enable_registry        = false
enable_database        = false
enable_compute         = false
enable_cost_guardrails = false
encrypt_flow_logs      = false # LocalStack Community: CloudWatch Logs AssociateKmsKey is not implemented (501). Applied for real on AWS.
