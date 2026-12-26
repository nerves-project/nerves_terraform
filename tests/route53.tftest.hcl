# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Plan-only guardrails for the Route 53 zones. No credentials needed.

# CloudFront validates ARN shape, so the mocks need real-looking ARNs.
mock_provider "aws" {
  mock_resource "aws_acm_certificate" {
    defaults = { arn = "arn:aws:acm:us-east-1:123456789012:certificate/mock" }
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

variables {
  # Every record set, "<name> <TYPE>", and its expected TTL.
  ttls = {
    "nerves-project.org A"                                                 = 1799
    "nerves-project.org MX"                                                = 1800
    "nerves-project.org TXT"                                               = 1799
    "_atproto.nerves-project.org TXT"                                      = 1799
    "_dmarc.nerves-project.org TXT"                                        = 1800
    "compatibility.nerves-project.org A"                                   = 1799
    "dl.nerves-project.org CNAME"                                          = 1799
    "_01da9222d9e003f58f368c7b824a0242.dl.nerves-project.org CNAME"        = 1799
    "_275e030a7dcc78f05944c62dd01698c3.ping.nerves-project.org CNAME"      = 60
    "_9275637f7643b77ad081a260016c7ee7.whenwhere.nerves-project.org CNAME" = 60
    "mail.nerves-project.org MX"                                           = 1800
    "mail.nerves-project.org TXT"                                          = 1800
    "precompiled.nerves-project.org CNAME"                                 = 1799
    "whenwhere.nerves-project.org CNAME"                                   = 1799
    "www.nerves-project.org CNAME"                                         = 1799
    "nerv.es TXT"                                                          = 1800
    "_dmarc.nerv.es TXT"                                                   = 1800
    "precompiled.nerv.es CNAME"                                            = 1799
  }
}

run "zones" {
  command = plan

  assert {
    condition     = toset(keys(aws_route53_zone.this)) == toset(["nerv.es", "nerves-project.org"])
    error_message = "Expected exactly the nerv.es and nerves-project.org zones."
  }

  assert {
    condition     = alltrue([for k, z in aws_route53_zone.this : z.name == k])
    error_message = "Zone name does not match its key."
  }
}

run "records" {
  command = plan

  assert {
    condition     = toset([for r in aws_route53_record.this : "${r.name} ${r.type}"]) == toset(keys(var.ttls))
    error_message = "Record sets differ from the expected list."
  }

  assert {
    condition     = length(aws_route53_record.this) == 18
    error_message = "Expected 18 record sets (15 nerves-project.org, 3 nerv.es)."
  }
}

run "mail" {
  command = plan

  assert {
    condition     = aws_route53_record.this["nerves-project.org @ MX"].records == toset(["10 inbound-smtp.us-east-1.amazonaws.com"])
    error_message = "nerves-project.org MX must point at SES inbound in us-east-1."
  }

  assert {
    condition = aws_route53_record.this["nerves-project.org @ TXT"].records == toset([
      "v=spf1 include:amazonses.com ~all",
      "google-site-verification=5ZnH8IflF4Gl-cNrG1J06c7gfa9BiV-1ipGU7VgcQvg",
    ])
    error_message = "nerves-project.org TXT must be the SES SPF plus the Google site verification."
  }

  assert {
    condition     = aws_route53_record.this["nerves-project.org _dmarc TXT"].records == toset(["v=DMARC1; p=quarantine; rua=mailto:dmarc@nerves-project.org; fo=1"])
    error_message = "nerves-project.org DMARC must quarantine and report to dmarc@ (p=reject once reports stay clean)."
  }

  assert {
    condition     = length([for k, r in aws_route53_record.this : k if startswith(k, "nerv.es ") && r.type == "MX"]) == 0
    error_message = "nerv.es must have no MX: it receives no mail."
  }

  assert {
    condition = (
      aws_route53_record.this["nerv.es @ TXT"].records == toset(["v=spf1 -all"]) &&
      aws_route53_record.this["nerv.es _dmarc TXT"].records == toset(["v=DMARC1; p=reject"])
    )
    error_message = "nerv.es sends no mail: SPF must be -all and DMARC p=reject."
  }

  assert {
    condition     = length(aws_route53_record.ses_dkim) == 3
    error_message = "Expected the 3 SES DKIM CNAMEs in Route 53."
  }

  assert {
    condition = alltrue([
      for alias, to in jsondecode(aws_lambda_function.mail_forwarder.environment[0].variables.FORWARD_MAP) :
      endswith(alias, "@nerves-project.org") && length(to) > 0
    ])
    error_message = "The forwarder needs FORWARD_MAP with nerves-project.org aliases (or the catch-all) and recipients."
  }
}

run "apex_records" {
  command = plan

  assert {
    condition = toset(aws_route53_record.this["nerves-project.org @ A"].records) == toset([
      "185.199.108.153", "185.199.109.153", "185.199.110.153", "185.199.111.153",
    ])
    error_message = "nerves-project.org apex must point at GitHub Pages."
  }
}

run "ttls" {
  command = plan

  assert {
    condition     = { for r in aws_route53_record.this : "${r.name} ${r.type}" => r.ttl } == var.ttls
    error_message = "Record TTLs differ from the expected values."
  }
}

run "dnssec" {
  command = plan

  assert {
    condition     = data.aws_kms_alias.dnssec.name == "alias/nerves-dnssec"
    error_message = "DNSSEC must use the bootstrap/ci key alias."
  }

  assert {
    condition     = toset(keys(aws_route53_key_signing_key.this)) == toset(keys(aws_route53_zone.this))
    error_message = "Every zone needs a key-signing key."
  }

  assert {
    condition = alltrue([
      for k in aws_route53_key_signing_key.this :
      k.key_management_service_arn == "arn:aws:kms:us-east-1:123456789012:key/mock" && k.status == "ACTIVE"
    ])
    error_message = "Key-signing keys must be active and backed by the DNSSEC KMS key."
  }

  assert {
    condition = toset(keys(aws_route53_hosted_zone_dnssec.this)) == toset(keys(aws_route53_zone.this)) && alltrue([
      for d in aws_route53_hosted_zone_dnssec.this : d.signing_status == "SIGNING"
    ])
    error_message = "Every zone must be signing."
  }
}
