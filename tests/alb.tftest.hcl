mock_provider "aws" {}
variables {
  vpc_id            = "vpc-0123456789abcdef0"
  security_group_id = "sg-0123456789abcdef0"
  edge_subnet_ids   = ["subnet-00000001", "subnet-00000002"]
  certificate_arn   = "arn:aws:acm:ca-central-1:123456789012:certificate/12345678-abcd-1234-abcd-123456789012"
}
run "edge_and_listener" {
  command = plan
  module { source = "./modules/alb" }
  override_resource {
    target          = aws_lb.gateway
    override_during = plan
    values          = { arn = "arn:aws:elasticloadbalancing:ca-central-1:123456789012:loadbalancer/app/gateway/0123456789abcdef" }
  }
  override_resource {
    target          = aws_lb_target_group.gateway
    override_during = plan
    values          = { arn = "arn:aws:elasticloadbalancing:ca-central-1:123456789012:targetgroup/gateway/0123456789abcdef" }
  }
  assert {
    condition = (
      aws_lb.gateway.load_balancer_type == "application" && !aws_lb.gateway.internal &&
      aws_lb.gateway.subnets == toset(var.edge_subnet_ids) &&
      aws_lb.gateway.security_groups == toset([var.security_group_id]) &&
      aws_lb.gateway.drop_invalid_header_fields
    )
    error_message = "Use both edge subnets and only the supplied ALB group."
  }
  assert {
    condition = (
      aws_lb_listener.https.load_balancer_arn == aws_lb.gateway.arn &&
      aws_lb_listener.https.protocol == "HTTPS" && aws_lb_listener.https.port == 443 &&
      aws_lb_listener.https.certificate_arn == var.certificate_arn &&
      aws_lb_listener.https.ssl_policy == "ELBSecurityPolicy-TLS13-1-2-2021-06" &&
      one(aws_lb_listener.https.default_action).type == "forward" &&
      one(aws_lb_listener.https.default_action).target_group_arn == aws_lb_target_group.gateway.arn
    )
    error_message = "Forward HTTPS traffic to the gateway with TLS 1.2 or 1.3."
  }
}
run "fargate_readiness" {
  command = plan
  module { source = "./modules/alb" }
  assert {
    condition = (
      aws_lb_target_group.gateway.vpc_id == var.vpc_id &&
      aws_lb_target_group.gateway.target_type == "ip" &&
      aws_lb_target_group.gateway.protocol == "HTTP" && aws_lb_target_group.gateway.port == 4000 &&
      one(aws_lb_target_group.gateway.health_check).enabled &&
      one(aws_lb_target_group.gateway.health_check).path == "/health/readiness" &&
      one(aws_lb_target_group.gateway.health_check).matcher == "200" &&
      one(aws_lb_target_group.gateway.health_check).port == "traffic-port"
    )
    error_message = "Check LiteLLM readiness on each task IP and traffic port."
  }
}
run "reject_duplicate_subnets" {
  command = plan
  module { source = "./modules/alb" }
  variables { edge_subnet_ids = ["subnet-00000001", "subnet-00000001"] }
  expect_failures = [var.edge_subnet_ids]
}
run "reject_invalid_certificate" {
  command = plan
  module { source = "./modules/alb" }
  variables { certificate_arn = "arn:aws:acm:ca-central-1:123456789012:certificate/*" }
  expect_failures = [var.certificate_arn]
}
