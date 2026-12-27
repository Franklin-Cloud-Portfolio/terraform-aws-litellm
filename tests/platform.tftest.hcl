mock_provider "aws" {}
run "storage_controls" {
  command = plan
  module { source = "./modules/storage" }
  variables {
    subnets = ["subnet-00000001", "subnet-00000002"]
    groups  = { postgres = "sg-00000001", redis = "sg-00000002" }
  }
  assert {
    condition     = aws_db_instance.db.storage_encrypted && !aws_db_instance.db.publicly_accessible && aws_db_instance.db.manage_master_user_password && aws_db_instance.db.multi_az && aws_db_instance.db.backup_retention_period >= 7
    error_message = "Require private encrypted PostgreSQL with managed credentials and backups."
  }
  assert {
    condition     = aws_elasticache_replication_group.cache.transit_encryption_enabled && aws_elasticache_replication_group.cache.at_rest_encryption_enabled && aws_elasticache_replication_group.cache.automatic_failover_enabled
    error_message = "Protect cache traffic, disks and availability."
  }
  assert {
    condition     = aws_s3_bucket_public_access_block.logs.block_public_acls && aws_s3_bucket_public_access_block.logs.ignore_public_acls && aws_s3_bucket_public_access_block.logs.block_public_policy && aws_s3_bucket_public_access_block.logs.restrict_public_buckets && one(one(aws_s3_bucket_lifecycle_configuration.logs.rule).expiration).days == 14 && one(one(aws_s3_bucket_server_side_encryption_configuration.logs.rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    error_message = "Block public access, encrypt and expire events."
  }
}
run "combined_plan" {
  command = plan
  module { source = "./examples/platform" }
  variables {
    client_cidr       = "192.0.2.0/24"
    certificate_arn   = "arn:aws:acm:ca-central-1:123456789012:certificate/12345678-abcd-1234-abcd-123456789012"
    provider_settings = { BEDROCK_MODEL = "bedrock/example", VERTEX_MODEL = "vertex_ai/example", VERTEX_PROJECT = "example", VERTEX_LOCATION = "us-central1", AZURE_MODEL = "azure/example", AZURE_API_BASE = "https://example.invalid", AZURE_API_VERSION = "2024-10-21" }
    image             = "registry.example.org/gateway@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  }
  assert {
    condition     = output.service == "litellm"
    error_message = "The composed modules must plan a gateway service."
  }
}
