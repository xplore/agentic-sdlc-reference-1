package dev.agenticsdlc.taskflow.architecture;

import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;
import static com.tngtech.archunit.library.Architectures.layeredArchitecture;

import com.tngtech.archunit.core.importer.ImportOption;
import com.tngtech.archunit.junit.AnalyzeClasses;
import com.tngtech.archunit.junit.ArchTest;
import com.tngtech.archunit.lang.ArchRule;

/**
 * Executable architecture rules. These are the guardrails that keep agent-written code inside the
 * intended design: a violation fails the build, so it cannot be merged.
 */
@AnalyzeClasses(
    packages = "dev.agenticsdlc.taskflow",
    importOptions = ImportOption.DoNotIncludeTests.class)
class ArchitectureTest {

  @ArchTest
  static final ArchRule LAYERS =
      layeredArchitecture()
          .consideringOnlyDependenciesInLayers()
          .layer("Web")
          .definedBy("dev.agenticsdlc.taskflow.web..")
          .layer("Application")
          .definedBy("dev.agenticsdlc.taskflow.application..")
          .layer("Persistence")
          .definedBy("dev.agenticsdlc.taskflow.persistence..")
          .layer("Domain")
          .definedBy("dev.agenticsdlc.taskflow.domain..")
          .whereLayer("Web")
          .mayNotBeAccessedByAnyLayer()
          .whereLayer("Application")
          .mayOnlyBeAccessedByLayers("Web")
          .whereLayer("Persistence")
          .mayOnlyBeAccessedByLayers("Application");

  @ArchTest
  static final ArchRule DOMAIN_IS_FRAMEWORK_FREE =
      noClasses()
          .that()
          .resideInAPackage("dev.agenticsdlc.taskflow.domain..")
          .should()
          .dependOnClassesThat()
          .resideInAnyPackage(
              "org.springframework..",
              "dev.agenticsdlc.taskflow.web..",
              "dev.agenticsdlc.taskflow.persistence..",
              "dev.agenticsdlc.taskflow.application..")
          .because("the domain model must not depend on Spring or outer layers");

  @ArchTest
  static final ArchRule NO_FIELD_INJECTION =
      noClasses()
          .should()
          .dependOnClassesThat()
          .haveFullyQualifiedName("org.springframework.beans.factory.annotation.Autowired")
          .because("use constructor injection so dependencies are explicit and testable");

  @ArchTest
  static final ArchRule NO_SYSTEM_OUT =
      noClasses()
          .should()
          .accessClassesThat()
          .haveFullyQualifiedName("java.io.PrintStream")
          .because("use a logger, not System.out");
}
