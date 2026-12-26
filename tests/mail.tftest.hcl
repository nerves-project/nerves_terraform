# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Plan-only guardrails for mail. No credentials needed.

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

override_resource {
  target = aws_s3_bucket.mail_inbound
  values = { arn = "arn:aws:s3:::nerves-mail-inbound" }
}

run "mail_bucket" {
  command = plan

  assert {
    condition = anytrue([
      for s in jsondecode(aws_s3_bucket_policy.mail_inbound.policy).Statement :
      s.Effect == "Deny" && s.Principal == "*" && s.Action == "s3:*" &&
      toset(s.Resource) == toset(["arn:aws:s3:::nerves-mail-inbound", "arn:aws:s3:::nerves-mail-inbound/*"]) &&
      s.Condition == { Bool = { "aws:SecureTransport" = "false" } }
    ])
    error_message = "The mail bucket policy must deny non-TLS requests to the bucket and its objects."
  }
}

run "mail_from" {
  command = plan

  assert {
    condition     = aws_sesv2_email_identity_mail_from_attributes.nerves_project_org.mail_from_domain == "mail.nerves-project.org"
    error_message = "SES must send with MAIL FROM mail.nerves-project.org so SPF aligns for DMARC."
  }

  assert {
    condition     = aws_sesv2_email_identity_mail_from_attributes.nerves_project_org.behavior_on_mx_failure == "USE_DEFAULT_VALUE"
    error_message = "SES must fall back to amazonses.com, not stop sending, if the MAIL FROM MX breaks."
  }
}
