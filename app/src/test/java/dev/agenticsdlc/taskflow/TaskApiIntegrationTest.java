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
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;

/** Full stack: HTTP to real Postgres (Docker), Flyway migrations included. */
@SpringBootTest
@AutoConfigureMockMvc
@TestPropertySource(properties = "taskflow.rate-limit.create-per-minute=1000")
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

  private String createTagged(String title, String status, String... tags) throws Exception {
    String json =
        "{\"title\":\""
            + title
            + "\",\"tags\":["
            + String.join(",", java.util.Arrays.stream(tags).map(t -> "\"" + t + "\"").toList())
            + "]}";
    String body =
        mvc.perform(post("/api/tasks").contentType(MediaType.APPLICATION_JSON).content(json))
            .andExpect(status().isCreated())
            .andReturn()
            .getResponse()
            .getContentAsString();
    String id = JsonPath.read(body, "$.id");
    if (status != null) {
      mvc.perform(
              put("/api/tasks/" + id + "/status")
                  .contentType(MediaType.APPLICATION_JSON)
                  .content("{\"status\":\"" + status + "\"}"))
          .andExpect(status().isOk());
    }
    return id;
  }

  @Test
  void tagFilterMatchesAnyTagWithoutDuplicates() throws Exception {
    createTagged("f1-a", null, "f1a");
    createTagged("f1-b", null, "f1b");
    createTagged("f1-ab", null, "f1a", "f1b");
    createTagged("f1-c", null, "f1c");

    mvc.perform(get("/api/tasks").param("tag", "f1a").param("tag", "f1b"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.length()").value(3))
        .andExpect(jsonPath("$[0].title").value("f1-ab"))
        .andExpect(jsonPath("$[1].title").value("f1-b"))
        .andExpect(jsonPath("$[2].title").value("f1-a"));
  }

  @Test
  void tagFilterIgnoresCase() throws Exception {
    createTagged("f2", null, "Backend2");

    mvc.perform(get("/api/tasks").param("tag", "backend2"))
        .andExpect(jsonPath("$.length()").value(1));
    mvc.perform(get("/api/tasks").param("tag", "BACKEND2"))
        .andExpect(jsonPath("$.length()").value(1));
  }

  @Test
  void unknownTagReturnsEmpty() throws Exception {
    mvc.perform(get("/api/tasks").param("tag", "nobody-has-this"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.length()").value(0));
    mvc.perform(get("/api/tasks").param("tag", "x".repeat(40)))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.length()").value(0));
  }

  @Test
  void filteredTasksKeepAllTags() throws Exception {
    createTagged("f4", null, "f4a", "f4b");

    mvc.perform(get("/api/tasks").param("tag", "f4a"))
        .andExpect(jsonPath("$[0].tags.length()").value(2));
  }

  @Test
  void tagCombinesWithStatusAndSearch() throws Exception {
    createTagged("f5 report", "DONE", "f5");
    createTagged("f5 other", "DONE", "f5");
    createTagged("f5 report todo", null, "f5");
    createTagged("f5 report untagged", "DONE", "zzz5");

    mvc.perform(get("/api/tasks").param("tag", "f5").param("status", "DONE").param("q", "rep"))
        .andExpect(jsonPath("$.length()").value(1))
        .andExpect(jsonPath("$[0].title").value("f5 report"));
  }

  @Test
  void tagWithCommaMatchesLiterally() throws Exception {
    createTagged("f6", null, "f6a,f6b");
    createTagged("f6x", null, "f6a");

    mvc.perform(get("/api/tasks").param("tag", "f6a,f6b"))
        .andExpect(jsonPath("$.length()").value(1))
        .andExpect(jsonPath("$[0].title").value("f6"));
  }

  @Test
  void blankTagValuesAreIgnoredAndTooManyIsRejected() throws Exception {
    mvc.perform(get("/api/tasks").param("tag", " ")).andExpect(status().isOk());
    var req = get("/api/tasks");
    for (int i = 0; i < 11; i++) {
      req = req.param("tag", "t" + i);
    }
    mvc.perform(req)
        .andExpect(status().isBadRequest())
        .andExpect(content().contentTypeCompatibleWith("application/problem+json"));
  }

  private String createTask(String title, String assignee, String status) throws Exception {
    String a = assignee == null ? "null" : "\"" + assignee + "\"";
    String body =
        mvc.perform(
                post("/api/tasks")
                    .contentType(MediaType.APPLICATION_JSON)
                    .content("{\"title\":\"" + title + "\",\"assignee\":" + a + "}"))
            .andExpect(status().isCreated())
            .andReturn()
            .getResponse()
            .getContentAsString();
    String id = JsonPath.read(body, "$.id");
    if (status != null) {
      mvc.perform(
              put("/api/tasks/" + id + "/status")
                  .contentType(MediaType.APPLICATION_JSON)
                  .content("{\"status\":\"" + status + "\"}"))
          .andExpect(status().isOk());
    }
    return id;
  }

  private void putAssignee(String id, String json, int expected) throws Exception {
    mvc.perform(
            put("/api/tasks/" + id + "/assignee")
                .contentType(MediaType.APPLICATION_JSON)
                .content(json))
        .andExpect(status().is(expected));
  }

  @Test
  void assigneeCanBeSetChangedAndCleared() throws Exception {
    String id = createTask("asg-set", null, null);

    putAssignee(id, "{\"assignee\":\"Ben\"}", 200);
    mvc.perform(get("/api/tasks/" + id)).andExpect(jsonPath("$.assignee").value("Ben"));
    putAssignee(id, "{\"assignee\":\"Cy\"}", 200);
    mvc.perform(get("/api/tasks/" + id)).andExpect(jsonPath("$.assignee").value("Cy"));
    putAssignee(id, "{\"assignee\":\"  \"}", 200);
    mvc.perform(get("/api/tasks/" + id)).andExpect(jsonPath("$.assignee").isEmpty());
    putAssignee(id, "{\"assignee\":\"" + "a".repeat(41) + "\"}", 400);
    putAssignee(id, "{\"assignee\":\"a\\u0007b\"}", 400);
  }

  @Test
  void assigneeFilterIgnoresCase() throws Exception {
    String a1 = createTask("flt-ci-1", "Zed-Ci", null);
    String a2 = createTask("flt-ci-2", "zed-ci", null);
    createTask("flt-ci-3", "Other", null);
    createTask("flt-ci-4", null, null);

    mvc.perform(get("/api/tasks").param("assignee", " ZED-CI "))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.length()").value(2))
        .andExpect(jsonPath("$[0].id").value(a2))
        .andExpect(jsonPath("$[1].id").value(a1));
  }

  @Test
  void emptyAssigneeFilterReturnsUnassigned() throws Exception {
    String free = createTask("flt-un", null, null);
    createTask("flt-un-2", "Someone", null);

    mvc.perform(get("/api/tasks").param("assignee", "  "))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[?(@.id == '" + free + "')]").exists())
        .andExpect(jsonPath("$[?(@.assignee != null)]").isEmpty());
  }

  @Test
  void invalidAssigneeFilterReturnsEmpty() throws Exception {
    createTask("flt-inv", "100%", null);

    mvc.perform(get("/api/tasks").param("assignee", "a".repeat(41)))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.length()").value(0));
    mvc.perform(get("/api/tasks").param("assignee", "a\u0007b"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.length()").value(0));
    mvc.perform(get("/api/tasks").param("assignee", "1__%"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.length()").value(0));
    mvc.perform(get("/api/tasks").param("assignee", "100%"))
        .andExpect(jsonPath("$.length()").value(1));
  }

  private String createDated(String title, String assignee, String dueDate) throws Exception {
    String due = dueDate == null ? "null" : "\"" + dueDate + "\"";
    String body =
        mvc.perform(
                post("/api/tasks")
                    .contentType(MediaType.APPLICATION_JSON)
                    .content(
                        "{\"title\":\""
                            + title
                            + "\",\"assignee\":\""
                            + assignee
                            + "\",\"dueDate\":"
                            + due
                            + "}"))
            .andExpect(status().isCreated())
            .andReturn()
            .getResponse()
            .getContentAsString();
    return JsonPath.read(body, "$.id");
  }

  @Test
  void sortByDueDateEarliestFirstUndatedLast() throws Exception {
    String none = createDated("srt-none", "srt-a", null);
    String late = createDated("srt-late", "srt-a", "2027-06-01");
    String early = createDated("srt-early", "srt-a", "2027-01-15");

    mvc.perform(get("/api/tasks").param("assignee", "srt-a").param("sort", "DUE_DATE"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.length()").value(3))
        .andExpect(jsonPath("$[0].id").value(early))
        .andExpect(jsonPath("$[1].id").value(late))
        .andExpect(jsonPath("$[2].id").value(none));
  }

  @Test
  void sortByDueDateTiesAreStable() throws Exception {
    String older = createDated("srt-tie-1", "srt-b", "2027-03-01");
    String newer = createDated("srt-tie-2", "srt-b", "2027-03-01");
    String noneOlder = createDated("srt-tie-3", "srt-b", null);
    String noneNewer = createDated("srt-tie-4", "srt-b", null);

    for (int i = 0; i < 2; i++) {
      mvc.perform(get("/api/tasks").param("assignee", "srt-b").param("sort", "DUE_DATE"))
          .andExpect(jsonPath("$[0].id").value(newer))
          .andExpect(jsonPath("$[1].id").value(older))
          .andExpect(jsonPath("$[2].id").value(noneNewer))
          .andExpect(jsonPath("$[3].id").value(noneOlder));
    }
  }

  @Test
  void sortByDueDateKeepsFilters() throws Exception {
    // Earlier due date is created first, so newest-first would return these two the other way
    // round.
    String early = createDated("srtf-needle-early", "srt-c", "2027-01-15");
    String late = createDated("srtf-needle-late", "srt-c", "2027-02-01");
    createDated("srtf-other", "srt-c", "2027-01-01");
    createDated("srtf-needle-elsewhere", "srt-d", "2027-01-01");
    for (String id : new String[] {early, late}) {
      mvc.perform(
              put("/api/tasks/" + id + "/tags")
                  .contentType(MediaType.APPLICATION_JSON)
                  .content("{\"tags\":[\"srtf-tag\"]}"))
          .andExpect(status().isOk());
    }

    mvc.perform(
            get("/api/tasks")
                .param("assignee", "srt-c")
                .param("q", "needle")
                .param("tag", "srtf-tag")
                .param("status", "TODO")
                .param("sort", "DUE_DATE"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.length()").value(2))
        .andExpect(jsonPath("$[0].id").value(early))
        .andExpect(jsonPath("$[1].id").value(late));
  }

  @Test
  void assigneeCombinesWithStatusTagAndSearch() throws Exception {
    String hit = createTask("mixfix-needle", "Mixer", "DONE");
    createTask("mixfix-needle-todo", "Mixer", null);
    createTask("mixfix-other", "Mixer", "DONE");
    mvc.perform(
        put("/api/tasks/" + hit + "/tags")
            .contentType(MediaType.APPLICATION_JSON)
            .content("{\"tags\":[\"mixfix-a\",\"mixfix-b\"]}"));

    mvc.perform(
            get("/api/tasks")
                .param("assignee", "mixer")
                .param("status", "DONE")
                .param("q", "needle")
                .param("tag", "mixfix-a")
                .param("tag", "mixfix-b"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.length()").value(1))
        .andExpect(jsonPath("$[0].id").value(hit));
  }
}
