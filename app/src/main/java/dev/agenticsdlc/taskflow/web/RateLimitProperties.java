package dev.agenticsdlc.taskflow.web;

import jakarta.validation.constraints.Min;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;
import org.springframework.validation.annotation.Validated;

/** Settings for per-client rate limiting of task creation. */
@Validated
@ConfigurationProperties("taskflow.rate-limit")
public record RateLimitProperties(
    @DefaultValue("30") @Min(1) int createPerMinute,
    @DefaultValue("false") boolean trustProxy,
    @DefaultValue("10000") @Min(1) int maxClients) {}
