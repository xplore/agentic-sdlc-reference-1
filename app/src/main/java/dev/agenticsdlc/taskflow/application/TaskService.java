package dev.agenticsdlc.taskflow.application;

import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskNotFoundException;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.persistence.TaskRepository;
import java.time.Clock;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/** Use cases for managing tasks. The web layer talks only to this class. */
@Service
@Transactional
public class TaskService {

  private final TaskRepository repository;
  private final Clock clock;

  public TaskService(TaskRepository repository, Clock clock) {
    this.repository = repository;
    this.clock = clock;
  }

  /** Lists tasks, newest first, optionally filtered by status. */
  @Transactional(readOnly = true)
  public List<Task> list(Optional<TaskStatus> status) {
    return status
        .map(repository::findByStatusOrderByCreatedAtDesc)
        .orElseGet(repository::findAllByOrderByCreatedAtDesc);
  }

  @Transactional(readOnly = true)
  public Task get(UUID id) {
    return repository.findById(id).orElseThrow(() -> new TaskNotFoundException(id));
  }

  public Task create(String title, String description) {
    return create(title, description, null);
  }

  public Task create(String title, String description, LocalDate dueDate) {
    return repository.save(Task.create(title, description, dueDate, clock));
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
    task.changeStatus(status, clock);
    return task;
  }

  public void delete(UUID id) {
    if (!repository.existsById(id)) {
      throw new TaskNotFoundException(id);
    }
    repository.deleteById(id);
  }
}
