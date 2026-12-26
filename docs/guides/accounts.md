# Accounts, tokens and first-time setup

Everything here is free. You do this **once**, on your laptop, in about an hour.
Tokens go only into GitHub Actions secrets (via `make bootstrap`) and, if you choose, a private
config file on your laptop outside the repo. Never paste a token into an issue, a PR, a chat or
a file in the repo.

## 1. Accounts

| # | Service | Needed? | Plan | What to do |
|---|---|---|---|---|
| 1 | **GitHub** | Yes | Free | You already have the repo. Install the Claude GitHub App (step 2). |
| 2 | **Claude** | Yes | Your Pro or Max subscription | No API key needed: agents use a subscription token (step 2). |
| 3 | **HCP Terraform** (app.terraform.io) | Yes | Free | Create an organization and a workspace named `agentic-sdlc-reference-1`. In the workspace's *Settings, General*, set **Execution Mode: Local** (HCP stores state only). |
| 4 | **Render** (render.com) | Yes | Free (Hobby) | Sign up. Note your workspace/owner id (`usr-...` or `tea-...`, shown in the dashboard URL and in *Account settings*). |
| 5 | **Sentry** (sentry.io) | Recommended | Developer (free) | Sign up; note the organization slug, team slug and **data region** (US or EU: *Organization settings, General*). `make bootstrap` asks for the region; EU organizations use `https://de.sentry.io/api/`. |
| 6 | **SonarCloud** (sonarcloud.io) | Recommended | Free for public repos | Sign in with GitHub, import the repo, keep automatic analysis on. If you imported it while the repo was private, make the project public there too (*Administration, Permissions*): it doesn't follow GitHub. |
| 7 | **Grafana Cloud** | Optional | Free | Only for traces and metrics dashboards. Note the OTLP endpoint and an access token. |

## 2. Connect Claude to the repository

1. Install the Claude Code CLI on your laptop and sign in with your subscription.
2. In the repo folder, run `claude` and then `/install-github-app`. It installs the
   **Claude GitHub App** on this repository. Agents act as that app, so their pull requests
   trigger CI like a person's would.
3. Run `claude setup-token`. It prints a long-lived token tied to your subscription. Keep the
   terminal open: `make bootstrap` will ask for it as `CLAUDE_CODE_OAUTH_TOKEN`.

> Agent runs count against your subscription's usage limits. The `AGENTS_ENABLED` variable
> (see [../runbooks/agents-kill-switch.md](../runbooks/agents-kill-switch.md)) turns them all off.

## 3. Tokens to create

Create each token with the **smallest scope and shortest expiry** you are comfortable with
(90 days is a good default; see [../runbooks/rotate-tokens.md](../runbooks/rotate-tokens.md)).

| Secret name | Create it at | Scope |
|---|---|---|
| `CLAUDE_CODE_OAUTH_TOKEN` | `claude setup-token` | Your Claude subscription |
| `TF_API_TOKEN` | HCP Terraform, *User settings, Tokens* (or a team token) | Your HCP organization |
| `TF_GITHUB_TOKEN` | GitHub, *Settings, Developer settings, Fine-grained tokens* | **Only this repo.** Administration, Environments, Variables, Issues, Contents: read and write |
| `GHCR_READ_TOKEN` | GitHub, *Developer settings, Tokens (classic)* | `read:packages` only. Render uses it to pull the image. (GHCR does not accept fine-grained tokens.) |
| `RELEASE_PLEASE_TOKEN` | GitHub, *Fine-grained tokens* | **Only this repo.** Contents, Pull requests, Issues: read and write |
| `RENDER_API_KEY` | Render, *Account settings, API keys* | Your Render workspace |
| `SENTRY_AUTH_TOKEN` | Sentry, *Settings, Account, Personal Tokens* (a **personal** token, not an Organization token, which cannot create projects) | `project:admin`, `project:read`, `org:read`, `team:read` (Terraform only) |
| `SENTRY_READ_TOKEN` (optional) | Sentry, *Settings, Auth tokens* | `event:read`, `project:read`, `org:read`. Read by the ops data-collection step, never by an agent |

Why a separate `RELEASE_PLEASE_TOKEN`? GitHub Actions in this repo may not create or approve
pull requests (a deliberate setting: an Actions approval must never count as a human review),
and PRs opened with the built-in token do not trigger CI. Until you add it, releases are
skipped with a notice; nothing fails.

## 4. Run the bootstrap

Prerequisites on your laptop: `gh` (logged in as a repo admin: `gh auth login`),
`terraform` 1.10 or newer, `jq`, JDK 21, Docker.

```bash
make bootstrap
```

On Windows without `make`, run the same script from Git Bash: `bash infra/bootstrap.sh`
(install the tools with `winget install GitHub.cli Hashicorp.Terraform jqlang.jq`, then open a
new Git Bash window).

### Optional: a config file, so it doesn't ask every time

The script can read the tokens and settings from a file instead of asking for them:

