# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0

# nerv.es: shortlink redirects answered by a CloudFront function. The origin is never reached.

resource "aws_acm_certificate" "nerv_es" {
  domain_name               = "nerv.es"
  subject_alternative_names = ["www.nerv.es"]
  key_algorithm             = "EC_prime256v1"
  validation_method         = "DNS"

  options {
    certificate_transparency_logging_preference = "ENABLED"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_route53_record" "nerv_es_validation" {
  for_each = { for o in aws_acm_certificate.nerv_es.domain_validation_options : o.domain_name => o }
  zone_id  = aws_route53_zone.this["nerv.es"].zone_id
  name     = each.value.resource_record_name
  type     = each.value.resource_record_type
  ttl      = 60
  records  = [each.value.resource_record_value]
}

resource "aws_acm_certificate_validation" "nerv_es" {
  certificate_arn         = aws_acm_certificate.nerv_es.arn
  validation_record_fqdns = [for r in aws_route53_record.nerv_es_validation : r.fqdn]
}

resource "aws_cloudfront_function" "nerv_es_redirects" {
  name    = "nerv-es-redirects"
  comment = "nerv.es shortlinks"
  runtime = "cloudfront-js-2.0"
  code    = templatefile("${path.module}/functions/nerv-es-redirects.js.tftpl", { redirects = jsonencode(local.nerv_es_redirects) })

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_cloudfront_distribution" "nerv_es" {
  enabled         = true
  is_ipv6_enabled = true
  comment         = "nerv.es shortlinks"
  price_class     = "PriceClass_100"
  aliases         = ["nerv.es", "www.nerv.es"]

  origin {
    domain_name = "nerves-project.org"
    origin_id   = "nerves-project.org"

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  default_cache_behavior {
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    target_origin_id       = "nerves-project.org"
    viewer_protocol_policy = "redirect-to-https"
    cache_policy_id        = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad" # CachingDisabled

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.nerv_es_redirects.arn
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.nerv_es.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  lifecycle {
    prevent_destroy = true
  }
}

# The apex cannot be a CNAME, so it aliases the distribution.
resource "aws_route53_record" "nerv_es_apex" {
  for_each = toset(["A", "AAAA"])
  zone_id  = aws_route53_zone.this["nerv.es"].zone_id
  name     = "nerv.es"
  type     = each.key

  alias {
    name                   = aws_cloudfront_distribution.nerv_es.domain_name
    zone_id                = aws_cloudfront_distribution.nerv_es.hosted_zone_id
    evaluate_target_health = false
  }
}

resource "aws_route53_record" "nerv_es_www" {
  zone_id = aws_route53_zone.this["nerv.es"].zone_id
  name    = "www.nerv.es"
  type    = "CNAME"
  ttl     = 1799
  records = [aws_cloudfront_distribution.nerv_es.domain_name]
}

# Same names and types, so both switch from redirect.pizza in place, with no gap.
moved {
  from = aws_route53_record.this["nerv.es @ A"]
  to   = aws_route53_record.nerv_es_apex["A"]
}

moved {
  from = aws_route53_record.this["nerv.es www CNAME"]
  to   = aws_route53_record.nerv_es_www
}
