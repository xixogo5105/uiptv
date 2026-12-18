const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const webRoot = 'api-server/src/main/resources/web';
const spa = fs.readFileSync(`${webRoot}/javascript/spa.js`, 'utf8');
const html = fs.readFileSync(`${webRoot}/index.html`, 'utf8');

test('unavailable player guide clears the loading state and shows the unavailable message', async () => {
  const start = spa.indexOf('const refreshPlayerEpg =');
  const end = spa.indexOf("\n        const playbackMode = ref('');", start);
  assert.ok(start >= 0 && end > start);
  let finishRequest;
  const context = {
    playerEpgRequest: 0,
    playerEpgController: null,
    playerEpg: {value: {old: true}},
    playerEpgLoading: {value: false},
    epgEnabled: {value: true},
    currentChannel: {value: {accountId: 'account', dbId: 'row-1', categoryId: 'category-1', mode: 'itv'}},
    isPlaying: {value: true},
    URLSearchParams,
    AbortController,
    window: {location: {origin: 'http://fixture'}},
    fetch: () => new Promise(resolve => { finishRequest = resolve; })
  };
  vm.createContext(context);
  vm.runInContext(`${spa.slice(start, end)}\nthis.refreshPlayerEpg = refreshPlayerEpg;`, context);

  const request = context.refreshPlayerEpg(true);
  assert.equal(context.playerEpgLoading.value, true);
  finishRequest({ok: false});
  await request;

  assert.equal(context.playerEpg.value, null);
  assert.equal(context.playerEpgLoading.value, false);
  assert.match(html, /v-else-if="playerEpgLoading"/);
  assert.match(html, /v-else>{{ epgLabels\.epgNoGuide }}/);
});
