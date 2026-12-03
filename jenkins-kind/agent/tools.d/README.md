# Extra build tools for the Jenkins agent

Every `*.sh` file in this folder runs **as root while the agent image is built**, in
alphabetical order. Use it for tools that are not a plain Debian package.

1. Add a script, for example `20-node.sh` (or rename `10-maven.sh.example` to `10-maven.sh`).
2. Raise `AGENT_IMAGE_TAG` in `config/settings.env` (for example `1.0.1`).
3. Run `./02-install-jenkins.sh` again. It rebuilds the image, loads it into kind and
   points the agent pod template at the new tag.

Guidelines for a script:

- start with `set -euo pipefail` so a failed download stops the build
- install into `/opt/<tool>` and link the binaries into `/usr/local/bin` (already on `PATH`)
- verify what you download (checksum or signature)
- leave nothing behind in `/tmp`

Plain Debian packages do not need a script:

```bash
AGENT_EXTRA_APT_PACKAGES="make jq" AGENT_IMAGE_TAG=1.0.1 ./02-install-jenkins.sh
```
