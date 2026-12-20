# Bootstrap: creates the S3 bucket that holds the state of every other environment. It is the one root that cannot store its
# own state in that bucket yet, so it uses LOCAL state (kept out of Git); after the first apply you may migrate it with
# `terraform init -migrate-state` once the bucket exists. See docs/adr/0001-state-strategy.md.
terraform {
  required_version = ">= 1.14"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }
}

variable "region" {
  type    = string
  default = "eu-west-1"
}
variable "state_bucket_name" { type = string }
variable "localstack" {
  description = "True when pointed at LocalStack (AWS_ENDPOINT_URL set): skips checks that need real AWS."
  type        = bool
  default     = false
}

provider "aws" {
  region                      = var.region
  skip_credentials_validation = var.localstack
  skip_requesting_account_id  = var.localstack
  skip_metadata_api_check     = var.localstack
  s3_use_path_style           = var.localstack
  default_tags {
    tags = {
      Environment = "shared"
      Owner       = "platform"
      CostCenter  = "platform"
      ManagedBy   = "terraform"
      Repository  = "avsk-net/terraform-aws-platform"
    }
  }
}

module "state" {
  source      = "../../modules/state-bucket"
  bucket_name = var.state_bucket_name
}

output "state_bucket_name" { value = module.state.bucket_name }
output "state_bucket_arn" { value = module.state.bucket_arn }
