package dev.agenticsdlc.taskflow.web;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import dev.agenticsdlc.taskflow.application.TaskService;
import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskNotFoundException;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import java.time.Clock;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

@WebMvcTest(TaskController.class)
class TaskControllerTest {

  @Autowired private MockMvc mvc;
  @MockitoBean private TaskService service;

  private final Task task = Task.create("Write spec", null, Clock.systemUTC());

  @Test
  void listsTasks() throws Exception {
    when(service.list(Optional.empty())).thenReturn(List.of(task));

    mvc.perform(get("/api/tasks"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[0].title").value("Write spec"))
        .andExpect(jsonPath("$[0].status").value("TODO"));
  }

  @Test
  void createsTaskAndReturnsLocation() throws Exception {
    when(service.create(eq("Write spec"), any())).thenReturn(task);

    mvc.perform(
            post("/api/tasks")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"title\":\"Write spec\"}"))
        .andExpect(status().isCreated())
        .andExpect(header().string("Location", "/api/tasks/" + task.getId()));
  }

  @Test
  void rejectsBlankTitleWithProblemDetail() throws Exception {
    mvc.perform(
            post("/api/tasks").contentType(MediaType.APPLICATION_JSON).content("{\"title\":\"\"}"))
        .andExpect(status().isBadRequest())
        .andExpect(jsonPath("$.status").value(400));
  }

  @Test
  void rejectsUnknownStatus() throws Exception {
    mvc.perform(
            put("/api/tasks/" + task.getId() + "/status")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"status\":\"ARCHIVED\"}"))
        .andExpect(status().isBadRequest());
  }

  @Test
  void changesStatus() throws Exception {
    when(service.changeStatus(task.getId(), TaskStatus.DONE)).thenReturn(task);

    mvc.perform(
            put("/api/tasks/" + task.getId() + "/status")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"status\":\"DONE\"}"))
        .andExpect(status().isOk());
  }

  @Test
  void returns404ProblemForUnknownTask() throws Exception {
    UUID id = UUID.randomUUID();
    when(service.get(id)).thenThrow(new TaskNotFoundException(id));

    mvc.perform(get("/api/tasks/" + id))
        .andExpect(status().isNotFound())
        .andExpect(jsonPath("$.detail").value("Task " + id + " not found"));
  }

  @Test
  void deletesTask() throws Exception {
    mvc.perform(delete("/api/tasks/" + task.getId())).andExpect(status().isNoContent());
  }

  @Test
  void deleteUnknownTaskReturns404() throws Exception {
    UUID id = UUID.randomUUID();
    doThrow(new TaskNotFoundException(id)).when(service).delete(id);

    mvc.perform(delete("/api/tasks/" + id)).andExpect(status().isNotFound());
  }
}
