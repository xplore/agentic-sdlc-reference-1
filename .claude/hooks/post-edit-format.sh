#!/usr/bin/env bash
# PostToolUse hook for Edit/Write: formats the edited file so agents never fail the
# formatting gate. Never blocks (always exits 0).
set -uo pipefail
path="$(jq -r '.tool_input.file_path // ""')"
root="${CLAUDE_PROJECT_DIR:-$(pwd)}"
rel="${path#"$root"/}"
cd "$root" || exit 0
case "$rel" in
  app/*.java)  ./mvnw -q -B spotless:apply -pl app -DspotlessFiles="$path" >/dev/null 2>&1 ;;
  e2e/*.java)  ./mvnw -q -B spotless:apply -pl e2e -DspotlessFiles="$path" >/dev/null 2>&1 ;;
  web/src/*.ts|web/src/*.tsx|web/src/*.css) (cd web && npx --no-install prettier --write "${rel#web/}" >/dev/null 2>&1) ;;
esac
exit 0
