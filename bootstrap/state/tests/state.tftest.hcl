# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
mock_provider "aws" {}

override_resource {
  target = aws_s3_bucket.state
  values = { id = "nerves-tofu-state", arn = "arn:aws:s3:::nerves-tofu-state" }
}

run "bucket_is_tls_only" {
  command = plan

  assert {
    condition = jsondecode(aws_s3_bucket_policy.state.policy).Statement == [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = ["arn:aws:s3:::nerves-tofu-state", "arn:aws:s3:::nerves-tofu-state/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
    error_message = "State bucket policy must deny non-TLS access to the bucket and its objects."
  }
}
