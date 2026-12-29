# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
resource "github_repository_ruleset" "main" {
  name        = "main"
  repository  = github_repository.nerves_terraform.name
  target      = "branch"
  enforcement = "active"

  # Lets a maintainer merge without waiting on the other one.
  bypass_actors {
    actor_id    = 5 # Repository admin role
    actor_type  = "RepositoryRole"
    bypass_mode = "pull_request"
  }

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  rules {
    deletion         = true
    non_fast_forward = true

    pull_request {
      allowed_merge_methods           = ["squash", "rebase"]
      required_approving_review_count = 0
      require_code_owner_review       = true
    }

    required_status_checks {
      # PRs must be up to date with main, so checks ran against what will land.
      strict_required_status_checks_policy = true

      # Gate is the one tofu.yml check: it runs on every PR and fails if the plan failed.
      dynamic "required_check" {
        for_each = toset([
          "Format",
          "Gate",
          "Node Test",
          "REUSE Lint",
          "Security Scan",
          "Validate (.)",
          "Validate (bootstrap/ci)",
          "Validate (bootstrap/identity)",
          "Validate (bootstrap/state)",
          "Validate (github)",
        ])
        content {
          context        = required_check.value
          integration_id = 15368 # GitHub Actions
        }
      }
    }
  }
}
