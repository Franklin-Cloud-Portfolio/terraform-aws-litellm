variable "certificate_arn" { type = string }
variable "client_cidr" { type = string }
variable "image" { type = string }
variable "provider_settings" { type = map(string) }
module "network" {
  source = "../../modules/network"
}
module "storage" {
  source  = "../../modules/storage"
  subnets = module.network.subnet_ids.data
  groups  = module.security.group_ids
}
module "security" {
  source      = "../../modules/security"
  vpc_id      = module.network.vpc_id
  client_cidr = var.client_cidr
  secret_arn  = module.storage.secret
}
module "alb" {
  source            = "../../modules/alb"
  vpc_id            = module.network.vpc_id
  edge_subnet_ids   = module.network.subnet_ids.edge
  security_group_id = module.security.group_ids.alb
  certificate_arn   = var.certificate_arn
}
module "ecs" {
  source            = "../../modules/ecs"
  app_subnet_ids    = module.network.subnet_ids.app
  security_group_id = module.security.group_ids.ecs
  target_group_arn  = module.alb.target_group_arn
  role_arns         = module.security.role_arns
  secret_arn        = module.storage.secret
  image             = var.image
  provider_settings = var.provider_settings
}
resource "aws_iam_role_policy" "logs" {
  role = module.security.role_names.execution
  policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${module.ecs.log_group_arn}:*"
  }] })
}
output "service" { value = module.ecs.service_name }
