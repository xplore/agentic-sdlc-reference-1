package dev.agenticsdlc.taskflow.persistence;

import dev.agenticsdlc.taskflow.domain.Tag;
import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import jakarta.persistence.criteria.Root;
import jakarta.persistence.criteria.Subquery;
import java.util.Set;
import org.springframework.data.jpa.domain.Specification;

/** Composable filters for task listing. */
public final class TaskSpecifications {

  private TaskSpecifications() {}

  /** Tasks having at least one of the tags; an {@code exists} subquery so no duplicates appear. */
  public static Specification<Task> hasAnyTag(Set<String> lowerCaseNames) {
    return (root, query, cb) -> {
      Subquery<Long> sub = query.subquery(Long.class);
      Root<Task> inner = sub.from(Task.class);
      var tag = inner.<Task, Tag>join("tags");
      sub.select(cb.literal(1L))
          .where(
              cb.equal(inner.get("id"), root.get("id")),
              cb.lower(tag.get("name")).in(lowerCaseNames));
      return cb.exists(sub);
    };
  }

  /** Case-insensitive equality (not LIKE) on the assignee; the name is already lower-cased. */
  public static Specification<Task> hasAssignee(String lowerCaseName) {
    return (root, query, cb) -> cb.equal(cb.lower(root.<String>get("assignee")), lowerCaseName);
  }

  public static Specification<Task> isUnassigned() {
    return (root, query, cb) -> cb.isNull(root.get("assignee"));
  }

  public static Specification<Task> hasStatus(TaskStatus status) {
    return (root, query, cb) -> cb.equal(root.get("status"), status);
  }

  /** {@code pattern} is a lower-cased LIKE pattern that escapes wildcards with a backslash. */
  public static Specification<Task> matchesText(String pattern) {
    return (root, query, cb) ->
        cb.or(
            cb.like(cb.lower(root.get("title")), pattern, '\\'),
            cb.like(cb.lower(cb.coalesce(root.<String>get("description"), "")), pattern, '\\'));
  }
}
