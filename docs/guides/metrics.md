# Metrics: is the agentic SDLC working?

`agent-metrics.yml` runs every Monday and posts a report to the **Agent metrics** issue (also
on demand: *Actions, Agent metrics, Run workflow*). It is computed by
`tools/metrics/agent-metrics.sh` from GitHub data only, with no LLM involved.

## Agent outcome metrics

| Metric | Definition | Healthy | Warning sign |
|---|---|---|---|
| Agent PRs opened | PRs from `claude/*` branches created in the window | grows with adoption | |
| Merge rate | merged / (merged + closed unmerged) | above 70% | below 50%: specs too vague or agent misconfigured |
| Median hours open to merge | creation to merge, merged PRs only | falling | rising: review is the bottleneck |
| Hand-offs | agent PRs labelled `needs-human` | few, with varied causes | the same cause repeatedly |
| CI-fixer commits | `[ci-fix]` commits | low | high: the implementer is not running `./mvnw verify` |
| Agent run failures | failed or timed-out runs per agent workflow | near zero | token, rate-limit or tooling problem |

Also worth tracking by hand each month: **rework rate** (agent PRs needing follow-up fixes
within two weeks) and **escaped defects** (bugs traced to agent PRs after release).

## Gate decisions (shadow)

The report ends with a **Gate decisions (shadow)** section (spec 016). For merged and closed
`claude/*` PRs in the window that carry a "Gate decision (shadow)" comment, it counts decisions
by type (`approve`, `request-changes`, `escalate`) and how many agreed with what people did:

- `approve` agreed: a person merged the PR and no commit followed the decision comment.
- `request-changes` or `escalate` agreed: a commit followed the comment, the PR is labelled
  `needs-human`, or it was closed unmerged.

Open PRs and PRs without a shadow comment are ignored. With no shadow decisions in the window
the section shows `n/a`. The decision is read from the comment text, so a comment without a
recognisable decision is not counted.

## Delivery metrics (DORA-style)

| Metric | Source |
|---|---|
| Deployment frequency | Successful deployments per environment (GitHub Deployments, recorded by `deploy.yml`) |
| Change failure rate | Failed deployments / all deployments |
| Lead time for changes | Issue opened to production deploy; PR open-to-merge is the agent-influenced part |
| Time to restore | Incident issue opened to closed ([../runbooks/incident.md](../runbooks/incident.md)) |

## Using the numbers

- Compare **before and after** adopting each phase of the [rollout guide](rollout-guide.md).
- Never use them to rank people. They measure the system: specs, prompts, gates and review.
- Pair every speed metric with a quality metric (merge rate with escaped defects, for example).
