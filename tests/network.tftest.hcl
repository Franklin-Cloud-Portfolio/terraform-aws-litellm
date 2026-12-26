mock_provider "aws" {}

run "two_zone_layout" {
  command = plan
  module { source = "./modules/network" }
  assert {
    condition     = length(distinct([for s in aws_subnet.tier : s.cidr_block])) == 6 && alltrue([for tier in ["edge", "app", "data"] : length(distinct([for s in aws_subnet.tier : s.availability_zone if s.tags.Tier == tier])) == 2])
    error_message = "Each tier needs two zones and distinct /24s."
  }
  assert {
    condition     = alltrue([for s in aws_subnet.tier : !s.map_public_ip_on_launch]) && length(aws_route_table_association.tier) == 6
    error_message = "Each subnet needs explicit routing and public IP assignment disabled."
  }
}
run "custom_range" {
  command = plan
  module { source = "./modules/network" }
  variables { cidr = "172.20.0.0/16" }
  assert {
    condition     = aws_subnet.tier["data-1"].cidr_block == "172.20.33.0/24" && aws_subnet.tier["app-0"].cidr_block == "172.20.16.0/24"
    error_message = "Tier offsets changed."
  }
}
run "reject_duplicate_zones" {
  command = plan
  module { source = "./modules/network" }
  variables { zones = ["ca-central-1a", "ca-central-1a"] }
  expect_failures = [var.zones]
}
run "reject_host_bits" {
  command = plan
  module { source = "./modules/network" }
  variables { cidr = "10.42.1.0/16" }
  expect_failures = [var.cidr]
}

run "edge_routing" {
  command = plan
  module { source = "./modules/network" }
  override_resource {
    target          = aws_route_table.tier["edge"]
    override_during = plan
    values          = { id = "rtb-00000000000000001" }
  }
  override_resource {
    target          = aws_route_table.tier["app"]
    override_during = plan
    values          = { id = "rtb-00000000000000002" }
  }
  override_resource {
    target          = aws_route_table.tier["data"]
    override_during = plan
    values          = { id = "rtb-00000000000000003" }
  }
  assert {
    condition     = aws_route.internet.route_table_id == "rtb-00000000000000001" && aws_route.internet.destination_cidr_block == "0.0.0.0/0" && alltrue([for k, a in aws_route_table_association.tier : a.route_table_id == aws_route_table.tier[split("-", k)[0]].id])
    error_message = "The default route must target the edge table and each subnet must use its own tier's table."
  }
}
