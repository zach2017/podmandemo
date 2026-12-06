#!/usr/bin/env bash
# Runs INSIDE the Ansible runner container (called by 03-create-certs.sh).
# Plain openssl so every step is easy to read and copy.
set -euo pipefail

OUT=/work/certs
DAYS="${CERT_DAYS:-825}"
PASS="${KEYSTORE_PASSWORD:?KEYSTORE_PASSWORD not set}"
HOST="${APP_HOST:-localhost}"
CONTAINER="${APP_CONTAINER:-saml-demo-app}"

mkdir -p "$OUT"
cd "$OUT"

if [[ -f app-keystore.p12 && -f saml-sp.key && "${FORCE:-0}" != "1" ]]; then
  echo "Certificates already exist - keeping them (FORCE=1 to regenerate)."
  exit 0
fi
rm -f ./*.crt ./*.key ./*.p12 ./*.csr ./*.srl ./*.ext

echo "--- 1/4 Local CA"
openssl req -x509 -newkey rsa:4096 -sha256 -nodes -days 3650 \
  -keyout ca.key -out ca.crt \
  -subj "/O=SAML Demo/CN=SAML Demo Local CA" \
  -addext "basicConstraints=critical,CA:TRUE" \
  -addext "keyUsage=critical,keyCertSign,cRLSign"

echo "--- 2/4 App TLS certificate (signed by the CA)"
openssl req -newkey rsa:2048 -sha256 -nodes \
  -keyout app-tls.key -out app-tls.csr \
  -subj "/O=SAML Demo/CN=${HOST}"
SAN="DNS:${HOST},DNS:${CONTAINER},IP:127.0.0.1"
[[ "$HOST" != "localhost" ]] && SAN="${SAN},DNS:localhost"
[[ -n "${EXTRA_SANS:-}" ]] && SAN="${SAN},${EXTRA_SANS}"   # e.g. EXTRA_SANS="DNS:app.example.com"
cat > app-tls.ext <<EOF
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=${SAN}
EOF
openssl x509 -req -in app-tls.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
  -days "$DAYS" -sha256 -extfile app-tls.ext -out app-tls.crt

echo "--- 3/4 PKCS12 keystore for Spring Boot (alias app-tls)"
openssl pkcs12 -export -name app-tls \
  -inkey app-tls.key -in app-tls.crt -certfile ca.crt \
  -out app-keystore.p12 -passout "pass:${PASS}"

echo "--- 4/4 SAML SP signing key pair (self-signed is normal for SAML)"
openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days "$DAYS" \
  -keyout saml-sp.key -out saml-sp.crt \
  -subj "/O=SAML Demo/CN=saml-demo-sp"

rm -f app-tls.csr app-tls.ext ca.srl
chmod 600 ./*.key app-keystore.p12
chmod 644 ./*.crt

echo
openssl x509 -in app-tls.crt -noout -subject -issuer -enddate -ext subjectAltName
openssl verify -CAfile ca.crt app-tls.crt
