# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
variable "aws_profile" {
  type        = string
  default     = "nerves"
  description = "AWS profile for an admin session. This module is applied by hand, never by CI."
}
