# S3 backend settings for LocalStack. The credentials are LocalStack's throw-away "test"/"test", not secrets.
bucket                      = "platform-tfstate-local"
region                      = "eu-west-1"
use_lockfile                = true # native S3 locking: a <key>.tflock object, no DynamoDB table
use_path_style              = true
skip_credentials_validation = true
skip_requesting_account_id  = true
skip_metadata_api_check     = true
skip_region_validation      = true
access_key                  = "test"
secret_key                  = "test"
endpoints                   = { s3 = "http://localhost:14566" }
