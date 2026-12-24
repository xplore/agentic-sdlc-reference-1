package dev.agenticsdlc.taskflow.application;

/**
 * Signals a tag conflict: either the create race (two requests, same new tag) or a rename clash.
 */
public class TagConflictException extends RuntimeException {

  public TagConflictException() {
    super("A tag was being created by another request. Try again.");
  }

  public TagConflictException(String message) {
    super(message);
  }
}
