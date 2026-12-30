#!/usr/bin/env bash
set -euo pipefail

: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence directory}"
/usr/bin/time -p mkdir -p "$CAPTURE_DIR"

# Use the worker's installed Playwright and browser configuration; this browser
# instance is isolated to this capture and always closed before the script exits.
/usr/bin/time -p node - <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');
const runtime = path.join(process.env.HOME, '.local/share/omgithub-playwright');
let chromium;
try {
  chromium = createRequire(path.join(runtime, 'package.json'))('playwright').chromium;
} catch (error) {
  console.error(`Browser infrastructure unavailable: ${error.message}`);
  process.exit(75);
}
const configPath = path.join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json');
let config;
try { config = JSON.parse(fs.readFileSync(configPath, 'utf8')); }
catch (error) { console.error(`Browser configuration unavailable: ${error.message}`); process.exit(75); }
if (process.platform === 'linux') {
  try { process.env.DISPLAY ||= `:${fs.readFileSync(path.join(runtime, 'display'), 'utf8').trim()}`; }
  catch (error) { console.error(`Browser display unavailable: ${error.message}`); process.exit(75); }
}
const url = process.env.CAPTURE_URL;
const output = path.resolve(process.env.CAPTURE_DIR);
const transient = error => Object.assign(error, { exitCode: 75 });
(async () => {
  let browser;
  try {
    try { browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }); }
    catch (error) { throw transient(error); }
    for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
      let page;
      try { page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 }); }
      catch (error) { throw transient(error); }
      page.setDefaultTimeout(30000);
      const defects = [];
      page.on('pageerror', error => defects.push(error.message));
      page.on('response', response => {
        try {
          if (response.status() >= 400 && new URL(response.url()).origin === new URL(url).origin)
            defects.push(`HTTP ${response.status()}: ${response.url()}`);
        } catch {}
      });
      let response;
      try { response = await page.goto(url, { waitUntil: 'load', timeout: 45000 }); }
      catch (error) { throw transient(error); }
      if (!response || !response.ok()) {
        const status = response?.status();
        const temporary = !response || [408, 429, 500, 502, 503, 504].includes(status);
        throw Object.assign(new Error(`Preview navigation failed${status ? ` (HTTP ${status})` : ''}`), { exitCode: temporary ? 75 : 1 });
      }
      try {
        await page.locator('#start #play').waitFor({ state: 'visible', timeout: 30000 });
        await page.waitForFunction(() => {
          const canvas = document.querySelector('canvas');
          return canvas && canvas.width > 0 && canvas.height > 0 && document.fonts.status === 'loaded';
        }, { timeout: 30000 });
        await page.waitForTimeout(1200);
      } catch (error) {
        throw new Error(`Rendered-content check failed at ${name}: ${error.message}`);
      }
      if (defects.length) throw new Error(`Page errors at ${name}: ${defects.join('; ')}`);
      try { await page.screenshot({ path: path.join(output, `final-${name}.png`), timeout: 30000 }); }
      catch (error) { throw transient(error); }
      await page.close();
      console.log(`Captured ${name} (${width}x${height}) from ${url}`);
    }
  } catch (error) {
    console.error(error);
    process.exitCode = error.exitCode || 1;
  } finally {
    if (browser) {
      try { await browser.close(); }
      catch (error) { console.error(`Browser close failed: ${error.message}`); process.exitCode ||= 75; }
    }
  }
})();
NODE
