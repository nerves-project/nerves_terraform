# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

# The root module has no required_version (see versions.tf).
rule "terraform_required_version" {
  enabled = false
}
