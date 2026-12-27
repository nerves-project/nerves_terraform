<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# CI/CD

How OpenTofu runs from GitHub Actions in this repo.

## How it works

- **Advisory CI** on every PR: `tofu fmt -check`, `tofu validate`, `tofu test`, tflint, and `node --test` for `functions/`. Warnings from `tofu validate` and `tofu test`, such as deprecated arguments, fail the job. No credentials, no state.
- **Security scan** on every PR: `trivy config` checks every module for IaC misconfigurations. HIGH and CRITICAL findings fail CI; MEDIUM and LOW are listed in the log only. Accepted risks live in `.trivyignore.yaml`, scoped to a file with a reason, and are reviewed like code. The checks ship with the trivy pinned in `.tool-versions`, so new rules arrive only with a version bump PR.
- **REUSE lint** on every PR: the official [`fsfe/reuse-action`](https://reuse.software/dev/#github-actions) runs `reuse lint`, which fails if a file has no SPDX copyright and licence, from a header or `REUSE.toml`.
- **Tests** live in `<module>/tests/*.tftest.hcl`: plan-only with mocked providers, checking guardrails such as the CI roles' scope and the repo's merge settings.
- **Plan** on every PR that changes a root module input (`*.tf`, the lock file, `.tool-versions`, `functions/`, the tofu workflow and actions): `dflook/tofu-plan` runs `tofu plan` and posts it as a PR comment, updated on each push.
- **Apply** on merge to `main`: `dflook/tofu-apply` re-plans and applies only if the fresh plan matches the plan in the merged PR's comment. `auto_approve` is off, so a direct push to `main` without a PR does not apply.

## Gate

`tofu.yml` runs on every PR and every push to `main`. Its `Changes` job uses `dorny/paths-filter` with the one list of root module inputs: `Plan` runs on a PR, and `Apply` on a push, only when one of them changed. The `Gate` job uses `re-actors/alls-green` and always runs last on PRs: it fails if `Changes` or `Plan` failed or was cancelled, and passes if each succeeded or `Plan` was skipped. So a failed plan blocks the merge, and a docs-only PR passes with `Plan` skipped.

The `main` ruleset in [github/](../github/README.md) requires `Gate` plus the `ci.yml` checks, which run on every PR. Those stay in `ci.yml` because they need no credentials, and the CI roles trust only `tofu.yml`.

The ruleset also requires a PR to be up to date with `main` before merging, so the checks ran against what lands. Use "Update branch" or rebase; when a person does it, the push also runs the plan and `Gate`, which the tools job PRs need anyway.

## Tool versions

`.tool-versions` holds every tool version: mise installs them in CI, `erlef/setup-beam` reads its Erlang and Elixir versions for the smoke tests, and the plan and apply jobs pass its OpenTofu version to dflook. `bootstrap/ci` and `github/` also set `required_version = "~> 1.13.0"` as a guard; bump that range in the same PR when `.tool-versions` moves to a new minor.

## Weekly updates

Mondays, and on demand from the Actions tab, `updates.yml` opens or refreshes a PR on `updates/tools` (label `tooling`) that bumps `.tool-versions` to the latest releases, via [scripts/update_tool_versions.sh](../scripts/update_tool_versions.sh). The branch is rewritten on each run. The Node.js major stays with the Lambda runtime and the Erlang major is held; Elixir follows the Erlang OTP major. A new OpenTofu minor also moves `required_version` in `bootstrap/ci` and `github/`. Majors are bumped by hand. `.tool-versions` is a `tofu.yml` input, so its changes get a reviewed plan, which should show no changes.

The PR is opened with `GITHUB_TOKEN`, whose events trigger no workflows, so the job then dispatches `ci.yml` on the branch. Its checks report on the PR's head commit, so the `ci.yml` checks pass as usual. The plan and `Gate` need a `pull_request` event: close and reopen the PR to get one before merging. Opening the PR needs "Allow GitHub Actions to create and approve pull requests", which `github/` manages.

## Pinned actions

A tag is a movable label; a commit SHA is not. Every action, GitHub's own `actions/*` included, is pinned to a full SHA with a `# vX.Y.Z` comment. The repo enforces it: [github/](../github/README.md) sets "Require actions to be pinned to a full-length commit SHA", so a tag ref fails the run.

The risk is a hijacked tag running attacker code with the apply role: in March 2025 the `tj-actions/changed-files` tags were moved to code that leaked CI secrets. Dependabot ([.github/dependabot.yml](../.github/dependabot.yml)) bumps them weekly on Mondays as reviewed PRs that update the SHA and the comment together.

## Provider updates

Dependabot also bumps the OpenTofu providers weekly on Mondays in `.`, `bootstrap/state`, `bootstrap/ci` and `github/`, updating the version constraint and `.terraform.lock.hcl`. Minor and patch bumps come as one PR per module; majors come alone and are reviewed by hand. Root PRs get a plan and apply on merge. `bootstrap/` and `github/` PRs need an admin apply after merge, see [Applied by hand](#applied-by-hand-never-by-ci).

## Credentials

AWS through GitHub OIDC, no stored keys. Two roles, defined in [bootstrap/ci](../bootstrap/ci/README.md):

- `nerves-terraform-plan`: trusted for PRs and `main`. Scoped reads of the resources the main config manages (no S3 object reads, so no stored mail), plus state read and lock, and read-only refreshes of `bootstrap/ci` and `bootstrap/identity` for the [drift check](#drift-check).
- `nerves-terraform-apply`: trusted for `main` only. Full S3, CloudFront, ACM, Route 53, SES, Lambda and WAF, DNSSEC signing with the DNSSEC KMS key, with explicit denies on IAM (except passing the Lambda roles to Lambda) and identity, the state bucket's config and history, the admin-applied state keys, and deleting dl objects.

Both trust only OIDC tokens from jobs in `tofu.yml`, via the subject template in `github/`. See [OIDC subject format](../bootstrap/ci/README.md#oidc-subject-format).

The role ARNs reach the workflow as GitHub Actions variables (`AWS_PLAN_ROLE_ARN`, `AWS_APPLY_ROLE_ARN`). There are no repo secrets.

## Applied by hand, never by CI

`bootstrap/state`, `bootstrap/ci` and `github/` are applied by an admin. They hold CI's own access: the state bucket, the roles CI assumes, and the repo settings and variables. Letting CI apply them would let a merge widen its own access, and `github/` would also need a GitHub admin token in CI.

A PR that starts using a new AWS service, resource type or bucket first adds its reads to `nerves-terraform-read` and, for a new service, its writes to the apply role in `bootstrap/ci`, applied by an admin.

## Accepted risk

- Every merge to `main` applies. The `main` ruleset in [github/](../github/README.md) requires a PR and green checks, but a code owner approval only for `.github/`, `bootstrap/` and `github/`. So a root config change applies on merge with no human approval, and repo admins can bypass review in a PR.
- Mitigations: the apply role trusts only `main`, the apply runs only a plan that matches the one posted on the PR, and `prevent_destroy` guards critical resources against a destroy by refactor (use `moved` blocks).
- Console changes to managed resources are reverted by the next apply.

## Drift check

Weekly on Mondays, and on demand from the Actions tab, the `drift` job in `tofu.yml` runs `dflook/tofu-check` on `main` with the plan role. If the plan shows changes, it opens a `Drift detected` issue (label `drift`) with the run link, or comments on the open one. A clean run closes it. Fix it with a PR: its plan either adopts the change into the config or reverts it on apply.

The `drift-admin` job does the same for `bootstrap/ci` and `bootstrap/identity`, one `Drift detected: <module>` issue each. Here drift is usually a merged change an admin has not applied yet: the fix is the admin apply, or a PR if someone changed AWS by hand. The plan role only reads these modules, see [bootstrap/ci](../bootstrap/ci/README.md#read-scope). `github/` is not checked, it needs a GitHub admin token, and neither is `bootstrap/state`, whose state is local.

The check's plan is printed in the public Actions log. For these modules that is IAM, KMS key and budget config and Identity Center names, IDs and emails, mostly already in the repo; a value changed by hand, such as a phone number added to a user, would show there too.

## Smoke tests

`smoke/smoke_test.exs` checks the live services read-only: dl over HTTPS and plain HTTP, whenwhere, the website, nerv.es redirects and MX; delegation, DS records, DNSSEC and DKIM against the OpenTofu outputs; and the SES identity and mail forwarder errors when AWS credentials are present. The `Smoke Test` job runs it after every successful apply with the apply role, and the drift job runs it weekly with the plan role, which cannot read logs and so skips the forwarder check.

Each public hostname's TLS certificate must verify and expire in more than 21 days. In the weekly run, an expiring one opens or comments on a `TLS certificate expiring` issue (label `tls`), and a clean run closes it.

Record contents are read from our Route 53 nameservers and the parent zone's servers, not public resolvers that cache for the TTL; HTTP checks retry 3 times, 20 s apart; a parent server that times out 3 times is skipped with a warning, but a wrong answer, or no parent server answering, fails; SES DKIM verification and DNSSEC at the registry only warn after an apply (`SMOKE_MODE=deploy`) and fail in the weekly run. OpenTofu already waits for CloudFront deployments and Route 53 changes, so there are no extra sleeps.

Run it locally with `elixir smoke/smoke_test.exs` (Erlang and Elixir from `.tool-versions`). Without credentials the mail checks are skipped, and without outputs the DNS checks that need them. With credentials: `tofu output -json > outputs.json && elixir smoke/smoke_test.exs` (or point `TOFU_OUTPUTS` at the file).

## When an apply fails with `plan-changed`

`main` moved or real infrastructure drifted since the PR was planned, so the apply stopped without changing anything. Open a follow-up PR so a fresh plan is posted and reviewed, then merge it.
