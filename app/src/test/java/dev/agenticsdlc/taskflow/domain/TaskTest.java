package dev.agenticsdlc.taskflow.domain;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import org.junit.jupiter.api.Test;

class TaskTest {

  private final Clock clock = Clock.fixed(Instant.parse("2026-06-15T23:59:00Z"), ZoneOffset.UTC);

  private Task due(String date) {
    return Task.create("t", null, LocalDate.parse(date), clock);
  }

  @Test
  void editChangesTitleAndDescriptionOnly() {
    Clock later = Clock.fixed(Instant.parse("2026-06-16T10:00:00Z"), ZoneOffset.UTC);
    Task task = Task.create("old", "old text", LocalDate.parse("2026-06-20"), "ann", clock);

    task.edit("  new  ", "new text", later);

    assertThat(task.getTitle()).isEqualTo("new");
    assertThat(task.getDescription()).isEqualTo("new text");
    assertThat(task.getUpdatedAt()).isEqualTo(Instant.parse("2026-06-16T10:00:00Z"));
    assertThat(task.getCreatedAt()).isEqualTo(Instant.parse("2026-06-15T23:59:00Z"));
    assertThat(task.getStatus()).isEqualTo(TaskStatus.TODO);
    assertThat(task.getDueDate()).isEqualTo(LocalDate.parse("2026-06-20"));
    assertThat(task.getAssignee()).isEqualTo("ann");
  }

  @Test
  void editRejectsBlankTitleAndChangesNothing() {
    Task task = Task.create("old", "text", clock);

    assertThatThrownBy(() -> task.edit("  ", "x", clock))
        .isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> task.edit(null, "x", clock))
        .isInstanceOf(IllegalArgumentException.class);

    assertThat(task.getTitle()).isEqualTo("old");
    assertThat(task.getDescription()).isEqualTo("text");
  }

  @Test
  void editClearsDescriptionWhenEmpty() {
    Task task = Task.create("t", "text", clock);
    task.edit("t", "", clock);
    assertThat(task.getDescription()).isNull();

    task = Task.create("t", "text", clock);
    task.edit("t", null, clock);
    assertThat(task.getDescription()).isNull();
  }

  @Test
  void overdueWhenPastDueAndTodoOrInProgress() {
    Task todo = due("2026-06-14");
    Task inProgress = due("2026-06-14");
    inProgress.changeStatus(TaskStatus.IN_PROGRESS, clock);

    assertThat(todo.isOverdue(clock)).isTrue();
    assertThat(inProgress.isOverdue(clock)).isTrue();
  }

  @Test
  void notOverdueWhenDoneTodayFutureOrNoDate() {
    Task done = due("2026-06-14");
    done.changeStatus(TaskStatus.DONE, clock);

    assertThat(done.isOverdue(clock)).isFalse();
    assertThat(due("2026-06-15").isOverdue(clock)).isFalse();
    assertThat(due("2026-06-16").isOverdue(clock)).isFalse();
    assertThat(Task.create("t", null, clock).isOverdue(clock)).isFalse();
  }

  @Test
  void acceptsFiveYearsAndRejectsBeyond() {
    assertThat(due("2031-06-15").getDueDate()).isEqualTo(LocalDate.parse("2031-06-15"));
    assertThatThrownBy(() -> due("2031-06-16")).isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void changeDueDateUpdatesTimestampAndAllowsClearing() {
    Task task =
        Task.create("t", null, Clock.fixed(Instant.parse("2026-01-01T00:00:00Z"), ZoneOffset.UTC));
    task.changeDueDate(LocalDate.parse("2026-07-01"), clock);

    assertThat(task.getDueDate()).isEqualTo(LocalDate.parse("2026-07-01"));
    assertThat(task.getUpdatedAt()).isEqualTo(clock.instant());
    task.changeDueDate(null, clock);
    assertThat(task.getDueDate()).isNull();
  }

  @Test
  void replaceTagsRejectsMoreThan10() {
    Task task = Task.create("t", null, clock);
    java.util.Set<Tag> eleven = new java.util.HashSet<>();
    for (int i = 0; i < 11; i++) {
      eleven.add(Tag.create("t" + i));
    }
    assertThatThrownBy(() -> task.replaceTags(eleven, clock))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void replaceTagsAcceptsExactly10() {
    Task task = Task.create("t", null, clock);
    java.util.Set<Tag> ten = new java.util.HashSet<>();
    for (int i = 0; i < 10; i++) {
      ten.add(Tag.create("t" + i));
    }
    task.replaceTags(ten, clock);
    assertThat(task.getTags()).hasSize(10);
  }

  @Test
  void initialTagsDoNotMoveUpdatedAt() {
    Task task = Task.create("t", null, clock);
    task.setInitialTags(java.util.Set.of(Tag.create("x")));
    assertThat(task.getTags()).hasSize(1);
    assertThat(task.getUpdatedAt()).isEqualTo(task.getCreatedAt());
  }

  @Test
  void changeAssigneeUpdatesTimestampOnlyOnChange() {
    Task task = Task.create("t", null, null, "Ana", clock);
    Clock later = Clock.fixed(clock.instant().plusSeconds(60), ZoneOffset.UTC);

    task.changeAssignee("  Ana ", later);
    assertThat(task.getUpdatedAt()).isEqualTo(clock.instant());

    task.changeAssignee("Cy", later);
    assertThat(task.getAssignee()).isEqualTo("Cy");
    assertThat(task.getUpdatedAt()).isEqualTo(later.instant());

    task.changeAssignee("  ", later);
    assertThat(task.getAssignee()).isNull();
  }
}
