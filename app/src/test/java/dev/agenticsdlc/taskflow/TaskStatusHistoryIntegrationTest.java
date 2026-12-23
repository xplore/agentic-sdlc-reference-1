package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import dev.agenticsdlc.taskflow.application.TaskService;
import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskNotFoundException;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.domain.TaskStatusHistory;
import dev.agenticsdlc.taskflow.persistence.TaskRepository;
import dev.agenticsdlc.taskflow.persistence.TaskStatusHistoryRepository;
import java.time.Clock;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.orm.ObjectOptimisticLockingFailureException;
import org.springframework.transaction.support.TransactionTemplate;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;

@SpringBootTest
@Testcontainers
class TaskStatusHistoryIntegrationTest {

  @Container @ServiceConnection
  static PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:16-alpine");

  @Autowired private TaskService service;
  @Autowired private TaskStatusHistoryRepository historyRepository;
  @Autowired private TaskRepository taskRepository;
  @Autowired private TransactionTemplate tx;

  @Test
  void ordersOldestFirst() {
    Task task = service.create("History", null);
    service.changeStatus(task.getId(), TaskStatus.IN_PROGRESS);
    service.changeStatus(task.getId(), TaskStatus.DONE);

    List<TaskStatusHistory> history = service.history(task.getId());

    assertThat(history)
        .extracting(TaskStatusHistory::getFromStatus, TaskStatusHistory::getToStatus)
        .containsExactly(
            org.assertj.core.groups.Tuple.tuple(null, TaskStatus.TODO),
            org.assertj.core.groups.Tuple.tuple(TaskStatus.TODO, TaskStatus.IN_PROGRESS),
            org.assertj.core.groups.Tuple.tuple(TaskStatus.IN_PROGRESS, TaskStatus.DONE));
  }

  @Test
  void deletingTaskDeletesHistory() {
    Task task = service.create("Doomed", null);
    service.changeStatus(task.getId(), TaskStatus.DONE);
    assertThat(historyRepository.findByTaskIdOrderByChangedAtAscIdAsc(task.getId()))
        .extracting(TaskStatusHistory::getFromStatus, TaskStatusHistory::getToStatus)
        .containsExactly(
            org.assertj.core.groups.Tuple.tuple(null, TaskStatus.TODO),
            org.assertj.core.groups.Tuple.tuple(TaskStatus.TODO, TaskStatus.DONE));

    service.delete(task.getId());

    assertThat(historyRepository.findByTaskIdOrderByChangedAtAscIdAsc(task.getId())).isEmpty();
  }

  @Test
  void failedChangeLeavesNoEntry() {
    UUID missing = UUID.randomUUID();

    assertThatThrownBy(() -> service.changeStatus(missing, TaskStatus.DONE))
        .isInstanceOf(TaskNotFoundException.class);

    assertThat(historyRepository.findByTaskIdOrderByChangedAtAscIdAsc(missing)).isEmpty();
  }

  @Test
  void staleChangeRollsBackItsHistoryEntry() {
    Task task = service.create("Race", null);
    // Detached copy at the original version, loaded in its own transaction.
    Task stale = tx.execute(s -> taskRepository.findById(task.getId()).orElseThrow());
    service.changeStatus(task.getId(), TaskStatus.IN_PROGRESS); // moves the version on

    // Same steps as TaskService.changeStatus: stage the history entry, then write the task.
    // Hibernate inserts the entry first; the version-checked update then fails and must undo it.
    assertThatThrownBy(() ->
            tx.executeWithoutResult(s -> {
              stale
                  .changeStatus(TaskStatus.DONE, Clock.systemUTC())
                  .ifPresent(historyRepository::save);
              taskRepository.saveAndFlush(stale);
            }))
        .isInstanceOf(ObjectOptimisticLockingFailureException.class);

    assertThat(historyRepository.findByTaskIdOrderByChangedAtAscIdAsc(task.getId()))
        .extracting(TaskStatusHistory::getFromStatus, TaskStatusHistory::getToStatus)
        .containsExactly(
            org.assertj.core.groups.Tuple.tuple(null, TaskStatus.TODO),
            org.assertj.core.groups.Tuple.tuple(TaskStatus.TODO, TaskStatus.IN_PROGRESS));
  }
}
