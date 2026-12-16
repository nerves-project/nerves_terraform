# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# whenwhere.nerves-project.org: CloudFront function (named "Ping") returning
# connectivity + current time + IP geolocation, fronted by a CloudFront distribution.

resource "aws_cloudfront_function" "whenwhere" {
  name    = "Ping"
  comment = "WhenWhere Server"
  runtime = "cloudfront-js-2.0"
  code    = file("${path.module}/functions/whenwhere.js")

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_acm_certificate" "whenwhere" {
  domain_name       = "whenwhere.nerves-project.org"
  key_algorithm     = "EC_prime256v1"
  validation_method = "DNS"

  options {
    certificate_transparency_logging_preference = "ENABLED"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket" "ping_logs" {
  bucket = "nerves-project-ping-logs"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "ping_logs" {
  bucket                  = aws_s3_bucket.ping_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_cloudfront_distribution" "whenwhere" {
  enabled         = true
  is_ipv6_enabled = true
  price_class     = "PriceClass_All"
  aliases         = ["whenwhere.nerves-project.org"]

  origin {
    domain_name = "dl.nerves-project.org.s3.us-east-2.amazonaws.com"
    origin_id   = "ping.nerves-project.org"
  }

  default_cache_behavior {
    allowed_methods          = ["GET", "HEAD"]
    cached_methods           = ["GET", "HEAD"]
    target_origin_id         = "ping.nerves-project.org"
    viewer_protocol_policy   = "allow-all"
    cache_policy_id          = "b2884449-e4de-46a7-ac36-70bc7f1ddd6d"
    origin_request_policy_id = "33f36d7e-f396-46d9-90e0-52428a34d9dc"

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.whenwhere.arn
    }
  }

  logging_config {
    bucket = aws_s3_bucket.ping_logs.bucket_domain_name
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate.whenwhere.arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  lifecycle {
    prevent_destroy = true
  }
}
