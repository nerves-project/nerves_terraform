# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# CI roles: plan (PRs) and apply (main). Applied by an admin, never by CI.

locals {
  account_id = "415856811352"

  # Immutable OIDC subject format (owner@id/repo@id).
  sub_prefix = "repo:nerves-project@1404231/nerves_terraform@${data.terraform_remote_state.github.outputs.repo_id}"

  # Subs from github/'s claim template, pinned to the tofu workflow file.
  workflow = "job_workflow_ref:nerves-project/nerves_terraform/.github/workflows/tofu.yml"
  sub_pr   = "${local.sub_prefix}:pull_request:${local.workflow}@refs/pull/*/merge"
  sub_main = "${local.sub_prefix}:ref:refs/heads/main:${local.workflow}@refs/heads/main"

  state_bucket = "arn:aws:s3:::nerves-tofu-state"
  state_key    = "${local.state_bucket}/nerves/terraform.tfstate"
  # This module's own state: the main config reads its outputs, never writes it.
  ci_state_key = "${local.state_bucket}/bootstrap/ci.tfstate"
  # States the drift check reads to plan the admin-applied modules.
  admin_state_keys = [
    local.ci_state_key,
    "${local.state_bucket}/bootstrap/identity/terraform.tfstate",
    "${local.state_bucket}/github/terraform.tfstate",
  ]

  # Buckets the main config manages.
  buckets = [
    "arn:aws:s3:::dl.nerves-project.org",
    "arn:aws:s3:::nerves-project-ping-logs",
    "arn:aws:s3:::nerves-mail-inbound",
  ]

  mail_forwarder = "nerves-mail-forwarder"
  dl_alerts      = "nerves-dl-alerts"
  dnssec_alias   = "alias/nerves-dnssec"
  ops_email      = "ops@nerves-project.org"

  # Lambdas run in us-east-1, except dl's alerts: S3 invokes only same-region functions.
  lambda_regions = ["us-east-1", "us-east-2"]
}

# The repo ID comes from github/, which creates the repo.
data "terraform_remote_state" "github" {
  backend = "s3"
  config = {
    bucket  = "nerves-tofu-state"
    key     = "github/terraform.tfstate"
    region  = "us-east-1"
    profile = var.aws_profile
  }
}

# Shared with the GHA role: referenced, not managed.
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

data "aws_iam_policy_document" "plan_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.sub_pr, local.sub_main]
    }
  }
}

data "aws_iam_policy_document" "apply_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.sub_main]
    }
  }
}

data "aws_iam_policy_document" "plan" {
  statement {
    sid       = "StateList"
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket]
  }
  statement {
    sid       = "StateRead"
    actions   = ["s3:GetObject"]
    resources = [local.state_key]
  }
  statement {
    sid       = "StateLock"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.state_key}.tflock"]
  }
  statement {
    sid       = "AdminStateRead"
    actions   = ["s3:GetObject"]
    resources = local.admin_state_keys
  }
}

