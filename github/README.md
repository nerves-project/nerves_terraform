<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# github

Separate root module for the `nerves-project/nerves_terraform` repo settings and the GitHub Actions variables CI/CD reads (`AWS_PLAN_ROLE_ARN`, `AWS_APPLY_ROLE_ARN`), and the OIDC subject template that pins the CI roles to `tofu.yml`, via the `integrations/github` provider.

Applied by hand by a repo admin, never by CI. See [ci-cd.md](../docs/ci-cd.md) for why.

Auth: export `GITHUB_TOKEN`. Needs admin on the repo: a fine-grained token scoped to this repo with Administration (read/write), Variables (read/write) and Metadata (read), or a classic token with `repo`.

`github_repository` has `prevent_destroy` and `archive_on_destroy`: destroying it would delete the repo.

The repo is private until `public` in [variables.tf](variables.tf) is set to `true`. That switch also adds the ruleset, secret scanning and push protection, which the org's plan only offers on public repos. The ruleset on the default branch blocks force-pushes and deletion, requires a PR with a code owner review, and requires `Gate` from `tofu.yml` plus the `ci` checks (Format, Node Test, REUSE Lint, Security Scan and every Validate job). [CODEOWNERS](../.github/CODEOWNERS) covers `.github/`, `bootstrap/` and `github/`. Repo admins can bypass the ruleset in a PR, so the two maintainers are not blocked on each other. `Gate` runs on every PR and fails if the plan failed, so docs-only PRs pass with the plan skipped. Vulnerability alerts are always on.

Actions must be pinned to a full commit SHA (`sha_pinning_required`); local `./.github/actions/` are not affected. A test checks every `uses:` in `.github/` is a SHA or local.

`GITHUB_TOKEN` defaults to read. Actions may create and approve PRs so the weekly tools job can open PRs; this is safe only while the ruleset requires 0 approvals, and a test fails if that changes.

Fork PR workflow approval stays at GitHub's default for public repos (first-time contributors need approval); fork runs get no secrets or AWS credentials.

`repo_id` is an output: `bootstrap/ci` reads it from this state to build the CI roles' OIDC subject.
