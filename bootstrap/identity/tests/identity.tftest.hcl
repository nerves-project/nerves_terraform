# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Plan-only: assertions read the policy document inputs, since the mocked json is fake.

mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Id\":\"dl_maintainer\"}" }
  }

  mock_data "aws_ssoadmin_instances" {
    defaults = {
      arns               = ["arn:aws:sso:::instance/ssoins-mock"]
      identity_store_ids = ["d-mock"]
    }
  }

  mock_data "aws_caller_identity" {
    defaults = { account_id = "415856811352" }
  }

  mock_resource "aws_ssoadmin_permission_set" {
    defaults = { arn = "arn:aws:sso:::permissionSet/ssoins-mock/ps-mock" }
  }

  mock_resource "aws_identitystore_group" {
    defaults = { group_id = "00000000-0000-0000-0000-000000000000" }
  }
}

override_data {
  target = data.terraform_remote_state.nerves
  values = { outputs = { dl_bucket_arn = "arn:aws:s3:::dl.nerves-project.org" } }
}

run "dl_maintainer_scope" {
  command = plan

  assert {
    condition     = aws_ssoadmin_permission_set_inline_policy.dl_maintainer.inline_policy == data.aws_iam_policy_document.dl_maintainer.json
    error_message = "The permission set must use the dl maintainer document."
  }

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.dl_maintainer.statement : [
        for r in s.resources : contains(["arn:aws:s3:::dl.nerves-project.org", "arn:aws:s3:::dl.nerves-project.org/*"], r)
      ] if toset(s.actions) != toset(["s3:ListAllMyBuckets"])
    ]))
    error_message = "The dl maintainer policy may only target the dl bucket, apart from listing bucket names."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.dl_maintainer.statement :
      s.not_actions == null && s.not_resources == null && alltrue([for a in s.actions : startswith(a, "s3:") && !strcontains(a, "*")])
      if coalesce(s.effect, "Allow") == "Allow"
    ])
    error_message = "Allow statements must be plain, S3 only, without wildcards."
  }

  assert {
    condition = anytrue([
      for s in data.aws_iam_policy_document.dl_maintainer.statement :
      s.effect == "Deny" && try(contains(s.actions, "s3:DeleteObjectVersion"), false)
    ])
    error_message = "The dl maintainer policy must Deny s3:DeleteObjectVersion."
  }

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.dl_maintainer.statement : [
        for a in s.actions : !contains(["s3:DeleteObjectVersion", "s3:PutBucketPolicy", "s3:PutBucketVersioning", "s3:PutLifecycleConfiguration"], a)
      ] if coalesce(s.effect, "Allow") == "Allow"
    ]))
    error_message = "Only admins purge versions or change bucket config."
  }
}

run "only_dl_assignment" {
  command = plan

  assert {
    condition = (
      aws_ssoadmin_account_assignment.dl_maintainers.permission_set_arn == aws_ssoadmin_permission_set.dl_maintainer.arn &&
      aws_ssoadmin_account_assignment.dl_maintainers.principal_type == "GROUP" &&
      aws_ssoadmin_account_assignment.dl_maintainers.target_id == "415856811352"
    )
    error_message = "The only assignment is NervesDlMaintainer to the dl-maintainers group on this account."
  }

  assert {
    condition     = aws_ssoadmin_permission_set.dl_maintainer.name == "NervesDlMaintainer"
    error_message = "This module must not manage the Admin or ReadOnlyAccess permission sets."
  }

  assert {
    condition = alltrue([
      for k, m in aws_identitystore_group_membership.dl_maintainer :
      m.group_id == aws_identitystore_group.dl_maintainers.group_id
    ])
    error_message = "Every user goes into dl-maintainers."
  }
}
