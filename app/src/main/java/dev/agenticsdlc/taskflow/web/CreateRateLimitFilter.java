package dev.agenticsdlc.taskflow.web;

import dev.agenticsdlc.taskflow.application.CreateRateLimiter;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.net.InetAddress;
import java.nio.charset.StandardCharsets;
import java.util.regex.Pattern;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
import org.springframework.web.filter.OncePerRequestFilter;
import org.springframework.web.util.UrlPathHelper;
import tools.jackson.databind.ObjectMapper;

/** Limits {@code POST /api/tasks} per client. Runs before the controller, so 400s count too. */
class CreateRateLimitFilter extends OncePerRequestFilter {

  private static final Logger LOG = LoggerFactory.getLogger(CreateRateLimitFilter.class);
  private static final Pattern IP_LITERAL =
      Pattern.compile("(\\d{1,3}(\\.\\d{1,3}){3})|([0-9a-fA-F:.]*:[0-9a-fA-F:.]*)");

  private final CreateRateLimiter limiter;
  private final RateLimitProperties properties;
  private final ObjectMapper objectMapper;

  CreateRateLimitFilter(
      CreateRateLimiter limiter, RateLimitProperties properties, ObjectMapper objectMapper) {
    this.limiter = limiter;
    this.properties = properties;
    this.objectMapper = objectMapper;
  }

  @Override
  protected boolean shouldNotFilter(HttpServletRequest request) {
    if (!"POST".equals(request.getMethod())) {
      return true;
    }
    // Match on the path Spring MVC routes on: decoded, with ";x=1" path parameters removed.
    // The raw request URI would let "/api/tasks;x=1" skip the limiter yet still reach the
    // controller.
    String path = UrlPathHelper.defaultInstance.getLookupPathForRequest(request);
    return !("/api/tasks".equals(path) || "/api/tasks/".equals(path));
  }

  @Override
  protected void doFilterInternal(
      HttpServletRequest request, HttpServletResponse response, FilterChain chain)
      throws ServletException, IOException {
    String key = clientKey(request);
    var decision = limiter.tryAcquire(key);
    if (decision.allowed()) {
      chain.doFilter(request, response);
      return;
    }
    long seconds = Math.max(1, (decision.retryAfter().toMillis() + 999) / 1000);
    LOG.info("Rate limit exceeded for task creation, retry after {}s", seconds);
    ProblemDetail problem =
        ProblemDetail.forStatusAndDetail(
            HttpStatus.TOO_MANY_REQUESTS, "Too many tasks created. Try again later.");
    problem.setTitle("Too Many Requests");
    response.setStatus(HttpStatus.TOO_MANY_REQUESTS.value());
    response.setHeader(HttpHeaders.RETRY_AFTER, Long.toString(seconds));
    response.setContentType(MediaType.APPLICATION_PROBLEM_JSON_VALUE);
    response.setCharacterEncoding(StandardCharsets.UTF_8.name());
    objectMapper.writeValue(response.getOutputStream(), problem);
  }

  private String clientKey(HttpServletRequest request) {
    String remote = request.getRemoteAddr();
    if (!properties.trustProxy()) {
      return remote;
    }
    String header = request.getHeader("X-Forwarded-For");
    if (header == null) {
      return remote;
    }
    String rightmost = header.substring(header.lastIndexOf(',') + 1).trim();
    return isIpLiteral(rightmost) ? rightmost : remote;
  }

  private static boolean isIpLiteral(String value) {
    if (value.isEmpty() || !IP_LITERAL.matcher(value).matches()) {
      return false;
    }
    try {
      // Only literals reach here, so no DNS lookup happens.
      InetAddress.getByName(value);
      return true;
    } catch (java.net.UnknownHostException e) {
      return false;
    }
  }
}
