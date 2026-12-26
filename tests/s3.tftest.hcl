# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Plan-only guardrails for the S3 buckets. No credentials needed.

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
  target = aws_route53_zone.this["nerves-project.org"]
  values = { zone_id = "ZNERVESPROJECT" }
}

override_resource {
  target = aws_route53_zone.this["nerv.es"]
  values = { zone_id = "ZNERVES" }
}

run "s3" {
  command = plan

  assert {
    condition = alltrue([
      for b in [aws_s3_bucket_public_access_block.dl, aws_s3_bucket_public_access_block.ping_logs, aws_s3_bucket_public_access_block.mail_inbound] :
      b.block_public_acls && b.block_public_policy && b.ignore_public_acls && b.restrict_public_buckets
    ])
    error_message = "Every bucket must block all public access. CloudFront reads dl through its OAC and writes logs through a canonical-user ACL grant, neither of which is public."
  }
}

run "dl_versioning" {
  command = plan

  assert {
    condition     = aws_s3_bucket_versioning.dl.versioning_configuration[0].status == "Enabled"
    error_message = "dl must keep versioning on, so overwrites and deletes can be undone."
  }

  assert {
    condition = anytrue([
      for r in aws_s3_bucket_lifecycle_configuration.dl.rule :
      r.status == "Enabled" && length(r.noncurrent_version_expiration) > 0 && r.noncurrent_version_expiration[0].noncurrent_days >= 7
    ])
    error_message = "dl must expire noncurrent versions, and keep them at least 7 days so mistakes can be undone."
  }
}
