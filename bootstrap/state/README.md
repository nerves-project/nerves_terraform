<!--
  SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
  SPDX-License-Identifier: CC-BY-4.0
-->
# bootstrap/state

Creates the S3 bucket that holds OpenTofu state for the main config (repo root).
Separate root module on purpose: the bucket that *holds* state should not store
its *own* state, and bootstrapping should not depend on the thing it creates.

## This module's own state: local, backed up

This module uses **local state** (no backend block), gitignored, backed up in
1Password. Rationale: it is the root of trust and must stay recoverable even if
S3 is wiped (no circular dependency at disaster-recovery time); it changes almost
never; its state holds only the bucket's own metadata, no secrets. The *main*
config is what benefits from durable shared S3 state, and that is exactly what
this bucket provides.

The bucket has `prevent_destroy`, versioning, SSE (AES256), a TLS-only bucket
policy, and full public-access block.

## Apply (admin only, one-time)

ReadOnly cannot create the bucket. Run as the `Admin` role:

```sh
NERVES_AWS_ROLE_NAME=Admin ./scripts/nerves_aws_login.sh
cd bootstrap/state
tofu init
tofu apply            # creates nerves-tofu-state
```

Then back up `bootstrap/state/terraform.tfstate` in 1Password.

## After this exists

The main config (repo root) points its S3 backend at this bucket via
`../../backend.tf`. That state is first built locally (backend commented out,
import apply), then moved here with `tofu init -migrate-state`. The steps are in
the `backend.tf` header.
