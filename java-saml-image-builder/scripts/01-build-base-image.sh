#!/usr/bin/env bash
# Step 1 - Build the generic Java 25 base image.
# It holds the JRE plus python3 (needed by Ansible modules) and nothing app-specific.
# shellcheck source=lib/common.sh
source "$(dirname "$0")/lib/common.sh"

log "Building base image ${BASE_IMAGE} (from ${JAVA_BASE_IMAGE})"
# shellcheck disable=SC2086  # DOCKER_BUILD_OPTS is intentionally word-split
docker build ${DOCKER_BUILD_OPTS} \
  --build-arg "JAVA_BASE_IMAGE=${JAVA_BASE_IMAGE}" \
  -t "${BASE_IMAGE}" \
  "${ROOT_DIR}/docker/base"

docker run --rm "${BASE_IMAGE}" java -version
ok "Base image ready: ${BASE_IMAGE}"
