package dev.agenticsdlc.taskflow.persistence;

import dev.agenticsdlc.taskflow.domain.Tag;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

/** Persistence port for {@link Tag}. */
public interface TagRepository extends JpaRepository<Tag, Long> {

  Optional<Tag> findByNameIgnoreCase(String name);

  /** {@code keys} are lower-cased names. */
  @Query("select t from Tag t where lower(t.name) in :keys")
  List<Tag> findByNameLowerIn(@Param("keys") Collection<String> keys);
}
