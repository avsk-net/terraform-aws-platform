mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
}
variables { name = "platform-dev-data" }

run "rotation_is_on_and_deletion_has_a_grace_period" {
  command = plan
  assert {
    condition     = aws_kms_key.this.enable_key_rotation && aws_kms_key.this.deletion_window_in_days == 30
    error_message = "rotate yearly and keep a 30-day recovery window"
  }
}
