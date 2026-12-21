#!/usr/bin/env bash
# PreToolUse hook for Edit/Write: refuses to write content that looks like a credential.
set -uo pipefail
content="$(jq -r '[.tool_input.content, .tool_input.new_string, (.tool_input.edits // [] | .[].new_string)] | map(select(. != null)) | join("\n")')"
patterns=(
  'AKIA[0-9A-Z]{16}'                                  # AWS access key
  'gh[pousr]_[A-Za-z0-9]{36,}'                        # GitHub tokens
  'github_pat_[A-Za-z0-9_]{40,}'                      # GitHub fine-grained PAT
  'sk-ant-[A-Za-z0-9_-]{20,}'                         # Anthropic keys
  'rnd_[A-Za-z0-9]{20,}'                              # Render API keys
  'sntrys_[A-Za-z0-9_=+/-]{20,}'                      # Sentry tokens
  'xox[abprs]-[A-Za-z0-9-]{10,}'                      # Slack tokens
  '-----BEGIN ([A-Z]+ )?PRIVATE KEY-----'             # private keys
)
for p in "${patterns[@]}"; do
  if grep -Eq -- "$p" <<< "$content"; then
    echo "BLOCKED by .claude/hooks/block-secrets.sh: content matches a credential pattern. Use an environment variable." >&2
    exit 2
  fi
done
exit 0
