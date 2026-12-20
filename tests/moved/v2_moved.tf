# Version 2 WITH moved blocks: Terraform is told the resources only changed address.
terraform {
  required_version = ">= 1.14"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.75" }
  }
}
variable "bucket_name" { type = string }
provider "aws" {
  region                      = "eu-west-1"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  s3_use_path_style           = true
}
module "storage" {
  source      = "./storage"
  bucket_name = var.bucket_name
}
moved {
  from = aws_s3_bucket.data
  to   = module.storage.aws_s3_bucket.data
}
moved {
  from = aws_s3_bucket_versioning.data
  to   = module.storage.aws_s3_bucket_versioning.data
}
