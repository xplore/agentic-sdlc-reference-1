package dev.agenticsdlc.taskflow.web;

import dev.agenticsdlc.taskflow.application.TagSummary;
import jakarta.validation.constraints.NotNull;

/** Request and response bodies for the tag API. */
final class TagDtos {

  private TagDtos() {}

  record TagSummaryResponse(long id, String name, long taskCount) {

    static TagSummaryResponse from(TagSummary usage) {
      return new TagSummaryResponse(usage.id(), usage.name(), usage.taskCount());
    }
  }

  record RenameTagRequest(@NotNull String name) {}
}
