variable "app_subnet_ids" {
  type = list(string)
  validation {
    condition     = length(var.app_subnet_ids) == 2 && length(distinct(var.app_subnet_ids)) == 2
    error_message = "Provide two distinct private app subnets."
  }
}
variable "security_group_id" { type = string }
variable "target_group_arn" { type = string }
variable "role_arns" {
  type = object({ execution = string, task = string })
  validation {
    condition     = var.role_arns.execution != var.role_arns.task
    error_message = "Use separate task and execution roles."
  }
}
variable "secret_arn" {
  type = string
  validation {
    condition     = can(regex("^arn:aws:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:[a-zA-Z0-9/_+=.@-]+-[a-zA-Z0-9]{6}$", var.secret_arn))
    error_message = "Supply the full ARN of the gateway JSON secret."
  }
}
variable "image" {
  type = string
  validation {
    condition     = can(regex("^[a-z0-9.-]+/[a-z0-9._/-]+@sha256:[0-9a-f]{64}$", var.image))
    error_message = "Pin the built gateway image by SHA-256 digest."
  }
}

resource "aws_ecs_cluster" "gateway" {
  name = "litellm"
}

resource "aws_ecs_task_definition" "gateway" {
  family                   = "litellm"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "1024"
  memory                   = "2048"
  execution_role_arn       = var.role_arns.execution
  task_role_arn            = var.role_arns.task
  container_definitions = jsonencode([{
    name             = "gateway"
    image            = var.image
    essential        = true
    logConfiguration = { logDriver = "awslogs", options = { "awslogs-group" = aws_cloudwatch_log_group.gateway.name, "awslogs-region" = var.region, "awslogs-stream-prefix" = "gateway" } }
    portMappings     = [{ containerPort = 4000, protocol = "tcp" }]
    environment      = [for name, value in var.provider_settings : { name = name, value = value }]
    secrets = [for key in ["LITELLM_MASTER_KEY", "AZURE_API_KEY", "GENERIC_CLIENT_SECRET"] : {
      name      = key
      valueFrom = "${var.secret_arn}:${key}::"
    }]
  }])
}

resource "aws_ecs_service" "gateway" {
  name                              = "litellm"
  cluster                           = aws_ecs_cluster.gateway.arn
  task_definition                   = aws_ecs_task_definition.gateway.arn
  desired_count                     = 2
  launch_type                       = "FARGATE"
  platform_version                  = "1.4.0"
  health_check_grace_period_seconds = 120
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  network_configuration {
    subnets          = var.app_subnet_ids
    security_groups  = [var.security_group_id]
    assign_public_ip = false
  }
  load_balancer {
    target_group_arn = var.target_group_arn
    container_name   = "gateway"
    container_port   = 4000
  }
}
output "service_name" { value = aws_ecs_service.gateway.name }

variable "provider_settings" {
  description = "Non-secret routing values. Model IDs include their provider prefix."
  type = object({
    BEDROCK_MODEL     = string
    VERTEX_MODEL      = string
    VERTEX_PROJECT    = string
    VERTEX_LOCATION   = string
    AZURE_MODEL       = string
    AZURE_API_BASE    = string
    AZURE_API_VERSION = string
  })
}

variable "region" {
  type    = string
  default = "ca-central-1"
}
resource "aws_cloudwatch_log_group" "gateway" {
  name              = "/ecs/litellm"
  retention_in_days = 30
}
resource "aws_sns_topic" "alerts" { name = "litellm-alerts" }
resource "aws_cloudwatch_metric_alarm" "cpu" {
  alarm_name          = "litellm-sustained-cpu"
  namespace           = "AWS/ECS"
  metric_name         = "CPUUtilization"
  statistic           = "Average"
  period              = 60
  evaluation_periods  = 5
  threshold           = 80
  comparison_operator = "GreaterThanOrEqualToThreshold"
  dimensions          = { ClusterName = aws_ecs_cluster.gateway.name, ServiceName = aws_ecs_service.gateway.name }
  alarm_actions       = [aws_sns_topic.alerts.arn]
}
output "log_group_arn" { value = aws_cloudwatch_log_group.gateway.arn }
