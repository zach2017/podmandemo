# shellcheck shell=bash
# -----------------------------------------------------------------------------
# Central settings for every script. Each value can be overridden by exporting
# it before you run a script, e.g.:   APP_PORT=9443 ./scripts/run-all.sh
# Values marked (dev) are demo defaults: change them for anything real.
# -----------------------------------------------------------------------------

# --- Upstream images (pin these; bump deliberately) --------------------------
export JAVA_BASE_IMAGE="${JAVA_BASE_IMAGE:-eclipse-temurin:25-jre-noble}"
export MAVEN_IMAGE="${MAVEN_IMAGE:-maven:3.9-eclipse-temurin-25}"
export ANSIBLE_PYTHON_IMAGE="${ANSIBLE_PYTHON_IMAGE:-python:3.13-slim-trixie}"
export ANSIBLE_CORE_VERSION="${ANSIBLE_CORE_VERSION:-2.22.1}"
export KEYCLOAK_IMAGE="${KEYCLOAK_IMAGE:-quay.io/keycloak/keycloak:26.8.2}"

# Extra options for "docker build" in steps 1-2, e.g. behind a proxy:
#   DOCKER_BUILD_OPTS="--network host"  or  "--build-arg https_proxy=http://proxy:3128"
export DOCKER_BUILD_OPTS="${DOCKER_BUILD_OPTS:-}"

# --- Images this project builds -----------------------------------------------
export IMAGE_PREFIX="${IMAGE_PREFIX:-saml-demo}"
export BASE_IMAGE="${BASE_IMAGE:-${IMAGE_PREFIX}/java25-base:1.0}"
export ANSIBLE_IMAGE="${ANSIBLE_IMAGE:-${IMAGE_PREFIX}/ansible-runner:1.0}"
export APP_IMAGE="${APP_IMAGE:-${IMAGE_PREFIX}/saml-app:1.0}"

# --- Containers / network -----------------------------------------------------
export DOCKER_NETWORK="${DOCKER_NETWORK:-saml-demo-net}"
export DOCKER_SOCK="${DOCKER_SOCK:-/var/run/docker.sock}"
export KEYCLOAK_CONTAINER="${KEYCLOAK_CONTAINER:-saml-demo-keycloak}"
export BUILD_CONTAINER="${BUILD_CONTAINER:-saml-demo-app-build}"
export APP_CONTAINER="${APP_CONTAINER:-saml-demo-app}"

# --- Public URLs (what the browser uses) --------------------------------------
export APP_HOST="${APP_HOST:-localhost}"
export APP_PORT="${APP_PORT:-8443}"
export KEYCLOAK_HOST="${KEYCLOAK_HOST:-localhost}"
export KEYCLOAK_PORT="${KEYCLOAK_PORT:-8180}"

# --- Keycloak -----------------------------------------------------------------
export KEYCLOAK_REALM="${KEYCLOAK_REALM:-demo}"
export KEYCLOAK_ADMIN_USER="${KEYCLOAK_ADMIN_USER:-admin}"            # (dev)
export KEYCLOAK_ADMIN_PASSWORD="${KEYCLOAK_ADMIN_PASSWORD:-admin}"    # (dev)
export DEMO_USER="${DEMO_USER:-demo}"                                 # (dev)
export DEMO_PASSWORD="${DEMO_PASSWORD:-demo123}"                      # (dev)

# --- Certificates -------------------------------------------------------------
export CERT_DAYS="${CERT_DAYS:-825}"
export KEYSTORE_PASSWORD="${KEYSTORE_PASSWORD:-changeit}"             # (dev)
