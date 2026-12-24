# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# dl.nerves-project.org: release-artifact cache (S3 + CloudFront), CI-populated.

resource "aws_s3_bucket" "dl" {
  provider = aws.us_east_2
  bucket   = "dl.nerves-project.org"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "dl" {
  provider                = aws.us_east_2
  bucket                  = aws_s3_bucket.dl.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "dl" {
  provider = aws.us_east_2
  bucket   = aws_s3_bucket.dl.id
  policy = jsonencode({
    Version = "2008-10-17"
    Id      = "PolicyForCloudFrontPrivateContent"
    Statement = [{
      Sid       = "AllowCloudFrontServicePrincipal"
      Effect    = "Allow"
      Principal = { Service = "cloudfront.amazonaws.com" }
      Action    = "s3:GetObject"
      Resource  = "${aws_s3_bucket.dl.arn}/*"
      Condition = {
        StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.dl.arn }
      }
    }]
  })
}

resource "aws_cloudfront_origin_access_control" "dl" {
  name                              = "dl.nerves-project.org.s3.us-east-2.amazonaws.com"
  description                       = ""
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_acm_certificate" "dl" {
  domain_name       = "dl.nerves-project.org"
  key_algorithm     = "RSA_2048"
  validation_method = "DNS"

  options {
    certificate_transparency_logging_preference = "ENABLED"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_cloudfront_function" "encode_pluses" {
  name    = "encode-pluses"
  comment = "Fix the raw + signs in package names from Buildroot"
  runtime = "cloudfront-js-2.0"
  code    = file("${path.module}/functions/encode-pluses.js")

  # publish is never returned on import, so it always diffs; ignore it to keep the first apply import-only.
  lifecycle {
    prevent_destroy = true
    ignore_changes  = [publish]
  }
}

resource "aws_cloudfront_distribution" "dl" {
  enabled         = true
  is_ipv6_enabled = true
  price_class     = "PriceClass_100"
  aliases         = ["dl.nerves-project.org"]

  origin {
    domain_name              = "dl.nerves-project.org.s3.us-east-2.amazonaws.com"
    origin_id                = "dl.nerves-project.org.s3.us-east-2.amazonaws.com"
    origin_access_control_id = aws_cloudfront_origin_access_control.dl.id
  }

  default_cache_behavior {
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    target_origin_id       = "dl.nerves-project.org.s3.us-east-2.amazonaws.com"
    viewer_protocol_policy = "allow-all"
    cache_policy_id        = "658327ea-f89d-4fab-a63d-7e88639e58f6"

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.encode_pluses.arn
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate.dl.arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  lifecycle {
    prevent_destroy = true
  }
}

# Undo for overwrites and deletes. Once enabled it can only be suspended, never turned off.
resource "aws_s3_bucket_versioning" "dl" {
  provider = aws.us_east_2
  bucket   = aws_s3_bucket.dl.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "dl" {
  provider = aws.us_east_2
  bucket   = aws_s3_bucket.dl.id

  rule {
    id     = "old-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    expiration {
      expired_object_delete_marker = true
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }

  depends_on = [aws_s3_bucket_versioning.dl]
}

output "dl_bucket_arn" {
  description = "Read by bootstrap/identity for the dl maintainer policy."
  value       = aws_s3_bucket.dl.arn
}
