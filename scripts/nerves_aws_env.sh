#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Shared AWS env. Source it in any shell: source scripts/nerves_aws_env.sh
# Single source of truth; existing values in your shell win.

export AWS_PROFILE="${AWS_PROFILE_NAME:-nerves}"
export AWS_REGION="${NERVES_AWS_REGION:-us-east-1}"

# Account values from IAM Identity Center (not secrets).
export NERVES_SSO_START_URL="${NERVES_SSO_START_URL:-https://d-906662b8ef.awsapps.com/start}"
export NERVES_AWS_ACCOUNT_ID="${NERVES_AWS_ACCOUNT_ID:-415856811352}"
export NERVES_SSO_REGION="${NERVES_SSO_REGION:-us-east-1}"

# ReadOnlyAccess default; set NERVES_AWS_ROLE_NAME=Admin for applies.
export NERVES_AWS_ROLE_NAME="${NERVES_AWS_ROLE_NAME:-ReadOnlyAccess}"
