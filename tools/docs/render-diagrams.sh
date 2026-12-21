#!/usr/bin/env bash
# Renders every docs/architecture/*.mmd to SVG (for the web) and PNG (for Word).
# Usage: tools/docs/render-diagrams.sh   (set CHROME_PATH to use a specific Chrome/Chromium)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
cd "$here"
[ -d node_modules ] || npm ci --no-audit --no-fund
cfg="$(mktemp)"
if [ -n "${CHROME_PATH:-}" ]; then
  printf '{"executablePath":"%s","args":["--no-sandbox"]}' "$CHROME_PATH" > "$cfg"
else
  printf '{"args":["--no-sandbox"]}' > "$cfg"
fi
mkdir -p "$root/docs/architecture/rendered"
for src in "$root"/docs/architecture/*.mmd; do
  name="$(basename "$src" .mmd)"
  npx mmdc -p "$cfg" -i "$src" -o "$root/docs/architecture/rendered/$name.svg" -b white
  npx mmdc -p "$cfg" -i "$src" -o "$root/docs/architecture/rendered/$name.png" -b white -s 2
  echo "rendered $name"
done
rm -f "$cfg"
