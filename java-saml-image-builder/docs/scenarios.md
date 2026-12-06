# Other scenarios

The default flow is a laptop demo. Each section below changes one thing.

- [1. A different SAML IdP (Okta, Entra ID, ADFS, Shibboleth)](#1-a-different-saml-idp)
- [2. An existing / shared Keycloak](#2-an-existing-or-shared-keycloak)
- [3. Keycloak over HTTPS](#3-keycloak-over-https)
- [4. Secrets at run time instead of baked into the image](#4-secrets-at-run-time)
- [5. Target a VM over SSH instead of a container](#5-target-a-vm-over-ssh)
- [6. Dockerfile-only build (no docker commit)](#6-dockerfile-only-build)
- [7. Multiple environments (dev / test / prod)](#7-multiple-environments)
- [8. Real secrets with Ansible Vault](#8-ansible-vault)
- [9. CI pipeline](#9-ci-pipeline)
- [10. Behind a reverse proxy / load balancer](#10-behind-a-reverse-proxy)
- [11. Kubernetes](#11-kubernetes)
- [12. Rootless Docker, Podman, Docker Desktop](#12-rootless-docker-podman-docker-desktop)
- [13. Corporate proxy / air-gapped](#13-corporate-proxy--air-gapped)
- [14. OIDC instead of SAML](#14-oidc-instead-of-saml)
- [15. Upgrading Java, Spring Boot, Keycloak](#15-upgrading-versions)
- [16. Production hardening checklist](#16-production-hardening)

---

## 1. A different SAML IdP

Skip step 5. Everything else stays.

1. Run steps 1–4, then start the app once (or read the files) to get the SP details:
   - Entity ID: `https://<APP_HOST>:<APP_PORT>/saml2/service-provider-metadata/keycloak`
   - ACS URL: `https://<APP_HOST>:<APP_PORT>/login/saml2/sso/keycloak`
   - SP metadata XML (has the signing cert): `/saml2/service-provider-metadata/keycloak`
2. Register the app in your IdP using that metadata (most IdPs accept the URL or XML).
3. Point the app at the IdP's metadata, e.g. in `ansible/inventory/group_vars/all.yml`:
   ```yaml
   saml_idp_metadata_url: "https://login.microsoftonline.com/<tenant>/federationmetadata/2007-06/federationmetadata.xml?appid=<app-id>"
   # Okta: https://<org>.okta.com/app/<app-id>/sso/saml/metadata
   # ADFS: https://adfs.example.com/FederationMetadata/2007-06/FederationMetadata.xml
   ```
4. Optional: rename the registration (`saml_registration_id: entra`) – the URLs change with it.
5. Map the IdP's role/group attribute name: `/admin` looks for `Role`. Entra ID sends
   `http://schemas.microsoft.com/ws/2008/06/identity/claims/role`; adjust `HomeController`.
6. Run steps 6–7.

If the IdP's metadata URL is not reachable from the container at startup, download
the XML, copy it into the image (add it to `app_cert_files`) and use
`metadata-uri: file:/opt/app/certs/idp-metadata.xml`.

## 2. An existing or shared Keycloak

Don't run step 5. Create the client once, either:

- **By hand**: Admin console → *Clients → Import client* → upload the `clients[0]`
  object from `build/keycloak/demo-realm.json` (run only the render part of step 5:
  `runner_as_user ansible-playbook playbooks/keycloak-realm.yml`, or copy what it does).
- **With Ansible** (repeatable): add `community.general` to
  `docker/ansible-runner/requirements.yml` and use `community.general.keycloak_client`
  with `protocol: saml` and the same `attributes` as `realm.json.j2`.
- **With the CLI**: `kcadm.sh create clients -r <realm> -f client.json`.

Then set `KEYCLOAK_HOST`/`KEYCLOAK_PORT`/`KEYCLOAK_REALM` and override
`saml_idp_metadata_url` to the real URL (`https://sso.example.com/realms/<realm>/protocol/saml/descriptor`).

## 3. Keycloak over HTTPS

1. Issue a cert for Keycloak from the same CA (append to `gen-certs.sh`):
   ```bash
   openssl req -newkey rsa:2048 -nodes -keyout keycloak.key -out keycloak.csr -subj "/CN=localhost"
   printf 'subjectAltName=DNS:localhost,DNS:saml-demo-keycloak\nextendedKeyUsage=serverAuth\n' > kc.ext
   openssl x509 -req -in keycloak.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 825 -extfile kc.ext -out keycloak.crt
   chmod 644 keycloak.key   # Keycloak runs as uid 1000 in its image
   ```
2. In `05-start-keycloak.sh`: publish `-p 8543:8443`, mount `certs/` read-only and add
   `--https-certificate-file=/certs/keycloak.crt --https-certificate-key-file=/certs/keycloak.key`,
   `--hostname=https://localhost:8543`.
3. Set `saml_idp_metadata_url: https://saml-demo-keycloak:8443/realms/demo/protocol/saml/descriptor`.
4. The app already trusts the CA: the `java_app` role imports `ca.crt` into the JVM
   `cacerts` (`app_trust_local_ca: true`). That is exactly what this task is for.

## 4. Secrets at run time

Baking keys into an image means anyone who can pull the image has them. To keep them out:

1. Build without certs: `./scripts/06-configure-app-image.sh -e app_install_certs=false`
   (extra arguments go straight to `ansible-playbook`).
2. Mount them when running (owner must match the `app` uid, 10001):
   ```bash
   sudo chown -R 10001:10001 certs   # or copy them to a dedicated secrets dir
   docker run -d --name saml-demo-app --network saml-demo-net -p 8443:8443 \
     -v "$PWD/certs:/opt/app/certs:ro" saml-demo/saml-app:1.0
   ```
3. The same image now works in every environment; you can also mount
   `/opt/app/config/application.yml` per environment, or override single values with
   env vars (`SPRING_SECURITY_SAML2_RELYINGPARTY_REGISTRATION_KEYCLOAK_ASSERTINGPARTY_METADATAURI=...`).
4. Passwords: pass `SPRING_SSL_BUNDLE_JKS_SERVER_KEYSTORE_PASSWORD` from your
   secret store instead of rendering it into the file.

## 5. Target a VM over SSH

The `java_app` role doesn't care what it runs on. Add an inventory such as
`ansible/inventory/vm.yml`:

```yaml
all:
  children:
    app_build:
      hosts:
        app01.example.com:
          ansible_user: deploy
          ansible_become: true
```

Then run it from the runner with your SSH key mounted:

```bash
docker run --rm -it -v "$PWD:/work" -v "$HOME/.ssh:/root/.ssh:ro" -w /work/ansible \
  saml-demo/ansible-runner:1.0 ansible-playbook -i inventory/vm.yml playbooks/configure-app.yml
```

Needs Java 25 on the VM first (e.g. `apt install temurin-25-jre` from the Adoptium
repo, as a task before the role). On a VM you'd also add a systemd unit instead of
the container `CMD`:

```ini
# /etc/systemd/system/saml-demo-app.service
[Unit]
Description=SAML demo app
After=network-online.target
[Service]
User=app
ExecStart=/opt/app/bin/start.sh
Restart=on-failure
[Install]
WantedBy=multi-user.target
```

## 6. Dockerfile-only build

`docker commit` is easy to follow but the image has no Dockerfile history. Two alternatives:

**a) Ansible inside a build stage** (same role, reproducible `docker build`):

```dockerfile
FROM saml-demo/java25-base:1.0
RUN apt-get update && apt-get install -y --no-install-recommends python3-pip \
 && pip install --break-system-packages ansible-core
COPY . /work
RUN cd /work/ansible && ansible-playbook playbooks/configure-app.yml -e target=localhost \
 && pip uninstall -y --break-system-packages ansible-core && rm -rf /work
USER app
WORKDIR /opt/app
CMD ["/opt/app/bin/start.sh"]
```
(`-e target=localhost` makes the playbook configure the machine it runs on.)
Downside: Ansible's layers stay in the history unless you squash or use a multi-stage copy.

**b) Plain Dockerfile**: let Ansible render only the files (`application.yml`, `start.sh`)
to a folder and `COPY` them with the jar and certs. Simplest for CI; Ansible
remains the single source of config templates.

## 7. Multiple environments

```
ansible/inventory/
  dev/hosts.yml   dev/group_vars/all.yml
  prod/hosts.yml  prod/group_vars/all.yml
```

Put env-specific values (`app_host`, `saml_idp_metadata_url`, `app_log_level`,
`app_java_opts`) in each `group_vars/all.yml`, and select with
`./scripts/06-configure-app-image.sh -i inventory/prod/hosts.yml`.
For quick one-offs: `./scripts/06-configure-app-image.sh -e app_saml_log_level=DEBUG`.

## 8. Ansible Vault

```bash
docker run --rm -it -v "$PWD:/work" -w /work/ansible saml-demo/ansible-runner:1.0 \
  ansible-vault create inventory/prod/group_vars/vault.yml
#   vault_keystore_password: "..."
```
In `group_vars/all.yml`: `keystore_password: "{{ vault_keystore_password }}"`.
Run with `--ask-vault-pass` or mount a password file and pass
`--vault-password-file /work/.vault-pass` (keep that file out of git).

## 9. CI pipeline

The scripts are CI-friendly: no prompts, non-zero exit on failure.

```yaml
# .github/workflows/image.yml
name: image
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: ./scripts/run-all.sh                       # full build + smoke test
      - run: |
          echo "${{ secrets.REGISTRY_TOKEN }}" | docker login registry.example.com -u ci --password-stdin
          docker tag saml-demo/saml-app:1.0 registry.example.com/team/saml-app:${GITHUB_SHA::7}
          docker push registry.example.com/team/saml-app:${GITHUB_SHA::7}
      - if: always()
        run: ./scripts/99-cleanup.sh
```
For real releases, combine with scenario 4 so the pushed image has no keys.

## 10. Behind a reverse proxy

If nginx/Traefik/an ALB terminates TLS at `https://app.example.com`:

- Set `APP_HOST=app.example.com` and `app_public_port` to 443 (edit
  `app_public_url` in group_vars to drop `:443` if you like). SAML URLs must use the public name.
- Add `server.forward-headers-strategy: native` to `application.yml.j2` so Spring
  sees the original scheme/host, and only trust headers from the proxy.
- The app can keep its own HTTPS (end-to-end TLS) or switch to HTTP on a private network.
- Sticky sessions or a shared session store (Spring Session + Redis) are required with
  more than one replica: the SAML request is stored in the HTTP session.

## 11. Kubernetes

- Image: build with scenario 4 (no keys inside).
- `Secret` (type `kubernetes.io/tls` or generic) → mounted at `/opt/app/certs`.
- `ConfigMap` with `application.yml` → mounted at `/opt/app/config`.
- `securityContext: runAsUser: 10001, fsGroup: 10001, readOnlyRootFilesystem: true`
  (plus an `emptyDir` on `/opt/app/logs` and `/tmp`).
- Probes: `/actuator/health/liveness` and `/actuator/health/readiness` (scheme HTTPS).
- cert-manager can issue the TLS cert; keep the SAML pair as a long-lived Secret.

## 12. Rootless Docker, Podman, Docker Desktop

- **Rootless Docker**: `DOCKER_SOCK=$XDG_RUNTIME_DIR/docker.sock`.
- **Podman**: `systemctl --user enable --now podman.socket`, then
  `DOCKER_SOCK=$XDG_RUNTIME_DIR/podman/podman.sock` and alias `docker=podman`.
  `community.docker.docker_api` works against Podman's Docker-compatible API.
- **Docker Desktop (mac/Windows)**: the default `/var/run/docker.sock` works.
  On Windows use WSL2 and keep the project inside the WSL filesystem.

## 13. Corporate proxy / air-gapped

- Mirror the four upstream images and point `env.sh` at your registry
  (`JAVA_BASE_IMAGE`, `MAVEN_IMAGE`, `ANSIBLE_PYTHON_IMAGE`, `KEYCLOAK_IMAGE`).
- Maven: put a `settings.xml` with your Nexus/Artifactory mirror in `.m2/` (it's mounted
  as the Maven home). The mirror must also proxy `build.shibboleth.net` (OpenSAML).
- Proxy for the image builds (steps 1-2): set it once in `DOCKER_BUILD_OPTS`, e.g.
  `DOCKER_BUILD_OPTS="--build-arg http_proxy=http://proxy:3128 --build-arg https_proxy=http://proxy:3128"`.
  If the proxy only listens on the host's 127.0.0.1, use `DOCKER_BUILD_OPTS="--network host"`.
- TLS-inspecting proxy: the build containers must trust its CA, or pip fails with
  `CERTIFICATE_VERIFY_FAILED`. Use a base image that already trusts your CA
  (point `ANSIBLE_PYTHON_IMAGE` / `JAVA_BASE_IMAGE` at it), or add a step that copies the CA
  and sets `PIP_CERT`.
- No access to Ansible Galaxy: put the collection tarballs in
  `docker/ansible-runner/collections/` (see the README there); step 2 then installs offline.

## 14. OIDC instead of SAML

Same structure. Swap `spring-boot-starter-security-saml2` for
`spring-boot-starter-security-oauth2-client`, `.saml2Login()` for `.oauth2Login()`,
make the Keycloak client `"protocol": "openid-connect"` with a secret, and render
`spring.security.oauth2.client.registration.keycloak.*` instead. The SAML key pair is
no longer needed; the TLS and CA parts stay.

## 15. Upgrading versions

All pinned in one place:

| What | Where |
|------|-------|
| Java runtime / build JDK | `JAVA_BASE_IMAGE`, `MAVEN_IMAGE` in `env.sh`; `java.version` in `app/pom.xml` |
| Spring Boot | `<parent>` version in `app/pom.xml` |
| Keycloak | `KEYCLOAK_IMAGE` in `env.sh` |
| Ansible | `ANSIBLE_CORE_VERSION` in `env.sh`; collections in `docker/ansible-runner/requirements.yml` |

Rebuild from step 1 after changing them; `08-verify.sh` tells you if SAML still works.

## 16. Production hardening

- [ ] No keys in the image (scenario 4) and secrets from a vault (scenario 8)
- [ ] Real certificates from your CA; `ca.key` never leaves the CA
- [ ] Keycloak in production mode (`start`, real database, HTTPS, no default admin)
- [ ] Remove the demo users from `realm_users`
- [ ] `saml.encrypt: true` on the client + `decryption.credentials` in the app if assertions carry sensitive attributes
- [ ] Scan images (`docker scout`, Trivy) and rebuild the base image regularly for OS/JRE patches
- [ ] Pin images by digest (`eclipse-temurin@sha256:...`) for reproducible builds
- [ ] Read-only root filesystem, drop capabilities (`--read-only --cap-drop ALL --tmpfs /tmp`)
- [ ] Ship logs to stdout only (drop `logging.file.name`) when a log collector reads container output
