# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Alarms email ops@ through one SNS topic. The subscription needs one confirmation click.

locals {
  ops_email = "ops@nerves-project.org"

  dnssec_metrics = {
    DNSSECInternalFailure             = "internal-failure"
    DNSSECKeySigningKeysNeedingAction = "ksk-action"
  }

  alarms = merge(
    {
      "nerves-mail-forwarder-errors" = {
        namespace  = "AWS/Lambda"
        metric     = "Errors"
        statistic  = "Sum"
        period     = 300
        threshold  = 0
        dimensions = { FunctionName = local.mail_forwarder }
      }
      "nerves-ses-bounce-rate" = {
        namespace  = "AWS/SES"
        metric     = "Reputation.BounceRate"
        statistic  = "Maximum"
        period     = 3600
        threshold  = 0.05
        dimensions = {}
      }
      "nerves-ses-complaint-rate" = {
        namespace  = "AWS/SES"
        metric     = "Reputation.ComplaintRate"
        statistic  = "Maximum"
        period     = 3600
        threshold  = 0.001
        dimensions = {}
      }
    },
    merge([
      for zone in keys(local.dns) : {
        for metric, suffix in local.dnssec_metrics : "nerves-dnssec-${suffix}-${zone}" => {
          namespace  = "AWS/Route53"
          metric     = metric
          statistic  = "Maximum"
          period     = 3600
          threshold  = 0
          dimensions = { HostedZoneId = aws_route53_zone.this[zone].zone_id }
        }
      }
    ]...),
  )
}

resource "aws_sns_topic" "alerts" {
  name = "nerves-alerts"
}

resource "aws_sns_topic_subscription" "alerts_ops" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = local.ops_email
}

resource "aws_cloudwatch_metric_alarm" "this" {
  for_each            = local.alarms
  alarm_name          = each.key
  namespace           = each.value.namespace
  metric_name         = each.value.metric
  statistic           = each.value.statistic
  period              = each.value.period
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = each.value.threshold
  dimensions          = each.value.dimensions
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}
