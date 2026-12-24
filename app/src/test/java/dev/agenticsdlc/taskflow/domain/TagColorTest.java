package dev.agenticsdlc.taskflow.domain;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.Arrays;
import org.junit.jupiter.api.Test;

class TagColorTest {

  @Test
  void hasEightKeysInOrder() {
    assertThat(Arrays.stream(TagColor.values()).map(TagColor::key))
        .containsExactly("blue", "green", "red", "purple", "orange", "teal", "pink", "slate");
  }

  @Test
  void defaultIsStableAndCaseInsensitive() {
    assertThat(TagColor.defaultFor("Backend")).isEqualTo(TagColor.defaultFor("backend"));
    assertThat(TagColor.defaultFor("BACKEND")).isEqualTo(TagColor.defaultFor("backend"));
  }

  @Test
  void defaultMatchesPinnedExamples() {
    assertThat(TagColor.defaultFor("backend")).isEqualTo(TagColor.BLUE);
    assertThat(TagColor.defaultFor("api")).isEqualTo(TagColor.ORANGE);
    assertThat(TagColor.defaultFor("ui")).isEqualTo(TagColor.PURPLE);
    assertThat(TagColor.defaultFor("bug")).isEqualTo(TagColor.ORANGE);
    assertThat(TagColor.defaultFor("Ünï")).isEqualTo(TagColor.GREEN);
  }

  @Test
  void forNameAcceptsOnlyExactLowerCaseKeys() {
    assertThat(TagColor.forName("teal")).isEqualTo(TagColor.TEAL);
    for (String bad : new String[] {"Blue", "#ff0000", "", "chartreuse", null}) {
      assertThatThrownBy(() -> TagColor.forName(bad)).isInstanceOf(IllegalArgumentException.class);
    }
  }
}
