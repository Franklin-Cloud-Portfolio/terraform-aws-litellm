# LiteLLM on AWS

A Terraform design exercise for a private LiteLLM gateway behind an HTTPS load balancer. The root directory is a test harness with no deployed stack. The network, security and load balancer modules are tested independently.

## Network layout

```mermaid
flowchart TD
  IGW[Internet gateway] --- E[Edge route table]
  E --- A[Edge A · 10.42.0.0/24]
  E --- B[Edge B · 10.42.1.0/24]
  P[Application route table] --- C[App A · 10.42.16.0/24]
  P --- D[App B · 10.42.17.0/24]
  Q[Data route table] --- F[Data A · 10.42.32.0/24]
  Q --- G[Data B · 10.42.33.0/24]
```

Each tier spans two availability zones in the same VPC. Only the edge table has an internet gateway route. All subnets disable automatic public IPv4 assignment. VPC local routes still permit inter-tier routing, so workload security groups will be needed to restrict traffic.

The module accepts a canonical IPv4 /16 and an ordered pair of zones. It returns the VPC ID and subnet IDs grouped by tier. Keep zone order stable to avoid moving existing subnets.

## Run the checks

Use Terraform 1.12.2. Initialization downloads the locked AWS provider. Tests use a mock provider and plan mode. No AWS account or credentials are needed.

```sh
terraform fmt -check -recursive
terraform init -backend=false -lockfile=readonly
terraform validate
terraform test
```

Network tests cover zone distribution, custom addressing, duplicate zones, invalid network boundaries and route table associations. Mock tests cannot verify live reachability or AWS service availability.

## Next design decisions

- **Application** — Connect private ECS Fargate tasks to the ALB using a digest-pinned LiteLLM image and the ECS security group.
- **Egress** — Decide between private endpoints for supported AWS services and controlled outbound access for external model APIs. The app tier currently has no internet egress.
- **Data** — Add encrypted PostgreSQL and Redis, Secrets Manager references and operational logging.

The workflow has read-only repository permissions and no deployment step. Running the network module independently against AWS would require separate review and may incur charges.

## Security boundaries

The security module takes a VPC ID, one approved IPv4 client range and the full ARN of a gateway secret. It exports group IDs and role ARNs for later integration.

| Initiator | Destination | TCP port |
| --- | --- | --- |
| Approved client CIDR | Load balancer | 443 |
| Load balancer | LiteLLM task | 4000 |
| LiteLLM task | PostgreSQL | 5432 |
| LiteLLM task | Redis | 6379 |

Internal connections use paired outbound and inbound security group references. Return traffic is stateful. The module rejects a /0 client range. Review the size of any narrower range before use.

The ECS execution role can read one secret for startup injection. The task role has no permissions assigned. Trust assumes ECS and the secret share an AWS account and region in the commercial partition. Tests use fictional identifiers and never read secret values.

This design still needs outbound connectivity for startup and model calls, plus permissions for image pulls and logging as appropriate. Customer-managed encryption keys would require scoped KMS permissions. The tests check Terraform plans only.

## HTTPS entry point

The internet-facing Application Load Balancer accepts HTTPS on port 443 from the client range allowed by the security module. TLS 1.2 and 1.3 terminate at the listener. There is no port 80 listener. The idle timeout allows 180 seconds between data transfers for long model requests.

```mermaid
flowchart LR
  Client[Approved client] -->|HTTPS 443| ALB[Application Load Balancer]
  ALB -->|HTTP 4000| Tasks[Private LiteLLM task IPs]
```

### Module connections

| Input | Intended source |
| --- | --- |
| vpc_id | module.network.vpc_id |
| edge_subnet_ids | module.network.subnet_ids.edge |
| security_group_id | module.security.group_ids.alb |
| certificate_arn | An issued ACM certificate in the load balancer region |

Use the target_group_arn output when registering the ECS service. The listener must exist before registration. The module also returns dns_name and listener_arn.

The mock plans verify the listener, forwarding rule and IP target group. They reject duplicate subnet IDs and malformed certificate ARNs. They cannot verify actual zone placement, certificate issuance, domain coverage or live health responses. The chosen LiteLLM image must return HTTP 200 on /health/readiness without credentials for the ALB probe. Review whether to restrict client access to health endpoints before deployment.
