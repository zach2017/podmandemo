# hello-java24

A small Java 24 application built with Gradle. It is the sample project that
`02-install-jenkins.sh` pushes to Gitea and that Jenkins builds.

| File | Purpose |
| --- | --- |
| `Jenkinsfile` | The pipeline: load global vars, show the build config, build + test, run |
| `ci/globals.properties` | Global variables of the pipeline, read from this file in the first stage |
| `build.gradle.kts` | Gradle build; reads `IMAGE_*` / `REGISTRY_*` from the environment |
| `src/main/java/.../Greeter.java` | Uses stream gatherers, an API that is final since Java 24 |

## Build it yourself

You need JDK 24 and Gradle 8.14 or newer.

```bash
gradle build        # compile, test, jar, build/docker/Dockerfile
gradle run          # print the greetings and the build settings
```

Outside Jenkins the `IMAGE_*` / `REGISTRY_*` variables are not set, so the build falls back
to defaults. Try it with the platform values:

```bash
IMAGE_JAVA_RUNTIME=docker.io/library/eclipse-temurin:24-jre-noble \
REGISTRY_INTERNAL_URL=registry.example.com \
APP_GREETING="Hi" APP_AUDIENCE="Ada,Linus" \
gradle run
```

To build with a newer JDK: `gradle -PjavaVersion=25 build` (in Jenkins: change `CI_JAVA_VERSION`
in `ci/globals.properties`; the agent image must contain that JDK).
