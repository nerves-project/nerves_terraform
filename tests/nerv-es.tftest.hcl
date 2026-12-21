# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0

# Plan-only guardrails for the nerv.es redirects. No credentials needed.

# CloudFront validates ARN shape, so the mocks need real-looking ARNs.
mock_provider "aws" {
  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/mock"
      domain_validation_options = [
        { domain_name = "nerv.es", resource_record_name = "_a.nerv.es.", resource_record_type = "CNAME", resource_record_value = "_a.acm-validations.aws." },
        { domain_name = "www.nerv.es", resource_record_name = "_b.www.nerv.es.", resource_record_type = "CNAME", resource_record_value = "_b.acm-validations.aws." },
      ]
    }
  }

  mock_resource "aws_cloudfront_function" {
    defaults = { arn = "arn:aws:cloudfront::123456789012:function/mock" }
  }

  mock_resource "aws_lambda_function" {
    defaults = { arn = "arn:aws:lambda:us-east-1:123456789012:function:mock" }
  }

  mock_resource "aws_sns_topic" {
    defaults = { arn = "arn:aws:sns:us-east-1:123456789012:nerves-alerts" }
  }

  mock_data "aws_kms_alias" {
    defaults = { target_key_arn = "arn:aws:kms:us-east-1:123456789012:key/mock" }
  }

  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
}

override_resource {
  target = aws_sesv2_email_identity.nerves_project_org
  values = { dkim_signing_attributes = { tokens = ["mock1", "mock2", "mock3"] } }
}

mock_provider "aws" {
  alias = "us_east_2"

  mock_resource "aws_s3_bucket" {
    defaults = { arn = "arn:aws:s3:::dl.nerves-project.org" }
  }
}

# bootstrap/ci's outputs, read from its state.
override_data {
  target = data.terraform_remote_state.ci
  values = {
    outputs = {
      dl_alerts_role_arn = "arn:aws:iam::123456789012:role/nerves-dl-alerts"
      gha_role_id        = "AROAGHAMOCK"
    }
  }
}

override_resource {
  target = aws_route53_zone.this["nerv.es"]
  values = { zone_id = "ZNERVES" }
}

run "certificate" {
  command = plan

  assert {
    condition     = toset(concat([aws_acm_certificate.nerv_es.domain_name], tolist(aws_acm_certificate.nerv_es.subject_alternative_names))) == toset(["nerv.es", "www.nerv.es"])
    error_message = "The certificate must cover nerv.es and www.nerv.es."
  }

  assert {
    condition = (
      toset(keys(aws_route53_record.nerv_es_validation)) == toset(["nerv.es", "www.nerv.es"]) &&
      alltrue([for r in aws_route53_record.nerv_es_validation : r.zone_id == "ZNERVES"])
    )
    error_message = "Each certificate name needs its validation record in the nerv.es zone."
  }
}

run "distribution" {
  command = plan

  assert {
    condition     = aws_cloudfront_distribution.nerv_es.aliases == toset(["nerv.es", "www.nerv.es"])
    error_message = "The distribution must serve nerv.es and www.nerv.es."
  }

  assert {
    condition = [
      for f in aws_cloudfront_distribution.nerv_es.default_cache_behavior[0].function_association :
      "${f.event_type} ${f.function_arn}"
    ] == ["viewer-request ${aws_cloudfront_function.nerv_es_redirects.arn}"]
    error_message = "The redirect function must run on viewer-request."
  }

  assert {
    condition = (
      aws_cloudfront_distribution.nerv_es.default_cache_behavior[0].viewer_protocol_policy == "redirect-to-https" &&
      aws_cloudfront_distribution.nerv_es.viewer_certificate[0].minimum_protocol_version == "TLSv1.2_2021"
    )
    error_message = "The distribution must redirect HTTP to HTTPS and require TLS 1.2."
  }
}

run "shortlinks" {
  command = plan

  assert {
    condition = alltrue([
      for path, target in local.nerv_es_redirects :
      can(regex("^/[^/]+$", path)) && startswith(target, "https://")
    ])
    error_message = "Shortlinks must be one path segment without a trailing slash, pointing at an https:// URL."
  }

  assert {
    condition = alltrue([
      for path, target in local.nerv_es_redirects :
      strcontains(aws_cloudfront_function.nerv_es_redirects.code, "${jsonencode(path)}:${jsonencode(target)}")
    ])
    error_message = "Every shortlink in nerv-es-redirects.tf must reach the function code."
  }
}

# Plan actions are not visible to assertions, so this pins what forces a replace:
# the apex A and www CNAME keep their name and type and only change target.
run "switch_in_place" {
  command = plan

  assert {
    condition = (
      aws_route53_record.nerv_es_apex["A"].name == "nerv.es" &&
      aws_route53_record.nerv_es_apex["A"].type == "A" &&
      aws_route53_record.nerv_es_www.name == "www.nerv.es" &&
      aws_route53_record.nerv_es_www.type == "CNAME"
    )
    error_message = "The apex A and www CNAME must keep their name and type, or Route 53 replaces them with a gap."
  }

  assert {
    condition = alltrue([
      for r in values(aws_route53_record.nerv_es_apex) :
      r.zone_id == "ZNERVES" && r.alias[0].name == aws_cloudfront_distribution.nerv_es.domain_name
    ])
    error_message = "The nerv.es apex A and AAAA must alias the redirect distribution."
  }

  assert {
    condition     = aws_route53_record.nerv_es_www.records == toset([aws_cloudfront_distribution.nerv_es.domain_name])
    error_message = "www.nerv.es must point at the redirect distribution."
  }

  assert {
    condition     = length([for r in aws_route53_record.this : r if contains(["nerv.es A", "www.nerv.es CNAME"], "${r.name} ${r.type}")]) == 0
    error_message = "The redirect.pizza apex A and www CNAME must be moved, not left in route53.tf."
  }
}
