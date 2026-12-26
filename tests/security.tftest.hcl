mock_provider "aws" {}
variables {
  vpc_id      = "vpc-0123456789abcdef0"
  client_cidr = "192.0.2.0/24"
  secret_arn  = "arn:aws:secretsmanager:ca-central-1:123456789012:secret:gateway-Ab1234"
}
override_resource {
  target          = aws_security_group.tier["alb"]
  override_during = plan
  values          = { id = "sg-00000001" }
}
override_resource {
  target          = aws_security_group.tier["ecs"]
  override_during = plan
  values          = { id = "sg-00000002" }
}
override_resource {
  target          = aws_security_group.tier["postgres"]
  override_during = plan
  values          = { id = "sg-00000003" }
}
override_resource {
  target          = aws_security_group.tier["redis"]
  override_during = plan
  values          = { id = "sg-00000004" }
}
override_resource {
  target          = aws_iam_role.ecs["execution"]
  override_during = plan
  values          = { name = "execution-role" }
}
run "traffic_matrix" {
  command = plan
  module { source = "./modules/security" }
  assert {
    condition     = alltrue([for r in [aws_vpc_security_group_ingress_rule.https] : r.security_group_id == "sg-00000001" && r.cidr_ipv4 == var.client_cidr && r.from_port == 443 && r.to_port == 443 && r.ip_protocol == "tcp"])
    error_message = "Restrict client traffic to ALB HTTPS."
  }
  assert {
    condition = length(aws_vpc_security_group_ingress_rule.path) == 3 && length(aws_vpc_security_group_egress_rule.path) == 3 && alltrue([for k, p in {
      gateway  = ["sg-00000001", "sg-00000002", 4000]
      postgres = ["sg-00000002", "sg-00000003", 5432]
      redis    = ["sg-00000002", "sg-00000004", 6379]
      } : aws_vpc_security_group_ingress_rule.path[k].security_group_id == p[1] && aws_vpc_security_group_ingress_rule.path[k].referenced_security_group_id == p[0] &&
      aws_vpc_security_group_egress_rule.path[k].security_group_id == p[0] && aws_vpc_security_group_egress_rule.path[k].referenced_security_group_id == p[1] &&
    alltrue([for r in [aws_vpc_security_group_ingress_rule.path[k], aws_vpc_security_group_egress_rule.path[k]] : r.ip_protocol == "tcp" && r.from_port == p[2] && r.to_port == p[2]])])
    error_message = "Check both directions of each allowed connection."
  }
}
run "role_boundaries" {
  command = plan
  module { source = "./modules/security" }
  assert {
    condition     = aws_iam_role_policy.inject.role == "execution-role" && jsondecode(aws_iam_role_policy.inject.policy).Statement == [{ Effect = "Allow", Action = "secretsmanager:GetSecretValue", Resource = var.secret_arn }]
    error_message = "Only the execution role should read the named secret."
  }
  assert {
    condition     = keys(aws_iam_role.ecs) == ["execution", "task"] && alltrue([for role in aws_iam_role.ecs : jsondecode(role.assume_role_policy).Statement[0].Principal.Service == "ecs-tasks.amazonaws.com" && jsondecode(role.assume_role_policy).Statement[0].Condition.StringEquals["aws:SourceAccount"] == "123456789012"])
    error_message = "Both roles need account-scoped ECS trust."
  }
}
run "reject_public_access" {
  command = plan
  module { source = "./modules/security" }
  variables { client_cidr = "0.0.0.0/0" }
  expect_failures = [var.client_cidr]
}
run "reject_wildcard_secret" {
  command = plan
  module { source = "./modules/security" }
  variables { secret_arn = "arn:aws:secretsmanager:ca-central-1:123456789012:secret:*" }
  expect_failures = [var.secret_arn]
}
