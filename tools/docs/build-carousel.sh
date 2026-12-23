#!/usr/bin/env bash
# Renders docs/linkedin/carousel/carousel.html to a LinkedIn document carousel (PDF, 1080x1350
# pages) plus PNG previews of each slide. Needs Node and the playwright package with Chromium:
# for example `npm i playwright && npx playwright install chromium` in a scratch directory, then
# NODE_PATH=<that dir>/node_modules bash tools/docs/build-carousel.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
node - <<'JS'
const { chromium } = require('playwright');
const path = require('path');
(async () => {
  const browser = await chromium.launch(process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {});
  const page = await browser.newPage({ viewport: { width: 1080, height: 1350 } });
  await page.goto('file://' + path.resolve('docs/linkedin/carousel/carousel.html'));
  await page.evaluate(() => document.fonts.ready);
  await page.pdf({ path: 'docs/linkedin/agentic-sdlc-carousel.pdf', width: '1080px', height: '1350px', printBackground: true });
  const slides = await page.$$('section.slide');
  for (let i = 0; i < slides.length; i++) {
    await slides[i].screenshot({ path: `docs/linkedin/carousel/slide-${String(i + 1).padStart(2, '0')}.png` });
  }
  await browser.close();
  console.log(`${slides.length} slides`);
})();
JS
