package dev.agenticsdlc.taskflow.web;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import dev.agenticsdlc.taskflow.application.TaskService;
import dev.agenticsdlc.taskflow.domain.Task;
import java.time.Clock;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

class CreateRateLimitFilterTest {

  private static final String VALID = "{\"title\":\"t\"}";

  @org.springframework.boot.test.context.TestConfiguration
  static class TestClock {
    @org.springframework.context.annotation.Bean
    Clock clock() {
      return Clock.systemUTC();
    }
  }

  abstract static class Base {
    @Autowired MockMvc mvc;
    @MockitoBean TaskService service;

    ResultActions create(String remote, String xff, String body) throws Exception {
      MockHttpServletRequestBuilder req =
          post("/api/tasks").contentType(MediaType.APPLICATION_JSON).content(body);
      req.with(r -> {
        r.setRemoteAddr(remote);
        return r;
      });
      if (xff != null) {
        req.header("X-Forwarded-For", xff);
      }
      return mvc.perform(req);
    }

    void stubCreate() {
      when(service.create(any(), any(), any(), any(), any()))
          .thenReturn(Task.create("t", null, Clock.systemUTC()));
    }
  }

  @Nested
  @WebMvcTest(TaskController.class)
  @Import({RateLimitConfig.class, CreateRateLimitFilterTest.TestClock.class})
  @TestPropertySource(properties = "taskflow.rate-limit.create-per-minute=2")
  class Default extends Base {

    @Test
    void rejectsOverLimitWithProblemDetailAndRetryAfter() throws Exception {
      stubCreate();
      create("1.1.1.1", null, VALID).andExpect(status().isCreated());
      create("1.1.1.1", null, VALID).andExpect(status().isCreated());
      create("1.1.1.1", null, VALID)
          .andExpect(status().isTooManyRequests())
          .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON))
          .andExpect(jsonPath("$.status").value(429))
          .andExpect(jsonPath("$.title").value("Too Many Requests"))
          .andExpect(jsonPath("$.detail").isNotEmpty())
          .andExpect(header().string("Retry-After", "60"));
      verify(service, org.mockito.Mockito.times(2)).create(any(), any(), any(), any(), any());
    }

    @Test
    void otherEndpointsAreNotLimited() throws Exception {
      stubCreate();
      for (int i = 0; i < 3; i++) {
        create("2.2.2.2", null, VALID);
      }
      when(service.list(any(), any())).thenReturn(List.of());
      mvc.perform(get("/api/tasks")).andExpect(status().isOk());
      mvc.perform(delete("/api/tasks/" + UUID.randomUUID())).andExpect(status().isNoContent());
    }

    @Test
    void otherClientIsNotAffected() throws Exception {
      stubCreate();
      create("3.3.3.3", null, VALID);
      create("3.3.3.3", null, VALID);
      create("3.3.3.3", null, VALID).andExpect(status().isTooManyRequests());
      create("4.4.4.4", null, VALID).andExpect(status().isCreated());
    }

    @Test
    void validationFailuresStillCount() throws Exception {
      create("5.5.5.5", null, "{\"title\":\"\"}").andExpect(status().isBadRequest());
      create("5.5.5.5", null, "{\"title\":\"\"}").andExpect(status().isBadRequest());
      create("5.5.5.5", null, VALID).andExpect(status().isTooManyRequests());
      verify(service, never()).create(any(), any(), any(), any(), any());
    }

    @Test
    void pathParametersAndTrailingSlashShareTheSameLimit() throws Exception {
      stubCreate();
      create("8.8.8.8", null, VALID).andExpect(status().isCreated());
      createAt("/api/tasks;x=1", "8.8.8.8").andExpect(status().isCreated());
      createAt("/api/tasks;x=2", "8.8.8.8").andExpect(status().isTooManyRequests());
      createAt("/api/tasks/", "8.8.8.8").andExpect(status().isTooManyRequests());
      create("8.8.8.8", null, VALID).andExpect(status().isTooManyRequests());
      verify(service, org.mockito.Mockito.times(2)).create(any(), any(), any(), any(), any());
    }

    private ResultActions createAt(String path, String remote) throws Exception {
      return mvc.perform(
          post(path)
              .contentType(MediaType.APPLICATION_JSON)
              .content(VALID)
              .with(r -> {
                r.setRemoteAddr(remote);
                return r;
              }));
    }

    @Test
    void forwardedHeaderIsIgnoredWhenProxyNotTrusted() throws Exception {
      stubCreate();
      create("6.6.6.6", "9.9.9.1", VALID);
      create("6.6.6.6", "9.9.9.2", VALID);
      create("6.6.6.6", "9.9.9.3", VALID).andExpect(status().isTooManyRequests());
    }
  }

  @Nested
  @WebMvcTest(TaskController.class)
  @Import({RateLimitConfig.class, CreateRateLimitFilterTest.TestClock.class})
  @TestPropertySource(
      properties = {
        "taskflow.rate-limit.create-per-minute=1",
        "taskflow.rate-limit.trust-proxy=true"
      })
  class Trusted extends Base {

    @Test
    void usesRightmostEntryAndIgnoresSpoofedLeadingOnes() throws Exception {
      stubCreate();
      create("10.0.0.1", "6.6.6.6, 1.2.3.4", VALID).andExpect(status().isCreated());
      create("10.0.0.1", "7.7.7.7, 1.2.3.4", VALID).andExpect(status().isTooManyRequests());
      create("10.0.0.1", "1.2.3.4", VALID).andExpect(status().isTooManyRequests());
      create("10.0.0.1", "6.6.6.6, 1.2.3.5", VALID).andExpect(status().isCreated());
    }

    @Test
    void fallsBackToRemoteAddressWhenHeaderMissingBlankOrNotAnIp() throws Exception {
      stubCreate();
      create("10.0.0.2", null, VALID).andExpect(status().isCreated());
      create("10.0.0.2", "1.2.3.4, ", VALID).andExpect(status().isTooManyRequests());
      create("10.0.0.2", "1.2.3.4, abc", VALID).andExpect(status().isTooManyRequests());
      create("10.0.0.2", null, VALID).andExpect(status().isTooManyRequests());
    }

    @Test
    void acceptsIpv6Literal() throws Exception {
      stubCreate();
      create("10.0.0.3", "::1", VALID).andExpect(status().isCreated());
      create("10.0.0.4", "::1", VALID).andExpect(status().isTooManyRequests());
    }
  }
}
