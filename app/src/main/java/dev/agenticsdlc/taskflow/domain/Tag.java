package dev.agenticsdlc.taskflow.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Convert;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** A label that can be attached to many tasks. Names are unique ignoring case. */
@Entity
@Table(name = "tag")
public class Tag {

  @Id
  @GeneratedValue(strategy = GenerationType.IDENTITY)
  private Long id;

  @Column(nullable = false, length = TagName.MAX_LENGTH)
  private String name;

  @Convert(converter = TagColorConverter.class)
  @Column(nullable = false, length = 16)
  private TagColor color;

  /** For JPA only. */
  protected Tag() {}

  private Tag(String name) {
    this.name = name;
    this.color = TagColor.defaultFor(name);
  }

  public static Tag create(String name) {
    return new Tag(TagName.normalize(name));
  }

  /** Changes the name; the same tag id stays on every task. */
  public void rename(String newName) {
    this.name = TagName.normalize(newName);
  }

  public void changeColor(TagColor newColor) {
    this.color = newColor;
  }

  public TagColor getColor() {
    return color;
  }

  public Long getId() {
    return id;
  }

  public String getName() {
    return name;
  }
}
