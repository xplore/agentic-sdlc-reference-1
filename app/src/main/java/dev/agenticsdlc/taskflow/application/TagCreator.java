package dev.agenticsdlc.taskflow.application;

import dev.agenticsdlc.taskflow.domain.Tag;
import dev.agenticsdlc.taskflow.persistence.TagRepository;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

/**
 * Inserts a tag in its own transaction. A unique-index violation aborts a PostgreSQL transaction,
 * so the caller can only retry its lookup if the failed insert did not share its transaction.
 */
@Component
class TagCreator {

  private final TagRepository tagRepository;

  TagCreator(TagRepository tagRepository) {
    this.tagRepository = tagRepository;
  }

  @Transactional(propagation = Propagation.REQUIRES_NEW)
  void create(String name) {
    tagRepository.saveAndFlush(Tag.create(name));
  }
}
