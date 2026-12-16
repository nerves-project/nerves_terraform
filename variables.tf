# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
variable "aws_profile" {
  type        = string
  default     = "nerves"
  description = "AWS profile for the provider. Override via TF_VAR_aws_profile or tfvars for CI or other setups."
}
