# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
variable "bucket_name" {
  type        = string
  description = "Globally-unique name for the OpenTofu state bucket."
  default     = "nerves-tofu-state"
}

variable "region" {
  type        = string
  description = "Region for the state bucket. Match the backend config in ../../backend.tf."
  default     = "us-east-1"
}

variable "aws_profile" {
  type        = string
  description = "AWS profile for auth. Override for CI or other setups."
  default     = "nerves"
}
