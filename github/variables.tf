# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
variable "public" {
  type        = bool
  default     = false
  description = "Make the repo public. Also adds what only works on public repos on the org's plan: the ruleset and secret scanning."
}
