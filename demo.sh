#!/usr/bin/env bash
#
# demo.sh - one helper script for the whole demo.
#
#   ./demo.sh all           do everything: certs, build, up, test
#   ./demo.sh certs         make the certificates            (keycloak/make-certs.sh)
#   ./demo.sh build         build the three container images (podman build)
#   ./demo.sh up            start Keycloak and the Java app
#   ./demo.sh test          check every ID card with the Go test program
#   ./demo.sh test teacher  full report for one card:
#                           admin, teacher, student, parent or go-app
#   ./demo.sh status        show what is running
#   ./demo.sh logs          show the logs (add "keycloak" or "java-app")
#   ./demo.sh down          stop and remove everything this script started
#
# Every podman command the script runs is printed first, so you can learn
# from it or copy it.

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

POD="hallpass"
KC_CONTAINER="hallpass-keycloak"
JAVA_CONTAINER="hallpass-java-app"

KC_IMAGE="localhost/hallpass-keycloak:latest"
JAVA_IMAGE="localhost/hallpass-java-app:latest"
GO_IMAGE="localhost/hallpass-go-app:latest"

# The four ID cards the web app holds. Same list as in keycloak/make-certs.sh.
CARDS=(admin teacher student parent)

# Podman secrets: sealed envelopes that podman hands to a container at start.
# One for each private key:
KC_KEY_SECRET="hallpass-keycloak-key"   # Keycloak's own key
GO_KEY_SECRET="hallpass-go-key"         # the Go test program's key
CARD_SECRET_PREFIX="hallpass-card-"     # hallpass-card-admin, hallpass-card-teacher, ...
# And one for the password of the person who looks after Keycloak itself.
# (That person is NOT the school's "admin" role. See README.md.)
KC_ADMIN_SECRET="hallpass-keycloak-admin-password"
KC_ADMIN_USER="kcadmin"
KC_ADMIN_PASSWORD_FILE="$root/keycloak/certs/keycloak-admin-password.txt"

WAIT_SECONDS="${WAIT_SECONDS:-180}"

# ---------- helpers --------------------------------------------------------

say() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# run CMD...   print the command, then run it.
run() {
  local arg line='  $'
  for arg in "$@"; do
    if [[ "$arg" =~ [[:space:]] ]]; then
      line+=" '$arg'"
    else
      line+=" $arg"
    fi
  done
  printf '%s\n' "$line"
  "$@"
}

need_podman() {
  command -v podman >/dev/null 2>&1 || die "podman is not installed. See https://podman.io/docs/installation"
}

need_certs() {
  [[ -f "$root/keycloak/certs/ca.crt" ]] || die "no certificates yet. Run: ./demo.sh certs"
  [[ -f "$root/java-app/certs/admin.crt" ]] \
    || die "the certificates are from an older version of this demo. Run: ./demo.sh certs --force"
}

need_image() {
  podman image exists "$1" || die "image $1 not found. Run: ./demo.sh build"
}

is_card() {
  local card
  for card in "${CARDS[@]}"; do
    [[ "$card" == "$1" ]] && return 0
  done
  return 1
}

# make_secret NAME FILE   (replaces an old secret with the same name)
make_secret() {
  podman secret rm "$1" >/dev/null 2>&1 || true
  printf '  $ podman secret create %s %s\n' "$1" "$2"
  podman secret create "$1" "$2" >/dev/null
}

# wait_for NAME CONTAINER curl-arguments...
#   Asks an address again and again until it answers, or gives up.
wait_for() {
  local name="$1" container="$2"
  shift 2
  if ! command -v curl >/dev/null 2>&1; then
    echo "  (curl is not installed, so waiting 60 seconds instead of checking)"
    sleep 60
    return 0
  fi
  printf '  waiting for %s ' "$name"
  local waited=0
  until curl --silent --fail --output /dev/null --max-time 5 "$@"; do
    if [[ "$(podman container inspect --format '{{.State.Running}}' "$container" 2>/dev/null)" != "true" ]]; then
      printf '\n'
      podman logs --tail 30 "$container" || true
      die "$name stopped. Its last log lines are shown above."
    fi
    if (( waited >= WAIT_SECONDS )); then
      printf '\n'
      die "$name did not answer within $WAIT_SECONDS seconds. Try: ./demo.sh logs"
    fi
    printf '.'
    sleep 3
    waited=$(( waited + 3 ))
  done
  printf ' ready\n'
}

