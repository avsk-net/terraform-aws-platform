provider "aws" {
  region                      = var.region
  skip_credentials_validation = var.localstack
  skip_requesting_account_id  = var.localstack
  skip_metadata_api_check     = var.localstack
  s3_use_path_style           = var.localstack
  # The tagging policy, enforced at the provider: every taggable resource gets these, and scripts/check-tags.py proves it on the plan.
  default_tags { tags = local.tags }
}

locals {
  env  = "prod"
  name = "platform-${local.env}"
  azs  = var.availability_zones
  tags = {
    Environment = local.env
    Owner       = var.owner
    CostCenter  = var.cost_center
    ManagedBy   = "terraform"
    Repository  = "avsk-net/terraform-aws-platform"
  }
}

module "vpc" {
  source             = "../../modules/vpc"
  name               = local.name
  cidr_block         = "10.20.0.0/16"
  azs                = local.azs
  encrypt_flow_logs  = var.encrypt_flow_logs
  single_nat_gateway = false # prod: one NAT per AZ, so an AZ outage does not cut the other AZs off from the internet
}

# A stateful resource that LocalStack CAN apply, so the guards against replacing state-bearing resources are exercised on a
# real plan. Renaming `bucket` forces replacement: that is the lab's stand-in for the RDS ForceNew case (docs/runbooks).
resource "aws_s3_bucket" "artifacts" {
  bucket = "${local.name}-${var.artifacts_bucket_suffix}"
}

module "data_key" {
  source      = "../../modules/kms-key"
  name        = "${local.name}-data"
  description = "${local.name}: RDS, ECR and artifacts at rest"
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = module.data_key.key_arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    id     = "expire-old-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration { noncurrent_days = 30 }
    abort_incomplete_multipart_upload { days_after_initiation = 7 }
  }
}

resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket                  = aws_s3_bucket.artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

module "ci_roles" {
  count                = var.enable_ci_roles ? 1 : 0
  source               = "../../modules/iam-oidc"
  github_repository    = var.github_repository
  apply_environments   = [local.env]
  state_bucket_arn     = "arn:aws:s3:::${var.state_bucket_name}"
  role_name_prefix     = local.name
  create_oidc_provider = var.create_oidc_provider
}

module "registry" {
  count       = var.enable_registry ? 1 : 0
  source      = "../../modules/ecr"
  name        = "${local.name}/app"
  kms_key_arn = module.data_key.key_arn
}

module "compute" {
  count             = var.enable_compute ? 1 : 0
  source            = "../../modules/alb-asg"
  name              = local.name
  vpc_id            = module.vpc.vpc_id
  public_subnet_ids = module.vpc.public_subnet_ids
  app_subnet_ids    = module.vpc.app_subnet_ids
  certificate_arn   = var.certificate_arn
  tags              = local.tags # propagated to the instances the Auto Scaling group launches
  instance_type     = "m7g.large"
  min_size          = 3
  max_size          = 6
  desired_capacity  = 3
}

module "database" {
  count                      = var.enable_database && var.enable_compute ? 1 : 0
  source                     = "../../modules/rds"
  name                       = local.name
  vpc_id                     = module.vpc.vpc_id
  db_subnet_ids              = module.vpc.db_subnet_ids
  allowed_security_group_ids = [module.compute[0].app_security_group_id]
  kms_key_arn                = module.data_key.key_arn
  instance_class             = "db.m7g.large"
  allocated_storage_gb       = 100
  multi_az                   = true
  backup_retention_days      = 14
  deletion_protection        = true
}

module "cost" {
  count               = var.enable_cost_guardrails ? 1 : 0
  source              = "../../modules/cost-guardrails"
  name                = local.name
  monthly_limit_usd   = 800
  notification_emails = var.budget_emails
}
