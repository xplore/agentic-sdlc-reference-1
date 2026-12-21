package dev.agenticsdlc.taskflow.application;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskNotFoundException;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.persistence.TaskRepository;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class TaskServiceTest {

  private static final Instant NOW = Instant.parse("2026-01-01T10:00:00Z");

  @Mock private TaskRepository repository;
  private TaskService service;
  private final Clock clock = Clock.fixed(NOW, ZoneOffset.UTC);

  @BeforeEach
  void setUp() {
    service = new TaskService(repository, clock);
  }

  @Test
  void createSavesNewTodoTaskWithStrippedTitle() {
    when(repository.save(any(Task.class))).thenAnswer(inv -> inv.getArgument(0));

    Task task = service.create("  Write spec  ", "details");

    assertThat(task.getTitle()).isEqualTo("Write spec");
    assertThat(task.getStatus()).isEqualTo(TaskStatus.TODO);
    assertThat(task.getCreatedAt()).isEqualTo(NOW);
  }

  @Test
  void createRejectsBlankTitle() {
    assertThatThrownBy(() -> service.create("   ", null))
        .isInstanceOf(IllegalArgumentException.class);
    verify(repository, never()).save(any());
  }

  @Test
  void listFiltersByStatusWhenGiven() {
    Task done = Task.create("a", null, clock);
    when(repository.findByStatusOrderByCreatedAtDesc(TaskStatus.DONE)).thenReturn(List.of(done));

    assertThat(service.list(Optional.of(TaskStatus.DONE))).containsExactly(done);
  }

  @Test
  void listReturnsAllWhenNoFilter() {
    when(repository.findAllByOrderByCreatedAtDesc()).thenReturn(List.of());

    assertThat(service.list(Optional.empty())).isEmpty();
  }

  @Test
  void changeStatusUpdatesStatusAndTimestamp() {
    Task task = Task.create("a", null, Clock.fixed(NOW.minusSeconds(60), ZoneOffset.UTC));
    when(repository.findById(task.getId())).thenReturn(Optional.of(task));

    Task updated = service.changeStatus(task.getId(), TaskStatus.DONE);

    assertThat(updated.getStatus()).isEqualTo(TaskStatus.DONE);
    assertThat(updated.getUpdatedAt()).isEqualTo(NOW);
  }

  @Test
  void getThrowsWhenMissing() {
    UUID id = UUID.randomUUID();
    when(repository.findById(id)).thenReturn(Optional.empty());

    assertThatThrownBy(() -> service.get(id)).isInstanceOf(TaskNotFoundException.class);
  }

  @Test
  void deleteThrowsWhenMissing() {
    UUID id = UUID.randomUUID();
    when(repository.existsById(id)).thenReturn(false);

    assertThatThrownBy(() -> service.delete(id)).isInstanceOf(TaskNotFoundException.class);
    verify(repository, never()).deleteById(any());
  }

  @Test
  void deleteRemovesExistingTask() {
    UUID id = UUID.randomUUID();
    when(repository.existsById(id)).thenReturn(true);

    service.delete(id);

    verify(repository).deleteById(id);
  }
}
