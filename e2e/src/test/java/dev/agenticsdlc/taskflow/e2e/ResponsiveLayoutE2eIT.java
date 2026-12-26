package dev.agenticsdlc.taskflow.e2e;

import static org.assertj.core.api.Assertions.assertThat;

import com.google.gson.Gson;
import com.google.gson.JsonElement;
import com.google.gson.JsonParser;
import com.microsoft.playwright.APIRequestContext;
import com.microsoft.playwright.APIResponse;
import com.microsoft.playwright.Browser;
import com.microsoft.playwright.BrowserType;
import com.microsoft.playwright.Locator;
import com.microsoft.playwright.Page;
import com.microsoft.playwright.Playwright;
import com.microsoft.playwright.options.AriaRole;
import com.microsoft.playwright.options.RequestOptions;
import java.nio.file.Paths;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

/**
 * The page must fit the window (spec 029). Every test sets the viewport, then compares {@code
 * scrollWidth} with {@code innerWidth}; buttons are also checked by position, because hiding the
 * overflow would pass the first check and cut buttons off.
 */
class ResponsiveLayoutE2eIT {

  private static final String BASE_URL = System.getProperty("e2e.baseUrl", "http://localhost:8080");
  private static final Gson JSON = new Gson();
  private static final int PHONE = 390;

  private static Playwright playwright;
  private static Browser browser;
  private static APIRequestContext api;
  private static final List<String> CREATED_TASK_IDS = new ArrayList<>();
  private static final List<String> CREATED_TAG_NAMES = new ArrayList<>();

  // One task with everything long, shared by the tests that only read it.
  private static String title;
  private static String description;
  private static String assignee;
  private static String longTag;
  private static List<String> tagNames;

  private Page page;

  @BeforeAll
  static void launchAndSeed() throws Exception {
    playwright = Playwright.create();
    BrowserType.LaunchOptions options = new BrowserType.LaunchOptions();
    String chromium = System.getenv("E2E_CHROMIUM_PATH");
    if (chromium != null && !chromium.isBlank()) {
      options.setExecutablePath(Paths.get(chromium));
    }
    browser = playwright.chromium().launch(options);
    api = playwright.request().newContext();

    String unique = UUID.randomUUID().toString().replace("-", "").substring(0, 8);
    title = "R" + unique + "x".repeat(190);
    description = "d".repeat(200);
    assignee = "a".repeat(40);
    longTag = "t" + unique + "y".repeat(21);
    tagNames = List.of(longTag, "tag-one-" + unique, "tag-two-" + unique, "tag-three-" + unique);
    CREATED_TAG_NAMES.addAll(tagNames);
    createTask(title, description, assignee, tagNames);
  }

  @AfterAll
  static void cleanUp() throws Exception {
    for (String id : CREATED_TASK_IDS) {
      api.delete(BASE_URL + "/api/tasks/" + id);
    }
    JsonElement tags = JsonParser.parseString(api.get(BASE_URL + "/api/tags").text());
    for (JsonElement tag : tags.getAsJsonArray()) {
      if (CREATED_TAG_NAMES.contains(tag.getAsJsonObject().get("name").getAsString())) {
        api.delete(BASE_URL + "/api/tags/" + tag.getAsJsonObject().get("id").getAsLong());
      }
    }
    api.dispose();
    browser.close();
    playwright.close();
  }

  @AfterEach
  void closePage() {
    if (page != null) {
      page.close();
    }
  }

  private static String createTask(
      String taskTitle, String taskDescription, String taskAssignee, List<String> tags)
      throws Exception {
    Map<String, Object> body =
        Map.of(
            "title", taskTitle,
            "description", taskDescription,
            "assignee", taskAssignee,
            "dueDate", LocalDate.now().plusDays(30).toString(),
            "tags", tags);
    APIResponse response =
        api.post(
            BASE_URL + "/api/tasks",
            RequestOptions.create()
                .setHeader("Content-Type", "application/json")
                .setData(JSON.toJson(body)));
    assertThat(response.status()).as(response.text()).isEqualTo(201);
    String id = JsonParser.parseString(response.text()).getAsJsonObject().get("id").getAsString();
    CREATED_TASK_IDS.add(id);
    return id;
  }

  private Page openAt(int width) {
    page = browser.newPage(new Browser.NewPageOptions().setViewportSize(width, 800));
    page.navigate(BASE_URL);
    task(title).waitFor();
    return page;
  }

  private Locator task(String taskTitle) {
    return page.locator("li.task")
        .filter(new Locator.FilterOptions().setHasText(taskTitle.substring(0, 9)));
  }

  private Locator button(Locator scope, String name) {
    return scope.getByRole(AriaRole.BUTTON, new Locator.GetByRoleOptions().setName(name));
  }

  private Locator exactButton(Locator scope, String name) {
    return scope.getByRole(
        AriaRole.BUTTON, new Locator.GetByRoleOptions().setName(name).setExact(true));
  }

