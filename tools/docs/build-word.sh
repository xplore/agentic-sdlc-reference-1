#!/usr/bin/env bash
# Builds a Word (.docx) copy of every Markdown document under docs/ into docs/word/.
# Mermaid diagrams are rendered to images. Set CHROME_PATH to use a specific Chromium.
# Usage: tools/docs/build-word.sh [file.md ...]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
(cd "$here" && { [ -d node_modules ] || npm ci --no-audit --no-fund; })

export MMDC="$here/node_modules/.bin/mmdc"
export MERMAID_CACHE="${MERMAID_CACHE:-$root/tools/docs/.cache}"
cfg="$(mktemp --suffix=.json)"
if [ -n "${CHROME_PATH:-}" ]; then
  printf '{"executablePath":"%s","args":["--no-sandbox"]}' "$CHROME_PATH" > "$cfg"
else
  printf '{"args":["--no-sandbox"]}' > "$cfg"
fi
export MERMAID_PUPPETEER_CONFIG="$cfg"

out="$root/docs/word"
mkdir -p "$out"
if [ "$#" -gt 0 ]; then files=("$@"); else
  mapfile -t files < <(find "$root/docs" -name '*.md' -not -path "$out/*" | sort)
fi
for md in "${files[@]}"; do
  name="$(basename "$md" .md)"
  # docs/adr/README.md -> adr-index.docx (keeps names unique)
  [ "$name" = "README" ] && name="$(basename "$(dirname "$md")")-index"
  (cd "$(dirname "$md")" && pandoc "$(basename "$md")" \
      --from gfm --to docx \
      --lua-filter "$here/mermaid.lua" \
      --lua-filter "$here/local-links.lua" \
      --resource-path . \
      -o "$out/$name.docx")
  python3 "$here/style_docx.py" "$out/$name.docx"
  echo "built docs/word/$name.docx"
done

# One combined handbook: overview, guides, runbooks and ADRs, in reading order.
if [ "$#" -eq 0 ]; then
  handbook=(
    guides/ecosystem-overview.md guides/accounts.md guides/developer-guide.md
    guides/agent-playbook.md guides/governance.md guides/iac-guide.md
    guides/observability.md guides/metrics.md guides/rollout-guide.md guides/demo-script.md
    guides/lessons-learned.md guides/recreate-setup-spec.md
    runbooks/deploy.md runbooks/rollback.md runbooks/incident.md
    runbooks/rotate-tokens.md runbooks/agents-kill-switch.md runbooks/rebuild-infra.md
  )
  mapfile -t adrs < <(cd "$root/docs" && ls adr/[0-9]*.md)
  # All handbook sources sit one level below docs/, so ../architecture/... resolves from guides/.
  (cd "$root/docs/guides" && pandoc "${handbook[@]/#/../}" ../adr/README.md "${adrs[@]/#/../}" \
      --from gfm --to docx --toc --toc-depth=1 \
      --metadata title="TaskFlow: Agentic SDLC Handbook" \
      --metadata subtitle="Ecosystem, guides, runbooks and architecture decisions" \
      --lua-filter "$here/mermaid.lua" \
      --lua-filter "$here/local-links.lua" \
      --resource-path . \
      -o "$out/TaskFlow-Agentic-SDLC-Handbook.docx")
  python3 "$here/style_docx.py" "$out/TaskFlow-Agentic-SDLC-Handbook.docx"
  echo "built docs/word/TaskFlow-Agentic-SDLC-Handbook.docx"
fi
rm -f "$cfg"
