# Packages the JAR that CI already built and tested, so the image ships exactly
# the artifact that passed the gates. Build the JAR first: ./mvnw -DskipTests package
# Official Eclipse Temurin image, pulled via the AWS public mirror of Docker Official
# Images to avoid Docker Hub's anonymous pull rate limits.
ARG BASE_IMAGE=public.ecr.aws/docker/library/eclipse-temurin:21-jre-alpine

FROM ${BASE_IMAGE} AS extract
WORKDIR /build
COPY app/target/taskflow.jar app.jar
RUN java -Djarmode=tools -jar app.jar extract --layers --launcher --destination extracted

FROM ${BASE_IMAGE}
LABEL org.opencontainers.image.source="https://github.com/xplore/agentic-sdlc-reference-1" \
      org.opencontainers.image.description="TaskFlow: sample app for the agentic SDLC reference" \
      org.opencontainers.image.licenses="MIT"
RUN addgroup -S app && adduser -S -G app -u 10001 app
WORKDIR /app
# Least-changing layers first for better caching
COPY --from=extract /build/extracted/dependencies/ ./
COPY --from=extract /build/extracted/spring-boot-loader/ ./
COPY --from=extract /build/extracted/snapshot-dependencies/ ./
COPY --from=extract /build/extracted/application/ ./
USER 10001
EXPOSE 8080
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75 -XX:+ExitOnOutOfMemoryError"
HEALTHCHECK --interval=30s --timeout=3s --start-period=40s \
  CMD wget -qO- http://localhost:8080/actuator/health/liveness || exit 1
ENTRYPOINT ["java", "org.springframework.boot.loader.launch.JarLauncher"]
