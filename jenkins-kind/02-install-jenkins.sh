#!/usr/bin/env bash
#
# Script 2 of 2 - installs everything into the kind cluster made by 01-create-cluster.sh.
#
#   ./02-install-jenkins.sh                 install or update everything (safe to re-run)
#   ./02-install-jenkins.sh port-forward    expose Jenkins and Gitea with kubectl port-forward
#
# What "install" does, in order:
#   1. builds the Jenkins agent image (JDK 24 + Gradle) and loads it into the kind node
#   2. creates the namespaces and the login secrets (random passwords, kept in Kubernetes)
#   3. Helm: Gitea, the open-source Git server                      -> namespace "gitea"
#   4. seeds Gitea: organisation, sample repository, an account for Jenkins
#   5. Helm: build-config, the list of images and registry URLs     -> namespace "jenkins"
#   6. Helm: Jenkins, with Git plugins, Gitea connection, sample job -> namespace "jenkins"
#   7. adds the Gitea -> Jenkins webhook
#   8. prints the URLs and how to read the passwords
#
# Settings (ports, versions, names) live in config/settings.env.
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=config/settings.env
. "${SCRIPT_DIR}/config/settings.env"

# ----------------------------------------------------------------------------------------------
# Helpers
# ----------------------------------------------------------------------------------------------
log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARNING:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "'$1' is required but was not found in PATH."; }

ACTION="${1:-install}"
KUBE_CONTEXT="kind-${CLUSTER_NAME}"

# Always talk to the kind cluster, whatever the current kubectl context is.
KUBECTL=(kubectl --context "${KUBE_CONTEXT}")
HELM=(helm --kube-context "${KUBE_CONTEXT}")

JENKINS_NAMESPACE="jenkins"
GITEA_NAMESPACE="gitea"

# Addresses as seen from the laptop ...
JENKINS_URL="http://localhost:${JENKINS_HOST_PORT}"
GITEA_URL="http://localhost:${GITEA_HOST_PORT}"
# ... and from inside the cluster (<service>.<namespace>.svc.cluster.local).
JENKINS_INTERNAL_URL="http://jenkins.${JENKINS_NAMESPACE}.svc.cluster.local:8080"
GITEA_INTERNAL_URL="http://gitea-http.${GITEA_NAMESPACE}.svc.cluster.local:3000"

AGENT_IMAGE="${AGENT_IMAGE_REPOSITORY}:${AGENT_IMAGE_TAG}"

# ----------------------------------------------------------------------------------------------
# port-forward: an alternative to the NodePort mappings of the kind cluster
# ----------------------------------------------------------------------------------------------
port_forward() {
  need kubectl
  local jenkins_port="${PF_JENKINS_PORT:-18080}" gitea_port="${PF_GITEA_PORT:-13000}"
  log "Jenkins -> http://localhost:${jenkins_port}    Gitea -> http://localhost:${gitea_port}    (Ctrl-C to stop)"
  "${KUBECTL[@]}" -n "${JENKINS_NAMESPACE}" port-forward svc/jenkins "${jenkins_port}:8080" &
  local jenkins_pid=$!
  "${KUBECTL[@]}" -n "${GITEA_NAMESPACE}" port-forward svc/gitea-http "${gitea_port}:3000" &
  local gitea_pid=$!
  # shellcheck disable=SC2064  # expand the PIDs now, not when the trap fires
  trap "kill ${jenkins_pid} ${gitea_pid} 2>/dev/null || true" EXIT INT TERM
  wait
}

case "${ACTION}" in
  install) ;;
  port-forward) port_forward; exit 0 ;;
  *) die "Unknown action '${ACTION}'. Usage: $0 [install|port-forward]" ;;
esac

# ----------------------------------------------------------------------------------------------
# Pre-flight checks
# ----------------------------------------------------------------------------------------------
for tool in docker kind kubectl helm git curl base64; do need "${tool}"; done

