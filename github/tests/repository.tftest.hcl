# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
mock_provider "github" {}

# Private until the flip: rulesets and secret scanning are not available on private repos on the org's plan.
run "private_by_default" {
  command = plan

  assert {
    condition = (
      github_repository.nerves_terraform.visibility == "private" &&
      !github_repository.nerves_terraform.allow_forking &&
      length(github_repository.nerves_terraform.security_and_analysis) == 0 &&
      length(github_repository_ruleset.main) == 0
    )
    error_message = "By default the repo is private, with no forking, secret scanning or ruleset."
  }
}

run "public" {
  command = plan

  variables {
    public = true
  }

  assert {
    condition     = github_repository.nerves_terraform.visibility == "public" && length(github_repository_ruleset.main) == 1
    error_message = "public = true must make the repo public and add the ruleset."
  }
}

run "merge_settings" {
  command = plan

  assert {
    condition     = github_repository.nerves_terraform.name == "nerves_terraform"
    error_message = "Repo must be nerves_terraform."
  }

  assert {
    condition = (
      !github_repository.nerves_terraform.allow_merge_commit &&
      github_repository.nerves_terraform.allow_squash_merge &&
      github_repository.nerves_terraform.allow_rebase_merge
    )
    error_message = "Merge methods must be squash and rebase only."
  }

  assert {
    condition     = !github_repository.nerves_terraform.allow_auto_merge
    error_message = "Auto-merge must stay off."
  }

  assert {
    condition     = github_repository.nerves_terraform.delete_branch_on_merge
    error_message = "Branches must be deleted on merge."
  }

  assert {
    condition     = github_repository.nerves_terraform.allow_update_branch
    error_message = "Update branch suggestion must stay on."
  }

  assert {
    condition = (
      github_repository.nerves_terraform.squash_merge_commit_title == "COMMIT_OR_PR_TITLE" &&
      github_repository.nerves_terraform.squash_merge_commit_message == "COMMIT_MESSAGES"
    )
    error_message = "Squash commit title and message changed."
  }
}

run "actions_variables" {
  command = plan

  assert {
    condition     = github_actions_variable.aws_plan_role_arn.variable_name == "AWS_PLAN_ROLE_ARN"
    error_message = "Plan role variable must be AWS_PLAN_ROLE_ARN."
  }

  assert {
    condition     = github_actions_variable.aws_apply_role_arn.variable_name == "AWS_APPLY_ROLE_ARN"
    error_message = "Apply role variable must be AWS_APPLY_ROLE_ARN."
  }

  assert {
    condition = (
      github_actions_variable.aws_plan_role_arn.value == "arn:aws:iam::415856811352:role/nerves-terraform-plan" &&
      github_actions_variable.aws_apply_role_arn.value == "arn:aws:iam::415856811352:role/nerves-terraform-apply"
    )
    error_message = "Role ARNs must match the bootstrap/ci role names."
  }

  assert {
    condition = (
      github_actions_variable.aws_plan_role_arn.repository == "nerves_terraform" &&
      github_actions_variable.aws_apply_role_arn.repository == "nerves_terraform"
    )
    error_message = "Variables must target nerves_terraform."
  }
}

run "oidc_subject_template" {
  command = plan

  assert {
    condition = (
      github_actions_repository_oidc_subject_claim_customization_template.nerves_terraform.repository == "nerves_terraform" &&
      !github_actions_repository_oidc_subject_claim_customization_template.nerves_terraform.use_default
    )
    error_message = "OIDC subject template must be custom on nerves_terraform."
  }

  assert {
    condition     = github_actions_repository_oidc_subject_claim_customization_template.nerves_terraform.include_claim_keys == tolist(["repo", "context", "job_workflow_ref"])
    error_message = "Sub must be repo, context, job_workflow_ref in that order: bootstrap/ci trust policies match it."
  }
}

