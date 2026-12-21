<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# Architecture

What runs where, how changes reach AWS, and what it costs. Namecheap is the registrar only; everything else is in AWS and in this repo.

## Services

```mermaid
flowchart LR
    registrar["Namecheap, registrar only"] -->|"NS, DS"| zones

    subgraph zones["Route 53 zones, DNSSEC signed"]
        npo["nerves-project.org"]
        nerves["nerv.es"]
    end

    npo --> pages["GitHub Pages, website"]
    npo --> dl["dl: CloudFront + S3, Buildroot source mirror"]
    npo --> whenwhere["whenwhere: CloudFront Function"]
    npo --> compat["compatibility: external host, plain A record"]
    npo --> precompiled["precompiled: BunnyCDN, external"]
    nerves --> redirects["shortlinks: CloudFront Function"]
    nerves --> precompiled

    npo -->|"MX"| sesin["SES receiving"]
    sesin --> bucket["S3 nerves-mail-inbound, 30-day expiry"]
    bucket --> lambda["Lambda forwarder"]
    lambda --> sesout["SES send"]
    sesout --> inboxes["Maintainers' inboxes"]
```

- **DNS:** Route 53 serves both zones and signs them with DNSSEC, using a KMS key from `bootstrap/ci`. The DS records are published at Namecheap, so resolvers validate both zones. See [dns.md](dns.md).
- **Mail:** SES receives for nerves-project.org, stores each message for 30 days, and a Lambda forwards it to the aliases in [mail-aliases.tf](../mail-aliases.tf). `ops@` receives AWS alerts. nerv.es has no mail. See [mail.md](mail.md).
- **Alerts:** CloudWatch alarms email `ops@` through one SNS topic: mail forwarder Lambda errors, SES bounce and complaint rates, and DNSSEC internal failures and KSKs needing action for each zone. See [alerts.tf](../alerts.tf).
- **dl:** CloudFront serves the `dl.nerves-project.org` bucket in us-east-2. Versioning is on: an overwritten or deleted file can be restored for 30 days, see [operations.md](operations.md#restore-a-file-on-dl). Every upload or delete by anyone but CI emails `ops@` through the alerts topic: who, the file, its size and the source IP. An S3 event invokes a small Lambda in us-east-2 that skips the `GHA` role, which uploads the `nerves_system_*` release artifacts. See [dl-alerts.tf](../dl-alerts.tf).
- **Redirects:** nerv.es and www.nerv.es point at a CloudFront distribution whose function answers every request with a 301, from the shortlink map in [nerv-es-redirects.tf](../nerv-es-redirects.tf). See [nerv-es.tf](../nerv-es.tf).
- **compatibility** and **precompiled** are hosted outside this project. Only their DNS records live here.

## Delivery

```mermaid
flowchart LR
    pr["Pull request"] --> planjob["GitHub Actions: plan"]
    planjob -->|"OIDC"| plan["Plan role, read-only"]
    plan --> comment["Plan posted as PR comment"]
    pr -->|"merge to main"| applyjob["GitHub Actions: apply"]
    applyjob -->|"OIDC"| apply["Apply role"]
    apply --> aws["AWS resources"]
    plan --- state[("S3 state bucket")]
    apply --- state

    admin["Admin, by hand"] --> boot["bootstrap/ and github/"]
    boot --> plan
    boot --> apply

    classDef manual fill:#fff3cd,stroke:#b8860b
    class admin,boot manual
```

No long-lived keys: GitHub Actions assumes the roles through OIDC. The apply only runs a plan that matches the one posted on the PR. `bootstrap/` (state bucket, CI roles) and `github/` (repo settings) are applied by an admin, so CI can never widen its own access. See [ci-cd.md](ci-cd.md).

## Cost

Monthly USD, as of 2026-11, for DNS and mail. dl and whenwhere cost what they did before. A 4 USD monthly budget in `bootstrap/ci` emails `ops@` when actual or forecast spend passes it.

| Item | Monthly | Pricing |
|---|---|---|
| Route 53, 2 zones + queries | about $1-2 | [Route 53](https://aws.amazon.com/route53/pricing/) |
| SES receiving and sending, about 500 mails x 3.5 recipients | under $0.50, estimate | [SES](https://aws.amazon.com/ses/pricing/) |
| Lambda forwarder and dl alerts | $0, free tier | |
| S3 mail bucket, 30-day expiry | pennies | |
| CloudFront Function redirects | about $0 | [CloudFront](https://aws.amazon.com/cloudfront/pricing/) |
| DNSSEC KMS key | $1 | [KMS](https://aws.amazon.com/kms/pricing/) |
| **Total** | **about $3** | |

Alternatives considered:

| Option | Monthly | Notes |
|---|---|---|
| Cloudflare Pro | $20 annual, $25 monthly | Mostly for bot protection on compatibility |
| ImprovMX | $0 free tier, Light $50/yr | Mail forwarding SaaS, fits today's aliases |
| Namecheap Email Forwarding | $0 | Documented only for Namecheap DNS, unclear under Route 53 ([KB 308](https://www.namecheap.com/support/knowledgebase/article.aspx/308/2214/how-to-set-up-free-email-forwarding)) |
| AWS WAF + Bot Control Common | about $18-20, estimate | [WAF](https://aws.amazon.com/waf/pricing/) |
| CloudFront flat-rate plans | Free $0, Pro $15, Business $200 per distribution | Include WAF and DDoS protection ([plans](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/flat-rate-pricing-plan.html)) |

## Why AWS only

- One provider and one bill. dl and whenwhere already run on AWS.
- Everything is in OpenTofu and changes go through reviewed PRs.
- CI already reaches AWS through OIDC, with no long-lived keys.
- Merging applies, so the repo stays the source of truth.
- Fewer third-party accounts to hold and hand over.

Trade-offs:

- SES only sends from our own domain, so forwarded mail comes from the alias, with the original sender in the From name and in Reply-To. Sending to arbitrary addresses needs SES production access, a one-off request.
- Forwarded spam counts against our SES account. The forwarder drops mail that SES flags as spam or virus.

## Ruled out

- **Cloudflare:** $20/month, mainly for bot protection, and a second provider next to AWS.
- **ImprovMX:** works, but it is a third-party SaaS outside AWS and OpenTofu.
- **WAF for compatibility:** Tom, who runs compatibility, sees no issue with the current scraping, so it keeps its plain A record. Revisit only if load or cost becomes real. Then it is a normal PR with a plan: CloudFront in front of the compatibility origin plus a WAF web ACL. The apply role already has `cloudfront:*` and `wafv2:*`; only the WAF reads for the plan role need an admin apply of `bootstrap/ci` first.
