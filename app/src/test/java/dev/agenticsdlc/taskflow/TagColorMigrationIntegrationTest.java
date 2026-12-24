package dev.agenticsdlc.taskflow;

import static org.assertj.core.api.Assertions.assertThat;

import dev.agenticsdlc.taskflow.domain.TagColor;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.Statement;
import java.util.List;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;

@Testcontainers
class TagColorMigrationIntegrationTest {

  @Container static PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:16-alpine");

  @Test
  void backfillMatchesJavaDefault() throws Exception {
    List<String> names =
        List.of("backend", "Backend2", "api", "ui", "bug", "urgent", "Ünï", "x", "Frontend", "q&a");
    Flyway.configure()
        .dataSource(postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword())
        .target("5")
        .load()
        .migrate();
    try (Connection c =
            DriverManager.getConnection(
                postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword());
        Statement st = c.createStatement()) {
      for (String name : names) {
        st.execute("INSERT INTO tag (name) VALUES ('" + name + "')");
      }

      Flyway.configure()
          .dataSource(postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword())
          .load()
          .migrate();

      int seen = 0;
      try (ResultSet rs = st.executeQuery("SELECT name, color FROM tag")) {
        while (rs.next()) {
          assertThat(rs.getString("color"))
              .as(rs.getString("name"))
              .isEqualTo(TagColor.defaultFor(rs.getString("name")).key());
          seen++;
        }
      }
      assertThat(seen).isEqualTo(names.size());
    }
  }
}