# Add a service here before the main config uses it.
data "aws_iam_policy_document" "apply" {
  statement {
    sid       = "ManagedServices"
    actions   = ["cloudfront:*", "acm:*", "route53:*", "ses:*", "lambda:*", "wafv2:*"]
    resources = ["*"]
  }
  statement {
    sid = "ManagedBuckets"
    actions = [
      "s3:CreateBucket",
      "s3:DeleteBucket*",
      "s3:ListBucket",
      "s3:GetBucket*",
      "s3:Get*Configuration",
      "s3:PutBucket*",
      "s3:Put*Configuration",
    ]
    resources = local.buckets
  }
  statement {
    sid       = "StateList"
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket]
  }
  statement {
    sid       = "StateWrite"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = [local.state_key]
  }
  statement {
    sid       = "StateLock"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.state_key}.tflock"]
  }
  statement {
    sid       = "CiStateRead"
    actions   = ["s3:GetObject"]
    resources = [local.ci_state_key]
  }
  statement {
    sid       = "ManagedLogs"
    actions   = ["logs:*"]
    resources = [for r in local.lambda_regions : "arn:aws:logs:${r}:${local.account_id}:log-group:/aws/lambda/nerves-*"]
  }
  statement {
    sid = "Alarms"
    actions = [
      "cloudwatch:PutMetricAlarm",
      "cloudwatch:DeleteAlarms",
      "cloudwatch:DescribeAlarms",
      "cloudwatch:ListTagsForResource",
      "cloudwatch:TagResource",
      "cloudwatch:UntagResource",
    ]
    resources = ["arn:aws:cloudwatch:*:${local.account_id}:alarm:nerves-*"]
  }
  statement {
    sid = "AlertTopics"
    actions = [
      "sns:CreateTopic",
      "sns:DeleteTopic",
      "sns:GetTopicAttributes",
      "sns:SetTopicAttributes",
      "sns:Subscribe",
      "sns:Unsubscribe",
      "sns:GetSubscriptionAttributes",
      "sns:ListSubscriptionsByTopic",
      "sns:TagResource",
      "sns:UntagResource",
      "sns:ListTagsForResource",
    ]
    resources = ["arn:aws:sns:*:${local.account_id}:nerves-*"]
  }
  # The only IAM action CI may take: handing the Lambda roles to Lambda.
  statement {
    sid       = "PassLambdaRoles"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.mail_forwarder.arn, aws_iam_role.dl_alerts.arn]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }
  # Route 53 signs with the caller's access when it creates a key-signing key.
  statement {
    sid       = "DnssecKey"
    actions   = ["kms:DescribeKey", "kms:GetPublicKey", "kms:Sign"]
    resources = [aws_kms_key.dnssec.arn]
  }
  statement {
    sid       = "DnssecKeyGrant"
    actions   = ["kms:CreateGrant"]
    resources = [aws_kms_key.dnssec.arn]
    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
  }
  statement {
    sid           = "DenyIam"
    effect        = "Deny"
    actions       = ["iam:*"]
    not_resources = [aws_iam_role.mail_forwarder.arn, aws_iam_role.dl_alerts.arn]
  }
  statement {
    sid         = "DenyLambdaRoleChanges"
    effect      = "Deny"
    not_actions = ["iam:PassRole"]
    resources   = [aws_iam_role.mail_forwarder.arn, aws_iam_role.dl_alerts.arn]
  }
  statement {
    sid    = "DenyIdentity"
    effect = "Deny"
    actions = [
      "organizations:*",
      "sso:*",
      "sso-directory:*",
      "identitystore:*",
      "account:*",
    ]
    resources = ["*"]
  }
  statement {
    sid       = "DenyStateBucketConfig"
    effect    = "Deny"
    actions   = ["s3:DeleteBucket*", "s3:PutBucket*", "s3:Put*Configuration"]
    resources = [local.state_bucket]
  }
  statement {
    sid       = "DenyStateHistoryDelete"
    effect    = "Deny"
    actions   = ["s3:DeleteObjectVersion"]
    resources = ["${local.state_bucket}/*"]
  }
  statement {
    sid     = "DenyAdminState"
    effect  = "Deny"
    actions = ["s3:PutObject*", "s3:DeleteObject*"]
    resources = [
      "${local.state_bucket}/bootstrap/*",
      "${local.state_bucket}/github/*",
    ]
  }
  # Release artifacts belong to the GHA role.
  statement {
    sid       = "DenyDlObjectDelete"
    effect    = "Deny"
    actions   = ["s3:DeleteObject", "s3:DeleteObjectVersion"]
    resources = ["arn:aws:s3:::dl.nerves-project.org/*"]
  }
}

# Reads the main config's refresh needs, shared by both roles. No object reads.
data "aws_iam_policy_document" "read" {
  statement {
    sid = "BucketConfig"
    actions = [
      "s3:ListBucket",
      "s3:GetBucket*",
      "s3:GetAccelerateConfiguration",
      "s3:GetEncryptionConfiguration",
      "s3:GetLifecycleConfiguration",
      "s3:GetReplicationConfiguration",
    ]
    resources = local.buckets
  }
  statement {
    sid = "Describe"
    actions = [
      "acm:DescribeCertificate",
      "acm:ListTagsForCertificate",
      "cloudfront:DescribeFunction",
      "cloudfront:GetDistribution",
      "cloudfront:GetFunction",
      "cloudfront:GetOriginAccessControl",
      "cloudfront:ListTagsForResource",
      "cloudwatch:DescribeAlarms",
      "cloudwatch:ListTagsForResource",
      "kms:ListAliases",
      "logs:DescribeLogGroups",
      "route53:GetDNSSEC",
      "route53:GetHostedZone",
      "route53:ListResourceRecordSets",
      "route53:ListTagsForResource",
      "ses:DescribeActiveReceiptRuleSet",
      "ses:DescribeReceiptRule",
      "ses:DescribeReceiptRuleSet",
      "ses:GetEmailIdentity",
      "ses:ListTagsForResource",
    ]
    resources = ["*"]
  }
  statement {
    sid = "Functions"
    actions = [
      "lambda:GetFunction",
      "lambda:GetFunctionCodeSigningConfig",
      "lambda:GetPolicy",
      "lambda:ListTags",
      "lambda:ListVersionsByFunction",
    ]
    resources = [for r in local.lambda_regions : "arn:aws:lambda:${r}:${local.account_id}:function:nerves-*"]
  }
  statement {
    sid       = "LogTags"
    actions   = ["logs:ListTagsForResource"]
    resources = [for r in local.lambda_regions : "arn:aws:logs:${r}:${local.account_id}:log-group:/aws/lambda/nerves-*"]
  }
  statement {
    sid = "Topics"
    actions = [
      "sns:GetSubscriptionAttributes",
      "sns:GetTopicAttributes",
      "sns:ListSubscriptionsByTopic",
      "sns:ListTagsForResource",
    ]
    resources = ["arn:aws:sns:us-east-1:${local.account_id}:nerves-*"]
  }
  statement {
    sid       = "DnssecKeyRead"
    actions   = ["kms:DescribeKey"]
    resources = [aws_kms_key.dnssec.arn]
  }
}

