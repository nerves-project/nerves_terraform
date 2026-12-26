<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# Contributing

## Making a change

1. Branch off `main` and edit the config.
2. Check it locally (below), then open a PR. One concern per PR: a mail alias, a DNS record and a CloudFront change are three PRs.
3. CI checks the PR and posts the `tofu plan` as a comment. Review it, see [The plan is the contract](#the-plan-is-the-contract).
4. Merge. CD on `main` applies the reviewed plan.

PRs from forks get no `tofu plan`: forks get no OIDC token. A maintainer pushes the branch to this repo to get one.

Renames and refactors use `moved` blocks, never a destroy and create. Critical resources keep `prevent_destroy`.

## The plan is the contract

Every PR that touches the root config gets a `tofu plan` comment. A reviewer, human or agent, reads it: what is added, changed and destroyed, and anything unexpected. On merge, CD re-plans on `main` and applies only if the new plan is identical to the reviewed one. If anything changed in between (another merge, drift in AWS), the apply stops with `plan-changed` and nothing is applied: update the branch, check the new plan, and merge again. So merge apply-triggering PRs one at a time.

## Checks

Run these before pushing. CI runs the same ones, except actionlint.

```sh
tofu fmt -check -recursive
```

In each module you touch (`.`, `bootstrap/state`, `bootstrap/ci`, `bootstrap/identity`, `github`):

```sh
export TFLINT_CONFIG_FILE="$(git rev-parse --show-toplevel)/.tflint.hcl"
tofu init -backend=false && tofu validate && tofu test
tflint --init && tflint
```

For changes under `functions/`, run `node --test "functions/**/*.test.js"`. For workflow changes, run `actionlint`. For scripts, run `shellcheck`. For the security scan, run `trivy config --skip-check-update --ignorefile .trivyignore.yaml .`: HIGH and CRITICAL findings fail CI. Fix them, or accept one in `.trivyignore.yaml`, scoped to its file with a reason; that entry is reviewed like code. For licensing, run `reuse lint` (CI uses the official `fsfe/reuse-action`): every file needs an SPDX header or a `REUSE.toml` entry.

## Tests

Tests live in `<module>/tests/*.tftest.hcl`. They plan only, with mocked providers, so they need no credentials. They guard what matters, such as the DNS records, the CI roles' scope and the repo's merge settings, not every attribute. Add or update a test when a change touches one of those guardrails.

## Style

Terse config. Comment only what is not obvious from the code. Workflow steps are named and separated by a blank line.

Every action is pinned to a full commit SHA with a `# vX.Y.Z` comment; Dependabot bumps them weekly on Mondays. See [Pinned actions](docs/ci-cd.md#pinned-actions).

## Admin-applied modules

`bootstrap/state`, `bootstrap/ci` and `github/` hold CI's own access, so CI never applies them. Open a PR as usual. CI posts no plan for them, so run `tofu plan` in the module and paste its output in the PR description or a comment, from `OpenTofu will perform the following actions:` down to the `Plan:` line. Once it is merged, an admin applies it by hand and checks the apply matches that plan. A change that starts using a new AWS service, resource type or bucket first adds its reads, and for a new service its writes, in `bootstrap/ci`. See [docs/ci-cd.md](docs/ci-cd.md).

## Run it locally

You need a user in the account's IAM Identity Center. An admin adds it under Users, then assigns it to the account under AWS accounts with the `ReadOnlyAccess` permission set, or `Admin` for those who apply `bootstrap/`.

Tools are pinned in `.tool-versions`: run `mise install`, or with asdf `asdf plugin add opentofu && asdf plugin add awscli && asdf plugin add tflint && asdf plugin add nodejs && asdf plugin add erlang && asdf plugin add elixir && asdf plugin add trivy && asdf install`. Erlang and Elixir are only needed for the [smoke tests](docs/ci-cd.md#smoke-tests). The account values (portal URL, account ID, region) are in [scripts/nerves_aws_env.sh](scripts/nerves_aws_env.sh); they are not secrets.

```sh
source scripts/nerves_aws_env.sh   # mise does this on cd
./scripts/nerves_aws_login.sh      # ReadOnlyAccess by default
tofu init && tofu plan
```

The login script seeds the `nerves` SSO profile and opens the browser only when the session has expired. No keys are written to disk. For admin work, `NERVES_AWS_ROLE_NAME=Admin ./scripts/nerves_aws_login.sh`, where `Admin` is the permission set name.

State is in `s3://nerves-tofu-state` with S3 locking; `tofu init` picks it up from [backend.tf](backend.tf). `tofu plan` is safe. Applying the main config is CD's job; do not apply it from your machine.
