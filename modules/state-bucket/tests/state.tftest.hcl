mock_provider "aws" {}
variables { bucket_name = "platform-tfstate-test" }

run "state_is_versioned_encrypted_and_private" {
  command = plan
  assert {
    condition     = aws_s3_bucket_versioning.state.versioning_configuration[0].status == "Enabled"
    error_message = "versioning is the undo button for a bad state write"
  }
  assert {
    condition     = anytrue([for r in aws_s3_bucket_server_side_encryption_configuration.state.rule : anytrue([for d in r.apply_server_side_encryption_by_default : d.sse_algorithm == "aws:kms"])])
    error_message = "state must be encrypted with KMS"
  }
  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.state.block_public_acls, aws_s3_bucket_public_access_block.state.block_public_policy,
      aws_s3_bucket_public_access_block.state.ignore_public_acls, aws_s3_bucket_public_access_block.state.restrict_public_buckets,
    ])
    error_message = "all four public access blocks must be on"
  }
}

run "plain_http_is_denied" {
  # the policy embeds the bucket ARN, which is unknown until apply: a mock apply makes it known
  command = apply
  assert {
    condition     = strcontains(aws_s3_bucket_policy.tls_only.policy, "aws:SecureTransport")
    error_message = "the bucket policy must deny non-TLS requests"
  }
}

run "rejects_an_invalid_bucket_name" {
  command = plan
  variables { bucket_name = "BAD_NAME" }
  expect_failures = [var.bucket_name]
}
