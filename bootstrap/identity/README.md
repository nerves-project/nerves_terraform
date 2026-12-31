<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# bootstrap/identity

Core-team access in IAM Identity Center: users, groups and limited permission sets. It only creates its own resources. The Identity Center setup and the `Admin` and `ReadOnlyAccess` permission sets and assignments stay click-ops, so admins cannot lock themselves out.

## dl maintainers

The `dl-maintainers` group gets the `NervesDlMaintainer` permission set on this account. It can list, read, upload and delete files anywhere on `dl.nerves-project.org`, from the S3 console or the CLI, and nothing else. It can also see the names of the account's buckets, which the console needs. It cannot delete object versions, so a deleted or overwritten file can be restored from its previous version; only admins purge them. Bucket config, policy and ACL changes are denied too.

### Using dl

No clone needed. Sign in at the [access portal](https://d-906662b8ef.awsapps.com/start) with your user name. The first time, AWS emails you a one-time code; then you set a password and MFA. From the portal, open `NervesDlMaintainer` for the S3 console. With the repo, `NERVES_AWS_ROLE_NAME=NervesDlMaintainer ./scripts/nerves_aws_login.sh` sets up and logs in the CLI.

An overwritten or deleted file keeps its previous version for 30 days. Maintainers cannot delete versions; an admin restores or purges them, see [operations.md](../../docs/operations.md#restore-a-file-on-dl). Every upload or delete by a person emails `ops@`.

### Using dl from the CLI

Set up the profile once. When asked, use start URL `https://d-906662b8ef.awsapps.com/start`, SSO region `us-east-1`, and role `NervesDlMaintainer`:

```sh
aws configure sso --profile nerves-dl
```

Log in. Repeat this whenever the session expires:

```sh
aws sso login --profile nerves-dl
```

List, upload and delete files:

```sh
aws s3 ls s3://dl.nerves-project.org/ --profile nerves-dl --region us-east-2
aws s3 cp ./file.tar.gz s3://dl.nerves-project.org/some/path/ --profile nerves-dl --region us-east-2
aws s3 rm s3://dl.nerves-project.org/some/path/file.tar.gz --profile nerves-dl --region us-east-2
```

## Add a user

Add a line to `dl_maintainers` in `main.tf`, keyed by user name. No email is sent at apply: the new user signs in at the access portal with their user name and gets a one-time code by email. If no code arrives, an admin can send one from the console (Users, the user, Reset password, send an email).

## Apply (admin, by hand)

Same as [bootstrap/ci](../ci/README.md#apply-admin-by-hand). It reads the dl bucket ARN from the root config's state (`dl_bucket_arn`), so the root config must be applied first. State is `s3://nerves-tofu-state/bootstrap/identity/terraform.tfstate`, which CI cannot write.

```sh
source scripts/nerves_aws_env.sh
NERVES_AWS_ROLE_NAME=Admin ./scripts/nerves_aws_login.sh
cd bootstrap/identity && tofu init && tofu plan && tofu apply
```

The first plan adds 6: the permission set, its inline policy, the group, its account assignment, one user and one membership. Each new user adds 2.
