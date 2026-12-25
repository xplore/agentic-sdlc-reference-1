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
RUN java -Djarmode=tools -jar app.jar extract --layers --launcher --destination extracted

FROM ${BASE_IMAGE}
ARG OTEL_AGENT_VERSION
ARG OTEL_AGENT_SHA256
ARG APP_VERSION=dev
LABEL org.opencontainers.image.source="https://github.com/xplore/agentic-sdlc-reference-1" \
      org.opencontainers.image.description="TaskFlow: sample app for the agentic SDLC reference" \
      org.opencontainers.image.licenses="MIT"
RUN addgroup -S app && adduser -S -G app -u 10001 app && mkdir -m 755 /otel
WORKDIR /app
# Least-changing layers first for better caching
COPY --from=extract /build/extracted/dependencies/ ./
COPY --from=extract /build/extracted/spring-boot-loader/ ./
COPY --from=extract /build/extracted/snapshot-dependencies/ ./
COPY --from=extract /build/extracted/application/ ./
# Attached only when JDK_JAVA_OPTIONS=-javaagent:/otel/opentelemetry-javaagent.jar is set
# (see docs/guides/observability.md), so the free tier's 512 MB is not spent by default.
ADD --chmod=444 --checksum=sha256:${OTEL_AGENT_SHA256} \
  https://github.com/open-telemetry/opentelemetry-java-instrumentation/releases/download/v${OTEL_AGENT_VERSION}/opentelemetry-javaagent.jar \
  /otel/opentelemetry-javaagent.jar
USER 10001
EXPOSE 8080
ENV JAVA_TOOL_OPTIONS="-Xmx192m -XX:MaxMetaspaceSize=128m -XX:ReservedCodeCacheSize=48m -XX:MaxDirectMemorySize=32m -Xss512k -XX:+ExitOnOutOfMemoryError" \
    SENTRY_RELEASE="taskflow@${APP_VERSION}" \
    OTEL_SERVICE_NAME="taskflow" \
    OTEL_SERVICE_VERSION="${APP_VERSION}"
HEALTHCHECK --interval=30s --timeout=3s --start-period=40s \
  CMD wget -qO- http://localhost:8080/actuator/health/liveness || exit 1
ENTRYPOINT ["java", "org.springframework.boot.loader.launch.JarLauncher"]
