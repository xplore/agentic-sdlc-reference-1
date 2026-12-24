package dev.agenticsdlc.taskflow.web;

import dev.agenticsdlc.taskflow.application.TagSummary;
import jakarta.validation.constraints.NotNull;

/** Request and response bodies for the tag API. */
final class TagDtos {

  private TagDtos() {}

  record TagSummaryResponse(long id, String name, long taskCount, String color) {

    static TagSummaryResponse from(TagSummary usage) {
      return new TagSummaryResponse(usage.id(), usage.name(), usage.taskCount(), usage.color());
    }
  }

  record RenameTagRequest(@NotNull String name) {}

  record ChangeTagColorRequest(@NotNull String color) {}
}
