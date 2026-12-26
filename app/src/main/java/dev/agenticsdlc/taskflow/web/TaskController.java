package dev.agenticsdlc.taskflow.web;

import dev.agenticsdlc.taskflow.application.TaskService;
import dev.agenticsdlc.taskflow.application.TaskSort;
import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.web.TaskDtos.CreateTaskRequest;
import dev.agenticsdlc.taskflow.web.TaskDtos.StatusHistoryResponse;
import dev.agenticsdlc.taskflow.web.TaskDtos.TaskResponse;
import dev.agenticsdlc.taskflow.web.TaskDtos.UpdateAssigneeRequest;
import dev.agenticsdlc.taskflow.web.TaskDtos.UpdateDueDateRequest;
import dev.agenticsdlc.taskflow.web.TaskDtos.UpdateStatusRequest;
import dev.agenticsdlc.taskflow.web.TaskDtos.UpdateTagsRequest;
import dev.agenticsdlc.taskflow.web.TaskDtos.UpdateTaskRequest;
import io.swagger.v3.oas.annotations.Parameter;
import io.swagger.v3.oas.annotations.enums.ParameterIn;
import io.swagger.v3.oas.annotations.media.ArraySchema;
import io.swagger.v3.oas.annotations.media.Schema;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import java.net.URI;
import java.util.Arrays;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/** REST API for tasks. */
@RestController
@RequestMapping("/api/tasks")
class TaskController {

  private final TaskService service;

  TaskController(TaskService service) {
    this.service = service;
  }

  // "tag" is read from the raw request (see below), so springdoc cannot discover it; declare it.
  @Parameter(
      name = "tag",
      in = ParameterIn.QUERY,
      description = "Tag name; repeat for several (any match). Case-insensitive.",
      array = @ArraySchema(schema = @Schema(type = "string")))
  @GetMapping
  List<TaskResponse> list(
      @RequestParam Optional<TaskStatus> status,
      @RequestParam Optional<String> q,
      @Parameter(
              description =
                  "Assignee name, case-insensitive. An empty value (assignee=) means unassigned "
                      + "tasks; omit the parameter for no filter. Invalid names match nothing.")
          @RequestParam
          Optional<String> assignee,
      @Parameter(
              description =
                  "Order: NEWEST (default, newest first) or DUE_DATE (earliest due date first, "
                      + "tasks without one last). Case-sensitive.")
          @RequestParam
          Optional<TaskSort> sort,
      @Parameter(hidden = true) HttpServletRequest request) {
    // Read raw values so a comma inside a tag name is not treated as a separator.
    String[] values = request.getParameterValues("tag");
    List<String> tags = values == null ? List.of() : Arrays.asList(values);
    return service.list(status, q, tags, assignee, sort.orElse(TaskSort.NEWEST)).stream()
        .map(this::toResponse)
        .toList();
  }

  @GetMapping("/{id}")
  TaskResponse get(@PathVariable UUID id) {
    return toResponse(service.get(id));
  }

  @GetMapping("/{id}/history")
  List<StatusHistoryResponse> history(@PathVariable UUID id) {
    return service.history(id).stream().map(StatusHistoryResponse::from).toList();
  }

  @PostMapping
  ResponseEntity<TaskResponse> create(@Valid @RequestBody CreateTaskRequest request) {
    TaskResponse created =
        toResponse(
            service.create(
                request.title(),
                request.description(),
                request.dueDate(),
                request.tags(),
                request.assignee()));
    return ResponseEntity.created(URI.create("/api/tasks/" + created.id())).body(created);
  }

  @PutMapping("/{id}")
  TaskResponse edit(@PathVariable UUID id, @Valid @RequestBody UpdateTaskRequest request) {
    return toResponse(service.edit(id, request.title(), request.description(), request.version()));
  }

  @PutMapping("/{id}/status")
  TaskResponse changeStatus(
      @PathVariable UUID id, @Valid @RequestBody UpdateStatusRequest request) {
    return toResponse(service.changeStatus(id, request.status()));
  }

  @PutMapping("/{id}/due-date")
  TaskResponse changeDueDate(@PathVariable UUID id, @RequestBody UpdateDueDateRequest request) {
    return toResponse(service.changeDueDate(id, request.dueDate()));
  }

  @PutMapping("/{id}/assignee")
  TaskResponse changeAssignee(@PathVariable UUID id, @RequestBody UpdateAssigneeRequest request) {
    return toResponse(service.changeAssignee(id, request.assignee()));
  }

  @PutMapping("/{id}/tags")
  TaskResponse replaceTags(@PathVariable UUID id, @Valid @RequestBody UpdateTagsRequest request) {
    return toResponse(service.replaceTags(id, request.tags()));
  }

  private TaskResponse toResponse(Task task) {
    return TaskResponse.from(task, service.isOverdue(task));
  }

  @DeleteMapping("/{id}")
  ResponseEntity<Void> delete(@PathVariable UUID id) {
    service.delete(id);
    return ResponseEntity.noContent().build();
  }
}
