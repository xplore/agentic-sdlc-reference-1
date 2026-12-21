# ADR 0004: Java 21 and Spring Boot for the API

Status: Accepted

## Context

The reference must be credible to enterprise teams and maintainable by its owner, who has
deep Java experience. Agents perform best on mainstream stacks with strong conventions and
fast, deterministic tooling.

## Decision

Java 21, Spring Boot 4, Spring Data JPA, Flyway and PostgreSQL 16, built with the Maven
wrapper. Quality gates: Spotless (google-java-format), Checkstyle, SpotBugs with FindSecBugs,
JaCoCo (80% line coverage), ArchUnit layering rules, JUnit 5, Testcontainers.

## Consequences

- Positive: strong typing and compile-time checks catch agent mistakes early; ArchUnit makes
  the architecture executable; Testcontainers tests against real Postgres.
- Positive: widely understood; easy to transfer the patterns to existing enterprise code.
- Negative: heavier than a scripting stack; cold starts matter on free hosting (virtual
  threads and a layered image help).

## Alternatives considered

- Python or Node for the API: less familiar to the owner and weaker static guarantees.
- Kotlin: attractive, but Java keeps the reference accessible to the widest audience.
