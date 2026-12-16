# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# S3 state; bucket created by bootstrap/state/ (apply that first).
# use_lockfile: native S3 locking, no DynamoDB. SSE S3-managed; KMS deferred.
#
# First population: comment this file out locally (never commit that), then
# `tofu init`, `tofu plan` (9 to import, 0 add/change/destroy), `tofu apply`,
# `tofu state list`. Restore this file, `tofu init -migrate-state`, and
# `tofu plan` must show no changes.
terraform {
  backend "s3" {
    bucket       = "nerves-tofu-state"
    key          = "nerves/terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true
    encrypt      = true
  }
}
