#!/usr/bin/env bash
# Step 0 - Check the host has what the rest of the scripts need.
# The host only needs Docker, bash 4+ and curl. Everything else
# (Java, Maven, Ansible, openssl) runs inside containers.
# shellcheck source=lib/common.sh
source "$(dirname "$0")/lib/common.sh"

log "Checking prerequisites"

command -v docker >/dev/null || die "docker is not installed"
docker info >/dev/null 2>&1   || die "Docker daemon not reachable (is it running? are you in the docker group?)"
ok "docker $(docker version --format '{{.Server.Version}}')"

command -v curl >/dev/null || die "curl is not installed"
ok "curl"

(( BASH_VERSINFO[0] >= 4 )) || die "bash 4+ required (macOS: brew install bash)"
ok "bash ${BASH_VERSION}"

[[ -S "$DOCKER_SOCK" ]] || warn "Docker socket not found at $DOCKER_SOCK - set DOCKER_SOCK (see docs/scenarios.md, rootless/Podman)"

for port in "$APP_PORT" "$KEYCLOAK_PORT"; do
  if (exec 3<>"/dev/tcp/127.0.0.1/${port}") 2>/dev/null; then
    warn "Port ${port} is already in use - stop that service or override the port in env.sh"
  else
    ok "port ${port} is free"
  fi
done

ok "Prerequisites look good"
