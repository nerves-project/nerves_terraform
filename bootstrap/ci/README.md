<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# bootstrap/ci

IAM roles that GitHub Actions in this repo assume via OIDC. Design and rationale: [docs/ci-cd.md](../../docs/ci-cd.md).

| Role | Trusted subjects | Permissions |
|---|---|---|
| `nerves-terraform-plan` | PRs, `main` | Scoped reads, state read + lock, admin module reads for the drift check |
| `nerves-terraform-apply` | `main` only | Scoped reads, state read + write, bucket config on the managed buckets, CloudFront, ACM, Route 53, SES, Lambda and WAF, `nerves-*` Lambda logs, `nerves-*` CloudWatch alarms and SNS topics, minus the guardrails below |
| `nerves-mail-forwarder` | Lambda | Read `nerves-mail-inbound`, send via SES, write its logs |
| `nerves-dl-alerts` | Lambda | Publish to `nerves-alerts`, write its logs |

It also holds the KMS key (`alias/nerves-dnssec`, ECC_NIST_P256) behind the Route 53 DNSSEC key-signing keys. The main config reads it by alias. Its key policy lets `dnssec-route53.amazonaws.com` use it for this account's hosted zones, and the apply role may only describe, read, sign and grant on it, which Route 53 needs to create a key-signing key. About $1/month.

## Cost budget

`nerves-monthly` is a 4 USD monthly cost budget for the whole account. It emails `ops@nerves-project.org` when actual or forecasted spend passes 100%. It lives here so CI cannot change its own cost alarm. The first two budgets per account are free.

## Why a separate module, applied by hand

If CI could apply IAM, any merge could widen its own trust or permissions. So these live in their own root module and state (`s3://nerves-tofu-state/bootstrap/ci.tfstate`). An admin applies it by hand, and it is never part of the CI workflow. The apply role has no IAM permissions beyond passing the Lambda roles to Lambda, and is denied writes to `bootstrap/` state keys, so CI cannot change this module or its state.

The GitHub OIDC provider already exists and is shared with the `GHA` role (`nerves_system_*` repos). This module references it with a data source and does not manage it. Do not modify the `GHA` role. This module reads the `GHA` role's ID so dl alerts can skip release uploads.

The plan and apply roles may read this module's state, never write it: the main config reads `dl_alerts_role_arn` and `gha_role_id` from it. It holds role and policy definitions, no secrets. The plan role also reads the `bootstrap/identity` and `github/` states for the drift check.

## OIDC subject format

This repo uses GitHub's immutable subject format (`gh api repos/nerves-project/nerves_terraform/actions/oidc/customization/sub` returns `use_immutable_subject: true`). Trust policies match `repo:nerves-project@1404231/nerves_terraform@<repo_id>:...`, not `repo:nerves-project/nerves_terraform:...`. GitHub documents the `ref:refs/heads/main` form; the `pull_request` form follows the same pattern but GitHub gives no explicit example. Confirm it on the first run.

`<repo_id>` is the `repo_id` output, read from the `github/` state (`s3://nerves-tofu-state/github/terraform.tfstate`).

### Pinned to tofu.yml

`github/` sets the repo's subject template to `repo`, `context`, `job_workflow_ref`, so only jobs in `.github/workflows/tofu.yml` can assume the roles (format: [OIDC reference](https://docs.github.com/en/actions/reference/security/oidc), customizing the subject claims):

- apply: `repo:nerves-project@1404231/nerves_terraform@<repo_id>:ref:refs/heads/main:job_workflow_ref:nerves-project/nerves_terraform/.github/workflows/tofu.yml@refs/heads/main`
- plan: the same for `main`, and `...:pull_request:job_workflow_ref:...tofu.yml@refs/pull/*/merge` for PRs (`StringLike`, only the PR number is a wildcard)

A rogue workflow file cannot assume the roles. A writer who edits `tofu.yml` itself still gets the plan role in that PR. The apply role needs the edit merged to `main`, which needs a code owner approval for `.github/` unless a repo admin bypasses it, see [github/](../../github/README.md).

The trust policies accept only these pinned subs, not GitHub's default `...:pull_request` and `...:ref:refs/heads/main`. If the template is ever reset to the default, CI loses both roles until it is restored: re-apply `github/`.

## Apply (admin, by hand)

