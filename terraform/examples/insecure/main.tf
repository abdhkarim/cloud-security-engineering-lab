# Fake credentials: this lab never connects to AWS
provider "aws" {
  region                      = "ap-southeast-1"
  access_key                  = "fake"
  secret_key                  = "fake"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

# INSECURE ON PURPOSE
resource "aws_s3_bucket" "leaky" {
  bucket = "karim-lab-leaky-bucket"
}

resource "aws_s3_bucket_public_access_block" "leaky" {
  bucket = aws_s3_bucket.leaky.id

  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}