resource "aws_iam_policy" "read" {
  name        = "nerves-terraform-read"
  description = "Reads for OpenTofu plan and apply of nerves-project/nerves_terraform"
  policy      = data.aws_iam_policy_document.read.json
}

resource "aws_iam_role" "plan" {
  name               = "nerves-terraform-plan"
  description        = "GitHub Actions OpenTofu plan for nerves-project/nerves_terraform"
  assume_role_policy = data.aws_iam_policy_document.plan_trust.json
}

resource "aws_iam_role_policy_attachment" "plan_read" {
  role       = aws_iam_role.plan.name
  policy_arn = aws_iam_policy.read.arn
}

resource "aws_iam_role_policy" "plan" {
  name   = "nerves-terraform-plan"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.plan.json
}

# Refresh reads for the drift check of bootstrap/ci and bootstrap/identity. Plan role only: the apply role denies IAM and identity.
data "aws_iam_policy_document" "admin_read" {
  statement {
    sid       = "Unscoped"
    actions   = ["iam:ListOpenIDConnectProviders", "sso:ListInstances"]
    resources = ["*"]
  }
  statement {
    sid       = "OidcProvider"
    actions   = ["iam:GetOpenIDConnectProvider"]
    resources = [data.aws_iam_openid_connect_provider.github.arn]
  }
  statement {
    sid = "Roles"
    actions = [
      "iam:GetRole",
      "iam:GetRolePolicy",
      "iam:ListAttachedRolePolicies",
      "iam:ListRolePolicies",
      "iam:ListRoleTags",
    ]
    resources = [
      aws_iam_role.plan.arn,
      aws_iam_role.apply.arn,
      aws_iam_role.mail_forwarder.arn,
      aws_iam_role.dl_alerts.arn,
    ]
  }
  # The data source only calls GetRole, which carries the tags. Not its policies.
  statement {
    sid       = "GhaRole"
    actions   = ["iam:GetRole"]
    resources = [data.aws_iam_role.gha.arn]
  }
  statement {
    sid       = "ReadPolicy"
    actions   = ["iam:GetPolicy", "iam:GetPolicyVersion", "iam:ListPolicyTags"]
    resources = [aws_iam_policy.read.arn]
  }
  statement {
    sid       = "DnssecKeyConfig"
    actions   = ["kms:GetKeyPolicy", "kms:GetKeyRotationStatus", "kms:ListResourceTags"]
    resources = [aws_kms_key.dnssec.arn]
  }
  statement {
    sid       = "Budget"
    actions   = ["budgets:ViewBudget", "budgets:ListTagsForResource"]
    resources = [aws_budgets_budget.monthly.arn]
  }
  statement {
    sid = "PermissionSets"
    actions = [
      "sso:DescribePermissionSet",
      "sso:GetInlinePolicyForPermissionSet",
      "sso:ListAccountAssignments",
      "sso:ListTagsForResource",
    ]
    resources = [
      "arn:aws:sso:::instance/*",
      "arn:aws:sso:::permissionSet/*/*",
      "arn:aws:sso:::account/${local.account_id}",
    ]
  }
  statement {
    sid = "IdentityStore"
    actions = [
      "identitystore:DescribeGroup",
      "identitystore:DescribeGroupMembership",
      "identitystore:DescribeUser",
    ]
    resources = [
      "arn:aws:identitystore::${local.account_id}:identitystore/*",
      "arn:aws:identitystore:::group/*",
      "arn:aws:identitystore:::membership/*",
      "arn:aws:identitystore:::user/*",
    ]
  }
}

