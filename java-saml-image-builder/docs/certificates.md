# Certificates

`scripts/03-create-certs.sh` runs `scripts/lib/gen-certs.sh` inside the
Ansible runner, so the host needs no openssl. Output in `certs/`:

| File | What | Used by |
|------|------|---------|
| `ca.crt` / `ca.key` | Local demo CA (10 years) | Signs the TLS cert; `ca.crt` is imported into the JVM truststore |
| `app-tls.crt` / `app-tls.key` | HTTPS server cert, SAN = `APP_HOST`, container name, 127.0.0.1 | Source for the keystore |
| `app-keystore.p12` | PKCS12 keystore (alias `app-tls`, password `KEYSTORE_PASSWORD`) | Spring Boot `server.ssl` via an SSL bundle |
| `saml-sp.crt` / `saml-sp.key` | SAML Service Provider signing pair (PKCS#8 key) | App signs requests; cert goes into the Keycloak client |

Existing files are kept. To regenerate: `FORCE=1 ./scripts/03-create-certs.sh`,
then re-run steps 5, 6 and 7 (Keycloak needs the new SP cert, the image needs
the new files).

## Trusting the demo CA in your browser

Import `certs/ca.crt` as a trusted root (dev machine only!):

- **macOS**: `sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain certs/ca.crt`
- **Ubuntu/Debian**: `sudo cp certs/ca.crt /usr/local/share/ca-certificates/saml-demo.crt && sudo update-ca-certificates`
- **Windows**: `certutil -addstore -f Root certs\ca.crt`
- **Firefox**: Settings → Certificates → Import (Firefox has its own store)

Or simply accept the browser warning.

## Inspecting

```bash
openssl x509 -in certs/app-tls.crt -noout -text | less
openssl verify -CAfile certs/ca.crt certs/app-tls.crt
keytool -list -v -storetype PKCS12 -keystore certs/app-keystore.p12 -storepass changeit
docker exec saml-demo-app keytool -list -cacerts -storepass changeit -alias saml-demo-local-ca
```

## Different hostname / extra names

```bash
APP_HOST=app.dev.example.com EXTRA_SANS="DNS:app,DNS:app.internal" FORCE=1 ./scripts/03-create-certs.sh
```

`APP_HOST` also changes the SAML entity ID and URLs, so re-run steps 5–7.

## Using certificates from a real CA

1. Put your files in `certs/` with the same names:
   - `app-tls.crt` (leaf + intermediates), `app-tls.key`, `ca.crt` (your root/issuing CA)
2. Build the keystore yourself:
   ```bash
   openssl pkcs12 -export -name app-tls -inkey certs/app-tls.key -in certs/app-tls.crt \
     -certfile certs/ca.crt -out certs/app-keystore.p12 -passout pass:"$KEYSTORE_PASSWORD"
   ```
3. Keep (or create) the SAML pair: SAML signing certs are normally self-signed
   and long-lived; the IdP trusts the exact cert, not a CA.
4. If your CA is already trusted by the JDK, set `app_trust_local_ca: false`.

## Rotation

- **TLS cert**: replace files → steps 6–7 (or mount at runtime, see scenarios.md: no rebuild).
- **SAML SP cert**: the Keycloak client holds one SP signing cert, so update
  both sides together: steps 5–7 locally, or paste the new cert into the
  client's *Keys* tab right before rolling out the new app image.
- **IdP signing cert**: nothing to do. The app re-reads Keycloak metadata at startup.
