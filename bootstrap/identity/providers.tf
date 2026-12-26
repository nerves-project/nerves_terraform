# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
provider "aws" {
  region  = "us-east-1"
  profile = var.aws_profile
  # Guard against applying to the wrong account.
  allowed_account_ids = ["415856811352"]
}
