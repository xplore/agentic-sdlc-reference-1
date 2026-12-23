package dev.agenticsdlc.taskflow.web;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.springframework.boot.autoconfigure.AutoConfigurations;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;
import org.springframework.boot.validation.autoconfigure.ValidationAutoConfiguration;

class RateLimitPropertiesTest {

  private final ApplicationContextRunner runner =
      new ApplicationContextRunner()
          .withConfiguration(AutoConfigurations.of(ValidationAutoConfiguration.class))
          .withUserConfiguration(Config.class);

  @EnableConfigurationProperties(RateLimitProperties.class)
  static class Config {}

  @Test
  void defaultsApplyWhenNotSet() {
    runner.run(ctx -> {
      var props = ctx.getBean(RateLimitProperties.class);
      assertThat(props.createPerMinute()).isEqualTo(30);
      assertThat(props.trustProxy()).isFalse();
      assertThat(props.maxClients()).isEqualTo(10000);
    });
  }

  @Test
  void overrideIsApplied() {
    runner
        .withPropertyValues("taskflow.rate-limit.create-per-minute=5")
        .run(ctx ->
            assertThat(ctx.getBean(RateLimitProperties.class).createPerMinute()).isEqualTo(5));
  }

  @Test
  void valueBelowOneFailsStartup() {
    runner
        .withPropertyValues("taskflow.rate-limit.create-per-minute=0")
        .run(ctx -> assertThat(ctx).hasFailed());
  }
}
