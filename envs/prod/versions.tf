terraform {
  required_version = ">= 1.14"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }
  # Bucket, key and region come from -backend-config (backend/*.hcl), so the same code runs against real S3 and LocalStack.
  backend "s3" {}
}
