mock_provider "aws" {}
variables {
  provider_settings = { BEDROCK_MODEL = "bedrock/example", VERTEX_MODEL = "vertex_ai/example", VERTEX_PROJECT = "example", VERTEX_LOCATION = "us-central1", AZURE_MODEL = "azure/example", AZURE_API_BASE = "https://example.invalid", AZURE_API_VERSION = "2024-10-21" }
  app_subnet_ids    = ["subnet-00000001", "subnet-00000002"]
  security_group_id = "sg-00000002"
  target_group_arn  = "arn:aws:elasticloadbalancing:ca-central-1:123456789012:targetgroup/gateway/0123456789abcdef"
  role_arns         = { execution = "arn:aws:iam::123456789012:role/execution", task = "arn:aws:iam::123456789012:role/task" }
  secret_arn        = "arn:aws:secretsmanager:ca-central-1:123456789012:secret:gateway-Ab1234"
  image             = "registry.example.org/gateway@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
}
run "private_service" {
  assert {
    condition     = aws_cloudwatch_metric_alarm.cpu.threshold == 80 && aws_cloudwatch_metric_alarm.cpu.evaluation_periods == 5 && aws_cloudwatch_log_group.gateway.retention_in_days == 30 && one(jsondecode(aws_ecs_task_definition.gateway.container_definitions)).logConfiguration.logDriver == "awslogs"
    error_message = "Check alarm thresholds and log retention."
  }
  command = plan
  module { source = "./modules/ecs" }
  assert {
    condition = (
      !one(aws_ecs_service.gateway.network_configuration).assign_public_ip &&
      one(aws_ecs_service.gateway.network_configuration).subnets == toset(var.app_subnet_ids) &&
      one(aws_ecs_service.gateway.network_configuration).security_groups == toset([var.security_group_id]) &&
      one(aws_ecs_service.gateway.load_balancer).target_group_arn == var.target_group_arn &&
      one(aws_ecs_service.gateway.load_balancer).container_port == 4000 &&
      aws_ecs_service.gateway.launch_type == "FARGATE" &&
      aws_ecs_service.gateway.desired_count == 2 &&
      one(aws_ecs_service.gateway.deployment_circuit_breaker).rollback
    )
    error_message = "Check private Fargate placement, routing and rollback."
  }
}
run "runtime_secrets" {
  command = plan
  module { source = "./modules/ecs" }
  assert {
    condition = (
      aws_ecs_task_definition.gateway.execution_role_arn == var.role_arns.execution &&
      aws_ecs_task_definition.gateway.task_role_arn == var.role_arns.task &&
      alltrue([for c in jsondecode(aws_ecs_task_definition.gateway.container_definitions) :
        c.image == var.image && { for e in c.environment : e.name => e.value } == var.provider_settings &&
      { for s in c.secrets : s.name => s.valueFrom } == { for key in ["LITELLM_MASTER_KEY", "AZURE_API_KEY", "GENERIC_CLIENT_SECRET"] : key => "${var.secret_arn}:${key}::" }])
    )
    error_message = "Check role separation and JSON secret references."
  }
}
run "reject_tag" {
  command = plan
  module { source = "./modules/ecs" }
  variables { image = "registry.example.org/gateway:latest" }
  expect_failures = [var.image]
}
run "reject_shared_role" {
  command = plan
  module { source = "./modules/ecs" }
  variables { role_arns = { execution = "arn:aws:iam::123456789012:role/shared", task = "arn:aws:iam::123456789012:role/shared" } }
  expect_failures = [var.role_arns]
}
run "reject_duplicate_app_subnet" {
  command = plan
  module { source = "./modules/ecs" }
  variables { app_subnet_ids = ["subnet-00000001", "subnet-00000001"] }
  expect_failures = [var.app_subnet_ids]
}