run "default_branch_ruleset" {
  command = plan

  variables {
    public = true
  }

  assert {
    condition = (
      github_repository_ruleset.main[0].enforcement == "active" &&
      contains(github_repository_ruleset.main[0].conditions[0].ref_name[0].include, "~DEFAULT_BRANCH")
    )
    error_message = "Ruleset must be active on the default branch."
  }

  assert {
    condition = (
      github_repository_ruleset.main[0].rules[0].deletion &&
      github_repository_ruleset.main[0].rules[0].non_fast_forward &&
      github_repository_ruleset.main[0].rules[0].pull_request[0].require_code_owner_review
    )
    error_message = "Default branch must block deletion and force-push and require a code owner reviewed PR."
  }

  assert {
    condition = (
      length(github_repository_ruleset.main[0].bypass_actors) == 1 &&
      github_repository_ruleset.main[0].bypass_actors[0].actor_type == "RepositoryRole" &&
      github_repository_ruleset.main[0].bypass_actors[0].actor_id == 5 &&
      github_repository_ruleset.main[0].bypass_actors[0].bypass_mode == "pull_request"
    )
    error_message = "Only repo admins may bypass, and only through a PR."
  }

  assert {
    condition = alltrue([
      for c in ["Format", "Gate", "Node Test", "REUSE Lint", "Security Scan", "Validate (.)", "Validate (bootstrap/ci)", "Validate (bootstrap/state)", "Validate (github)"] :
      contains(github_repository_ruleset.main[0].rules[0].required_status_checks[0].required_check[*].context, c)
    ])
    error_message = "Gate and every ci check must be required."
  }
}

run "secret_scanning" {
  command = plan

  variables {
    public = true
  }

  assert {
    condition = (
      github_repository.nerves_terraform.security_and_analysis[0].secret_scanning[0].status == "enabled" &&
      github_repository.nerves_terraform.security_and_analysis[0].secret_scanning_push_protection[0].status == "enabled"
    )
    error_message = "Secret scanning and push protection must be on."
  }

  assert {
    condition     = github_repository_vulnerability_alerts.nerves_terraform.enabled
    error_message = "Dependabot vulnerability alerts must be on."
  }
}

run "workflow_permissions" {
  command = plan

  variables {
    public = true
  }

  assert {
    condition = (
      github_workflow_repository_permissions.nerves_terraform.repository == "nerves_terraform" &&
      github_workflow_repository_permissions.nerves_terraform.default_workflow_permissions == "read"
    )
    error_message = "GITHUB_TOKEN must default to read on nerves_terraform."
  }

  assert {
    condition = (
      github_repository_ruleset.main[0].rules[0].pull_request[0].required_approving_review_count == 0 ||
      !github_workflow_repository_permissions.nerves_terraform.can_approve_pull_request_reviews
    )
    error_message = "Ruleset requires approvals, so Actions must not approve PRs: set can_approve_pull_request_reviews = false."
  }
}

run "sha_pinning" {
  command = plan

  assert {
    condition = (
      github_actions_repository_permissions.nerves_terraform.repository == "nerves_terraform" &&
      github_actions_repository_permissions.nerves_terraform.enabled &&
      github_actions_repository_permissions.nerves_terraform.allowed_actions == "all" &&
      github_actions_repository_permissions.nerves_terraform.sha_pinning_required
    )
    error_message = "Actions must stay enabled with all actions allowed, and require SHA pinning."
  }

  assert {
    condition = alltrue(flatten([
      for f in fileset("${path.module}/../.github", "**/*.{yml,yaml}") : [
        for u in regexall("uses:\\s*([^\\s#]+)", file("${path.module}/../.github/${f}")) :
        can(regex("^\\./|@[0-9a-f]{40}$", u[0]))
      ]
    ]))
    error_message = "Every action in .github/ must be local or pinned to a full 40-char commit SHA."
  }
}

run "access_and_labels" {
  command = plan

  assert {
    condition     = github_repository_collaborator.gilacost.permission == "admin"
    error_message = "gilacost must be a repo admin: only admins can bypass the ruleset."
  }

  assert {
    condition     = toset(keys(github_issue_label.nerves_terraform)) == toset(["dependencies", "opentofu", "terraform", "tooling"])
    error_message = "Labels used by PRs and the tools job (tooling) must exist."
  }
}
