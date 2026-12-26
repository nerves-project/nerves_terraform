# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Plan-only guardrails for the CloudWatch alarms. No credentials needed.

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

run "alerts" {
  command = plan

  assert {
    condition     = aws_sns_topic.alerts.name == "nerves-alerts"
    error_message = "The alert topic must be nerves-alerts, which the CI apply role may manage."
  }

  assert {
    condition     = aws_sns_topic_subscription.alerts_ops.protocol == "email" && aws_sns_topic_subscription.alerts_ops.endpoint == "ops@nerves-project.org"
    error_message = "Alerts must email ops@nerves-project.org."
  }

  assert {
    condition = alltrue([
      for a in aws_cloudwatch_metric_alarm.this :
      startswith(a.alarm_name, "nerves-") && a.treat_missing_data == "notBreaching" &&
      a.alarm_actions == toset([aws_sns_topic.alerts.arn])
    ])
    error_message = "Alarms must be named nerves-*, treat missing data as not breaching, and notify the alert topic."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.this["nerves-mail-forwarder-errors"].dimensions.FunctionName == "nerves-mail-forwarder" &&
      aws_cloudwatch_metric_alarm.this["nerves-mail-forwarder-errors"].period == 300 &&
      aws_cloudwatch_metric_alarm.this["nerves-ses-bounce-rate"].threshold == 0.05 &&
      aws_cloudwatch_metric_alarm.this["nerves-ses-complaint-rate"].threshold == 0.001
    )
    error_message = "Forwarder errors over 5 min, SES bounce over 5% and complaints over 0.1%."
  }

  assert {
    condition = toset([
      for a in aws_cloudwatch_metric_alarm.this : "${a.metric_name} ${a.dimensions.HostedZoneId}"
      if a.namespace == "AWS/Route53"
      ]) == toset([
      "DNSSECInternalFailure ZNERVESPROJECT",
      "DNSSECKeySigningKeysNeedingAction ZNERVESPROJECT",
      "DNSSECInternalFailure ZNERVES",
      "DNSSECKeySigningKeysNeedingAction ZNERVES",
    ])
    error_message = "Each hosted zone needs DNSSEC internal failure and KSK action alarms."
  }
}
