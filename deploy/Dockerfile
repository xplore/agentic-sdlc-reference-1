# Packages the JAR that CI already built and tested, so the image ships exactly
# the artifact that passed the gates. Build the JAR first: ./mvnw -DskipTests package
# Official Eclipse Temurin image, pulled via the AWS public mirror of Docker Official
# Images to avoid Docker Hub's anonymous pull rate limits.
ARG BASE_IMAGE=public.ecr.aws/docker/library/eclipse-temurin:21-jre-alpine
# OpenTelemetry Java agent, pinned by version and checksum (supply chain: no unverified downloads)
ARG OTEL_AGENT_VERSION=2.34.0
ARG OTEL_AGENT_SHA256=da44154cea128257779c8a782b9651fd7c0c6aa177cd3810f9a867ac8509555d

FROM ${BASE_IMAGE} AS extract
WORKDIR /build
COPY app/target/taskflow.jar app.jar
# Extracted-jar layout (no launcher): AppCDS needs a stable jar class path (spec 022).
RUN java -Djarmode=tools -jar app.jar extract --destination extracted

# Training run for the class-data-sharing archive. It needs a database, so a throwaway Postgres runs
# inside this stage only; nothing from it reaches the final image. The training may fail without
# failing the build: with -Xshare:auto the app then starts without the archive (spec 022 AC4).
FROM extract AS cds
RUN mkdir -p /app && cp -r extracted/. /app/
RUN ( apk add --no-cache postgresql su-exec \
      && mkdir -p /tmp/pg && chown postgres /tmp/pg \
      && su-exec postgres initdb -D /tmp/pg/data \
      && su-exec postgres pg_ctl -D /tmp/pg/data -o "-k /tmp/pg -c listen_addresses=127.0.0.1" -w start \
      && su-exec postgres createdb -h 127.0.0.1 taskflow \
      && su-exec postgres psql -h 127.0.0.1 -c "CREATE USER taskflow PASSWORD 'taskflow' SUPERUSER" \
      && cd /app \
      && DATABASE_URL=jdbc:postgresql://127.0.0.1:5432/taskflow DATABASE_USERNAME=taskflow DATABASE_PASSWORD=taskflow \
         java -XX:ArchiveClassesAtExit=/app/app.jsa -Dspring.context.exit=onRefresh -jar /app/app.jar \
    ) || { rm -f /app/app.jsa; echo "CDS training run failed; the image ships without an archive"; }

FROM ${BASE_IMAGE}
ARG OTEL_AGENT_VERSION
ARG OTEL_AGENT_SHA256
ARG APP_VERSION=dev
LABEL org.opencontainers.image.source="https://github.com/xplore/agentic-sdlc-reference-1" \
      org.opencontainers.image.description="TaskFlow: sample app for the agentic SDLC reference" \
      org.opencontainers.image.licenses="MIT"
RUN addgroup -S app && adduser -S -G app -u 10001 app && mkdir -m 755 /otel
WORKDIR /app
# Same path and files as in the training run, so the archive matches the class path.
COPY --from=cds /app/ ./
# Attached only when JDK_JAVA_OPTIONS=-javaagent:/otel/opentelemetry-javaagent.jar is set
# (see docs/guides/observability.md), so the free tier's 512 MB is not spent by default.
ADD --chmod=444 --checksum=sha256:${OTEL_AGENT_SHA256} \
  https://github.com/open-telemetry/opentelemetry-java-instrumentation/releases/download/v${OTEL_AGENT_VERSION}/opentelemetry-javaagent.jar \
  /otel/opentelemetry-javaagent.jar
USER 10001
EXPOSE 8080
# TieredStopAtLevel=1 (C1 only) cuts start-up on a fraction of a CPU but caps peak throughput; remove it
# on a paid plan with steady load (docs/guides/cold-start.md).
ENV JAVA_TOOL_OPTIONS="-Xmx176m -XX:MaxMetaspaceSize=160m -XX:ReservedCodeCacheSize=48m -XX:MaxDirectMemorySize=32m -Xss512k -XX:+ExitOnOutOfMemoryError -XX:TieredStopAtLevel=1 -XX:SharedArchiveFile=/app/app.jsa -Xshare:auto" \
    SENTRY_RELEASE="taskflow@${APP_VERSION}" \
    OTEL_SERVICE_NAME="taskflow" \
    OTEL_SERVICE_VERSION="${APP_VERSION}"
HEALTHCHECK --interval=30s --timeout=3s --start-period=40s \
  CMD wget -qO- http://localhost:8080/actuator/health/liveness || exit 1
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
