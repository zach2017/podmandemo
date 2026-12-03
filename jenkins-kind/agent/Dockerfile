# Jenkins build agent with a JDK and Gradle baked in.
#
# 02-install-jenkins.sh builds this image and loads it into the kind cluster.
# Build it by hand with:
#   docker build -t kind.local/jenkins-agent-gradle:1.0.0 agent/
#
# Adding build tools - three ways, pick whichever fits:
#   1. Debian packages:   AGENT_EXTRA_APT_PACKAGES="make jq maven" ./02-install-jenkins.sh
#   2. Anything else:     drop an install script into agent/tools.d/ (see tools.d/README.md)
#   3. Another version:   override JDK_IMAGE / GRADLE_VERSION in config/settings.env
# After changing the image, raise AGENT_IMAGE_TAG and re-run ./02-install-jenkins.sh.

# The official Jenkins inbound agent (Debian). The default is the tag the Jenkins chart uses.
ARG AGENT_BASE_IMAGE=jenkins/inbound-agent:3396.ve02b_5cde31b_2-5-jdk25
# Image the build JDK is copied from. Any eclipse-temurin *-jdk-noble tag works.
ARG JDK_IMAGE=eclipse-temurin:24-jdk-noble

# hadolint ignore=DL3006
FROM ${JDK_IMAGE} AS build-jdk

# hadolint ignore=DL3006
FROM ${AGENT_BASE_IMAGE}

ARG GRADLE_VERSION=8.14.8
# SHA-256 of gradle-${GRADLE_VERSION}-bin.zip from https://gradle.org/release-checksums/
ARG GRADLE_SHA256=94da89692fc3ca6d2d0ce6bb48548762ea0f1897ba444286f5c7f3759c7af651
# Extra Debian packages, space separated
ARG EXTRA_APT_PACKAGES=""

# Install as root (uid 0); the image switches back to the jenkins user (uid 1000) below.
USER 0
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

# unzip is needed for the Gradle download; EXTRA_APT_PACKAGES is split on spaces on purpose.
# hadolint ignore=DL3008,SC2086
RUN apt-get update \
 && apt-get install -y --no-install-recommends unzip ${EXTRA_APT_PACKAGES} \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/*

# JDK used by builds. The agent's own JDK stays in /opt/java/openjdk and keeps running
# the Jenkins agent process, so the two can be upgraded independently.
COPY --from=build-jdk /opt/java/openjdk /opt/java/build-jdk

# Gradle, verified against the published checksum.
RUN curl --fail --silent --show-error --location \
      --output /tmp/gradle.zip \
      "https://services.gradle.org/distributions/gradle-${GRADLE_VERSION}-bin.zip" \
 && echo "${GRADLE_SHA256}  /tmp/gradle.zip" | sha256sum --check - \
 && unzip -q /tmp/gradle.zip -d /opt \
 && ln -s "/opt/gradle-${GRADLE_VERSION}" /opt/gradle \
 && rm /tmp/gradle.zip

# Optional tool installers: every agent/tools.d/*.sh runs here, as root, in name order.
COPY tools.d/ /usr/local/share/agent-tools.d/
RUN for script in /usr/local/share/agent-tools.d/*.sh; do \
      [ -e "${script}" ] || continue; \
      echo ">> running ${script}"; \
      bash "${script}"; \
    done

# JENKINS_JAVA_BIN: the entrypoint of the base image starts the agent with this JVM.
# JAVA_HOME / PATH:  what build steps (sh 'java ...', sh 'gradle ...') get.
ENV JENKINS_JAVA_BIN=/opt/java/openjdk/bin/java \
    JAVA_HOME=/opt/java/build-jdk \
    GRADLE_HOME=/opt/gradle \
    GRADLE_USER_HOME=/home/jenkins/.gradle \
    PATH=/opt/java/build-jdk/bin:/opt/gradle/bin:${PATH}

# The jenkins user of the base image. Numeric, so Kubernetes can verify the pod is not root.
USER 1000

# Gradle defaults for throw-away CI pods: no background daemon, and let toolchains
# find both JDKs in the image instead of trying to download one.
RUN mkdir -p "${GRADLE_USER_HOME}" \
 && printf '%s\n' \
      'org.gradle.daemon=false' \
      'org.gradle.java.installations.paths=/opt/java/build-jdk,/opt/java/openjdk' \
      'org.gradle.java.installations.auto-download=false' \
      > "${GRADLE_USER_HOME}/gradle.properties" \
 && java -version \
 && gradle --version
