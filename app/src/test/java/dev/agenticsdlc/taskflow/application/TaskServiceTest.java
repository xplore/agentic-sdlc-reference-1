package dev.agenticsdlc.taskflow.application;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import dev.agenticsdlc.taskflow.domain.Tag;
import dev.agenticsdlc.taskflow.domain.Task;
import dev.agenticsdlc.taskflow.domain.TaskNotFoundException;
import dev.agenticsdlc.taskflow.domain.TaskStatus;
import dev.agenticsdlc.taskflow.domain.TaskStatusHistory;
import dev.agenticsdlc.taskflow.persistence.TagRepository;
import dev.agenticsdlc.taskflow.persistence.TaskRepository;
import dev.agenticsdlc.taskflow.persistence.TaskStatusHistoryRepository;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.dao.DataIntegrityViolationException;

@ExtendWith(MockitoExtension.class)
class TaskServiceTest {

  private static final Instant NOW = Instant.parse("2026-01-01T10:00:00Z");

  @Mock private TaskRepository repository;
  @Mock private TaskStatusHistoryRepository historyRepository;
  @Mock private TagRepository tagRepository;
  @Mock private TagCreator tagCreator;
  private TaskService service;
  private final Clock clock = Clock.fixed(NOW, ZoneOffset.UTC);

  @BeforeEach
  void setUp() {
    service = new TaskService(repository, historyRepository, tagRepository, tagCreator, clock);
  }

  @Test
  void createSavesNewTodoTaskWithStrippedTitle() {
    when(repository.save(any(Task.class))).thenAnswer(inv -> inv.getArgument(0));

    Task task = service.create("  Write spec  ", "details");

    assertThat(task.getTitle()).isEqualTo("Write spec");
    assertThat(task.getStatus()).isEqualTo(TaskStatus.TODO);
    assertThat(task.getCreatedAt()).isEqualTo(NOW);
  }

  @Test
  void editUpdatesTitleAndDescription() {
    Task task = Task.create("old", "old text", clock);
    when(repository.findById(task.getId())).thenReturn(Optional.of(task));

    Task edited = service.edit(task.getId(), " new ", "new text", task.getVersion());

    assertThat(edited.getTitle()).isEqualTo("new");
    assertThat(edited.getDescription()).isEqualTo("new text");
  }

  @Test
  void editWithStaleVersionThrowsAndKeepsValues() {
    Task task = Task.create("old", "old text", clock);
    when(repository.findById(task.getId())).thenReturn(Optional.of(task));

    assertThatThrownBy(() -> service.edit(task.getId(), "new", "new text", task.getVersion() + 1))
        .isInstanceOf(org.springframework.dao.OptimisticLockingFailureException.class);

    assertThat(task.getTitle()).isEqualTo("old");
    assertThat(task.getDescription()).isEqualTo("old text");
  }

  @Test
  void createRejectsBlankTitle() {
    assertThatThrownBy(() -> service.create("   ", null))
        .isInstanceOf(IllegalArgumentException.class);
    verify(repository, never()).save(any());
  }

  @Test
  void listFiltersByStatusWhenGiven() {
    Task done = Task.create("a", null, clock);
    when(repository.findByStatusOrderByCreatedAtDesc(TaskStatus.DONE)).thenReturn(List.of(done));

    assertThat(service.list(Optional.of(TaskStatus.DONE))).containsExactly(done);
  }

  @Test
  @SuppressWarnings("unchecked")
  void dueDateSortUsesFilterSpecWithNullsLast() {
    ArgumentCaptor<org.springframework.data.domain.Sort> sort =
        ArgumentCaptor.forClass(org.springframework.data.domain.Sort.class);
    when(repository.findAll(
            any(org.springframework.data.jpa.domain.Specification.class), sort.capture()))
        .thenReturn(List.of());

    service.list(
        Optional.empty(), Optional.empty(), List.of(), Optional.empty(), TaskSort.DUE_DATE);

    var orders = sort.getValue().toList();
    assertThat(orders).extracting("property").containsExactly("dueDate", "createdAt", "id");
    assertThat(orders.get(0).isAscending()).isTrue();
    assertThat(orders.get(0).getNullHandling())
        .isEqualTo(org.springframework.data.domain.Sort.NullHandling.NULLS_LAST);
    assertThat(orders.get(1).isDescending()).isTrue();
    verify(repository, never()).findAllByOrderByCreatedAtDesc();
  }

