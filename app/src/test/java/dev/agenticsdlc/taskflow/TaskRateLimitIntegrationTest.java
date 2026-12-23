package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import dev.agenticsdlc.taskflow.persistence.TaskRepository;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;

@SpringBootTest(properties = "taskflow.rate-limit.create-per-minute=2")
@AutoConfigureMockMvc
@Testcontainers
class TaskRateLimitIntegrationTest {

  @Container @ServiceConnection
  static PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:16-alpine");

  @Autowired private MockMvc mvc;
  @Autowired private TaskRepository repository;

  @Test
  void createIsLimitedButReadsAreNot() throws Exception {
    for (int i = 0; i < 2; i++) {
      mvc.perform(
              post("/api/tasks")
                  .contentType(MediaType.APPLICATION_JSON)
                  .content("{\"title\":\"x\"}"))
          .andExpect(status().isCreated());
    }
    mvc.perform(
            post("/api/tasks").contentType(MediaType.APPLICATION_JSON).content("{\"title\":\"x\"}"))
        .andExpect(status().isTooManyRequests());
    mvc.perform(get("/api/tasks")).andExpect(status().isOk());
  }

  @Test
  void pathParametersCannotBypassTheLimit() throws Exception {
    // Own client address so this test does not share a window with the others.
    for (int i = 0; i < 2; i++) {
      mvc.perform(createFrom("/api/tasks", "7.7.7.7")).andExpect(status().isCreated());
    }
    long before = repository.count();
    mvc.perform(createFrom("/api/tasks;x=1", "7.7.7.7")).andExpect(status().isTooManyRequests());
    mvc.perform(createFrom("/api/tasks;x=2", "7.7.7.7")).andExpect(status().isTooManyRequests());
    mvc.perform(createFrom("/api/tasks/", "7.7.7.7")).andExpect(status().isTooManyRequests());
    assertThat(repository.count()).isEqualTo(before);
  }

  private static MockHttpServletRequestBuilder createFrom(String path, String remote) {
    return post(path)
        .contentType(MediaType.APPLICATION_JSON)
        .content("{\"title\":\"x\"}")
        .with(r -> {
          r.setRemoteAddr(remote);
          return r;
        });
  }
}
