package dev.agenticsdlc.taskflow.persistence;

import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import java.util.List;
import java.util.UUID;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.JpaSpecificationExecutor;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

/** Persistence port for {@link Task}. */
public interface TaskRepository extends JpaRepository<Task, UUID>, JpaSpecificationExecutor<Task> {

  List<Task> findAllByOrderByCreatedAtDesc();

  List<Task> findByStatusOrderByCreatedAtDesc(TaskStatus status);

  /** {@code pattern} is a lower-cased LIKE pattern that escapes wildcards with a backslash. */
  @Query(
      """
      select t from Task t
      where lower(t.title) like :pattern escape '\\'
         or lower(coalesce(t.description, '')) like :pattern escape '\\'
      order by t.createdAt desc
      """)
  List<Task> search(@Param("pattern") String pattern);

  @Query(
      """
      select t from Task t
      where t.status = :status
        and (lower(t.title) like :pattern escape '\\'
          or lower(coalesce(t.description, '')) like :pattern escape '\\')
      order by t.createdAt desc
      """)
  List<Task> searchByStatus(@Param("status") TaskStatus status, @Param("pattern") String pattern);
}
