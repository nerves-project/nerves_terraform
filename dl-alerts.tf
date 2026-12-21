# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Emails ops@ when anyone but CI uploads or deletes a file on dl.
# In us-east-2 with the bucket: S3 invokes only same-region functions.

locals {
  dl_alerts = "nerves-dl-alerts"
}

data "aws_caller_identity" "current" {}

# The role and the GHA role ID come from the admin-applied bootstrap/ci, whose state CI may read.
data "terraform_remote_state" "ci" {
  backend = "s3"
  config = {
    bucket  = "nerves-tofu-state"
    key     = "bootstrap/ci.tfstate"
    region  = "us-east-1"
    profile = var.aws_profile
  }
}

resource "aws_cloudwatch_log_group" "dl_alerts" {
  provider          = aws.us_east_2
  name              = "/aws/lambda/${local.dl_alerts}"
  retention_in_days = 30
}

data "archive_file" "dl_alerts" {
  type             = "zip"
  source_dir       = "${path.module}/functions/dl-alerts"
  output_path      = "${path.module}/.build/dl-alerts.zip"
  output_file_mode = "0644"
}

resource "aws_lambda_function" "dl_alerts" {
  provider         = aws.us_east_2
  function_name    = local.dl_alerts
  role             = data.terraform_remote_state.ci.outputs.dl_alerts_role_arn
  runtime          = "nodejs24.x"
  handler          = "index.handler"
  filename         = data.archive_file.dl_alerts.output_path
  source_code_hash = data.archive_file.dl_alerts.output_base64sha256
  timeout          = 10
  memory_size      = 128

  environment {
    variables = {
      TOPIC_ARN = aws_sns_topic.alerts.arn
      # nerves_system_* releases upload as the GHA role.
      SKIP_ROLE_IDS = data.terraform_remote_state.ci.outputs.gha_role_id
    }
  }

  depends_on = [aws_cloudwatch_log_group.dl_alerts]

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_lambda_permission" "dl_alerts_s3" {
  provider       = aws.us_east_2
  statement_id   = "AllowS3Invoke"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.dl_alerts.function_name
  principal      = "s3.amazonaws.com"
  source_account = data.aws_caller_identity.current.account_id
  source_arn     = aws_s3_bucket.dl.arn
}

# A bucket has one notification configuration: this resource owns all of dl's.
resource "aws_s3_bucket_notification" "dl" {
  provider = aws.us_east_2
  bucket   = aws_s3_bucket.dl.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.dl_alerts.arn
    events              = ["s3:ObjectCreated:*", "s3:ObjectRemoved:*"]
  }

  depends_on = [aws_lambda_permission.dl_alerts_s3]
}
