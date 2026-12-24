package dev.agenticsdlc.taskflow.domain;

/** Raised when a tag id does not exist. */
public class TagNotFoundException extends RuntimeException {

  public TagNotFoundException(long id) {
    super("Tag " + id + " not found");
  }
}
