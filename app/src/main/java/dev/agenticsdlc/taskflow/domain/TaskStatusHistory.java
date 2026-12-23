package dev.agenticsdlc.taskflow.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import java.time.Instant;
import java.util.Objects;
import java.util.UUID;

/** One immutable record of a task entering a status. {@code fromStatus} is null on creation. */
@Entity
@Table(name = "task_status_history")
public class TaskStatusHistory {

  @Id
  @GeneratedValue(strategy = GenerationType.IDENTITY)
  private Long id;

  @Column(name = "task_id", nullable = false, updatable = false)
  private UUID taskId;

  @Enumerated(EnumType.STRING)
  @Column(name = "from_status", length = 20, updatable = false)
  private TaskStatus fromStatus;

  @Enumerated(EnumType.STRING)
  @Column(name = "to_status", nullable = false, length = 20, updatable = false)
  private TaskStatus toStatus;

  @Column(name = "changed_at", nullable = false, updatable = false)
  private Instant changedAt;

  /** For JPA only. */
  protected TaskStatusHistory() {}

  private TaskStatusHistory(
      UUID taskId, TaskStatus fromStatus, TaskStatus toStatus, Instant changedAt) {
    this.taskId = taskId;
    this.fromStatus = fromStatus;
    this.toStatus = toStatus;
    this.changedAt = changedAt;
  }

  public static TaskStatusHistory created(UUID taskId, TaskStatus status, Instant at) {
    return new TaskStatusHistory(
        Objects.requireNonNull(taskId, "taskId"),
        null,
        Objects.requireNonNull(status, "status"),
        Objects.requireNonNull(at, "at"));
  }

  public static TaskStatusHistory changed(UUID taskId, TaskStatus from, TaskStatus to, Instant at) {
    return new TaskStatusHistory(
        Objects.requireNonNull(taskId, "taskId"),
        Objects.requireNonNull(from, "from"),
        Objects.requireNonNull(to, "to"),
        Objects.requireNonNull(at, "at"));
  }

  public UUID getTaskId() {
    return taskId;
  }

  public TaskStatus getFromStatus() {
    return fromStatus;
  }

  public TaskStatus getToStatus() {
    return toStatus;
  }

  public Instant getChangedAt() {
    return changedAt;
  }
}
