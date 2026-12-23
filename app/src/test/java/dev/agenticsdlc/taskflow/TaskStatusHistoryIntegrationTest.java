package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import dev.agenticsdlc.taskflow.application.TaskService;
import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskNotFoundException;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.domain.TaskStatusHistory;
import dev.agenticsdlc.taskflow.persistence.TaskStatusHistoryRepository;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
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
}
