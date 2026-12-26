variable "zones" {
  type    = list(string)
  default = ["ca-central-1a", "ca-central-1b"]
  validation {
    condition     = length(distinct(var.zones)) == 2 && length(var.zones) == 2 && alltrue([for z in var.zones : trimspace(z) != ""])
    error_message = "Supply two distinct availability zones."
  }
}

variable "cidr" {
  type    = string
  default = "10.42.0.0/16"
  validation {
    condition     = can(cidrnetmask(var.cidr)) && endswith(var.cidr, "/16") && try(cidrsubnet(var.cidr, 0, 0) == var.cidr, false)
    error_message = "Use a canonical IPv4 /16 network."
  }
}

locals {
  # Leave gaps so adding a zone later need not move another tier.
  subnets = merge([for tier, offset in { edge = 0, app = 16, data = 32 } : {
    for i, az in var.zones : "${tier}-${i}" => {
      zone = az
      tier = tier
      cidr = cidrsubnet(var.cidr, 8, offset + i)
    }
  }]...)
}

resource "aws_vpc" "gateway" {
  cidr_block           = var.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "litellm" }
}

resource "aws_subnet" "tier" {
  for_each                = local.subnets
  vpc_id                  = aws_vpc.gateway.id
  availability_zone       = each.value.zone
  cidr_block              = each.value.cidr
  map_public_ip_on_launch = false
  tags                    = { Name = "litellm-${each.key}", Tier = each.value.tier }
}

resource "aws_internet_gateway" "edge" {
  vpc_id = aws_vpc.gateway.id
}

resource "aws_route_table" "tier" {
  for_each = toset(["edge", "app", "data"])
  vpc_id   = aws_vpc.gateway.id
  tags     = { Name = "litellm-${each.key}" }
}

resource "aws_route" "internet" {
  route_table_id         = aws_route_table.tier["edge"].id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.edge.id
}

resource "aws_route_table_association" "tier" {
  for_each       = local.subnets
  subnet_id      = aws_subnet.tier[each.key].id
  route_table_id = aws_route_table.tier[each.value.tier].id
}

output "vpc_id" { value = aws_vpc.gateway.id }
output "subnet_ids" {
  value = { for tier in keys(aws_route_table.tier) : tier => [for key, subnet in aws_subnet.tier : subnet.id if local.subnets[key].tier == tier] }
}
