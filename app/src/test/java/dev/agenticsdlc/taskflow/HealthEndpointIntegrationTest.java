package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Duration;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.web.servlet.MockMvc;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;

/** Spec 009: the full health endpoint answers in bounded time, even when the database is stuck. */
@SpringBootTest
@AutoConfigureMockMvc
@Testcontainers
class HealthEndpointIntegrationTest {

  @Container @ServiceConnection
  static PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:16-alpine");

  @Autowired private MockMvc mvc;

  @Test
  void healthIsUpWithExpectedComponentsWithinTimeLimit() {
    assertTimeoutPreemptively(
        Duration.ofSeconds(5),
        () ->
            mvc.perform(get("/actuator/health"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("UP"))
                .andExpect(jsonPath("$.components.db.status").value("UP"))
                .andExpect(jsonPath("$.components.diskSpace.status").value("UP"))
                .andExpect(jsonPath("$.components.livenessState.status").value("UP"))
                .andExpect(jsonPath("$.components.readinessState.status").value("UP"))
                .andExpect(jsonPath("$.components.db.details").doesNotExist()));
  }

  @Test
  void healthIsDownNotHangingWhenDatabaseIsUnresponsive() throws Exception {
    pauseDatabase();
    try {
      assertTimeoutPreemptively(
          Duration.ofSeconds(10),
          () ->
              mvc.perform(get("/actuator/health"))
                  .andExpect(status().isServiceUnavailable())
                  .andExpect(jsonPath("$.status").value("DOWN")));
    } finally {
      unpauseDatabase();
    }
  }

  @Test
  void probeGroupsAreUnaffectedByDatabaseOutage() throws Exception {
    pauseDatabase();
    try {
      assertTimeoutPreemptively(
          Duration.ofSeconds(10),
          () -> {
            mvc.perform(get("/actuator/health/readiness"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("UP"));
            mvc.perform(get("/actuator/health/liveness"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("UP"));
          });
    } finally {
      unpauseDatabase();
    }
    assertThat(postgres.isRunning()).isTrue();
  }

  private static void pauseDatabase() {
    postgres.getDockerClient().pauseContainerCmd(postgres.getContainerId()).exec();
  }

  private static void unpauseDatabase() {
    postgres.getDockerClient().unpauseContainerCmd(postgres.getContainerId()).exec();
  }
}
