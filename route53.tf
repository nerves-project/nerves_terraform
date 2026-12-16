# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Route 53 zones mirroring Namecheap BasicDNS, except mail: nerves-project.org
# MX and SPF point at SES with DMARC, and nerv.es rejects all mail. Namecheap stays
# authoritative until its nameservers are switched by hand, see docs/dns.md.
# The nerv.es and www.nerv.es records for the redirects are in nerv-es.tf.

locals {
  # "<name> <type>", "@" is the apex.
  dns = {
    "nerves-project.org" = {
      "@ A"  = { ttl = 1799, records = ["185.199.108.153", "185.199.109.153", "185.199.110.153", "185.199.111.153"] }
      "@ MX" = { ttl = 1800, records = ["10 inbound-smtp.us-east-1.amazonaws.com"] }
      # Namecheap serves these at TTL 1800 and 1799; Route 53 has one TTL per set.
      "@ TXT"                                             = { ttl = 1799, records = ["v=spf1 include:amazonses.com ~all", "google-site-verification=5ZnH8IflF4Gl-cNrG1J06c7gfa9BiV-1ipGU7VgcQvg"] }
      "_atproto TXT"                                      = { ttl = 1799, records = ["did=did:plc:wh6hmq3e33k5vdaw3krbb2yv"] }
      "_dmarc TXT"                                        = { ttl = 1800, records = ["v=DMARC1; p=quarantine; rua=mailto:dmarc@nerves-project.org; fo=1"] }
      "compatibility A"                                   = { ttl = 1799, records = ["141.98.152.127"] }
      "dl CNAME"                                          = { ttl = 1799, records = ["d35qc274jraldf.cloudfront.net"] }
      "_01da9222d9e003f58f368c7b824a0242.dl CNAME"        = { ttl = 1799, records = ["_8a91e5954eac5b1ef78b4d95dd8e2820.xyscsmcmgv.acm-validations.aws"] }
      "_275e030a7dcc78f05944c62dd01698c3.ping CNAME"      = { ttl = 60, records = ["_a188c34f7f2d153765556472f6e782b5.sdgjtdhdhz.acm-validations.aws"] }
      "_9275637f7643b77ad081a260016c7ee7.whenwhere CNAME" = { ttl = 60, records = ["_c92cdb844be9ff44001a8c1496f09a5b.sdgjtdhdhz.acm-validations.aws"] }
      "mail MX"                                           = { ttl = 1800, records = ["10 feedback-smtp.us-east-1.amazonses.com"] }
      "mail TXT"                                          = { ttl = 1800, records = ["v=spf1 include:amazonses.com ~all"] }
      "precompiled CNAME"                                 = { ttl = 1799, records = ["elixir-precompiled.b-cdn.net"] }
      "whenwhere CNAME"                                   = { ttl = 1799, records = ["dnlawqcegshx3.cloudfront.net"] }
      "www CNAME"                                         = { ttl = 1799, records = ["nerves-project.github.io"] }
    }
    "nerv.es" = {
      "@ TXT"             = { ttl = 1800, records = ["v=spf1 -all"] }
      "_dmarc TXT"        = { ttl = 1800, records = ["v=DMARC1; p=reject"] }
      "precompiled CNAME" = { ttl = 1799, records = ["elixir-precompiled.b-cdn.net"] }
    }
  }

  dns_records = merge([
    for zone, records in local.dns : {
      for key, r in records : "${zone} ${key}" => merge(r, {
        zone = zone
        name = split(" ", key)[0] == "@" ? zone : "${split(" ", key)[0]}.${zone}"
        type = split(" ", key)[1]
      })
    }
  ]...)
}

resource "aws_route53_zone" "this" {
  for_each = local.dns
  name     = each.key

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_route53_record" "this" {
  for_each = local.dns_records
  zone_id  = aws_route53_zone.this[each.value.zone].zone_id
  name     = each.value.name
  type     = each.value.type
  ttl      = each.value.ttl
  records  = each.value.records
}

output "route53_name_servers" {
  value = { for zone, z in aws_route53_zone.this : zone => z.name_servers }
}

# Managed in bootstrap/ci. Signing is inert until the DS record is published at Namecheap.
data "aws_kms_alias" "dnssec" {
  name = "alias/nerves-dnssec"
}

resource "aws_route53_key_signing_key" "this" {
  for_each                   = aws_route53_zone.this
  hosted_zone_id             = each.value.zone_id
  key_management_service_arn = data.aws_kms_alias.dnssec.target_key_arn
  name                       = replace(each.key, "/[^a-zA-Z0-9]/", "_")
  status                     = "ACTIVE"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_route53_hosted_zone_dnssec" "this" {
  for_each       = aws_route53_key_signing_key.this
  hosted_zone_id = each.value.hosted_zone_id
  signing_status = "SIGNING"
}

output "dnssec_ds_records" {
  description = "DS record per zone, to add at Namecheap after the nameserver switch."
  value       = { for zone, k in aws_route53_key_signing_key.this : zone => k.ds_record }
}
