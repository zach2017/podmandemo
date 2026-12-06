#!/usr/bin/env bash
# Step 7 - Run the configured app image next to Keycloak.
# shellcheck source=lib/common.sh
source "$(dirname "$0")/lib/common.sh"

require_image "$APP_IMAGE" "scripts/06-configure-app-image.sh"
docker inspect "$KEYCLOAK_CONTAINER" >/dev/null 2>&1 || die "Keycloak not running. Run 05-start-keycloak.sh first."

log "Starting ${APP_CONTAINER} from ${APP_IMAGE}"
ensure_network
docker rm -f "$APP_CONTAINER" >/dev/null 2>&1 || true
docker run -d --name "$APP_CONTAINER" \
  --network "$DOCKER_NETWORK" \
  -p "${APP_PORT}:8443" \
  --health-cmd 'curl -kfsS https://localhost:8443/actuator/health || exit 1' \
  --health-interval 10s --health-start-period 60s --health-retries 3 \
  "$APP_IMAGE" >/dev/null

log "Waiting for the app to become healthy"
for _ in $(seq 1 40); do
  status=$(docker inspect -f '{{.State.Health.Status}}' "$APP_CONTAINER" 2>/dev/null || echo missing)
  [[ "$status" == "healthy" ]] && break
  [[ "$status" == "missing" || "$(docker inspect -f '{{.State.Running}}' "$APP_CONTAINER")" != "true" ]] && break
  sleep 3
done
if [[ "${status:-}" != "healthy" ]]; then
  docker logs --tail 80 "$APP_CONTAINER"
  die "App did not become healthy (status: ${status:-unknown})"
fi

ok "App is up: https://${APP_HOST}:${APP_PORT}/"
