#!/usr/bin/env bash
# Step 5 - Render the Keycloak realm with Ansible, then start Keycloak (dev mode).
# The realm contains: the SAML client for the app (with the SP signing cert
# from step 3), realm roles, and a demo user.
# shellcheck source=lib/common.sh
source "$(dirname "$0")/lib/common.sh"

[[ -f "${ROOT_DIR}/certs/saml-sp.crt" ]] || die "certs/saml-sp.crt missing. Run 03-create-certs.sh first."

log "Rendering realm JSON with Ansible"
mkdir -p "${ROOT_DIR}/build/keycloak"
runner_as_user ansible-playbook playbooks/keycloak-realm.yml

log "Starting Keycloak ${KEYCLOAK_IMAGE} as ${KEYCLOAK_CONTAINER}"
ensure_network
docker rm -f "$KEYCLOAK_CONTAINER" >/dev/null 2>&1 || true
docker run -d --name "$KEYCLOAK_CONTAINER" \
  --network "$DOCKER_NETWORK" \
  -p "${KEYCLOAK_PORT}:8080" \
  -e KC_BOOTSTRAP_ADMIN_USERNAME="$KEYCLOAK_ADMIN_USER" \
  -e KC_BOOTSTRAP_ADMIN_PASSWORD="$KEYCLOAK_ADMIN_PASSWORD" \
  -v "${ROOT_DIR}/build/keycloak:/opt/keycloak/data/import:ro" \
  "$KEYCLOAK_IMAGE" \
  start-dev --import-realm \
  --hostname="http://${KEYCLOAK_HOST}:${KEYCLOAK_PORT}" \
  --hostname-backchannel-dynamic=true >/dev/null

DESCRIPTOR="http://localhost:${KEYCLOAK_PORT}/realms/${KEYCLOAK_REALM}/protocol/saml/descriptor"
log "Waiting for ${DESCRIPTOR}"
wait_for_url "$DESCRIPTOR" 180 || { docker logs --tail 50 "$KEYCLOAK_CONTAINER"; die "Keycloak did not start"; }

ok "Keycloak is up"
ok "Admin console: http://${KEYCLOAK_HOST}:${KEYCLOAK_PORT}/admin  (${KEYCLOAK_ADMIN_USER} / ${KEYCLOAK_ADMIN_PASSWORD})"