resource "aws_iam_role_policy" "plan_admin_read" {
  name   = "nerves-terraform-plan-admin-read"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.admin_read.json
}

resource "aws_iam_role" "apply" {
  name               = "nerves-terraform-apply"
  description        = "GitHub Actions OpenTofu apply for nerves-project/nerves_terraform"
  assume_role_policy = data.aws_iam_policy_document.apply_trust.json
}

# Apply re-plans, so it needs reads beyond ManagedServices.
resource "aws_iam_role_policy_attachment" "apply_read" {
  role       = aws_iam_role.apply.name
  policy_arn = aws_iam_policy.read.arn
}

resource "aws_iam_role_policy" "apply" {
  name   = "nerves-terraform-apply"
  role   = aws_iam_role.apply.id
  policy = data.aws_iam_policy_document.apply.json
}

data "aws_iam_policy_document" "lambda_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "mail_forwarder" {
  statement {
    sid       = "ReadInbound"
    actions   = ["s3:GetObject"]
    resources = ["arn:aws:s3:::nerves-mail-inbound/*"]
  }
  statement {
    sid       = "Send"
    actions   = ["ses:SendRawEmail", "ses:SendEmail"]
    resources = ["arn:aws:ses:us-east-1:${local.account_id}:identity/*"]
  }
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:us-east-1:${local.account_id}:log-group:/aws/lambda/${local.mail_forwarder}:*"]
  }
}

resource "aws_iam_role" "mail_forwarder" {
  name               = local.mail_forwarder
  description        = "Lambda execution role for the SES mail forwarder"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

resource "aws_iam_role_policy" "mail_forwarder" {
  name   = local.mail_forwarder
  role   = aws_iam_role.mail_forwarder.id
  policy = data.aws_iam_policy_document.mail_forwarder.json
}

data "aws_iam_policy_document" "dl_alerts" {
  statement {
    sid       = "Publish"
    actions   = ["sns:Publish"]
    resources = ["arn:aws:sns:us-east-1:${local.account_id}:nerves-alerts"]
  }
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:us-east-2:${local.account_id}:log-group:/aws/lambda/${local.dl_alerts}:*"]
  }
}

resource "aws_iam_role" "dl_alerts" {
  name               = local.dl_alerts
  description        = "Lambda execution role for the dl change alerts"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

resource "aws_iam_role_policy" "dl_alerts" {
  name   = local.dl_alerts
  role   = aws_iam_role.dl_alerts.id
  policy = data.aws_iam_policy_document.dl_alerts.json
}

# Release uploads to dl use it. Read only, so dl alerts can skip them.
data "aws_iam_role" "gha" {
  name = "GHA"
}

# Route 53 DNSSEC key-signing keys for the main config's zones.
data "aws_iam_policy_document" "dnssec_key" {
  statement {
    sid       = "AccountAdmin"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_id}:root"]
    }
  }
  statement {
    sid       = "Route53Dnssec"
    actions   = ["kms:DescribeKey", "kms:GetPublicKey", "kms:Sign"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["dnssec-route53.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:route53:::hostedzone/*"]
    }
  }
  statement {
    sid       = "Route53DnssecGrant"
    actions   = ["kms:CreateGrant"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["dnssec-route53.amazonaws.com"]
    }
    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:route53:::hostedzone/*"]
    }
  }
}

resource "aws_kms_key" "dnssec" {
  description              = "Route 53 DNSSEC key-signing keys"
  customer_master_key_spec = "ECC_NIST_P256"
  key_usage                = "SIGN_VERIFY"
  policy                   = data.aws_iam_policy_document.dnssec_key.json

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "dnssec" {
  name          = local.dnssec_alias
  target_key_id = aws_kms_key.dnssec.key_id
}

# Account-wide cost alarm, here so CI cannot change it.
resource "aws_budgets_budget" "monthly" {
  name         = "nerves-monthly"
  budget_type  = "COST"
  limit_amount = "4"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  dynamic "notification" {
    for_each = toset(["ACTUAL", "FORECASTED"])
    content {
      comparison_operator        = "GREATER_THAN"
      threshold                  = 100
      threshold_type             = "PERCENTAGE"
      notification_type          = notification.value
      subscriber_email_addresses = [local.ops_email]
    }
  }
}
