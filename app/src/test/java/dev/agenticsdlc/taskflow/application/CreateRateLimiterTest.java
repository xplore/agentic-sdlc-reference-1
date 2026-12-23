package dev.agenticsdlc.taskflow.application;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import org.junit.jupiter.api.Test;

class CreateRateLimiterTest {

  private static final class MutableClock extends Clock {
    private Instant now = Instant.parse("2026-01-01T00:00:00Z");

    @Override
    public ZoneId getZone() {
      return ZoneOffset.UTC;
    }

    @Override
    public Clock withZone(ZoneId zone) {
      return this;
    }

    @Override
    public Instant instant() {
      return now;
    }
  }

  private final MutableClock clock = new MutableClock();

  @Test
  void rejectsAfterLimitWithRetryAfter() {
    var limiter = new CreateRateLimiter(2, 100, clock);
    assertThat(limiter.tryAcquire("a").allowed()).isTrue();
    assertThat(limiter.tryAcquire("a").allowed()).isTrue();
    clock.now = clock.now.plusSeconds(20);
    var rejected = limiter.tryAcquire("a");
    assertThat(rejected.allowed()).isFalse();
    assertThat(rejected.retryAfter()).isEqualTo(Duration.ofSeconds(40));
  }

  @Test
  void allowsAgainAfterWindowPasses() {
    var limiter = new CreateRateLimiter(1, 100, clock);
    limiter.tryAcquire("a");
    assertThat(limiter.tryAcquire("a").allowed()).isFalse();
    clock.now = clock.now.plusSeconds(60);
    assertThat(limiter.tryAcquire("a").allowed()).isTrue();
  }

  @Test
  void clientsAreIndependent() {
    var limiter = new CreateRateLimiter(1, 100, clock);
    limiter.tryAcquire("a");
    assertThat(limiter.tryAcquire("b").allowed()).isTrue();
  }

  @Test
  void trackedClientsNeverExceedMaximumAndExpiredAreRemovedFirst() {
    var limiter = new CreateRateLimiter(5, 3, clock);
    limiter.tryAcquire("old");
    clock.now = clock.now.plusSeconds(30);
    limiter.tryAcquire("b");
    limiter.tryAcquire("c");
    clock.now = clock.now.plusSeconds(31); // "old" expired, b and c live
    limiter.tryAcquire("d");
    assertThat(limiter.trackedClients()).isEqualTo(3);
    // b and c kept their counts: exhaust b to prove it was not evicted
    for (int i = 0; i < 4; i++) {
      limiter.tryAcquire("b");
    }
    assertThat(limiter.tryAcquire("b").allowed()).isFalse();
  }

  @Test
  void evictsOldestWhenNothingExpired() {
    var limiter = new CreateRateLimiter(1, 2, clock);
    limiter.tryAcquire("a");
    clock.now = clock.now.plusSeconds(1);
    limiter.tryAcquire("b");
    clock.now = clock.now.plusSeconds(1);
    limiter.tryAcquire("c");
    assertThat(limiter.trackedClients()).isEqualTo(2);
    // "b" kept its count, so it is still limited; "a" was evicted, so it starts fresh.
    assertThat(limiter.tryAcquire("b").allowed()).isFalse();
    assertThat(limiter.tryAcquire("a").allowed()).isTrue();
  }
}
