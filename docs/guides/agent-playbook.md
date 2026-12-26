# Agent playbook

Each agent is one Markdown file in `.claude/agents/` (its role and instructions) plus, if it
runs in CI, one workflow in `.github/workflows/agent-*.yml` (when it runs and what it may do).
All agents share `CLAUDE.md`. The roster and its limits are summarised in `AGENTS.md`.

## Roster

| Agent | Workflow | Trigger | Token permissions | Allowed commands (summary) |
|---|---|---|---|---|
| triage | `agent-triage.yml` | issue opened by a trusted author or by the ops agent (`claude[bot]`) | issues: write | `gh issue view/edit/comment/list`, `gh label list` |
| spec-writer | `agent-spec.yml` | label `agent:spec` | contents, issues, PRs: write | edit files, `git add specs/*`, push `claude/*`, `gh pr create` |
| implementer | `agent-implement.yml` | label `agent:implement` | contents, issues, PRs: write | edit files, `./mvnw`, `npm --prefix web`, push `claude/*`, `gh pr create` |
| reviewer (+ test-engineer, security-reviewer as subagents) | `agent-review.yml` | PR opened, updated or ready | PRs: write; contents: read | read code, `gh pr view/diff/comment`, inline comments |
| ci-fixer | `agent-ci-fixer.yml` | CI failed on a `claude/*` PR | contents, issues, PRs: write; actions: read | edit files, `./mvnw`, `gh run view`, push `claude/*` |
| docs-writer | `agent-docs.yml` | PR merged to `main` | contents, PRs: write | edit files, push `claude/docs-*`, `gh pr create` |
| release-manager | `agent-release-notes.yml` | release-please PR opened or updated | PRs: write | `git log/tag/show`, `gh pr view/comment` |
| ops-investigator | `agent-ops.yml` | daily, or run manually with a question | issues: write; actions: read | reads `ops-context/` files collected beforehand; `gh run view`, `gh issue create/comment`. No network, no secrets |
| gatekeeper | `gate-spec.yml`, `gate-merge.yml` | only when that gate is `shadow` or `agent`, after the fixed rules pass | read only | reads the PR and answers; a script acts on the answer |
| (interactive) | `agent-mention.yml` | `@claude` in a comment by a trusted author | contents, issues, PRs: write | edit files, `./mvnw`, push `claude/*` |

What none of them can do, whatever they are told: push to `main`, force-push, merge, approve,
run a deploy or `terraform apply`, read or set secrets, or edit `.github/`, `.claude/`,
`infra/`, `config/`, `CLAUDE.md`, `AGENTS.md`. These are blocked by `.claude/settings.json`
deny rules **and** by the hooks, and the workflow tokens lack the permissions anyway.

## How one agent run is put together

```text
workflow trigger (event + if: kill switch, trusted author, label)
  -> job permissions (minimal GITHUB_TOKEN scopes, plus id-token for the Claude App token)
  -> anthropics/claude-code-action (pinned by commit SHA)
       --agent <name>                 role prompt from .claude/agents/<name>.md
       --allowedTools "..."           exact commands this run may use
       .claude/settings.json          deny rules + hooks, loaded automatically
       CLAUDE.md                      project rules, loaded automatically
  -> output: a comment, a label, a branch, a PR. Never a merge or a deploy.
```

## Tuning an agent

1. **Behaviour** (what it writes, how it decides): edit its file in `.claude/agents/`.
   Keep instructions short and concrete; give examples of good output.
2. **Capabilities** (which commands): edit `--allowedTools` in its workflow. Add the narrowest
   pattern that works, such as `Bash(gh pr view *)` and never `Bash`.
3. **Hard limits** (what must never happen): add a case to `.claude/hooks/guard-bash.sh` or
   `protect-paths.sh` **and a test** to `.claude/hooks/test-hooks.sh`. CI runs those tests.
4. **Cost and time**: each job has `timeout-minutes`; lower it for agents that should be quick.

All four live in human-owned paths, so changes need a CODEOWNER's review, and the hooks stop
an agent from making them.

## Adding an agent

1. Create `.claude/agents/<name>.md` with front matter (`name`, `description`, `tools`,
   `model: inherit`) and the role instructions. List only the tools it needs.
2. Create `.github/workflows/agent-<name>.yml` by copying the closest existing one. Keep:
   - `if: vars.AGENTS_ENABLED == 'true'` and a trusted-author or label condition;
   - job-level `permissions:` with only what it needs, plus `id-token: write`;
   - `timeout-minutes`, a `concurrency` group, and the SHA-pinned action;
   - `claude_args: --agent <name> --allowedTools "..."`.
3. Add it to `AGENTS.md`, this playbook and the metrics script's workflow list
   (`tools/metrics/agent-metrics.sh`).
4. Try it on a throwaway issue before relying on it.

## Hand-offs

An agent that cannot finish **stops, explains in a comment and adds `needs-human`**. The
ci-fixer does this after three `[ci-fix]` commits. Filter issues and PRs by `needs-human`
daily; each one is a person's job now. Recurring hand-offs for the same reason mean an agent's
instructions or a spec template needs improving.

## Prompt-injection hygiene

Issue and PR text is untrusted input. The controls that matter are not in the prompt:

- only trusted authors (owner, member, collaborator) can trigger agents;
- tool allow-lists and hooks bound what a manipulated agent could do;
- agents hold no deploy, cloud or secret-management credentials;
- every change still passes CI and a human merge.
