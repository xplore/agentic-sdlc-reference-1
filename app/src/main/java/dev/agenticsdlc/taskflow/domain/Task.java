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
import java.util.Objects;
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

  @Column(name = "created_at", nullable = false, updatable = false)
  private Instant createdAt;

  @Column(name = "updated_at", nullable = false)
  private Instant updatedAt;

  @Version private long version;

  /** For JPA only. */
  protected Task() {}

  private Task(UUID id, String title, String description, Instant now) {
    this.id = id;
    this.title = title;
    this.description = description;
    this.status = TaskStatus.TODO;
    this.createdAt = now;
    this.updatedAt = now;
  }

  /**
   * Creates a new task in {@link TaskStatus#TODO}. Input is validated before construction so a
   * constructor never throws on a half-built object.
   */
  public static Task create(String title, String description, Clock clock) {
    return new Task(UUID.randomUUID(), requireTitle(title), description, clock.instant());
  }

  /** Moves the task to a new status. */
  public void changeStatus(TaskStatus newStatus, Clock clock) {
    this.status = Objects.requireNonNull(newStatus, "status");
    this.updatedAt = clock.instant();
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

  public Instant getCreatedAt() {
    return createdAt;
  }

  public Instant getUpdatedAt() {
    return updatedAt;
  }
}
