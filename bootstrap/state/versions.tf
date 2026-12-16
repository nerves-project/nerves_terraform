# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
terraform {
  required_version = ">= 1.8" # OpenTofu

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  # No backend block: this bootstrap uses LOCAL state by design (see README).
  # It must not depend on the bucket it creates.
}
