#!/usr/bin/env bash
# Step 8 - Smoke-test the running stack and print how to log in.
# shellcheck source=lib/common.sh
source "$(dirname "$0")/lib/common.sh"

APP_URL="https://${APP_HOST}:${APP_PORT}"
CA="${ROOT_DIR}/certs/ca.crt"
fail=0
check() { if "$@"; then ok "$DESC"; else warn "FAILED: $DESC"; fail=1; fi; }

log "Verifying"

DESC="TLS certificate is trusted via certs/ca.crt"
check curl -fsS -o /dev/null --cacert "$CA" --resolve "${APP_HOST}:${APP_PORT}:127.0.0.1" "${APP_URL}/actuator/health"

DESC="Health endpoint reports UP"
check bash -c "curl -kfsS '${APP_URL}/actuator/health' | grep -q '\"UP\"'"

DESC="Public page served without login"
check curl -kfsS -o /dev/null "${APP_URL}/public"

DESC="Protected page redirects to SAML login"
check bash -c "curl -ks -o /dev/null -w '%{redirect_url}' '${APP_URL}/' | grep -q '/saml2/authenticate'"

DESC="SP metadata published with signing cert"
check bash -c "curl -kfsS '${APP_URL}/saml2/service-provider-metadata/keycloak' | grep -q 'X509Certificate'"

DESC="Keycloak IdP metadata reachable"
check curl -fsS -o /dev/null "http://${KEYCLOAK_HOST}:${KEYCLOAK_PORT}/realms/${KEYCLOAK_REALM}/protocol/saml/descriptor"

DESC="App container runs as non-root user 'app'"
check bash -c "[[ \$(docker exec '${APP_CONTAINER}' id -un) == app ]]"

(( fail == 0 )) || die "Some checks failed - see docs/troubleshooting.md"

cat <<EOF

  Everything is up. Try the browser flow:

    1. Open   ${APP_URL}/
       (accept the self-signed warning, or import certs/ca.crt - see docs/certificates.md)
    2. You are redirected to Keycloak. Log in as  ${DEMO_USER} / ${DEMO_PASSWORD}
    3. You land back on the app and see your SAML attributes and roles.
    4. Click "Log out" to test SAML single logout.

  Keycloak admin: http://${KEYCLOAK_HOST}:${KEYCLOAK_PORT}/admin  (${KEYCLOAK_ADMIN_USER} / ${KEYCLOAK_ADMIN_PASSWORD})
EOF
