# Jenkins + Gitea on kind

A complete CI playground on your laptop: a kind (Kubernetes in Docker) cluster running
Jenkins and Gitea, installed with Helm, with a Gradle/JDK 24 build agent and a sample
Java 24 project that builds on every push.

## Quick start

You need Docker (give it about 4 CPUs and 8 GB of memory), `kind`, `kubectl`, `helm`
(3.7 or newer), `git` and `curl`.

```bash
./01-create-cluster.sh      # kind cluster, ports published on 127.0.0.1
./02-install-jenkins.sh     # agent image, Gitea, build-config, Jenkins, sample repo
```

The second script takes roughly 10 minutes the first time (image pulls, plugin downloads).
When it finishes it prints the addresses and how to read the generated passwords:

| What | Address | Login |
| --- | --- | --- |
| Jenkins | http://localhost:8080 | `admin` |
| Gitea | http://localhost:3000 | `gitea_admin` |
| Sample repository | http://localhost:3000/demo/hello-java24 | |
| Sample pipeline | http://localhost:8080/job/hello-java24/ | |

Within a minute or two Jenkins finds the repository and builds the `main` branch. Push a
change to Gitea and the webhook starts the next build.

Both scripts can be run again at any time; they only change what is missing.

## What is in here

| Path | What it is |
| --- | --- |
| `01-create-cluster.sh` | Script 1: creates (or with `delete`, removes) the kind cluster |
| `02-install-jenkins.sh` | Script 2: Helm installs, Gitea setup, Jenkins to Gitea connection; `port-forward` mode |
| `config/settings.env` | Ports, cluster name, chart and tool versions for both scripts |
| `config/build-config.yaml` | **The list of images and registry URLs** every build can see |
| `charts/build-config/` | Helm chart that publishes that list to Jenkins |
| `helm/jenkins-values.yaml` | Jenkins chart values: plugins, config sidecar, Gitea connection, sample job, agent pod |
| `helm/gitea-values.yaml` | Gitea chart values: single pod, SQLite, NodePort |
| `agent/` | Dockerfile of the build agent (JDK 24 + Gradle) and the place to add tools |
| `sample-app/` | The hello-java24 project that is pushed to Gitea, with its `Jenkinsfile` |

## How the image and registry list reaches a build

`config/build-config.yaml` holds the list:

```yaml
registries:
  - name: dockerhub            # -> REGISTRY_DOCKERHUB_URL=docker.io
    url: docker.io
images:
  - name: java-runtime         # -> IMAGE_JAVA_RUNTIME=docker.io/library/eclipse-temurin:24-jre-noble
    registry: dockerhub
    repository: library/eclipse-temurin
    tag: 24-jre-noble
```

The `build-config` chart turns it into two ConfigMaps in the `jenkins` namespace:

1. `build-config-env`: one key per variable. Every agent pod loads it with `envFrom`
   (see `agent.yamlTemplate` in `helm/jenkins-values.yaml`), so the variables are in the
   pod's environment from the moment it starts.
2. `build-config-jcasc`: the same variables as Jenkins global environment variables. The
   config sidecar that runs next to Jenkins (the chart's `config-reload` container) watches
   for this ConfigMap and reloads it into Jenkins without a restart.

The sample `build.gradle.kts` reads `IMAGE_JAVA_RUNTIME` and `REGISTRY_INTERNAL_URL` and
uses them for the Dockerfile it generates and the image name it reports.

Change the list, then apply it:

```bash
helm --kube-context kind-jenkins -n jenkins upgrade --install build-config \
     charts/build-config --values config/build-config.yaml
```

The next build already has the new values.

## Common changes

**Add a Jenkins plugin.** Add its ID to `controller.additionalPlugins` in
`helm/jenkins-values.yaml` and re-run `./02-install-jenkins.sh`. The Git plugins installed
on top of the chart's `git` plugin are `gitea`, `git-parameter` and
`basic-branch-build-strategies`.

**Add a build tool to the agent.** Three options, all described at the top of
`agent/Dockerfile`:

```bash
# Debian packages
AGENT_EXTRA_APT_PACKAGES="make jq" AGENT_IMAGE_TAG=1.0.1 ./02-install-jenkins.sh
# anything else: put an install script in agent/tools.d/ (see the README there)
# a tool in its own container: agent.additionalContainers in helm/jenkins-values.yaml
```

**Change the pipeline's global variables.** They live in `sample-app/ci/globals.properties`
inside the repository. The first stage of the `Jenkinsfile` reads the file and exports every
key as an environment variable for the rest of the build. Edit the file in Gitea and commit.

**Use other ports.** Set `JENKINS_HOST_PORT` / `GITEA_HOST_PORT` in `config/settings.env`
before creating the cluster. kind fixes port mappings at creation time, so for an existing
cluster run `./01-create-cluster.sh delete` first.

**Use another Java or Gradle version.** `JDK_IMAGE`, `GRADLE_VERSION` and `GRADLE_SHA256`
in `config/settings.env` control the agent image; `CI_JAVA_VERSION` in
`sample-app/ci/globals.properties` controls what the sample is built for. Java 24 is what
this setup ships with; it is a short-term release that no longer gets updates, and Java 25
is the current long-term one (`JDK_IMAGE=eclipse-temurin:25-jdk-noble`).

## Reaching the services from the laptop

The kind cluster forwards two ports from `127.0.0.1` to NodePort services, so nothing else
has to keep running:

| Laptop | NodePort | Service |
| --- | --- | --- |
| `localhost:8080` | 30080 | `jenkins` (namespace `jenkins`) |
| `localhost:3000` | 30300 | `gitea-http` (namespace `gitea`) |

`kubectl port-forward` works as well, for example to reach them on other ports:

```bash
./02-install-jenkins.sh port-forward
# the same by hand:
kubectl --context kind-jenkins -n jenkins port-forward svc/jenkins 18080:8080
kubectl --context kind-jenkins -n gitea   port-forward svc/gitea-http 13000:3000
```

Links that Jenkins and Gitea generate keep pointing at ports 8080 and 3000.

## Passwords

Nothing is hard-coded. Passwords are generated on the first run and stored as Kubernetes
secrets:

```bash
# Jenkins admin
kubectl --context kind-jenkins -n jenkins get secret jenkins \
  -o go-template='{{ index .data "jenkins-admin-password" | base64decode }}{{ "\n" }}'
# Gitea admin
kubectl --context kind-jenkins -n gitea get secret gitea-admin \
  -o go-template='{{ .data.password | base64decode }}{{ "\n" }}'
```

Jenkins talks to Gitea as the user `jenkins` (secret `gitea-credentials` in the `jenkins`
namespace), which only has write access to the sample repository.

## Remove everything

```bash
./01-create-cluster.sh delete
```

## Good to know

- This is a local playground: plain HTTP, SQLite for Gitea, one node. Do not expose it.
- Chart versions are pinned in `config/settings.env` (Jenkins chart 5.14.8, Gitea chart
  12.7.0). `helm/gitea-values.yaml` is written for the 12.x Gitea chart; the next major
  version renames several settings.
- If the Jenkins install step fails, the script prints the `kubectl` commands that show why
  (most often a plugin download that timed out; running the script again continues).
- Builds download their dependencies from Maven Central, so the cluster needs internet access.
