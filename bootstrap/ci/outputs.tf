# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
output "plan_role_arn" {
  description = "Value for the AWS_PLAN_ROLE_ARN repo variable."
  value       = aws_iam_role.plan.arn
}

output "apply_role_arn" {
  description = "Value for the AWS_APPLY_ROLE_ARN repo variable."
  value       = aws_iam_role.apply.arn
}

output "mail_forwarder_role_arn" {
  description = "Execution role for the nerves-mail-forwarder Lambda."
  value       = aws_iam_role.mail_forwarder.arn
}

output "dl_alerts_role_arn" {
  description = "Execution role for the nerves-dl-alerts Lambda."
  value       = aws_iam_role.dl_alerts.arn
}

output "gha_role_id" {
  description = "Unique ID of the GHA role. dl alerts skip its release uploads."
  value       = data.aws_iam_role.gha.unique_id
}

output "dnssec_key_arn" {
  description = "KMS key behind the Route 53 DNSSEC key-signing keys."
  value       = aws_kms_key.dnssec.arn
}
