# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Mail for nerves-project.org: SES stores each message in S3, then a Lambda forwards
# it per the alias map in mail-aliases.tf. See docs/mail.md.

locals {
  aws_account_id = "415856811352"
  mail_domain    = "nerves-project.org"
  mail_prefix    = "inbound/"

  # IAM is applied by hand in bootstrap/ci; CI cannot read it.
  mail_forwarder_role_arn = "arn:aws:iam::${local.aws_account_id}:role/nerves-mail-forwarder"

  # Built by hand: SES checks S3 and Lambda access when the rule is created.
  mail_rule_set  = "nerves"
  mail_rule      = "nerves-project-org"
  mail_rule_arn  = "arn:aws:ses:us-east-1:${local.aws_account_id}:receipt-rule-set/${local.mail_rule_set}:receipt-rule/${local.mail_rule}"
  mail_forwarder = "nerves-mail-forwarder"
}

resource "aws_sesv2_email_identity" "nerves_project_org" {
  email_identity = local.mail_domain

  dkim_signing_attributes {
    next_signing_key_length = "RSA_2048_BIT"
  }
}

# Bounces go to mail.nerves-project.org so SPF aligns for DMARC. If its MX in
# route53.tf breaks, SES falls back to amazonses.com rather than failing.
resource "aws_sesv2_email_identity_mail_from_attributes" "nerves_project_org" {
  email_identity         = aws_sesv2_email_identity.nerves_project_org.email_identity
  mail_from_domain       = "mail.${local.mail_domain}"
  behavior_on_mx_failure = "USE_DEFAULT_VALUE"
}

# Verified so ops@ forwards while SES is still in the sandbox.
resource "aws_sesv2_email_identity" "mail_ops_recipient" {
  email_identity = "pep@beamops.co.uk"
}

moved {
  from = aws_sesv2_email_identity.mail_test_recipient
  to   = aws_sesv2_email_identity.mail_ops_recipient
}

resource "aws_route53_record" "ses_dkim" {
  count   = 3
  zone_id = aws_route53_zone.this[local.mail_domain].zone_id
  name    = "${aws_sesv2_email_identity.nerves_project_org.dkim_signing_attributes[0].tokens[count.index]}._domainkey.${local.mail_domain}"
  type    = "CNAME"
  ttl     = 1800
  records = ["${aws_sesv2_email_identity.nerves_project_org.dkim_signing_attributes[0].tokens[count.index]}.dkim.amazonses.com"]
}

resource "aws_s3_bucket" "mail_inbound" {
  bucket = "nerves-mail-inbound"

  tags = {
    Proof = "TO BE AMENDED"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "mail_inbound" {
  bucket                  = aws_s3_bucket.mail_inbound.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "mail_inbound" {
  bucket = aws_s3_bucket.mail_inbound.id

  rule {
    id     = "expire"
    status = "Enabled"

    filter {}

    expiration {
      days = 30
    }
  }
}

resource "aws_s3_bucket_policy" "mail_inbound" {
  bucket = aws_s3_bucket.mail_inbound.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowSESPuts"
      Effect    = "Allow"
      Principal = { Service = "ses.amazonaws.com" }
      Action    = "s3:PutObject"
      Resource  = "${aws_s3_bucket.mail_inbound.arn}/*"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.aws_account_id }
        ArnLike      = { "aws:SourceArn" = local.mail_rule_arn }
      }
      }, {
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.mail_inbound.arn, "${aws_s3_bucket.mail_inbound.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

resource "aws_cloudwatch_log_group" "mail_forwarder" {
  name              = "/aws/lambda/${local.mail_forwarder}"
  retention_in_days = 30
}

data "archive_file" "mail_forwarder" {
  type             = "zip"
  source_dir       = "${path.module}/functions/mail-forwarder"
  output_path      = "${path.module}/.build/mail-forwarder.zip"
  output_file_mode = "0644"
}

resource "aws_lambda_function" "mail_forwarder" {
  function_name    = local.mail_forwarder
  role             = local.mail_forwarder_role_arn
  runtime          = "nodejs24.x"
  handler          = "handler.handler"
  filename         = data.archive_file.mail_forwarder.output_path
  source_code_hash = data.archive_file.mail_forwarder.output_base64sha256
  timeout          = 30
  memory_size      = 256

  environment {
    variables = {
      FORWARD_MAP      = jsonencode(local.mail_aliases)
      EMAIL_BUCKET     = aws_s3_bucket.mail_inbound.bucket
      EMAIL_KEY_PREFIX = local.mail_prefix
    }
  }

  depends_on = [aws_cloudwatch_log_group.mail_forwarder]

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_lambda_permission" "mail_forwarder_ses" {
  statement_id   = "AllowSESInvoke"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.mail_forwarder.function_name
  principal      = "ses.amazonaws.com"
  source_account = local.aws_account_id
  source_arn     = local.mail_rule_arn
}

resource "aws_ses_receipt_rule_set" "main" {
  rule_set_name = local.mail_rule_set
}

resource "aws_ses_active_receipt_rule_set" "main" {
  rule_set_name = aws_ses_receipt_rule_set.main.rule_set_name
}

resource "aws_ses_receipt_rule" "nerves_project_org" {
  name          = local.mail_rule
  rule_set_name = aws_ses_receipt_rule_set.main.rule_set_name
  recipients    = [local.mail_domain]
  enabled       = true
  scan_enabled  = true
  tls_policy    = "Optional"

  s3_action {
    bucket_name       = aws_s3_bucket.mail_inbound.bucket
    object_key_prefix = local.mail_prefix
    position          = 1
  }

  lambda_action {
    function_arn    = aws_lambda_function.mail_forwarder.arn
    invocation_type = "Event"
    position        = 2
  }

  depends_on = [aws_s3_bucket_policy.mail_inbound, aws_lambda_permission.mail_forwarder_ses]
}

output "ses_dkim_records" {
  description = "SES DKIM CNAMEs, served from Route 53 once the nameservers point there."
  value = [
    for token in aws_sesv2_email_identity.nerves_project_org.dkim_signing_attributes[0].tokens :
    "${token}._domainkey.${local.mail_domain} CNAME ${token}.dkim.amazonses.com"
  ]
}
