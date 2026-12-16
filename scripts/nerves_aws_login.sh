#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
#
# Authenticate to the Nerves AWS account via IAM Identity Center (SSO).
# `tofu` then picks up the credentials via AWS_PROFILE, set by mise or by
# sourcing scripts/nerves_aws_env.sh.
#
# What it does:
#   1. Seeds an AWS CLI SSO profile (idempotent, no interactive prompts).
#   2. Opens the browser SSO login (skipped if the session is still valid).
#
# Credentials resolve live from the SSO cache and auto-refresh with a fresh
# `aws sso login`; no secrets are ever written to disk.
#
# Account values load from scripts/nerves_aws_env.sh (see CONTRIBUTING.md, Run it locally).
# Override any inline: NERVES_SSO_START_URL=... ./scripts/nerves_aws_login.sh
set -euo pipefail

# Load the shared AWS env so this runs standalone; existing values still win.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/nerves_aws_env.sh"

# --- Nerves AWS account ----------------------------------------------------
PROFILE="${AWS_PROFILE_NAME:-nerves}"
REGION="${NERVES_AWS_REGION:-us-east-1}"             # CloudFront/ACM live in us-east-1
SSO_START_URL="${NERVES_SSO_START_URL:-}"
SSO_REGION="${NERVES_SSO_REGION:-us-east-1}"         # SSO home region
ACCOUNT_ID="${NERVES_AWS_ACCOUNT_ID:-}"
ROLE_NAME="${NERVES_AWS_ROLE_NAME:-ReadOnlyAccess}"  # read-only default; set Admin for applies

# --- Preconditions -----------------------------------------------------------
command -v aws >/dev/null || { echo "error: AWS CLI v2 not found on PATH (run 'asdf install' or 'mise install')" >&2; exit 1; }
if [[ -z "$SSO_START_URL" || -z "$ACCOUNT_ID" ]]; then
  echo "error: set NERVES_SSO_START_URL and NERVES_AWS_ACCOUNT_ID (from Identity Center)," >&2
  echo "       or source scripts/nerves_aws_env.sh after filling in its account values." >&2
  exit 1
fi

# --- 1. Seed the SSO profile (idempotent) ------------------------------------
echo "==> Configuring AWS SSO profile '$PROFILE'"
aws configure set sso_start_url  "$SSO_START_URL" --profile "$PROFILE"
aws configure set sso_region     "$SSO_REGION"    --profile "$PROFILE"
aws configure set sso_account_id "$ACCOUNT_ID"    --profile "$PROFILE"
aws configure set sso_role_name  "$ROLE_NAME"     --profile "$PROFILE"
aws configure set region         "$REGION"        --profile "$PROFILE"

# --- 2. Log in (only if the current session is invalid) ----------------------
if aws sts get-caller-identity --profile "$PROFILE" >/dev/null 2>&1; then
  echo "==> Existing SSO session is still valid, skipping login"
else
  echo "==> Opening SSO login (a browser window should open)"
  aws sso login --profile "$PROFILE"
fi

echo "==> Authenticated as:"
aws sts get-caller-identity --profile "$PROFILE" --output table

echo
echo "Done. Run 'tofu plan' with AWS_PROFILE=$PROFILE."
echo "If not already set in your shell, run: export AWS_PROFILE=$PROFILE"
