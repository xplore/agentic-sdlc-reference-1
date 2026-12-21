# ADR 0006: Terraform for GitHub governance, hosting and monitoring

Status: Accepted

## Context

The controls that keep agents safe (repository settings, variables like the kill switch,
environments, rulesets) and the runtime (Render, Sentry) must be reproducible, reviewable and
auditable. Settings changed by hand drift silently.

## Decision

Terraform in `infra/` manages GitHub (integrations/github), Render (render-oss/render) and
Sentry (jianyuan/sentry). State is in HCP Terraform (free, local execution). Changes go through
PRs with the plan posted by `iac.yml`; only `PROD_APPROVERS` can apply. A one-time
`make bootstrap` stores secrets and runs the first apply. One variable, `repo_is_public`,
switches between compensating controls and platform-enforced protections.

## Consequences

- Positive: governance is code, reviewed like code; the environment can be rebuilt by an apply.
- Negative: provider coverage limits what can be managed (for example, the Claude GitHub App
  installation and account creation stay manual).

## Alternatives considered

- Manual configuration with a checklist: drifts and leaves no review trail.
- Pulumi in Java: viable, but Terraform is the industry default and has the needed providers.
