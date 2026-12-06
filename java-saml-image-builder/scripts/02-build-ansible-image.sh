#!/usr/bin/env bash
# Step 2 - Build the Ansible runner image (ansible-core, community.docker, openssl).
# This is the "tooling" image: no Ansible or openssl is needed on the host.
# shellcheck source=lib/common.sh
source "$(dirname "$0")/lib/common.sh"

log "Building Ansible runner image ${ANSIBLE_IMAGE}"
# shellcheck disable=SC2086  # DOCKER_BUILD_OPTS is intentionally word-split
docker build ${DOCKER_BUILD_OPTS} \
  --build-arg "PYTHON_IMAGE=${ANSIBLE_PYTHON_IMAGE}" \
  --build-arg "ANSIBLE_CORE_VERSION=${ANSIBLE_CORE_VERSION}" \
  -t "${ANSIBLE_IMAGE}" \
  "${ROOT_DIR}/docker/ansible-runner"

docker run --rm "${ANSIBLE_IMAGE}" ansible-playbook --version | head -1
ok "Ansible runner ready: ${ANSIBLE_IMAGE}"
