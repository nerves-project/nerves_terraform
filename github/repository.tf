# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
resource "github_repository" "nerves_terraform" {
  name         = "nerves_terraform"
  description  = "Nerves Project’s infrastructure configuration"
  homepage_url = "https://nerves-project.org"
  visibility   = "public"

  has_issues      = true
  has_projects    = true
  has_wiki        = false
  has_discussions = false
  is_template     = false

  allow_forking               = true
  allow_merge_commit          = false
  allow_squash_merge          = true
  allow_rebase_merge          = true
  allow_auto_merge            = false
  allow_update_branch         = true
  delete_branch_on_merge      = true
  web_commit_signoff_required = false

  squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
  squash_merge_commit_message = "COMMIT_MESSAGES"
  merge_commit_title          = "MERGE_MESSAGE"
  merge_commit_message        = "PR_TITLE"

  archive_on_destroy = true

  security_and_analysis {
    secret_scanning {
      status = "enabled"
    }
    secret_scanning_push_protection {
      status = "enabled"
    }
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "github_repository_vulnerability_alerts" "nerves_terraform" {
  repository = github_repository.nerves_terraform.name
  enabled    = true
}

resource "github_repository_collaborator" "gilacost" {
  repository = github_repository.nerves_terraform.name
  username   = "gilacost"
  permission = "admin"
}

resource "github_issue_label" "nerves_terraform" {
  for_each = {
    dependencies = { color = "0366d6", description = "Pull requests that update a dependency file" }
    opentofu     = { color = "F9DB4E", description = "Pull requests that update opentofu code" }
    terraform    = { color = "5C4EE5", description = "Terraform/OpenTofu configuration" }
    tooling      = { color = "0e8a16", description = "Dev tooling, env, and setup (not Terraform config)" }
  }

  repository  = github_repository.nerves_terraform.name
  name        = each.key
  color       = each.value.color
  description = each.value.description
}
