# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Core-team Identity Center users, groups and limited permission sets.
# Admin access and the Identity Center setup stay click-ops.

data "aws_caller_identity" "current" {}

data "aws_ssoadmin_instances" "this" {}

# The dl bucket comes from the root config.
data "terraform_remote_state" "nerves" {
  backend = "s3"
  config = {
    bucket  = "nerves-tofu-state"
    key     = "nerves/terraform.tfstate"
    region  = "us-east-1"
    profile = var.aws_profile
  }
}

locals {
  account_id        = data.aws_caller_identity.current.account_id
  dl_bucket         = data.terraform_remote_state.nerves.outputs.dl_bucket_arn
  instance_arn      = one(data.aws_ssoadmin_instances.this.arns)
  identity_store_id = one(data.aws_ssoadmin_instances.this.identity_store_ids)

  dl_bucket_actions = ["s3:ListBucket", "s3:ListBucketVersions", "s3:GetBucketLocation"]
  dl_object_actions = [
    "s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:DeleteObject",
    "s3:AbortMultipartUpload", "s3:ListMultipartUploadParts",
  ]

  dl_maintainers = {
    gworkman = { given_name = "Gus", family_name = "Workman", email = "gus@protolux.io" }
  }
}

data "aws_iam_policy_document" "dl_maintainer" {
  # The S3 console lists buckets before opening one.
  statement {
    sid       = "ListBuckets"
    actions   = ["s3:ListAllMyBuckets"]
    resources = ["*"]
  }

  statement {
    sid       = "ListDl"
    actions   = local.dl_bucket_actions
    resources = [local.dl_bucket]
  }

  statement {
    sid       = "ManageDlObjects"
    actions   = local.dl_object_actions
    resources = ["${local.dl_bucket}/*"]
  }

  # Old versions are the undo history: only admins purge them.
  statement {
    sid       = "DenyVersionPurge"
    effect    = "Deny"
    actions   = ["s3:DeleteObjectVersion"]
    resources = ["${local.dl_bucket}/*"]
  }

  # No bucket config, policy, ACL or tagging changes.
  statement {
    sid         = "DenyEverythingElse"
    effect      = "Deny"
    not_actions = concat(local.dl_bucket_actions, local.dl_object_actions)
    resources   = [local.dl_bucket, "${local.dl_bucket}/*"]
  }
}

resource "aws_ssoadmin_permission_set" "dl_maintainer" {
  instance_arn     = local.instance_arn
  name             = "NervesDlMaintainer"
  description      = "Upload and delete files on dl.nerves-project.org."
  session_duration = "PT4H"
}

resource "aws_ssoadmin_permission_set_inline_policy" "dl_maintainer" {
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.dl_maintainer.arn
  inline_policy      = data.aws_iam_policy_document.dl_maintainer.json
}

resource "aws_identitystore_group" "dl_maintainers" {
  identity_store_id = local.identity_store_id
  display_name      = "dl-maintainers"
  description       = "Core team members who maintain files on dl.nerves-project.org."
}

resource "aws_ssoadmin_account_assignment" "dl_maintainers" {
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.dl_maintainer.arn
  principal_type     = "GROUP"
  principal_id       = aws_identitystore_group.dl_maintainers.group_id
  target_type        = "AWS_ACCOUNT"
  target_id          = local.account_id
}

resource "aws_identitystore_user" "dl_maintainer" {
  for_each = local.dl_maintainers

  identity_store_id = local.identity_store_id
  user_name         = each.key
  display_name      = "${each.value.given_name} ${each.value.family_name}"

  name {
    given_name  = each.value.given_name
    family_name = each.value.family_name
  }

  emails {
    value   = each.value.email
    primary = true
  }
}

resource "aws_identitystore_group_membership" "dl_maintainer" {
  for_each = local.dl_maintainers

  identity_store_id = local.identity_store_id
  group_id          = aws_identitystore_group.dl_maintainers.group_id
  member_id         = aws_identitystore_user.dl_maintainer[each.key].user_id
}
