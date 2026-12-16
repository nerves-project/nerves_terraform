# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Profile overridable (TF_VAR_aws_profile or tfvars) for CI or other setups.
provider "aws" {
  region  = var.region
  profile = var.aws_profile
}
