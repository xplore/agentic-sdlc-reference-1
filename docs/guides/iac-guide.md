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
| `require_environment_approval` | `true` | Whether production deploys and applies also wait for a reviewer in GitHub. This repo sets `false` in `iac.yml` |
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

- Render's free Postgres expires after 30 days. Replace it with [rebuild-infra.md](../runbooks/rebuild-infra.md) (data is lost).
- Free services sleep after 15 idle minutes; the first request then takes about 3 minutes,
  which the smoke test tolerates.
- One free database is shared by staging and production through separate schemas
  (`DB_SCHEMA`). On a paid plan, give each environment its own instance.
- **A free web service can't be updated in place, only replaced.** The Render provider sends
  `maintenance_mode` with every service update, and Render accepts that only on paid plans
  ("maintenance mode can only be configured for non-free tier services"). So any change to the
  app's environment variables **replaces** the service: it is deleted and created again, which
  means a minute or two of downtime and possibly a new URL. Terraform then writes the new service
  id and URL to the Actions variables, so the deploy workflow follows without changes. After
  a replacement, deploy the current release again (the new service starts from `:latest`).
  A change to another service setting would still fail; force a replacement with
  `-replace='module.render.render_web_service.app["staging"]'` (bootstrap passes arguments
  through to `terraform plan`). On a paid plan, remove `terraform_data.app_config` and its
  `replace_triggered_by`.