for name in "${GITEA_ORG}" "${GITEA_REPO}" "${GITEA_BOT_USER}" "${GITEA_ADMIN_USER}"; do
  [[ "${name}" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "'${name}' is not a valid Gitea name (letters, digits, '.', '_', '-')."
done

"${KUBECTL[@]}" get nodes >/dev/null 2>&1 \
  || die "Cannot reach the cluster '${KUBE_CONTEXT}'. Run ./01-create-cluster.sh first."

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT
umask 077   # everything written below (passwords, curl config) is private to this user

# ----------------------------------------------------------------------------------------------
# Kubernetes helpers
# ----------------------------------------------------------------------------------------------
ensure_namespace() {
  "${KUBECTL[@]}" create namespace "$1" --dry-run=client -o yaml | "${KUBECTL[@]}" apply -f - >/dev/null
}

random_password() {
  head -c 32 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | cut -c1-24
}

secret_exists() { "${KUBECTL[@]}" -n "$1" get secret "$2" >/dev/null 2>&1; }

# secret_value <namespace> <secret> <key>
secret_value() {
  "${KUBECTL[@]}" -n "$1" get secret "$2" -o "go-template={{ index .data \"$3\" | base64decode }}"
}

# ensure_login_secret <namespace> <secret> <username> [password]
# Creates a secret with the keys "username" and "password" unless it already exists.
# The values travel through files, so they never show up in the process list.
ensure_login_secret() {
  local namespace="$1" name="$2" username="$3" password="${4:-}"
  if secret_exists "${namespace}" "${name}"; then
    return 0
  fi
  [ -n "${password}" ] || password="$(random_password)"
  local dir="${WORK_DIR}/secret-${namespace}-${name}"
  mkdir -p "${dir}"
  printf '%s' "${username}" >"${dir}/username"
  printf '%s' "${password}" >"${dir}/password"
  "${KUBECTL[@]}" -n "${namespace}" create secret generic "${name}" \
    --from-file=username="${dir}/username" --from-file=password="${dir}/password" >/dev/null
  rm -rf "${dir}"
}

# ----------------------------------------------------------------------------------------------
# Gitea API helpers
# ----------------------------------------------------------------------------------------------
# Escape a value for use inside double quotes in JSON and in a curl config file.
escape_dq() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }

API_RESPONSE="${WORK_DIR}/gitea-response.json"
GITEA_STATUS=""

# gitea_api <METHOD> <path below /api/v1> [json body]
# Calls the API as the Gitea admin. Sets GITEA_STATUS to the HTTP status and stores the
# response in ${API_RESPONSE}. Credentials and body are passed by file / stdin, not on the
# command line.
gitea_api() {
  local method="$1" path="$2" body="${3:-}"
  local args=(--silent --show-error --config "${WORK_DIR}/gitea-admin.curlrc"
              --request "${method}" --output "${API_RESPONSE}" --write-out '%{http_code}'
              --header 'Accept: application/json')
  : >"${API_RESPONSE}"
  if [ -n "${body}" ]; then
    GITEA_STATUS="$(printf '%s' "${body}" | curl "${args[@]}" --header 'Content-Type: application/json' \
      --data-binary @- "${GITEA_URL}/api/v1${path}")" || die "Could not reach the Gitea API at ${GITEA_URL}."
  else
    GITEA_STATUS="$(curl "${args[@]}" "${GITEA_URL}/api/v1${path}")" \
      || die "Could not reach the Gitea API at ${GITEA_URL}."
  fi
}

# expect_status <what we were doing> <accepted status>...
expect_status() {
  local what="$1" status
  shift
  for status in "$@"; do
    [ "${GITEA_STATUS}" = "${status}" ] && return 0
  done
  printf 'Gitea answered:\n' >&2
  cat "${API_RESPONSE}" >&2 || true
  printf '\n' >&2
  die "Gitea: could not ${what} (HTTP ${GITEA_STATUS})."
}

wait_for_gitea() {
  local attempt
  for attempt in $(seq 1 60); do
    if curl --silent --fail --max-time 5 --output /dev/null "${GITEA_URL}/api/v1/version"; then
      return 0
    fi
    sleep 2
  done
  die "Gitea does not answer on ${GITEA_URL} (tried for 2 minutes, last attempt ${attempt}).
The kind cluster must have been created by ./01-create-cluster.sh with the same GITEA_HOST_PORT."
}

ensure_gitea_org() {
  gitea_api GET "/orgs/${GITEA_ORG}"
  if [ "${GITEA_STATUS}" = "200" ]; then
    log "Gitea: organisation '${GITEA_ORG}' exists"
    return 0
  fi
  expect_status "look up the organisation '${GITEA_ORG}'" 404
  gitea_api POST "/orgs" "{\"username\":\"${GITEA_ORG}\",\"visibility\":\"public\"}"
  expect_status "create the organisation '${GITEA_ORG}'" 201
  log "Gitea: created organisation '${GITEA_ORG}'"
}

ensure_gitea_repo() {
  gitea_api GET "/repos/${GITEA_ORG}/${GITEA_REPO}"
  if [ "${GITEA_STATUS}" = "200" ]; then
    log "Gitea: repository '${GITEA_ORG}/${GITEA_REPO}' exists"
    return 0
  fi
  expect_status "look up the repository '${GITEA_ORG}/${GITEA_REPO}'" 404
  gitea_api POST "/orgs/${GITEA_ORG}/repos" \
    "{\"name\":\"${GITEA_REPO}\",\"description\":\"Hello Java 24 sample built by Jenkins\",\"private\":true,\"auto_init\":false,\"default_branch\":\"main\"}"
  expect_status "create the repository '${GITEA_ORG}/${GITEA_REPO}'" 201
  log "Gitea: created private repository '${GITEA_ORG}/${GITEA_REPO}'"
}

# The account Jenkins logs in with. Its password always follows the Kubernetes secret.
ensure_gitea_bot_user() {
  local password_json
  password_json="$(escape_dq "$(secret_value "${JENKINS_NAMESPACE}" gitea-credentials password)")"

  gitea_api GET "/users/${GITEA_BOT_USER}"
  if [ "${GITEA_STATUS}" = "404" ]; then
    gitea_api POST "/admin/users" \
      "{\"username\":\"${GITEA_BOT_USER}\",\"email\":\"${GITEA_BOT_USER}@example.com\",\"password\":\"${password_json}\",\"must_change_password\":false}"
    expect_status "create the user '${GITEA_BOT_USER}'" 201
    log "Gitea: created user '${GITEA_BOT_USER}' (the account Jenkins uses)"
  else
    expect_status "look up the user '${GITEA_BOT_USER}'" 200
    gitea_api PATCH "/admin/users/${GITEA_BOT_USER}" \
      "{\"source_id\":0,\"login_name\":\"${GITEA_BOT_USER}\",\"password\":\"${password_json}\",\"must_change_password\":false}"
    expect_status "update the password of '${GITEA_BOT_USER}'" 200
    log "Gitea: user '${GITEA_BOT_USER}' exists, password synchronised with the Kubernetes secret"
  fi

  # Write access lets Jenkins read the code and report build results on commits.
  gitea_api PUT "/repos/${GITEA_ORG}/${GITEA_REPO}/collaborators/${GITEA_BOT_USER}" '{"permission":"write"}'
  expect_status "give '${GITEA_BOT_USER}' write access to the repository" 204
}

# Git with the admin login supplied through a one-off credential helper that reads two
# environment variables. The empty helper first clears any helper from your own git config,
# so nothing is stored in (or read from) a keychain.
git_as_admin() {
  # shellcheck disable=SC2016  # the helper is evaluated later, by git
  GIT_TERMINAL_PROMPT=0 GITEA_GIT_USERNAME="${GITEA_ADMIN_USER}" GITEA_GIT_PASSWORD="${GITEA_ADMIN_PASSWORD}" \
    git -c credential.helper= \
        -c credential.helper='!f() { if test "$1" = get; then printf "username=%s\npassword=%s\n" "${GITEA_GIT_USERNAME}" "${GITEA_GIT_PASSWORD}"; fi; }; f' \
        "$@"
}

push_sample_repo() {
  local remote="${GITEA_URL}/${GITEA_ORG}/${GITEA_REPO}.git" heads
  heads="$(git_as_admin ls-remote --heads "${remote}")" || die "git could not reach ${remote}."
  if [ -n "${heads}" ]; then
    log "Gitea: repository already has content - not pushing the sample again"
    return 0
  fi

  local checkout="${WORK_DIR}/sample-app"
  mkdir -p "${checkout}"
  cp -R "${SCRIPT_DIR}/sample-app/." "${checkout}/"
  git -C "${checkout}" init --quiet
  git -C "${checkout}" symbolic-ref HEAD refs/heads/main
  git -C "${checkout}" add --all
  git -C "${checkout}" -c user.name="Jenkins kind setup" -c user.email="setup@example.com" \
      -c commit.gpgsign=false -c core.hooksPath=/dev/null \
      commit --quiet --message "Import the hello-java24 sample project"
  git_as_admin -C "${checkout}" push --quiet "${remote}" HEAD:refs/heads/main \
    || die "git push to ${remote} failed."
  log "Gitea: pushed sample-app/ to ${GITEA_ORG}/${GITEA_REPO} (branch main)"
}

# Gitea tells Jenkins about pushes and pull requests. Jenkins also rescans every 2 minutes,
# so builds still start without the hook - a problem here is a warning, not a failure.
ensure_gitea_webhook() {
  local hook_url="${JENKINS_INTERNAL_URL}/gitea-webhook/post"
  gitea_api GET "/repos/${GITEA_ORG}/${GITEA_REPO}/hooks"
  if [ "${GITEA_STATUS}" != "200" ]; then
    warn "Gitea: could not list webhooks (HTTP ${GITEA_STATUS}). Jenkins will still notice changes within 2 minutes."
    return 0
  fi
  if grep -qF "${hook_url}" "${API_RESPONSE}"; then
    log "Gitea: webhook to Jenkins exists"
    return 0
  fi
  gitea_api POST "/repos/${GITEA_ORG}/${GITEA_REPO}/hooks" \
    "{\"type\":\"gitea\",\"active\":true,\"events\":[\"push\",\"create\",\"delete\",\"pull_request\"],\"config\":{\"url\":\"${hook_url}\",\"content_type\":\"json\"}}"
  if [ "${GITEA_STATUS}" = "201" ]; then
    log "Gitea: created webhook -> ${hook_url}"
  else
    warn "Gitea: could not create the webhook (HTTP ${GITEA_STATUS}). Jenkins will still notice changes within 2 minutes."
  fi
}

# ----------------------------------------------------------------------------------------------
# 1. Agent image
# ----------------------------------------------------------------------------------------------
if [ "${SKIP_AGENT_BUILD:-0}" = "1" ]; then
  log "SKIP_AGENT_BUILD=1 - not rebuilding ${AGENT_IMAGE}"
else
  log "Building the Jenkins agent image ${AGENT_IMAGE} (JDK from ${JDK_IMAGE}, Gradle ${GRADLE_VERSION})"
  # No provenance attestation: keeps the image a plain single-platform image, which every
  # version of "kind load" can import.
  BUILDX_NO_DEFAULT_ATTESTATIONS=1 docker build \
    --build-arg "AGENT_BASE_IMAGE=${AGENT_BASE_IMAGE}" \
    --build-arg "JDK_IMAGE=${JDK_IMAGE}" \
    --build-arg "GRADLE_VERSION=${GRADLE_VERSION}" \
    --build-arg "GRADLE_SHA256=${GRADLE_SHA256}" \
    --build-arg "EXTRA_APT_PACKAGES=${AGENT_EXTRA_APT_PACKAGES}" \
    --tag "${AGENT_IMAGE}" \
    "${SCRIPT_DIR}/agent"

  log "Loading ${AGENT_IMAGE} into the kind node"
  kind load docker-image "${AGENT_IMAGE}" --name "${CLUSTER_NAME}"
fi

# ----------------------------------------------------------------------------------------------
# 2. Namespaces and login secrets
# ----------------------------------------------------------------------------------------------
log "Creating namespaces and secrets"
ensure_namespace "${GITEA_NAMESPACE}"
ensure_namespace "${JENKINS_NAMESPACE}"

# Set GITEA_ADMIN_PASSWORD yourself to choose the password; otherwise a random one is generated
# on the first run and kept in the secret.
ensure_login_secret "${GITEA_NAMESPACE}" gitea-admin "${GITEA_ADMIN_USER}" "${GITEA_ADMIN_PASSWORD:-}"
ensure_login_secret "${JENKINS_NAMESPACE}" gitea-credentials "${GITEA_BOT_USER}"

GITEA_ADMIN_USER="$(secret_value "${GITEA_NAMESPACE}" gitea-admin username)"
GITEA_ADMIN_PASSWORD="$(secret_value "${GITEA_NAMESPACE}" gitea-admin password)"
printf 'user = "%s:%s"\n' "$(escape_dq "${GITEA_ADMIN_USER}")" "$(escape_dq "${GITEA_ADMIN_PASSWORD}")" \
  >"${WORK_DIR}/gitea-admin.curlrc"

# ----------------------------------------------------------------------------------------------
# 3. Gitea
# ----------------------------------------------------------------------------------------------
log "Installing Gitea (chart ${GITEA_CHART_VERSION}) - the first run pulls images and can take a few minutes"
"${HELM[@]}" upgrade --install gitea gitea \
  --repo https://dl.gitea.com/charts/ --version "${GITEA_CHART_VERSION}" \
  --namespace "${GITEA_NAMESPACE}" \
  --values "${SCRIPT_DIR}/helm/gitea-values.yaml" \
  --set-string "gitea.config.server.ROOT_URL=${GITEA_URL}/" \
  --set "service.http.nodePort=${GITEA_NODE_PORT}" \
  --wait --timeout 10m \
  || die "Gitea did not become ready. Check:
  kubectl --context ${KUBE_CONTEXT} -n ${GITEA_NAMESPACE} get pods
  kubectl --context ${KUBE_CONTEXT} -n ${GITEA_NAMESPACE} logs deployment/gitea --all-containers --tail=50"

# ----------------------------------------------------------------------------------------------
# 4. Seed Gitea
# ----------------------------------------------------------------------------------------------
log "Waiting for Gitea on ${GITEA_URL}"
wait_for_gitea
ensure_gitea_org
ensure_gitea_repo
ensure_gitea_bot_user
push_sample_repo

# ----------------------------------------------------------------------------------------------
# 5. build-config: the list of images and registry URLs
# ----------------------------------------------------------------------------------------------
log "Installing build-config (config/build-config.yaml)"
"${HELM[@]}" upgrade --install build-config "${SCRIPT_DIR}/charts/build-config" \
  --namespace "${JENKINS_NAMESPACE}" \
  --values "${SCRIPT_DIR}/config/build-config.yaml" \
  --wait

# ----------------------------------------------------------------------------------------------
# 6. Jenkins
# ----------------------------------------------------------------------------------------------
log "Installing Jenkins (chart ${JENKINS_CHART_VERSION}) - the first start downloads plugins and can take 5-10 minutes"
"${HELM[@]}" upgrade --install jenkins jenkins \
  --repo https://charts.jenkins.io --version "${JENKINS_CHART_VERSION}" \
  --namespace "${JENKINS_NAMESPACE}" \
  --values "${SCRIPT_DIR}/helm/jenkins-values.yaml" \
  --set-string "controller.jenkinsUrl=${JENKINS_URL}/" \
  --set "controller.nodePort=${JENKINS_NODE_PORT}" \
  --set-string "agent.image.repository=${AGENT_IMAGE_REPOSITORY}" \
  --set-string "agent.image.tag=${AGENT_IMAGE_TAG}" \
  --set-string "giteaIntegration.internalUrl=${GITEA_INTERNAL_URL}" \
  --set-string "giteaIntegration.externalUrl=${GITEA_URL}" \
  --set-string "giteaIntegration.owner=${GITEA_ORG}" \
  --set-string "giteaIntegration.repository=${GITEA_REPO}" \
  --wait --timeout 20m \
  || die "Jenkins did not become ready. Check:
  kubectl --context ${KUBE_CONTEXT} -n ${JENKINS_NAMESPACE} get pods
  kubectl --context ${KUBE_CONTEXT} -n ${JENKINS_NAMESPACE} logs jenkins-0 -c init --tail=50      # plugin download
  kubectl --context ${KUBE_CONTEXT} -n ${JENKINS_NAMESPACE} logs jenkins-0 -c jenkins --tail=100  # start-up, configuration as code"

# ----------------------------------------------------------------------------------------------
# 7. Webhook Gitea -> Jenkins
# ----------------------------------------------------------------------------------------------
ensure_gitea_webhook

# ----------------------------------------------------------------------------------------------
# 8. Summary
# ----------------------------------------------------------------------------------------------
cat <<EOF

Done. Everything is reachable from this laptop only (ports are bound to 127.0.0.1).

  Jenkins   ${JENKINS_URL}
            user:      admin
            password:  kubectl --context ${KUBE_CONTEXT} -n ${JENKINS_NAMESPACE} get secret jenkins -o go-template='{{ index .data "jenkins-admin-password" | base64decode }}{{ "\n" }}'

  Gitea     ${GITEA_URL}
            user:      ${GITEA_ADMIN_USER}
            password:  kubectl --context ${KUBE_CONTEXT} -n ${GITEA_NAMESPACE} get secret gitea-admin -o go-template='{{ .data.password | base64decode }}{{ "\n" }}'

  Sample    repository  ${GITEA_URL}/${GITEA_ORG}/${GITEA_REPO}
            pipeline    ${JENKINS_URL}/job/${GITEA_REPO}/
            Jenkins scans the repository within a minute or two and then builds branch "main".

The ports come from the kind cluster (NodePort ${JENKINS_NODE_PORT} -> localhost:${JENKINS_HOST_PORT}, ${GITEA_NODE_PORT} -> localhost:${GITEA_HOST_PORT}).
The same services through kubectl port-forward, on other local ports:

  ./02-install-jenkins.sh port-forward
  # which runs:
  kubectl --context ${KUBE_CONTEXT} -n ${JENKINS_NAMESPACE} port-forward svc/jenkins 18080:8080
  kubectl --context ${KUBE_CONTEXT} -n ${GITEA_NAMESPACE} port-forward svc/gitea-http 13000:3000
EOF
