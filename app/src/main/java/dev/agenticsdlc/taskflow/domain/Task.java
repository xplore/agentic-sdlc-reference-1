package dev.agenticsdlc.taskflow.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import jakarta.persistence.Version;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.Objects;
import java.util.Optional;
import java.util.UUID;

/**
 * A unit of work tracked by TaskFlow.
 *
 * <p>State changes go through intention-revealing methods so that invariants (non-blank title,
 * timestamps) live in one place rather than in callers.
 */
@Entity
@Table(name = "task")
public class Task {

  public static final int MAX_TITLE_LENGTH = 200;
  public static final int MAX_DESCRIPTION_LENGTH = 2000;

  @Id private UUID id;

  @Column(nullable = false, length = MAX_TITLE_LENGTH)
  private String title;

  @Column(length = MAX_DESCRIPTION_LENGTH)
  private String description;

  @Enumerated(EnumType.STRING)
  @Column(nullable = false, length = 20)
  private TaskStatus status;

  @Column(name = "due_date")
  private LocalDate dueDate;

  @Column(name = "created_at", nullable = false, updatable = false)
  private Instant createdAt;

  @Column(name = "updated_at", nullable = false)
  private Instant updatedAt;

  @Version private long version;

  /** For JPA only. */
  protected Task() {}

  private Task(UUID id, String title, String description, LocalDate dueDate, Instant now) {
    this.id = id;
    this.title = title;
    this.description = description;
    this.dueDate = dueDate;
    this.status = TaskStatus.TODO;
    this.createdAt = now;
    this.updatedAt = now;
  }

  /**
   * Creates a new task in {@link TaskStatus#TODO}. Input is validated before construction so a
   * constructor never throws on a half-built object.
   */
  public static Task create(String title, String description, Clock clock) {
    return create(title, description, null, clock);
  }

  /** Creates a new task with an optional due date, which may be at most five years ahead. */
  public static Task create(String title, String description, LocalDate dueDate, Clock clock) {
    return new Task(
        UUID.randomUUID(),
        requireTitle(title),
        description,
        requireDueDateInRange(dueDate, clock),
        clock.instant());
  }

  /** Sets, changes or (with null) clears the due date. */
  public void changeDueDate(LocalDate newDueDate, Clock clock) {
    this.dueDate = requireDueDateInRange(newDueDate, clock);
    this.updatedAt = clock.instant();
  }

  /** A task is overdue when its due date is before today (UTC) and it is not done. */
  public boolean isOverdue(Clock clock) {
    return dueDate != null && status != TaskStatus.DONE && dueDate.isBefore(today(clock));
  }

  private static LocalDate today(Clock clock) {
    return LocalDate.ofInstant(clock.instant(), ZoneOffset.UTC);
  }

  private static LocalDate requireDueDateInRange(LocalDate dueDate, Clock clock) {
    if (dueDate != null && dueDate.isAfter(today(clock).plusYears(5))) {
      throw new IllegalArgumentException("dueDate must not be more than 5 years in the future");
    }
    return dueDate;
  }

  /**
   * Moves the task to a new status. Returns the history entry to persist, or empty when the task
   * already has that status.
   */
  public Optional<TaskStatusHistory> changeStatus(TaskStatus newStatus, Clock clock) {
    Objects.requireNonNull(newStatus, "status");
    if (newStatus == this.status) {
      return Optional.empty();
    }
    Instant now = clock.instant();
    TaskStatusHistory entry = TaskStatusHistory.changed(id, this.status, newStatus, now);
    this.status = newStatus;
    this.updatedAt = now;
    return Optional.of(entry);
  }

  /** The history entry that records this task's creation. */
  public TaskStatusHistory creationEntry() {
    return TaskStatusHistory.created(id, status, createdAt);
  }

  private static String requireTitle(String title) {
    if (title == null || title.isBlank()) {
      throw new IllegalArgumentException("title must not be blank");
    }
    return title.strip();
  }

  public UUID getId() {
    return id;
  }

  public String getTitle() {
    return title;
  }

  public String getDescription() {
    return description;
  }

  public TaskStatus getStatus() {
    return status;
  }

  public LocalDate getDueDate() {
    return dueDate;
  }

  public Instant getCreatedAt() {
    return createdAt;
  }

  public Instant getUpdatedAt() {
    return updatedAt;
  }
}
