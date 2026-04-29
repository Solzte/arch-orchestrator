# syntax=docker/dockerfile:1.7
# =============================================================================
#  Arch-Orchestrator :: Core JVM image (multi-stage)
# -----------------------------------------------------------------------------
#  Stage 1 — builder : Gradle 8 + JDK, produces a runnable shadow (uber) JAR.
#  Stage 2 — runtime : Eclipse Temurin JRE on a slim base, non-root, locked-down.
# =============================================================================

# ----------------------------- Build args ------------------------------------
ARG JDK_VERSION=21
ARG APP_VERSION=1.0.0

# =============================================================================
# Stage 1 — Build
# =============================================================================
FROM gradle:8.10.2-jdk${JDK_VERSION} AS builder

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

WORKDIR /workspace

# Pre-warm dependency cache: copy build descriptors first, then sources.
COPY --chown=gradle:gradle settings.gradle.kts build.gradle.kts gradle.properties ./

RUN --mount=type=cache,target=/home/gradle/.gradle/caches \
    gradle --no-daemon dependencies || true

COPY --chown=gradle:gradle src ./src

# Produce a runnable shadow (uber) JAR.
RUN --mount=type=cache,target=/home/gradle/.gradle/caches \
    gradle --no-daemon clean shadowJar -x test && \
    cp build/libs/*-all.jar /workspace/app.jar

# =============================================================================
# Stage 2 — Runtime
# =============================================================================
FROM eclipse-temurin:${JDK_VERSION}-jre-jammy AS runtime

ARG APP_VERSION
LABEL org.opencontainers.image.title="arch-orchestrator-core" \
      org.opencontainers.image.description="JVM core for Arch-Orchestrator" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.source="https://github.com/your-org/arch-orchestrator" \
      org.opencontainers.image.licenses="MIT"

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    APP_HOME=/opt/archo \
    APP_LOG_DIR=/var/log/archo \
    JAVA_OPTS=""

# Install minimal runtime utilities — wget for healthchecks, tini for PID 1.
RUN apt-get update \
 && apt-get install -y --no-install-recommends wget tini ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && groupadd --system --gid 10001 archo \
 && useradd  --system --uid 10001 --gid archo --home-dir ${APP_HOME} --shell /usr/sbin/nologin archo \
 && mkdir -p ${APP_HOME} ${APP_LOG_DIR} \
 && chown -R archo:archo ${APP_HOME} ${APP_LOG_DIR}

WORKDIR ${APP_HOME}

COPY --from=builder --chown=archo:archo /workspace/app.jar ${APP_HOME}/app.jar

USER archo:archo

EXPOSE 8080 7777/tcp 7777/udp

HEALTHCHECK --interval=15s --timeout=5s --start-period=45s --retries=6 \
    CMD wget -qO- --tries=1 --timeout=2 http://127.0.0.1:8080/health || exit 1

ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["sh", "-c", "exec java $JAVA_OPTS -jar /opt/archo/app.jar"]
