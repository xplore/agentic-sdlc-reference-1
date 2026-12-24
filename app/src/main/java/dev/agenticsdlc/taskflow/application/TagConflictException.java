package dev.agenticsdlc.taskflow.application;

/** Two requests created the same new tag at once and the loser could not find it on retry. */
public class TagConflictException extends RuntimeException {

  public TagConflictException() {
    super("A tag was being created by another request. Try again.");
  }
}
