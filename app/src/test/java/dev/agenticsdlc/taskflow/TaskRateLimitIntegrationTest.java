package dev.agenticsdlc.taskflow;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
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
}