  private void assertFits() {
    Number scrollWidth = (Number) page.evaluate("document.documentElement.scrollWidth");
    Number innerWidth = (Number) page.evaluate("window.innerWidth");
    assertThat(scrollWidth.intValue()).as("scrollWidth").isLessThanOrEqualTo(innerWidth.intValue());
  }

  private void assertInsideViewport(Locator... buttons) {
    int innerWidth = ((Number) page.evaluate("window.innerWidth")).intValue();
    for (Locator b : buttons) {
      var box = b.boundingBox();
      assertThat(box).as(b.toString()).isNotNull();
      assertThat(box.x + box.width).as(b.toString()).isLessThanOrEqualTo(innerWidth);
    }
  }

  private void assertAllButtonsInside(Locator scope) {
    for (Locator b : scope.getByRole(AriaRole.BUTTON).all()) {
      assertInsideViewport(b);
    }
  }

  // AC1, AC2
  @ParameterizedTest
  @ValueSource(ints = {PHONE, 1000})
  void pageFitsAtWidth(int width) {
    openAt(width);
    assertFits();
    Locator statusSelect = page.getByLabel("Status", new Page.GetByLabelOptions().setExact(true));
    assertThat(statusSelect.isVisible()).as("status select visible").isTrue();
    assertInsideViewport(statusSelect);
  }

  // AC3, AC4, AC5
  @ParameterizedTest
  @ValueSource(strings = {"delete", "history", "edit"})
  void openStateFitsAt390Px(String state) {
    openAt(PHONE);
    Locator item = task(title);
    switch (state) {
      case "delete" -> {
        button(item, "Delete \"" + title + "\"").click();
        assertInsideViewport(
            exactButton(item, "Cancel delete"), exactButton(item, "Confirm delete"));
      }
      case "history" -> {
        button(item, "History").click();
        item.locator(".history li").first().waitFor();
      }
      default -> {
        button(item, "Edit \"" + title + "\"").click();
        // In edit mode the title lives in an input value, so the text filter on `item` no longer
        // matches; scope to the edit form instead.
        Locator form =
            page.getByRole(
                AriaRole.FORM, new Page.GetByRoleOptions().setName("Edit \"" + title + "\""));
        assertInsideViewport(exactButton(form, "Save"), exactButton(form, "Cancel"));
      }
    }
    assertFits();
  }

  // AC6
  @Test
  void allButtonsReachableAt390Px() {
    openAt(PHONE);
    Locator item = task(title);
    assertInsideViewport(
        button(item, "Move \"" + title + "\""),
        button(item, "History"),
        button(item, "Delete \"" + title + "\""),
        button(item, "Edit \"" + title + "\""),
        button(item, "Clear due date for \"" + title + "\""),
        exactButton(page.locator("body"), "Add task"));
  }

  // AC7
  @ParameterizedTest
  @ValueSource(ints = {PHONE, 1000})
  void tagsWrapAtWidth(int width) {
    openAt(width);
    Locator item = task(title);
    for (String name : tagNames.subList(1, 4)) {
      exactButton(item.locator(".tags"), name).click();
    }
    page.locator(".tag-filter").waitFor();
    // The filter reloads the list; the task still has all three tags selected.
    task(title).waitFor();
    assertFits();
  }

  // Spec 031 AC13: the tags form of a task with 10 tags of 30 characters
  @ParameterizedTest
  @ValueSource(ints = {PHONE, 1000})
  void tagsFormFitsAt390And1000(int width) throws Exception {
    String unique = UUID.randomUUID().toString().replace("-", "").substring(0, 8);
    String tagsTitle = "G" + unique + "tags";
    List<String> names = new ArrayList<>();
    for (int i = 0; i < 10; i++) {
      names.add(("g" + unique + i + "z".repeat(29)).substring(0, 30));
    }
    CREATED_TAG_NAMES.addAll(names);
    createTask(tagsTitle, description, assignee, names);
    openAt(width);
    button(task(tagsTitle), "Edit tags of \"" + tagsTitle + "\"").click();
    Locator form =
        page.getByRole(
            AriaRole.FORM,
            new Page.GetByRoleOptions().setName("Edit tags of \"" + tagsTitle + "\""));
    form.waitFor();
    assertFits();
    assertAllButtonsInside(form);

    // A task with one short tag: no empty gap around the input, and the alert is red like
    // button.danger (both use #b42318 in styles.css).
    page.close();
    String shortTitle = "H" + unique + "short";
    String shortTag = "h" + unique;
    CREATED_TAG_NAMES.add(shortTag);
    createTask(shortTitle, description, assignee, List.of(shortTag));
    openAt(width);
    Locator shortTask = task(shortTitle);
    String shortForm = "Edit tags of \"" + shortTitle + "\"";
    button(shortTask, shortForm).click();
    Locator shortTagsForm =
        page.getByRole(AriaRole.FORM, new Page.GetByRoleOptions().setName(shortForm));
    shortTagsForm.waitFor();
    assertThat(shortTagsForm.locator(".tag-input").boundingBox().height)
        .as("tag-input height")
        .isLessThan(80);
    shortTagsForm
        .getByRole(AriaRole.COMBOBOX, new Locator.GetByRoleOptions().setName("Tags"))
        .fill("pending");
    button(shortTagsForm, "Save tags").click();
    Locator alert = shortTagsForm.locator("p.error");
    alert.waitFor();
    // The row's own Delete button is hidden while the form is open, so probe with a temporary one.
    String dangerColor =
        (String)
            shortTask.evaluate(
                "el => { const b = document.createElement('button'); b.className = 'danger';"
                    + " el.appendChild(b); const c = getComputedStyle(b).color; b.remove();"
                    + " return c; }");
    String alertColor = (String) alert.evaluate("el => getComputedStyle(el).color");
    assertThat(alertColor).as("alert colour").isEqualTo(dangerColor);
  }

