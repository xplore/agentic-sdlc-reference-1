package dev.agenticsdlc.taskflow.application;

/** A tag name clashed with another tag, or two requests created the same new tag at once. */
public class TagConflictException extends RuntimeException {

  public TagConflictException() {
    super("A tag was being created by another request. Try again.");
  }

  public TagConflictException(String message) {
    super(message);
  }
}
