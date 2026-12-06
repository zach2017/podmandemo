# Architecture

## Why three images?

| Image | Role | Changes when |
|-------|------|--------------|
| **Base** (`docker/base`) | Generic Java 25 runtime + python3 so Ansible can work inside it | Java/OS patching |
| **Ansible runner** (`docker/ansible-runner`) | All tooling: ansible-core, community.docker, openssl | Tool upgrades |
| **App** (committed in step 6) | Base + app jar + config + certs | Every app release |

Keeping tools out of the base image means the final image has no Ansible,
no compilers and no openssl CLI. Keeping tools out of the host means every
developer and CI agent uses the same versions.

## How Ansible configures an image

```
host                                   Docker engine
────                                   ─────────────
06-configure-app-image.sh
  │ docker run -d base  ───────────►  [saml-demo-app-build]  (sleep infinity)
  │ docker run ansible-runner ─────►  [ansible-runner]
  │     -v /var/run/docker.sock          │ connection: community.docker.docker_api
  │     -v ./:/work                      └─► exec / put_file into the build container
  │ docker commit build → app image
  └ docker rm build container
```

The `community.docker.docker_api` connection plugin talks to the Docker socket,
so there is no SSH server in the image and no docker CLI in the runner. Ansible
treats the container like any host, so the **same role works on a VM** (see
scenarios.md).

`docker commit` sets `USER`, `WORKDIR`, `EXPOSE`, `ENTRYPOINT` and `CMD`; a
health check is added at `docker run` time because `commit` can't set one.

## Where config comes from

```
env.sh ──(env vars)──► ansible/inventory/group_vars/all.yml ──► role defaults
                                    │
           ┌────────────────────────┴────────────────────────┐
           ▼                                                 ▼
 roles/keycloak_realm → build/keycloak/demo-realm.json   roles/java_app → /opt/app/config/application.yml
 (SAML client: entity ID, ACS URL, SP cert)              (entity ID, ACS URL, SP key, IdP metadata URL)
```

Both sides of the SAML trust are rendered from the **same variables**
(`saml_sp_entity_id`, `saml_acs_url`, ...), so they cannot drift apart.

## SAML login flow

```
Browser            App (https://localhost:8443)          Keycloak (http://localhost:8180)
   │ GET /                    │                                    │
   │─────────────────────────►│ not logged in                      │
   │◄─ 302 /saml2/authenticate/keycloak                            │
   │◄─ 302 + signed AuthnRequest (SP key) ────────────────────────►│
   │                          │                  login page (demo / demo123)
   │◄───────────── auto-POST signed SAMLResponse to ACS ───────────│
   │─ POST /login/saml2/sso/keycloak ─►│ verify signature (IdP cert from metadata),
   │                          │ audience = SP entity ID, InResponseTo, time
   │◄─ 302 / (session) ───────│                                    │
```

- **IdP metadata** is fetched by the app at startup from
  `http://saml-demo-keycloak:8080/...` over the Docker network. Keycloak is
  started with `--hostname=http://localhost:8180`, so the URLs *inside* that
  metadata point to where the browser can reach it.
- **SP signing key** (`certs/saml-sp.key`) signs AuthnRequests and LogoutRequests.
  Keycloak verifies them with the cert placed in the realm JSON.
- **Roles** go out as the SAML attribute `Role`; `/admin` checks for `app-admin`.
- **Logout** is `POST /logout` → SAML LogoutRequest → Keycloak → back to
  `/logout/saml2/slo`.
