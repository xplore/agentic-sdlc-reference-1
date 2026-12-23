package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.persistence.TaskRepository;
import java.time.Clock;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.dao.OptimisticLockingFailureException;
import org.springframework.transaction.support.TransactionTemplate;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;

/** Real Postgres: a stale second save must fail, deterministically and without threads. */
@SpringBootTest
@Testcontainers
class TaskConcurrencyIntegrationTest {

  @Container @ServiceConnection
  static PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:16-alpine");

  @Autowired private TaskRepository repository;
  @Autowired private TransactionTemplate tx;

  @Test
  void staleSecondSaveRaisesOptimisticLockingFailure() {
    Task created = repository.saveAndFlush(Task.create("Race", null, Clock.systemUTC()));

    // Each load runs in its own transaction, so both copies are detached at the same version.
    Task first = tx.execute(s -> repository.findById(created.getId()).orElseThrow());
    Task second = tx.execute(s -> repository.findById(created.getId()).orElseThrow());
    first.changeStatus(TaskStatus.DONE, Clock.systemUTC());
    second.changeStatus(TaskStatus.IN_PROGRESS, Clock.systemUTC());

    tx.executeWithoutResult(s -> repository.saveAndFlush(first));
    assertThatThrownBy(() -> tx.executeWithoutResult(s -> repository.saveAndFlush(second)))
        .isInstanceOf(OptimisticLockingFailureException.class);

    assertThat(repository.findById(created.getId()).orElseThrow().getStatus())
        .isEqualTo(TaskStatus.DONE);
  }
}
