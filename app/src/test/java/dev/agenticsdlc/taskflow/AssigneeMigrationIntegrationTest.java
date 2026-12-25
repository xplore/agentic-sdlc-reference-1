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
class AssigneeMigrationIntegrationTest {

  @Container static PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:16-alpine");

  @Test
  void existingTasksBecomeUnassigned() throws Exception {
    Flyway.configure()
        .dataSource(postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword())
        .target("6")
        .load()
        .migrate();
    try (Connection c =
            DriverManager.getConnection(
                postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword());
        Statement st = c.createStatement()) {
      st.execute(
          "INSERT INTO task (id, title, status, created_at, updated_at, version) VALUES "
              + "('11111111-1111-1111-1111-111111111111', 'old', 'TODO',"
              + " '2025-01-01T10:00:00Z', '2025-01-01T10:00:00Z', 0)");

      Flyway.configure()
          .dataSource(postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword())
          .load()
          .migrate();

      try (ResultSet rs = st.executeQuery("SELECT assignee FROM task")) {
        assertThat(rs.next()).isTrue();
        assertThat(rs.getString("assignee")).isNull();
        assertThat(rs.next()).isFalse();
      }
    }
  }
}
