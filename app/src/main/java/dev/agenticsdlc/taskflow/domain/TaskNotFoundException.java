package dev.agenticsdlc.taskflow.domain;

import java.util.UUID;

/** Raised when a task id does not exist. */
public class TaskNotFoundException extends RuntimeException {

  public TaskNotFoundException(UUID id) {
    super("Task " + id + " not found");
  }
}