# go_test_args WHO
#   Fills the array GO_ARGS with the podman options that make the Go test
#   program show one particular ID card.
#   WHO is "go-app" (the test program's own card) or one of the four cards.
go_test_args() {
  local who="$1"
  if [[ "$who" == "go-app" ]]; then
    # Its own card is the default inside the image. Only the key is handed over.
    GO_ARGS=(--secret "$GO_KEY_SECRET,target=client.key,uid=65532,mode=0400")
  else
    # One of the web app's cards: hand over that card's key and say which
    # certificate file and which Keycloak name go with it.
    GO_ARGS=(
      --secret "$CARD_SECRET_PREFIX$who,target=client.key,uid=65532,mode=0400"
      --env "KEYCLOAK_CLIENT_ID=$who-card"
      --env "CLIENT_CERT_FILE=/certs/$who.crt"
    )
  fi
}

# ---------- commands -------------------------------------------------------

cmd_certs() {
  run bash "$root/keycloak/make-certs.sh" "$@"
}

cmd_build() {
  need_podman
  need_certs
  say "Building the Keycloak image"
  run podman build --tag "$KC_IMAGE" "$root/keycloak"
  say "Building the Java app image (the first time takes a few minutes)"
  run podman build --tag "$JAVA_IMAGE" "$root/java-app"
  say "Building the Go app image"
  run podman build --tag "$GO_IMAGE" "$root/go-app"
}

cmd_up() {
  need_podman
  need_certs
  need_image "$KC_IMAGE"
  need_image "$JAVA_IMAGE"
  if podman pod exists "$POD"; then
    die "the pod '$POD' already exists. Run: ./demo.sh down"
  fi

  say "Putting the private keys into podman secrets"
  make_secret "$KC_KEY_SECRET" "$root/keycloak/certs/server.key"
  make_secret "$GO_KEY_SECRET" "$root/go-app/certs/client.key"
  local card
  for card in "${CARDS[@]}"; do
    make_secret "$CARD_SECRET_PREFIX$card" "$root/java-app/certs/$card.key"
  done

  # A random password for the Keycloak admin screen, made once and kept in a file.
  if [[ ! -s "$KC_ADMIN_PASSWORD_FILE" ]]; then
    (umask 077 && printf '%s' "$(openssl rand -hex 16)" >"$KC_ADMIN_PASSWORD_FILE")
  fi
  make_secret "$KC_ADMIN_SECRET" "$KC_ADMIN_PASSWORD_FILE"

  say "Creating the pod (a shared table: containers in it reach each other as localhost)"
  run podman pod create --name "$POD" \
    --publish 127.0.0.1:8443:8443 \
    --publish 127.0.0.1:8080:8080

  say "Starting Keycloak"
  run podman run --detach --pod "$POD" --name "$KC_CONTAINER" \
    --secret "$KC_KEY_SECRET,target=server.key,uid=1000,mode=0400" \
    --secret "$KC_ADMIN_SECRET,type=env,target=KC_BOOTSTRAP_ADMIN_PASSWORD" \
    --env "KC_BOOTSTRAP_ADMIN_USERNAME=$KC_ADMIN_USER" \
    "$KC_IMAGE"
  wait_for "Keycloak" "$KC_CONTAINER" --cacert "$root/keycloak/certs/ca.crt" \
    "https://localhost:8443/realms/school/.well-known/openid-configuration"

  say "Starting the Java app and handing it the four card keys"
  local secrets=()
  for card in "${CARDS[@]}"; do
    secrets+=(--secret "$CARD_SECRET_PREFIX$card,target=$card.key,uid=10001,mode=0400")
  done
  run podman run --detach --pod "$POD" --name "$JAVA_CONTAINER" "${secrets[@]}" "$JAVA_IMAGE"
  wait_for "the Java app" "$JAVA_CONTAINER" "http://localhost:8080/actuator/health"

  cat <<MSG

Everything is running.

  Web app (four ID card buttons):  http://localhost:8080
  Keycloak admin screen:           https://localhost:8443/admin
      user:     $KC_ADMIN_USER
      password: in the file keycloak/certs/keycloak-admin-password.txt
      (Your browser will warn about the certificate. That is expected:
       your browser does not know our home-made CA.)

  Check every card:   ./demo.sh test
  Stop everything:    ./demo.sh down
MSG
}

