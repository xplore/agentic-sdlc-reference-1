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
  (cd "$(dirname "$md")" && pandoc "$(basename "$md")" \
      --from gfm --to docx \
      --lua-filter "$here/mermaid.lua" \
      --resource-path . \
      -o "$out/$name.docx")
  python3 "$here/style_docx.py" "$out/$name.docx"
  echo "built docs/word/$name.docx"
done
rm -f "$cfg"
