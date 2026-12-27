variable "subnets" { type = list(string) }
variable "groups" { type = map(string) }
resource "aws_db_subnet_group" "db" {
  subnet_ids = var.subnets
}
resource "aws_db_instance" "db" {
  engine                      = "postgres"
  instance_class              = "db.t4g.micro"
  allocated_storage           = 20
  db_name                     = "litellm"
  username                    = "dbowner"
  manage_master_user_password = true
  storage_encrypted           = true
  multi_az                    = true
  publicly_accessible         = false
  backup_retention_period     = 7
  deletion_protection         = true
  final_snapshot_identifier   = "litellm-final"
  db_subnet_group_name        = aws_db_subnet_group.db.name
  vpc_security_group_ids      = [var.groups.postgres]
}
resource "aws_elasticache_subnet_group" "cache" {
  name       = "litellm-cache"
  subnet_ids = var.subnets
}
resource "aws_elasticache_replication_group" "cache" {
  replication_group_id       = "litellm-cache"
  description                = "Private gateway cache"
  engine                     = "redis"
  engine_version             = "7.1"
  node_type                  = "cache.t4g.micro"
  num_cache_clusters         = 2
  multi_az_enabled           = true
  automatic_failover_enabled = true
  transit_encryption_enabled = true
  at_rest_encryption_enabled = true
  subnet_group_name          = aws_elasticache_subnet_group.cache.name
  security_group_ids         = [var.groups.redis]
}
resource "aws_secretsmanager_secret" "gateway" {
  name_prefix             = "litellm-gateway-"
  recovery_window_in_days = 14
}
resource "aws_s3_bucket" "logs" {
  bucket_prefix = "litellm-events-"
  force_destroy = false
}
resource "aws_s3_bucket_public_access_block" "logs" {
  bucket                  = aws_s3_bucket.logs.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}
resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id
  rule {
    id     = "short-retention"
    status = "Enabled"
    filter {}
    expiration { days = 14 }
  }
}
output "bucket" { value = aws_s3_bucket.logs.id }
output "secret" { value = aws_secretsmanager_secret.gateway.arn }
output "database" { value = aws_db_instance.db.address }
output "cache" { value = aws_elasticache_replication_group.cache.primary_endpoint_address }
