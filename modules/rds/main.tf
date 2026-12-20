# PostgreSQL in the isolated db tier. No password is ever in code or state: RDS generates the master password and keeps it in
# Secrets Manager (manage_master_user_password). A database replaced by mistake is the most expensive typo in Terraform, so
# the stateful settings are explicit and `make plan-guard` refuses any plan that deletes or replaces it.
variable "name" { type = string }
variable "vpc_id" { type = string }
variable "db_subnet_ids" { type = list(string) }
variable "allowed_security_group_ids" {
  description = "Security groups (the app tier) allowed to connect on 5432. Nothing else can."
  type        = list(string)
}
variable "instance_class" {
  type    = string
  default = "db.t4g.micro"
  validation {
    condition     = can(regex("^db\\.(t4g|t3|m7g|m6g|r7g|r6g)\\.", var.instance_class))
    error_message = "instance_class must be on the allowlist (db.t4g/t3/m7g/m6g/r7g/r6g families); see docs/adr/0003 (cost guardrails)."
  }
}
variable "allocated_storage_gb" {
  type    = number
  default = 20
}
variable "engine_version" {
  type    = string
  default = "17.5"
}
variable "multi_az" {
  type    = bool
  default = false
}
variable "backup_retention_days" {
  type    = number
  default = 7
  validation {
    condition     = var.backup_retention_days >= 1 && var.backup_retention_days <= 35
    error_message = "backup_retention_days must be between 1 and 35."
  }
}
variable "deletion_protection" {
  type    = bool
  default = true
}
variable "kms_key_arn" {
  type    = string
  default = null
}
variable "tags" {
  type    = map(string)
  default = {}
}

resource "aws_db_subnet_group" "this" {
  name       = var.name
  subnet_ids = var.db_subnet_ids
  tags       = var.tags
}

resource "aws_security_group" "db" {
  name        = "${var.name}-db"
  description = "PostgreSQL from the app tier only"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-db" })
}

# count, not for_each: on a first apply the app tier's security group id is not known yet, and for_each keys must be known
# at plan time. The LENGTH of the list is always known.
resource "aws_vpc_security_group_ingress_rule" "from_app" {
  count                        = length(var.allowed_security_group_ids)
  security_group_id            = aws_security_group.db.id
  referenced_security_group_id = var.allowed_security_group_ids[count.index]
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  description                  = "PostgreSQL from the app tier"
}

resource "aws_db_parameter_group" "this" {
  name   = var.name
  family = "postgres17"
  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }
  parameter {
    name  = "log_min_duration_statement"
    value = "500"
  }
  tags = var.tags
}

resource "aws_iam_role" "monitoring" {
  name = "${var.name}-rds-monitoring"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "monitoring.rds.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "monitoring" {
  role       = aws_iam_role.monitoring.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}

resource "aws_db_instance" "this" {
  identifier        = var.name # changing the identifier forces a NEW database
  engine            = "postgres"
  engine_version    = var.engine_version
  instance_class    = var.instance_class
  allocated_storage = var.allocated_storage_gb
  storage_type      = "gp3"

  storage_encrypted = true # changing this forces a NEW database
  kms_key_id        = var.kms_key_arn

  db_name                     = "app"
  username                    = "app_admin"
  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.db.id]
  parameter_group_name   = aws_db_parameter_group.this.name
  publicly_accessible    = false
  multi_az               = var.multi_az

  backup_retention_period             = var.backup_retention_days
  copy_tags_to_snapshot               = true
  deletion_protection                 = var.deletion_protection
  skip_final_snapshot                 = false
  final_snapshot_identifier           = "${var.name}-final"
  auto_minor_version_upgrade          = true
  iam_database_authentication_enabled = true
  performance_insights_enabled        = true
  performance_insights_kms_key_id     = var.kms_key_arn
  monitoring_interval                 = 60
  monitoring_role_arn                 = aws_iam_role.monitoring.arn
  enabled_cloudwatch_logs_exports     = ["postgresql", "upgrade"]
  apply_immediately                   = false # changes wait for the maintenance window unless someone chooses otherwise

  tags = var.tags
}

output "endpoint" { value = aws_db_instance.this.endpoint }
output "master_secret_arn" { value = aws_db_instance.this.master_user_secret[0].secret_arn }
output "security_group_id" { value = aws_security_group.db.id }
output "multi_az" { value = aws_db_instance.this.multi_az }
output "deletion_protection" { value = aws_db_instance.this.deletion_protection }
output "backup_retention_period" { value = aws_db_instance.this.backup_retention_period }
