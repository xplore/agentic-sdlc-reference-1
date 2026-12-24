package dev.agenticsdlc.taskflow.application;

import dev.agenticsdlc.taskflow.domain.Tag;
import dev.agenticsdlc.taskflow.domain.TagColor;
import dev.agenticsdlc.taskflow.domain.TagName;
import dev.agenticsdlc.taskflow.domain.TagNotFoundException;
import dev.agenticsdlc.taskflow.persistence.TagRepository;
import dev.agenticsdlc.taskflow.persistence.TagRepository.TagUsage;
import java.util.List;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/** Use cases for listing, renaming and deleting tags. Tasks are never loaded or saved here. */
@Service
@Transactional
public class TagService {

  static final int SUGGESTION_LIMIT = 10;

  private final TagRepository tagRepository;

  public TagService(TagRepository tagRepository) {
    this.tagRepository = tagRepository;
  }

  @Transactional(readOnly = true)
  public List<TagSummary> list() {
    return tagRepository.findAllWithTaskCount().stream().map(TagService::toSummary).toList();
  }

  /** Up to {@link #SUGGESTION_LIMIT} tags whose names start with the prefix, most used first. */
  @Transactional(readOnly = true)
  public List<TagSummary> suggest(String prefix) {
    return TagName.likePattern(prefix)
        .map(pattern ->
            tagRepository.searchByPrefix(pattern, PageRequest.of(0, SUGGESTION_LIMIT)).stream()
                .map(TagService::toSummary)
                .toList())
        .orElse(List.of());
  }

  public TagSummary rename(long id, String name) {
    String normalized = TagName.normalize(name);
    Tag tag = tagRepository.findById(id).orElseThrow(() -> new TagNotFoundException(id));
    boolean clash =
        tagRepository
            .findByNameIgnoreCase(normalized)
            .filter(other -> !other.getId().equals(id))
            .isPresent();
    if (clash) {
      throw new TagConflictException("A tag named '" + normalized + "' already exists.");
    }
    tag.rename(normalized);
    try {
      // Flush here so a unique-index violation from a concurrent rename surfaces as a 409,
      // not as a 500 at commit.
      tagRepository.saveAndFlush(tag);
    } catch (DataIntegrityViolationException e) {
      throw new TagConflictException("A tag named '" + normalized + "' already exists.");
    }
    return tagRepository
        .findUsageById(id)
        .map(TagService::toSummary)
        .orElseThrow(() -> new TagNotFoundException(id));
  }

  public TagSummary changeColor(long id, String color) {
    TagColor parsed = TagColor.forName(color);
    Tag tag = tagRepository.findById(id).orElseThrow(() -> new TagNotFoundException(id));
    tag.changeColor(parsed);
    tagRepository.saveAndFlush(tag);
    return tagRepository
        .findUsageById(id)
        .map(TagService::toSummary)
        .orElseThrow(() -> new TagNotFoundException(id));
  }

  private static TagSummary toSummary(TagUsage usage) {
    return new TagSummary(
        usage.getId(), usage.getName(), usage.getTaskCount(), usage.getColor().key());
  }

  public void delete(long id) {
    if (!tagRepository.existsById(id)) {
      throw new TagNotFoundException(id);
    }
    tagRepository.deleteById(id);
    tagRepository.flush();
  }
}
