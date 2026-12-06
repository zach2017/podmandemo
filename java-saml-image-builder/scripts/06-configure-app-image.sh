#!/usr/bin/env bash
# Step 6 - Configure the app image with Ansible, then commit it.
#   a) start a throwaway container from the base image
#   b) the Ansible runner configures it over the Docker API
#      (user, dirs, jar, certs, CA trust, application.yml, start script)
#   c) docker commit the container as the final app image
# shellcheck source=lib/common.sh
source "$(dirname "$0")/lib/common.sh"

require_image "$BASE_IMAGE" "scripts/01-build-base-image.sh"
[[ -f "${ROOT_DIR}/app/target/saml-demo-app.jar" ]] || die "Jar missing. Run 04-build-app.sh first."
[[ -f "${ROOT_DIR}/certs/app-keystore.p12" ]]      || die "Certs missing. Run 03-create-certs.sh first."

log "a) Starting build container ${BUILD_CONTAINER} from ${BASE_IMAGE}"
docker rm -f "$BUILD_CONTAINER" >/dev/null 2>&1 || true
docker run -d --name "$BUILD_CONTAINER" "$BASE_IMAGE" >/dev/null

log "b) Running Ansible playbook configure-app.yml against it"
if ! runner_with_docker ansible-playbook playbooks/configure-app.yml "$@"; then
  warn "Playbook failed - container ${BUILD_CONTAINER} left running for inspection:"
  warn "  docker exec -it ${BUILD_CONTAINER} bash"
  exit 1
fi

log "c) Committing ${BUILD_CONTAINER} -> ${APP_IMAGE}"
docker commit \
  --change 'USER app' \
  --change 'WORKDIR /opt/app' \
  --change 'EXPOSE 8443' \
  --change 'ENTRYPOINT ["/usr/bin/tini", "--"]' \
  --change 'CMD ["/opt/app/bin/start.sh"]' \
  --change "LABEL org.opencontainers.image.title=saml-demo-app" \
  --change "LABEL org.opencontainers.image.created=$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  "$BUILD_CONTAINER" "$APP_IMAGE" >/dev/null
docker rm -f "$BUILD_CONTAINER" >/dev/null

ok "App image ready: ${APP_IMAGE}"
docker image ls "$APP_IMAGE"
