const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const source = fs.readFileSync('api-server/src/main/resources/web/javascript/spa.js', 'utf8');

test('stacked player breakpoint and narrow-viewport state both use 920px', () => {
    const css = fs.readFileSync('api-server/src/main/resources/web/css/spa.css', 'utf8');
    const narrowViewportChecks = source.match(/matchMedia\('\(max-width: 920px\)'\)/g) || [];

    assert.equal(narrowViewportChecks.length, 2, 'initial state and resize handling must share the 920px breakpoint');
    assert.match(css, /@media \(max-width: 920px\) \{[\s\S]*?\.app-shell:not\(\.player-expanded\) \.content-shell \{\s*display: flex;/);
});

test('wide player layout and drilldown behavior are inactive while the player is hidden', () => {
    const html = fs.readFileSync('api-server/src/main/resources/web/index.html', 'utf8');
    const css = fs.readFileSync('api-server/src/main/resources/web/css/spa.css', 'utf8');

    assert.match(source, /const wideViewLayoutActive = computed\(\(\) => wideViewActive\.value && playerPanelVisible\.value\)/);
    assert.match(source, /const isCompactDrilldown = computed\(\(\) => wideViewLayoutActive\.value \|\| contentStageNarrow\.value\)/);
    assert.match(html, /'wide-view': wideViewLayoutActive/);
    assert.match(css, /\.player-title span::before\s*\{\s*content: ' - ';/);
});

test('NATIVE_PROXY strategy routes backend-identified formats to the matching player', () => {
    const hint = source.indexOf("strategyHint === 'NATIVE_PROXY'");
    const override = source.indexOf("if (override === 'proxy')", hint);
    const branch = source.slice(hint, override);
    assert.ok(hint >= 0 && override > hint, 'SPA must recognize the server proxy strategy hint');
    assert.match(branch, /override === 'auto'/,
        'explicit direct, proxy and MPEG-TS experiments must bypass automatic proxy routing');
    assert.match(branch, /buildProxyStreamUrl\(uri, channel\.accountId\) \|\| uri/,
        'a server-selected proxy route must keep using the local proxy URL');
    assert.match(branch, /mediaStrategy === 'hls'/);
    assert.match(branch, /mediaStrategy === 'mpegts'/);
    assert.match(branch, /mediaStrategy === 'dash'/);
    assert.match(branch, /mediaStrategy === 'unsupported'/);
    assert.match(branch, /await loadVideoJs\(proxiedChannel, requestId\)/);
    assert.match(branch, /await loadMpegTs\(\{\.\.\.proxiedChannel, url: proxyUrl\}, requestId\)/);
    assert.doesNotMatch(branch, /probeProxyMediaType/);
    assert.match(source, /Promise\.race\(\[\s*withPlaybackMediaError\(video, \(\) => playWithGestureFallback\(playAction\), 'MPEG-TS'\),\s*mpegTsStartupError\s*\]\)/,
        'MPEG-TS playback must wait for actual media start and reject engine errors');
    assert.match(source, /url: resolveMpegTsPlaybackUrl\(uri\)/,
        'automatic MPEG-TS playback must begin with its normalized provider URL');
});

test('automatic playback selects proxy up front when either switch is enabled', () => {
    const start = source.indexOf('        const initPlayer =');
    const end = source.indexOf('        const loadMkv =', start);
    const initPlayer = source.slice(start, end);

    assert.match(source, /shouldUseWebPlaybackProxy\(webPlaybackProxyEnabled\.value, account\?\.webPlaybackProxy\)/);
    assert.match(initPlayer, /const proxyUrl = buildProxyStreamUrl\(channel\.url, channel\.accountId\)/);
    assert.match(initPlayer, /if \(proxyUrl\) channel = \{\.\.\.channel, url: proxyUrl\}/);
    assert.match(initPlayer, /const uri = channel\.url/);
    assert.match(initPlayer, /await loadMpegTs\(\{\.\.\.channel, url: resolveMpegTsPlaybackUrl\(uri\)\}, requestId\)/);
    assert.match(initPlayer, /await loadVideoJs\(channel, requestId\)/);
    assert.doesNotMatch(source, /tryProxyPlaybackFallback|tryRuntimeProxyFallback/,
        'automatic routing follows the switches and does not switch transport after playback starts');
    assert.match(source, /await new Promise\(resolve => \{\s*onPlaying = \(\) => resolve\(true\)/,
        'startup should wait for actual media playback before declaring playback successful');
});

test('playback request ownership lets a newer stream survive a failed older request', () => {
    const start = source.indexOf('        const playbackRequestState = {');
    const end = source.indexOf('        const isCurrentPlaybackRequest', start);
    assert.ok(start >= 0 && end > start, 'SPA must define the playback request coordinator');

    const context = {AbortController};
    vm.createContext(context);
    vm.runInContext(`${source.slice(start, end)}\nthis.playbackRequestState = playbackRequestState;`, context);

    const first = context.playbackRequestState.begin();
    const second = context.playbackRequestState.begin();
    assert.equal(first.controller.signal.aborted, true, 'starting a new request must abort the old fetch');
    assert.equal(context.playbackRequestState.isCurrent(first.id), false, 'the failed request must become stale');
    assert.equal(context.playbackRequestState.finish(first.id, first.controller), false, 'stale cleanup must not clear the active request');
    assert.equal(context.playbackRequestState.isCurrent(second.id), true, 'the newer request remains active');

    assert.equal(context.playbackRequestState.finish(second.id, second.controller), true, 'the active request can finish normally');
    const recovery = context.playbackRequestState.begin();
    assert.ok(recovery.id > second.id, 'a later valid stream receives a fresh request token');
    assert.equal(context.playbackRequestState.isCurrent(recovery.id), true);
});

test('playback startup fails fast on an HTTP player-resolution error', () => {
    const fetchStart = source.indexOf("const channelData = await withPlaybackStartupTimeout((async () => {");
    const fetchFailure = source.indexOf("throw new Error(`Playback request failed (${response.status})`);", fetchStart);
    assert.ok(fetchStart >= 0, 'SPA must bound player resolution with the startup timeout');
    assert.ok(fetchFailure > fetchStart, 'SPA must reject non-success player responses before parsing media data');
    assert.match(source.slice(fetchStart, source.indexOf('if (!isCurrentPlaybackRequest(requestId)) return;', fetchStart)), /'Player resolution', \(\) => controller\.abort\(\)/);
});

test('native startup observes media element errors instead of waiting for the timeout', () => {
    const helper = source.indexOf('        const withPlaybackMediaError =');
    const native = source.indexOf('withPlaybackMediaError(video, () => playWithGestureFallback(() => video.play()), \'Native\')', helper);
    assert.ok(helper >= 0, 'SPA must expose media-error startup handling');
    assert.ok(native > helper, 'native playback must use media-error startup handling');
});

test('direct HLS failures retry through proxy even when upfront proxying is disabled', () => {
    const helperStart = source.indexOf('        const loadHlsPlayback =');
    const helperEnd = source.indexOf('        const selectHighestVariantTrack =', helperStart);
    const helper = source.slice(helperStart, helperEnd);
    assert.ok(helperStart >= 0 && helperEnd > helperStart, 'SPA must define the shared HLS recovery path');
    assert.match(source, /const buildProxyStreamFallbackUrl = \(url\) => playbackUtils\.buildProxyStreamUrl\(url\)/,
        'recovery proxying must remain available when the global and account upfront-proxy switches are off');
    assert.match(helper, /buildProxyStreamFallbackUrl\(sourceUrl\)/);
    assert.match(helper, /\['auto', 'hls'\]\.includes\(override\)/);
    assert.match(helper, /await loadVideoJs\(\{\.\.\.channel, url: proxyUrl\}, requestId\)/);
    assert.match(helper, /await loadShaka\(\{\.\.\.channel, url: proxyUrl && proxyUrl !== sourceUrl \? proxyUrl : sourceUrl\}, requestId\)/);

    const videoJsStart = source.indexOf('        const loadVideoJs =');
    const videoJsEnd = source.indexOf('        const refreshVideoJsTracks =', videoJsStart);
    const videoJs = source.slice(videoJsStart, videoJsEnd);
    assert.match(videoJs, /!videoJsStartupSucceeded/);
    assert.match(videoJs, /retryableMediaError/);
    assert.match(videoJs, /proxyFallbackAttempted/);
    assert.match(videoJs, /Number\(mediaError\?\.code\) === 2 \|\| Number\(mediaError\?\.code\) === 4/);
    assert.match(videoJs, /buildProxyStreamFallbackUrl\(sourceUrl\)/);
    assert.match(videoJs, /await loadShaka\(\{\.\.\.channel, url: proxyUrl\}, requestId\)/);
});

test('video source reset removes the source without assigning an empty URL', () => {
    const start = source.indexOf('        const resetVideoSource =');
    const end = source.indexOf('        const clearVideoElement =', start);
    assert.ok(start >= 0 && end > start, 'SPA must define the shared video source reset');

    const context = {resetCalls: []};
    vm.createContext(context);
    vm.runInContext(`${source.slice(start, end)}\nthis.resetVideoSource = resetVideoSource;`, context);
    const video = {
        srcObject: {active: true},
        pause: () => context.resetCalls.push('pause'),
        removeAttribute: name => context.resetCalls.push(`remove:${name}`),
        load: () => context.resetCalls.push('load')
    };

    context.resetVideoSource(video);

    assert.deepEqual(context.resetCalls, ['pause', 'remove:src', 'load']);
    assert.equal(video.srcObject, null);
    assert.equal(Object.hasOwn(video, 'src'), false, 'reset must not create an empty src property');
});

test('broadcast markers use a themed ring and center dot', () => {
    const html = fs.readFileSync('api-server/src/main/resources/web/index.html', 'utf8');
    const css = fs.readFileSync('api-server/src/main/resources/web/css/spa.css', 'utf8');
    const sw = fs.readFileSync('api-server/src/main/resources/web/sw.js', 'utf8');

    assert.match(css, /--broadcast-icon-color: #ffffff/);
    assert.match(css, /--broadcast-icon-color: #000000/);
    assert.match(css, /\.broadcast-icon\s*\{[\s\S]*border: 1\.5px solid var\(--broadcast-icon-color\)/);
    assert.match(css, /\.broadcast-icon::after\s*\{[\s\S]*background: var\(--broadcast-icon-color\)/);
    assert.match(html, /playback-utils\.js\?v=c61d33d397c9/);
    assert.match(html, /spa\.js\?v=a8afe06957b7/);
    assert.match(html, /spa\.css\?v=0c0ac4c10609/);
    assert.match(html, /class="broadcast-indicator"/);
    assert.match(sw, /CACHE_NAME = 'uiptv-cache-v138'/);
});