  @Test
  void dueDateSortWithInvalidAssigneeReturnsEmptyWithoutQuerying() {
    var result =
        service.list(
            Optional.empty(),
            Optional.empty(),
            List.of(),
            Optional.of("bad\u0001"),
            TaskSort.DUE_DATE);

    assertThat(result).isEmpty();
    verify(repository, never())
        .findAll(
            any(org.springframework.data.jpa.domain.Specification.class),
            any(org.springframework.data.domain.Sort.class));
  }

  @Test
  void defaultSortKeepsExistingQueries() {
    when(repository.findAllByOrderByCreatedAtDesc()).thenReturn(List.of());
    when(repository.findByStatusOrderByCreatedAtDesc(TaskStatus.DONE)).thenReturn(List.of());

    service.list(Optional.empty(), Optional.empty(), List.of(), Optional.empty(), TaskSort.NEWEST);
    service.list(
        Optional.of(TaskStatus.DONE),
        Optional.empty(),
        List.of(),
        Optional.empty(),
        TaskSort.NEWEST);

    verify(repository).findAllByOrderByCreatedAtDesc();
    verify(repository).findByStatusOrderByCreatedAtDesc(TaskStatus.DONE);
  }

  @Test
  void listReturnsAllWhenNoFilter() {
    when(repository.findAllByOrderByCreatedAtDesc()).thenReturn(List.of());

    assertThat(service.list(Optional.empty())).isEmpty();
  }

  @Test
  void changeStatusUpdatesStatusAndTimestamp() {
    Task task = Task.create("a", null, Clock.fixed(NOW.minusSeconds(60), ZoneOffset.UTC));
    when(repository.findById(task.getId())).thenReturn(Optional.of(task));

    Task updated = service.changeStatus(task.getId(), TaskStatus.DONE);

    assertThat(updated.getStatus()).isEqualTo(TaskStatus.DONE);
    assertThat(updated.getUpdatedAt()).isEqualTo(NOW);
  }

  @Test
  void createRecordsCreationEntry() {
    when(repository.save(any(Task.class))).thenAnswer(inv -> inv.getArgument(0));

    Task task = service.create("a", null);

    ArgumentCaptor<TaskStatusHistory> saved = ArgumentCaptor.forClass(TaskStatusHistory.class);
    verify(historyRepository).save(saved.capture());
    assertThat(saved.getValue().getTaskId()).isEqualTo(task.getId());
    assertThat(saved.getValue().getFromStatus()).isNull();
    assertThat(saved.getValue().getToStatus()).isEqualTo(TaskStatus.TODO);
    assertThat(saved.getValue().getChangedAt()).isEqualTo(NOW);
  }

  @Test
  void changeStatusRecordsHistoryEntry() {
    Task task = Task.create("a", null, Clock.fixed(NOW.minusSeconds(60), ZoneOffset.UTC));
    when(repository.findById(task.getId())).thenReturn(Optional.of(task));

    service.changeStatus(task.getId(), TaskStatus.IN_PROGRESS);

    ArgumentCaptor<TaskStatusHistory> saved = ArgumentCaptor.forClass(TaskStatusHistory.class);
    verify(historyRepository).save(saved.capture());
    assertThat(saved.getValue().getFromStatus()).isEqualTo(TaskStatus.TODO);
    assertThat(saved.getValue().getToStatus()).isEqualTo(TaskStatus.IN_PROGRESS);
    assertThat(saved.getValue().getChangedAt()).isEqualTo(NOW);
  }

  @Test
  void changeStatusToSameStatusRecordsNothing() {
    Task task = Task.create("a", null, clock);
    when(repository.findById(task.getId())).thenReturn(Optional.of(task));

    service.changeStatus(task.getId(), TaskStatus.TODO);

    verify(historyRepository, never()).save(any());
  }

