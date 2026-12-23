package dev.agenticsdlc.taskflow.application;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;

/** Fixed one-minute window limiter per client key, with a bounded number of tracked clients. */
public class CreateRateLimiter {

  private static final Duration WINDOW = Duration.ofMinutes(1);

  /** Outcome of an acquire attempt. */
  public record Decision(boolean allowed, Duration retryAfter) {}

  private static final class Window {
    private final Instant start;
    private int count;

    private Window(Instant start) {
      this.start = start;
    }
  }

  private final int limit;
  private final int maxClients;
  private final Clock clock;
  // Insertion order equals window start order, because a window is only replaced after removal.
  private final Map<String, Window> windows = new LinkedHashMap<>();

  public CreateRateLimiter(int limit, int maxClients, Clock clock) {
    this.limit = limit;
    this.maxClients = maxClients;
    this.clock = clock;
  }

  public synchronized Decision tryAcquire(String clientKey) {
    Instant now = clock.instant();
    Window window = windows.get(clientKey);
    if (window != null && !isExpired(window, now)) {
      if (window.count >= limit) {
        return new Decision(false, retryAfter(window, now));
      }
      window.count++;
      return new Decision(true, Duration.ZERO);
    }
    windows.remove(clientKey);
    makeRoom(now);
    Window fresh = new Window(now);
    fresh.count = 1;
    windows.put(clientKey, fresh);
    return new Decision(true, Duration.ZERO);
  }

  private static boolean isExpired(Window window, Instant now) {
    return !window.start.plus(WINDOW).isAfter(now);
  }

  private static Duration retryAfter(Window window, Instant now) {
    return Duration.between(now, window.start.plus(WINDOW));
  }

  private void makeRoom(Instant now) {
    if (windows.size() < maxClients) {
      return;
    }
    windows.values().removeIf(w -> isExpired(w, now));
    Iterator<String> oldest = windows.keySet().iterator();
    while (windows.size() >= maxClients && oldest.hasNext()) {
      oldest.next();
      oldest.remove();
    }
  }

  synchronized int trackedClients() {
    return windows.size();
  }
}
