data "aws_caller_identity" "current" {}

# -----------------------------------------------------------------------------
# KMS key for encrypting backup objects
# -----------------------------------------------------------------------------
resource "aws_kms_key" "backup" {
  description             = "Encrypts ${var.name_prefix} S3 backup objects"
  deletion_window_in_days = 30
  enable_key_rotation     = true
}

resource "aws_kms_alias" "backup" {
  name          = "alias/${var.name_prefix}"
  target_key_id = aws_kms_key.backup.key_id
}

# -----------------------------------------------------------------------------
# S3 backup bucket: private, versioned, KMS-encrypted, with lifecycle expiry
# -----------------------------------------------------------------------------
resource "aws_s3_bucket" "backup" {
  bucket = "${var.name_prefix}-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_public_access_block" "backup" {
  bucket                  = aws_s3_bucket.backup.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "backup" {
  bucket = aws_s3_bucket.backup.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "backup" {
  bucket = aws_s3_bucket.backup.id
  rule {
    apply_server_side_encryption_by_default {
      kms_master_key_id = aws_kms_key.backup.arn
      sse_algorithm     = "aws:kms"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "backup" {
  count  = var.backup_retention_days > 0 ? 1 : 0
  bucket = aws_s3_bucket.backup.id
  rule {
    id     = "expire-old-backups"
    status = "Enabled"
    filter {}
    expiration {
      days = var.backup_retention_days
    }
  }
}

# -----------------------------------------------------------------------------
# Security group for the ephemeral backup runner (egress only)
# -----------------------------------------------------------------------------
resource "aws_security_group" "runner" {
  name        = "${var.name_prefix}-runner"
  description = "Egress for the Firebase backup runner"
  vpc_id      = var.vpc_id

  egress {
    description = "HTTPS out"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    description = "HTTP out (package mirrors)"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
}
