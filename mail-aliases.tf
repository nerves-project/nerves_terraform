# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Mail aliases for nerves-project.org: alias -> recipients. "@nerves-project.org" is the catch-all.
locals {
  mail_aliases = {
    "@nerves-project.org"           = ["fhunleth@troodon-software.com"]
    "dmarc@nerves-project.org"      = ["pep@beamops.co.uk"]
    "coc@nerves-project.org"        = ["gus@protolux.io", "fhunleth@troodon-software.com", "lars@underjord.io"]
    "conduct@nerves-project.org"    = ["connorr@hey.com", "gus@protolux.io", "fhunleth@troodon-software.com", "jjcarstens@me.com", "lars@underjord.io"]
    "fhunleth@nerves-project.org"   = ["fhunleth@troodon-software.com"]
    "info@nerves-project.org"       = ["fhunleth@troodon-software.com", "jjcarstens@me.com", "connorr@hey.com"]
    "nervesbot@nerves-project.org"  = ["nishiguchi.masa@gmail.com", "jjcarstens@me.com", "connorr@hey.com", "fhunleth@troodon-software.com"]
    "ops@nerves-project.org"        = ["pep@beamops.co.uk", "fhunleth@troodon-software.com", "jjcarstens@me.com"]
    "security@nerves-project.org"   = ["connorr@hey.com", "fhunleth@troodon-software.com", "gus@protolux.io", "lars@underjord.io", "jjcarstens@me.com"]
    "trademarks@nerves-project.org" = ["fhunleth@troodon-software.com", "jjcarstens@me.com"]
  }
}
