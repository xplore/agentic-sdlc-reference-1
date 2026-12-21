#!/usr/bin/env bash
# One-time bootstrap, run by a human on their laptop (make bootstrap).
#
#   1. Saves the tokens the pipelines need as GitHub Actions secrets (typed in hidden,
#      never echoed, never written to disk).
#   2. Saves the non-secret settings as GitHub Actions variables.
#   3. Runs the first terraform apply, which adopts the repo and creates everything else.
#
# After this, every infrastructure change goes through a pull request (iac.yml).
# Prerequisites: gh (logged in as a repo admin), terraform >= 1.10, jq.
set -euo pipefail

missing=""
for tool in gh terraform jq; do
  command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"
done
if [ -n "$missing" ]; then
  echo "Missing required tools:$missing" >&2
  echo "Install them first (Windows: winget install GitHub.cli Hashicorp.Terraform jqlang.jq," >&2
  echo "then open a new Git Bash window). See docs/guides/accounts.md." >&2
  exit 1
fi

repo="${REPO:-$(gh repo view --json nameWithOwner -q .nameWithOwner)}"
owner="${repo%%/*}"
cd "$(dirname "$0")"

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
ask() { local v; read -r -p "$1: " v; printf '%s' "$v"; }
secret() {  # name, prompt
  local v
  local existing
  existing=$(gh secret list -R "$repo" --json name -q '.[].name')
  if grep -qx "$1" <<<"$existing"; then
    echo "  $1 already set (skip)"; return
  fi
  read -r -s -p "  $2 (hidden): " v; echo
  # No --body: gh reads the value from stdin. (--body - would store a literal "-".)
  [ -n "$v" ] && printf '%s' "$v" | gh secret set "$1" -R "$repo" >/dev/null && echo "  $1 saved"
}

say "Bootstrapping $repo"

say "1/3  Secrets (stored only in GitHub Actions secrets)"
secret CLAUDE_CODE_OAUTH_TOKEN "Claude subscription token (from: claude setup-token)"
secret TF_API_TOKEN            "HCP Terraform user or team token"
secret TF_GITHUB_TOKEN         "GitHub fine-grained PAT for Terraform (this repo: Administration, Environments, Variables, Issues, Contents: read/write)"
secret GHCR_READ_TOKEN         "GitHub classic PAT with read:packages (Render pulls the image with it)"
secret RENDER_API_KEY          "Render API key"
secret RELEASE_PLEASE_TOKEN    "GitHub fine-grained PAT for releases (this repo: Contents + Pull requests: read/write)"
secret SENTRY_AUTH_TOKEN       "Sentry auth token (leave empty to skip Sentry)"
secret SENTRY_READ_TOKEN       "Sentry read-only token for the ops agent (event:read, project:read, org:read; empty to skip)"

say "2/3  Settings (GitHub Actions variables, not secret)"
tf_org="$(ask 'HCP Terraform organization')"
tf_ws="$(ask 'HCP Terraform workspace [agentic-sdlc-reference-1]')"; tf_ws="${tf_ws:-agentic-sdlc-reference-1}"
render_owner="$(ask 'Render workspace/owner id (usr-... or tea-...)')"
sentry_org="$(ask 'Sentry organization slug (empty to skip Sentry)')"
sentry_team=""; sentry_base_url="https://sentry.io/api/"
if [ -n "$sentry_org" ]; then
  sentry_team="$(ask 'Sentry team slug')"
  sentry_region="$(ask 'Sentry data region: us or de [us]')"
  [ "$sentry_region" = "de" ] && sentry_base_url="https://de.sentry.io/api/"
fi
for kv in "TF_CLOUD_ORGANIZATION=$tf_org" "TF_WORKSPACE=$tf_ws" "RENDER_OWNER_ID=$render_owner" \
          "SENTRY_ORGANIZATION=$sentry_org" "SENTRY_TEAM=$sentry_team" "SENTRY_BASE_URL=$sentry_base_url"; do
  [ -n "${kv#*=}" ] && gh variable set "${kv%%=*}" -R "$repo" --body "${kv#*=}" >/dev/null
done
echo "  variables saved"

say "3/3  First terraform apply (you will review the plan before anything changes)"
echo "Terraform needs the same tokens locally. Enter them again (hidden, kept only in this shell)."
read -r -s -p "  HCP Terraform token: " TF_TOKEN_app_terraform_io; echo
read -r -s -p "  GitHub PAT for Terraform: " GITHUB_TOKEN; echo
read -r -s -p "  GHCR read token: " TF_VAR_ghcr_read_token; echo
read -r -s -p "  Render API key: " RENDER_API_KEY; echo
SENTRY_AUTH_TOKEN=""
[ -n "$sentry_org" ] && { read -r -s -p "  Sentry auth token: " SENTRY_AUTH_TOKEN; echo; }
export TF_TOKEN_app_terraform_io GITHUB_TOKEN TF_VAR_ghcr_read_token RENDER_API_KEY SENTRY_AUTH_TOKEN
export TF_CLOUD_ORGANIZATION="$tf_org" TF_WORKSPACE="$tf_ws" RENDER_OWNER_ID="$render_owner"
approver=$(gh api user -q .login)
enable_sentry=false
[ -n "$sentry_org" ] && enable_sentry=true
export TF_VAR_github_owner="$owner" TF_VAR_prod_approvers="[\"$approver\"]"
export TF_VAR_enable_sentry="$enable_sentry"
export TF_VAR_sentry_organization="$sentry_org" TF_VAR_sentry_team="$sentry_team"
export TF_VAR_sentry_base_url="$sentry_base_url"

terraform init -input=false
terraform plan -out=bootstrap.tfplan
read -r -p "Apply this plan? [y/N] " ok
[ "$ok" = "y" ] || { echo "Stopped. Nothing was changed."; exit 1; }
terraform apply bootstrap.tfplan
rm -f bootstrap.tfplan

say "Done. Infrastructure now changes only through pull requests (see docs/guides/iac-guide.md)."
terraform output
