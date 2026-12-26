package dev.agenticsdlc.taskflow.application;

import dev.agenticsdlc.taskflow.domain.AssigneeName;
import dev.agenticsdlc.taskflow.domain.Tag;
import dev.agenticsdlc.taskflow.domain.TagName;
import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskNotFoundException;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.domain.TaskStatusHistory;
import dev.agenticsdlc.taskflow.persistence.TagRepository;
import dev.agenticsdlc.taskflow.persistence.TaskRepository;
import dev.agenticsdlc.taskflow.persistence.TaskSpecifications;
import dev.agenticsdlc.taskflow.persistence.TaskStatusHistoryRepository;
import java.time.Clock;
import java.time.LocalDate;
import java.util.Collection;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.data.domain.Sort;
import org.springframework.data.jpa.domain.Specification;
import org.springframework.orm.ObjectOptimisticLockingFailureException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/** Use cases for managing tasks. The web layer talks only to this class. */
@Service
@Transactional
public class TaskService {

  private final TaskRepository repository;
  private final TaskStatusHistoryRepository historyRepository;
  private final TagRepository tagRepository;
  private final TagCreator tagCreator;
  private final Clock clock;

  public TaskService(
      TaskRepository repository,
      TaskStatusHistoryRepository historyRepository,
      TagRepository tagRepository,
      TagCreator tagCreator,
      Clock clock) {
    this.repository = repository;
    this.historyRepository = historyRepository;
    this.tagRepository = tagRepository;
    this.tagCreator = tagCreator;
    this.clock = clock;
  }

  private static final int MAX_QUERY_LENGTH = 100;
  private static final int MAX_FILTER_TAGS = 10;

  /** Lists tasks, newest first, optionally filtered by status. */
  @Transactional(readOnly = true)
  public List<Task> list(Optional<TaskStatus> status) {
    return list(status, Optional.empty());
  }

  /** Lists tasks, newest first, optionally filtered by status and by title/description text. */
  @Transactional(readOnly = true)
  public List<Task> list(Optional<TaskStatus> status, Optional<String> query) {
    return list(status, query, List.of());
  }

  /** Lists tasks, newest first; tasks having any of the given tags (ignoring case) match. */
  @Transactional(readOnly = true)
  public List<Task> list(
      Optional<TaskStatus> status, Optional<String> query, Collection<String> tags) {
    return list(status, query, tags, Optional.empty());
  }

  /**
   * Lists tasks, newest first. An empty {@code assignee} means no filter; a blank value means
   * unassigned tasks; otherwise names match ignoring case. Values that cannot be a stored name
   * match nothing.
   */
  @Transactional(readOnly = true)
  public List<Task> list(
      Optional<TaskStatus> status,
      Optional<String> query,
      Collection<String> tags,
      Optional<String> assignee) {
    return list(status, query, tags, assignee, TaskSort.NEWEST);
  }

  /** Lists tasks as above, in the requested order. */
  @Transactional(readOnly = true)
  public List<Task> list(
      Optional<TaskStatus> status,
      Optional<String> query,
      Collection<String> tags,
      Optional<String> assignee,
      TaskSort sort) {
    Set<String> tagKeys = normalizeFilterTags(tags);
    String text = query.map(String::strip).orElse("");
    if (!text.isEmpty() && text.codePointCount(0, text.length()) > MAX_QUERY_LENGTH) {
      throw new IllegalArgumentException(
          "Search text must be at most " + MAX_QUERY_LENGTH + " characters");
    }
    String name = assignee.map(String::strip).orElse(null);
    if (name != null && !name.isEmpty() && !AssigneeName.isValid(name)) {
      return List.of();
    }
    if (sort == TaskSort.DUE_DATE) {
      Sort order =
          Sort.by(
              Sort.Order.asc("dueDate").nullsLast(),
              Sort.Order.desc("createdAt"),
              Sort.Order.asc("id"));
      return repository.findAll(filterSpec(status, text, tagKeys, name), order);
    }
    if (!tagKeys.isEmpty() || name != null) {
      Specification<Task> spec = filterSpec(status, text, tagKeys, name);
      // id breaks ties so tasks created in the same instant keep a stable order.
      return repository.findAll(spec, Sort.by(Sort.Direction.DESC, "createdAt").and(Sort.by("id")));
    }
    if (text.isEmpty()) {
      return status
          .map(repository::findByStatusOrderByCreatedAtDesc)
          .orElseGet(repository::findAllByOrderByCreatedAtDesc);
    }
    String pattern = likePattern(text);
    return status
        .map(s -> repository.searchByStatus(s, pattern))
        .orElseGet(() -> repository.search(pattern));
  }

