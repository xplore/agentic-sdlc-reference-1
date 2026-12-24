package dev.agenticsdlc.taskflow.application;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import dev.agenticsdlc.taskflow.domain.Tag;
import dev.agenticsdlc.taskflow.domain.TagColor;
import dev.agenticsdlc.taskflow.domain.TagNotFoundException;
import dev.agenticsdlc.taskflow.persistence.TagRepository;
import dev.agenticsdlc.taskflow.persistence.TagRepository.TagUsage;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.test.util.ReflectionTestUtils;

@ExtendWith(MockitoExtension.class)
class TagServiceTest {

  @Mock private TagRepository tagRepository;
  private TagService service;

  @BeforeEach
  void setUp() {
    service = new TagService(tagRepository);
  }

  private static Tag tag(long id, String name) {
    Tag tag = Tag.create(name);
    ReflectionTestUtils.setField(tag, "id", id);
    return tag;
  }

  private static TagUsage usage(long id, String name, long count) {
    return new TagUsage() {
      public Long getId() {
        return id;
      }

      public String getName() {
        return name;
      }

      public Long getTaskCount() {
        return count;
      }

      public TagColor getColor() {
        return TagColor.BLUE;
      }
    };
  }

  @Test
  void listMapsUsage() {
    when(tagRepository.findAllWithTaskCount()).thenReturn(List.of(usage(1, "api", 2)));
    assertThat(service.list()).containsExactly(new TagSummary(1, "api", 2, "blue"));
  }

  @Test
  void renameChangesNameTrimmed() {
    Tag tag = tag(1, "api");
    when(tagRepository.findById(1L)).thenReturn(Optional.of(tag));
    when(tagRepository.findByNameIgnoreCase("Server")).thenReturn(Optional.empty());
    when(tagRepository.findUsageById(1L)).thenReturn(Optional.of(usage(1, "Server", 3)));

    TagSummary result = service.rename(1, " Server ");

    assertThat(tag.getName()).isEqualTo("Server");
    assertThat(result).isEqualTo(new TagSummary(1, "Server", 3, "blue"));
    verify(tagRepository).saveAndFlush(tag);
  }

  @Test
  void renameCaseOnlyChangeAllowed() {
    Tag tag = tag(1, "backend");
    when(tagRepository.findById(1L)).thenReturn(Optional.of(tag));
    when(tagRepository.findByNameIgnoreCase("Backend")).thenReturn(Optional.of(tag));
    when(tagRepository.findUsageById(1L)).thenReturn(Optional.of(usage(1, "Backend", 0)));

    service.rename(1, "Backend");

    assertThat(tag.getName()).isEqualTo("Backend");
  }

  @Test
  void renameKeepsColour() {
    Tag tag = tag(1, "api");
    TagColor before = tag.getColor();
    when(tagRepository.findById(1L)).thenReturn(Optional.of(tag));
    when(tagRepository.findByNameIgnoreCase("zzz")).thenReturn(Optional.empty());
    when(tagRepository.findUsageById(1L)).thenReturn(Optional.of(usage(1, "zzz", 0)));

    service.rename(1, "zzz");

    assertThat(tag.getColor()).isEqualTo(before);
  }

  @Test
  void changeColorStoresColour() {
    Tag tag = tag(1, "api");
    when(tagRepository.findById(1L)).thenReturn(Optional.of(tag));
    when(tagRepository.findUsageById(1L)).thenReturn(Optional.of(usage(1, "api", 0)));

    service.changeColor(1, "teal");

    assertThat(tag.getColor()).isEqualTo(TagColor.TEAL);
    verify(tagRepository).saveAndFlush(tag);
  }

  @Test
  void changeColorRejectsInvalidBeforeLoading() {
    assertThatThrownBy(() -> service.changeColor(1, "Blue"))
        .isInstanceOf(IllegalArgumentException.class);
    verifyNoInteractions(tagRepository);
  }

  @Test
  void changeColorUnknownTagThrows() {
    when(tagRepository.findById(9L)).thenReturn(Optional.empty());
    assertThatThrownBy(() -> service.changeColor(9, "teal"))
        .isInstanceOf(TagNotFoundException.class);
  }

  @Test
  void renameToSameNameAllowed() {
    Tag tag = tag(1, "api");
    when(tagRepository.findById(1L)).thenReturn(Optional.of(tag));
    when(tagRepository.findByNameIgnoreCase("api")).thenReturn(Optional.of(tag));
    when(tagRepository.findUsageById(1L)).thenReturn(Optional.of(usage(1, "api", 0)));

    service.rename(1, "api");

    assertThat(tag.getName()).isEqualTo("api");
  }

  @Test
  void renameToOtherTagsNameConflicts() {
    Tag api = tag(1, "api");
    when(tagRepository.findById(1L)).thenReturn(Optional.of(api));
    when(tagRepository.findByNameIgnoreCase("BACKEND")).thenReturn(Optional.of(tag(2, "Backend")));

    assertThatThrownBy(() -> service.rename(1, "BACKEND")).isInstanceOf(TagConflictException.class);
    assertThat(api.getName()).isEqualTo("api");
  }

  @Test
  void renameTranslatesIntegrityViolationToConflict() {
    Tag tag = tag(1, "api");
    when(tagRepository.findById(1L)).thenReturn(Optional.of(tag));
    when(tagRepository.findByNameIgnoreCase("x")).thenReturn(Optional.empty());
    doThrow(new DataIntegrityViolationException("dup")).when(tagRepository).saveAndFlush(any());

    assertThatThrownBy(() -> service.rename(1, "x")).isInstanceOf(TagConflictException.class);
  }

  @Test
  void renameInvalidNameIsRejected() {
    assertThatThrownBy(() -> service.rename(1, " ")).isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void renameUnknownThrowsNotFound() {
    when(tagRepository.findById(9L)).thenReturn(Optional.empty());
    assertThatThrownBy(() -> service.rename(9, "x")).isInstanceOf(TagNotFoundException.class);
  }

  @Test
  void deleteUnknownThrowsNotFound() {
    when(tagRepository.existsById(9L)).thenReturn(false);
    assertThatThrownBy(() -> service.delete(9)).isInstanceOf(TagNotFoundException.class);
  }

  @Test
  void deleteRemovesTag() {
    when(tagRepository.existsById(1L)).thenReturn(true);
    service.delete(1);
    verify(tagRepository).deleteById(1L);
  }

  @Test
  void overlongPrefixReturnsEmptyWithoutQuery() {
    assertThat(service.suggest("x".repeat(31))).isEmpty();
    verifyNoInteractions(tagRepository);
  }

  @Test
  void suggestQueriesWithPatternAndLimitTen() {
    when(tagRepository.searchByPrefix(
            org.mockito.ArgumentMatchers.eq("ba%"),
            org.mockito.ArgumentMatchers.eq(org.springframework.data.domain.PageRequest.of(0, 10))))
        .thenReturn(List.of());
    assertThat(service.suggest(" BA ")).isEmpty();
  }
}
