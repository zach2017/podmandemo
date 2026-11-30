#!/usr/bin/env bash
#
# make-certs.sh - makes every certificate and key this demo needs.
#
# Think of this script as the school's ID card printer:
#   1. It makes the PRINCIPAL'S STAMP (the "CA").  Anything with this stamp is trusted.
#   2. It makes a DOOR SIGN for the office (Keycloak's server certificate).
#   3. It makes four ID CARDS for the web app: admin, teacher, student, parent.
#   4. It makes one ID CARD for the Go test program.
#   (All ID cards are client certificates.)
#
# Every card comes as two files:
#   *.crt = the card itself. Public. Fine to show anyone.
#   *.key = the secret that proves the card is yours. Private. Never share it.
#
# Usage:
#   ./make-certs.sh            make everything (stops if certs already exist)
#   ./make-certs.sh --force    throw the old certs away and make new ones
#
# You can change these with environment variables:
#   DAYS_CA=730  DAYS_LEAF=365  KEY_BITS=3072

set -euo pipefail

# ---------- settings -------------------------------------------------------

ORG="Maple Street School"
CA_CN="Maple Street School Office CA"
DAYS_CA="${DAYS_CA:-730}"
DAYS_LEAF="${DAYS_LEAF:-365}"
KEY_BITS="${KEY_BITS:-3072}"

# Names Keycloak can be reached by. The door sign must list every one of them.
SERVER_SANS="DNS:localhost,DNS:keycloak,IP:127.0.0.1,IP:::1"

# The four ID cards the web app holds. Each one becomes a certificate named
# "<role>-card", for example CN=teacher-card.
CARDS=(admin teacher student parent)

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
kc_dir="$here/certs"
java_dir="$root/java-app/certs"
go_dir="$root/go-app/certs"

# ---------- helpers --------------------------------------------------------

say() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

command -v openssl >/dev/null 2>&1 || die "openssl is not installed. Please install it first."

force=false
case "${1:-}" in
  "") ;;
  --force) force=true ;;
  -h|--help) sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) die "unknown option: $1 (try --help)" ;;
esac

if [[ -f "$kc_dir/ca.crt" && "$force" != true ]]; then
  die "certificates already exist in $kc_dir. Use --force to replace them."
fi

