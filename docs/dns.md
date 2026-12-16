<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# DNS

nerves-project.org and nerv.es are registered at Namecheap and served by Route 53 from [route53.tf](../route53.tf). nerves-project.org MX and SPF point at SES with a DMARC record (see [mail.md](mail.md)), and nerv.es has no MX, a `-all` SPF and a `p=reject` DMARC since it sends and receives no mail.

The nameservers at Namecheap (Domain List, Manage, Nameservers, Custom DNS) are the four awsdns servers from `tofu output route53_name_servers`.

## Tests

Run `tofu test` (after `tofu init -backend=false`) to check the planned record sets, plus the mail, apex, TTL and DNSSEC values. It plans only, with a mocked provider, so it needs no credentials. Update [tests/route53.tftest.hcl](../tests/route53.tftest.hcl) when a record set is added or removed.

## DNSSEC

Route 53 signs both zones with one KMS key from [bootstrap/ci](../bootstrap/ci/README.md). Signing starts on apply but changes nothing live: resolvers only validate once the parent zone has a DS record.

Wait a day after a domain's nameserver switch, so no resolver still asks Namecheap's unsigned servers, then take its DS record from `tofu output dnssec_ds_records` and add it at Namecheap: Domain List, Manage, Advanced DNS, DNSSEC (key tag, algorithm 13, digest type 2, digest).

Alarms in [alerts.tf](../alerts.tf) email `ops@` when a zone reports a DNSSEC internal failure or a key-signing key that needs action.

Rollback: remove the DS record at Namecheap first, wait out the DS TTL (`dig DS <domain>` shows it), then set `signing_status = "NOT_SIGNING"`. Removing the key-signing keys also needs their `prevent_destroy` dropped.
