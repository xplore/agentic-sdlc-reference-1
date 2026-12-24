package dev.agenticsdlc.taskflow.domain;

import jakarta.persistence.AttributeConverter;
import jakarta.persistence.Converter;

/** Stores the lower-case palette key, matching what the migration writes. */
@Converter
public class TagColorConverter implements AttributeConverter<TagColor, String> {

  @Override
  public String convertToDatabaseColumn(TagColor color) {
    return color == null ? null : color.key();
  }

  @Override
  public TagColor convertToEntityAttribute(String key) {
    return key == null ? null : TagColor.forName(key);
  }
}
