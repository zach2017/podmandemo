# Troubleshooting

## Where to look

```bash
docker logs -f saml-demo-app            # Spring Boot log (also /opt/app/logs/ in the container)
docker logs -f saml-demo-keycloak       # Keycloak log: shows why it rejected a request
docker exec -it saml-demo-app sh        # look around: /opt/app/{config,certs,lib}
docker exec saml-demo-app cat /opt/app/config/application.yml
```

Turn on SAML debug logging without rebuilding:

```bash
docker rm -f saml-demo-app
docker run -d --name saml-demo-app --network saml-demo-net -p 8443:8443 \
  -e LOGGING_LEVEL_ORG_SPRINGFRAMEWORK_SECURITY=DEBUG saml-demo/saml-app:1.0
```

A browser extension such as *SAML-tracer* shows the actual SAML messages.

## Common problems

| Symptom | Cause | Fix |
|---------|-------|-----|
| Step 2: `No matching distribution found for ansible-core==...` | That ansible-core needs a newer Python than the runner's base image (2.22 needs 3.13+) | Upgrade them together: check the "Requires: Python" line for that version on PyPI and set `ANSIBLE_PYTHON_IMAGE` to match |
| Step 2: `CERTIFICATE_VERIFY_FAILED` in pip | TLS-inspecting proxy | docs/scenarios.md #13 |
| Step 2: `Unknown error when attempting to call Galaxy` | No access to galaxy.ansible.com | Offline tarballs, docs/scenarios.md #13 |
| Step 6: `Error connecting: Error while fetching server API version` | Runner can't reach the Docker socket | Check `DOCKER_SOCK` (rootless/Podman: docs/scenarios.md #12) |
| Ansible ignores `ansible.cfg` ("world writable directory") | Project on a world-writable mount (WSL `/mnt/c`, some shares) | Scripts already set `ANSIBLE_CONFIG`; better: move the project into the Linux filesystem |
| `Permission denied` writing `certs/` or `build/` | Files created as root by an older run | `sudo chown -R "$(id -u):$(id -g)" certs build` |
| App exits at start: `metadata ... Connection refused` | Keycloak not ready or not on the same network | Run step 5 first; `docker network inspect saml-demo-net` should list both containers |
| Keycloak page: **Invalid requester** | Client ID ≠ SP entity ID, or AuthnRequest signature not accepted | Entity IDs must match exactly (host + port!). After changing `APP_HOST`/`APP_PORT` or certs, re-run steps 5–7 |
| Keycloak page: **Invalid redirect uri** | ACS URL not under the client's redirect URIs | Same as above: both are rendered from `app_public_url` |
| Back on the app: **401** / log says `InResponseTo` or "no authentication request" | Session cookie lost on the cross-site POST from Keycloak | Keep `same-site: none` + HTTPS (already set); don't mix `localhost` and `127.0.0.1` |
| Log: `Invalid destination` / `Invalid audience` | Browser used a different host/port than `APP_HOST:APP_PORT` | Use exactly `https://APP_HOST:APP_PORT/` |
| Log: `Invalid assertion ... expired` / `NotOnOrAfter` | Clock skew | Sync host clock (containers share the host clock) |
| Browser: `NET::ERR_CERT_AUTHORITY_INVALID` | Demo CA not trusted | Expected; accept or import `certs/ca.crt` (docs/certificates.md) |
| `keystore password was incorrect` | `KEYSTORE_PASSWORD` changed after certs were generated | `FORCE=1 ./scripts/03-create-certs.sh`, then steps 5–7 |
| Maven: `Could not resolve org.opensaml...` | `build.shibboleth.net` blocked | Allow it or mirror it (docs/scenarios.md #13) |
| Port already in use | Something on 8443/8180 | `APP_PORT=9443 KEYCLOAK_PORT=9180 ./scripts/run-all.sh` (changes SAML URLs too; that's expected) |

## Re-run from a clean slate

```bash
./scripts/99-cleanup.sh --all && ./scripts/run-all.sh
```

## Debugging the configure step

If the playbook fails, `06-configure-app-image.sh` leaves the build container
running so you can look inside:

```bash
docker exec -it saml-demo-app-build bash
```

Run the playbook verbosely or step by step:

```bash
./scripts/06-configure-app-image.sh -vvv
./scripts/06-configure-app-image.sh --step
./scripts/06-configure-app-image.sh --start-at-task "Render application.yml"
```
