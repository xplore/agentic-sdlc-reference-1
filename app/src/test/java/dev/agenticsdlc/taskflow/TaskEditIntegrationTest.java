package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.persistence.TaskRepository;
import dev.agenticsdlc.taskflow.persistence.TaskStatusHistoryRepository;
import java.time.Clock;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.dao.OptimisticLockingFailureException;
import org.springframework.http.MediaType;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.support.TransactionTemplate;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;

/** Edit endpoint against real Postgres: persistence, history and optimistic locking. */
@SpringBootTest
@AutoConfigureMockMvc
@TestPropertySource(properties = "taskflow.rate-limit.create-per-minute=1000")
@Testcontainers
class TaskEditIntegrationTest {

  @Container @ServiceConnection
  static PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:16-alpine");

  @Autowired private MockMvc mvc;
  @Autowired private TaskRepository repository;
  @Autowired private TaskStatusHistoryRepository historyRepository;
  @Autowired private TransactionTemplate tx;

  private String create() throws Exception {
    return mvc.perform(
            post("/api/tasks")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"title\":\"Original\",\"description\":\"first\"}"))
        .andReturn()
        .getResponse()
        .getContentAsString();
  }

  private String edit(String id, String title, long version) throws Exception {
    return mvc.perform(
            put("/api/tasks/" + id)
                .contentType(MediaType.APPLICATION_JSON)
                .content(
                    "{\"title\":\""
                        + title
                        + "\",\"description\":\"d\",\"version\":"
                        + version
                        + "}"))
        .andReturn()
        .getResponse()
        .getContentAsString();
  }

  @Test
  void editPersistsAndAddsNoHistoryRow() throws Exception {
    String id = JsonPath.read(create(), "$.id");
    // Read back from the database: the create response still has nanoseconds Postgres truncates.
    String created =
        mvc.perform(get("/api/tasks/" + id)).andReturn().getResponse().getContentAsString();
    int version = JsonPath.read(created, "$.version");
    long historyBefore =
        historyRepository.findByTaskIdOrderByChangedAtAscIdAsc(UUID.fromString(id)).size();

    mvc.perform(
            put("/api/tasks/" + id)
                .contentType(MediaType.APPLICATION_JSON)
                .content(
                    "{\"title\":\" Edited \",\"description\":\"second\",\"version\":"
                        + version
                        + "}"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.title").value("Edited"))
        .andExpect(jsonPath("$.description").value("second"))
        .andExpect(jsonPath("$.status").value("TODO"))
        .andExpect(jsonPath("$.createdAt").value((Object) JsonPath.read(created, "$.createdAt")))
        .andExpect(jsonPath("$.version").value(version + 1));

    mvc.perform(get("/api/tasks/" + id))
        .andExpect(jsonPath("$.title").value("Edited"))
        .andExpect(jsonPath("$.version").value(version + 1));
    assertThat(historyRepository.findByTaskIdOrderByChangedAtAscIdAsc(UUID.fromString(id)))
        .hasSize((int) historyBefore);
  }

  @Test
  void editWithAlreadyStaleVersionIsRejected() throws Exception {
    String created = create();
    String id = JsonPath.read(created, "$.id");
    int version = JsonPath.read(created, "$.version");
    edit(id, "Winner", version);

    mvc.perform(
            put("/api/tasks/" + id)
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"title\":\"Loser\",\"description\":\"x\",\"version\":" + version + "}"))
        .andExpect(status().isConflict())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));

    mvc.perform(get("/api/tasks/" + id)).andExpect(jsonPath("$.title").value("Winner"));
  }

  @Test
  void twoConcurrentEditsWithSameVersionOneWins() throws Exception {
    UUID id = UUID.fromString(JsonPath.read(create(), "$.id"));
    // Both copies pass any pre-check at the same version; only the JPA @Version can tell them
    // apart.
    Task first = tx.execute(s -> repository.findById(id).orElseThrow());
    Task second = tx.execute(s -> repository.findById(id).orElseThrow());
    first.edit("First", "a", Clock.systemUTC());
    second.edit("Second", "b", Clock.systemUTC());

    tx.executeWithoutResult(s -> repository.saveAndFlush(first));
    assertThatThrownBy(() -> tx.executeWithoutResult(s -> repository.saveAndFlush(second)))
        .isInstanceOf(OptimisticLockingFailureException.class);

    assertThat(repository.findById(id).orElseThrow().getTitle()).isEqualTo("First");
  }

  @Test
  void versionIncreasesAfterOtherChanges() throws Exception {
    String created = create();
    String id = JsonPath.read(created, "$.id");
    int version = JsonPath.read(created, "$.version");

    String[][] changes = {
      {"status", "{\"status\":\"DONE\"}"},
      {"due-date", "{\"dueDate\":\"2030-01-01\"}"},
      {"assignee", "{\"assignee\":\"alice\"}"},
      {"tags", "{\"tags\":[\"backend\"]}"},
    };
    for (String[] change : changes) {
      String response =
          mvc.perform(
                  put("/api/tasks/" + id + "/" + change[0])
                      .contentType(MediaType.APPLICATION_JSON)
                      .content(change[1]))
              .andExpect(status().isOk())
              .andReturn()
              .getResponse()
              .getContentAsString();
      int responseVersion = JsonPath.read(response, "$.version");
      assertThat(responseVersion).as("version after %s", change[0]).isGreaterThan(version);
      version = responseVersion;
      // The write response and a following GET agree on the version.
      mvc.perform(get("/api/tasks/" + id))
          .andExpect(status().isOk())
          .andExpect(jsonPath("$.version").value(responseVersion));
    }
  }
}
