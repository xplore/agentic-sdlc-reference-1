package dev.agenticsdlc.taskflow.web;

import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.domain.TaskStatusHistory;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;

/** Request and response bodies for the task API. Entities never leave the web layer. */
final class TaskDtos {

  private TaskDtos() {}

  record CreateTaskRequest(
      @NotBlank @Size(max = Task.MAX_TITLE_LENGTH) String title,
      @Size(max = Task.MAX_DESCRIPTION_LENGTH) String description,
      LocalDate dueDate) {}

  record UpdateDueDateRequest(LocalDate dueDate) {}

  record UpdateStatusRequest(@NotNull TaskStatus status) {}

  record TaskResponse(
      UUID id,
      String title,
      String description,
      TaskStatus status,
      LocalDate dueDate,
      boolean overdue,
      Instant createdAt,
      Instant updatedAt) {

    static TaskResponse from(Task task, boolean overdue) {
      return new TaskResponse(
          task.getId(),
          task.getTitle(),
          task.getDescription(),
          task.getStatus(),
          task.getDueDate(),
          overdue,
          task.getCreatedAt(),
          task.getUpdatedAt());
    }
  }

  record StatusHistoryResponse(TaskStatus fromStatus, TaskStatus toStatus, Instant changedAt) {

    static StatusHistoryResponse from(TaskStatusHistory entry) {
      return new StatusHistoryResponse(
          entry.getFromStatus(), entry.getToStatus(), entry.getChangedAt());
    }
  }
}
