# ADR 0003: Agent permission model: least privilege, defence in depth

Status: Accepted

## Context

Agents act on untrusted input (issue and PR text) and can be manipulated or simply wrong.
Prompt instructions alone are not a security boundary.

## Decision

Each agent is one role with one trigger and the minimum capability, enforced in layers:

1. role instructions (`.claude/agents/`) and project rules (`CLAUDE.md`);
2. a per-workflow tool allow-list (`--allowedTools`), with exact command patterns;
3. deny rules and hooks (`.claude/settings.json`, `.claude/hooks/`) that hard-block pushes to
   `main`, merges, approvals, deploys, `terraform apply`, secret access and guardrail edits,
   tested in CI;
4. minimal workflow token permissions, and no deploy, cloud or secret-management credentials;
5. platform controls (CODEOWNERS, rulesets, environments) or compensating controls;
6. three human gates; and a kill switch (`AGENTS_ENABLED`).

Only trusted authors (owner, member, collaborator) can trigger agents. Agents that need
external data get it from a deterministic step, never with a secret of their own.

## Consequences

- Positive: a failure in one layer is caught by the next; the blast radius of a manipulated
  agent is a comment or a branch, never production.
- Negative: adding a capability means touching several files (allow-list, hooks, tests).
  This friction is intended, and those files are CODEOWNER-reviewed.

## Alternatives considered

- One general-purpose agent with broad permissions: simpler but unbounded.
- Running agents only locally: loses the audit trail and event-driven automation.
