#!/usr/bin/env bash
# Step 4 - Build the Spring Boot jar with Maven + JDK 25 in a container.
# Output: app/target/saml-demo-app.jar
# Set LOCAL_BUILD=1 to use a Maven/JDK 25 installed on the host instead.
# shellcheck source=lib/common.sh
source "$(dirname "$0")/lib/common.sh"

log "Building Spring Boot application"
if [[ "${LOCAL_BUILD:-0}" == "1" ]]; then
  (cd "${ROOT_DIR}/app" && mvn -B package -DskipTests)
else
  mkdir -p "${ROOT_DIR}/.m2"   # Maven cache, reused between builds
  docker run --rm \
    --user "$(id -u):$(id -g)" \
    -e MAVEN_CONFIG=/var/maven/.m2 \
    -v "${ROOT_DIR}/.m2:/var/maven/.m2" \
    -v "${ROOT_DIR}/app:/build" -w /build \
    "${MAVEN_IMAGE}" \
    mvn -B -Duser.home=/var/maven package -DskipTests
fi

JAR="${ROOT_DIR}/app/target/saml-demo-app.jar"
[[ -f "$JAR" ]] || die "Build finished but $JAR is missing"
ok "Built $(du -h "$JAR" | cut -f1) ${JAR#"${ROOT_DIR}"/}"
