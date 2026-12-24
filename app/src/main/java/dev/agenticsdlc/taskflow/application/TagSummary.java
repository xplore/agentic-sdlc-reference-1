package dev.agenticsdlc.taskflow.application;

/** A tag and the number of tasks that use it. */
public record TagSummary(long id, String name, long taskCount, String color) {}
