package dev.agenticsdlc.taskflow.web;

import dev.agenticsdlc.taskflow.application.TagService;
import dev.agenticsdlc.taskflow.web.TagDtos.RenameTagRequest;
import dev.agenticsdlc.taskflow.web.TagDtos.TagSummaryResponse;
import jakarta.validation.Valid;
import java.util.List;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

/** REST API for managing tags. */
@RestController
@RequestMapping("/api/tags")
class TagController {

  private final TagService service;

  TagController(TagService service) {
    this.service = service;
  }

  @GetMapping
  List<TagSummaryResponse> list() {
    return service.list().stream().map(TagSummaryResponse::from).toList();
  }

  @PutMapping("/{id}")
  TagSummaryResponse rename(@PathVariable long id, @Valid @RequestBody RenameTagRequest request) {
    return TagSummaryResponse.from(service.rename(id, request.name()));
  }

  @DeleteMapping("/{id}")
  @ResponseStatus(HttpStatus.NO_CONTENT)
  void delete(@PathVariable long id) {
    service.delete(id);
  }
}
