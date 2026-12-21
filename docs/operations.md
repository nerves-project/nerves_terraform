<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# Operations

Day-to-day tasks and what to do when something breaks. Commands that read AWS need a login, see [Run it locally](../CONTRIBUTING.md#run-it-locally).

## Add or remove a mail alias

Edit the map in [mail-aliases.tf](../mail-aliases.tf) and open a PR. The plan shows the forwarder Lambda's `FORWARD_MAP` changing; once merged, CD applies it. `"@nerves-project.org"` is the catch-all, so removing an alias sends its mail there.

## Check mail

Every message is stored in `s3://nerves-mail-inbound/inbound/` for 30 days, before it is forwarded:

```sh
aws s3 ls s3://nerves-mail-inbound/inbound/ | tail
aws logs tail /aws/lambda/nerves-mail-forwarder --since 1h
```

The log shows each recipient the forwarder sent to, or the error.

## Restore a file on dl

The dl bucket is versioned: an overwrite keeps the old version and a delete only adds a delete marker. Old versions are kept for 30 days. Restoring needs an `Admin` login. List the versions of a file:

```sh
aws s3api list-object-versions --region us-east-2 --bucket dl.nerves-project.org --prefix <path>
```

To undo a delete, remove the delete marker:

```sh
aws s3api delete-object --region us-east-2 --bucket dl.nerves-project.org --key <path> --version-id <marker-version-id>
```

To undo an overwrite, copy the old version back on top:

```sh
aws s3api copy-object --region us-east-2 --bucket dl.nerves-project.org --key <path> \
  --copy-source "dl.nerves-project.org/<path>?versionId=<old-version-id>"
```

CloudFront may serve its cached copy until it expires; invalidate the path to see the fix at once. Versioning can be suspended but never turned off.

## SES paused or suspended

```sh
aws sesv2 get-account --query '{sending: SendingEnabled, status: EnforcementStatus, production: ProductionAccessEnabled}'
```

AWS pauses sending when the bounce or complaint rate is too high, usually from forwarded spam. Incoming mail is still stored in S3 for 30 days, it just is not forwarded. Find the cause in the forwarder log and answer AWS's notice in the SES console.

## DNS changes and rollback

DNS changes are PRs like any other. To roll one back, revert the PR and merge, and CD applies the old records.

## DNSSEC

Route 53 signs both zones with the `alias/nerves-dnssec` KMS key from [bootstrap/ci](../bootstrap/ci/README.md). Validation starts once the DS record is at Namecheap (Domain List, Manage, Advanced DNS, DNSSEC). Get it from `tofu output dnssec_ds_records`.

Rollback, in this order:

1. Remove the DS record at Namecheap.
2. Wait out the DS TTL: `dig DS nerves-project.org` shows it.
3. Set `signing_status = "NOT_SIGNING"` in [route53.tf](../route53.tf) and merge.

Never disable signing or delete the key while a DS record is published: the domain stops resolving. More in [dns.md](dns.md#dnssec).

## Costs

The account costs about $3 a month beyond dl and whenwhere, see [architecture.md](architecture.md#cost). The `nerves-monthly` budget in [bootstrap/ci](../bootstrap/ci/README.md#cost-budget) emails `ops@nerves-project.org` when actual or forecast spend passes 4 USD. To see the current month:

```sh
aws ce get-cost-and-usage --time-period Start=$(date +%Y-%m-01),End=$(date +%F) \
  --granularity MONTHLY --metrics UnblendedCost --group-by Type=DIMENSION,Key=SERVICE
```

To change the limit or the recipient, edit `bootstrap/ci/main.tf`; an admin applies it.
