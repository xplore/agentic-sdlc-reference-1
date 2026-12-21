package dev.agenticsdlc.taskflow.persistence;

import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import java.util.List;
import java.util.UUID;
import org.springframework.data.jpa.repository.JpaRepository;

/** Persistence port for {@link Task}. */
public interface TaskRepository extends JpaRepository<Task, UUID> {

  List<Task> findAllByOrderByCreatedAtDesc();

  List<Task> findByStatusOrderByCreatedAtDesc(TaskStatus status);
}
