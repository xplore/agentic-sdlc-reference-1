#!/usr/bin/env bash
# PreToolUse hook for Edit/Write: keeps agents out of human-owned guardrail files and
# secret-bearing files. A human can override for one session with ALLOW_GUARDRAIL_EDITS=1.
set -uo pipefail
path="$(jq -r '.tool_input.file_path // .tool_input.notebook_path // ""')"
[ -z "$path" ] && exit 0
root="${CLAUDE_PROJECT_DIR:-$(pwd)}"
rel="${path#"$root"/}"

case "$rel" in
  .env|.env.*|*.pem|*.key|*.tfstate|*.tfvars|*/.env|*/.env.*)
    echo "BLOCKED by .claude/hooks/protect-paths.sh: $rel may hold secrets." >&2; exit 2 ;;
esac

if [ "${ALLOW_GUARDRAIL_EDITS:-0}" != "1" ]; then
  case "$rel" in
    .github/*|.claude/*|infra/*|config/*|CLAUDE.md|AGENTS.md)
      echo "BLOCKED by .claude/hooks/protect-paths.sh: $rel is a human-owned guardrail. Propose the change in a PR comment instead." >&2
      exit 2 ;;
  esac
fi
exit 0
