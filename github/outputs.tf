# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
output "repo_id" {
  description = "Numeric ID of the repo, read by bootstrap/ci for the OIDC subject."
  value       = github_repository.nerves_terraform.repo_id
}
