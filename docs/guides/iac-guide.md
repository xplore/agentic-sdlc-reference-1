# Infrastructure as code guide

Terraform in `infra/` owns everything outside the code. Nothing is configured by clicking,
except the one-time account creation in [accounts.md](accounts.md).

![Infrastructure as code flow](../architecture/rendered/05-infrastructure-as-code.png)

## What Terraform manages

| Module | Resources |
|---|---|
| `modules/github` | Repository settings, vulnerability alerts, workflow token defaults, labels, Actions variables (kill switch, approvers, deploy targets), environments; a ruleset and environment reviewers when public |
| `modules/render` | GHCR registry credential, one free Postgres (a schema per environment), staging and production web services with their environment variables |
| `modules/sentry` | Sentry project with default alert rules; its DSN flows into Render |

State lives in HCP Terraform (free, *Local* execution mode). Terraform runs in GitHub Actions
(`iac.yml`) or, once, on your laptop (`make bootstrap`).

## Making a change

1. Branch, edit `infra/`, and run locally if you can:
   `terraform fmt -recursive && terraform validate && tflint --recursive`.
2. Open a PR. `iac.yml` runs format, validate and tflint, then posts the **plan** as a comment.
3. A CODEOWNER reads the plan (not just the diff) and merges.
4. On `main`, `iac.yml` applies, but only when the person who triggered it is in
   `PROD_APPROVERS`.

Agents cannot do any of this: `infra/` is a protected path, and `terraform apply` is blocked.

## Variables

| Variable | Default | Meaning |
|---|---|---|
| `repo_is_public` | `false` | Makes the repo public and switches on platform-enforced protections |
| `prod_approvers` | bootstrap user | Who can deploy to production and apply infrastructure |
| `agents_enabled` | `true` | Default value of the `AGENTS_ENABLED` kill switch |
| `enable_sentry` | `true` | Create the Sentry project and inject its DSN |
| `otlp_endpoint`, `otlp_headers` | empty | Optional OpenTelemetry export (Grafana Cloud) |
| `render_region` | `oregon` | Render region |

Set them as HCP workspace variables (mark secrets *sensitive*) or `TF_VAR_*` environment
variables. Never commit a `.tfvars` file with real values.

## Rebuilding the environment

See [../runbooks/rebuild-infra.md](../runbooks/rebuild-infra.md). In short: `terraform apply`
recreates anything missing, and the next deploy re-runs Flyway migrations on an empty database.

## Free-tier notes

- Render's free Postgres expires after 30 days. Re-apply to recreate it (data is lost).
- Free services sleep after 15 idle minutes; the first request then takes about a minute,
  which the smoke test tolerates.
- One free database is shared by staging and production through separate schemas
  (`DB_SCHEMA`). On a paid plan, give each environment its own instance.
