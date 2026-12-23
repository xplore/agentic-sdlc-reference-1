package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.Statement;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;

@Testcontainers
class StatusHistoryMigrationIntegrationTest {

  @Container static PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:16-alpine");

  @Test
  void backfillsExistingTasks() throws Exception {
    Flyway.configure()
        .dataSource(postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword())
        .target("2")
        .load()
        .migrate();
    try (Connection c =
            DriverManager.getConnection(
                postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword());
        Statement st = c.createStatement()) {
      st.execute(
          "INSERT INTO task (id, title, status, created_at, updated_at) VALUES "
              + "('11111111-1111-1111-1111-111111111111', 'old', 'DONE',"
              + " '2025-01-01T10:00:00Z', '2025-02-01T10:00:00Z')");

      Flyway.configure()
          .dataSource(postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword())
          .load()
          .migrate();

      try (ResultSet rs =
          st.executeQuery(
              "SELECT from_status, to_status, changed_at = '2025-01-01T10:00:00Z' AS same "
                  + "FROM task_status_history WHERE task_id = '11111111-1111-1111-1111-111111111111'")) {
        assertThat(rs.next()).isTrue();
        assertThat(rs.getString("from_status")).isNull();
        assertThat(rs.getString("to_status")).isEqualTo("DONE");
        assertThat(rs.getBoolean("same")).isTrue();
        assertThat(rs.next()).isFalse();
      }
    }
  }
}