  /** Combines the active filters with AND; {@code assignee} is stripped and null when absent. */
  private static Specification<Task> filterSpec(
      Optional<TaskStatus> status, String text, Set<String> tagKeys, String assignee) {
    Specification<Task> spec = Specification.unrestricted();
    if (assignee != null) {
      spec =
          assignee.isEmpty()
              ? TaskSpecifications.isUnassigned()
              : TaskSpecifications.hasAssignee(assignee.toLowerCase(Locale.ROOT));
    }
    if (!tagKeys.isEmpty()) {
      spec = spec.and(TaskSpecifications.hasAnyTag(tagKeys));
    }
    if (status.isPresent()) {
      spec = spec.and(TaskSpecifications.hasStatus(status.get()));
    }
    if (!text.isEmpty()) {
      spec = spec.and(TaskSpecifications.matchesText(likePattern(text)));
    }
    return spec;
  }

  private static Set<String> normalizeFilterTags(Collection<String> tags) {
    Set<String> keys = new LinkedHashSet<>();
    if (tags != null) {
      for (String raw : tags) {
        String name = raw == null ? "" : raw.strip();
        if (!name.isEmpty()) {
          keys.add(name.toLowerCase(Locale.ROOT));
        }
      }
    }
    if (keys.size() > MAX_FILTER_TAGS) {
      throw new IllegalArgumentException("Filter by at most " + MAX_FILTER_TAGS + " tags");
    }
    return keys;
  }

  private static String likePattern(String text) {
    return "%" + escapeLike(text.toLowerCase(Locale.ROOT)) + "%";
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
    return create(title, description, dueDate, null);
  }

  public Task create(String title, String description, LocalDate dueDate, List<String> tagNames) {
    return create(title, description, dueDate, tagNames, null);
  }

  public Task create(
      String title, String description, LocalDate dueDate, List<String> tagNames, String assignee) {
    Task newTask = Task.create(title, description, dueDate, assignee, clock);
    // Validate every tag before touching the database so a bad request leaves nothing behind.
    Map<String, String> names = normalizeAll(tagNames);
    newTask.setInitialTags(resolveTags(names));
    Task task = repository.save(newTask);
    historyRepository.save(task.creationEntry());
    return task;
  }

  public Task replaceTags(UUID id, List<String> tagNames) {
    Task task = get(id);
    task.replaceTags(resolveTags(normalizeAll(tagNames)), clock);
    return task;
  }

  /** Normalises names and collapses case-insensitive duplicates; the first spelling wins. */
  private static Map<String, String> normalizeAll(List<String> tagNames) {
    Map<String, String> byKey = new LinkedHashMap<>();
    if (tagNames != null) {
      for (String raw : tagNames) {
        String name = TagName.normalize(raw);
        byKey.putIfAbsent(TagName.key(name), name);
      }
    }
    if (byKey.size() > Task.MAX_TAGS) {
      throw new IllegalArgumentException("a task can have at most " + Task.MAX_TAGS + " tags");
    }
    return byKey;
  }

  private Set<Tag> resolveTags(Map<String, String> namesByKey) {
    Set<Tag> result = new HashSet<>();
    if (namesByKey.isEmpty()) {
      return result;
    }
    Map<String, Tag> existing = lookup(namesByKey);
    boolean raced = false;
    for (Map.Entry<String, String> entry : namesByKey.entrySet()) {
      if (existing.containsKey(entry.getKey())) {
        continue;
      }
      try {
        tagCreator.create(entry.getValue());
      } catch (DataIntegrityViolationException e) {
        // Another request created the same tag first; pick it up on the single retry below.
        raced = true;
      }
    }
    if (raced || existing.size() < namesByKey.size()) {
      existing = lookup(namesByKey);
    }
    for (String key : namesByKey.keySet()) {
      Tag tag = existing.get(key);
      if (tag == null) {
        throw new TagConflictException();
      }
      result.add(tag);
    }
    return result;
  }

  private Map<String, Tag> lookup(Map<String, String> namesByKey) {
    Map<String, Tag> found = new LinkedHashMap<>();
    for (Tag tag : tagRepository.findByNameLowerIn(namesByKey.keySet())) {
      found.put(TagName.key(tag.getName()), tag);
    }
    return found;
  }

  /** Edits title and description if the caller saw the task's current version. */
  public Task edit(UUID id, String title, String description, long expectedVersion) {
    Task task = get(id);
    if (task.getVersion() != expectedVersion) {
      throw new ObjectOptimisticLockingFailureException(Task.class, id);
    }
    task.edit(title, description, clock);
    return task;
  }

  public Task changeAssignee(UUID id, String assignee) {
    Task task = get(id);
    task.changeAssignee(assignee, clock);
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
