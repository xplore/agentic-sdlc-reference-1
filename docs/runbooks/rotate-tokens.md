# Runbook: rotate tokens

Rotate every token before it expires, after anyone with access leaves, and immediately if one
may have leaked. Rotation never needs a code change.

| Secret | Regenerate at | Also used locally by Terraform? |
|---|---|---|
| `CLAUDE_CODE_OAUTH_TOKEN` | `claude setup-token` | No |
| `TF_API_TOKEN` | HCP Terraform, User settings, Tokens | Yes (`TF_TOKEN_app_terraform_io`) |
| `TF_GITHUB_TOKEN` | GitHub fine-grained tokens (same scopes, see accounts.md) | Yes (`GITHUB_TOKEN`) |
| `GHCR_READ_TOKEN` | GitHub classic token, `read:packages` | Yes (`TF_VAR_ghcr_read_token`): apply to update Render's registry credential |
| `RELEASE_PLEASE_TOKEN` | GitHub fine-grained tokens | No |
| `RENDER_API_KEY` | Render, Account settings, API keys | Yes |
| `SENTRY_AUTH_TOKEN` | Sentry, Settings, Account, Personal Tokens (an organization token can't create projects) | Yes |
| `SENTRY_READ_TOKEN` | Sentry, Settings, Auth tokens (read scopes) | No |
| `GATEKEEPER_PRIVATE_KEY` (optional) | GitHub, Settings, Developer settings, GitHub Apps, your app, Private keys. Then run *Gatekeeper check* | No |

## Steps

1. Create the new token with the same minimal scope and a new expiry date.
2. Store it: `gh secret set <NAME>` (you are prompted; never pass it on the command line).
   If you use the bootstrap config file, update the token there too (or instead, then re-run
   `bash infra/bootstrap.sh`, which re-saves every token in the file).
3. For `GHCR_READ_TOKEN`, run the *IaC* apply (or `terraform apply` with the new value) so
   Render pulls with it.
4. Trigger something that uses it (a PR for agents, a deploy for Render) and check it works.
5. Revoke the old token at the provider.
6. Put the next expiry date in the team calendar.
