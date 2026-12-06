# Java 25 Spring Boot + SAML (Keycloak) image builder

A small, step-by-step build and config environment that produces a Docker image
for a **Java 25 Spring Boot** app that logs users in with **SAML 2.0** against
**Keycloak**. Plain shell scripts drive Docker; an **Ansible runner image**
configures the app image. The host only needs Docker, bash and curl.

```
 base image (JRE 25 + python3)          Ansible runner image (ansible + openssl)
          │                                         │
          ▼                                         │  certs, realm JSON, app config
 throwaway build container  ◄───── Docker API ──────┘
          │  docker commit
          ▼
 app image (saml-demo/saml-app)  ──SAML──►  Keycloak (realm imported at start)
```

## Quick start

```bash
./scripts/run-all.sh          # runs steps 00 → 08
# open https://localhost:8443/  → log in as demo / demo123
./scripts/99-cleanup.sh       # stop everything (add --all to delete generated files)
```

## The steps

Run them one by one to see what each does. Every script is short and commented.

| # | Script | What it does | Produces |
|---|--------|--------------|----------|
| 0 | `00-check-prereqs.sh` | Docker running, bash 4+, curl, ports free | – |
| 1 | `01-build-base-image.sh` | Java 25 JRE + python3 + tini | `saml-demo/java25-base:1.0` |
| 2 | `02-build-ansible-image.sh` | ansible-core, community.docker, openssl | `saml-demo/ansible-runner:1.0` |
| 3 | `03-create-certs.sh` | Local CA, HTTPS cert + PKCS12 keystore, SAML signing key pair | `certs/` |
| 4 | `04-build-app.sh` | `mvn package` in a JDK 25 container | `app/target/saml-demo-app.jar` |
| 5 | `05-start-keycloak.sh` | Ansible renders the realm (SAML client + users); Keycloak imports it | `build/keycloak/`, container |
| 6 | `06-configure-app-image.sh` | Ansible configures a container from the base image; it's committed | `saml-demo/saml-app:1.0` |
| 7 | `07-run-app.sh` | Runs the app image on HTTPS with a health check | container |
| 8 | `08-verify.sh` | Smoke tests + login instructions | – |

Re-running any step is safe, and steps build missing images automatically
(e.g. step 3 builds the Ansible image if you skipped step 2). Changed the certs? Re-run 5, 6 and 7.
Behind a proxy? Set `DOCKER_BUILD_OPTS` in `env.sh` (docs/scenarios.md #13).

## Layout

```
env.sh                     all settings (images, ports, names, dev passwords)
scripts/                   numbered steps + lib/ helpers
docker/base/               Java 25 base image
docker/ansible-runner/     Ansible tooling image
ansible/
  inventory/hosts.yml      targets: localhost + the build container (docker_api)
  inventory/group_vars/    shared vars (URLs, SAML wiring) read from env.sh
  playbooks/               keycloak-realm.yml, configure-app.yml
  roles/keycloak_realm/    renders the realm import JSON
  roles/java_app/          user, dirs, jar, certs, CA trust, application.yml, start.sh
app/                       Spring Boot 4.2 / Spring Security SAML app
docs/                      architecture, certificates, other scenarios, troubleshooting
```

## Configuration

Everything lives in `env.sh` and can be overridden per run:

```bash
APP_PORT=9443 KEYCLOAK_PORT=9180 ./scripts/run-all.sh
IMAGE_PREFIX=registry.example.com/team ./scripts/01-build-base-image.sh
```

App tuning (JVM flags, log levels, directories) is in
`ansible/roles/java_app/defaults/main.yml`.

## What you get in the app image

- `/opt/app/lib/saml-demo-app.jar`, run as non-root user `app` (uid 10001) under tini
- `/opt/app/config/application.yml`: HTTPS + SAML registration, rendered by Ansible
- `/opt/app/certs/`: keystore, SAML key pair, CA (the CA is also in the JVM truststore)
- Endpoints: `/` (login required), `/admin` (needs `app-admin` role, try user `demo-admin`),
  `/public`, `/actuator/health`, `/saml2/service-provider-metadata/keycloak`

## Docs

- [docs/architecture.md](docs/architecture.md): how the pieces fit, the SAML login flow
- [docs/certificates.md](docs/certificates.md): each cert, rotation, using your own CA
- [docs/scenarios.md](docs/scenarios.md): other IdPs, runtime-mounted secrets, VMs over SSH,
  Dockerfile-only build, CI, multiple environments, Vault, Kubernetes, HTTPS Keycloak
- [docs/troubleshooting.md](docs/troubleshooting.md)

> **Demo defaults.** Passwords in `env.sh`, Keycloak in dev mode, and keys baked into the
> image are fine for a laptop. Read *docs/scenarios.md → Production hardening* before using
> this anywhere else.
