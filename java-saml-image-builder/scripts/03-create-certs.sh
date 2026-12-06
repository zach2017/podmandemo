#!/usr/bin/env bash
# Step 3 - Create certificates for the Java app (inside the Ansible runner).
#   certs/ca.crt|key            local demo CA
#   certs/app-tls.crt|key       HTTPS server cert signed by the CA
#   certs/app-keystore.p12      PKCS12 keystore Spring Boot serves HTTPS from
#   certs/saml-sp.crt|key       SAML Service Provider signing key pair
# Existing certs are kept. Use FORCE=1 to regenerate (then redo steps 5-7).
# shellcheck source=lib/common.sh
source "$(dirname "$0")/lib/common.sh"

log "Creating certificates in ${ROOT_DIR}/certs"
mkdir -p "${ROOT_DIR}/certs"
RUNNER_ENV_VARS+=(FORCE EXTRA_SANS)
export FORCE="${FORCE:-0}" EXTRA_SANS="${EXTRA_SANS:-}"
runner_as_user bash /work/scripts/lib/gen-certs.sh

ok "Certificates:"
ls -l "${ROOT_DIR}/certs"
