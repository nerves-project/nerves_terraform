# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Plan-only guardrails for the dl change alerts. No credentials needed.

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

  mock_resource "aws_lambda_function" {
    defaults = { arn = "arn:aws:lambda:us-east-2:123456789012:function:nerves-dl-alerts" }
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

run "dl_alerts" {
  command = plan

  assert {
    condition = (
      aws_lambda_function.dl_alerts.function_name == "nerves-dl-alerts" &&
      aws_lambda_function.dl_alerts.role == "arn:aws:iam::123456789012:role/nerves-dl-alerts" &&
      aws_lambda_function.dl_alerts.environment[0].variables.TOPIC_ARN == aws_sns_topic.alerts.arn
    )
    error_message = "The nerves-dl-alerts Lambda must run as its bootstrap/ci role and publish to the alerts topic."
  }

  assert {
    condition     = aws_lambda_function.dl_alerts.environment[0].variables.SKIP_ROLE_IDS == "AROAGHAMOCK"
    error_message = "Only CI's GHA role is skipped; every other change on dl must alert."
  }

  assert {
    condition = (
      length(aws_s3_bucket_notification.dl.lambda_function) == 1 &&
      aws_s3_bucket_notification.dl.lambda_function[0].lambda_function_arn == aws_lambda_function.dl_alerts.arn &&
      toset(aws_s3_bucket_notification.dl.lambda_function[0].events) == toset(["s3:ObjectCreated:*", "s3:ObjectRemoved:*"]) &&
      aws_s3_bucket_notification.dl.lambda_function[0].filter_prefix == null
    )
    error_message = "Every upload and delete anywhere on dl must invoke the alerts Lambda."
  }

  assert {
    condition = (
      aws_lambda_permission.dl_alerts_s3.principal == "s3.amazonaws.com" &&
      aws_lambda_permission.dl_alerts_s3.source_arn == aws_s3_bucket.dl.arn &&
      aws_lambda_permission.dl_alerts_s3.source_account == data.aws_caller_identity.current.account_id
    )
    error_message = "Only the dl bucket in this account may invoke the alerts Lambda."
  }
}