```bash
mkdir -p ~/.config/agentic-sdlc
cp infra/bootstrap.env.example ~/.config/agentic-sdlc/bootstrap.env
chmod 600 ~/.config/agentic-sdlc/bootstrap.env    # macOS/Linux; skip on Windows
```

Fill in the copy (on Windows it is `C:\Users\<you>\.config\agentic-sdlc\bootstrap.env`; edit it
with Notepad or VS Code). Rules:

- **Keep it outside the repository.** It holds live tokens. The default location is in your home
  folder; another one works with `BOOTSTRAP_CONFIG=/path/to/file bash infra/bootstrap.sh`.
- The file is read as `KEY=VALUE` data, never executed. Empty values are asked for.
- A token in the file is **re-saved to GitHub every run**, so rotating a token is: change it in
  the file, re-run the script. A token not in the file is skipped if GitHub already has it.
- Treat the file like a password store: protect your laptop account, and delete the file if
  you no longer need it (the tokens stay in GitHub Actions secrets).

It will:

1. take each token from the config file, or ask for it (hidden input), and store it as a
   GitHub Actions secret;
2. take the non-secret settings (HCP organization and workspace, Render owner id, Sentry
   slugs and region) from the file or ask for them, and store them as Actions variables;
3. run `terraform plan`, show it to you, and apply only if you type `y`.

The apply adopts the repo, creates labels, variables (including `AGENTS_ENABLED=true` and
`PROD_APPROVERS=<you>`), environments, the Render database and services, and the Sentry
project. Terraform prints the staging and production URLs at the end.

## 5. First release

On a brand-new repository there is no image yet, and Render refuses to create a service for an
image it cannot pull. The first `make bootstrap` therefore stops at the two Render web services
with "unable to fetch image". That is expected: make the first release (below), then run
`make bootstrap` again to create the services, then deploy.

1. Merge the release PR that release-please opens on the next push to `main`
   (or push any `feat:`/`fix:` commit to get one). If *Actions, Release* fails with
   "Bad credentials", `RELEASE_PLEASE_TOKEN` is wrong: set it again with
   `gh secret set RELEASE_PLEASE_TOKEN` and re-run the workflow.
2. Watch *Actions, Release*: it builds, signs and publishes the image with an SBOM. On the very
   first release the staging deploy is skipped, because the Render services do not exist yet.
3. Run `make bootstrap` again. Render can now pull the image, so the services are created.
4. Deploy that version to staging, then production: [../runbooks/deploy.md](../runbooks/deploy.md).
   Later releases deploy to staging automatically.
5. **Put a date in your calendar:** Render locks the free database 30 days after it was created.
   Rebuild it before then ([../runbooks/rebuild-infra.md](../runbooks/rebuild-infra.md)). The data is lost.

## 6. Optional: Grafana Cloud

Set two Terraform variables and apply (through a PR, see [iac-guide.md](iac-guide.md)):
`otlp_endpoint` (workspace variable) and `otlp_headers` (sensitive workspace variable, e.g.
`Authorization=Basic <base64 of instance-id:token>`). The services then start with the
OpenTelemetry agent. Details: [observability.md](observability.md).

## 7. If you copy this repo

These values belong to the original owner and are **not** asked for by bootstrap. Change them before the first run:

| Where | Change |
|---|---|
| `.github/CODEOWNERS` | Your GitHub username, or you can't approve anything |
| `infra/variables.tf`: `gatekeeper_app_id`, `gatekeeper_login` | Your own app (below), or an empty login if you don't use one |
| `agent-implement.yml`, `agent-mention.yml`: `taskflow-gatekeeper[bot]` | Your app's login |
| `deploy/Dockerfile`: the `image.source` label | Your repo's URL |
| `iac.yml`: `TF_VAR_require_environment_approval` | Remove the line if you want an approval click before production |

## 8. Optional: the gatekeeper app

It adds `agent:implement` when a spec merges, and it is needed before any gate can be `shadow` or `agent`.
Without it, *Spec merged* fails after each spec merge and you add the label by hand.

1. *GitHub, Settings, Developer settings, GitHub Apps, New.* No webhook. Repository permissions: Contents, Pull requests
   and Issues: read and write. Add Actions: read and write only before the deploy gate becomes `agent`. **Never Workflows.**
2. Install it on this repository only. Generate a private key and store it without opening it in a chat:
   `gh secret set GATEKEEPER_PRIVATE_KEY < key.pem`, then delete the file.
3. Set the App ID and login (section 7), apply, and run *Actions, Gatekeeper check*.

## Checklist

- [ ] Claude GitHub App installed on the repo
- [ ] HCP workspace exists, execution mode **Local**
- [ ] Render and Sentry accounts exist; the SonarCloud project exists and is public
- [ ] Copying the repo: the values in section 7 are yours
- [ ] Seven tokens (plus the optional Sentry read token) created with minimal scope and an expiry date in your calendar
- [ ] `make bootstrap` completed; `terraform output` shows both URLs
- [ ] First release deployed to staging
- [ ] The database expiry date is in your calendar
