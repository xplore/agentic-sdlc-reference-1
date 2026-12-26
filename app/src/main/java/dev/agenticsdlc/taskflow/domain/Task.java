package dev.agenticsdlc.taskflow.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.FetchType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.JoinTable;
import jakarta.persistence.ManyToMany;
import jakarta.persistence.Table;
import jakarta.persistence.Version;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.HashSet;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import org.hibernate.annotations.BatchSize;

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
  public static final int MAX_TAGS = 10;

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

  @Column(length = AssigneeName.MAX_LENGTH)
  private String assignee;

  @Column(name = "created_at", nullable = false, updatable = false)
  private Instant createdAt;

  @Column(name = "updated_at", nullable = false)
  private Instant updatedAt;

  // Eager + batch: open-in-view is off and list responses must not trigger N+1 selects.
  @ManyToMany(fetch = FetchType.EAGER)
  @JoinTable(
      name = "task_tag",
      joinColumns = @JoinColumn(name = "task_id"),
      inverseJoinColumns = @JoinColumn(name = "tag_id"))
  @BatchSize(size = 50)
  private Set<Tag> tags = new HashSet<>();

  @Version private long version;

  /** For JPA only. */
  protected Task() {}

  private Task(
      UUID id, String title, String description, LocalDate dueDate, String assignee, Instant now) {
    this.id = id;
    this.title = title;
    this.description = description;
    this.dueDate = dueDate;
    this.assignee = assignee;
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
    return create(title, description, dueDate, null, clock);
  }

  /** Creates a new task with an optional due date and assignee (blank means unassigned). */
  public static Task create(
      String title, String description, LocalDate dueDate, String assignee, Clock clock) {
    return new Task(
        UUID.randomUUID(),
        requireTitle(title),
        description,
        requireDueDateInRange(dueDate, clock),
        AssigneeName.normalize(assignee),
        clock.instant());
  }

  /**
   * Replaces title and description. A null or empty description clears it. The title is validated
   * before any field changes.
   */
  public void edit(String newTitle, String newDescription, Clock clock) {
    String validTitle = requireTitle(newTitle);
    this.title = validTitle;
    this.description = (newDescription == null || newDescription.isEmpty()) ? null : newDescription;
    this.updatedAt = clock.instant();
  }

  /** Sets, changes or (with null or blank) clears the assignee; a no-op if unchanged. */
  public void changeAssignee(String newAssignee, Clock clock) {
    String normalized = AssigneeName.normalize(newAssignee);
    if (Objects.equals(normalized, this.assignee)) {
      return;
    }
    this.assignee = normalized;
    this.updatedAt = clock.instant();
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

  /** Replaces all tags of this task. At most {@link #MAX_TAGS} are allowed. */
  public void replaceTags(Set<Tag> newTags, Clock clock) {
    setTags(newTags);
    this.updatedAt = clock.instant();
  }

  /** Sets the tags of a task being created; unlike replaceTags it leaves updatedAt alone. */
  public void setInitialTags(Set<Tag> initialTags) {
    setTags(initialTags);
  }

  private void setTags(Set<Tag> newTags) {
    if (newTags.size() > MAX_TAGS) {
      throw new IllegalArgumentException("a task can have at most " + MAX_TAGS + " tags");
    }
    this.tags.clear();
    this.tags.addAll(newTags);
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

  public String getAssignee() {
    return assignee;
  }

  public Set<Tag> getTags() {
    return Set.copyOf(tags);
  }

  public Instant getCreatedAt() {
    return createdAt;
  }

  public Instant getUpdatedAt() {
    return updatedAt;
  }

  public long getVersion() {
    return version;
  }
}
