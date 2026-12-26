<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# Nerves infrastructure

[![BEAMOps](docs/images/beamops-logo.svg)](https://beamops.co.uk)

> Sponsored by [BEAMOps](https://beamops.co.uk). BEAMOps built this infrastructure for the Nerves Project and maintains it.

OpenTofu config for the Nerves project's infrastructure on AWS. Namecheap stays the registrar; everything else is here, reviewed in PRs and applied by CI.

## What is managed

- **DNS:** Route 53 zones for nerves-project.org and nerv.es, signed with DNSSEC ([route53.tf](route53.tf), [docs/dns.md](docs/dns.md)).
- **Mail:** SES receives mail for nerves-project.org and a Lambda forwards it. Aliases are a plain map in [mail-aliases.tf](mail-aliases.tf), including `ops@` for AWS alerts ([docs/mail.md](docs/mail.md)).
- **dl.nerves-project.org:** CloudFront and S3, the Buildroot source mirror ([dl.tf](dl.tf)).
- **whenwhere:** CloudFront with a CloudFront Function ([whenwhere.tf](whenwhere.tf)).
- **nerv.es shortlinks:** CloudFront with a CloudFront Function holding the redirect map ([nerv-es.tf](nerv-es.tf)).

See [docs/architecture.md](docs/architecture.md) for what runs where and what it costs.

## How a change flows

1. Open a PR. CI runs `tofu fmt`, `tofu validate`, `tofu test`, tflint and the Node tests for `functions/`.
2. The plan is posted as a PR comment and updated on each push.
3. Review the plan, then merge.
4. CD on `main` applies the plan that was reviewed, and only that plan.

Details: [docs/ci-cd.md](docs/ci-cd.md).

## Admin-only

These modules hold CI's own access or people's access, so an admin applies them by hand, never CI:

- [bootstrap/state](bootstrap/state/README.md): the S3 state bucket.
- [bootstrap/ci](bootstrap/ci/README.md): the IAM roles CI assumes, the DNSSEC KMS key and the monthly cost budget.
- [bootstrap/identity](bootstrap/identity/README.md): core-team Identity Center users, groups and limited permission sets.
- [github/](github/README.md): repo settings and the Actions variables CI reads.

## Tooling

OpenTofu, the AWS CLI, tflint and Node.js are pinned in `.tool-versions`, read by both [asdf](https://asdf-vm.com) and [mise](https://mise.jdx.dev). The AWS environment lives in [scripts/nerves_aws_env.sh](scripts/nerves_aws_env.sh); mise loads it on `cd`, asdf users `source` it. See [Run it locally](CONTRIBUTING.md#run-it-locally) for login.

## Docs

- [CONTRIBUTING.md](CONTRIBUTING.md): making a change, checks, tests and running it locally.
- [docs/architecture.md](docs/architecture.md): services, delivery and costs.
- [docs/ci-cd.md](docs/ci-cd.md): plan, apply and credentials.
- [docs/dns.md](docs/dns.md): zones, tests and DNSSEC.
- [docs/mail.md](docs/mail.md): forwarding and aliases.
- [docs/operations.md](docs/operations.md): aliases, mail checks, rollbacks, DNSSEC and costs.
