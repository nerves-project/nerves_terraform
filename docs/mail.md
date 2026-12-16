<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# Mail

[mail.tf](../mail.tf) receives mail for nerves-project.org with SES in us-east-1, stores each message in the `nerves-mail-inbound` bucket for 30 days, and forwards it with the `nerves-mail-forwarder` Lambda ([aws-lambda-ses-forwarder](https://github.com/arithmetric/aws-lambda-ses-forwarder) v6.0.0). Messages that SES flags as spam or virus are dropped. Forwarded mail comes from the alias, with the original sender in the From name and in Reply-To.

The MX, SPF, DKIM and DMARC records live in Route 53 ([route53.tf](../route53.tf) and `mail.tf`). Nothing changes at Namecheap except the nameservers, and mail moves with them. SES sends with MAIL FROM `mail.nerves-project.org` (its own MX and SPF), so both SPF and DKIM align for DMARC; if that MX breaks, SES falls back to `amazonses.com`. nerv.es sends and receives no mail, so its SPF is `-all` and its DMARC is `p=reject`.

DMARC for nerves-project.org is `p=quarantine`: receivers put mail that fails DMARC in spam and send aggregate reports to `dmarc@nerves-project.org`, which goes to one maintainer. Reports showed only SES sending as the domain. Once a few more weeks of reports stay clean, move to `p=reject`, then drop `rua`.

## Aliases

To add, change or remove an alias, edit the map in [mail-aliases.tf](../mail-aliases.tf) and open a PR. CD applies it once merged. `"@nerves-project.org"` is the catch-all.

`ops@nerves-project.org` receives AWS alerts: the cost budget, and the `nerves-alerts` SNS topic from [alerts.tf](../alerts.tf), which alarms on forwarder errors and SES bounce rate over 5% or complaint rate over 0.1%. After the first apply, click the confirmation link in the SNS email once, or no alarm is delivered. Its recipient is a verified SES identity in `mail.tf`, so it works before SES production access.

Logs: `aws logs tail /aws/lambda/nerves-mail-forwarder --since 10m`.

Day-to-day tasks and troubleshooting: [operations.md](operations.md).
