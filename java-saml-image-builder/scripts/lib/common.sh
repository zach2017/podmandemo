# shellcheck shell=bash
# Shared helpers. Every numbered script sources this file first.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export ROOT_DIR
# shellcheck source=../../env.sh source-path=SCRIPTDIR/../..
source "${ROOT_DIR}/env.sh"

# Variables forwarded into the Ansible runner container (read by group_vars).
RUNNER_ENV_VARS=(
  APP_HOST APP_PORT APP_CONTAINER BUILD_CONTAINER
  KEYCLOAK_HOST KEYCLOAK_PORT KEYCLOAK_CONTAINER KEYCLOAK_REALM
  DEMO_USER DEMO_PASSWORD KEYSTORE_PASSWORD CERT_DAYS
)

log()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m  ✔ %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m  ! %s\033[0m\n' "$*" >&2; }
die()  { printf '\033[1;31m  ✘ %s\033[0m\n' "$*" >&2; exit 1; }

require_image() {
  docker image inspect "$1" >/dev/null 2>&1 || die "Image $1 not found. Run $2 first."
}

# ensure_image <image> <build-script>: build the image if it is missing, so
# any step can be run on its own.
ensure_image() {
  if ! docker image inspect "$1" >/dev/null 2>&1; then
    warn "Image $1 not found - building it now with $2"
    "${ROOT_DIR}/$2" || die "Building $1 failed"
  fi
}

_runner_env_args() {
  local v
  for v in "${RUNNER_ENV_VARS[@]}"; do printf -- '-e\n%s\n' "$v"; done
}

# Run a command in the Ansible runner as YOUR uid, so generated files
# (certs, realm JSON) are owned by you. No Docker socket access.
runner_as_user() {
  ensure_image "$ANSIBLE_IMAGE" "scripts/02-build-ansible-image.sh"
  local env_args; mapfile -t env_args < <(_runner_env_args)
  docker run --rm \
    --user "$(id -u):$(id -g)" -e HOME=/tmp -e USER=runner -e ANSIBLE_REMOTE_TEMP=/tmp/.ansible/remote \
    "${env_args[@]}" -e ANSIBLE_CONFIG=/work/ansible/ansible.cfg \
    -v "${ROOT_DIR}:/work" -w /work/ansible \
    "$ANSIBLE_IMAGE" "$@"
}

# Run a command in the Ansible runner WITH the Docker socket mounted, so the
# community.docker.docker_api connection can reach other containers.
runner_with_docker() {
  ensure_image "$ANSIBLE_IMAGE" "scripts/02-build-ansible-image.sh"
  local env_args; mapfile -t env_args < <(_runner_env_args)
  docker run --rm \
    "${env_args[@]}" -e ANSIBLE_CONFIG=/work/ansible/ansible.cfg \
    -v "${DOCKER_SOCK}:/var/run/docker.sock" \
    -v "${ROOT_DIR}:/work" -w /work/ansible \
    "$ANSIBLE_IMAGE" "$@"
}

ensure_network() {
  docker network inspect "$DOCKER_NETWORK" >/dev/null 2>&1 \
    || docker network create "$DOCKER_NETWORK" >/dev/null
}

# wait_for_url <url> <seconds> [curl-extra-args...]
wait_for_url() {
  local url="$1" timeout="$2"; shift 2
  local start; start=$(date +%s)
  until curl -fsS -o /dev/null "$@" "$url"; do
    (( $(date +%s) - start > timeout )) && return 1
    sleep 3
  done
}
