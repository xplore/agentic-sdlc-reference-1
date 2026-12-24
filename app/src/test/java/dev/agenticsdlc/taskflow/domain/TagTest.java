package dev.agenticsdlc.taskflow.domain;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

class TagTest {

  @Test
  void createSetsDefaultColour() {
    assertThat(Tag.create("Backend").getColor()).isEqualTo(TagColor.defaultFor("backend"));
  }

  @Test
  void renameKeepsColour() {
    Tag tag = Tag.create("backend");
    tag.changeColor(TagColor.SLATE);
    tag.rename("ui");
    assertThat(tag.getColor()).isEqualTo(TagColor.SLATE);
  }
}
