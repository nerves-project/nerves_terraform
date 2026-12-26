<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# bootstrap/identity

Core-team access in IAM Identity Center: users, groups and limited permission sets. It only creates its own resources. The Identity Center setup and the `Admin` and `ReadOnlyAccess` permission sets and assignments stay click-ops, so admins cannot lock themselves out.

## dl maintainers

The `dl-maintainers` group gets the `NervesDlMaintainer` permission set on this account. It can list, read, upload and delete files anywhere on `dl.nerves-project.org`, from the S3 console or the CLI, and nothing else. It can also see the names of the account's buckets, which the console needs. It cannot delete object versions, so a deleted or overwritten file can be restored from its previous version; only admins purge them. Bucket config, policy and ACL changes are denied too.

A member logs in with `NERVES_AWS_ROLE_NAME=NervesDlMaintainer ./scripts/nerves_aws_login.sh`, or from the access portal.

## Add a user

Add a line to `dl_maintainers` in `main.tf`, keyed by user name. After the apply, Identity Center does not email the new user: an admin sends the invitation from the console (Users, the user, Send email verification link, or Reset password).

## Apply (admin, by hand)

Same as [bootstrap/ci](../ci/README.md#apply-admin-by-hand). It reads the dl bucket ARN from the root config's state (`dl_bucket_arn`), so the root config must be applied first. State is `s3://nerves-tofu-state/bootstrap/identity/terraform.tfstate`, which CI cannot write.

```sh
source scripts/nerves_aws_env.sh
NERVES_AWS_ROLE_NAME=Admin ./scripts/nerves_aws_login.sh
cd bootstrap/identity && tofu init && tofu plan && tofu apply
```

The first plan adds 6: the permission set, its inline policy, the group, its account assignment, one user and one membership. Each new user adds 2.
