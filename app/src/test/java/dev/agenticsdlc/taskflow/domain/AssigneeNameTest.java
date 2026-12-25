package dev.agenticsdlc.taskflow.domain;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;

class AssigneeNameTest {

  @Test
  void trimsAndTreatsBlankAsUnassigned() {
    assertThat(AssigneeName.normalize("  Ana  ")).isEqualTo("Ana");
    assertThat(AssigneeName.normalize("   ")).isNull();
    assertThat(AssigneeName.normalize(null)).isNull();
  }

  @Test
  void rejectsOver40CodePointsAndControlChars() {
    assertThatThrownBy(() -> AssigneeName.normalize("a".repeat(41)))
        .isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> AssigneeName.normalize("a\tb"))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void acceptsExactly40CodePoints() {
    String emoji = "😀".repeat(40);
    assertThat(AssigneeName.normalize(emoji)).isEqualTo(emoji);
    assertThat(AssigneeName.normalize("a".repeat(40))).hasSize(40);
  }
}
