#!/usr/bin/env bash
# PreToolUse hook for Bash: blocks commands that cross a human gate or leak secrets.
# Exit code 2 blocks the command; stderr is shown to the agent as the reason.
set -uo pipefail
cmd="$(jq -r '.tool_input.command // ""')"

block() { echo "BLOCKED by .claude/hooks/guard-bash.sh: $1" >&2; exit 2; }
has() { grep -Eq -- "$1" <<< "$cmd"; }

has '(^|[;&|[:space:]])git[[:space:]]+push\b.*([[:space:]:]|^)(main|master)([[:space:]]|$)' \
  && block "pushing to main is a human action. Push your claude/* branch and open a PR."
if has '(^|[;&|[:space:]])git[[:space:]]+push\b' && ! has 'git[[:space:]]+push[[:space:]]+[^ ]+[[:space:]]+[^ ]'; then
  branch="$(git -C "${CLAUDE_PROJECT_DIR:-.}" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
  [[ "$branch" == "main" || "$branch" == "master" ]] && block "you are on $branch; create a claude/* branch first."
fi
has 'git[[:space:]]+push\b.*(--force([[:space:]]|$)|[[:space:]]-f([[:space:]]|$)|--force-with-lease)' \
  && block "force-pushing rewrites history that reviewers rely on."
has '--no-verify' && block "skipping git hooks bypasses local guardrails."
has 'gh[[:space:]]+pr[[:space:]]+merge' && block "merging is Gate 2 and belongs to a human CODEOWNER."
has 'gh[[:space:]]+pr[[:space:]]+review\b.*--approve' && block "agents may comment but never approve."
has 'gh[[:space:]]+(release|secret|variable)[[:space:]]+(create|delete|edit|set|remove)' \
  && block "releases, secrets and variables are managed by humans and Terraform."
has 'gh[[:space:]]+workflow[[:space:]]+run[[:space:]]+(deploy|iac)' && block "deploys are Gate 3 and belong to an approver."
has '(^|[;&|[:space:]])terraform[[:space:]]+(apply|destroy|import|state)' \
  && block "infrastructure changes go through a PR and the iac.yml workflow."
has '(curl|wget)[^|]*\|[[:space:]]*(ba|z)?sh' && block "piping downloads into a shell is not allowed."
has '(^|[;&|[:space:]])(printenv|env)([[:space:]]*$|[[:space:]]*[;&|])' && block "printing the environment can leak secrets."
has 'echo[^;&|]*\$\{?[A-Z_]*(TOKEN|SECRET|PASSWORD|API_KEY)' && block "printing secret variables is not allowed."
# shellcheck disable=SC2016 # literal $HOME is intended: we match the command text
has 'rm[[:space:]]+-[a-zA-Z]*r[a-zA-Z]*f?[[:space:]]+(/|~|\$HOME)([[:space:]]|$)' && block "refusing to delete outside the project."
exit 0
