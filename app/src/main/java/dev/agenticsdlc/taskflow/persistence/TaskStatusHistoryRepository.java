package dev.agenticsdlc.taskflow.persistence;

import dev.agenticsdlc.taskflow.domain.TaskStatusHistory;
import java.util.List;
import java.util.UUID;
import org.springframework.data.jpa.repository.JpaRepository;

/** Persistence port for {@link TaskStatusHistory}. Rows are removed by ON DELETE CASCADE. */
public interface TaskStatusHistoryRepository extends JpaRepository<TaskStatusHistory, Long> {

  List<TaskStatusHistory> findByTaskIdOrderByChangedAtAscIdAsc(UUID taskId);
}
