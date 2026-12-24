package dev.agenticsdlc.taskflow.web;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import dev.agenticsdlc.taskflow.application.TagConflictException;
import dev.agenticsdlc.taskflow.application.TagService;
import dev.agenticsdlc.taskflow.application.TagSummary;
import dev.agenticsdlc.taskflow.domain.TagColor;
import dev.agenticsdlc.taskflow.domain.TagNotFoundException;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

@WebMvcTest(TagController.class)
class TagControllerTest {

  @Autowired private MockMvc mvc;
  @MockitoBean private TagService service;

  private ResultActions rename(long id, String body) throws Exception {
    return mvc.perform(
        put("/api/tags/" + id).contentType(MediaType.APPLICATION_JSON).content(body));
  }

  @Test
  void listReturnsTagsWithCounts() throws Exception {
    when(service.list())
        .thenReturn(
            List.of(new TagSummary(1, "api", 1, "blue"), new TagSummary(2, "old", 0, "red")));

    mvc.perform(get("/api/tags"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[0].name").value("api"))
        .andExpect(jsonPath("$[0].taskCount").value(1))
        .andExpect(jsonPath("$[1].taskCount").value(0));
  }

  @Test
  void listEmptyReturnsEmptyArray() throws Exception {
    when(service.list()).thenReturn(List.of());
    mvc.perform(get("/api/tags")).andExpect(status().isOk()).andExpect(content().json("[]"));
  }

  @Test
  void renameReturnsUpdatedTag() throws Exception {
    when(service.rename(1, "Server")).thenReturn(new TagSummary(1, "Server", 2, "blue"));
    rename(1, "{\"name\":\"Server\"}")
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.name").value("Server"))
        .andExpect(jsonPath("$.taskCount").value(2));
  }

  @Test
  void renameThirtyCodePointsReturns200() throws Exception {
    String name = "a".repeat(30);
    when(service.rename(1, name)).thenReturn(new TagSummary(1, name, 0, "blue"));
    rename(1, "{\"name\":\"" + name + "\"}").andExpect(status().isOk());
  }

  @Test
  void renameThirtyOneCodePointsReturns400ProblemDetail() throws Exception {
    String name = "a".repeat(31);
    when(service.rename(1, name)).thenThrow(new IllegalArgumentException("too long"));
    rename(1, "{\"name\":\"" + name + "\"}")
        .andExpect(status().isBadRequest())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void renameBlankReturns400ProblemDetail() throws Exception {
    when(service.rename(1, " ")).thenThrow(new IllegalArgumentException("blank"));
    rename(1, "{\"name\":\" \"}")
        .andExpect(status().isBadRequest())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void renameControlCharacterReturns400ProblemDetail() throws Exception {
    when(service.rename(1, "a\u0007b")).thenThrow(new IllegalArgumentException("control"));
    rename(1, "{\"name\":\"a\\u0007b\"}")
        .andExpect(status().isBadRequest())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void renameMissingNameReturns400ProblemDetail() throws Exception {
    rename(1, "{}")
        .andExpect(status().isBadRequest())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void renameNullNameReturns400ProblemDetail() throws Exception {
    rename(1, "{\"name\":null}")
        .andExpect(status().isBadRequest())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void renameConflictReturns409ProblemDetail() throws Exception {
    when(service.rename(1, "x")).thenThrow(new TagConflictException("exists"));
    rename(1, "{\"name\":\"x\"}")
        .andExpect(status().isConflict())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON))
        .andExpect(jsonPath("$.detail").value("exists"));
  }

  @Test
  void renameUnknownReturns404() throws Exception {
    when(service.rename(9, "x")).thenThrow(new TagNotFoundException(9));
    rename(9, "{\"name\":\"x\"}")
        .andExpect(status().isNotFound())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void listIncludesColor() throws Exception {
    when(service.list()).thenReturn(List.of(new TagSummary(1, "api", 1, "red")));
    mvc.perform(get("/api/tags")).andExpect(jsonPath("$[0].color").value("red"));
  }

  private ResultActions color(long id, String body) throws Exception {
    return mvc.perform(
        put("/api/tags/" + id + "/color").contentType(MediaType.APPLICATION_JSON).content(body));
  }

  @Test
  void changeColorReturns200() throws Exception {
    when(service.changeColor(1, "teal")).thenReturn(new TagSummary(1, "api", 2, "teal"));
    color(1, "{\"color\":\"teal\"}")
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.id").value(1))
        .andExpect(jsonPath("$.name").value("api"))
        .andExpect(jsonPath("$.taskCount").value(2))
        .andExpect(jsonPath("$.color").value("teal"));
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "{\"color\":\"#ff0000\"}",
        "{\"color\":\"Blue\"}",
        "{\"color\":\"\"}",
        "{\"color\":\"chartreuse\"}",
        "{}",
        "{\"color\":null}"
      })
  void changeColorInvalidReturns400ProblemDetail(String body) throws Exception {
    when(service.changeColor(eq(1L), any()))
        .thenAnswer(inv -> {
          TagColor.forName(inv.getArgument(1));
          return new TagSummary(1, "api", 0, "blue");
        });
    color(1, body)
        .andExpect(status().isBadRequest())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void changeColorUnknownReturns404() throws Exception {
    when(service.changeColor(9, "teal")).thenThrow(new TagNotFoundException(9));
    color(9, "{\"color\":\"teal\"}")
        .andExpect(status().isNotFound())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void deleteReturns204() throws Exception {
    mvc.perform(delete("/api/tags/1")).andExpect(status().isNoContent());
    verify(service).delete(1);
  }

  @Test
  void deleteUnknownReturns404() throws Exception {
    doThrow(new TagNotFoundException(9)).when(service).delete(9);
    mvc.perform(delete("/api/tags/9"))
        .andExpect(status().isNotFound())
        .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON));
  }

  @Test
  void prefixIsCaseInsensitiveAndTrimmed() throws Exception {
    when(service.suggest(" BA ")).thenReturn(List.of(new TagSummary(1, "bar", 5, "blue")));
    mvc.perform(get("/api/tags").param("prefix", " BA "))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$[0].name").value("bar"));
    verify(service).suggest(" BA ");
  }

  @Test
  void listWithoutPrefixReturnsAll() throws Exception {
    when(service.list()).thenReturn(List.of(new TagSummary(1, "api", 1, "blue")));
    mvc.perform(get("/api/tags")).andExpect(status().isOk());
    verify(service).list();
    verify(service, never()).suggest(any());
  }
}
