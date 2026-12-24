# Spec 015: Gate modes 1/5: flag and gatekeeper identity (no behaviour change)

| | |
|---|---|
| Issue | #74 (first of five; analysis in `docs/proposal/gate-mode-flag-analysis.md`) |
| Status | Draft |
| Author | Spec agent |

## Problem

The three human gates (spec, merge, production deploy) are hard-wired to people. Before any gate can be handed to an agent, the repo needs the mode flag, a tested way to resolve the effective mode per gate, and proof that the separate decider identity (GitHub App `taskflow-gatekeeper`, App ID 6378100) can authenticate. This slice adds only those three things. No existing workflow reads the flag, so nothing behaves differently.

## Acceptance criteria

Gates are `spec`, `merge`, `deploy`. Modes are `human`, `shadow`, `agent`. An empty or unset value counts as "not set".

- **AC1**: Given `GATE_MODE_<GATE>` is set to a valid mode, when the mode is resolved for that gate, then that override is the result, whatever `GATE_MODE` says.
- **AC2**: Given the override is empty or unset and `GATE_MODE` is valid, when resolved, then `GATE_MODE` is the result.
- **AC3**: Given neither is set, when resolved, then the result is `human`.
- **AC4**: Given an unknown gate name, or a set value that is not one of the three modes (for example `AGENT` or `true`), when resolved, then the resolver exits non-zero with a message on stderr and prints no mode. It never falls back to a more autonomous mode.
- **AC5**: Given Terraform variable `gate_mode` is not set, then it is `human`. Given a value outside the three modes, then `terraform validate`/`plan` fails. The same holds for each override `gate_mode_spec`, `gate_mode_merge`, `gate_mode_deploy`, whose default is `""` (meaning "not set") and which also accept `""`.
- **AC6**: Given an applied plan, then Actions variables `GATE_MODE`, `GATE_MODE_SPEC`, `GATE_MODE_MERGE`, `GATE_MODE_DEPLOY` and `GATEKEEPER_APP_ID` exist, with values from the Terraform variables. `gatekeeper_app_id` must be a numeric string (validated); its value for this repo is `6378100`.
- **AC7**: Given the "Gatekeeper check" workflow, when it is started manually (`workflow_dispatch` only), then it mints a token with `actions/create-github-app-token` from `GATEKEEPER_APP_ID` and `GATEKEEPER_PRIVATE_KEY`, uses it for read-only calls (the repo and its open pull requests), and prints the app slug, the repo name and the three effective modes to the job summary.
- **AC8**: Given the Gatekeeper check workflow, then it requests only `contents: read` for `GITHUB_TOKEN`, makes no write call (no pull request, label, comment or other POST/PUT/PATCH/DELETE API commands), and never prints the token.
- **AC9**: Given the flag is `human` (or unset), then no existing workflow file under `.github/workflows/` is changed except `ci.yml` (to run the new test and shellcheck the new scripts), and `./mvnw verify` is unchanged.

## Design

All paths here are human-owned (`infra/`, `.github/`), so the maintainer implements them in their own PRs; the implementer agent must not attempt them. The spec only fixes the contract.

- **Resolver**: `tools/gates/resolve-mode.sh <gate>`. Reads env `GATE_MODE` and `GATE_MODE_<GATE upper-case>`. Prints one mode to stdout. Pure bash, no network. Exit codes: 0 ok, 2 invalid input.
- **Composite action** `.github/actions/gate-mode/action.yml`: input `gate`, output `mode`; a single step calls the script with the repository variables (`vars.*`) passed as env. Later slices (2/5 to 5/5) reuse it.
- **Tests**: `tools/gates/test-resolve-mode.sh` (plain bash, table of env to expected output and exit code, same style as `.claude/hooks/test-hooks.sh`). Run it in `ci.yml` next to the hook tests and add `tools/gates/*.sh` to the existing shellcheck line.
- **Terraform**: variables in `infra/variables.tf` (`gate_mode`, `gate_mode_spec|merge|deploy`, `gatekeeper_app_id`) with `validation` blocks; pass them through `infra/main.tf` into `infra/modules/github` and add the five entries to `local.variables`. Add them to `terraform.tfvars.example`. The private key is already the Actions secret `GATEKEEPER_PRIVATE_KEY` and is not managed here.
- **Workflow** `.github/workflows/gatekeeper-check.yml`: `workflow_dispatch`, `permissions: contents: read`. It does not check `AGENTS_ENABLED` (it is an identity check, not an agent). Steps: create the token (scoped to this repo), call the repo and open-PR read endpoints with `GH_TOKEN` set to it, then write the summary.
- No Java, DTO, Flyway or UI change. Hooks, deny rules and `CLAUDE.md` stay unchanged.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 to AC4 | Bash table test (runs in CI) | `tools/gates/test-resolve-mode.sh` (cases: override wins, empty override, all unset, bad mode, bad gate, wrong case) |
| AC5 | `terraform validate` plus a plan with bad values, in the existing `iac.yml` | `infra/` validation blocks |
| AC6 | `terraform plan` review in the maintainer PR; after apply, list the Actions variables | manual, recorded in the PR |
| AC7 | Manual dispatch after merge; the job summary shows slug and modes | `gatekeeper-check.yml` run |
| AC8 | Static text check that fails on write verbs or broader permissions | `tools/gates/test-gatekeeper-check-readonly.sh` (run in CI) |
| AC9 | PR diff review; CI green | PR checklist |

## Out of scope

- Any workflow reading the mode (slices 2/5 to 5/5), the `gatekeeper` agent definition, the merge policy script, ruleset `bypass_actors`, production reviewer changes, caps, circuit breaker, metrics, and docs/ADR 0009.
- Creating the GitHub App or its secret (done by the owner).
- Making any mode other than `human` do anything.

## Risks and open questions

- The Maven gates do not cover this slice; the Bash tests and `iac.yml` are the only automation. Reviewer to confirm that is acceptable.
- `GATEKEEPER_APP_ID` is not secret, so it is an Actions variable; confirm Terraform (not a manual setting) should own it.
- Invalid values fail closed (AC4): a typo breaks later gate workflows rather than silently choosing `human`. Reviewer to decide whether later slices should instead fall back to `human` with a warning.
- Unset overrides are written as empty-string variables; the alternative is to skip creating them. Chosen for simpler Terraform.
- AC8 is a text check, not proof of runtime permissions; the App's own permissions are set in GitHub settings.
