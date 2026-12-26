<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# AGENTS.md

Working norms for this repo. Read before making changes.

## Scope

OpenTofu (`tofu`) config for the Nerves project's AWS infrastructure. Namecheap stays the registrar only. The config stays tooling-agnostic: it never depends on mise, asdf, or a specific shell. Anyone with `tofu` on PATH and valid credentials can run it.

## Golden rules

- **Import-first.** Bring existing cloud resources under management with `import` blocks. Iterate until `tofu plan` shows zero diff, then remove the `import` block. The resource stays; the block is scaffolding.
- **Never apply from a read-only session.** `tofu plan` is fine. `tofu apply` is a deliberate, separate step, never a side effect of inspection.
- **Never destroy by refactor.** Renames and refactors use `moved` blocks. `prevent_destroy` stays on critical resources (buckets, distributions, certificates, functions).
- **Do not Terraform the SSO bootstrap.** The Identity Center setup and admin access secure the state backend, so they stay click-ops. Managing them in Terraform would create a circular trust problem. Core-team users, groups and limited permission sets live in `bootstrap/identity`, applied by hand.
- **CI IAM lives in `bootstrap/`, applied by hand.** The roles CI assumes are code in `bootstrap/ci`, applied by an admin, never by CI. CI must not be able to change its own access.

## Pull requests

- Small and surgical, one concern each. Split by resource group: DNS, mail and CloudFront changes are separate PRs.
- Open with reviewer `fhunleth` and yourself as assignee, and add a label. Run `gh label list` first; a `terraform` label exists.
- Do not hard-wrap the PR body. Let long lines reflow.
- Avoid em dashes. Use commas or colons.
- No `Co-Authored-By` lines and no AI or session trailer links, in commits or PR bodies.
- `main` is the source of truth for the APPLIED config. Do not merge an import or config PR until it has actually been applied.

## Git workflow

- Worktree-first. Work in a git worktree on a `feat/<slug>` branch off `main`, not the primary checkout.
- Git commands that change history or remote state (force-push, rebase, branch deletion, tag moves) run only with the maintainer's explicit go-ahead.

## Terraform style

Terse files. No verbose, AI-style explanatory comments. Let the config speak; comment only what is genuinely non-obvious.

## Tooling

- Pinned versions live in `.tool-versions` (opentofu, awscli, tflint, nodejs, erlang, elixir, trivy). mise reads it too, locally and in CI.
- Every GitHub Action is pinned to a full commit SHA with a `# vX.Y.Z` comment; Dependabot bumps them weekly on Mondays.
- Shared AWS env is in `scripts/nerves_aws_env.sh`, the single source of truth.
- State backend is the S3 bucket from `bootstrap/state`.

## Local working files

Local-only notes live outside git and have their source of truth in the main checkout. A gitignored `CLAUDE.local.md` documents the worktree-seeding convention: copying local-only files (such as `_prep/`) into new worktrees. Edit those files in the main checkout and copy them in, do not treat a worktree copy as canonical.
