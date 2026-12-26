#!/usr/bin/env bash
# Installs the diagram tools once, from the lock file. No package may run its own install script
# (supply chain); the one we need, Puppeteer's browser download, is started here by name instead.
# Set CHROME_PATH to use a Chrome you already have and skip that download.
set -euo pipefail
cd "$(dirname "$0")"
[[ -d node_modules ]] || npm ci --ignore-scripts --no-audit --no-fund
[[ -n "${CHROME_PATH:-}" ]] || node_modules/.bin/puppeteer browsers install chrome-headless-shell
