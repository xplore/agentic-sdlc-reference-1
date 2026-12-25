package dev.agenticsdlc.taskflow.domain;

/** Validation rules for assignee display names (free text, not an identity). */
public final class AssigneeName {

  public static final int MAX_LENGTH = 40;

  private AssigneeName() {}

  /**
   * Returns the trimmed name, or null when it is null or blank (unassigned). Throws {@link
   * IllegalArgumentException} if the name is invalid.
   */
  public static String normalize(String raw) {
    if (raw == null) {
      return null;
    }
    String name = raw.strip();
    if (name.isEmpty()) {
      return null;
    }
    if (!isValid(name)) {
      throw new IllegalArgumentException(
          "assignee must be at most "
              + MAX_LENGTH
              + " characters and contain no control characters");
    }
    return name;
  }

  /** Whether an already stripped, non-empty name could be a stored assignee. */
  public static boolean isValid(String name) {
    return name.codePointCount(0, name.length()) <= MAX_LENGTH
        && name.codePoints().noneMatch(Character::isISOControl);
  }
}