cmd_test() {
  need_podman
  need_image "$GO_IMAGE"
  podman pod exists "$POD" || die "nothing is running yet. Run: ./demo.sh up"

  local who
  local GO_ARGS=()

  # One name given: show the full report for that card.
  if [[ $# -gt 0 ]]; then
    who="$1"
    if [[ "$who" != "go-app" ]] && ! is_card "$who"; then
      die "unknown card '$who'. Use one of: ${CARDS[*]} go-app"
    fi
    say "Showing the $who card to Keycloak with the Go test program"
    go_test_args "$who"
    run podman run --rm --pod "$POD" "${GO_ARGS[@]}" "$GO_IMAGE"
    return
  fi

  # No name given: one short line per card.
  say "Showing every ID card to Keycloak with the Go test program"
  for who in go-app "${CARDS[@]}"; do
    printf '  %-8s ' "$who"
    go_test_args "$who"
    podman run --rm --pod "$POD" "${GO_ARGS[@]}" "$GO_IMAGE" -brief
  done

  # And one test that must FAIL: the student's card asks for the admin's pass.
  printf '  %-8s ' "cheat"
  if podman run --rm --pod "$POD" \
       --secret "${CARD_SECRET_PREFIX}student,target=client.key,uid=65532,mode=0400" \
       --env KEYCLOAK_CLIENT_ID=admin-card \
       --env CLIENT_CERT_FILE=/certs/student.crt \
       "$GO_IMAGE" -brief >/dev/null 2>&1; then
    die "the student card got an admin pass. That must never happen."
  fi
  echo "refused  (the student card asked for an admin pass, and Keycloak said no)"

  echo
  echo "  For the full report of one card, and the podman command behind it:"
  echo "    ./demo.sh test teacher"
}

cmd_status() {
  need_podman
  run podman ps --all --pod --filter "pod=$POD"
}

cmd_logs() {
  need_podman
  case "${1:-}" in
    keycloak) run podman logs --tail 100 "$KC_CONTAINER" ;;
    java-app) run podman logs --tail 100 "$JAVA_CONTAINER" ;;
    "")
      run podman logs --tail 40 "$KC_CONTAINER" || true
      run podman logs --tail 40 "$JAVA_CONTAINER" || true
      ;;
    *) die "unknown name '$1'. Use: keycloak or java-app" ;;
  esac
}

cmd_down() {
  need_podman
  say "Removing the pod and the secrets"
  if podman pod exists "$POD"; then
    run podman pod rm --force "$POD"
  fi
  local secret card
  for secret in "$KC_KEY_SECRET" "$GO_KEY_SECRET" "$KC_ADMIN_SECRET"; do
    podman secret rm "$secret" >/dev/null 2>&1 || true
  done
  for card in "${CARDS[@]}"; do
    podman secret rm "$CARD_SECRET_PREFIX$card" >/dev/null 2>&1 || true
  done
  # Secrets with names an older version of this script used.
  for secret in hallpass-java-key hallpass-admin-password; do
    podman secret rm "$secret" >/dev/null 2>&1 || true
  done
  echo "  done. (Images and certificate files are kept.)"
}

cmd_all() {
  if [[ ! -f "$root/keycloak/certs/ca.crt" ]]; then
    cmd_certs
  fi
  cmd_build
  cmd_up
  cmd_test
}

usage() {
  sed -n '3,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

# ---------- main -----------------------------------------------------------

command="${1:-}"
[[ $# -gt 0 ]] && shift

case "$command" in
  all)    cmd_all ;;
  certs)  cmd_certs "$@" ;;
  build)  cmd_build ;;
  up)     cmd_up ;;
  test)   cmd_test "$@" ;;
  status) cmd_status ;;
  logs)   cmd_logs "$@" ;;
  down)   cmd_down ;;
  ""|-h|--help|help) usage ;;
  *) usage; die "unknown command: $command" ;;
esac
