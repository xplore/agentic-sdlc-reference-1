# ADR 0001: Spec-driven development: no spec, no code

Status: Accepted

## Context

Coding agents are fast and literal. Given a vague request they confidently build the wrong
thing, and reviewing a large diff for intent is slow. The cheapest place to correct direction
is before code exists.

## Decision

Every change starts with a spec in `specs/NNN-*.md` (template `000-template.md`) holding
testable acceptance criteria, a design, out-of-scope items and risks. A person merges the spec
(Gate 1) before the implementer may start; the implementer refuses without one. Each
acceptance criterion maps to at least one named test.

## Consequences

- Positive: reviews compare code against an agreed contract; agents get the best possible
  prompt; specs document *why* for future readers.
- Positive: tests are traceable to requirements.
- Negative: overhead for trivial fixes. Mitigation: very small specs are fine; typo-level
  changes may be done by people without a spec.

## Alternatives considered

- Issue text as the prompt: too ambiguous, no review point before code.
- Full design documents: too heavy for small, frequent changes.
