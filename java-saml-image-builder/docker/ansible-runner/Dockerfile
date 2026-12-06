# -----------------------------------------------------------------------------
# Ansible runner image: the only tool image the host needs.
#  - ansible-core + community.docker (docker_api connection talks to the
#    Docker socket, so no docker CLI or SSH is needed)
#  - openssl for certificate generation
# -----------------------------------------------------------------------------
ARG PYTHON_IMAGE=python:3.13-slim-trixie
FROM ${PYTHON_IMAGE}

ARG ANSIBLE_CORE_VERSION=2.22.1

RUN apt-get update \
 && apt-get install -y --no-install-recommends openssl curl ca-certificates \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/*

RUN pip install --no-cache-dir \
      "ansible-core==${ANSIBLE_CORE_VERSION}" \
      "docker>=7.1" \
      "requests"

# Collections: from Ansible Galaxy, or offline from collections/*.tar.gz
# when that folder has tarballs (air-gapped builds, docs/scenarios.md #13).
COPY requirements.yml /tmp/requirements.yml
COPY collections/ /tmp/collections/
RUN set -e; \
    if ls /tmp/collections/*.tar.gz >/dev/null 2>&1; then \
      ansible-galaxy collection install /tmp/collections/*.tar.gz -p /usr/share/ansible/collections; \
    else \
      ansible-galaxy collection install -r /tmp/requirements.yml -p /usr/share/ansible/collections; \
    fi; \
    rm -rf /tmp/requirements.yml /tmp/collections; \
    ansible-galaxy collection list community.docker

ENV ANSIBLE_FORCE_COLOR=1 \
    ANSIBLE_LOCAL_TEMP=/tmp/.ansible/tmp \
    ANSIBLE_HOME=/tmp/.ansible

WORKDIR /work/ansible
CMD ["ansible-playbook", "--version"]
