# -----------------------------------------------------------------------------
# Generic Java 25 base image.
#  - Eclipse Temurin 25 JRE on Ubuntu 24.04 (noble)
#  - python3 so Ansible modules (copy, template, user, ...) can run inside it
#  - tini as PID 1 so the JVM gets signals and zombies are reaped
#  - curl for health checks
# Nothing app-specific lives here: Ansible adds that in step 6.
# -----------------------------------------------------------------------------
ARG JAVA_BASE_IMAGE=eclipse-temurin:25-jre-noble
FROM ${JAVA_BASE_IMAGE}

LABEL org.opencontainers.image.title="java25-base" \
      org.opencontainers.image.description="Java 25 JRE base image, prepared for Ansible configuration"

RUN apt-get update \
 && apt-get install -y --no-install-recommends python3 tini curl ca-certificates tzdata \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/*

ENV TZ=UTC \
    LANG=C.UTF-8

ENTRYPOINT ["/usr/bin/tini", "--"]
# Keeps the container alive so Ansible can configure it. The final app image
# replaces this CMD with the application start script (see step 6).
CMD ["sleep", "infinity"]
