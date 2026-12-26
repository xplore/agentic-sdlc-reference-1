package dev.agenticsdlc.taskflow.web;

import dev.agenticsdlc.taskflow.domain.Tag;
import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.domain.TaskStatusHistory;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.time.Instant;
import java.time.LocalDate;
import java.util.Comparator;
import java.util.List;
import java.util.UUID;

/** Request and response bodies for the task API. Entities never leave the web layer. */
final class TaskDtos {

  private TaskDtos() {}

  record CreateTaskRequest(
      @NotBlank @Size(max = Task.MAX_TITLE_LENGTH) String title,
      @Size(max = Task.MAX_DESCRIPTION_LENGTH) String description,
      LocalDate dueDate,
      List<String> tags,
      String assignee) {}

  record UpdateTaskRequest(
      @NotBlank @Size(max = Task.MAX_TITLE_LENGTH) String title,
      @Size(max = Task.MAX_DESCRIPTION_LENGTH) String description,
      @NotNull Long version) {}

  record UpdateAssigneeRequest(String assignee) {}

  record UpdateTagsRequest(@NotNull List<String> tags) {}

  record TagResponse(long id, String name, String color) {

    static TagResponse from(Tag tag) {
      return new TagResponse(tag.getId(), tag.getName(), tag.getColor().key());
    }
  }

  record UpdateDueDateRequest(LocalDate dueDate) {}

  record UpdateStatusRequest(@NotNull TaskStatus status) {}

  record TaskResponse(
      UUID id,
      String title,
      String description,
      TaskStatus status,
      LocalDate dueDate,
      String assignee,
      boolean overdue,
      List<TagResponse> tags,
      Instant createdAt,
      Instant updatedAt,
      long version) {

    static TaskResponse from(Task task, boolean overdue) {
      return new TaskResponse(
          task.getId(),
          task.getTitle(),
          task.getDescription(),
          task.getStatus(),
          task.getDueDate(),
          task.getAssignee(),
          overdue,
          task.getTags().stream()
              .sorted(
                  Comparator.comparing((Tag t) -> t.getName().toLowerCase(java.util.Locale.ROOT))
                      .thenComparing(Tag::getName))
              .map(TagResponse::from)
              .toList(),
          task.getCreatedAt(),
          task.getUpdatedAt(),
          task.getVersion());
    }
  }

  record StatusHistoryResponse(TaskStatus fromStatus, TaskStatus toStatus, Instant changedAt) {

    static StatusHistoryResponse from(TaskStatusHistory entry) {
      return new StatusHistoryResponse(
          entry.getFromStatus(), entry.getToStatus(), entry.getChangedAt());
    }
  }
}
