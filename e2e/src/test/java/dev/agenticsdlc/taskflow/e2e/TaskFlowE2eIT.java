package dev.agenticsdlc.taskflow.e2e;

import static com.microsoft.playwright.assertions.PlaywrightAssertions.assertThat;

import com.microsoft.playwright.APIResponse;
import com.microsoft.playwright.Browser;
import com.microsoft.playwright.BrowserType;
import com.microsoft.playwright.Locator;
import com.microsoft.playwright.Page;
import com.microsoft.playwright.Playwright;
import com.microsoft.playwright.options.AriaRole;
import com.microsoft.playwright.options.WaitForSelectorState;
import java.nio.file.Paths;
import java.util.UUID;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/**
 * User journeys through the real UI and API. Runs against {@code e2e.baseUrl}: the local stack in
 * CI, or staging as a post-deploy smoke test.
 */
class TaskFlowE2eIT {

  private static final String BASE_URL = System.getProperty("e2e.baseUrl", "http://localhost:8080");

  private static Playwright playwright;
  private static Browser browser;
  private Page page;

  @BeforeAll
  static void launch() {
    playwright = Playwright.create();
    BrowserType.LaunchOptions options = new BrowserType.LaunchOptions();
    String chromium = System.getenv("E2E_CHROMIUM_PATH");
    if (chromium != null && !chromium.isBlank()) {
      options.setExecutablePath(Paths.get(chromium));
    }
    browser = playwright.chromium().launch(options);
  }

  @AfterAll
  static void close() {
    browser.close();
    playwright.close();
  }

  @BeforeEach
  void openApp() {
    page = browser.newPage();
    page.navigate(BASE_URL);
  }

  @AfterEach
  void closePage() {
    page.close();
  }

  @Test
  void healthEndpointReportsUp() {
    APIResponse health = page.request().get(BASE_URL + "/actuator/health");
    org.assertj.core.api.Assertions.assertThat(health.ok()).isTrue();
    org.assertj.core.api.Assertions.assertThat(health.text()).contains("\"UP\"");
  }

  @Test
  void userCanCreateProgressAndDeleteATask() {
    String title = "E2E task " + UUID.randomUUID().toString().substring(0, 8);

    // Wait for the initial list so the created task cannot race with it.
    page.getByText("Loading…")
        .waitFor(new Locator.WaitForOptions().setState(WaitForSelectorState.HIDDEN));
    page.getByLabel("Title").fill(title);
    page.getByRole(AriaRole.BUTTON, new Page.GetByRoleOptions().setName("Add task")).click();
    Locator item = page.locator("li").filter(new Locator.FilterOptions().setHasText(title));
    assertThat(item).isVisible();

    item.getByRole(AriaRole.BUTTON, new Locator.GetByRoleOptions().setName("Move")).click();
    assertThat(item.getByRole(AriaRole.BUTTON).first()).hasText("In progress");

    page.reload();
    assertThat(item).isVisible();

    item.getByRole(
            AriaRole.BUTTON, new Locator.GetByRoleOptions().setName("Delete \"" + title + "\""))
        .click();
    item.getByRole(AriaRole.BUTTON, new Locator.GetByRoleOptions().setName("Confirm delete"))
        .click();
    assertThat(item).hasCount(0);
  }

  @Test
  void addButtonIsDisabledForBlankTitle() {
    assertThat(page.getByRole(AriaRole.BUTTON, new Page.GetByRoleOptions().setName("Add task")))
        .isDisabled();
  }
}