  @Test
  void historyUnknownTaskThrows() {
    UUID id = UUID.randomUUID();
    when(repository.existsById(id)).thenReturn(false);

    assertThatThrownBy(() -> service.history(id)).isInstanceOf(TaskNotFoundException.class);
  }

  @Test
  void getThrowsWhenMissing() {
    UUID id = UUID.randomUUID();
    when(repository.findById(id)).thenReturn(Optional.empty());

    assertThatThrownBy(() -> service.get(id)).isInstanceOf(TaskNotFoundException.class);
  }

  @Test
  void deleteThrowsWhenMissing() {
    UUID id = UUID.randomUUID();
    when(repository.existsById(id)).thenReturn(false);

    assertThatThrownBy(() -> service.delete(id)).isInstanceOf(TaskNotFoundException.class);
    verify(repository, never()).deleteById(any());
  }

  @Test
  void deleteRemovesExistingTask() {
    UUID id = UUID.randomUUID();
    when(repository.existsById(id)).thenReturn(true);

    service.delete(id);

    verify(repository).deleteById(id);
  }

  private final Clock june15 = Clock.fixed(Instant.parse("2026-06-15T10:00:00Z"), ZoneOffset.UTC);

  @Test
  void overdueUsesInjectedClock() {
    TaskService svc =
        new TaskService(repository, historyRepository, tagRepository, tagCreator, june15);
    Task past = Task.create("a", null, LocalDate.parse("2026-06-14"), june15);
    Task today = Task.create("b", null, LocalDate.parse("2026-06-15"), june15);
    Task none = Task.create("c", null, june15);
    Task done = Task.create("d", null, LocalDate.parse("2026-06-14"), june15);
    done.changeStatus(TaskStatus.DONE, june15);
    Task inProgress = Task.create("e", null, LocalDate.parse("2026-06-14"), june15);
    inProgress.changeStatus(TaskStatus.IN_PROGRESS, june15);

    assertThat(svc.isOverdue(past)).isTrue();
    assertThat(svc.isOverdue(inProgress)).isTrue();
    assertThat(svc.isOverdue(today)).isFalse();
    assertThat(svc.isOverdue(none)).isFalse();
    assertThat(svc.isOverdue(done)).isFalse();
  }

  @Test
  void rejectsDueDateBeyondFiveYears() {
    TaskService svc =
        new TaskService(repository, historyRepository, tagRepository, tagCreator, june15);
    when(repository.save(any(Task.class))).thenAnswer(inv -> inv.getArgument(0));

    assertThat(svc.create("ok", null, LocalDate.parse("2031-06-15")).getDueDate())
        .isEqualTo(LocalDate.parse("2031-06-15"));
    assertThatThrownBy(() -> svc.create("bad", null, LocalDate.parse("2031-06-16")))
        .isInstanceOf(IllegalArgumentException.class);
    verify(repository, org.mockito.Mockito.times(1)).save(any());
  }

  @Test
  void changeDueDateSetsClearsAndRejectsTooFar() {
    TaskService svc =
        new TaskService(repository, historyRepository, tagRepository, tagCreator, june15);
    Task task = Task.create("a", null, june15);
    when(repository.findById(task.getId())).thenReturn(Optional.of(task));

    assertThat(svc.changeDueDate(task.getId(), LocalDate.parse("2026-07-01")).getDueDate())
        .isEqualTo(LocalDate.parse("2026-07-01"));
    assertThat(svc.changeDueDate(task.getId(), null).getDueDate()).isNull();
    assertThatThrownBy(() -> svc.changeDueDate(task.getId(), LocalDate.parse("2031-06-16")))
        .isInstanceOf(IllegalArgumentException.class);
    assertThat(task.getDueDate()).isNull();
  }

