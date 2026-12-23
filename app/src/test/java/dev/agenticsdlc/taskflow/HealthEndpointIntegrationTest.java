package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Duration;
import org.junit.jupiter.api.AfterEach;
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
    assertTimeoutPreemptively(
        Duration.ofSeconds(10),
        () ->
            mvc.perform(get("/actuator/health"))
                .andExpect(status().isServiceUnavailable())
                .andExpect(jsonPath("$.status").value("DOWN")));
  }

  @Test
  void probeGroupsAreUnaffectedByDatabaseOutage() throws Exception {
    pauseDatabase();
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
  }

  /** Leaves the shared container and Hikari pool healthy for whichever test JUnit runs next. */
  @AfterEach
  void restoreDatabaseAndAwaitHealthUp() throws Exception {
    unpauseDatabaseIfPaused();
    long deadline = System.nanoTime() + Duration.ofSeconds(15).toNanos();
    while (!healthIsUp()) {
      assertThat(System.nanoTime()).as("health did not report UP within 15 s").isLessThan(deadline);
      Thread.sleep(250);
    }
  }

  private boolean healthIsUp() {
    try {
      return mvc.perform(get("/actuator/health")).andReturn().getResponse().getStatus() == 200;
    } catch (Exception e) {
      return false;
    }
  }

  private static void pauseDatabase() {
    postgres.getDockerClient().pauseContainerCmd(postgres.getContainerId()).exec();
  }

  private static void unpauseDatabaseIfPaused() {
    var docker = postgres.getDockerClient();
    var state = docker.inspectContainerCmd(postgres.getContainerId()).exec().getState();
    if (Boolean.TRUE.equals(state.getPaused())) {
      docker.unpauseContainerCmd(postgres.getContainerId()).exec();
    }
  }
}
