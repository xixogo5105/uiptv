const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');

const webRoot = 'api-server/src/main/resources/web';
const spa = fs.readFileSync(`${webRoot}/javascript/spa.js`, 'utf8');
const playerCss = fs.readFileSync(`${webRoot}/css/spa.css`, 'utf8');

test('web appearance follows desktop theme unless the browser has a local theme choice', () => {
  assert.match(spa, /config\?\.themeMode/);
  assert.match(spa, /if \(!localStorage\.getItem\('uiptv_theme'\)\)/);
  assert.match(spa, /theme\.value = desktopTheme/);
});

test('desktop accent palette is applied to shared web and player CSS variables', () => {
  for (const accent of ['blue', 'purple', 'pink', 'red', 'orange', 'yellow', 'green', 'graphite']) {
    assert.match(spa, new RegExp(`\\b${accent}: \\[`));
  }
  assert.match(spa, /setProperty\('--accent'/);
  assert.match(playerCss, /--media-accent-color: var\(--accent\)/);
  assert.match(playerCss, /\.filter-chip\.active,[\s\S]*?background: color-mix\(in srgb, var\(--accent\) 18%, var\(--surface-high\)\)/);
  assert.match(playerCss, /\.segmented button\.active/);
  const activeFilterRules = [...playerCss.matchAll(/\.filter-chip\.active,[\s\S]*?\.segmented button\.active\s*\{([^}]+)\}/g)];
  assert.ok(activeFilterRules.length >= 2);
  for (const [, declarations] of activeFilterRules) {
    assert.match(declarations, /background: color-mix\(in srgb, var\(--accent\)/);
    assert.doesNotMatch(declarations, /background: var\(--primary-container\)/);
  }
  assert.match(playerCss, /\.top-tabs button\.active\s*\{[^}]*background: color-mix\(in srgb, var\(--accent\)/);
});
