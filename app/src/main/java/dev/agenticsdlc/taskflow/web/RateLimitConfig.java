package dev.agenticsdlc.taskflow.web;

import dev.agenticsdlc.taskflow.application.CreateRateLimiter;
import java.time.Clock;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import tools.jackson.databind.ObjectMapper;

/** Wires the create rate limiter from {@link RateLimitProperties}. */
@Configuration
@EnableConfigurationProperties(RateLimitProperties.class)
class RateLimitConfig {

  @Bean
  CreateRateLimiter createRateLimiter(RateLimitProperties properties, Clock clock) {
    return new CreateRateLimiter(properties.createPerMinute(), properties.maxClients(), clock);
  }

  @Bean
  CreateRateLimitFilter createRateLimitFilter(
      CreateRateLimiter limiter, RateLimitProperties properties, ObjectMapper objectMapper) {
    return new CreateRateLimitFilter(limiter, properties, objectMapper);
  }
}
