package dev.agenticsdlc.taskflow.application;

import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskNotFoundException;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.domain.TaskStatusHistory;
import dev.agenticsdlc.taskflow.persistence.TaskRepository;
import dev.agenticsdlc.taskflow.persistence.TaskStatusHistoryRepository;
import java.time.Clock;
import java.time.LocalDate;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/** Use cases for managing tasks. The web layer talks only to this class. */
@Service
@Transactional
public class TaskService {

  private final TaskRepository repository;
  private final TaskStatusHistoryRepository historyRepository;
  private final Clock clock;

  public TaskService(
      TaskRepository repository, TaskStatusHistoryRepository historyRepository, Clock clock) {
    this.repository = repository;
    this.historyRepository = historyRepository;
    this.clock = clock;
  }

  private static final int MAX_QUERY_LENGTH = 100;

  /** Lists tasks, newest first, optionally filtered by status. */
  @Transactional(readOnly = true)
  public List<Task> list(Optional<TaskStatus> status) {
    return list(status, Optional.empty());
  }

  /** Lists tasks, newest first, optionally filtered by status and by title/description text. */
  @Transactional(readOnly = true)
  public List<Task> list(Optional<TaskStatus> status, Optional<String> query) {
    String text = query.map(String::strip).orElse("");
    if (text.isEmpty()) {
      return status
          .map(repository::findByStatusOrderByCreatedAtDesc)
          .orElseGet(repository::findAllByOrderByCreatedAtDesc);
    }
    if (text.codePointCount(0, text.length()) > MAX_QUERY_LENGTH) {
      throw new IllegalArgumentException(
          "Search text must be at most " + MAX_QUERY_LENGTH + " characters");
    }
    String pattern = "%" + escapeLike(text.toLowerCase(Locale.ROOT)) + "%";
    return status
        .map(s -> repository.searchByStatus(s, pattern))
        .orElseGet(() -> repository.search(pattern));
  }

  private static String escapeLike(String text) {
    return text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_");
  }

  @Transactional(readOnly = true)
  public Task get(UUID id) {
    return repository.findById(id).orElseThrow(() -> new TaskNotFoundException(id));
  }

  public Task create(String title, String description) {
    return create(title, description, null);
  }

  public Task create(String title, String description, LocalDate dueDate) {
    Task task = repository.save(Task.create(title, description, dueDate, clock));
    historyRepository.save(task.creationEntry());
    return task;
  }

  public Task changeDueDate(UUID id, LocalDate dueDate) {
    Task task = get(id);
    task.changeDueDate(dueDate, clock);
    return task;
  }

  /** Overdue is evaluated with the injected clock so the web layer needs none. */
  public boolean isOverdue(Task task) {
    return task.isOverdue(clock);
  }

  public Task changeStatus(UUID id, TaskStatus status) {
    Task task = get(id);
    task.changeStatus(status, clock).ifPresent(historyRepository::save);
    return task;
  }

  /** Status history of a task, oldest first. */
  @Transactional(readOnly = true)
  public List<TaskStatusHistory> history(UUID id) {
    if (!repository.existsById(id)) {
      throw new TaskNotFoundException(id);
    }
    return historyRepository.findByTaskIdOrderByChangedAtAscIdAsc(id);
  }

  public void delete(UUID id) {
    if (!repository.existsById(id)) {
      throw new TaskNotFoundException(id);
    }
    repository.deleteById(id);
  }
}
