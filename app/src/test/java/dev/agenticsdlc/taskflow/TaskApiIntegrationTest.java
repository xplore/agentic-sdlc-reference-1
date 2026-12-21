package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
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

/** Full stack: HTTP to real Postgres (Docker), Flyway migrations included. */
@SpringBootTest
@AutoConfigureMockMvc
@Testcontainers
class TaskApiIntegrationTest {

  @Container @ServiceConnection
  static PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:16-alpine");

  @Autowired private MockMvc mvc;

  @Test
  void taskLifecycleAgainstRealDatabase() throws Exception {
    String body =
        mvc.perform(
                post("/api/tasks")
                    .contentType(MediaType.APPLICATION_JSON)
                    .content("{\"title\":\"Integration\",\"description\":\"via Testcontainers\"}"))
            .andExpect(status().isCreated())
            .andReturn()
            .getResponse()
            .getContentAsString();
    String id = JsonPath.read(body, "$.id");

    mvc.perform(
            put("/api/tasks/" + id + "/status")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"status\":\"DONE\"}"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.status").value("DONE"));

    mvc.perform(get("/api/tasks").param("status", "DONE"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[?(@.id == '" + id + "')]").exists());
  }

  @Test
  void dueDateRoundTrips() throws Exception {
    mvc.perform(
            post("/api/tasks")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"title\":\"Due\",\"dueDate\":\"2026-12-31\"}"))
        .andExpect(status().isCreated())
        .andExpect(jsonPath("$.dueDate").value("2026-12-31"));
  }

  @Test
  void dueDatePersistsAfterUpdateAndClear() throws Exception {
    String body =
        mvc.perform(
                post("/api/tasks")
                    .contentType(MediaType.APPLICATION_JSON)
                    .content("{\"title\":\"Due update\"}"))
            .andExpect(status().isCreated())
            .andReturn()
            .getResponse()
            .getContentAsString();
    String id = JsonPath.read(body, "$.id");

    mvc.perform(
            put("/api/tasks/" + id + "/due-date")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"dueDate\":\"2026-07-01\"}"))
        .andExpect(status().isOk());
    mvc.perform(get("/api/tasks/" + id)).andExpect(jsonPath("$.dueDate").value("2026-07-01"));

    mvc.perform(
            put("/api/tasks/" + id + "/due-date")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"dueDate\":null}"))
        .andExpect(status().isOk());
    mvc.perform(get("/api/tasks/" + id))
        .andExpect(jsonPath("$.dueDate").doesNotExist())
        .andExpect(jsonPath("$.overdue").value(false));
  }

  @Test
  void healthEndpointIsUp() throws Exception {
    mvc.perform(get("/actuator/health"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.status").value("UP"));
  }

  @Test
  void servesReactUi() throws Exception {
    String html =
        mvc.perform(get("/index.html"))
            .andExpect(status().isOk())
            .andExpect(content().contentTypeCompatibleWith(MediaType.TEXT_HTML))
            .andReturn()
            .getResponse()
            .getContentAsString();
    assertThat(html).contains("<div id=\"root\">");
  }
}
