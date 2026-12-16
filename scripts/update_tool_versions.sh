#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Bumps .tool-versions to the latest releases mise knows. The nodejs and erlang
# majors are held; elixir follows the erlang OTP major. A new opentofu minor also
# moves the required_version guard in bootstrap/ci and github/.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

current() { awk -v t="$1" '$1 == t {print $2}' .tool-versions; }
major() { echo "${1%%.*}"; }
minor() { echo "${1%.*}"; }

set_version() {
  : "${2:?no version found for $1}"
  sed -i "s/^$1 .*/$1 $2/" .tool-versions
}

old_tofu=$(current opentofu)
erlang=$(mise latest "erlang@$(major "$(current erlang)")")

set_version opentofu "$(mise latest opentofu)"
set_version awscli "$(mise latest awscli)"
set_version tflint "$(mise latest tflint)"
set_version nodejs "$(mise latest "nodejs@$(major "$(current nodejs)")")"
set_version erlang "$erlang"
set_version elixir "$(mise ls-remote elixir | grep -E "^[0-9.]+-otp-$(major "$erlang")$" | tail -n 1)"

new_tofu=$(current opentofu)
if [ "$(minor "$old_tofu")" != "$(minor "$new_tofu")" ]; then
  sed -i "s/required_version = \"~> $(minor "$old_tofu").0\"/required_version = \"~> $(minor "$new_tofu").0\"/" \
    bootstrap/ci/versions.tf github/versions.tf
fi
