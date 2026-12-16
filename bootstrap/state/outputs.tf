# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
output "bucket" {
  description = "State bucket name. Use as the backend `bucket` in ../../backend.tf."
  value       = aws_s3_bucket.state.id
}

output "bucket_arn" {
  description = "State bucket ARN."
  value       = aws_s3_bucket.state.arn
}

output "region" {
  description = "State bucket region."
  value       = var.region
}