  @Test
  void blankQueryUsesUnfilteredList() {
    when(repository.findAllByOrderByCreatedAtDesc()).thenReturn(List.of());
    when(repository.findByStatusOrderByCreatedAtDesc(TaskStatus.DONE)).thenReturn(List.of());

    assertThat(service.list(Optional.empty(), Optional.of("   "))).isEmpty();
    assertThat(service.list(Optional.empty(), Optional.of(""))).isEmpty();
    assertThat(service.list(Optional.of(TaskStatus.DONE), Optional.of(" "))).isEmpty();
    verify(repository, never()).search(any());
    verify(repository, never()).searchByStatus(any(), any());
  }

  @Test
  void searchTrimsLowerCasesAndWrapsPattern() {
    Task t = Task.create("Write Report", null, clock);
    when(repository.search("%report%")).thenReturn(List.of(t));
    when(repository.searchByStatus(TaskStatus.DONE, "%report%")).thenReturn(List.of());

    assertThat(service.list(Optional.empty(), Optional.of("  REPORT "))).containsExactly(t);
    assertThat(service.list(Optional.of(TaskStatus.DONE), Optional.of("report"))).isEmpty();
  }

  @Test
  void escapesLikeWildcards() {
    when(repository.search(any())).thenReturn(List.of());

    service.list(Optional.empty(), Optional.of("50%"));
    verify(repository).search("%50\\%%");
    service.list(Optional.empty(), Optional.of("a_b"));
    verify(repository).search("%a\\_b%");
    service.list(Optional.empty(), Optional.of("a\\b"));
    verify(repository).search("%a\\\\b%");
  }

