# LiteLLM on AWS · Terraform portfolio

A plan-only architecture for routing requests to Amazon Bedrock, Vertex AI and Azure OpenAI. [Explore the composition](examples/platform/main.tf) or [review the tests](tests). The repository root is a test harness. No AWS credentials or deployment steps are required.

```mermaid
flowchart TD
  C[Approved client range] -->|HTTPS 443| LB[Application Load Balancer]
  LB -->|HTTP 4000| ECS[Two private Fargate tasks]
  SM[Secrets Manager] -->|Execution role| ECS
  ECS --> CW[CloudWatch Logs]
  ECS --> CPU[CPU alarm] --> SNS[SNS topic]
  ECS -. PostgreSQL 5432 .-> DB[Multi-AZ RDS]
  ECS -. TLS 6379 .-> R[Redis replica group]
  ECS -. Native callback .-> S3[Private S3 bucket]
  ECS -. Controlled egress required .-> M[Bedrock / Vertex AI / Azure OpenAI]
```

Solid lines show infrastructure connections in the mock plan. Dotted lines need runtime configuration. Nothing here has been deployed to AWS.

## Reproduce the checks

Use Terraform 1.12.2. Initialization downloads the locked provider. All tests use plan mode with a mock AWS provider.

```sh
terraform fmt -check -recursive
terraform init -backend=false -lockfile=readonly
terraform validate
terraform test
```

| Design choice | What to review |
| --- | --- |
| [Network](modules/network) and [security](modules/security) | Two zones, separate edge, application and data route tables. Only edge has an internet route. Paired security group rules restrict service traffic. |
| [HTTPS](modules/alb) and [Fargate](modules/ecs) | TLS terminates at the ALB. IP targets use port 4000 and /health/readiness. Tasks use distinct roles, digest-pinned images and deployment rollback. |
| [Storage](modules/storage) | Encrypted PostgreSQL with managed administrator credentials and seven days of backups. Redis uses encryption and failover. The gateway secret has no populated version. |
| Observability | Container logs expire after 30 days. Five consecutive one-minute averages at or above 80% CPU notify an SNS topic with no subscribers. |
| [S3 example](gateway/s3-example.yaml) | Block public access, encrypt objects and expire after 14 days. The callback is excluded from the image and the task has no write grant. Use synthetic conversations for any future tests of prompt, response, metadata, token and cost capture. |

## Image integrity

Pull requests run Terraform checks. The optional **Verify and build LiteLLM locally** workflow sends the single base reference through the [image gate](https://github.com/Franklin-Cloud-Portfolio/container-image-security-gate). If the seven-day quarantine or registry check fails the build skips. Otherwise the runner passes the verified SHA-256 reference to Docker and builds without publishing. A local Docker build outside this workflow does not enforce the gate. The final ECS digest is a separate input.

## Runtime boundaries

The [Dockerfile](gateway/Dockerfile) copies [routing configuration](gateway/config.yaml) into the image. Only non-secret routing settings belong in Terraform. ECS references JSON fields for the administrator master key, Azure key and example OIDC client secret. SSO requires a configured identity provider, redirects and user authorization. The test inputs are fictional.

Before any live use, provide controlled outbound connectivity, scoped model access, Vertex identity federation and image pull permissions. Configure a separate database application user, TLS database connection and Redis authentication. Populate secrets outside Terraform. Verify LiteLLM health, routing and callback behavior against the selected version. Review retention and redaction before granting any log writes. A real deployment would incur ongoing compute, load balancer, storage and managed database charges.