  // Spec 032 AC12: the alert of the "New task" form with long pending text
  @ParameterizedTest
  @ValueSource(ints = {PHONE, 1000})
  void pendingTagAlertFitsAt390And1000(int width) {
    openAt(width);
    Locator form = page.getByRole(AriaRole.FORM, new Page.GetByRoleOptions().setName("New task"));
    form.getByLabel("Title").fill("Pending tag check");
    Locator tags =
        form.getByRole(AriaRole.COMBOBOX, new Locator.GetByRoleOptions().setName("Tags"));
    tags.fill("p".repeat(30));
    Locator addTask = exactButton(form, "Add task");
    addTask.click();
    Locator alert = form.locator("p.error");
    alert.waitFor();
    assertFits();
    assertInsideViewport(alert, addTask);
    page.keyboard().press("Tab");
    assertThat(form.getByRole(AriaRole.LISTBOX).isVisible()).as("suggestion list").isFalse();
    assertFits();
  }

  // AC8: the text of the task, then the messages above the list
  @ParameterizedTest
  @ValueSource(strings = {"task text", "status message", "error message"})
  void longUnbrokenTextDoesNotWidenPage(String where) throws Exception {
    if (where.equals("task text")) {
      openAt(PHONE);
      assertFits();
      return;
    }
    String doomed = "Z" + UUID.randomUUID().toString().replace("-", "").substring(0, 8);
    String doomedTitle = doomed + "w".repeat(190);
    createTask(doomedTitle, description, assignee, List.of());
    openAt(PHONE);
    if (where.equals("error message")) {
      page.route(
          "**/api/tasks/*",
          route -> {
            if (route.request().method().equals("DELETE")) {
              route.fulfill(
                  new com.microsoft.playwright.Route.FulfillOptions()
                      .setStatus(500)
                      .setContentType("application/problem+json")
                      .setBody("{\"title\":\"Server error\",\"status\":500}"));
            } else {
              route.resume();
            }
          });
    }
    Locator item = task(doomedTitle);
    button(item, "Delete \"" + doomedTitle + "\"").click();
    exactButton(item, "Confirm delete").click();
    if (where.equals("status message")) {
      page.getByRole(AriaRole.STATUS)
          .filter(new Locator.FilterOptions().setHasText("Deleted"))
          .waitFor();
    } else {
      page.getByRole(AriaRole.ALERT)
          .filter(new Locator.FilterOptions().setHasText("Could not delete"))
          .waitFor();
    }
    assertFits();
  }

  // AC9: guard, passes before and after the change
  @Test
  void desktopLayoutUnchangedAt1280Px() {
    openAt(1280);
    Number mainWidth =
        (Number) page.evaluate("document.querySelector('main').getBoundingClientRect().width");
    // max-width 720px content box plus 1rem padding on each side
    assertThat(mainWidth.doubleValue()).isLessThanOrEqualTo(752.0);
    assertFits();
  }

  // AC10
  @ParameterizedTest
  @ValueSource(strings = {"list", "rename", "colours", "delete"})
  void manageTagsFitsAt390Px(String state) {
    openAt(PHONE);
    exactButton(page.locator("body"), "Manage tags").click();
    Locator section =
        page.getByRole(AriaRole.REGION, new Page.GetByRoleOptions().setName("Manage tags"));
    section.getByText(longTag).first().waitFor();
    switch (state) {
      case "rename" -> button(section, "Rename " + longTag).click();
      case "delete" -> button(section, "Delete " + longTag).click();
      case "colours" -> {
        // The colour swatches are always shown; check them with the row's rename form open too.
        button(section, "Rename " + longTag).click();
        section
            .getByRole(
                AriaRole.GROUP, new Locator.GetByRoleOptions().setName("Colour for " + longTag))
            .waitFor();
      }
      default -> {}
    }
    assertFits();
    assertAllButtonsInside(section);
  }
}
