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

  private String createTask(String title, String description) throws Exception {
    String desc = description == null ? "null" : "\"" + description.replace("\\", "\\\\") + "\"";
    String body =
        mvc.perform(
                post("/api/tasks")
                    .contentType(MediaType.APPLICATION_JSON)
                    .content(
                        "{\"title\":\""
                            + title.replace("\\", "\\\\")
                            + "\",\"description\":"
                            + desc
                            + "}"))
            .andExpect(status().isCreated())
            .andReturn()
            .getResponse()
            .getContentAsString();
    return JsonPath.read(body, "$.id");
  }

  @Test
  void searchMatchesTitleOrDescriptionCaseInsensitively() throws Exception {
    String older = createTask("Zqx Report", null);
    String newer = createTask("Plain", "the ZQX details");
    createTask("Book flights", null);

    mvc.perform(get("/api/tasks").param("q", "zQx"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.length()").value(2))
        .andExpect(jsonPath("$[0].id").value(newer))
        .andExpect(jsonPath("$[1].id").value(older));
  }

  @Test
  void searchCombinesWithStatusFilter() throws Exception {
    createTask("Combo open", null);
    String done = createTask("Combo done", null);
    mvc.perform(
            put("/api/tasks/" + done + "/status")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"status\":\"DONE\"}"))
        .andExpect(status().isOk());

    mvc.perform(get("/api/tasks").param("q", "combo").param("status", "DONE"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.length()").value(1))
        .andExpect(jsonPath("$[0].id").value(done));
  }

  @Test
  void blankSearchReturnsUnfilteredList() throws Exception {
    String first = createTask("Blank first", null);
    String second = createTask("Blank second", null);

    String unfiltered =
        mvc.perform(get("/api/tasks")).andReturn().getResponse().getContentAsString();
    // param() encodes the single space itself; a "?q=%20" template would be encoded twice
    String blank =
        mvc.perform(get("/api/tasks").param("q", " "))
            .andExpect(status().isOk())
            .andReturn()
            .getResponse()
            .getContentAsString();

    assertThat(blank).isEqualTo(unfiltered).contains(first).contains(second);
  }

  @Test
  void searchTreatsWildcardsLiterally() throws Exception {
    String pct = createTask("Wild 50% off", null);
    String under = createTask("Wild a_b", null);
    String slash = createTask("Wild a\\b", null);
    createTask("Wild 500 axb", null);

    mvc.perform(get("/api/tasks").param("q", "50%"))
        .andExpect(jsonPath("$.length()").value(1))
        .andExpect(jsonPath("$[0].id").value(pct));
    mvc.perform(get("/api/tasks").param("q", "a_b"))
        .andExpect(jsonPath("$.length()").value(1))
        .andExpect(jsonPath("$[0].id").value(under));
    mvc.perform(get("/api/tasks").param("q", "a\\b"))
        .andExpect(jsonPath("$.length()").value(1))
        .andExpect(jsonPath("$[0].id").value(slash));
  }

  @Test
  void overlongSearchIsRejected() throws Exception {
    mvc.perform(get("/api/tasks").param("q", "x".repeat(101))).andExpect(status().isBadRequest());
  }

  @Test
  void searchWith100EmojiReturns200() throws Exception {
    mvc.perform(get("/api/tasks").param("q", "😀".repeat(100))).andExpect(status().isOk());
  }
}
