# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
locals {
  default_tags = {
    Project   = "nerves"
    ManagedBy = "opentofu"
    Repo      = "nerves-project/nerves_terraform"
  }
}

provider "aws" {
  region  = "us-east-1" # CloudFront + ACM for CloudFront must be us-east-1
  profile = var.aws_profile

  default_tags {
    tags = local.default_tags
  }
}

provider "aws" {
  alias   = "us_east_2" # dl.nerves-project.org S3 bucket lives in us-east-2
  region  = "us-east-2"
  profile = var.aws_profile

  default_tags {
    tags = local.default_tags
  }
}
