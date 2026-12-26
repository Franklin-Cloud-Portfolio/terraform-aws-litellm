# LiteLLM on AWS

Design draft for a Terraform deployment. No resources are provisioned.

First milestone: define an ECS Fargate service in private subnets behind an HTTPS application load balancer. Pin the container by digest and reference AWS Secrets Manager for credentials. Plan networking and recurring costs before deploying. Later milestones include PostgreSQL, Redis, monitoring and teardown documentation.
