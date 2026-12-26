package dev.agenticsdlc.taskflow.web;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import dev.agenticsdlc.taskflow.application.TaskService;
import dev.agenticsdlc.taskflow.application.TaskSort;
import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskNotFoundException;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.domain.TaskStatusHistory;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.http.MediaType;
import org.springframework.orm.ObjectOptimisticLockingFailureException;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

@WebMvcTest(TaskController.class)
class TaskControllerTest {

  @Autowired private MockMvc mvc;
  @MockitoBean private TaskService service;

  private final Task task = Task.create("Write spec", null, Clock.systemUTC());

  private static final String CONFLICT_DETAIL =
      "The task was modified by someone else. Reload it and try again.";

  private org.springframework.test.web.servlet.ResultActions putEdit(UUID id, String json)
      throws Exception {
    return mvc.perform(
        put("/api/tasks/" + id).contentType(MediaType.APPLICATION_JSON).content(json));
  }

  @Test
  void editReturnsUpdatedTask() throws Exception {
    when(service.edit(task.getId(), "New", "Text", 0L)).thenReturn(task);

    putEdit(task.getId(), "{\"title\":\"New\",\"description\":\"Text\",\"version\":0}")
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.id").value(task.getId().toString()))
        .andExpect(jsonPath("$.version").value(0));
  }

  @Test
  void responseIncludesVersion() throws Exception {
    when(service.get(task.getId())).thenReturn(task);

    mvc.perform(get("/api/tasks/" + task.getId()))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.version").value(0));
  }