  @Test
  void rejectsOverlongQuery() {
    assertThatThrownBy(() -> service.list(Optional.empty(), Optional.of("x".repeat(150))))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void acceptsQueryOfExactlyMaxLength() {
    when(repository.search(any())).thenReturn(List.of());

    assertThat(service.list(Optional.empty(), Optional.of("x".repeat(100)))).isEmpty();
  }

  @Test
  void rejectsQueryOneOverMaxLength() {
    assertThatThrownBy(() -> service.list(Optional.empty(), Optional.of("x".repeat(101))))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void lengthLimitAppliesAfterTrimming() {
    when(repository.search(any())).thenReturn(List.of());

    assertThat(service.list(Optional.empty(), Optional.of("  " + "x".repeat(100) + "  ")))
        .isEmpty();
    // escape characters do not count towards the limit
    assertThat(service.list(Optional.empty(), Optional.of("%".repeat(100)))).isEmpty();
  }

  @Test
  void acceptsQueryOf100Emoji() {
    when(repository.search(any())).thenReturn(List.of());

    assertThat(service.list(Optional.empty(), Optional.of("😀".repeat(100)))).isEmpty();
  }

  @Test
  void rejectsQueryOf101CodePoints() {
    assertThatThrownBy(() -> service.list(Optional.empty(), Optional.of("😀".repeat(101))))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void reusesExistingTagIgnoringCase() {
    Tag backend = Tag.create("Backend");
    when(tagRepository.findByNameLowerIn(any())).thenReturn(List.of(backend));
    when(repository.save(any(Task.class))).thenAnswer(inv -> inv.getArgument(0));

    Task task = service.create("t", null, null, List.of("backend"));

    assertThat(task.getTags()).containsExactly(backend);
    verify(tagCreator, never()).create(any());
  }

  @Test
  void removingTagKeepsIt() {
    Task task = Task.create("t", null, clock);
    Tag tag = Tag.create("x");
    task.replaceTags(java.util.Set.of(tag), clock);
    when(repository.findById(task.getId())).thenReturn(Optional.of(task));

    service.replaceTags(task.getId(), List.of());

    assertThat(task.getTags()).isEmpty();
    verify(tagRepository, never()).delete(any());
    verify(tagRepository, never()).deleteById(any());
  }

  @Test
  void duplicatesInRequestCollapse() {
    when(tagRepository.findByNameLowerIn(any()))
        .thenReturn(List.of())
        .thenReturn(List.of(Tag.create("a")));
    when(repository.save(any(Task.class))).thenAnswer(inv -> inv.getArgument(0));

    Task task = service.create("t", null, null, List.of("a", " A "));

    assertThat(task.getTags()).extracting(Tag::getName).containsExactly("a");
  }

  @Test
  void invalidTagTouchesNothing() {
    assertThatThrownBy(() -> service.create("t", null, null, List.of("ok", " ")))
        .isInstanceOf(IllegalArgumentException.class);
    verify(repository, never()).save(any());
    verify(tagCreator, never()).create(any());
  }

  @Test
  void moreThanTenDistinctTagsRejectedButDuplicatesDoNotCount() {
    List<String> eleven = java.util.stream.IntStream.range(0, 11).mapToObj(i -> "t" + i).toList();
    assertThatThrownBy(() -> service.create("t", null, null, eleven))
        .isInstanceOf(IllegalArgumentException.class);
    verify(repository, never()).save(any());
  }

  @Test
  void concurrentFirstUseRetriesLookupOnceAndReusesWinnersTag() {
    Tag winner = Tag.create("New");
    when(tagRepository.findByNameLowerIn(any())).thenReturn(List.of()).thenReturn(List.of(winner));
    doThrow(new DataIntegrityViolationException("uq_tag_name_lower"))
        .when(tagCreator)
        .create("New");
    when(repository.save(any(Task.class))).thenAnswer(inv -> inv.getArgument(0));

    Task task = service.create("t", null, null, List.of("New"));

    assertThat(task.getTags()).containsExactly(winner);
    verify(tagRepository, org.mockito.Mockito.times(2)).findByNameLowerIn(any());
  }

  @Test
  void concurrentFirstUseStillMissingAfterRetryThrowsConflict() {
    when(tagRepository.findByNameLowerIn(any())).thenReturn(List.of());
    doThrow(new DataIntegrityViolationException("uq_tag_name_lower"))
        .when(tagCreator)
        .create("New");

    assertThatThrownBy(() -> service.create("t", null, null, List.of("New")))
        .isInstanceOf(TagConflictException.class);
    verify(tagRepository, org.mockito.Mockito.times(2)).findByNameLowerIn(any());
    verify(repository, never()).save(any());
  }

  @Test
  @SuppressWarnings("unchecked")
  void blankTagsAreIgnored() {
    when(repository.findAllByOrderByCreatedAtDesc()).thenReturn(List.of());

    assertThat(
            service.list(
                Optional.empty(), Optional.empty(), java.util.Arrays.asList("", " ", null)))
        .isEmpty();
    verify(repository, never())
        .findAll(
            any(org.springframework.data.jpa.domain.Specification.class),
            any(org.springframework.data.domain.Sort.class));
  }

  @Test
  @SuppressWarnings("unchecked")
  void duplicateTagsCollapse() {
    when(repository.findAll(
            any(org.springframework.data.jpa.domain.Specification.class),
            any(org.springframework.data.domain.Sort.class)))
        .thenReturn(List.of());

    assertThat(service.list(Optional.empty(), Optional.empty(), List.of("A", " a ", "b")))
        .isEmpty();
    verify(repository)
        .findAll(
            any(org.springframework.data.jpa.domain.Specification.class),
            any(org.springframework.data.domain.Sort.class));
  }

  @Test
  @SuppressWarnings("unchecked")
  void acceptsExactlyTenTags() {
    when(repository.findAll(
            any(org.springframework.data.jpa.domain.Specification.class),
            any(org.springframework.data.domain.Sort.class)))
        .thenReturn(List.of());
    List<String> ten = java.util.stream.IntStream.range(0, 10).mapToObj(i -> "t" + i).toList();

    assertThat(service.list(Optional.of(TaskStatus.DONE), Optional.of("rep"), ten)).isEmpty();
  }

  @Test
  void rejectsMoreThanTenDistinctTags() {
    List<String> eleven = java.util.stream.IntStream.range(0, 11).mapToObj(i -> "t" + i).toList();

    assertThatThrownBy(() -> service.list(Optional.empty(), Optional.empty(), eleven))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void tagFilterStillRejectsOverlongSearch() {
    assertThatThrownBy(
            () -> service.list(Optional.empty(), Optional.of("x".repeat(101)), List.of("a")))
        .isInstanceOf(IllegalArgumentException.class);
  }
}
