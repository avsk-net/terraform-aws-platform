mock_provider "aws" {
  mock_data "aws_ssm_parameter" {
    defaults = { value = "ami-0123456789abcdef0" }
  }
}
variables {
  name              = "platform-dev"
  vpc_id            = "vpc-123"
  public_subnet_ids = ["subnet-p1", "subnet-p2"]
  app_subnet_ids    = ["subnet-a1", "subnet-a2"]
  certificate_arn   = "arn:aws:acm:eu-west-1:123456789012:certificate/abc"
}

run "instances_require_imdsv2_and_encrypted_disks" {
  command = plan
  assert {
    condition     = aws_launch_template.app.metadata_options[0].http_tokens == "required"
    error_message = "IMDSv2 must be required"
  }
  assert {
    condition     = alltrue([for b in aws_launch_template.app.block_device_mappings : b.ebs[0].encrypted == "true"])
    error_message = "every EBS volume must be encrypted"
  }
}

run "http_only_redirects_and_https_uses_a_modern_policy" {
  command = plan
  assert {
    condition     = aws_lb_listener.http_redirect.default_action[0].type == "redirect" && aws_lb_listener.http_redirect.default_action[0].redirect[0].status_code == "HTTP_301"
    error_message = "port 80 must only redirect to HTTPS"
  }
  assert {
    condition     = aws_lb_listener.https.ssl_policy == "ELBSecurityPolicy-TLS13-1-2-2021-06"
    error_message = "HTTPS must use the TLS 1.3/1.2 policy"
  }
}

run "the_app_tier_only_accepts_the_load_balancer" {
  command = plan
  assert {
    condition     = aws_vpc_security_group_ingress_rule.app_from_alb.cidr_ipv4 == null && aws_vpc_security_group_ingress_rule.app_from_alb.from_port == 8080
    error_message = "the app security group must accept only the ALB's security group, on the app port"
  }
}

run "load_balancer_hardening" {
  command = plan
  assert {
    condition     = aws_lb.this.drop_invalid_header_fields && aws_lb.this.enable_deletion_protection
    error_message = "drop_invalid_header_fields and deletion protection must be on"
  }
}

run "the_group_health_checks_through_the_load_balancer" {
  command = plan
  assert {
    condition     = aws_autoscaling_group.app.health_check_type == "ELB"
    error_message = "ELB health checks replace instances that fail the app check, not only the EC2 check"
  }
}

run "rejects_an_instance_type_off_the_allowlist" {
  command = plan
  variables { instance_type = "p5.48xlarge" }
  expect_failures = [var.instance_type]
}

run "rejects_a_runaway_max_size" {
  command = plan
  variables { max_size = 100 }
  expect_failures = [var.max_size]
}

run "tags_propagate_to_the_instances_the_group_launches" {
  command = plan
  variables { tags = { Environment = "dev", Owner = "platform" } }
  assert {
    condition     = length([for t in aws_autoscaling_group.app.tag : t if t.propagate_at_launch]) == 3
    error_message = "Environment, Owner and Name must all propagate at launch"
  }
}