  @Test
  void editWithoutVersionReturns400() throws Exception {
    putEdit(task.getId(), "{\"title\":\"New\",\"description\":\"Text\"}")
        .andExpect(status().isBadRequest())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void editWithBlankTitleReturns400() throws Exception {
    putEdit(task.getId(), "{\"title\":\"  \",\"version\":0}")
        .andExpect(status().isBadRequest())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void editWithMissingTitleReturns400() throws Exception {
    putEdit(task.getId(), "{\"version\":0}")
        .andExpect(status().isBadRequest())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void editWithTooLongTitleOrDescriptionReturns400() throws Exception {
    String longTitle = "a".repeat(Task.MAX_TITLE_LENGTH + 1);
    String longDescription = "a".repeat(Task.MAX_DESCRIPTION_LENGTH + 1);
    putEdit(task.getId(), "{\"title\":\"" + longTitle + "\",\"version\":0}")
        .andExpect(status().isBadRequest());
    putEdit(
            task.getId(),
            "{\"title\":\"t\",\"description\":\"" + longDescription + "\",\"version\":0}")
        .andExpect(status().isBadRequest());
  }

  @Test
  void editConflictReturns409ProblemDetail() throws Exception {
    when(service.edit(task.getId(), "New", "Text", 5L))
        .thenThrow(new ObjectOptimisticLockingFailureException(Task.class, task.getId()));

    putEdit(task.getId(), "{\"title\":\"New\",\"description\":\"Text\",\"version\":5}")
        .andExpect(status().isConflict())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON))
        .andExpect(jsonPath("$.detail").value(CONFLICT_DETAIL));
  }

  @Test
  void editUnknownTaskReturns404() throws Exception {
    UUID id = UUID.randomUUID();
    when(service.edit(id, "New", null, 0L)).thenThrow(new TaskNotFoundException(id));

    putEdit(id, "{\"title\":\"New\",\"version\":0}")
        .andExpect(status().isNotFound())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void editWithMissingNullOrEmptyDescriptionClearsIt() throws Exception {
    for (String body :
        List.of(
            "{\"title\":\"New\",\"version\":0}",
            "{\"title\":\"New\",\"description\":null,\"version\":0}",
            "{\"title\":\"New\",\"description\":\"\",\"version\":0}")) {
      when(service.edit(eq(task.getId()), eq("New"), any(), eq(0L))).thenReturn(task);
      putEdit(task.getId(), body).andExpect(status().isOk());
    }
  }

  @Test
  void listWithoutSortUsesNewest() throws Exception {
    when(service.list(
            Optional.empty(), Optional.empty(), List.of(), Optional.empty(), TaskSort.NEWEST))
        .thenReturn(List.of(task));

    mvc.perform(get("/api/tasks")).andExpect(status().isOk());
    mvc.perform(get("/api/tasks").param("sort", "NEWEST"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[0].title").value("Write spec"));
  }

  @Test
  void listPassesDueDateSort() throws Exception {
    when(service.list(
            Optional.empty(), Optional.empty(), List.of(), Optional.empty(), TaskSort.DUE_DATE))
        .thenReturn(List.of(task));

    mvc.perform(get("/api/tasks").param("sort", "DUE_DATE"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[0].title").value("Write spec"));
  }

  @Test
  void unknownSortReturns400ProblemDetail() throws Exception {
    for (String value : List.of("foo", "due_date")) {
      mvc.perform(get("/api/tasks").param("sort", value))
          .andExpect(status().isBadRequest())
          .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
    }
  }

  @Test
  void emptySortUsesDefaultOrder() throws Exception {
    when(service.list(
            Optional.empty(), Optional.empty(), List.of(), Optional.empty(), TaskSort.NEWEST))
        .thenReturn(List.of(task));

    mvc.perform(get("/api/tasks").param("sort", "")).andExpect(status().isOk());
  }

  @Test
  void listsTasks() throws Exception {
    when(service.list(
            Optional.empty(), Optional.empty(), List.of(), Optional.empty(), TaskSort.NEWEST))
        .thenReturn(List.of(task));

    mvc.perform(get("/api/tasks"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[0].title").value("Write spec"))
        .andExpect(jsonPath("$[0].status").value("TODO"));
  }

  @Test
  void listPassesQueryAndStatusToService() throws Exception {
    when(service.list(
            Optional.of(TaskStatus.DONE),
            Optional.of("rep"),
            List.of(),
            Optional.empty(),
            TaskSort.NEWEST))
        .thenReturn(List.of(task));

    mvc.perform(get("/api/tasks").param("q", "rep").param("status", "DONE"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[0].title").value("Write spec"));
  }

  @Test
  void overlongSearchReturns400() throws Exception {
    when(service.list(
            Optional.empty(),
            Optional.of("x".repeat(101)),
            List.of(),
            Optional.empty(),
            TaskSort.NEWEST))
        .thenThrow(new IllegalArgumentException("too long"));

    mvc.perform(get("/api/tasks").param("q", "x".repeat(101)))
        .andExpect(status().isBadRequest())
        .andExpect(jsonPath("$.status").value(400));
  }

  @Test
  void overlongEmojiSearchReturns400() throws Exception {
    String query = "😀".repeat(101);
    when(service.list(
            Optional.empty(), Optional.of(query), List.of(), Optional.empty(), TaskSort.NEWEST))
        .thenThrow(new IllegalArgumentException("too long"));

    mvc.perform(get("/api/tasks").param("q", query))
        .andExpect(status().isBadRequest())
        .andExpect(jsonPath("$.status").value(400));
  }

  @Test
  void createsTaskAndReturnsLocation() throws Exception {
    when(service.create(eq("Write spec"), any(), any(), any(), any())).thenReturn(task);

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

  private static final Clock FIXED =
      Clock.fixed(Instant.parse("2026-06-15T10:00:00Z"), ZoneOffset.UTC);

  private Task dueTask(String date) {
    return Task.create("Due", null, LocalDate.parse(date), FIXED);
  }

  @Test
  void createWithDueDateReturnsIt() throws Exception {
    Task due = dueTask("2026-12-31");
    when(service.create(eq("Due"), any(), eq(LocalDate.parse("2026-12-31")), any(), any()))
        .thenReturn(due);

    mvc.perform(
            post("/api/tasks")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"title\":\"Due\",\"dueDate\":\"2026-12-31\"}"))
        .andExpect(status().isCreated())
        .andExpect(jsonPath("$.dueDate").value("2026-12-31"));
  }

  @Test
  void createWithoutDueDateHasNullAndNotOverdue() throws Exception {
    when(service.create(eq("Write spec"), any(), any(), any(), any())).thenReturn(task);

    mvc.perform(
            post("/api/tasks")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"title\":\"Write spec\"}"))
        .andExpect(status().isCreated())
        .andExpect(jsonPath("$.dueDate").doesNotExist())
        .andExpect(jsonPath("$.overdue").value(false));
  }

  @Test
  void setChangeAndClearDueDate() throws Exception {
    Task due = dueTask("2026-07-01");
    when(service.changeDueDate(eq(due.getId()), eq(LocalDate.parse("2026-07-01")))).thenReturn(due);
    when(service.changeDueDate(eq(task.getId()), eq(null))).thenReturn(task);
    when(service.isOverdue(due)).thenReturn(true);

    mvc.perform(
            put("/api/tasks/" + due.getId() + "/due-date")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"dueDate\":\"2026-07-01\"}"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.dueDate").value("2026-07-01"))
        .andExpect(jsonPath("$.overdue").value(true));

    mvc.perform(
            put("/api/tasks/" + task.getId() + "/due-date")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"dueDate\":null}"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.dueDate").doesNotExist());
  }

  @Test
  void tooFarDueDateReturns400() throws Exception {
    when(service.create(any(), any(), any(), any(), any()))
        .thenThrow(new IllegalArgumentException("dueDate too far"));
    when(service.changeDueDate(any(), any()))
        .thenThrow(new IllegalArgumentException("dueDate too far"));

    mvc.perform(
            post("/api/tasks")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"title\":\"x\",\"dueDate\":\"2031-06-16\"}"))
        .andExpect(status().isBadRequest())
        .andExpect(jsonPath("$.status").value(400));
    mvc.perform(
            put("/api/tasks/" + task.getId() + "/due-date")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"dueDate\":\"2031-06-16\"}"))
        .andExpect(status().isBadRequest());
  }

  @Test
  void malformedDueDateReturns400() throws Exception {
    mvc.perform(
            post("/api/tasks")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"title\":\"x\",\"dueDate\":\"tomorrow\"}"))
        .andExpect(status().isBadRequest())
        .andExpect(jsonPath("$.status").value(400));
    mvc.perform(
            put("/api/tasks/" + task.getId() + "/due-date")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"dueDate\":\"tomorrow\"}"))
        .andExpect(status().isBadRequest());
  }

  @Test
  void dueDateUnknownTaskReturns404() throws Exception {
    UUID id = UUID.randomUUID();
    when(service.changeDueDate(eq(id), any())).thenThrow(new TaskNotFoundException(id));

    mvc.perform(
            put("/api/tasks/" + id + "/due-date")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"dueDate\":\"2026-07-01\"}"))
        .andExpect(status().isNotFound())
        .andExpect(jsonPath("$.status").value(404));
  }

  private ObjectOptimisticLockingFailureException lockFailure() {
    return new ObjectOptimisticLockingFailureException(Task.class.getName(), task.getId());
  }

  @Test
  void changeStatusReturns409ProblemDetailOnOptimisticLockFailure() throws Exception {
    when(service.changeStatus(any(), any())).thenThrow(lockFailure());

    mvc.perform(
            put("/api/tasks/" + task.getId() + "/status")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"status\":\"DONE\"}"))
        .andExpect(status().isConflict())
        .andExpect(header().string("Content-Type", "application/problem+json"))
        .andExpect(jsonPath("$.status").value(409))
        .andExpect(jsonPath("$.title").value("Conflict"))
        .andExpect(
            jsonPath("$.detail")
                .value("The task was modified by someone else. Reload it and try again."))
        .andExpect(
            jsonPath("$.detail")
                .value(org.hamcrest.Matchers.not(org.hamcrest.Matchers.containsString("Task"))));
  }

  @Test
  void otherWritesReturn409OnOptimisticLockFailure() throws Exception {
    when(service.changeDueDate(any(), any())).thenThrow(lockFailure());
    doThrow(lockFailure()).when(service).delete(task.getId());

    mvc.perform(
            put("/api/tasks/" + task.getId() + "/due-date")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"dueDate\":\"2026-07-01\"}"))
        .andExpect(status().isConflict())
        .andExpect(jsonPath("$.status").value(409));
    mvc.perform(delete("/api/tasks/" + task.getId()))
        .andExpect(status().isConflict())
        .andExpect(jsonPath("$.status").value(409));
  }

  @Test
  void historyReturnsEntriesOldestFirst() throws Exception {
    UUID id = UUID.randomUUID();
    Instant t = Instant.parse("2026-01-01T10:00:00Z");
    when(service.history(id))
        .thenReturn(
            List.of(
                TaskStatusHistory.created(id, TaskStatus.TODO, t),
                TaskStatusHistory.changed(id, TaskStatus.TODO, TaskStatus.DONE, t.plusSeconds(5))));

    mvc.perform(get("/api/tasks/" + id + "/history"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[0].fromStatus").doesNotExist())
        .andExpect(jsonPath("$[0].toStatus").value("TODO"))
        .andExpect(jsonPath("$[1].fromStatus").value("TODO"))
        .andExpect(jsonPath("$[1].toStatus").value("DONE"))
        .andExpect(jsonPath("$[1].changedAt").value("2026-01-01T10:00:05Z"));
  }

  @Test
  void historyUnknownTaskReturns404() throws Exception {
    UUID id = UUID.randomUUID();
    when(service.history(id)).thenThrow(new TaskNotFoundException(id));

    mvc.perform(get("/api/tasks/" + id + "/history"))
        .andExpect(status().isNotFound())
        .andExpect(header().string("Content-Type", "application/problem+json"));
  }

  private Task taggedTask(String... names) {
    Task t = Task.create("Tagged", null, Clock.systemUTC());
    java.util.Set<dev.agenticsdlc.taskflow.domain.Tag> tags = new java.util.HashSet<>();
    long id = 1;
    for (String n : names) {
      dev.agenticsdlc.taskflow.domain.Tag tag = dev.agenticsdlc.taskflow.domain.Tag.create(n);
      org.springframework.test.util.ReflectionTestUtils.setField(tag, "id", id++);
      tags.add(tag);
    }
    t.replaceTags(tags, Clock.systemUTC());
    return t;
  }

  @Test
  void createWithTagsReturnsTags() throws Exception {
    when(service.create(eq("Tagged"), any(), any(), eq(List.of("urgent", "Backend")), any()))
        .thenReturn(taggedTask("urgent", "Backend"));

    mvc.perform(
            post("/api/tasks")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"title\":\"Tagged\",\"tags\":[\"urgent\",\"Backend\"]}"))
        .andExpect(status().isCreated())
        .andExpect(jsonPath("$.tags.length()").value(2))
        .andExpect(jsonPath("$.tags[0].name").value("Backend"))
        .andExpect(jsonPath("$.tags[1].name").value("urgent"))
        .andExpect(jsonPath("$.tags[0].id").isNumber())
        .andExpect(jsonPath("$.tags[0].color").value("blue"))
        .andExpect(jsonPath("$.tags[1].color").value("green"));
  }

  @Test
  void createWithoutTagsReturnsEmptyList() throws Exception {
    when(service.create(eq("Plain"), any(), any(), any(), any())).thenReturn(task);

    mvc.perform(
            post("/api/tasks")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"title\":\"Plain\"}"))
        .andExpect(status().isCreated())
        .andExpect(jsonPath("$.tags").isEmpty());
  }

  @Test
  void responsesIncludeTags() throws Exception {
    when(service.list(
            Optional.empty(), Optional.empty(), List.of(), Optional.empty(), TaskSort.NEWEST))
        .thenReturn(List.of(task));
    when(service.get(task.getId())).thenReturn(task);

    mvc.perform(get("/api/tasks")).andExpect(jsonPath("$[0].tags").isEmpty());
    mvc.perform(get("/api/tasks/" + task.getId())).andExpect(jsonPath("$.tags").isEmpty());
  }

  @Test
  void replaceTagsReturnsNewSet() throws Exception {
    when(service.replaceTags(eq(task.getId()), eq(List.of("a")))).thenReturn(taggedTask("a"));

    mvc.perform(
            put("/api/tasks/" + task.getId() + "/tags")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"tags\":[\"a\"]}"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.tags[0].name").value("a"));
  }

  @Test
  void replaceTagsRaceOnNewTagReturns409ProblemDetail() throws Exception {
    UUID id = UUID.randomUUID();
    when(service.replaceTags(eq(id), any()))
        .thenThrow(new dev.agenticsdlc.taskflow.application.TagConflictException());

    mvc.perform(
            put("/api/tasks/" + id + "/tags")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"tags\":[\"new\"]}"))
        .andExpect(status().isConflict())
        .andExpect(
            org.springframework.test.web.servlet.result.MockMvcResultMatchers.content()
                .contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void replaceTagsUnknownTaskReturns404() throws Exception {
    UUID id = UUID.randomUUID();
    when(service.replaceTags(eq(id), any())).thenThrow(new TaskNotFoundException(id));

    mvc.perform(
            put("/api/tasks/" + id + "/tags")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"tags\":[]}"))
        .andExpect(status().isNotFound())
        .andExpect(
            org.springframework.test.web.servlet.result.MockMvcResultMatchers.content()
                .contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void tagsInvalidReturns400ProblemDetail() throws Exception {
    when(service.replaceTags(any(), any())).thenThrow(new IllegalArgumentException("bad tag"));

    mvc.perform(
            put("/api/tasks/" + task.getId() + "/tags")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"tags\":[null]}"))
        .andExpect(status().isBadRequest())
        .andExpect(
            org.springframework.test.web.servlet.result.MockMvcResultMatchers.content()
                .contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
    mvc.perform(
            put("/api/tasks/" + task.getId() + "/tags")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{}"))
        .andExpect(status().isBadRequest());
  }

  @Test
  void listPassesTagsToService() throws Exception {
    when(service.list(
            Optional.empty(),
            Optional.empty(),
            List.of("a", "b"),
            Optional.empty(),
            TaskSort.NEWEST))
        .thenReturn(List.of(task));

    mvc.perform(get("/api/tasks").param("tag", "a").param("tag", "b"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[0].title").value("Write spec"));
  }

  @Test
  void tagWithCommaIsNotSplit() throws Exception {
    when(service.list(
            Optional.empty(), Optional.empty(), List.of("a,b"), Optional.empty(), TaskSort.NEWEST))
        .thenReturn(List.of(task));

    mvc.perform(get("/api/tasks").param("tag", "a,b"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[0].title").value("Write spec"));
  }

  @Test
  void tooManyTagsReturns400ProblemDetail() throws Exception {
    when(service.list(any(), any(), any(), any(), any()))
        .thenThrow(new IllegalArgumentException("too many"));

    mvc.perform(get("/api/tasks").param("tag", "a"))
        .andExpect(status().isBadRequest())
        .andExpect(header().string("Content-Type", "application/problem+json"));
  }

  @Test
  void createTrimsAndReturnsAssignee() throws Exception {
    Task assigned = Task.create("A", null, null, "  Ana  ", Clock.systemUTC());
    when(service.create(eq("A"), any(), any(), any(), eq("  Ana  "))).thenReturn(assigned);

    mvc.perform(
            post("/api/tasks")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"title\":\"A\",\"assignee\":\"  Ana  \"}"))
        .andExpect(status().isCreated())
        .andExpect(jsonPath("$.assignee").value("Ana"));
  }

  @Test
  void responsesIncludeAssignee() throws Exception {
    when(service.get(task.getId())).thenReturn(task);

    mvc.perform(get("/api/tasks/" + task.getId()))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.assignee").isEmpty());
  }

  @Test
  void invalidAssigneeReturns400ProblemDetail() throws Exception {
    when(service.changeAssignee(any(), any())).thenThrow(new IllegalArgumentException("bad"));

    mvc.perform(
            put("/api/tasks/" + task.getId() + "/assignee")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"assignee\":\"x\"}"))
        .andExpect(status().isBadRequest())
        .andExpect(header().string("Content-Type", "application/problem+json"));
  }

  @Test
  void assigneeUnknownTaskReturns404() throws Exception {
    UUID id = UUID.randomUUID();
    when(service.changeAssignee(eq(id), any())).thenThrow(new TaskNotFoundException(id));

    mvc.perform(
            put("/api/tasks/" + id + "/assignee")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"assignee\":\"Ben\"}"))
        .andExpect(status().isNotFound())
        .andExpect(header().string("Content-Type", "application/problem+json"));
  }

  @Test
  void putAssigneeReturnsUpdatedTask() throws Exception {
    Task t = Task.create("A", null, null, "Ben", Clock.systemUTC());
    when(service.changeAssignee(t.getId(), "Ben")).thenReturn(t);

    mvc.perform(
            put("/api/tasks/" + t.getId() + "/assignee")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"assignee\":\"Ben\"}"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.assignee").value("Ben"));
  }

  @Test
  void listPassesAssigneeFilterToService() throws Exception {
    when(service.list(
            Optional.empty(), Optional.empty(), List.of(), Optional.of("ANA"), TaskSort.NEWEST))
        .thenReturn(List.of(task));

    mvc.perform(get("/api/tasks").param("assignee", "ANA"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[0].title").value("Write spec"));
  }

  @Test
  void emptyAssigneeParamMeansUnassigned() throws Exception {
    when(service.list(
            Optional.empty(), Optional.empty(), List.of(), Optional.of(""), TaskSort.NEWEST))
        .thenReturn(List.of(task));

    mvc.perform(get("/api/tasks").param("assignee", ""))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[0].title").value("Write spec"));
  }
}
