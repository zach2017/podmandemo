#!/usr/bin/env bash
# Cleanup.
#   ./scripts/99-cleanup.sh            stop/remove containers + network
#   ./scripts/99-cleanup.sh --images   ... and remove the images this project built
#   ./scripts/99-cleanup.sh --all      ... and delete certs/, build/, app/target, .m2/
# shellcheck source=lib/common.sh
source "$(dirname "$0")/lib/common.sh"

mode="${1:-}"

log "Removing containers and network"
docker rm -f "$APP_CONTAINER" "$BUILD_CONTAINER" "$KEYCLOAK_CONTAINER" >/dev/null 2>&1 || true
docker network rm "$DOCKER_NETWORK" >/dev/null 2>&1 || true
ok "containers/network removed"

if [[ "$mode" == "--images" || "$mode" == "--all" ]]; then
  log "Removing project images"
  docker image rm "$APP_IMAGE" "$BASE_IMAGE" "$ANSIBLE_IMAGE" >/dev/null 2>&1 || true
  ok "images removed"
fi

if [[ "$mode" == "--all" ]]; then
  log "Deleting generated files"
  rm -rf "${ROOT_DIR}/certs" "${ROOT_DIR}/build" "${ROOT_DIR}/app/target" "${ROOT_DIR}/.m2"
  ok "certs/, build/, app/target/, .m2/ deleted"
fi
