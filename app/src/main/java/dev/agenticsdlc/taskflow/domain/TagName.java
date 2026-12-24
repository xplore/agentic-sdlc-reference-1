package dev.agenticsdlc.taskflow.domain;

import java.util.Locale;
import java.util.Optional;

/** Normalisation and validation rules for tag names. */
public final class TagName {

  public static final int MAX_LENGTH = 30;

  private TagName() {}

  /** Returns the trimmed name, or throws {@link IllegalArgumentException} if it is invalid. */
  public static String normalize(String raw) {
    if (raw == null) {
      throw new IllegalArgumentException("tag name must not be null");
    }
    String name = raw.strip();
    if (name.isEmpty()) {
      throw new IllegalArgumentException("tag name must not be blank");
    }
    if (name.codePointCount(0, name.length()) > MAX_LENGTH) {
      throw new IllegalArgumentException("tag name must be at most " + MAX_LENGTH + " characters");
    }
    if (name.codePoints().anyMatch(Character::isISOControl)) {
      throw new IllegalArgumentException("tag name must not contain control characters");
    }
    return name;
  }

  /** The case-insensitive identity of a (normalised) name. */
  public static String key(String name) {
    return name.toLowerCase(Locale.ROOT);
  }

  /**
   * A SQL LIKE pattern (escape character {@code \}) matching names that start with the prefix,
   * ignoring case. Empty when the trimmed prefix is longer than a tag name can be.
   */
  public static Optional<String> likePattern(String rawPrefix) {
    String prefix = rawPrefix == null ? "" : rawPrefix.strip();
    if (prefix.codePointCount(0, prefix.length()) > MAX_LENGTH) {
      return Optional.empty();
    }
    String escaped =
        prefix
            .toLowerCase(Locale.ROOT)
            .replace("\\", "\\\\")
            .replace("%", "\\%")
            .replace("_", "\\_");
    return Optional.of(escaped + "%");
  }
}
