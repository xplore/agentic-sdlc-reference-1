package dev.agenticsdlc.taskflow.domain;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;

class TagNameTest {

  @Test
  void rejectsBlankTooLongControlAndNull() {
    assertThatThrownBy(() -> TagName.normalize(null)).isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> TagName.normalize("  ")).isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> TagName.normalize("x".repeat(31)))
        .isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> TagName.normalize("a\nb"))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void acceptsBoundary30() {
    assertThat(TagName.normalize(" " + "x".repeat(30) + " ")).hasSize(30);
    // 30 code points that are 60 UTF-16 chars
    String emoji = "😀".repeat(30);
    assertThat(TagName.normalize(emoji)).isEqualTo(emoji);
    assertThatThrownBy(() -> TagName.normalize("😀".repeat(31)))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void likePatternEscapesWildcards() {
    assertThat(TagName.likePattern("  BA ")).contains("ba%");
    assertThat(TagName.likePattern("a_")).contains("a\\_%");
    assertThat(TagName.likePattern("%")).contains("\\%%");
    assertThat(TagName.likePattern("\\")).contains("\\\\%");
    assertThat(TagName.likePattern("")).contains("%");
    assertThat(TagName.likePattern(null)).contains("%");
  }

  @Test
  void likePatternEmptyWhenTooLong() {
    assertThat(TagName.likePattern("x".repeat(31))).isEmpty();
    assertThat(TagName.likePattern("x".repeat(30))).isPresent();
  }
}
