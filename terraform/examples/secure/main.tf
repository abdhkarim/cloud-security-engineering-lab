# Fake credentials: this lab never connects to AWS
provider "aws" {
  region                      = "ap-southeast-1"
  access_key                  = "fake"
  secret_key                  = "fake"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

# Hardened version of examples/insecure (same bucket name pattern).
# Free-tier only: no KMS key (billed monthly), no second bucket, no IAM role.
resource "aws_s3_bucket" "secure" {
  # checkov:skip=CKV_AWS_144:Lab bucket, no cross-region recovery requirement
  # checkov:skip=CKV2_AWS_62:No workload consumes events from this bucket

  bucket = "karim-lab-secure-bucket"
}

# Fix: block every form of public access
resource "aws_s3_bucket_public_access_block" "secure" {
  bucket = aws_s3_bucket.secure.id

  block_public_acls       = true
  block_public_policy     = false
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Fix: keep previous versions of objects (protects against overwrites and deletes)
resource "aws_s3_bucket_versioning" "secure" {
  bucket = aws_s3_bucket.secure.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Fix: encrypt objects at rest (SSE-S3 is free; SSE-KMS is not)
resource "aws_s3_bucket_server_side_encryption_configuration" "secure" {
  bucket = aws_s3_bucket.secure.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Fix: lifecycle rule, removes old versions so storage does not grow forever
resource "aws_s3_bucket_lifecycle_configuration" "secure" {
  bucket = aws_s3_bucket.secure.id

  rule {
    id     = "expire-old-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.secure]
}
