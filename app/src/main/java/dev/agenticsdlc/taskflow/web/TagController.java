package dev.agenticsdlc.taskflow.web;

import dev.agenticsdlc.taskflow.application.TagService;
import dev.agenticsdlc.taskflow.web.TagDtos.ChangeTagColorRequest;
import dev.agenticsdlc.taskflow.web.TagDtos.RenameTagRequest;
import dev.agenticsdlc.taskflow.web.TagDtos.TagSummaryResponse;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import jakarta.validation.Valid;
import java.util.List;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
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

  @Operation(
      summary = "List all tags with the number of tasks using each",
      description =
          "With `prefix`, returns at most 10 tags starting with it (ignoring case), most used first.")
  @ApiResponse(responseCode = "200", description = "Matching tags, possibly empty")
  @GetMapping
  List<TagSummaryResponse> list(@RequestParam(required = false) String prefix) {
    var tags = prefix == null ? service.list() : service.suggest(prefix);
    return tags.stream().map(TagSummaryResponse::from).toList();
  }

  @Operation(summary = "Rename a tag; the new name shows on every task that has it")
  @ApiResponse(responseCode = "200", description = "Tag renamed")
  @ApiResponse(responseCode = "400", description = "Name is missing, blank, too long or invalid")
  @ApiResponse(responseCode = "404", description = "No tag with this id")
  @ApiResponse(responseCode = "409", description = "Another tag already has this name")
  @PutMapping("/{id}")
  TagSummaryResponse rename(@PathVariable long id, @Valid @RequestBody RenameTagRequest request) {
    return TagSummaryResponse.from(service.rename(id, request.name()));
  }

  @Operation(summary = "Change a tag's colour to one of the 8 palette keys")
  @ApiResponse(responseCode = "200", description = "Colour changed")
  @ApiResponse(responseCode = "400", description = "Colour is missing or not a palette key")
  @ApiResponse(responseCode = "404", description = "No tag with this id")
  @PutMapping("/{id}/color")
  TagSummaryResponse changeColor(
      @PathVariable long id, @Valid @RequestBody ChangeTagColorRequest request) {
    return TagSummaryResponse.from(service.changeColor(id, request.color()));
  }

  @Operation(summary = "Delete a tag and remove it from all tasks; the tasks are kept")
  @ApiResponse(responseCode = "204", description = "Tag deleted")
  @ApiResponse(responseCode = "404", description = "No tag with this id")
  @DeleteMapping("/{id}")
  @ResponseStatus(HttpStatus.NO_CONTENT)
  void delete(@PathVariable long id) {
    service.delete(id);
  }
}