mkdir -p "$kc_dir" "$java_dir" "$go_dir"
rm -f "$kc_dir"/*.crt "$kc_dir"/*.key "$java_dir"/*.crt "$java_dir"/*.key "$go_dir"/*.crt "$go_dir"/*.key

# Scratch folder for temporary files. It is deleted when the script ends.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# New files are readable only by you. We loosen the public .crt files at the end.
umask 077

# make_leaf NAME COMMON_NAME KIND
#   KIND is "server" (a door sign) or "client" (an ID card).
#   Writes $work/NAME.key and $work/NAME.crt, signed by the CA.
make_leaf() {
  local name="$1" cn="$2" kind="$3"

  # Who the card is for.
  cat >"$work/$name.req.cnf" <<EOF
[req]
prompt             = no
distinguished_name = dn
[dn]
O  = $ORG
CN = $cn
EOF

  # What the card may be used for.
  {
    echo "basicConstraints       = critical, CA:FALSE"
    echo "subjectKeyIdentifier   = hash"
    echo "authorityKeyIdentifier = keyid"
    if [[ "$kind" == server ]]; then
      echo "keyUsage         = critical, digitalSignature, keyEncipherment"
      echo "extendedKeyUsage = serverAuth"
      echo "subjectAltName   = $SERVER_SANS"
    else
      echo "keyUsage         = critical, digitalSignature"
      echo "extendedKeyUsage = clientAuth"
    fi
  } >"$work/$name.ext.cnf"

  # Step 1: make a private key and a "please sign this" request.
  openssl req -new -newkey "rsa:$KEY_BITS" -nodes -sha256 \
    -config "$work/$name.req.cnf" \
    -keyout "$work/$name.key" -out "$work/$name.csr" 2>/dev/null

  # Step 2: the CA stamps the request. Out comes the certificate.
  openssl x509 -req -sha256 -days "$DAYS_LEAF" \
    -in "$work/$name.csr" \
    -CA "$work/ca.crt" -CAkey "$work/ca.key" \
    -set_serial "0x$(openssl rand -hex 16)" \
    -extfile "$work/$name.ext.cnf" \
    -out "$work/$name.crt" 2>/dev/null

  # Step 3: double-check the stamp is real.
  openssl verify -CAfile "$work/ca.crt" "$work/$name.crt" >/dev/null
}

# ---------- 1. the principal's stamp (the CA) ------------------------------

say "Making the CA (the principal's stamp)"
cat >"$work/ca.cnf" <<EOF
[req]
prompt             = no
distinguished_name = dn
x509_extensions    = v3_ca
[dn]
O  = $ORG
CN = $CA_CN
[v3_ca]
basicConstraints     = critical, CA:TRUE, pathlen:0
keyUsage             = critical, keyCertSign, cRLSign
subjectKeyIdentifier = hash
EOF
openssl req -x509 -newkey "rsa:$KEY_BITS" -nodes -sha256 -days "$DAYS_CA" \
  -config "$work/ca.cnf" \
  -keyout "$work/ca.key" -out "$work/ca.crt" 2>/dev/null

# ---------- 2. the office door sign (Keycloak's server certificate) --------

say "Making Keycloak's server certificate (the office door sign)"
make_leaf server localhost server

# ---------- 3. the ID cards (client certificates) --------------------------

for card in "${CARDS[@]}"; do
  say "Making the $card ID card (client certificate $card-card)"
  make_leaf "$card" "$card-card" client
done

say "Making the Go test program's ID card (client certificate go-app)"
make_leaf go-app go-app client

# ---------- 4. hand the files out ------------------------------------------

say "Putting each file in the folder that needs it"

# Keycloak gets: the CA cert, its own door sign, and its own private key.
# The CA's private key stays here too. In real life it would be locked in a safe.
cp "$work/ca.crt" "$work/ca.key" "$kc_dir/"
cp "$work/server.crt" "$work/server.key" "$kc_dir/"

# The web app gets: the CA cert (to check the door sign) and the four cards
# with their keys.
cp "$work/ca.crt" "$java_dir/ca.crt"
for card in "${CARDS[@]}"; do
  cp "$work/$card.crt" "$java_dir/$card.crt"
  cp "$work/$card.key" "$java_dir/$card.key"
done

# The Go test program gets: the CA cert and its own card with its key.
cp "$work/ca.crt" "$go_dir/ca.crt"
cp "$work/go-app.crt" "$go_dir/client.crt"
cp "$work/go-app.key" "$go_dir/client.key"

# It also gets a copy of the four cards WITHOUT their keys, so it can test
# them too. Cards are public. The four keys stay in one place: java-app/certs.
for card in "${CARDS[@]}"; do
  cp "$work/$card.crt" "$go_dir/$card.crt"
done

# Certificates are public (anyone may read). Keys are private (only you).
chmod 644 "$kc_dir"/*.crt "$java_dir"/*.crt "$go_dir"/*.crt
chmod 600 "$kc_dir"/*.key "$java_dir"/*.key "$go_dir"/*.key

# ---------- 5. show what we made -------------------------------------------

show() {
  printf '  %-26s %s\n' "$1" "$(openssl x509 -in "$2" -noout -subject -nameopt RFC2253 | sed 's/^subject= *//')"
}

say "Done. Here is who each certificate says it is:"
show "CA (principal's stamp)" "$kc_dir/ca.crt"
show "Keycloak (door sign)" "$kc_dir/server.crt"
for card in "${CARDS[@]}"; do
  show "$card ID card" "$java_dir/$card.crt"
done
show "Go test program ID card" "$go_dir/client.crt"

cat <<EOF

Files:
  $kc_dir/
      ca.crt  ca.key  server.crt  server.key
  $java_dir/
      ca.crt  and for each of ${CARDS[*]}:  <name>.crt  <name>.key
  $go_dir/
      ca.crt  client.crt  client.key  and  <name>.crt for each of the four cards

The names above must match realm/school-realm.json, or Keycloak will say "I don't know you".
Leaf certificates are good for $DAYS_LEAF days. The CA is good for $DAYS_CA days.
EOF
