package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;

import dev.agenticsdlc.taskflow.application.TagService;
import dev.agenticsdlc.taskflow.application.TagSummary;
import dev.agenticsdlc.taskflow.application.TaskService;
import java.util.List;
import java.util.stream.IntStream;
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
class TagSuggestIntegrationTest {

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

  private void use(String tag, int times) {
    for (int i = 0; i < times; i++) {
      taskService.create("t", null, null, List.of(tag));
    }
  }

  private void seed() {
    // "band" ends up unused: its only task is deleted
    taskService.create("x", null, null, List.of("band"));
    jdbc.update("DELETE FROM task");
    use("Backend", 3);
    use("bar", 5);
    use("Baz", 5);
    use("api", 9);
  }

  private List<String> names(String prefix) {
    return tagService.suggest(prefix).stream().map(TagSummary::name).toList();
  }

  @Test
  void ordersByUsageThenName() {
    seed();
    assertThat(names("ba")).containsExactly("bar", "Baz", "Backend", "band");
  }

  @Test
  void caseInsensitive() {
    seed();
    assertThat(names("BA")).containsExactly("bar", "Baz", "Backend", "band");
    assertThat(names(" ba ")).containsExactly("bar", "Baz", "Backend", "band");
  }

  @Test
  void limitsToTen() {
    IntStream.range(0, 12).forEach(i -> use("t" + i, 1));
    assertThat(names("t")).hasSize(10);
  }

  @Test
  void wildcardsMatchLiterally() {
    use("a_b", 1);
    use("axb", 1);
    use("%off", 1);
    use("100%", 1);
    assertThat(names("a_")).containsExactly("a_b");
    assertThat(names("%")).containsExactly("%off");
  }

  @Test
  void noMatchReturnsEmpty() {
    use("api", 1);
    assertThat(names("zzz")).isEmpty();
    assertThat(names("x".repeat(31))).isEmpty();
  }

  @Test
  void blankPrefixReturnsMostUsed() {
    IntStream.range(0, 12).forEach(i -> use("t" + i, 1));
    use("top", 3);
    List<String> result = names("  ");
    assertThat(result).hasSize(10);
    assertThat(result.get(0)).isEqualTo("top");
  }
}
