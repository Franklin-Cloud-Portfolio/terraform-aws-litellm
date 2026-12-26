variable "vpc_id" { type = string }
variable "security_group_id" { type = string }
variable "edge_subnet_ids" {
  type = list(string)
  validation {
    condition     = length(var.edge_subnet_ids) == 2 && length(distinct(var.edge_subnet_ids)) == 2 && alltrue([for id in var.edge_subnet_ids : can(regex("^subnet-([0-9a-f]{8}|[0-9a-f]{17})$", id))])
    error_message = "Provide two distinct edge subnet IDs, one per availability zone."
  }
}
variable "certificate_arn" {
  type = string
  validation {
    condition     = can(regex("^arn:aws:acm:[a-z]+(-[a-z]+)+-[0-9]+:[0-9]{12}:certificate/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$", var.certificate_arn))
    error_message = "Provide a full ACM certificate ARN in the commercial AWS partition."
  }
}

resource "aws_lb" "gateway" {
  load_balancer_type         = "application"
  internal                   = false
  subnets                    = var.edge_subnet_ids
  security_groups            = [var.security_group_id]
  drop_invalid_header_fields = true
  idle_timeout               = 180
}

resource "aws_lb_target_group" "gateway" {
  vpc_id      = var.vpc_id
  target_type = "ip"
  protocol    = "HTTP"
  port        = 4000
  health_check {
    enabled             = true
    protocol            = "HTTP"
    port                = "traffic-port"
    path                = "/health/readiness"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.gateway.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.certificate_arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.gateway.arn
  }
}

output "dns_name" { value = aws_lb.gateway.dns_name }
output "listener_arn" { value = aws_lb_listener.https.arn }
output "target_group_arn" {
  value      = aws_lb_target_group.gateway.arn
  depends_on = [aws_lb_listener.https]
}
