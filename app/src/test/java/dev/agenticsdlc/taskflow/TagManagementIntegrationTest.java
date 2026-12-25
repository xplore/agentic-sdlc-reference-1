package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import dev.agenticsdlc.taskflow.application.TagConflictException;
import dev.agenticsdlc.taskflow.application.TagService;
import dev.agenticsdlc.taskflow.application.TagSummary;
import dev.agenticsdlc.taskflow.application.TaskService;
import dev.agenticsdlc.taskflow.domain.Tag;
import dev.agenticsdlc.taskflow.domain.Task;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.CyclicBarrier;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.stream.Stream;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Named;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.Arguments;
import org.junit.jupiter.params.provider.MethodSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.jdbc.core.JdbcTemplate;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;

@SpringBootTest
@Testcontainers
class TagManagementIntegrationTest {

  @Container @ServiceConnection
  static PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:16-alpine");

  @Autowired private TagService tagService;
  @Autowired private TaskService taskService;
  @Autowired private JdbcTemplate jdbc;

  @BeforeEach
  void clean() {
    jdbc.update("DELETE FROM task");
    jdbc.update("DELETE FROM tag");
  }

  private long idOf(String name) {
    return tagService.list().stream().filter(t -> t.name().equals(name)).findFirst().get().id();
  }

  private long version(Task task) {
    return jdbc.queryForObject("SELECT version FROM task WHERE id = ?", Long.class, task.getId());
  }

  private List<String> tagNames(Task task) {
    return taskService.get(task.getId()).getTags().stream().map(Tag::getName).sorted().toList();
  }

  @Test
  void listCountsTasksPerTagIncludingUnused() {
    taskService.create("a", null, null, List.of("Backend", "api"));
    taskService.create("b", null, null, List.of("Backend"));
    Task unused = taskService.create("c", null, null, List.of("old"));
    taskService.replaceTags(unused.getId(), List.of());

    assertThat(tagService.list())
        .extracting(TagSummary::name, TagSummary::taskCount)
        .containsExactly(
            org.assertj.core.groups.Tuple.tuple("api", 1L),
            org.assertj.core.groups.Tuple.tuple("Backend", 2L),
            org.assertj.core.groups.Tuple.tuple("old", 0L));
  }

  @Test
  void renameShowsOnAllTasksWithoutTouchingThem() {
    Task a = taskService.create("a", null, null, List.of("Backend"));
    Task b = taskService.create("b", null, null, List.of("backend"));
    long id = idOf("Backend");
    Task beforeA = taskService.get(a.getId());
    long versionBefore = version(a);

    TagSummary renamed = tagService.rename(id, " Server ");

    assertThat(renamed).isEqualTo(new TagSummary(id, "Server", 2, "blue"));
    assertThat(tagNames(a)).containsExactly("Server");
    assertThat(tagNames(b)).containsExactly("Server");
    Task afterA = taskService.get(a.getId());
    assertThat(afterA.getUpdatedAt()).isEqualTo(beforeA.getUpdatedAt());
    assertThat(version(a)).isEqualTo(versionBefore);
  }

  @Test
  void renameConflictLeavesAllTagsAndTasksUnchanged() {
    Task a = taskService.create("a", null, null, List.of("Backend", "api"));
    long apiId = idOf("api");

    assertThatThrownBy(() -> tagService.rename(apiId, "BACKEND"))
        .isInstanceOf(TagConflictException.class);

    assertThat(tagService.list()).extracting(TagSummary::name).containsExactly("api", "Backend");
    assertThat(tagNames(a)).containsExactly("Backend", "api");
  }

  static Stream<Arguments> invalidNames() {
    return Stream.of(
        Arguments.of(Named.of("31 code points", "a".repeat(31))),
        Arguments.of(Named.of("blank", "   ")),
        Arguments.of(Named.of("control character", "bad\u0007name")));
  }

  @ParameterizedTest
  @MethodSource("invalidNames")
  void renameInvalidLeavesNameUnchanged(String invalid) {
    taskService.create("a", null, null, List.of("api"));
    long id = idOf("api");

    assertThatThrownBy(() -> tagService.rename(id, invalid))
        .isInstanceOf(IllegalArgumentException.class);

    assertThat(tagService.list()).extracting(TagSummary::name).containsExactly("api");
  }

  @Test
  void deleteRemovesTagFromTasksButKeepsTasks() {
    Task a = taskService.create("a", null, null, List.of("gone", "kept"));
    Task before = taskService.get(a.getId());
    long versionBefore = version(a);

    tagService.delete(idOf("gone"));

    assertThat(tagService.list()).extracting(TagSummary::name).containsExactly("kept");
    assertThat(tagNames(a)).containsExactly("kept");
    assertThat(version(a)).isEqualTo(versionBefore);
    assertThat(taskService.get(a.getId()).getUpdatedAt()).isEqualTo(before.getUpdatedAt());
  }

  @Test
  void deletedNameCreatesNewTag() {
    taskService.create("a", null, null, List.of("again"));
    long oldId = idOf("again");
    tagService.delete(oldId);

    Task b = taskService.create("b", null, null, List.of("again"));

    assertThat(b.getTags()).extracting(Tag::getId).doesNotContain(oldId);
    assertThat(tagService.list()).hasSize(1);
  }

  @Test
  void concurrentRenamesToSameNameOneConflicts() throws Exception {
    taskService.create("a", null, null, List.of("one", "two"));
    long one = idOf("one");
    long two = idOf("two");
    CyclicBarrier barrier = new CyclicBarrier(2);
    ExecutorService pool = Executors.newFixedThreadPool(2);
    try {
      Future<String> f1 = pool.submit(renameAfter(barrier, one));
      Future<String> f2 = pool.submit(renameAfter(barrier, two));
      assertThat(List.of(f1.get(), f2.get())).containsExactlyInAnyOrder("ok", "conflict");
    } finally {
      pool.shutdownNow();
    }
  }

  private Callable<String> renameAfter(CyclicBarrier barrier, long id) {
    return () -> {
      barrier.await();
      try {
        tagService.rename(id, "same");
        return "ok";
      } catch (TagConflictException e) {
        return "conflict";
      }
    };
  }
}
