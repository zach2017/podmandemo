#!/usr/bin/env bash
#
# Script 1 of 2 - creates the local Kubernetes cluster (kind = Kubernetes in Docker).
#
#   ./01-create-cluster.sh            create the cluster (does nothing if it already exists)
#   ./01-create-cluster.sh delete     delete the cluster and everything in it
#
# The cluster publishes two NodePorts on your laptop (127.0.0.1 only):
#   Jenkins -> http://localhost:8080      Gitea -> http://localhost:3000
# Ports, cluster name and versions live in config/settings.env.
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=config/settings.env
. "${SCRIPT_DIR}/config/settings.env"

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "'$1' is required but was not found in PATH."; }

ACTION="${1:-create}"
KUBE_CONTEXT="kind-${CLUSTER_NAME}"

need docker
need kind
need kubectl

cluster_exists() {
  local clusters
  clusters="$(kind get clusters 2>/dev/null || true)"
  grep -qx "${CLUSTER_NAME}" <<<"${clusters}"
}

case "${ACTION}" in
  create) ;;
  delete)
    if cluster_exists; then
      log "Deleting kind cluster '${CLUSTER_NAME}'"
      kind delete cluster --name "${CLUSTER_NAME}"
    else
      log "No kind cluster named '${CLUSTER_NAME}' - nothing to delete."
    fi
    exit 0
    ;;
  *) die "Unknown action '${ACTION}'. Usage: $0 [create|delete]" ;;
esac

docker info >/dev/null 2>&1 || die "Docker is not running (or not reachable). Start Docker and try again."

if cluster_exists; then
  log "kind cluster '${CLUSTER_NAME}' already exists - leaving it untouched."
  log "Port mappings are fixed when a cluster is created; to change them run: $0 delete && $0"
else
  log "Creating kind cluster '${CLUSTER_NAME}' (Jenkins on :${JENKINS_HOST_PORT}, Gitea on :${GITEA_HOST_PORT})"

  create_args=(create cluster --name "${CLUSTER_NAME}" --wait 180s --config -)
  if [ -n "${KIND_NODE_IMAGE}" ]; then
    create_args+=(--image "${KIND_NODE_IMAGE}")
  fi

  # extraPortMappings forward a port on your laptop to a NodePort on the kind node.
  # The NodePort numbers must match the Services created by 02-install-jenkins.sh
  # (both scripts take them from config/settings.env).
  kind "${create_args[@]}" <<EOF || die "kind could not create the cluster. If a port is already in use, change it in config/settings.env."
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    extraPortMappings:
      # Jenkins UI
      - containerPort: ${JENKINS_NODE_PORT}
        hostPort: ${JENKINS_HOST_PORT}
        listenAddress: "127.0.0.1"
        protocol: TCP
      # Gitea UI and git over HTTP
      - containerPort: ${GITEA_NODE_PORT}
        hostPort: ${GITEA_HOST_PORT}
        listenAddress: "127.0.0.1"
        protocol: TCP
EOF
fi

log "Waiting for the node to be Ready"
kubectl --context "${KUBE_CONTEXT}" wait --for=condition=Ready nodes --all --timeout=180s
kubectl --context "${KUBE_CONTEXT}" get nodes -o wide

cat <<EOF

Cluster '${CLUSTER_NAME}' is ready (kubectl context: ${KUBE_CONTEXT}).
Next step:  ./02-install-jenkins.sh
EOF
