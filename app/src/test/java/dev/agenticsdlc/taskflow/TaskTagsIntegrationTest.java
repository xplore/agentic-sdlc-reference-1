package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import dev.agenticsdlc.taskflow.application.TagConflictException;
import dev.agenticsdlc.taskflow.application.TaskService;
import dev.agenticsdlc.taskflow.domain.Tag;
import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.persistence.TagRepository;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.CyclicBarrier;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.jdbc.core.JdbcTemplate;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;

@SpringBootTest
@Testcontainers
class TaskTagsIntegrationTest {

  @Container @ServiceConnection
  static PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:16-alpine");

  @Autowired private TaskService service;
  @Autowired private TagRepository tagRepository;
  @Autowired private JdbcTemplate jdbc;

  private long tagCount(String name) {
    return jdbc.queryForObject(
        "SELECT count(*) FROM tag WHERE lower(name) = lower(?)", Long.class, name);
  }

  @Test
  void createsTagOnFirstUse() {
    assertThat(tagCount("first-use")).isZero();
    Task task = service.create("t", null, null, List.of("first-use"));
    assertThat(tagCount("first-use")).isEqualTo(1);
    assertThat(service.get(task.getId()).getTags()).extracting(Tag::getName).contains("first-use");
  }

  @Test
  void concurrentFirstUseCreatesOneTag() throws Exception {
    CyclicBarrier barrier = new CyclicBarrier(2);
    ExecutorService pool = Executors.newFixedThreadPool(2);
    try {
      List<Future<Task>> futures = new ArrayList<>();
      for (int i = 0; i < 2; i++) {
        Callable<Task> call =
            () -> {
              barrier.await();
              return service.create("t", null, null, List.of("race"));
            };
        futures.add(pool.submit(call));
      }
      List<Task> created = new ArrayList<>();
      for (Future<Task> f : futures) {
        try {
          created.add(f.get());
        } catch (ExecutionException e) {
          assertThat(e.getCause()).isInstanceOf(TagConflictException.class);
        }
      }
      assertThat(created).isNotEmpty();
      assertThat(tagCount("race")).isEqualTo(1);
      for (Task task : created) {
        assertThat(service.get(task.getId()).getTags())
            .extracting(Tag::getName)
            .containsExactly("race");
      }
    } finally {
      pool.shutdownNow();
    }
  }

  @Test
  void caseInsensitiveUniqueness() {
    Task a = service.create("a", null, null, List.of("Backend"));
    Long id = a.getTags().iterator().next().getId();

    Task b = service.create("b", null, null, List.of("backend"));

    Tag reused = b.getTags().iterator().next();
    assertThat(reused.getId()).isEqualTo(id);
    assertThat(reused.getName()).isEqualTo("Backend");
    assertThat(tagCount("BACKEND")).isEqualTo(1);
  }

  @Test
  void removedTagSurvives() {
    Task task = service.create("t", null, null, List.of("survivor"));
    Long id = task.getTags().iterator().next().getId();

    service.replaceTags(task.getId(), List.of());
    assertThat(service.get(task.getId()).getTags()).isEmpty();
    assertThat(tagRepository.findById(id)).isPresent();

    Task again = service.replaceTags(task.getId(), List.of("SURVIVOR"));
    assertThat(again.getTags()).extracting(Tag::getId).containsExactly(id);
  }

  @Test
  void invalidRequestPersistsNothing() {
    long tasksBefore = jdbc.queryForObject("SELECT count(*) FROM task", Long.class);
    assertThatThrownBy(() -> service.create("t", null, null, Arrays.asList("fresh-ok", null)))
        .isInstanceOf(IllegalArgumentException.class);
    assertThat(jdbc.queryForObject("SELECT count(*) FROM task", Long.class)).isEqualTo(tasksBefore);
    assertThat(tagCount("fresh-ok")).isZero();
  }

  @Test
  void deletingTaskKeepsTags() {
    Task task = service.create("t", null, null, List.of("keeper"));
    service.delete(task.getId());
    assertThat(tagCount("keeper")).isEqualTo(1);
    assertThat(
            jdbc.queryForObject(
                "SELECT count(*) FROM task_tag WHERE task_id = ?", Long.class, task.getId()))
        .isZero();
  }

  @Test
  void existingTasksHaveNoTags() throws Exception {
    try (PostgreSQLContainer fresh = new PostgreSQLContainer("postgres:16-alpine")) {
      fresh.start();
      Flyway.configure()
          .dataSource(fresh.getJdbcUrl(), fresh.getUsername(), fresh.getPassword())
          .target("3")
          .load()
          .migrate();
      try (Connection c =
              DriverManager.getConnection(
                  fresh.getJdbcUrl(), fresh.getUsername(), fresh.getPassword());
          Statement st = c.createStatement()) {
        st.execute(
            "INSERT INTO task (id, title, status, created_at, updated_at) VALUES "
                + "('22222222-2222-2222-2222-222222222222', 'old', 'TODO',"
                + " '2025-01-01T10:00:00Z', '2025-01-01T10:00:00Z')");
        Flyway.configure()
            .dataSource(fresh.getJdbcUrl(), fresh.getUsername(), fresh.getPassword())
            .load()
            .migrate();
        try (ResultSet rs = st.executeQuery("SELECT count(*) FROM task_tag")) {
          rs.next();
          assertThat(rs.getLong(1)).isZero();
        }
        try (ResultSet rs = st.executeQuery("SELECT count(*) FROM task")) {
          rs.next();
          assertThat(rs.getLong(1)).isEqualTo(1);
        }
      }
    }
  }
}
