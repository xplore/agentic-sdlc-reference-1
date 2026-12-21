package dev.agenticsdlc.taskflow.web;

import dev.agenticsdlc.taskflow.application.TaskService;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.web.TaskDtos.CreateTaskRequest;
import dev.agenticsdlc.taskflow.web.TaskDtos.TaskResponse;
import dev.agenticsdlc.taskflow.web.TaskDtos.UpdateStatusRequest;
import jakarta.validation.Valid;
import java.net.URI;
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

  @GetMapping
  List<TaskResponse> list(@RequestParam Optional<TaskStatus> status) {
    return service.list(status).stream().map(TaskResponse::from).toList();
  }

  @GetMapping("/{id}")
  TaskResponse get(@PathVariable UUID id) {
    return TaskResponse.from(service.get(id));
  }

  @PostMapping
  ResponseEntity<TaskResponse> create(@Valid @RequestBody CreateTaskRequest request) {
    TaskResponse created =
        TaskResponse.from(service.create(request.title(), request.description()));
    return ResponseEntity.created(URI.create("/api/tasks/" + created.id())).body(created);
  }

  @PutMapping("/{id}/status")
  TaskResponse changeStatus(
      @PathVariable UUID id, @Valid @RequestBody UpdateStatusRequest request) {
    return TaskResponse.from(service.changeStatus(id, request.status()));
  }

  @DeleteMapping("/{id}")
  ResponseEntity<Void> delete(@PathVariable UUID id) {
    service.delete(id);
    return ResponseEntity.noContent().build();
  }
}
