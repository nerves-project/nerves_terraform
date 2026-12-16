# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
locals {
  account_id = "415856811352"
}

# Role names must match bootstrap/ci.
resource "github_actions_variable" "aws_plan_role_arn" {
  repository    = github_repository.nerves_terraform.name
  variable_name = "AWS_PLAN_ROLE_ARN"
  value         = "arn:aws:iam::${local.account_id}:role/nerves-terraform-plan"
}

resource "github_actions_variable" "aws_apply_role_arn" {
  repository    = github_repository.nerves_terraform.name
  variable_name = "AWS_APPLY_ROLE_ARN"
  value         = "arn:aws:iam::${local.account_id}:role/nerves-terraform-apply"
}

# Pins OIDC subs to the workflow file; bootstrap/ci trusts these subs.
resource "github_actions_repository_oidc_subject_claim_customization_template" "nerves_terraform" {
  repository         = github_repository.nerves_terraform.name
  use_default        = false
  include_claim_keys = ["repo", "context", "job_workflow_ref"]
}

# Lets the weekly tools job open PRs with GITHUB_TOKEN. Safe only while the ruleset requires 0 approvals: the bot cannot satisfy code owner review on CI paths.
resource "github_workflow_repository_permissions" "nerves_terraform" {
  repository                       = github_repository.nerves_terraform.name
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = true
}

resource "github_actions_repository_permissions" "nerves_terraform" {
  repository           = github_repository.nerves_terraform.name
  enabled              = true
  allowed_actions      = "all"
  sha_pinning_required = true
}
