mock_provider "aws" {}
variables { name = "platform-dev/app" }

run "tags_are_immutable_and_images_are_scanned" {
  command = plan
  assert {
    condition     = aws_ecr_repository.this.image_tag_mutability == "IMMUTABLE"
    error_message = "mutable tags let a deployed tag change under you"
  }
  assert {
    condition     = aws_ecr_repository.this.image_scanning_configuration[0].scan_on_push
    error_message = "scan_on_push must be on"
  }
  assert {
    condition     = aws_ecr_repository.this.force_delete == false
    error_message = "force_delete would delete a repository that still holds images"
  }
}

run "uses_the_managed_key_unless_given_a_cmk" {
  command = plan
  assert {
    condition     = aws_ecr_repository.this.encryption_configuration[0].encryption_type == "AES256"
    error_message = "default encryption should be AES256"
  }
}

run "uses_kms_when_a_key_is_given" {
  command = plan
  variables { kms_key_arn = "arn:aws:kms:eu-west-1:123456789012:key/abc" }
  assert {
    condition     = aws_ecr_repository.this.encryption_configuration[0].encryption_type == "KMS"
    error_message = "a kms_key_arn must switch encryption to KMS"
  }
}

run "lifecycle_expires_untagged_and_old_images" {
  command = plan
  assert {
    condition     = length(jsondecode(aws_ecr_lifecycle_policy.this.policy).rules) == 2
    error_message = "expected two lifecycle rules: untagged after 7 days, keep the last N"
  }
}
