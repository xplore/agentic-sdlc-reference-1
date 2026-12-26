#!/usr/bin/env bash
# One-time bootstrap, run by a human on their laptop (bash infra/bootstrap.sh).
#
#   1. Saves the tokens the pipelines need as GitHub Actions secrets.
#   2. Saves the non-secret settings as GitHub Actions variables.
#   3. Runs the first terraform apply, which adopts the repo and creates everything else.
#
# Values come from a config file when one exists (template: infra/bootstrap.env.example),
# default ~/.config/agentic-sdlc/bootstrap.env, or the path in BOOTSTRAP_CONFIG. Anything the
# file leaves out is asked for, hidden for tokens. The file is read as KEY=VALUE data, never
# executed. Keep it outside the repository.
#
# Arguments are passed to terraform plan, for example:
#   bash infra/bootstrap.sh -replace='module.render.render_web_service.app["staging"]'
#
# After this, every infrastructure change goes through a pull request (iac.yml).
# Prerequisites: gh (logged in as a repo admin), terraform >= 1.10, jq.
set -euo pipefail

if [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
  echo "bash 4 or newer is required (macOS: brew install bash, then run it with that bash)." >&2
  exit 1
fi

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

# ---- Config file ------------------------------------------------------------------------
config="${BOOTSTRAP_CONFIG:-$HOME/.config/agentic-sdlc/bootstrap.env}"
known_keys=(CLAUDE_CODE_OAUTH_TOKEN TF_API_TOKEN TF_GITHUB_TOKEN GHCR_READ_TOKEN RENDER_API_KEY
  RELEASE_PLEASE_TOKEN SENTRY_AUTH_TOKEN SENTRY_READ_TOKEN TF_CLOUD_ORGANIZATION TF_WORKSPACE
  RENDER_OWNER_ID SENTRY_ORGANIZATION SENTRY_TEAM SENTRY_REGION)
declare -A cfg=()
if [ -f "$config" ]; then
  echo "Reading values from $config"
  case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*) ;; # Windows: file modes are not meaningful
    *)
      perms=$(stat -c '%a' "$config" 2>/dev/null || stat -f '%Lp' "$config")
      [ "${perms: -2}" = "00" ] || echo "  warning: $config is readable by others (chmod 600 it)" >&2
      ;;
  esac
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"                              # tolerate Windows line endings
    [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
    [[ "$line" =~ ^[[:space:]]*(export[[:space:]]+)?([A-Z_][A-Z0-9_]*)=(.*)$ ]] || {
      echo "  ignoring malformed line in $config" >&2; continue; }
    key="${BASH_REMATCH[2]}" val="${BASH_REMATCH[3]}"
    val="${val%%[[:space:]]#*}"                        # drop a trailing " # comment"
    val="${val#"${val%%[![:space:]]*}"}"; val="${val%"${val##*[![:space:]]}"}"  # trim
    if [[ "$val" =~ ^\"(.*)\"$ ]] || [[ "$val" =~ ^\'(.*)\'$ ]]; then val="${BASH_REMATCH[1]}"; fi
    [[ " ${known_keys[*]} " == *" $key "* ]] || { echo "  ignoring unknown key $key in $config" >&2; continue; }
    cfg[$key]="$val"
  done <"$config"
else
  echo "No config file at $config: you will be asked for each value."
  echo "(To skip the questions next time, copy infra/bootstrap.env.example there and fill it in.)"
fi

# setting KEY "prompt" [default]: value from the config file, else asked for.
setting() {
  local v="${cfg[$1]:-}"
  if [ -z "$v" ]; then read -r -p "$2: " v; v="${v:-${3:-}}"; fi
  printf '%s' "$v"
}

# token KEY "prompt": value from the config file, else asked for (hidden). Remembered in cfg so
# step 3 does not ask again.
token() {
  local v="${cfg[$1]:-}"
  [ -n "$v" ] || { read -r -s -p "  $2 (hidden): " v; echo; }
  cfg[$1]="$v"
}

existing_secrets=$(gh secret list -R "$repo" --json name -q '.[].name')
# secret NAME "prompt": a value in the config file is always (re)saved, which keeps GitHub in
# step with the file after a token rotation. Without one, an existing secret is left alone.
secret() {
  if [ -z "${cfg[$1]:-}" ] && grep -qx "$1" <<<"$existing_secrets"; then
    echo "  $1 already set (skip)"; return
  fi
  token "$1" "$2"
  # No --body: gh reads the value from stdin. (--body - would store a literal "-".)
  [ -n "${cfg[$1]}" ] && printf '%s' "${cfg[$1]}" | gh secret set "$1" -R "$repo" >/dev/null && echo "  $1 saved"
  return 0
}

say "Bootstrapping $repo"

say "1/3  Secrets (stored only in GitHub Actions secrets)"
secret CLAUDE_CODE_OAUTH_TOKEN "Claude subscription token (from: claude setup-token)"
secret TF_API_TOKEN            "HCP Terraform user or team token"
secret TF_GITHUB_TOKEN         "GitHub fine-grained PAT for Terraform (this repo: Administration, Environments, Variables, Issues, Contents: read/write)"
secret GHCR_READ_TOKEN         "GitHub classic PAT with read:packages (Render pulls the image with it)"
secret RENDER_API_KEY          "Render API key"
secret RELEASE_PLEASE_TOKEN    "GitHub fine-grained PAT for releases (this repo: Contents, Pull requests, Issues: read/write)"
secret SENTRY_AUTH_TOKEN       "Sentry auth token (leave empty to skip Sentry)"
secret SENTRY_READ_TOKEN       "Sentry read-only token for the ops agent (event:read, project:read, org:read; empty to skip)"

say "2/3  Settings (GitHub Actions variables, not secret)"
tf_org="$(setting TF_CLOUD_ORGANIZATION 'HCP Terraform organization')"
tf_ws="$(setting TF_WORKSPACE 'HCP Terraform workspace [agentic-sdlc-reference-1]' agentic-sdlc-reference-1)"
render_owner="$(setting RENDER_OWNER_ID 'Render workspace/owner id (usr-... or tea-...)')"
sentry_org="$(setting SENTRY_ORGANIZATION 'Sentry organization slug (empty to skip Sentry)')"
sentry_team=""; sentry_base_url="https://sentry.io/api/"
if [ -n "$sentry_org" ]; then
  sentry_team="$(setting SENTRY_TEAM 'Sentry team slug')"
  sentry_region="$(setting SENTRY_REGION 'Sentry data region: us or de [us]' us)"
  [ "$sentry_region" = "de" ] && sentry_base_url="https://de.sentry.io/api/"
fi
for kv in "TF_CLOUD_ORGANIZATION=$tf_org" "TF_WORKSPACE=$tf_ws" "RENDER_OWNER_ID=$render_owner" \
          "SENTRY_ORGANIZATION=$sentry_org" "SENTRY_TEAM=$sentry_team" "SENTRY_BASE_URL=$sentry_base_url"; do
  [ -n "${kv#*=}" ] && gh variable set "${kv%%=*}" -R "$repo" --body "${kv#*=}" >/dev/null
done
echo "  variables saved"

say "3/3  First terraform apply (you will review the plan before anything changes)"
# Same tokens as step 1: from the config file, or as typed there. Asked for only if step 1
# skipped them because GitHub already had them. Kept only in this shell's environment.
token TF_API_TOKEN    "HCP Terraform token"
token TF_GITHUB_TOKEN "GitHub PAT for Terraform"
token GHCR_READ_TOKEN "GHCR read token"
token RENDER_API_KEY  "Render API key"
[ -n "$sentry_org" ] && token SENTRY_AUTH_TOKEN "Sentry auth token"
export TF_TOKEN_app_terraform_io="${cfg[TF_API_TOKEN]}" GITHUB_TOKEN="${cfg[TF_GITHUB_TOKEN]}"
export TF_VAR_ghcr_read_token="${cfg[GHCR_READ_TOKEN]}" RENDER_API_KEY="${cfg[RENDER_API_KEY]}"
export SENTRY_AUTH_TOKEN="${cfg[SENTRY_AUTH_TOKEN]:-}"
export TF_CLOUD_ORGANIZATION="$tf_org" TF_WORKSPACE="$tf_ws" RENDER_OWNER_ID="$render_owner"
approver=$(gh api user -q .login)
enable_sentry=false
[ -n "$sentry_org" ] && enable_sentry=true
export TF_VAR_github_owner="$owner" TF_VAR_prod_approvers="[\"$approver\"]"
export TF_VAR_enable_sentry="$enable_sentry"
export TF_VAR_sentry_organization="$sentry_org" TF_VAR_sentry_team="$sentry_team"
export TF_VAR_sentry_base_url="$sentry_base_url"

terraform init -input=false
terraform plan -out=bootstrap.tfplan "$@"   # extra arguments go to plan, e.g. -replace=ADDRESS
read -r -p "Apply this plan? [y/N] " ok
[ "$ok" = "y" ] || { echo "Stopped. Nothing was changed."; exit 1; }
terraform apply bootstrap.tfplan
rm -f bootstrap.tfplan

say "Done. Infrastructure now changes only through pull requests (see docs/guides/iac-guide.md)."
terraform output