Needs the state bucket (`bootstrap/state`, #5). From the repo root:

```sh
source scripts/nerves_aws_env.sh
NERVES_AWS_ROLE_NAME=Admin ./scripts/nerves_aws_login.sh
cd bootstrap/ci && tofu init && tofu plan && tofu apply
```

On a fresh account the plan adds 11 resources: the 3 roles, the `nerves-terraform-read` policy and its 2 attachments, the 3 inline policies, the DNSSEC key and alias, and the cost budget. Adding the DNSSEC key to the existing roles adds 2 (`aws_kms_key.dnssec` and its alias) and changes 1 (`aws_iam_role_policy.apply`). Adding the cost budget adds 1. Adding the alarm permissions changes 1 (`aws_iam_role_policy.apply`): `0 to add, 1 to change, 0 to destroy`. Scoping S3 to the managed buckets changes the same 1. Dropping the default OIDC subs and the forwarder's unused SSM read changes 3 (both roles' trust and `aws_iam_role_policy.mail_forwarder`): `0 to add, 3 to change, 0 to destroy`. Adding the dl alerts role and the state read adds 2 (`aws_iam_role.dl_alerts` and its policy) and changes 3 (`aws_iam_policy.read`, `aws_iam_role_policy.plan`, `aws_iam_role_policy.apply`). Adding the drift check reads adds 1 (`aws_iam_role_policy.plan_admin_read`) and changes 1 (`aws_iam_role_policy.plan`). Outputs: `plan_role_arn`, `apply_role_arn`, `mail_forwarder_role_arn`, `dl_alerts_role_arn`, `gha_role_id` and `dnssec_key_arn`. The role ARNs are published as GitHub Actions variables by github/ (#8).

Replacing `ReadOnlyAccess` with `nerves-terraform-read` adds 3 (the policy and its 2 attachments) and destroys 2 (the `ReadOnlyAccess` attachments). Run a PR plan afterwards: an AccessDenied names the missing read action.

## Read scope

Both roles attach `nerves-terraform-read` instead of `ReadOnlyAccess`. It grants only the Get, List and Describe actions the main config's refresh calls, in the services it uses. S3 reads are bucket config on the three managed buckets, never objects, so CI cannot read stored mail; the plan role's only object read is the state key. Lambda and SNS reads are limited to `nerves-*`, KMS to describing the DNSSEC key. A PR that adds a resource type or bucket first adds its reads here, or the plan fails with AccessDenied.

The plan role also has `nerves-terraform-plan-admin-read`, the refresh reads of this module and `bootstrap/identity` for the [drift check](../../docs/ci-cd.md#drift-check): Get, List, Describe and View only, on this module's roles, read policy, OIDC provider, the DNSSEC key and the budget, `iam:GetRole` only on the `GHA` role (not its policies), and on Identity Center permission sets, assignments, users and groups. The apply role does not get it, its IAM and identity denies would block it anyway. A resource added to either module first adds its reads here, or the drift check fails.

## Apply role scope

The apply role can create, change and delete anything in the services the main config uses: bucket create, delete and config on the three managed buckets (no object access: release artifacts and mail are written outside OpenTofu), `cloudfront:*`, `acm:*`, `route53:*`, `ses:*`, `lambda:*`, `wafv2:*`, `logs:*` on `/aws/lambda/nerves-*` log groups in us-east-1 and us-east-2, alarm management on `nerves-*` CloudWatch alarms, topic and subscription management on `nerves-*` SNS topics, and the DNSSEC signing actions on the DNSSEC key. Domain registration (`route53domains`) is not included: Namecheap stays the registrar. New resources in those services need no change here, except a new bucket, which is added to `buckets` in `main.tf`. Outside those buckets, S3 access is the state key and its lock file. A PR that starts using a new AWS service must first add it to `ManagedServices` in `main.tf`, applied by an admin, or the CI apply fails with AccessDenied.

Explicit denies (guardrails), which win over any allow:

- `iam:*`, `organizations:*`, `sso:*`, `sso-directory:*`, `identitystore:*`, `account:*`: CI cannot touch identities, including its own role. IAM resources (for example the `GHA` role backlog item or a Lambda execution role) belong in `bootstrap/`, not the main config. The one exception is `iam:PassRole` on `nerves-mail-forwarder` and `nerves-dl-alerts`, only to `lambda.amazonaws.com`, so the main config can attach it to the Lambda. The apply role cannot read IAM either, so the main config takes role ARNs from this module's outputs or as literals, not from IAM data sources.
- State bucket: no bucket deletion or config changes, no deleting object versions (state history), no writes to the admin-applied state keys (`bootstrap/`, `github/`).
- `dl.nerves-project.org`: no object deletes. The release artifacts are written by the `GHA` role, never by OpenTofu.

`prevent_destroy` on critical resources in the main config (#10) still guards against accidental destroys.
