package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import dev.agenticsdlc.taskflow.application.TagService;
import dev.agenticsdlc.taskflow.application.TagSummary;
import dev.agenticsdlc.taskflow.application.TaskService;
import dev.agenticsdlc.taskflow.domain.Task;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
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
class TagColorIntegrationTest {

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

  @Test
  void colourPersists() {
    taskService.create("a", null, null, List.of("api"));
    long id = idOf("api");

    TagSummary changed = tagService.changeColor(id, "teal");
    TagSummary again = tagService.changeColor(id, "teal");

    assertThat(changed.color()).isEqualTo("teal");
    assertThat(again.color()).isEqualTo("teal");
    assertThat(tagService.list()).extracting(TagSummary::color).containsExactly("teal");
    assertThat(jdbc.queryForObject("SELECT color FROM tag WHERE id = ?", String.class, id))
        .isEqualTo("teal");
  }

  @Test
  void renameKeepsChosenColour() {
    taskService.create("a", null, null, List.of("api"));
    long id = idOf("api");
    tagService.changeColor(id, "slate");

    assertThat(tagService.rename(id, "zzz").color()).isEqualTo("slate");
  }

  @Test
  void invalidColourLeavesColourUnchanged() {
    taskService.create("a", null, null, List.of("api"));
    long id = idOf("api");
    String before = tagService.list().get(0).color();

    assertThatThrownBy(() -> tagService.changeColor(id, "chartreuse"))
        .isInstanceOf(IllegalArgumentException.class);

    assertThat(tagService.list().get(0).color()).isEqualTo(before);
  }

  @Test
  void changeColorDoesNotTouchTasks() {
    Task task = taskService.create("a", null, null, List.of("api"));
    long id = idOf("api");
    long versionBefore = version(task);
    var updatedBefore = taskService.get(task.getId()).getUpdatedAt();

    tagService.changeColor(id, "pink");

    assertThat(taskService.get(task.getId()).getUpdatedAt()).isEqualTo(updatedBefore);
    assertThat(version(task)).isEqualTo(versionBefore);
  }

  private long version(Task task) {
    return jdbc.queryForObject("SELECT version FROM task WHERE id = ?", Long.class, task.getId());
  }
}
