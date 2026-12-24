package dev.agenticsdlc.taskflow.domain;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Locale;

/** The fixed palette a tag can have. Keys are the lower-case enum names, in display order. */
public enum TagColor {
  BLUE,
  GREEN,
  RED,
  PURPLE,
  ORANGE,
  TEAL,
  PINK,
  SLATE;

  public String key() {
    return name().toLowerCase(Locale.ROOT);
  }

  /** Accepts only the exact lower-case key. */
  public static TagColor forName(String key) {
    if (key != null) {
      for (TagColor color : values()) {
        if (color.key().equals(key)) {
          return color;
        }
      }
    }
    throw new IllegalArgumentException("Unknown tag colour; use one of the 8 palette keys.");
  }

  /** SHA-256 is only a stable spreader here, not used for security. */
  public static TagColor defaultFor(String name) {
    try {
      byte[] digest =
          MessageDigest.getInstance("SHA-256")
              .digest(name.toLowerCase(Locale.ROOT).getBytes(StandardCharsets.UTF_8));
      return values()[(digest[0] & 0xFF) % values().length];
    } catch (NoSuchAlgorithmException e) {
      throw new IllegalStateException(e);
    }
  }
}
