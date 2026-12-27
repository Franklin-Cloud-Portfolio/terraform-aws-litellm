variable "vpc_id" { type = string }
variable "client_cidr" {
  type = string
  validation {
    condition     = try(cidrsubnet(var.client_cidr, 0, 0) == var.client_cidr && cidrnetmask(var.client_cidr) != "0.0.0.0", false)
    error_message = "Specify a canonical IPv4 client range narrower than /0."
  }
}
variable "secret_arn" {
  type = string
  validation {
    condition     = can(regex("^arn:aws:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:[a-zA-Z0-9/_+=.@-]+-[a-zA-Z0-9]{6}$", var.secret_arn))
    error_message = "Supply a complete Secrets Manager ARN including the generated suffix, without wildcards."
  }
}

locals {
  paths = {
    gateway  = { src = "alb", dst = "ecs", port = 4000 }
    postgres = { src = "ecs", dst = "postgres", port = 5432 }
    redis    = { src = "ecs", dst = "redis", port = 6379 }
  }
  region  = try(split(":", var.secret_arn)[3], "")
  account = try(split(":", var.secret_arn)[4], "")
}

resource "aws_security_group" "tier" {
  for_each    = toset(["alb", "ecs", "postgres", "redis"])
  name_prefix = "litellm-${each.key}-"
  vpc_id      = var.vpc_id
  description = "LiteLLM ${each.key} traffic"
}
resource "aws_vpc_security_group_ingress_rule" "https" {
  security_group_id = aws_security_group.tier["alb"].id
  cidr_ipv4         = var.client_cidr
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_ingress_rule" "path" {
  for_each                     = local.paths
  security_group_id            = aws_security_group.tier[each.value.dst].id
  referenced_security_group_id = aws_security_group.tier[each.value.src].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}

resource "aws_vpc_security_group_egress_rule" "path" {
  for_each                     = local.paths
  security_group_id            = aws_security_group.tier[each.value.src].id
  referenced_security_group_id = aws_security_group.tier[each.value.dst].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}

resource "aws_iam_role" "ecs" {
  for_each    = toset(["execution", "task"])
  name_prefix = "litellm-${each.key}-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account }
        ArnLike      = { "aws:SourceArn" = "arn:aws:ecs:${local.region}:${local.account}:*" }
      }
    }]
  })
}

resource "aws_iam_role_policy" "inject" {
  role = aws_iam_role.ecs["execution"].name
  name = "ReadGatewaySecret"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = var.secret_arn
    }]
  })
}

output "group_ids" { value = { for k, g in aws_security_group.tier : k => g.id } }
output "role_arns" { value = { for k, r in aws_iam_role.ecs : k => r.arn } }

output "role_names" { value = { for k, r in aws_iam_role.ecs : k => r.name } }
