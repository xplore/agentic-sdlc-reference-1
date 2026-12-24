package dev.agenticsdlc.taskflow.persistence;

import dev.agenticsdlc.taskflow.domain.Tag;
import dev.agenticsdlc.taskflow.domain.TagColor;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

/** Persistence port for {@link Tag}. */
public interface TagRepository extends JpaRepository<Tag, Long> {

  Optional<Tag> findByNameIgnoreCase(String name);

  /** {@code keys} are lower-cased names. */
  @Query("select t from Tag t where lower(t.name) in :keys")
  List<Tag> findByNameLowerIn(@Param("keys") Collection<String> keys);

  /** A tag with the number of tasks using it. */
  interface TagUsage {
    Long getId();

    String getName();

    Long getTaskCount();

    TagColor getColor();
  }

  @Query(
      """
      select t.id as id, t.name as name, t.color as color,
             (select count(k) from Task k where t member of k.tags) as taskCount
      from Tag t order by lower(t.name), t.id
      """)
  List<TagUsage> findAllWithTaskCount();

  @Query(
      """
      select t.id as id, t.name as name, t.color as color,
             (select count(k) from Task k where t member of k.tags) as taskCount
      from Tag t where t.id = :id
      """)
  Optional<TagUsage> findUsageById(@Param("id") long id);

  @Query(
      """
      select t.id as id, t.name as name, t.color as color,
             (select count(k) from Task k where t member of k.tags) as taskCount
      from Tag t where lower(t.name) like :pattern escape '\\'
      order by taskCount desc, lower(t.name), t.id
      """)
  List<TagUsage> searchByPrefix(@Param("pattern") String pattern, Pageable pageable);
}
