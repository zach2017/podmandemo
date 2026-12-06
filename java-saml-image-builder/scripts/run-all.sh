#!/usr/bin/env bash
# Run every step in order. Safe to re-run: each step replaces what it built.
set -euo pipefail
cd "$(dirname "$0")"

for step in \
  00-check-prereqs.sh \
  01-build-base-image.sh \
  02-build-ansible-image.sh \
  03-create-certs.sh \
  04-build-app.sh \
  05-start-keycloak.sh \
  06-configure-app-image.sh \
  07-run-app.sh \
  08-verify.sh
do
  printf '\n\033[1m######## %s ########\033[0m\n' "$step"
  "./${step}"
done
