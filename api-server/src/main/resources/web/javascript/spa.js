const {createApp, ref, shallowRef, computed, onMounted, onBeforeUnmount, nextTick, watch} = Vue;

createApp({
    setup() {
        const activeTab = ref('bookmarks');
        const viewState = ref('accounts'); // accounts, categories, channels, episodes
        const searchQuery = ref('');
        const searchVisible = ref(false);
        const selectedAccountTypeFilter = ref('all');
        const contentMode = ref('itv'); // itv, vod, series

        const accounts = ref([]);
        const categories = ref([]);
        const channels = ref([]);
        const episodes = ref([]);
        const bookmarks = ref([]);
        const bookmarkCategories = ref([]);
        const selectedBookmarkCategoryId = ref('__recently_played_bookmarks__');
        const watchingNowRows = ref([]);
        const selectedWatchingNowKey = ref('');
        const watchingNowTab = ref('series');
        const epgEnabled = ref(false);
        const webPlaybackProxyEnabled = ref(false);
        const epgLabels = ref({epgNow: 'Now', epgNext: 'Next', epgNoProgrammeDetails: 'No programme details'});
        const epgLabel = key => epgLabels.value?.[key] || '';
        const watchingNowDrilldown = ref(false);
        const watchingNowLoadedAt = ref(0);
        const WATCHING_NOW_CACHE_TTL_MS = 120000;
        let watchingNowFetchPromise = null;
        const watchingNowLoading = ref(false);
        const watchingNowLoadingMessage = ref('Loading Watching Now...');
        const watchingNowVodRows = ref([]);
        const selectedWatchingNowVodKey = ref('');
        const watchingNowActionMenuKey = ref('');
        const watchingNowVodLoadedAt = ref(0);
        const WATCHING_NOW_VOD_CACHE_TTL_MS = 120000;
        let watchingNowVodFetchPromise = null;
        const watchingNowVodLoading = ref(false);
        const selectedAccountId = ref(null);
        const bookmarksLoading = ref(false);
        const bookmarksLoadingMessage = ref('Loading favourites...');

        const currentContext = ref({accountId: null, categoryId: null, accountType: null});
        const currentChannel = ref(null);
        const playbackNavigation = ref(null);
        const playerEpg = ref(null);
        const playerEpgLoading = ref(false);
        const playerProgrammeTime = time => new Date(time).toLocaleString([], {weekday: 'short', hour: '2-digit', minute: '2-digit'});
        let playerEpgRequest = 0;
        let playerEpgController = null;
        const refreshPlayerEpg = async (clear = false) => {
            const request = ++playerEpgRequest;
            if (playerEpgController) playerEpgController.abort();
            if (clear) playerEpg.value = null;
            const channel = currentChannel.value;
            if (!epgEnabled.value || !channel || String(channel.mode || 'itv').toLowerCase() !== 'itv'
                || !isPlaying.value) { playerEpg.value = null; playerEpgLoading.value = false; return; }
            const params = new URLSearchParams();
            const bookmarkId = channel.bookmarkId || (channel.type === 'bookmark' ? channel.id : '');
            if (bookmarkId) params.set('bookmarkId', bookmarkId);
            else {
                if (!channel.accountId || !channel.dbId || !channel.categoryId) {
                    playerEpg.value = null; playerEpgLoading.value = false; return;
                }
                params.set('accountId', channel.accountId); params.set('channelId', channel.dbId); params.set('categoryId', channel.categoryId);
            }
            playerEpg.value = null;
            playerEpgLoading.value = true;
            const controller = new AbortController(); playerEpgController = controller;
            try {
                const response = await fetch(`${window.location.origin}/playerEpg?${params}`, {signal: controller.signal});
                if (!response.ok) throw new Error('Guide unavailable');
                const result = await response.json();
                if (request === playerEpgRequest && epgEnabled.value) playerEpg.value = result;
            } catch (_) { if (request === playerEpgRequest) playerEpg.value = null; }
            finally { if (request === playerEpgRequest) playerEpgLoading.value = false; }
        };
        const playbackMode = ref('');
        const isPlaying = ref(false);
        watch([currentChannel, isPlaying], ([channel, playing], [previousChannel, previouslyPlaying]) => {
            if (!playing || !channel) {
                ++playerEpgRequest; playerEpgController?.abort(); playerEpg.value = null; playerEpgLoading.value = false;
            } else if (!previouslyPlaying || channel !== previousChannel) refreshPlayerEpg(true);
        });
        const playbackError = ref('');
        const playbackGestureRequired = ref(false);
        const showOverlay = ref(false);
        const showBookmarkModal = ref(false);
        const favoriteCategoryPickerOpen = ref(false);
        const favoriteCategoryPickerLoading = ref(false);
        const favoritePickerChannel = ref(null);
        const favoriteActionNotice = ref('');
        const playerFavoriteOverride = ref(null);
        const playerFavoritePending = ref(false);
        let favoriteActionNoticeTimeout = null;
        const playerExpanded = ref(false);
        const isStandalonePlayerRoute = () => {
            const params = new URLSearchParams(window.location.search);
            return params.get('playerOnly') === '1';
        };
        const WIDE_VIEW_COOKIE_NAME = 'uiptv_wide_view_mode';
        const SERIES_DETAIL_COLLAPSED_COOKIE_NAME = 'uiptv_series_detail_collapsed';
        const EPISODE_DISPLAY_MODE_COOKIE_NAME = 'uiptv_episode_display_mode';
        const WIDE_VIEW_COOKIE_MAX_AGE_SECONDS = 60 * 60 * 24 * 365;
        const readCookieValue = (name) => {
            const prefix = `${encodeURIComponent(name)}=`;
            return (document.cookie || '')
                .split(';')
                .map(value => value.trim())
                .find(value => value.startsWith(prefix))
                ?.slice(prefix.length) || '';
        };
        const readWideViewPreference = () => readCookieValue(WIDE_VIEW_COOKIE_NAME) === 'wide';
        const persistWideViewPreference = (enabled) => {
            document.cookie = `${encodeURIComponent(WIDE_VIEW_COOKIE_NAME)}=${enabled ? 'wide' : 'narrow'}; Max-Age=${WIDE_VIEW_COOKIE_MAX_AGE_SECONDS}; Path=/; SameSite=Lax`;
        };
        const readSeriesDetailCollapsedPreference = () => readCookieValue(SERIES_DETAIL_COLLAPSED_COOKIE_NAME) === 'collapsed';
        const persistSeriesDetailCollapsedPreference = (collapsed) => {
            document.cookie = `${encodeURIComponent(SERIES_DETAIL_COLLAPSED_COOKIE_NAME)}=${collapsed ? 'collapsed' : 'expanded'}; Max-Age=${WIDE_VIEW_COOKIE_MAX_AGE_SECONDS}; Path=/; SameSite=Lax`;
        };
        const readEpisodeDisplayModePreference = () => readCookieValue(EPISODE_DISPLAY_MODE_COOKIE_NAME) === 'immersive' ? 'immersive' : 'compact';
        const persistEpisodeDisplayModePreference = (mode) => {
            document.cookie = `${encodeURIComponent(EPISODE_DISPLAY_MODE_COOKIE_NAME)}=${mode}; Max-Age=${WIDE_VIEW_COOKIE_MAX_AGE_SECONDS}; Path=/; SameSite=Lax`;
        };
        const wideViewActive = ref(readWideViewPreference());
        const episodeDisplayMode = ref(readEpisodeDisplayModePreference());
        const setEpisodeDisplayMode = (mode) => {
            if (mode !== 'compact' && mode !== 'immersive') return;
            episodeDisplayMode.value = mode;
            persistEpisodeDisplayModePreference(mode);
        };
        const narrowViewport = ref(typeof window.matchMedia === 'function' && window.matchMedia('(max-width: 920px)').matches);
        const syncNarrowViewport = () => {
            if (typeof window.matchMedia === 'function') {
                narrowViewport.value = window.matchMedia('(max-width: 920px)').matches;
            }
        };
        if (!readCookieValue(WIDE_VIEW_COOKIE_NAME)) {
            persistWideViewPreference(wideViewActive.value);
        }
        if (!readCookieValue(EPISODE_DISPLAY_MODE_COOKIE_NAME)) {
            persistEpisodeDisplayModePreference(episodeDisplayMode.value);
        }
        const seriesDetailCollapsed = ref(readSeriesDetailCollapsedPreference());
        const contentStageNarrow = ref(false);
        const wideDrilldownPanel = ref('categories');
        const updateWideDrilldownPanel = () => {
            if (viewState.value === 'channels' || viewState.value === 'episodes' || viewState.value === 'vodDetail') {
                wideDrilldownPanel.value = viewState.value;
            } else {
                wideDrilldownPanel.value = 'categories';
            }
        };
        const setWideViewActive = (enabled, {persist = false} = {}) => {
            if (playerExpanded.value) {
                enabled = false;
            }
            wideViewActive.value = !!enabled;
            if (persist) {
                persistWideViewPreference(wideViewActive.value);
            }
            if (isCompactDrilldown.value) {
                updateWideDrilldownPanel();
            }
        };
        const restoreWideViewPreference = () => {
            setWideViewActive(readWideViewPreference());
        };
        const toggleSeriesDetailCollapsed = () => {
            seriesDetailCollapsed.value = !seriesDetailCollapsed.value;
            persistSeriesDetailCollapsedPreference(seriesDetailCollapsed.value);
        };
        const playerManuallyHidden = ref(false);
        const listLoading = ref(false);
        const listLoadingMessage = ref('Loading...');
        const draggedBookmarkId = ref('');
        const dragOverBookmarkId = ref('');
        const suppressNextBookmarkClick = ref(false);
        const recentBookmarkHistory = ref([]);
        const settingsMenuOpen = ref(false);
        const clearRecentConfirmOpen = ref(false);
        const bingeWatchLoading = ref(false);
        const activeBingeWatch = ref({token: '', currentEpisodeId: '', items: []});

        const playerInstance = ref(null);
        const mpegtsPlayer = ref(null);
        let mkvPlayer = null;
        const hlsPlayer = ref(null);
        const videoJsPlayer = shallowRef(null);
        const videoPlayer = ref(null);
        const videoTracks = ref([]);
        const audioTracks = ref([]);
        const textTracks = ref([]);
        const selectedTextTrackId = ref('off');
        const repeatEnabled = ref(false);
        const playerAspectMode = ref('contain');
        let repeatReloadInFlight = false;
        const isMuted = ref(false);
        const controlsVisible = ref(false);
        const isFullscreen = ref(false);
        const playbackLoading = ref(false);
        const playbackCurrentTime = ref(0);
        const playbackDuration = ref(0);
        const playbackProgressDragging = ref(false);
        const pendingPlaybackKey = ref('');
        const strategyOverride = ref('auto');
        let strategyOverrideKey = '';
        let sharedHeader = null;
        let playbackGestureResume = null;
        // Prevent overlapping startPlayback runs; if one is stuck, abort it so the next click can proceed.
        let playbackInFlight = false;
        const playbackRequestState = {
            nextId: 0,
            activeId: 0,
            controller: null,
            abort() {
                const controller = this.controller;
                this.controller = null;
                if (!controller) return;
                try {
                    controller.abort();
                } catch (_) {
                    // Abort is best effort; the request token still supersedes the old work.
                }
            },
            begin() {
                this.abort();
                const id = ++this.nextId;
                const controller = new AbortController();
                this.activeId = id;
                this.controller = controller;
                return {id, controller};
            },
            supersede() {
                this.abort();
                this.activeId = ++this.nextId;
                return this.activeId;
            },
            currentId() {
                return this.activeId;
            },
            isCurrent(requestId) {
                return requestId == null || requestId === this.activeId;
            },
            finish(requestId, controller) {
                if (!this.isCurrent(requestId)) return false;
                if (this.controller === controller) this.controller = null;
                return true;
            }
        };
        const isCurrentPlaybackRequest = (requestId) => playbackRequestState.isCurrent(requestId);
        const throwIfPlaybackSuperseded = (requestId) => {
            if (isCurrentPlaybackRequest(requestId)) return;
            const error = new Error('Playback request superseded');
            error.name = 'AbortError';
            throw error;
        };
        const PLAYBACK_STARTUP_TIMEOUT_MS = 15000;
        const withPlaybackStartupTimeout = (promise, label, onTimeout = null) => {
            let timeoutId;
            const timeout = new Promise((_, reject) => {
                timeoutId = setTimeout(() => {
                    reject(new Error(`${label} startup timed out`));
                    if (typeof onTimeout === 'function') onTimeout();
                }, PLAYBACK_STARTUP_TIMEOUT_MS);
            });
            return Promise.race([promise, timeout]).finally(() => clearTimeout(timeoutId));
        };
        const withPlaybackMediaError = (video, playAction, label) => {
            if (!video || typeof video.addEventListener !== 'function' || typeof video.removeEventListener !== 'function') {
                return Promise.resolve().then(playAction);
            }
            let onError, onPlaying;
            const mediaError = new Promise((_, reject) => {
                onError = () => {
                    const detail = video.error?.message || video.error?.code || 'media element error';
                    reject(new Error(`${label} media error: ${detail}`));
                };
                video.addEventListener('error', onError, {once: true});
            });
            const waitForPlayback = async () => {
                const result = await playAction();
                if (result === false || (video.readyState >= 2 && !video.paused)) return result;
                await new Promise(resolve => {
                    onPlaying = () => resolve(true);
                    video.addEventListener('playing', onPlaying, {once: true});
                    if (video.readyState >= 2 && !video.paused) resolve(true);
                });
                return result;
            };
            return Promise.race([waitForPlayback(), mediaError])
                .finally(() => {
                    video.removeEventListener('error', onError);
                    if (onPlaying) video.removeEventListener('playing', onPlaying);
                });
        };
        // UI debounce flag to briefly disable play buttons after a click to give feedback and avoid rapid duplicates.
        const playClicksDisabled = ref(false);
        const languageNames = typeof Intl !== 'undefined' && typeof Intl.DisplayNames === 'function'
            ? new Intl.DisplayNames([navigator.language || 'en'], {type: 'language'})
            : null;

        const thumbnailsEnabled = ref(true);

        const theme = ref('system');
        let desktopThemeAccent = 'blue';

        const contentModeLabels = {
            itv: 'Channels',
            vod: 'Movies',
            series: 'Series'
        };
        const SUPPORTED_MULTI_MODE_TYPES = new Set(['STALKER_PORTAL', 'XTREME_API']);
        const RECENTLY_PLAYED_BOOKMARKS_CATEGORY_ID = '__recently_played_bookmarks__';
        const RECENTLY_PLAYED_BOOKMARKS_CATEGORY_NAME = 'Recent';
        const RECENT_BOOKMARK_LIMIT = 25;
        const RECENT_BOOKMARK_STORAGE_KEY = 'uiptv_recently_played_bookmarks_v1';

        const createModeState = () => ({
            viewState: 'accounts',
            categoryId: null,
            categories: [],
            channels: [],
            episodes: [],
            selectedSeason: '',
            selectedEpisodeId: '',
            selectedEpisodeNum: '',
            selectedEpisodeName: '',
            selectedSeriesId: '',
            selectedSeriesCategoryId: '',
            detail: null
        });

        const createStickyStates = () => ({
            itv: createModeState(),
            vod: createModeState(),
            series: createModeState()
        });

        const stickyStates = ref(createStickyStates());

        const getModeState = (mode = contentMode.value) => stickyStates.value[mode];
        const selectedSeriesSeason = ref('');
        const seriesDetail = ref(null);
        const vodDetail = ref(null);
        const seriesDetailLoading = ref(false);
        const vodDetailLoading = ref(false);

        const resolveEpisodeSeason = (episode) => {
            if (!episode) return '';
            const rawSeason = String(episode.season || '').trim();
            if (rawSeason) {
                const numeric = rawSeason.replace(/[^0-9]/g, '');
                if (numeric) return String(parseInt(numeric, 10));
            }
            const name = String(episode.name || '');
            const sMatch = name.match(/(?:season|s)\s*([0-9]{1,2})/i);
            if (sMatch?.[1]) return String(parseInt(sMatch[1], 10));
            const sxe = name.match(/[sS]\s*([0-9]{1,2})\s*[eE]\s*[0-9]{1,3}/);
            if (sxe?.[1]) return String(parseInt(sxe[1], 10));
            const xMatch = name.match(/([0-9]{1,2})\s*x\s*[0-9]{1,3}/i);
            if (xMatch?.[1]) return String(parseInt(xMatch[1], 10));
            return '';
        };

        const normalizeTitle = (value) => (value || '')
            .toString()
            .toLowerCase()
            .replace(/[^a-z0-9 ]/g, ' ')
            .replace(/\s+/g, ' ')
            .trim();

        const normalizeLanguageCode = (value) => {
            const normalized = String(value || '').trim().toLowerCase();
            if (!normalized || normalized === 'und' || normalized === 'unk' || normalized === 'unknown') {
                return '';
            }
            return normalized;
        };

        const humanizeToken = (value) => {
            const normalized = String(value || '').trim().replace(/[_-]+/g, ' ');
            if (!normalized) {
                return '';
            }
            return normalized.replace(/\b\w/g, (letter) => letter.toUpperCase());
        };

        const displayLanguage = (value) => {
            const normalized = normalizeLanguageCode(value);
            if (!normalized) {
                return 'Unknown';
            }
            if (!languageNames) {
                return humanizeToken(normalized);
            }
            try {
                return languageNames.of(normalized) || humanizeToken(normalized);
            } catch (_) {
                const base = normalized.split('-')[0];
                try {
                    return languageNames.of(base) || humanizeToken(normalized);
                } catch (_) {
                    return humanizeToken(normalized);
                }
            }
        };

        const normalizeTrackLabel = (value) => {
            const normalized = String(value || '').trim();
            const lower = normalized.toLowerCase();
            if (!normalized || lower === 'und' || lower === 'unk' || lower === 'unknown') {
                return '';
            }
            return normalized;
        };

        const formatVideoTrackLabel = (track) => {
            if (!track) return 'Auto';
            const height = Number(track.height || 0);
            const width = Number(track.width || 0);
            const bandwidth = Number(track.bandwidth || 0);
            const fps = Number(track.frameRate || 0);
            const parts = [];
            if (height >= 2160 || width >= 3840) {
                parts.push('4K');
            } else if (height > 0) {
                parts.push(`${height}p`);
            } else if (width > 0) {
                parts.push(`${width}px`);
            } else {
                parts.push('Adaptive');
            }
            if (fps >= 24) {
                parts.push(`${Math.round(fps)}fps`);
            }
            if (bandwidth > 0) {
                parts.push(`${(bandwidth / 1000000).toFixed(1)}Mbps`);
            }
            return parts.join(' ');
        };

        const formatAudioTrackLabel = (track, index = 0) => {
            const parts = [];
            const language = displayLanguage(track?.language);
            if (language) {
                parts.push(language);
            }
            const role = humanizeToken(track?.role || track?.roles?.[0]);
            if (role) {
                parts.push(role);
            }
            const label = normalizeTrackLabel(track?.label);
            if (label && label.toLowerCase() !== String(track?.language || '').trim().toLowerCase()) {
                parts.push(label);
            }
            return parts.join(' • ') || `Audio ${index + 1}`;
        };

        const formatTextTrackLabel = (track, index = 0) => {
            const parts = [];
            const language = displayLanguage(track?.language);
            if (language) {
                parts.push(language);
            }
            const kind = humanizeToken(track?.kind || track?.roles?.[0]);
            if (kind) {
                parts.push(kind);
            }
            const label = normalizeTrackLabel(track?.label);
            if (label && label.toLowerCase() !== String(track?.language || '').trim().toLowerCase()) {
                parts.push(label);
            }
            return parts.join(' • ') || `Subtitle ${index + 1}`;
        };

        const resolveEpisodeNumber = (episode) => {
            if (!episode) return '';
            const raw = String(episode.episodeNum || '').trim();
            if (raw) {
                const numeric = raw.replace(/[^0-9]/g, '');
                if (numeric) return String(parseInt(numeric, 10));
            }
            const name = String(episode.name || '');
            const sxe = name.match(/[sS]\s*([0-9]{1,2})\s*[eE]\s*([0-9]{1,3})/);
            if (sxe?.[2]) return String(parseInt(sxe[2], 10));
            const xStyle = name.match(/[0-9]{1,2}\s*x\s*([0-9]{1,3})/i);
            if (xStyle?.[1]) return String(parseInt(xStyle[1], 10));
            const ep = name.match(/(?:episode|ep)\s*([0-9]{1,3})/i);
            if (ep?.[1]) return String(parseInt(ep[1], 10));
            return '';
        };

        const resolvePlaybackSeason = (episode) => {
            const resolved = resolveEpisodeSeason(episode);
            return resolved ? String(resolved) : '';
        };

        const resolvePlaybackEpisodeNumber = (episode) => {
            const resolved = resolveEpisodeNumber(episode);
            return resolved ? String(resolved) : '';
        };

        const cleanEpisodeTitle = (value) => {
            if (!value) return '';
            return value
                .replace(/^\s*season\s*\d+\s*[-:]\s*/i, '')
                .replace(/^\s*s\d+\s*[-:]\s*/i, '')
                .replace(/^\s*s\d+\s*e\d+\s*[-:]\s*/i, '')
                .replace(/^\s*\d+\s*x\s*\d+\s*[-:]\s*/i, '')
                .trim();
        };

        const getEpisodeDisplayTitle = (episode, idx = 0) => {
            const cleaned = cleanEpisodeTitle(String(episode?.name || ''));
            return cleaned || `Episode ${idx + 1}`;
        };

        const digitsOnly = (value) => String(value || '').replace(/[^0-9]/g, '');

        const findTargetSeriesEpisode = (episodeList, target = {}) => {
            const list = Array.isArray(episodeList) ? episodeList : [];
            if (!list.length) return null;
            const targetId = String(target.episodeId || '').trim();
            const targetSeason = digitsOnly(target.season);
            const targetEpisodeNum = digitsOnly(target.episodeNum);
            const targetName = normalizeTitle(cleanEpisodeTitle(target.episodeName || ''));

            const byId = targetId ? list.filter(ep => String(ep?.channelId || ep?.id || '').trim() === targetId) : [];
            if (byId.length) {
                const byIdSeasonEp = byId.find(ep => {
                    const season = digitsOnly(resolveEpisodeSeason(ep));
                    const epNo = digitsOnly(resolveEpisodeNumber(ep));
                    return (!targetSeason || season === targetSeason) && (!targetEpisodeNum || epNo === targetEpisodeNum);
                });
                if (byIdSeasonEp) return byIdSeasonEp;
                const byIdSeason = targetSeason ? byId.find(ep => digitsOnly(resolveEpisodeSeason(ep)) === targetSeason) : null;
                if (byIdSeason) return byIdSeason;
                return byId[0];
            }

            if (targetSeason && targetEpisodeNum) {
                const bySeasonEpisode = list.find(ep =>
                    digitsOnly(resolveEpisodeSeason(ep)) === targetSeason
                    && digitsOnly(resolveEpisodeNumber(ep)) === targetEpisodeNum
                );
                if (bySeasonEpisode) return bySeasonEpisode;
            }

            if (targetName) {
                const byName = list.find(ep => normalizeTitle(cleanEpisodeTitle(ep?.name || '')) === targetName);
                if (byName) return byName;
            }

            const watchedInSeason = targetSeason
                ? list.find(ep => ep?.watched && digitsOnly(resolveEpisodeSeason(ep)) === targetSeason)
                : null;
            if (watchedInSeason) return watchedInSeason;

            const watchedAny = list.find(ep => ep?.watched);
            if (watchedAny) return watchedAny;

            if (targetSeason) {
                const firstInSeason = list.find(ep => digitsOnly(resolveEpisodeSeason(ep)) === targetSeason);
                if (firstInSeason) return firstInSeason;
            }

            return list[0];
        };

        const resolvePreferredSeriesSeason = (episodeList, fallbackSeason = '', target = {}) => {
            const targetSeason = digitsOnly(target.season);
            if (targetSeason) return targetSeason;
            const watchedEpisode = (Array.isArray(episodeList) ? episodeList : []).find(ep => ep?.watched);
            const watchedSeason = resolveEpisodeSeason(watchedEpisode);
            if (watchedSeason) return watchedSeason;
            return String(fallbackSeason || '');
        };

        const getSeriesEpisodeAnchorId = (episode) => {
            const idPart = String(episode?.channelId || episode?.id || episode?.dbId || '').trim();
            const season = resolveEpisodeSeason(episode) || '0';
            const epNum = resolveEpisodeNumber(episode) || '0';
            return `series-ep-${idPart || `${season}-${epNum}`}-${season}-${epNum}`;
        };

        const scrollToSelectedWatchedEpisode = async () => {
            if (contentMode.value !== 'series' || viewState.value !== 'episodes') return;
            const modeState = getModeState('series');
            const targetEpisode = findTargetSeriesEpisode(filteredSeriesEpisodes.value, {
                episodeId: modeState.selectedEpisodeId,
                season: modeState.selectedSeason || selectedSeriesSeason.value,
                episodeNum: modeState.selectedEpisodeNum,
                episodeName: modeState.selectedEpisodeName
            });
            if (!targetEpisode) return;
            const anchorId = getSeriesEpisodeAnchorId(targetEpisode);
            if (!anchorId) return;
            for (let i = 0; i < 4; i++) {
                await nextTick();
            }
            requestAnimationFrame(() => {
                const node = document.getElementById(anchorId);
                if (!node) return;
                node.scrollIntoView({behavior: 'smooth', block: 'center', inline: 'nearest'});
            });
        };

        const seriesSeasonTabs = computed(() => {
            if (contentMode.value !== 'series' || viewState.value !== 'episodes') return [];
            const unique = new Set();
            for (const episode of (episodes.value || [])) {
                const season = resolveEpisodeSeason(episode);
                if (season) unique.add(season);
            }
            return Array.from(unique)
                .sort((a, b) => Number(a) - Number(b))
                .map(s => ({value: s, label: `Season ${s}`}));
        });

        const episodeSeasonOrDefault = (episode) => resolveEpisodeSeason(episode) || '1';

        const selectedBingeWatchSeason = computed(() => {
            const selected = String(selectedSeriesSeason.value || '').trim();
            if (selected) return selected;
            const firstTab = seriesSeasonTabs.value[0]?.value;
            if (firstTab) return String(firstTab);
            const firstEpisode = (episodes.value || [])[0];
            return episodeSeasonOrDefault(firstEpisode);
        });

        const bingeWatchSeasonEpisodes = computed(() => {
            const season = String(selectedBingeWatchSeason.value || '1');
            return (episodes.value || []).filter(episode => episodeSeasonOrDefault(episode) === season);
        });

        const bingeWatchButtonLabel = computed(() => {
            const seasonNumber = Number.parseInt(String(selectedBingeWatchSeason.value || '1').replace(/[^0-9]/g, ''), 10);
            const season = Number.isFinite(seasonNumber) ? Math.max(seasonNumber, 1) : 1;
            return `Binge Watch S${String(season).padStart(2, '0')}`;
        });

        const canBingeWatchSeason = computed(() => {
            const modeState = getModeState('series');
            return contentMode.value === 'series'
                && viewState.value === 'episodes'
                && !!currentContext.value.accountId
                && !!modeState.selectedSeriesId
                && bingeWatchSeasonEpisodes.value.length > 0;
        });

        const ensureSeriesSeasonSelected = () => {
            if (contentMode.value !== 'series' || viewState.value !== 'episodes') return;
            const tabs = seriesSeasonTabs.value;
            if (!tabs.length) {
                selectedSeriesSeason.value = '';
                const modeState = getModeState('series');
                modeState.selectedSeason = '';
                return;
            }
            const exists = tabs.some(t => t.value === selectedSeriesSeason.value);
            if (!exists) {
                selectedSeriesSeason.value = tabs[0].value;
            }
            const modeState = getModeState('series');
            modeState.selectedSeason = selectedSeriesSeason.value;
        };

        const selectSeriesSeason = (season) => {
            selectedSeriesSeason.value = String(season || '');
            const modeState = getModeState('series');
            modeState.selectedSeason = selectedSeriesSeason.value;
        };

        const formatRating = (value) => {
            if (!value) return '';
            const num = Number(value);
            if (!Number.isFinite(num) || num <= 0) return '';
            return num.toFixed(1);
        };

        const getEpisodeSubtitle = (episode) => {
            const line1 = [];
            if (episode?.rating) line1.push(`Rating: ${formatRating(episode.rating)}`);
            if (episode?.releaseDate) line1.push(`Release: ${formatShortDate(episode.releaseDate)}`);
            const line2 = episode?.description ? episode.description : '';
            return [line1.join(' · '), line2].filter(Boolean).join('\n');
        };

        const formatShortDate = (value) => {
            const raw = String(value || '').trim();
            if (!raw) return '';
            const d = new Date(raw);
            if (!Number.isNaN(d.getTime())) {
                const day = new Intl.DateTimeFormat('en', {day: 'numeric', timeZone: 'UTC'}).format(d);
                const month = new Intl.DateTimeFormat('en', {month: 'short', timeZone: 'UTC'}).format(d);
                const year = new Intl.DateTimeFormat('en', {year: 'numeric', timeZone: 'UTC'}).format(d);
                return `${day} ${month} ${year}`;
            }
            const m = raw.match(/^(\d{4})-(\d{2})-(\d{2})/);
            if (m) {
                const tmp = new Date(`${m[1]}-${m[2]}-${m[3]}T00:00:00Z`);
                if (!Number.isNaN(tmp.getTime())) {
                    const day = new Intl.DateTimeFormat('en', {day: 'numeric', timeZone: 'UTC'}).format(tmp);
                    const month = new Intl.DateTimeFormat('en', {month: 'short', timeZone: 'UTC'}).format(tmp);
                    return `${day} ${month} ${m[1]}`;
                }
            }
            return raw;
        };

        const enrichEpisodesFromMeta = (items, detail) => {
            const episodesList = Array.isArray(items) ? items : [];
            const metaList = Array.isArray(detail?.episodesMeta) ? detail.episodesMeta : [];
            if (!episodesList.length || !metaList.length) return episodesList;

            const bySeasonEpisode = new Map();
            const byTitle = new Map();
            for (const row of metaList) {
                const season = String(row?.season || '').replace(/[^0-9]/g, '');
                const episodeNum = String(row?.episodeNum || '').replace(/[^0-9]/g, '');
                if (season && episodeNum) {
                    bySeasonEpisode.set(`${parseInt(season, 10)}:${parseInt(episodeNum, 10)}`, row);
                }
                const titleKey = normalizeTitle(row?.title || '');
                if (titleKey) byTitle.set(titleKey, row);
            }

            return episodesList.map((episode) => {
                const season = resolveEpisodeSeason(episode);
                const epNum = resolveEpisodeNumber(episode);
                let meta = null;
                if (season && epNum) {
                    meta = bySeasonEpisode.get(`${season}:${epNum}`) || null;
                }
                if (!meta) {
                    meta = byTitle.get(normalizeTitle(cleanEpisodeTitle(episode?.name || ''))) || null;
                }
                if (!meta) return episode;
                return {
                    ...episode,
                    logo: resolveLogoUrl(meta.logo || episode.logo),
                    description: episode.description || meta.plot || '',
                    releaseDate: episode.releaseDate || meta.releaseDate || '',
                    season: episode.season || meta.season || '',
                    episodeNum: episode.episodeNum || meta.episodeNum || '',
                    rating: episode.rating || meta.rating || ''
                };
            });
        };

        const mergeDetailIfBlank = (target, source, key) => {
            const current = String(target?.[key] || '').trim();
            const incoming = String(source?.[key] || '').trim();
            if (!current && incoming) target[key] = incoming;
        };

        const getImdbUrl = () => {
            const detail = contentMode.value === 'vod' ? vodDetail.value : seriesDetail.value;
            if (!detail) return '';
            if (detail.imdbUrl) return detail.imdbUrl;
            const imdbId = detail.tmdb || '';
            if (/^tt\d+$/i.test(imdbId)) return `https://www.imdb.com/title/${imdbId}/`;
            return '';
        };

        const applyModeState = (mode = contentMode.value) => {
            const state = getModeState(mode);
            categories.value = [...(state.categories || [])];
            channels.value = [...(state.channels || [])];
            episodes.value = [...(state.episodes || [])];
            currentContext.value.categoryId = state.categoryId || null;
            viewState.value = state.viewState === 'accounts' ? 'categories' : state.viewState;
            if (isCompactDrilldown.value) {
                updateWideDrilldownPanel();
            }
            if (mode === 'series') {
                selectedSeriesSeason.value = state.selectedSeason || '';
                seriesDetail.value = state.detail || null;
                ensureSeriesSeasonSelected();
            } else if (mode === 'vod') {
                vodDetail.value = state.detail || null;
            }
        };

        const searchPlaceholder = computed(() => {
            if (activeTab.value === 'accounts') {
                if (viewState.value === 'accounts') return 'Search accounts...';
                if (viewState.value === 'categories') return 'Search categories...';
                if (viewState.value === 'channels') return `Search ${contentModeLabels[contentMode.value].toLowerCase()}...`;
                if (viewState.value === 'episodes') return 'Search episodes...';
            }
            if (activeTab.value === 'bookmarks') return 'Search favourites...';
            if (activeTab.value === 'watchingNow') return 'Search series or movies...';
            return 'Search...';
        });
        const searchFieldVisible = computed(() =>
            searchVisible.value || !!String(searchQuery.value || '').trim()
        );

        const clearSearch = (hide = true) => {
            searchQuery.value = '';
            if (hide) {
                searchVisible.value = false;
            }
        };

        const formatAccountType = (type) => {
            const normalized = String(type || '').toUpperCase();
            if (normalized === 'STALKER_PORTAL') return 'Stalker account';
            if (normalized === 'XTREME_API') return 'Xtreme account';
            if (normalized === 'M3U8_LOCAL') return 'M3U local account';
            if (normalized === 'M3U8_URL') return 'M3U account';
            return normalized ? normalized.replace(/_/g, ' ').toLowerCase().replace(/\b\w/g, c => c.toUpperCase()) : 'Account';
        };

        const currentAccount = computed(() => {
            const accountId = String(selectedAccountId.value || currentContext.value.accountId || '');
            return (accounts.value || []).find(account => String(account?.dbId || '') === accountId) || null;
        });

        const currentAccountName = computed(() => currentAccount.value?.accountName || 'Select an account');
        const currentAccountTypeLabel = computed(() => formatAccountType(currentAccount.value?.type || currentContext.value.accountType || ''));

        const currentCategoryTitle = computed(() => {
            const categoryId = String(currentContext.value.categoryId || '');
            if (!categoryId) return contentModeLabels[contentMode.value] || 'Content';
            const category = (categories.value || []).find(item =>
                String(item?.dbId || item?.categoryId || '') === categoryId
            );
            return category?.title || contentModeLabels[contentMode.value] || 'Content';
        });

        const contentPanelTitle = computed(() => {
            if (viewState.value === 'vodDetail') return 'Movie Detail';
            if (viewState.value === 'episodes') return 'Episodes';
            return contentModeLabels[contentMode.value] || 'Content';
        });

        const supportsVodSeriesForSelectedAccount = computed(() => {
            const accountType = String(currentContext.value.accountType || '').toUpperCase();
            return SUPPORTED_MULTI_MODE_TYPES.has(accountType);
        });

        const isPinnedAccount = (account) => {
            const raw = account?.pinToTop;
            if (raw === true || raw === 1) return true;
            if (raw === false || raw === 0 || raw == null) return false;
            const s = String(raw).trim().toLowerCase();
            return s === 'true' || s === '1' || s === 'yes' || s === 'y';
        };

        const DEFAULT_PIN_SVG = {
            viewBox: '0 0 320 320',
            stemPath: 'm 289.99122,309.99418 c -0.66028,0.58344 -50.08221,-43.19021 -52.50936,-45.29992 -2.42734,-2.10956 -51.06934,-43.57426 -52.83626,-46.26739 -1.76673,-2.69328 13.04928,-12.78624 13.70956,-13.36969 0.66024,-0.58341 12.52054,-14.06148 14.94736,-11.95215 2.42733,2.10957 37.03325,55.97684 38.80018,58.66996 1.76673,2.69328 38.54876,57.6358 37.88852,58.21919 z',
            headPath: 'm 56.34936,106.22036 c 20.30938,0.88278 45.68909,32.12704 73.173,75.95489 18.76942,29.93108 45.31357,11.58173 54.19751,2.7927 8.31501,-8.2259 25.42173,-32.179 -3.72915,-51.99008 -42.68539,-29.00919 -72.93354,-55.50764 -73.173,-75.954905 L 81.58356,81.621661 Z',
            stemFill: '#cad2d2',
            headFill: '#e30000'
        };

        const resolvePinSvg = (account) => ({
            viewBox: account?.pinSvgViewBox || DEFAULT_PIN_SVG.viewBox,
            stemPath: account?.pinSvgStemPath || DEFAULT_PIN_SVG.stemPath,
            headPath: account?.pinSvgHeadPath || DEFAULT_PIN_SVG.headPath,
            stemFill: account?.pinSvgStemFill || DEFAULT_PIN_SVG.stemFill,
            headFill: account?.pinSvgHeadFill || DEFAULT_PIN_SVG.headFill
        });

        const resolvePinColor = () => {
            let activeTheme = theme.value;
            if (activeTheme === 'system') {
                const prefersLight = window.matchMedia && window.matchMedia('(prefers-color-scheme: light)').matches;
                activeTheme = prefersLight ? 'light' : 'dark';
            }
            return activeTheme === 'dark' ? '#e6edf7' : '#1f2937';
        };

        const numericDbId = (account) => {
            const value = Number.parseInt(String(account?.dbId || ''), 10);
            return Number.isFinite(value) ? value : Number.MAX_SAFE_INTEGER;
        };

        const sortedAccounts = computed(() => {
            const list = Array.isArray(accounts.value) ? [...accounts.value] : [];
            list.sort((a, b) => {
                const aPinned = isPinnedAccount(a);
                const bPinned = isPinnedAccount(b);
                if (aPinned !== bPinned) return aPinned ? -1 : 1;
                const byId = numericDbId(a) - numericDbId(b);
                if (byId !== 0) return byId;
                return String(a?.accountName || '').localeCompare(String(b?.accountName || ''), undefined, {sensitivity: 'base'});
            });
            return list;
        });

        const matchesAccountTypeFilter = (account, filter) => {
            const type = String(account?.type || '').toUpperCase();
            if (filter === 'stalker') return type === 'STALKER_PORTAL';
            if (filter === 'xtreme') return type === 'XTREME_API';
            if (filter === 'm3u') return type === 'M3U8_LOCAL' || type === 'M3U8_URL';
            return true;
        };

        const filteredAccounts = computed(() => {
            const q = searchQuery.value.toLowerCase();
            const list = sortedAccounts.value.filter(account => matchesAccountTypeFilter(account, selectedAccountTypeFilter.value));
            if (!q) return list;
            return list.filter(a => (a.accountName || '').toLowerCase().includes(q));
        });

        const filteredCategories = computed(() => {
            if (!searchQuery.value) return categories.value;
            return categories.value.filter(c => (c.title || '').toLowerCase().includes(searchQuery.value.toLowerCase()));
        });

        const filteredChannels = computed(() => {
            const query = String(searchQuery.value || '').trim().toLowerCase();
            const visible = channels.value.filter(channel =>
                !query || String(channel.name || '').toLowerCase().includes(query)
            );
            if (contentMode.value !== 'itv') return visible;
            const bookmarked = [];
            const remaining = [];
            for (const channel of visible) {
                (isChannelBookmarked(channel) ? bookmarked : remaining).push(channel);
            }
            return [...bookmarked, ...remaining];
        });

        const filteredEpisodes = computed(() => {
            if (!searchQuery.value) return episodes.value;
            return episodes.value.filter(c => (c.name || '').toLowerCase().includes(searchQuery.value.toLowerCase()));
        });

        const filteredSeriesEpisodes = computed(() => {
            if (contentMode.value !== 'series' || viewState.value !== 'episodes') return filteredEpisodes.value;
            const list = filteredEpisodes.value || [];
            if (!selectedSeriesSeason.value) return list;
            return list.filter(ep => resolveEpisodeSeason(ep) === selectedSeriesSeason.value);
        });

        const getRecentBookmarkKey = (bookmark = {}) => {
            const channelId = String(bookmark.channelId || bookmark.id || '').trim();
            const channelKey = channelId || normalizePlaybackName(bookmark.channelName || bookmark.name || '');
            if (!channelKey) return '';
            const identity = [
                String(bookmark.accountName || '').trim(),
                normalizePlaybackMode(bookmark.accountAction || bookmark.mode || 'itv'),
                channelKey
            ];
            return JSON.stringify(identity);
        };

        const getLegacyRecentBookmarkNameKey = (bookmark = {}) => {
            const accountName = String(bookmark.accountName || '').trim();
            const channelName = normalizePlaybackName(bookmark.channelName || bookmark.name || '');
            if (!accountName || !channelName) return '';
            return `legacy:${JSON.stringify([
                accountName,
                normalizePlaybackMode(bookmark.accountAction || bookmark.mode || 'itv'),
                channelName
            ])}`;
        };

        const sanitizeRecentBookmarkEntry = (entry = {}) => {
            const key = String(entry.key || entry.bookmarkId || '').trim();
            if (!key) return null;
            return {
                key,
                playCount: Math.max(1, Number.parseInt(String(entry.playCount || 1), 10) || 1),
                lastPlayedAt: Math.max(0, Number.parseInt(String(entry.lastPlayedAt || 0), 10) || 0),
                channelName: String(entry.channelName || '').trim(),
                accountName: String(entry.accountName || '').trim(),
                mode: normalizePlaybackMode(entry.mode || 'itv'),
                snapshot: bookmarkWatchUtils.recentPlaybackSnapshot(entry.snapshot)
            };
        };

        const sortRecentBookmarkEntries = (entries) => {
            return [...(entries || [])].sort((a, b) => {
                const byCount = Number(b.playCount || 0) - Number(a.playCount || 0);
                if (byCount !== 0) return byCount;
                const byTime = Number(b.lastPlayedAt || 0) - Number(a.lastPlayedAt || 0);
                if (byTime !== 0) return byTime;
                return String(a.channelName || '').localeCompare(String(b.channelName || ''), undefined, {sensitivity: 'base'});
            });
        };

        const loadRecentBookmarkHistory = () => {
            try {
                const raw = localStorage.getItem(RECENT_BOOKMARK_STORAGE_KEY);
                const parsed = raw ? JSON.parse(raw) : [];
                if (!Array.isArray(parsed)) {
                    recentBookmarkHistory.value = [];
                    return;
                }
                recentBookmarkHistory.value = sortRecentBookmarkEntries(parsed
                    .map(sanitizeRecentBookmarkEntry)
                    .filter(Boolean))
                    .slice(0, RECENT_BOOKMARK_LIMIT);
            } catch (_) {
                recentBookmarkHistory.value = [];
            }
        };

        const saveRecentBookmarkHistory = (items) => {
            const normalized = sortRecentBookmarkEntries((items || [])
                .map(sanitizeRecentBookmarkEntry)
                .filter(Boolean))
                .slice(0, RECENT_BOOKMARK_LIMIT);
            recentBookmarkHistory.value = normalized;
            try {
                localStorage.setItem(RECENT_BOOKMARK_STORAGE_KEY, JSON.stringify(normalized));
            } catch (_) {
                // Browsers can deny storage in private sessions; the in-memory list still works for this tab.
            }
        };

        const recordRecentlyPlayedBookmark = (bookmark) => {
            const key = getRecentBookmarkKey(bookmark);
            if (!key) return;
            const existing = recentBookmarkHistory.value.find(entry => String(entry.key || '') === key
                || String(entry.key || '') === String(bookmark?.dbId || bookmark?.bookmarkId || '')
                || (!String(entry.key || '').startsWith('[') && getLegacyRecentBookmarkNameKey(entry) === getLegacyRecentBookmarkNameKey(bookmark)));
            const nextEntry = {
                key,
                playCount: (Number(existing?.playCount || 0) || 0) + 1,
                lastPlayedAt: Date.now(),
                channelName: String(bookmark?.channelName || bookmark?.name || '').trim(),
                accountName: String(bookmark?.accountName || '').trim(),
                mode: normalizePlaybackMode(bookmark?.accountAction || bookmark?.mode || 'itv'),
                snapshot: bookmarkWatchUtils.recentPlaybackSnapshot(bookmark)
            };
            saveRecentBookmarkHistory([
                nextEntry,
                ...recentBookmarkHistory.value.filter(entry =>
                    String(entry.key || '') !== key
                    && String(entry.key || '') !== String(bookmark?.dbId || bookmark?.bookmarkId || '').trim())
            ]);
        };

        const removeRecentlyPlayedBookmark = (bookmark) => {
            const key = getRecentBookmarkKey(bookmark);
            if (!key) return;
            const legacyKey = String(bookmark?.dbId || bookmark?.bookmarkId || '').trim();
            saveRecentBookmarkHistory(recentBookmarkHistory.value.filter(entry =>
                String(entry.key || '') !== key && String(entry.key || '') !== legacyKey));
        };

        const clearRecentlyPlayedBookmarks = () => saveRecentBookmarkHistory([]);

        const toggleSettingsMenu = () => {
            settingsMenuOpen.value = !settingsMenuOpen.value;
        };

        const closeClearRecentConfirm = () => {
            clearRecentConfirmOpen.value = false;
        };

        const requestClearRecent = () => {
            settingsMenuOpen.value = false;
            if (recentBookmarkHistory.value.length > 0) {
                clearRecentConfirmOpen.value = true;
            }
        };

        const confirmClearRecent = () => {
            clearRecentlyPlayedBookmarks();
            closeClearRecentConfirm();
        };

        const recentBookmarkEntryMap = computed(() => {
            const map = new Map();
            for (const entry of recentBookmarkHistory.value || []) {
                map.set(String(entry.key || ''), entry);
                if (!String(entry.key || '').startsWith('[')) {
                    const legacyNameKey = getLegacyRecentBookmarkNameKey(entry);
                    if (legacyNameKey) map.set(legacyNameKey, entry);
                }
            }
            return map;
        });

        const recentlyPlayedBookmarks = computed(() => bookmarkWatchUtils.recentPlaybackItems(
            recentBookmarkHistory.value, bookmarks.value, getRecentBookmarkKey, getLegacyRecentBookmarkNameKey, RECENT_BOOKMARK_LIMIT
        ));

        const matchesBookmarkSearch = (bookmark, query) => {
            if (!query) return true;
            const q = String(query || '').toLowerCase();
            return (bookmark.channelName || '').toLowerCase().includes(q)
                || (bookmark.accountName || '').toLowerCase().includes(q);
        };

        const isRecentlyPlayedBookmarksSelected = computed(() =>
            String(selectedBookmarkCategoryId.value || '') === RECENTLY_PLAYED_BOOKMARKS_CATEGORY_ID
        );

        const bookmarkCategoryTabs = computed(() => {
            return bookmarkWatchUtils.buildBookmarkCategoryTabs(
                {
                    id: RECENTLY_PLAYED_BOOKMARKS_CATEGORY_ID,
                    name: RECENTLY_PLAYED_BOOKMARKS_CATEGORY_NAME,
                    itemCount: recentlyPlayedBookmarks.value.length
                },
                bookmarkCategories.value,
                {id: '', name: 'All'},
                normalizeDisplayText
            );
        });

        const canReorderBookmarks = computed(() => {
            return activeTab.value === 'bookmarks'
                && !isRecentlyPlayedBookmarksSelected.value
                && !String(searchQuery.value || '').trim();
        });

        const filteredBookmarks = computed(() => {
            const selectedCategoryId = String(selectedBookmarkCategoryId.value || '');
            const byCategory = isRecentlyPlayedBookmarksSelected.value
                ? recentlyPlayedBookmarks.value
                : selectedCategoryId
                ? bookmarks.value.filter(b => String(b?.categoryId || '') === selectedCategoryId)
                : bookmarks.value;
            const q = searchQuery.value.toLowerCase();
            return byCategory.filter(bookmark => matchesBookmarkSearch(bookmark, q));
        });

        const bookmarkCardTitle = computed(() => {
            if (isRecentlyPlayedBookmarksSelected.value) return '';
            return canReorderBookmarks.value ? 'Drag to reorder' : 'Clear search to reorder favourites';
        });

        const bookmarkEmptyTitle = computed(() => {
            if (isRecentlyPlayedBookmarksSelected.value) return 'No recently played channels';
            return 'No favourites';
        });

        const bookmarkEmptyDetail = computed(() => {
            if (isRecentlyPlayedBookmarksSelected.value) return '';
            return 'Save channels from the Channels screen.';
        });

        const bookmarkStatusText = computed(() => {
            if (isRecentlyPlayedBookmarksSelected.value) {
                return `${filteredBookmarks.value.length} recently played shown`;
            }
            return `${filteredBookmarks.value.length} favourites shown`;
        });

        const filteredWatchingNowRows = computed(() => {
            const q = String(searchQuery.value || '').trim().toLowerCase();
            if (!q) return watchingNowRows.value;
            return (watchingNowRows.value || []).filter(row => {
                if ((row?.seriesTitle || '').toLowerCase().includes(q)) return true;
                if ((row?.accountName || '').toLowerCase().includes(q)) return true;
                return false;
            });
        });

        const filteredWatchingNowVodRows = computed(() => {
            const q = String(searchQuery.value || '').trim().toLowerCase();
            if (!q) return watchingNowVodRows.value;
            return (watchingNowVodRows.value || []).filter(row => {
                if ((row?.vodName || '').toLowerCase().includes(q)) return true;
                if ((row?.accountName || '').toLowerCase().includes(q)) return true;
                return false;
            });
        });

        const normalizeDisplayText = (value) =>
            window.UIPTVPlaybackUtils?.normalizeDisplayText
                ? window.UIPTVPlaybackUtils.normalizeDisplayText(value)
                : String(value ?? '');
        const getVodPlot = (item) => {
            if (!item) return '';
            const candidate = item.plot || item.description || item.overview || '';
            const normalized = String(normalizeDisplayText(candidate) || '').trim();
            return normalized || String(candidate || '').trim();
        };
        const APP_TITLE = 'UIPTV';
        const currentChannelName = computed(() => currentChannel.value ? normalizeDisplayText(currentChannel.value.name) : '');
        const currentChannelDebugTitle = computed(() => {
            const name = String(normalizeDisplayText(currentChannelName.value) || '').trim();
            const mode = String(playbackMode.value || '').trim();
            if (!name) return '';
            return mode ? `${name} - ${mode}` : name;
        });
        const hasPlayerContent = computed(() =>
            !!currentChannel.value || !!isPlaying.value || !!playbackLoading.value || !!playbackError.value
        );
        const playerPanelVisible = computed(() => hasPlayerContent.value && !playerManuallyHidden.value);
        const wideViewLayoutActive = computed(() => wideViewActive.value && playerPanelVisible.value);
        const isCompactDrilldown = computed(() => wideViewLayoutActive.value || contentStageNarrow.value);
        const isExpandedPlayerAccordion = computed(() =>
            playerPanelVisible.value && (isCompactDrilldown.value || narrowViewport.value)
        );
        const playbackSeekable = computed(() => Number.isFinite(playbackDuration.value) && playbackDuration.value > 0);

        const setBrowserTitle = () => {
            const channelTitle = String(currentChannelDebugTitle.value || '').trim();
            document.title = channelTitle ? `${channelTitle} | ${APP_TITLE}` : APP_TITLE;
        };

        const playbackUtils = window.UIPTVPlaybackUtils;
        const isTsLikeUrl = (url, manifestType = '', mode = '') => playbackUtils.isTsLikeUrl(url, manifestType, mode);
        const canUseMpegts = () => playbackUtils.canUseMpegts();
        const resolvePlaybackModeLabel = (url, engine = '', formatHint = '') => playbackUtils.resolvePlaybackModeLabel(url, engine, formatHint);
        const isWebPlaybackProxyAllowed = (accountId = currentContext.value.accountId) => {
            const normalizedAccountId = String(accountId || '').trim();
            const account = normalizedAccountId ? accounts.value.find(account =>
                String(account?.dbId || '').trim() === normalizedAccountId
            ) : null;
            return playbackUtils.shouldUseWebPlaybackProxy(webPlaybackProxyEnabled.value, account?.webPlaybackProxy);
        };
        const buildProxyStreamUrl = (url, accountId) =>
            isWebPlaybackProxyAllowed(accountId) ? playbackUtils.buildProxyStreamUrl(url) : '';
        // The setting controls whether playback starts through the proxy. A failed
        // cross-origin HLS request still needs a proxy recovery path when that is off.
        const buildProxyStreamFallbackUrl = (url) => playbackUtils.buildProxyStreamUrl(url);
        const resolveMpegTsPlaybackUrl = (url) => playbackUtils.resolveMpegTsPlaybackUrl(url);
        const describeMpegTsFailure = (error) => playbackUtils.describeMpegTsFailure(error);
        const isBrowserUnsupportedMediaError = (error) => playbackUtils.isBrowserUnsupportedMediaError(error);
        const describeUnsupportedHlsManifest = (manifest) => playbackUtils?.describeUnsupportedHlsManifest?.(manifest) || '';
        const isMaxQualityEnabled = () => playbackUtils?.getShakaMaxQuality?.() === true;
        const setMaxQualityEnabled = (enabled) => playbackUtils?.setShakaMaxQuality?.(!!enabled);
        const notifyPlayerClosed = (reason = 'stop') => {
            if (!playbackUtils || typeof playbackUtils.notifyPlayerClose !== 'function') {
                return;
            }
            const channel = currentChannel.value || {};
            playbackUtils.notifyPlayerClose({
                reason,
                mode: channel.mode || '',
                channelId: channel.channelId || channel.id || '',
                accountId: channel.accountId || ''
            });
        };
        const resetPlaybackDefaults = () => {
            strategyOverrideKey = '';
            strategyOverride.value = 'auto';
            syncSharedHeader();
            syncSharedMenus();
        };

        const resolveChannelIdentity = (channel) => {
            if (!channel) return '';
            return String(channel.channelId || channel.id || channel.dbId || '').trim();
        };

        const resolveAccountName = (accountId) => {
            const account = accounts.value.find(a => String(a.dbId) === String(accountId));
            return account?.accountName || '';
        };

        const resolveAccountId = (accountName) => {
            const account = accounts.value.find(a => String(a.accountName || '') === String(accountName || ''));
            return account?.dbId || '';
        };

        const normalizePlaybackMode = (value, fallback = '') => String(value || fallback || '').trim().toLowerCase();
        const normalizePlaybackName = (value) => String(normalizeDisplayText(value) || '').trim().toLowerCase();

        const resolveDisplayName = (item = {}) => {
            const id = String(item.channelId || item.id || item.dbId || '').trim();
            const candidates = [
                item.name,
                item.seriesTitle,
                item.seriesName,
                item.title,
                item.channelName,
                item.displayName
            ];
            let name = '';
            for (const candidate of candidates) {
                const normalized = String(normalizeDisplayText(candidate) || '').trim();
                if (normalized) {
                    name = normalized;
                    break;
                }
            }
            if (name && id) {
                const idPair = `${id}:${id}`;
                if (name === id || name === idPair) {
                    for (const candidate of [item.seriesTitle, item.seriesName, item.title, item.channelName]) {
                        const normalized = String(normalizeDisplayText(candidate) || '').trim();
                        if (normalized && normalized !== name) {
                            name = normalized;
                            break;
                        }
                    }
                }
            }
            return name;
        };

        const matchesSeriesProgress = (target = {}, current = {}) => {
            const targetSeason = digitsOnly(target.season || resolvePlaybackSeason(target));
            const currentSeason = digitsOnly(current.season || '');
            if (targetSeason && currentSeason && targetSeason !== currentSeason) return false;

            const targetEpisode = digitsOnly(target.episodeNum || resolvePlaybackEpisodeNumber(target));
            const currentEpisode = digitsOnly(current.episodeNum || '');
            return !(targetEpisode && currentEpisode && targetEpisode !== currentEpisode);
        };

        const matchesCurrentPlayback = ({
                                            id = '',
                                            accountId = '',
                                            accountName = '',
                                            mode = '',
                                            name = '',
                                            season = '',
                                            episodeNum = '',
                                            bookmarkId = ''
                                        } = {}) => {
            const current = currentChannel.value;
            if (!current) return false;

            const normalizedBookmarkId = String(bookmarkId || '').trim();
            if (normalizedBookmarkId && normalizedBookmarkId === String(current.bookmarkId || '').trim()) {
                return true;
            }

            const targetMode = normalizePlaybackMode(mode);
            const currentMode = normalizePlaybackMode(current.mode);
            if (targetMode && currentMode && targetMode !== currentMode) return false;

            const targetAccountId = String(accountId || '').trim();
            const currentAccountId = String(current.accountId || '').trim();
            if (targetAccountId && currentAccountId && targetAccountId !== currentAccountId) return false;

            const targetAccountName = String(accountName || '').trim();
            const currentAccountName = String(current.accountName || resolveAccountName(current.accountId) || '').trim();
            if (targetAccountName && currentAccountName && targetAccountName !== currentAccountName) return false;

            const targetId = String(id || '').trim();
            const currentId = resolveChannelIdentity(current);
            if (targetId && currentId && targetId !== currentId) return false;

            const targetName = normalizePlaybackName(name);
            const currentName = normalizePlaybackName(current.name || current.channelName || '');
            const hasNameMatch = !!(targetName && currentName && targetName === currentName);

            if (currentMode === 'series' && !matchesSeriesProgress({season, episodeNum}, current)) {
                return false;
            }

            const hasIdMatch = !!(targetId && currentId && targetId === currentId);
            return !!(normalizedBookmarkId || hasIdMatch || hasNameMatch);
        };

        const buildPlaybackTargetKey = ({
                                            id = '',
                                            accountId = '',
                                            accountName = '',
                                            mode = '',
                                            season = '',
                                            episodeNum = '',
                                            bookmarkId = ''
                                        } = {}) => {
            return [
                normalizePlaybackMode(mode),
                String(accountId || '').trim(),
                String(accountName || '').trim(),
                String(bookmarkId || '').trim(),
                String(id || '').trim(),
                digitsOnly(season),
                digitsOnly(episodeNum)
            ].join('|');
        };

        const isActiveChannel = (channel) => matchesCurrentPlayback({
            id: resolveChannelIdentity(channel),
            accountId: channel?.accountId || currentContext.value.accountId || '',
            mode: channel?.mode || contentMode.value,
            name: channel?.name || channel?.channelName || '',
            season: resolvePlaybackSeason(channel),
            episodeNum: resolvePlaybackEpisodeNumber(channel)
        });

        const isActiveBookmark = (bookmark) => matchesCurrentPlayback({
            id: bookmark?.channelId || bookmark?.id || '',
            accountId: resolveAccountId(bookmark?.accountName),
            accountName: bookmark?.accountName || '',
            mode: bookmark?.accountAction || bookmark?.mode || 'itv',
            name: bookmark?.channelName || bookmark?.name || '',
            bookmarkId: bookmark?.dbId || ''
        });

        const isActiveWatchingNowRow = (row) => {
            if (!row) return false;
            if (matchesCurrentPlayback({
                id: row.episodeId || '',
                accountId: row.accountId || '',
                accountName: row.accountName || '',
                mode: 'series',
                name: row.episodeName || row.seriesTitle || '',
                season: row.season || '',
                episodeNum: row.episodeNum || ''
            })) {
                return true;
            }

            const current = currentChannel.value;
            if (!current || normalizePlaybackMode(current.mode) !== 'series') return false;
            const targetAccountId = String(row.accountId || '').trim();
            const currentAccountId = String(current.accountId || '').trim();
            if (targetAccountId && currentAccountId && targetAccountId !== currentAccountId) return false;

            const selectedSeriesId = String(getModeState('series').selectedSeriesId || '').trim();
            return !!selectedSeriesId && selectedSeriesId === String(row.seriesId || '').trim();
        };

        const isActiveWatchingNowVodRow = (row) => {
            if (!row) return false;
            return matchesCurrentPlayback({
                id: row.vodId || row?.playItem?.channelId || '',
                accountId: row.accountId || '',
                accountName: row.accountName || '',
                mode: 'vod',
                name: row.vodName || row?.playItem?.name || ''
            });
        };

        const isPendingPlaybackTarget = (target) => {
            if (!playbackLoading.value) return false;
            return pendingPlaybackKey.value === buildPlaybackTargetKey(target);
        };

        const isDisabledChannel = (channel) => isPendingPlaybackTarget({
            id: resolveChannelIdentity(channel),
            accountId: channel?.accountId || currentContext.value.accountId || '',
            mode: channel?.mode || contentMode.value,
            season: resolvePlaybackSeason(channel),
            episodeNum: resolvePlaybackEpisodeNumber(channel)
        });

        const isDisabledBookmark = (bookmark) => isPendingPlaybackTarget({
            id: bookmark?.channelId || bookmark?.id || '',
            accountId: resolveAccountId(bookmark?.accountName),
            accountName: bookmark?.accountName || '',
            mode: bookmark?.accountAction || bookmark?.mode || 'itv',
            bookmarkId: bookmark?.dbId || ''
        });

        const resolveLogoUrl = (logo) => {
            if (!thumbnailsEnabled.value) return '';
            const raw = String(logo || '').trim();
            if (!raw) return '';
            const lower = raw.toLowerCase();
            if (lower === 'null' || lower === 'undefined' || lower === 'none' || lower === 'n/a' || lower === 'na' || lower === '-') {
                return '';
            }
            if (/^(data:|blob:|https?:\/\/|file:)/i.test(raw)) return raw;
            if (raw.startsWith('//')) return `${window.location.protocol}${raw}`;
            if (raw.startsWith('/')) return `${window.location.origin}${raw}`;
            return `${window.location.origin}/${raw.replace(/^\.?\//, '')}`;
        };

        const fallbackInitials = (label, fallback = 'TV') => {
            const clean = normalizeDisplayText(label).replace(/[^\p{L}\p{N}\s]+/gu, ' ').trim();
            const words = clean.split(/\s+/).filter(Boolean);
            if (words.length >= 2) {
                return words.slice(0, 2).map(word => word.charAt(0).toUpperCase()).join('');
            }
            if (words.length === 1) {
                return words[0].slice(0, 2).toUpperCase();
            }
            return String(fallback || 'TV').slice(0, 3).toUpperCase();
        };

        const normalizeChannel = (channel = {}) => ({
            ...channel,
            name: resolveDisplayName(channel) || normalizeDisplayText(channel.name) || channel.name || '',
            channelName: normalizeDisplayText(channel.channelName) || channel.channelName || '',
            logo: resolveLogoUrl(channel.logo),
            watched: channel.watched === true
                || channel.watched === 1
                || String(channel.watched || '').toLowerCase() === 'true'
                || String(channel.watched || '') === '1'
        });

        const normalizeBookmark = (bookmark = {}) => ({
            ...bookmark,
            channelName: normalizeDisplayText(bookmark.channelName) || bookmark.channelName || '',
            accountName: normalizeDisplayText(bookmark.accountName) || bookmark.accountName || '',
            logo: resolveLogoUrl(bookmark.logo)
        });

        const applyDesktopEpgSetting = enabled => {
            const changed = epgEnabled.value !== enabled;
            epgEnabled.value = enabled;
            if (!enabled) { ++playerEpgRequest; playerEpgController?.abort(); playerEpg.value = null; playerEpgLoading.value = false; }
            else if (changed && isPlaying.value) refreshPlayerEpg(true);
        };
        let configRequest = 0;
        let epgLabelsLocale = '';
        const loadConfig = async () => {
            const request = ++configRequest;
            try {
                const response = await fetch(window.location.origin + '/config', {cache: 'no-store'});
                if (!response.ok) return;
                const config = await response.json();
                if (request !== configRequest) return;
                thumbnailsEnabled.value = config?.enableThumbnails !== false;
                webPlaybackProxyEnabled.value = config?.webPlaybackProxyEnabled !== false;
                const desktopTheme = ['light', 'dark', 'system'].includes(config?.themeMode) ? config.themeMode : 'light';
                if (!localStorage.getItem('uiptv_theme')) {
                    theme.value = desktopTheme;
                    applyTheme();
                }
                desktopThemeAccent = config?.themeAccent || 'blue';
                applyDesktopAccent(desktopThemeAccent);
                applyDesktopEpgSetting(config?.epgEnabled === true);
                const language = (config?.languageLocale || navigator.language || 'en').replaceAll('-', '_');
                if (language !== epgLabelsLocale) {
                    try {
                        const labels = await (await fetch('/epg-labels.json')).json();
                        if (request !== configRequest) return;
                        epgLabels.value = labels[language] || labels[language.split('_')[0]] || labels.en;
                        epgLabelsLocale = language;
                    } catch (_) { /* Keep usable labels when the translation asset cannot be loaded. */ }
                }
            } catch (_) { /* Retain the last desktop setting while the server is unreachable. */ }
        };
        const DESKTOP_ACCENTS = {
            blue: ['#0088ff', '#0066cc'],
            purple: ['#bf5af2', '#8e35b5'],
            pink: ['#ec4899', '#c2185b'],
            red: ['#ff3b30', '#c62828'],
            orange: ['#ff9500', '#b45309'],
            yellow: ['#ffcc00', '#8a6500'],
            green: ['#34c759', '#14803c'],
            graphite: ['#8e8e93', '#59595e']
        };
        const applyDesktopAccent = accentName => {
            const colors = DESKTOP_ACCENTS[String(accentName || '').toLowerCase()] || DESKTOP_ACCENTS.blue;
            const prefersLight = theme.value === 'light'
                || (theme.value === 'system' && window.matchMedia?.('(prefers-color-scheme: light)').matches);
            document.documentElement.style.setProperty('--accent', prefersLight ? colors[1] : colors[0]);
        };
        const findBookmarkForChannel = (channel) => {
            if (!channel) return null;
            if (channel.bookmarkId || channel.type === 'bookmark') {
                const byId = bookmarks.value.find(b => String(b.dbId) === String(channel.bookmarkId || channel.id));
                if (byId) return byId;
            }
            const accountName = channel.accountName || resolveAccountName(channel.accountId);
            const channelId = String(channel.channelId || channel.id || '');
            const channelName = String(channel.name || channel.channelName || '').trim().toLowerCase();
            return bookmarks.value.find(b =>
                String(b.accountName || '') === String(accountName || '') &&
                String(b.channelId || '') === channelId &&
                String(b.channelName || '').trim().toLowerCase() === channelName
            ) || null;
        };

        const favoriteIdentity = channel => channel ? [
            String(channel.accountId || ''),
            normalizePlaybackMode(channel.mode || contentMode.value),
            String(channel.channelId || channel.vodId || channel.seriesId || channel.id || ''),
            String(channel.name || channel.channelName || '').trim().toLowerCase()
        ].join('|') : '';

        const showFavoriteActionNotice = message => {
            favoriteActionNotice.value = message;
            if (favoriteActionNoticeTimeout) clearTimeout(favoriteActionNoticeTimeout);
            favoriteActionNoticeTimeout = setTimeout(() => {
                favoriteActionNotice.value = '';
                favoriteActionNoticeTimeout = null;
            }, 5000);
        };

        const setPlayerFavoriteOverride = (channel, isFavorite) => {
            playerFavoriteOverride.value = {identity: favoriteIdentity(channel), isFavorite};
        };

        const clearPlayerFavoriteOverride = channel => {
            if (playerFavoriteOverride.value?.identity === favoriteIdentity(channel)) {
                playerFavoriteOverride.value = null;
            }
        };

        const resolveCurrentSeriesId = (channel) => {
            if (!channel) return '';
            return String(
                channel.seriesParentId
                || channel.seriesId
                || channel.parentSeriesId
                || getModeState('series')?.selectedSeriesId
                || ''
            ).trim();
        };

        const resolveCurrentVodId = (channel) => {
            if (!channel) return '';
            return String(channel.vodId || channel.channelId || channel.id || '').trim();
        };

        const isCurrentSeriesInWatchingNow = computed(() => {
            const current = currentChannel.value;
            if (!current || normalizePlaybackMode(current.mode) !== 'series') return false;
            const seriesId = resolveCurrentSeriesId(current);
            if (!seriesId) return false;
            const accountId = String(current.accountId || '').trim();
            return (watchingNowRows.value || []).some(row => {
                if (String(row?.seriesId || '').trim() !== seriesId) return false;
                return !accountId || String(row?.accountId || '').trim() === accountId;
            });
        });

        const isCurrentVodInWatchingNow = computed(() => {
            const current = currentChannel.value;
            if (!current || normalizePlaybackMode(current.mode) !== 'vod') return false;
            const vodId = resolveCurrentVodId(current);
            if (!vodId) return false;
            const accountId = String(current.accountId || '').trim();
            return (watchingNowVodRows.value || []).some(row => {
                if (String(row?.vodId || '').trim() !== vodId) return false;
                return !accountId || String(row?.accountId || '').trim() === accountId;
            });
        });

        const isCurrentFavorite = computed(() => {
            if (!currentChannel.value) return false;
            const override = playerFavoriteOverride.value;
            if (override?.identity === favoriteIdentity(currentChannel.value)) return override.isFavorite;
            const mode = normalizePlaybackMode(currentChannel.value?.mode || contentMode.value);
            if (mode === 'series') {
                return isCurrentSeriesInWatchingNow.value;
            }
            if (mode === 'vod') {
                return isCurrentVodInWatchingNow.value;
            }
            return !!findBookmarkForChannel(currentChannel.value);
        });

        const themeIcon = computed(() => {
            if (theme.value === 'system') return 'bi-display';
            if (theme.value === 'dark') return 'bi-moon-fill';
            if (theme.value === 'light') return 'bi-sun-fill';
            return 'bi-display';
        });

        const loadAccounts = async ({background = false} = {}) => {
            try {
                if (!background) {
                    listLoading.value = true;
                    listLoadingMessage.value = 'Loading accounts...';
                }
                const response = await fetch(window.location.origin + '/accounts');
                accounts.value = await response.json();
            } catch (e) {
                console.error('Failed to load accounts', e);
            } finally {
                if (!background) {
                    listLoading.value = false;
                }
            }
        };

        const isAllCategory = (category) => {
            const title = String(category?.title || '').trim().toLowerCase();
            const dbId = String(category?.dbId || '').trim().toLowerCase();
            const categoryId = String(category?.categoryId || '').trim().toLowerCase();
            return title === 'all' || dbId === 'all' || categoryId === 'all';
        };

        const withSyntheticAllCategory = (items, accountType) => {
            const list = Array.isArray(items) ? [...items] : [];
            const normalizedType = String(accountType || '').toUpperCase();
            const isStalkerOrXtreme = normalizedType === 'STALKER_PORTAL' || normalizedType === 'XTREME_API';
            const hasAll = list.some(isAllCategory);
            if (hasAll) return list;
            if (isStalkerOrXtreme && list.length < 2) return list;
            return [{dbId: 'all', categoryId: 'all', title: 'All'}, ...list];
        };

        const loadCategories = async (accountIdOrObj, forceReload = false) => {
            const selected = typeof accountIdOrObj === 'object'
                ? accountIdOrObj
                : accounts.value.find(a => String(a.dbId) === String(accountIdOrObj));

            currentContext.value.accountId = selected?.dbId || accountIdOrObj;
            currentContext.value.accountType = selected?.type || null;
            const modeState = getModeState(contentMode.value);

            if (!forceReload && modeState.categories.length > 0) {
                applyModeState(contentMode.value);
                clearSearch();
                return;
            }

            try {
                listLoading.value = true;
                listLoadingMessage.value = 'Loading categories...';
                const response = await fetch(
                    `${window.location.origin}/categories?accountId=${currentContext.value.accountId}&mode=${contentMode.value}`
                );
                categories.value = withSyntheticAllCategory(await response.json(), currentContext.value.accountType);
                channels.value = [];
                episodes.value = [];
                viewState.value = 'categories';
                modeState.categories = [...categories.value];
                modeState.channels = [];
                modeState.episodes = [];
                modeState.categoryId = null;
                modeState.viewState = 'categories';
                modeState.selectedSeason = '';
                modeState.selectedEpisodeId = '';
                modeState.selectedEpisodeNum = '';
                modeState.selectedEpisodeName = '';
                modeState.selectedSeriesId = '';
                modeState.selectedSeriesCategoryId = '';
                modeState.detail = null;
                if (contentMode.value === 'series') {
                    selectedSeriesSeason.value = '';
                    seriesDetail.value = null;
                    seriesDetailLoading.value = false;
                } else if (contentMode.value === 'vod') {
                    vodDetail.value = null;
                    vodDetailLoading.value = false;
                }
                if (isCompactDrilldown.value) {
                    wideDrilldownPanel.value = 'categories';
                }
                clearSearch();
                if (categories.value.length === 1 && isAllCategory(categories.value[0])) {
                    await loadChannels(categories.value[0].dbId || categories.value[0].categoryId || 'all', true);
                }
            } catch (e) {
                console.error('Failed to load categories', e);
            } finally {
                listLoading.value = false;
            }
        };

        const loadChannels = async (categoryId, forceReload = false) => {
            currentContext.value.categoryId = categoryId;
            const modeState = getModeState(contentMode.value);
            if (!forceReload &&
                String(modeState.categoryId || '') === String(categoryId || '') &&
                modeState.channels.length > 0) {
                channels.value = [...modeState.channels];
                episodes.value = [];
                viewState.value = 'channels';
                modeState.viewState = 'channels';
                if (isCompactDrilldown.value) {
                    wideDrilldownPanel.value = 'channels';
                }
                clearSearch();
                return;
            }
            try {
                listLoading.value = true;
                listLoadingMessage.value = 'Loading channels...';
                const response = await fetch(
                    `${window.location.origin}/channels?categoryId=${categoryId}&accountId=${currentContext.value.accountId}&mode=${contentMode.value}`
                );
                channels.value = (await response.json()).map(normalizeChannel);
                episodes.value = [];
                viewState.value = 'channels';
                modeState.categoryId = categoryId;
                modeState.channels = [...channels.value];
                modeState.episodes = [];
                modeState.viewState = 'channels';
                modeState.selectedSeason = '';
                modeState.selectedEpisodeId = '';
                modeState.selectedEpisodeNum = '';
                modeState.selectedEpisodeName = '';
                modeState.selectedSeriesId = '';
                modeState.detail = null;
                if (contentMode.value === 'series') {
                    selectedSeriesSeason.value = '';
                    seriesDetail.value = null;
                    seriesDetailLoading.value = false;
                } else if (contentMode.value === 'vod') {
                    vodDetail.value = null;
                    vodDetailLoading.value = false;
                }
                if (isCompactDrilldown.value) {
                    wideDrilldownPanel.value = 'channels';
                }
                clearSearch();
            } catch (e) {
                console.error('Failed to load channels', e);
            } finally {
                listLoading.value = false;
            }
        };

        const loadSeriesEpisodes = async (seriesId, seriesCategoryId = '') => {
            viewState.value = 'episodes';
            episodes.value = [];
            const modeState = getModeState('series');
            const effectiveCategoryId = seriesCategoryId || modeState.selectedSeriesCategoryId || currentContext.value.categoryId || '';
            const requestedSeriesId = String(seriesId || '');
            const accountId = String(currentContext.value.accountId || '');
            const categoryId = String(effectiveCategoryId || '');
            try {
                listLoading.value = true;
                listLoadingMessage.value = 'Loading episodes...';
                const query = new URLSearchParams({seriesId: requestedSeriesId, accountId, categoryId});
                const response = await fetch(`${window.location.origin}/seriesEpisodes?${query}`);
                if (!response.ok) throw new Error(`Series episodes unavailable (${response.status})`);
                const payload = await response.json();
                if (!Array.isArray(payload)) throw new Error('Invalid series episodes response');
                if (String(modeState.selectedSeriesId || '') !== requestedSeriesId
                    || String(currentContext.value.accountId || '') !== accountId) return;
                episodes.value = payload.map(normalizeChannel);
                viewState.value = 'episodes';
                episodes.value = enrichEpisodesFromMeta(episodes.value, modeState.detail || null);
                modeState.episodes = [...episodes.value];
                modeState.viewState = 'episodes';
                if (isCompactDrilldown.value) {
                    wideDrilldownPanel.value = 'episodes';
                }
                clearSearch();
                selectedSeriesSeason.value = resolvePreferredSeriesSeason(episodes.value, modeState.selectedSeason || '', {
                    season: modeState.selectedSeason,
                    episodeId: modeState.selectedEpisodeId,
                    episodeNum: modeState.selectedEpisodeNum,
                    episodeName: modeState.selectedEpisodeName
                });
                ensureSeriesSeasonSelected();
                await scrollToSelectedWatchedEpisode();
            } catch (e) {
                console.error('Failed to load series episodes', e);
            } finally {
                listLoading.value = false;
            }
        };

        const onlyDigits = (value) => String(value || '').replace(/[^0-9]/g, '');

        const isEpisodeMatch = (watched, candidate) => {
            const watchedId = String(watched?.channelId || watched?.id || '');
            const candidateId = String(candidate?.channelId || candidate?.id || '');
            if (!watchedId || !candidateId || watchedId !== candidateId) {
                return false;
            }
            const watchedSeason = onlyDigits(watched?.season);
            const candidateSeason = onlyDigits(resolvePlaybackSeason(candidate));
            if (watchedSeason && (!candidateSeason || watchedSeason !== candidateSeason)) {
                return false;
            }
            const watchedEpNum = onlyDigits(watched?.episodeNum);
            const candidateEpNum = onlyDigits(resolvePlaybackEpisodeNumber(candidate));
            return !(watchedEpNum && (!candidateEpNum || watchedEpNum !== candidateEpNum));
        };

        const markCurrentSeriesEpisodeWatchedLocally = () => {
            const modeState = getModeState('series');
            if (contentMode.value !== 'series' || !currentChannel.value || !Array.isArray(episodes.value) || episodes.value.length === 0) {
                return;
            }
            const watched = {
                channelId: currentChannel.value.channelId || currentChannel.value.id || '',
                season: currentChannel.value.season || '',
                episodeNum: currentChannel.value.episodeNum || ''
            };
            episodes.value = episodes.value.map(ep => ({...ep, watched: isEpisodeMatch(watched, ep)}));
            modeState.episodes = [...episodes.value];
        };

        const refreshSeriesEpisodeWatchState = async () => {
            const modeState = getModeState('series');
            const seriesId = String(modeState?.selectedSeriesId || '');
            if (!seriesId || !currentContext.value.accountId) {
                return;
            }
            const categoryId = String(modeState?.selectedSeriesCategoryId || currentContext.value.categoryId || '');
            try {
                const response = await fetch(`${window.location.origin}/seriesEpisodes?${new URLSearchParams({seriesId, accountId: String(currentContext.value.accountId), categoryId})}`);
                if (!response.ok) throw new Error(`Series episodes unavailable (${response.status})`);
                const payload = await response.json();
                if (!Array.isArray(payload)) throw new Error('Invalid series episodes response');
                const refreshedEpisodes = payload.map(normalizeChannel);
                episodes.value = enrichEpisodesFromMeta(refreshedEpisodes, modeState.detail || null);
                modeState.episodes = [...episodes.value];
                if (activeTab.value === 'watchingNow') {
                    await loadWatchingNow({force: true, background: true});
                }
            } catch (e) {
                console.warn('Failed to refresh series watch state', e);
            }
        };

        const openVodDetails = async (vodItem) => {
            const modeState = getModeState('vod');
            const channelIdentifier = vodItem.channelId || vodItem.id || vodItem.dbId;
            const detail = {
                name: vodItem.name || 'VOD',
                cover: resolveLogoUrl(vodItem.logo || ''),
                plot: vodItem.description || '',
                cast: '',
                director: '',
                genre: '',
                releaseDate: vodItem.releaseDate || '',
                rating: vodItem.rating || '',
                tmdb: '',
                imdbUrl: '',
                duration: vodItem.duration || '',
                playItem: vodItem
            };

            modeState.detail = detail;
            modeState.selectedSeriesId = String(channelIdentifier || '');
            modeState.viewState = 'vodDetail';
            vodDetail.value = detail;
            viewState.value = 'vodDetail';
            if (isCompactDrilldown.value) {
                wideDrilldownPanel.value = 'vodDetail';
            }
            clearSearch();
            vodDetailLoading.value = true;

            // Lazy-load heavy metadata in background.
            (async () => {
                try {
                    const query = new URLSearchParams({accountId: String(currentContext.value.accountId || ''), categoryId: String(vodItem.categoryId || currentContext.value.categoryId || ''), channelId: String(channelIdentifier || ''), vodName: String(vodItem.name || '')});
                    const response = await fetch(`${window.location.origin}/vodDetails?${query}`);
                    if (!response.ok) throw new Error(`VOD details unavailable (${response.status})`);
                    const data = await response.json();
                    if (!data || typeof data !== 'object') throw new Error('Invalid VOD details response');
                    if (String(modeState.selectedSeriesId || '') !== String(channelIdentifier || '')) return;
                    if (data?.vodInfo) {
                        const serverDetail = data.vodInfo;
                        mergeDetailIfBlank(detail, serverDetail, 'name');
                        mergeDetailIfBlank(detail, serverDetail, 'cover');
                        mergeDetailIfBlank(detail, serverDetail, 'plot');
                        mergeDetailIfBlank(detail, serverDetail, 'cast');
                        mergeDetailIfBlank(detail, serverDetail, 'director');
                        mergeDetailIfBlank(detail, serverDetail, 'genre');
                        mergeDetailIfBlank(detail, serverDetail, 'releaseDate');
                        mergeDetailIfBlank(detail, serverDetail, 'rating');
                        mergeDetailIfBlank(detail, serverDetail, 'tmdb');
                        mergeDetailIfBlank(detail, serverDetail, 'imdbUrl');
                        mergeDetailIfBlank(detail, serverDetail, 'duration');
                    }
                    modeState.detail = {...detail};
                    vodDetail.value = modeState.detail;
                } catch (e) {
                    console.error('Failed to load VOD details', e);
                } finally {
                    vodDetailLoading.value = false;
                }
            })();
        };

        const playVodFromDetail = () => {
            const detail = vodDetail.value;
            if (!detail?.playItem) return;
            playChannel(detail.playItem);
        };

        const BOOKMARK_PAGE_SIZE = 25;
        const bookmarkWatchUtils = window.UIPTVBookmarkWatchUtils;
        const channelBookmarkIndex = computed(() => bookmarkWatchUtils.buildChannelBookmarkIndex(
            bookmarks.value,
            currentAccount.value?.accountName || ''
        ));

        const resolveChannelBookmarkCategory = channel => {
            const selectedId = String(currentContext.value.categoryId || '').trim();
            // loadChannels receives a local dbId when one is available. Resolve that
            // namespace first; provider category IDs can collide with another row's dbId.
            const selectedCategory = categories.value.find(category =>
                String(category?.dbId || '').trim() === selectedId
            ) || categories.value.find(category =>
                String(category?.categoryId || '').trim() === selectedId
            );
            const channelCategoryId = String(channel?.categoryId || '').trim();
            const allCategories = isAllCategory(selectedCategory) || selectedId.toLowerCase() === 'all';
            if (allCategories) {
                const sourceCategory = categories.value.find(category => !isAllCategory(category)
                    && (String(category?.categoryId || '').trim() === channelCategoryId
                        || String(category?.dbId || '').trim() === channelCategoryId));
                return {
                    categoryId: sourceCategory?.categoryId || channelCategoryId,
                    categoryTitle: sourceCategory?.title || channel?.categoryTitle || '',
                    allCategories: true
                };
            }

            const accountType = String(currentContext.value.accountType || '').toUpperCase();
            const usesProviderCategoryId = accountType === 'STALKER_PORTAL' || accountType === 'XTREME_API';
            return {
                categoryId: (usesProviderCategoryId ? selectedCategory?.categoryId : selectedCategory?.title)
                    || channelCategoryId,
                categoryTitle: selectedCategory?.title || channel?.categoryTitle || '',
                allCategories: false
            };
        };

        const isChannelBookmarked = channel => {
            if (contentMode.value !== 'itv') return false;
            return bookmarkWatchUtils.isChannelBookmarked(
                channel,
                channelBookmarkIndex.value,
                resolveChannelBookmarkCategory(channel)
            );
        };

        const loadBookmarks = async () => {
            bookmarksLoading.value = true;
            bookmarksLoadingMessage.value = 'Loading favourites...';
            await bookmarkWatchUtils.loadBookmarksPaged({
                origin: window.location.origin,
                pageSize: BOOKMARK_PAGE_SIZE,
                normalize: (item) => normalizeBookmark(item),
                onReset: () => {
                    bookmarks.value = [];
                },
                onBatch: (batch) => {
                    bookmarks.value = [...bookmarks.value, ...batch];
                },
                onAfterBatch: () => {
                    ensureSelectedBookmarkCategory();
                },
                nextTick,
                onError: (e) => console.error('Failed to load bookmarks', e),
                onDone: () => {
                    bookmarksLoading.value = false;
                }
            });
        };

        const loadBookmarkCategories = async () => {
            try {
                const loadedCategories = await bookmarkWatchUtils.loadBookmarkCategories(window.location.origin);
                bookmarkCategories.value = Array.isArray(loadedCategories) ? loadedCategories : [];
                ensureSelectedBookmarkCategory();
                return true;
            } catch (e) {
                console.error('Failed to load bookmark categories', e);
                return false;
            }
        };

        const normalizeWatchingNowRow = (row = {}) => ({
            ...row,
            key: String(row.key || `${row.accountId || ''}|${row.seriesId || ''}`),
            categoryDbId: String(row.categoryDbId || ''),
            episodeId: String(row.episodeId || ''),
            episodeName: String(row.episodeName || ''),
            season: String(row.season || ''),
            episodeNum: String(row.episodeNum || ''),
            seriesPoster: resolveLogoUrl(row.seriesPoster),
            episodes: Array.isArray(row.episodes) ? row.episodes.map(normalizeChannel) : []
        });

        const normalizeWatchingNowVodRow = (row = {}) => bookmarkWatchUtils.normalizeWatchingNowVodRow(
            row,
            resolveLogoUrl,
            normalizeChannel
        );

        const loadWatchingNow = async ({force = false, background = false} = {}) => {
            const hasRows = Array.isArray(watchingNowRows.value) && watchingNowRows.value.length > 0;
            const cacheAgeMs = Date.now() - Number(watchingNowLoadedAt.value || 0);
            const isFresh = hasRows && cacheAgeMs < WATCHING_NOW_CACHE_TTL_MS;
            if (!force && isFresh) {
                return watchingNowRows.value;
            }
            if (watchingNowFetchPromise) {
                return await watchingNowFetchPromise;
            }

            watchingNowFetchPromise = (async () => {
                try {
                    if (!background || !hasRows) {
                        watchingNowLoading.value = true;
                        watchingNowLoadingMessage.value = 'Loading Watching Now...';
                    }
                    const response = await fetch(`${window.location.origin}/watchingNow`);
                    watchingNowRows.value = (await response.json()).map(normalizeWatchingNowRow);
                    watchingNowLoadedAt.value = Date.now();
                    const selectedKey = String(selectedWatchingNowKey.value || '');
                    const exists = watchingNowRows.value.some(row => String(row?.key || '') === selectedKey);
                    selectedWatchingNowKey.value = exists ? selectedKey : '';
                } catch (e) {
                    console.error('Failed to load watching now', e);
                    if (!hasRows) {
                        watchingNowRows.value = [];
                        selectedWatchingNowKey.value = '';
                    }
                } finally {
                    if (!background || !hasRows) {
                        watchingNowLoading.value = false;
                    }
                }
            })();

            try {
                return await watchingNowFetchPromise;
            } finally {
                watchingNowFetchPromise = null;
            }
        };

        const loadWatchingNowVod = async ({force = false, background = false} = {}) => {
            const hasRows = Array.isArray(watchingNowVodRows.value) && watchingNowVodRows.value.length > 0;
            const cacheAgeMs = Date.now() - Number(watchingNowVodLoadedAt.value || 0);
            const isFresh = hasRows && cacheAgeMs < WATCHING_NOW_VOD_CACHE_TTL_MS;
            if (!force && isFresh) {
                return watchingNowVodRows.value;
            }
            if (watchingNowVodFetchPromise) {
                return await watchingNowVodFetchPromise;
            }

            watchingNowVodFetchPromise = (async () => {
                try {
                    if (!background) {
                        watchingNowVodLoading.value = true;
                    }
                    const rows = await bookmarkWatchUtils.fetchWatchingNowVod(window.location.origin);
                    watchingNowVodRows.value = rows.map(normalizeWatchingNowVodRow);
                    watchingNowVodLoadedAt.value = Date.now();
                    const selectedKey = String(selectedWatchingNowVodKey.value || '');
                    const exists = watchingNowVodRows.value.some(row => String(row?.key || '') === selectedKey);
                    selectedWatchingNowVodKey.value = exists ? selectedKey : '';
                } catch (e) {
                    console.error('Failed to load watching now vod', e);
                    if (!hasRows) {
                        watchingNowVodRows.value = [];
                        selectedWatchingNowVodKey.value = '';
                    }
                } finally {
                    if (!background || !hasRows) {
                        watchingNowVodLoading.value = false;
                    }
                }
            })();

            try {
                return await watchingNowVodFetchPromise;
            } finally {
                watchingNowVodFetchPromise = null;
            }
        };

        const ensureSelectedBookmarkCategory = () => {
            const selectedId = String(selectedBookmarkCategoryId.value || '');
            const exists = bookmarkCategoryTabs.value.some(tab => String(tab.id || '') === selectedId);
            if (!exists) {
                selectedBookmarkCategoryId.value = RECENTLY_PLAYED_BOOKMARKS_CATEGORY_ID;
            }
        };

        const selectBookmarkCategory = (categoryId) => {
            selectedBookmarkCategoryId.value = String(categoryId || '');
            clearSearch();
        };

        const onBookmarkCardClick = (bookmark) => {
            if (suppressNextBookmarkClick.value) {
                suppressNextBookmarkClick.value = false;
                return;
            }
            playBookmark(bookmark);
        };

        const onBookmarkDragStart = (event, bookmark) => {
            if (!canReorderBookmarks.value) {
                if (event?.preventDefault) event.preventDefault();
                return;
            }
            draggedBookmarkId.value = String(bookmark?.dbId || '');
            dragOverBookmarkId.value = '';
            if (event?.dataTransfer) {
                event.dataTransfer.effectAllowed = 'move';
                event.dataTransfer.setData('text/plain', draggedBookmarkId.value);
            }
        };

        const onBookmarkDragOver = (event, bookmark) => {
            if (!canReorderBookmarks.value) return;
            if (event?.dataTransfer) event.dataTransfer.dropEffect = 'move';
            dragOverBookmarkId.value = String(bookmark?.dbId || '');
        };

        const persistBookmarkOrder = async () => {
            try {
                const bookmarkOrders = {};
                bookmarks.value
                    .map(b => String(b?.dbId || '').trim())
                    .filter(Boolean)
                    .forEach((bookmarkId, index) => {
                        bookmarkOrders[bookmarkId] = index + 1;
                    });
                await fetch(`${window.location.origin}/bookmarks`, {
                    method: 'PUT',
                    headers: {'Content-Type': 'application/json'},
                    body: JSON.stringify({
                        bookmarkOrders
                    })
                });
            } catch (e) {
                console.error('Failed to persist bookmark order', e);
            }
        };

        const onBookmarkDrop = async (event, targetBookmark) => {
            if (!canReorderBookmarks.value) return;
            const sourceId = String(draggedBookmarkId.value || '');
            const targetId = String(targetBookmark?.dbId || '');
            if (!sourceId || !targetId || sourceId === targetId) {
                draggedBookmarkId.value = '';
                dragOverBookmarkId.value = '';
                return;
            }

            const visible = [...filteredBookmarks.value];
            const fromIndex = visible.findIndex(b => String(b?.dbId || '') === sourceId);
            const toIndex = visible.findIndex(b => String(b?.dbId || '') === targetId);
            if (fromIndex < 0 || toIndex < 0 || fromIndex === toIndex) {
                draggedBookmarkId.value = '';
                dragOverBookmarkId.value = '';
                return;
            }

            const [moved] = visible.splice(fromIndex, 1);
            visible.splice(toIndex, 0, moved);

            const selectedCategoryId = String(selectedBookmarkCategoryId.value || '');
            if (!selectedCategoryId) {
                bookmarks.value = visible;
            } else {
                const full = [...bookmarks.value];
                const categoryIndexes = [];
                for (let i = 0; i < full.length; i++) {
                    if (String(full[i]?.categoryId || '') === selectedCategoryId) {
                        categoryIndexes.push(i);
                    }
                }
                for (let i = 0; i < categoryIndexes.length && i < visible.length; i++) {
                    full[categoryIndexes[i]] = visible[i];
                }
                bookmarks.value = full;
            }

            suppressNextBookmarkClick.value = true;
            draggedBookmarkId.value = '';
            dragOverBookmarkId.value = '';
            await persistBookmarkOrder();
        };

        const onBookmarkDragEnd = () => {
            draggedBookmarkId.value = '';
            dragOverBookmarkId.value = '';
            setTimeout(() => {
                suppressNextBookmarkClick.value = false;
            }, 0);
        };
        const switchTab = (tab) => {
            const wasWatchingNowDrilldown = watchingNowDrilldown.value;
            if (activeTab.value === tab && tab === 'accounts') {
                viewState.value = 'accounts';
            } else {
                activeTab.value = tab;
            }
            if (tab === 'accounts' && wasWatchingNowDrilldown) {
                viewState.value = 'accounts';
            }
            if (tab !== 'watchingNow') {
                watchingNowDrilldown.value = false;
            }
            if (isCompactDrilldown.value) {
                if (viewState.value === 'accounts') {
                    wideDrilldownPanel.value = 'categories';
                } else if (viewState.value === 'channels' || viewState.value === 'episodes' || viewState.value === 'vodDetail') {
                    wideDrilldownPanel.value = viewState.value;
                } else {
                    wideDrilldownPanel.value = 'categories';
                }
            }
            clearSearch();
            if (tab === 'watchingNow') {
                watchingNowDrilldown.value = false;
                if (!watchingNowTab.value) {
                    watchingNowTab.value = 'series';
                }
                loadWatchingNow({force: false, background: !!watchingNowRows.value.length});
                loadWatchingNowVod({force: false, background: !!watchingNowVodRows.value.length});
            }
        };

        const setWatchingNowTab = (tab) => {
            watchingNowTab.value = ['vod', 'series'].includes(tab) ? tab : 'series';
            watchingNowActionMenuKey.value = '';
        };

        const toggleWatchingNowVodMenu = (row) => {
            const key = String(row?.key || '');
            watchingNowActionMenuKey.value = watchingNowActionMenuKey.value === key ? '' : key;
        };

        const removeWatchingNowSeriesRow = async (row) => {
            if (!row?.accountId || !row?.seriesId) return;
            const title = String(row.seriesTitle || 'this series');
            if (!window.confirm(`Remove ${title} from Watching Now?`)) return;
            try {
                const response = await fetch(`${window.location.origin}/watchingNowSeriesAction`, {
                    method: 'DELETE',
                    headers: {'Content-Type': 'application/json'},
                    body: JSON.stringify({
                        accountId: row.accountId,
                        categoryId: row.categoryId || '',
                        seriesId: row.seriesId
                    })
                });
                if (!response.ok) throw new Error('Failed to remove series from Watching Now');
                const key = String(row.key || '');
                watchingNowRows.value = watchingNowRows.value.filter(item => String(item?.key || '') !== key);
                watchingNowLoadedAt.value = Date.now();
                if (selectedWatchingNowKey.value === key) {
                    selectedWatchingNowKey.value = '';
                    watchingNowDrilldown.value = false;
                }
                await loadWatchingNow({force: true, background: true});
            } catch (error) {
                console.error('Failed to remove Watching Now series', error);
            }
        };

        const removeWatchingNowVodRow = async (row) => {
            if (!row?.accountId || !row?.vodId) return;
            const title = String(row.vodName || 'this VOD');
            if (!window.confirm(`Remove ${title} from Watching Now?`)) return;
            try {
                const response = await fetch(`${window.location.origin}/watchingNowVodAction`, {
                    method: 'DELETE',
                    headers: {'Content-Type': 'application/json'},
                    body: JSON.stringify({
                        accountId: row.accountId,
                        categoryId: row.categoryId || '',
                        vodId: row.vodId
                    })
                });
                if (!response.ok) throw new Error('Failed to remove VOD from Watching Now');
                const key = String(row.key || '');
                watchingNowVodRows.value = watchingNowVodRows.value.filter(item => String(item?.key || '') !== key);
                watchingNowVodLoadedAt.value = Date.now();
                if (selectedWatchingNowVodKey.value === key) selectedWatchingNowVodKey.value = '';
                watchingNowActionMenuKey.value = '';
                await loadWatchingNowVod({force: true, background: true});
            } catch (error) {
                console.error('Failed to remove Watching Now VOD', error);
            }
        };

        const openWatchingNowSeriesDetail = async (row) => {
            if (!row) return;
            watchingNowActionMenuKey.value = '';
            watchingNowTab.value = 'series';
            selectedWatchingNowKey.value = String(row.key || '');
            watchingNowDrilldown.value = true;
            activeTab.value = 'watchingNow';
            contentMode.value = 'series';
            selectedAccountId.value = row.accountId || null;
            currentContext.value.accountId = row.accountId || null;
            currentContext.value.accountType = row.accountType || null;
            currentContext.value.categoryId = row.categoryDbId || row.categoryId || '';
            const seriesState = getModeState('series');
            seriesState.selectedSeason = String(row.season || '');
            seriesState.selectedEpisodeId = String(row.episodeId || '');
            seriesState.selectedEpisodeNum = String(row.episodeNum || '');
            seriesState.selectedEpisodeName = String(row.episodeName || '');
            viewState.value = 'channels';
            await handleChannelSelection({
                channelId: row.seriesId || '',
                id: row.seriesId || '',
                dbId: row.seriesId || '',
                categoryId: row.categoryDbId || row.categoryId || '',
                name: row.seriesTitle || 'Series',
                logo: resolveLogoUrl(row.seriesPoster || '')
            });
        };

        const playWatchingNowVodRow = (row, preserveNavigation = false) => {
            if (!row) return;
            if (!preserveNavigation) {
                setPlaybackNavigation(
                    filteredWatchingNowVodRows.value,
                    row,
                    target => playWatchingNowVodRow(target, true),
                    candidate => !!cleanLaunchValue(candidate?.playItem?.cmd || candidate?.cmd)
                );
            }
            watchingNowActionMenuKey.value = '';
            watchingNowTab.value = 'vod';
            selectedWatchingNowVodKey.value = String(row.key || '');
            contentMode.value = 'vod';
            currentContext.value.accountId = row.accountId || null;
            currentContext.value.accountType = row.accountType || null;
            currentContext.value.categoryId = row.categoryId || '';
            const base = normalizeChannel(row.playItem || {});
            const channelIdentifier = base.dbId || base.channelId || base.id || row.vodId || '';
            const playbackUrl = buildPlayerUrlForChannel({
                ...base,
                channelId: base.channelId || channelIdentifier,
                categoryId: row.categoryId || base.categoryId || '',
                name: base.name || row.vodName || 'VOD',
                logo: base.logo || row.vodLogo || ''
            }, 'vod');
            const nextChannel = {
                id: channelIdentifier,
                dbId: base.dbId || '',
                channelId: base.channelId || channelIdentifier,
                name: base.name || row.vodName || 'VOD',
                logo: resolveLogoUrl(base.logo || row.vodLogo || ''),
                cmd: base.cmd || '',
                drmType: base.drmType || '',
                drmLicenseUrl: base.drmLicenseUrl || '',
                clearKeysJson: base.clearKeysJson || '',
                inputstreamaddon: base.inputstreamaddon || '',
                manifestType: base.manifestType || '',
                accountId: row.accountId || '',
                categoryId: row.categoryId || '',
                type: 'channel',
                mode: 'vod',
                playRequestUrl: playbackUrl
            };
            startPlayback(playbackUrl, nextChannel);
        };

        const goToMainWebsite = async () => {
            resetApp();
            window.location.assign('/index.html');
        };

        const goBackToWatchingNow = () => {
            watchingNowDrilldown.value = false;
            activeTab.value = 'watchingNow';
            clearSearch();
        };

        const focusSearch = () => {
            const search = document.getElementById('contentSearch');
            if (search && typeof search.focus === 'function') {
                search.focus();
                if (typeof search.select === 'function') {
                    search.select();
                }
            }
        };

        const toggleSearch = () => {
            if (searchFieldVisible.value) {
                clearSearch();
                return;
            }
            searchVisible.value = true;
            nextTick(() => focusSearch());
        };

        const handleGlobalKeydown = (event) => {
            if (event.defaultPrevented || event.isComposing) return;
            const target = event.target;
            const isEditable = target instanceof HTMLElement
                && (target.isContentEditable || ['INPUT', 'TEXTAREA', 'SELECT'].includes(target.tagName));

            if (event.key === '/' && !isEditable) {
                event.preventDefault();
                if (!searchFieldVisible.value) searchVisible.value = true;
                nextTick(() => focusSearch());
            } else if (event.key === 'Escape' && favoriteCategoryPickerOpen.value) {
                event.preventDefault();
                closeFavoriteCategoryPicker();
            } else if (event.key === 'Escape' && searchFieldVisible.value) {
                clearSearch();
            } else if (event.key === 'Escape' && clearRecentConfirmOpen.value) {
                closeClearRecentConfirm();
            } else if (event.key === 'Escape' && settingsMenuOpen.value) {
                settingsMenuOpen.value = false;
            }
        };
        onBeforeUnmount(() => window.removeEventListener('keydown', handleGlobalKeydown));
        onBeforeUnmount(() => window.removeEventListener('resize', syncNarrowViewport));

        const hidePlayerPanel = () => {
            if (!hasPlayerContent.value) return;
            playerManuallyHidden.value = true;
            playerExpanded.value = false;
        };

        const togglePlayerPanel = () => {
            if (!hasPlayerContent.value) return;
            playerManuallyHidden.value = !playerManuallyHidden.value;
            if (playerManuallyHidden.value) {
                playerExpanded.value = false;
            }
        };

        const togglePlayerExpanded = () => {
            if (!playerPanelVisible.value) return;
            playerExpanded.value = !playerExpanded.value;
            nextTick(() => {
                const video = videoPlayer.value;
                if (video && typeof video.play === 'function' && isPlaying.value && video.paused && !video.ended) {
                    video.play().catch(() => {});
                }
            });
        };

        const syncPlayerExpandedClass = () => {
            const root = document.querySelector('.app-shell');
            if (!root) return;
            root.classList.toggle('player-expanded', !!playerExpanded.value);
            root.classList.toggle('standalone-player', isStandalonePlayerRoute());
        };

        const toggleWideView = () => {
            if (!playerPanelVisible.value) return;
            setWideViewActive(!wideViewActive.value, {persist: true});
            nextTick(() => {
                const video = ensureVideoElement();
                if (video && typeof video.play === 'function' && isPlaying.value && video.paused && !video.ended) {
                    video.play().catch(() => {});
                }
            });
        };

        const selectAccount = async (account) => {
            watchingNowDrilldown.value = false;
            const nextAccountId = String(account?.dbId || '');
            const accountChanged = String(selectedAccountId.value || '') !== nextAccountId;
            if (accountChanged) {
                stickyStates.value = createStickyStates();
                seriesDetailLoading.value = false;
                vodDetailLoading.value = false;
            }
            selectedAccountId.value = nextAccountId;
            contentMode.value = 'itv';
            if (!accountChanged && getModeState('itv').categories.length > 0) {
                currentContext.value.accountId = account.dbId;
                currentContext.value.accountType = account.type;
                applyModeState('itv');
                clearSearch();
                return;
            }
            await loadCategories(account, true);
        };

        const selectAccountTypeFilter = (filter) => {
            selectedAccountTypeFilter.value = String(filter || 'all');
        };

        const setContentMode = async (mode) => {
            if (!['itv', 'vod', 'series'].includes(mode)) return;
            if (mode !== 'itv' && !supportsVodSeriesForSelectedAccount.value) return;
            if (contentMode.value === mode) return;
            contentMode.value = mode;
            clearSearch();

            if (currentContext.value.accountId && viewState.value !== 'accounts') {
                const modeState = getModeState(mode);
                if (modeState.categories.length > 0) {
                    applyModeState(mode);
                    return;
                }
                await loadCategories(currentContext.value.accountId, true);
            }
        };

        const goBackToAccounts = () => {
            if (watchingNowDrilldown.value) {
                watchingNowDrilldown.value = false;
                activeTab.value = 'watchingNow';
                clearSearch();
                return;
            }
            viewState.value = 'accounts';
            if (isCompactDrilldown.value) {
                wideDrilldownPanel.value = 'categories';
            }
            clearSearch();
        };

        const goBackToCategories = () => {
            if (watchingNowDrilldown.value) {
                watchingNowDrilldown.value = false;
                activeTab.value = 'watchingNow';
                clearSearch();
                return;
            }
            const modeState = getModeState(contentMode.value);
            viewState.value = 'categories';
            modeState.viewState = viewState.value;
            episodes.value = [];
            modeState.episodes = [];
            modeState.selectedSeason = '';
            modeState.selectedSeriesId = '';
            modeState.selectedSeriesCategoryId = '';
            modeState.detail = null;
            selectedSeriesSeason.value = '';
            seriesDetail.value = null;
            seriesDetailLoading.value = false;
            vodDetail.value = null;
            vodDetailLoading.value = false;
            if (isCompactDrilldown.value) {
                wideDrilldownPanel.value = 'categories';
            }
            clearSearch();
        };

        const goBackToChannels = () => {
            if (watchingNowDrilldown.value) {
                watchingNowDrilldown.value = false;
                activeTab.value = 'watchingNow';
                clearSearch();
                return;
            }
            const modeState = getModeState(contentMode.value);
            viewState.value = 'channels';
            modeState.viewState = viewState.value;
            if (isCompactDrilldown.value) {
                wideDrilldownPanel.value = 'channels';
            }
            clearSearch();
        };

        const appendPlaybackCompatParams = (query, mode) => {
            const resolvedMode = String(mode || '').toLowerCase();
            if (resolvedMode !== 'itv' && resolvedMode !== 'vod' && resolvedMode !== 'series') return;
            query.set('mode', resolvedMode);
            query.set('streamType', resolvedMode === 'itv' ? 'live' : 'video');
            query.set('action', resolvedMode);
        };

        const resolvePlaybackCategoryIdForChannel = (channel, modeOverride = null) => {
            const modeToUse = String(modeOverride || contentMode.value || 'itv').toLowerCase();
            if (modeToUse === 'series') {
                const seriesState = getModeState('series');
                return String(seriesState?.selectedSeriesCategoryId || channel?.categoryId || currentContext.value.categoryId || '');
            }
            const scopedCategoryId = String(currentContext.value.categoryId || '');
            const channelCategoryId = String(channel?.categoryId || '');
            if (scopedCategoryId.toLowerCase() === 'all' && channelCategoryId) {
                return channelCategoryId;
            }
            return String(channelCategoryId || scopedCategoryId || '');
        };

        const normalizeSeriesParentId = (value) => {
            const raw = String(value || '').trim();
            if (!raw || !raw.includes(':')) return raw;
            const parts = raw.split(':').filter(Boolean);
            return parts.length ? parts[parts.length - 1] : raw;
        };

        const buildPlayerUrlForChannel = (channel, modeOverride = null) => {
            const modeToUse = String(modeOverride || contentMode.value || 'itv').toLowerCase();
            const channelDbId = channel.dbId || '';
            const channelIdentifier = channel.channelId || channel.id || '';
            const seriesState = getModeState('series');
            const seriesParentId = modeToUse === 'series'
                ? normalizeSeriesParentId(seriesState?.selectedSeriesId || '')
                : '';
            const scopedCategoryId = resolvePlaybackCategoryIdForChannel(channel, modeToUse);
            const query = new URLSearchParams();
            query.set('accountId', currentContext.value.accountId || '');
            query.set('categoryId', scopedCategoryId);
            query.set('mode', modeToUse);

            if (modeToUse === 'series') {
                const resolvedSeason = resolvePlaybackSeason(channel);
                const resolvedEpisodeNum = resolvePlaybackEpisodeNumber(channel);
                // Series watch pointer is keyed by episode channelId, not local DB row id.
                query.set('channelId', channelIdentifier);
                query.set('seriesId', channelIdentifier);
                query.set('seriesParentId', seriesParentId);
                query.set('name', channel.name || '');
                query.set('logo', channel.logo || '');
                query.set('cmd', channel.cmd || '');
                query.set('season', resolvedSeason);
                query.set('episodeNum', resolvedEpisodeNum);
                query.set('drmType', channel.drmType || '');
                query.set('drmLicenseUrl', channel.drmLicenseUrl || '');
                query.set('clearKeysJson', channel.clearKeysJson || '');
                query.set('inputstreamaddon', channel.inputstreamaddon || '');
                query.set('manifestType', channel.manifestType || '');
                appendPlaybackCompatParams(query, modeToUse);
                return `${window.location.origin}/player?${query.toString()}`;
            }

            const useDbId = modeToUse === 'itv' && channelDbId;
            if (useDbId) {
                query.set('channelId', channelDbId);
            } else {
                query.set('channelId', channelIdentifier || channelDbId);
                query.set('name', channel.name || '');
                query.set('logo', channel.logo || '');
                query.set('cmd', channel.cmd || '');
                query.set('season', channel.season || '');
                query.set('episodeNum', channel.episodeNum || '');
                query.set('drmType', channel.drmType || '');
                query.set('drmLicenseUrl', channel.drmLicenseUrl || '');
                query.set('clearKeysJson', channel.clearKeysJson || '');
                query.set('inputstreamaddon', channel.inputstreamaddon || '');
                query.set('manifestType', channel.manifestType || '');
            }

            appendPlaybackCompatParams(query, modeToUse);
            return `${window.location.origin}/player?${query.toString()}`;
        };

        const decodeBase64Url = (value) => {
            const raw = String(value || '').trim();
            if (!raw) return '';
            let normalized = raw.replace(/-/g, '+').replace(/_/g, '/');
            while (normalized.length % 4 !== 0) {
                normalized += '=';
            }
            try {
                return atob(normalized);
            } catch (_) {
                return '';
            }
        };

        const cleanLaunchValue = (value) => {
            const normalized = String(value ?? '').trim();
            if (!normalized || normalized.toLowerCase() === 'null' || normalized.toLowerCase() === 'undefined') {
                return '';
            }
            return normalized;
        };

        const parseDrmLaunchPayload = () => {
            try {
                const params = new URLSearchParams(window.location.search);
                const encoded = params.get('launch');
                if (!encoded) return null;
                const decoded = decodeBase64Url(encoded);
                if (!decoded) return null;
                return JSON.parse(decoded);
            } catch (_) {
                return null;
            }
        };

        const buildPlayerUrlFromQueryParams = (params) => {
            const query = new URLSearchParams();
            const allowed = [
                'accountId', 'categoryId', 'channelId', 'bookmarkId', 'seriesId', 'seriesParentId',
                'mode', 'streamType', 'action', 'name', 'logo', 'cmd', 'cmd_1', 'cmd_2', 'cmd_3',
                'season', 'episodeNum', 'drmType', 'drmLicenseUrl', 'clearKeysJson',
                'inputstreamaddon', 'manifestType', 'bingeWatchToken', 'episodeId'
            ];
            allowed.forEach((key) => {
                const value = cleanLaunchValue(params.get(key));
                if (value) query.set(key, value);
            });
            const directUrl = cleanLaunchValue(params.get('directUrl') || params.get('url'));
            if (directUrl) {
                query.set('url', directUrl);
            }
            appendPlaybackCompatParams(query, cleanLaunchValue(query.get('mode') || params.get('mode') || 'itv'));
            return `${window.location.origin}/player?${query.toString()}`;
        };

        const launchPlaybackFromQueryParams = async () => {
            const params = new URLSearchParams(window.location.search);
            if (params.has('launch')) return false;
            const directUrl = cleanLaunchValue(params.get('directUrl') || params.get('url'));
            const accountId = cleanLaunchValue(params.get('accountId'));
            const channelId = cleanLaunchValue(params.get('channelId'));
            const bookmarkId = cleanLaunchValue(params.get('bookmarkId'));
            const bingeWatchToken = cleanLaunchValue(params.get('bingeWatchToken'));
            if (!directUrl && !bookmarkId && !bingeWatchToken && !(accountId && channelId)) {
                return false;
            }

            const mode = cleanLaunchValue(params.get('mode') || 'itv').toLowerCase();
            contentMode.value = ['itv', 'vod', 'series'].includes(mode) ? mode : 'itv';
            activeTab.value = bookmarkId ? 'bookmarks' : 'accounts';
            viewState.value = 'channels';
            selectedAccountId.value = accountId || null;
            currentContext.value.accountId = accountId || null;
            currentContext.value.categoryId = cleanLaunchValue(params.get('categoryId'));
            const selectedAccount = accounts.value.find(a => String(a.dbId) === String(accountId || ''));
            currentContext.value.accountType = selectedAccount?.type || null;

            const playbackUrl = buildPlayerUrlFromQueryParams(params);
            const nextChannel = {
                id: bookmarkId || channelId || directUrl || bingeWatchToken,
                dbId: '',
                channelId: channelId || '',
                bookmarkId,
                name: cleanLaunchValue(params.get('name')) || (bookmarkId ? 'Favourite' : 'Web Playback'),
                logo: resolveLogoUrl(cleanLaunchValue(params.get('logo'))),
                cmd: cleanLaunchValue(params.get('cmd') || directUrl),
                drmType: cleanLaunchValue(params.get('drmType')),
                drmLicenseUrl: cleanLaunchValue(params.get('drmLicenseUrl')),
                clearKeysJson: cleanLaunchValue(params.get('clearKeysJson')),
                inputstreamaddon: cleanLaunchValue(params.get('inputstreamaddon')),
                manifestType: cleanLaunchValue(params.get('manifestType')),
                season: cleanLaunchValue(params.get('season')),
                episodeNum: cleanLaunchValue(params.get('episodeNum')),
                accountId,
                categoryId: currentContext.value.categoryId,
                type: bookmarkId ? 'bookmark' : 'channel',
                mode: contentMode.value,
                playRequestUrl: playbackUrl
            };
            await startPlayback(playbackUrl, nextChannel, {expandPlayer: true});
            if (!isStandalonePlayerRoute()) {
                window.history.replaceState({}, document.title, `${window.location.origin}${window.location.pathname}`);
            }
            return true;
        };

        const buildPlayerUrlFromLaunchPayload = (payload) => {
            const mode = String(payload?.mode || 'itv').toLowerCase();
            const channel = payload?.channel || {};
            const query = new URLSearchParams();
            query.set('accountId', cleanLaunchValue(payload?.accountId));
            query.set('categoryId', cleanLaunchValue(payload?.categoryId));
            query.set('mode', mode);

            const channelDbId = cleanLaunchValue(channel.dbId);
            const channelIdentifier = cleanLaunchValue(channel.channelId || channel.id);
            if (channelDbId) {
                query.set('channelId', channelDbId);
            } else {
                query.set('channelId', channelIdentifier);
            }
            query.set('name', cleanLaunchValue(channel.name));
            query.set('logo', cleanLaunchValue(channel.logo));
            query.set('cmd', cleanLaunchValue(channel.cmd));
            query.set('cmd_1', cleanLaunchValue(channel.cmd_1));
            query.set('cmd_2', cleanLaunchValue(channel.cmd_2));
            query.set('cmd_3', cleanLaunchValue(channel.cmd_3));
            query.set('drmType', cleanLaunchValue(channel.drmType));
            query.set('drmLicenseUrl', cleanLaunchValue(channel.drmLicenseUrl));
            query.set('clearKeysJson', cleanLaunchValue(channel.clearKeysJson));
            query.set('inputstreamaddon', cleanLaunchValue(channel.inputstreamaddon));
            query.set('manifestType', cleanLaunchValue(channel.manifestType));
            if (mode === 'series') {
                query.set('seriesId', channelIdentifier);
                query.set('season', cleanLaunchValue(channel.season || resolvePlaybackSeason(channel)));
                query.set('episodeNum', cleanLaunchValue(channel.episodeNum || resolvePlaybackEpisodeNumber(channel)));
            }

            appendPlaybackCompatParams(query, mode);
            return `${window.location.origin}/player?${query.toString()}`;
        };

        const launchDrmPlaybackFromPayload = async (payload) => {
            if (!payload?.channel) return;

            const mode = String(payload.mode || 'itv').toLowerCase();
            contentMode.value = ['itv', 'vod', 'series'].includes(mode) ? mode : 'itv';
            activeTab.value = 'accounts';
            viewState.value = 'channels';
            currentContext.value.accountId = payload.accountId || '';
            currentContext.value.categoryId = payload.categoryId || '';

            const selectedAccount = accounts.value.find(a => String(a.dbId) === String(currentContext.value.accountId || ''));
            currentContext.value.accountType = selectedAccount?.type || null;

            const channel = normalizeChannel(payload.channel || {});
            const playbackUrl = buildPlayerUrlFromLaunchPayload(payload);
            const channelIdentifier = channel.dbId || channel.channelId || channel.id || '';

            const nextChannel = {
                id: channelIdentifier,
                dbId: channel.dbId || '',
                channelId: channel.channelId || channelIdentifier,
                name: channel.name || 'DRM Channel',
                logo: resolveLogoUrl(channel.logo),
                cmd: channel.cmd || '',
                drmType: channel.drmType || '',
                drmLicenseUrl: channel.drmLicenseUrl || '',
                clearKeysJson: channel.clearKeysJson || '',
                inputstreamaddon: channel.inputstreamaddon || '',
                manifestType: channel.manifestType || '',
                season: resolvePlaybackSeason(channel),
                episodeNum: resolvePlaybackEpisodeNumber(channel),
                accountId: currentContext.value.accountId,
                categoryId: currentContext.value.categoryId,
                type: 'channel',
                mode: contentMode.value,
                playRequestUrl: playbackUrl
            };
            await startPlayback(playbackUrl, nextChannel, {expandPlayer: true});
            const cleanUrl = `${window.location.origin}${window.location.pathname}`;
            if (!isStandalonePlayerRoute()) {
                window.history.replaceState({}, document.title, cleanUrl);
            }
        };

        const launchDirectPlaybackFromPayload = async (payload) => {
            const directUrl = cleanLaunchValue(payload?.directUrl || payload?.url);
            const bingeWatchToken = cleanLaunchValue(payload?.bingeWatchToken);
            if (!directUrl && !bingeWatchToken) return false;

            const mode = cleanLaunchValue(payload?.mode || 'itv').toLowerCase();
            const params = new URLSearchParams();
            params.set('mode', ['itv', 'vod', 'series'].includes(mode) ? mode : 'itv');
            params.set('accountId', cleanLaunchValue(payload?.accountId));
            params.set('categoryId', cleanLaunchValue(payload?.categoryId || payload?.seriesCategoryId));
            if (directUrl) params.set('directUrl', directUrl);
            if (bingeWatchToken) params.set('bingeWatchToken', bingeWatchToken);
            if (payload?.episodeId) params.set('episodeId', cleanLaunchValue(payload.episodeId));
            const playbackUrl = buildPlayerUrlFromQueryParams(params);

            contentMode.value = cleanLaunchValue(params.get('mode') || 'itv');
            activeTab.value = 'accounts';
            viewState.value = 'channels';
            selectedAccountId.value = cleanLaunchValue(params.get('accountId')) || null;
            currentContext.value.accountId = selectedAccountId.value;
            currentContext.value.categoryId = cleanLaunchValue(params.get('categoryId'));
            const selectedAccount = accounts.value.find(a => String(a.dbId) === String(selectedAccountId.value || ''));
            currentContext.value.accountType = selectedAccount?.type || null;

            await startPlayback(playbackUrl, {
                id: directUrl || bingeWatchToken,
                channelId: cleanLaunchValue(payload?.channelId || payload?.episodeId),
                name: cleanLaunchValue(payload?.name) || 'Web Playback',
                cmd: directUrl,
                accountId: selectedAccountId.value || '',
                categoryId: currentContext.value.categoryId,
                type: 'channel',
                mode: contentMode.value,
                playRequestUrl: playbackUrl
            }, {expandPlayer: true});
            if (!isStandalonePlayerRoute()) {
                window.history.replaceState({}, document.title, `${window.location.origin}${window.location.pathname}`);
            }
            return true;
        };

        const launchPlaybackFromPayload = async (payload) => {
            if (!payload) return false;
            if (payload?.channel) {
                await launchDrmPlaybackFromPayload(payload);
                return true;
            }
            return await launchDirectPlaybackFromPayload(payload);
        };

        const serializeBingeWatchEpisode = (episode = {}) => ({
            dbId: String(episode.dbId || ''),
            channelId: String(episode.channelId || episode.id || ''),
            categoryId: String(episode.categoryId || currentContext.value.categoryId || ''),
            name: String(episode.name || ''),
            cmd: String(episode.cmd || ''),
            cmd_1: String(episode.cmd_1 || ''),
            cmd_2: String(episode.cmd_2 || ''),
            cmd_3: String(episode.cmd_3 || ''),
            logo: String(episode.logo || ''),
            description: String(episode.description || ''),
            season: String(episodeSeasonOrDefault(episode)),
            episodeNum: String(resolvePlaybackEpisodeNumber(episode) || ''),
            releaseDate: String(episode.releaseDate || ''),
            rating: String(episode.rating || ''),
            duration: String(episode.duration || ''),
            drmType: String(episode.drmType || ''),
            drmLicenseUrl: String(episode.drmLicenseUrl || ''),
            clearKeysJson: String(episode.clearKeysJson || ''),
            inputstreamaddon: String(episode.inputstreamaddon || ''),
            manifestType: String(episode.manifestType || '')
        });

        const setPlaybackNavigation = (items, currentItem, play, isPlayable = item => !!cleanLaunchValue(item?.cmd || item?.command)) => {
            playbackNavigation.value = window.UIPTVControls?.createPlaybackNavigation(
                items, currentItem, play, isPlayable
            ) || null;
            syncSharedHeader();
        };

        const clearPlaybackNavigation = () => {
            playbackNavigation.value = null;
            syncSharedHeader();
        };

        const navigatePlayback = (offset) => {
            const next = window.UIPTVControls?.movePlaybackNavigation(playbackNavigation.value, offset);
            if (!next) return;
            playbackNavigation.value = next;
            syncSharedHeader();
            next.play(next.items[next.currentIndex]);
        };

        const capturePlaybackContext = () => ({
            context: {...currentContext.value},
            mode: contentMode.value,
            seriesState: {
                selectedSeriesId: getModeState('series').selectedSeriesId,
                selectedSeriesCategoryId: getModeState('series').selectedSeriesCategoryId
            }
        });

        const playChannelFromNavigation = (channel, snapshot) => {
            const previousContext = currentContext.value;
            const previousMode = contentMode.value;
            const seriesState = getModeState('series');
            const previousSeriesSelection = {
                selectedSeriesId: seriesState.selectedSeriesId,
                selectedSeriesCategoryId: seriesState.selectedSeriesCategoryId
            };
            currentContext.value = {...snapshot.context};
            contentMode.value = snapshot.mode;
            Object.assign(seriesState, snapshot.seriesState);
            try {
                playChannel(channel, true);
            } finally {
                currentContext.value = previousContext;
                contentMode.value = previousMode;
                Object.assign(seriesState, previousSeriesSelection);
            }
        };

        const startBingeWatchSeason = async () => {
            if (!canBingeWatchSeason.value || bingeWatchLoading.value) return;
            clearPlaybackNavigation();
            const modeState = getModeState('series');
            const season = String(selectedBingeWatchSeason.value || '1');
            const seriesId = String(modeState.selectedSeriesId || '');
            const categoryId = String(modeState.selectedSeriesCategoryId || currentContext.value.categoryId || '');
            bingeWatchLoading.value = true;
            playbackError.value = '';
            try {
                const response = await fetch(`${window.location.origin}/bingeWatchSession`, {
                    method: 'POST',
                    headers: {'Content-Type': 'application/json'},
                    body: JSON.stringify({
                        accountId: currentContext.value.accountId || '',
                        categoryId,
                        seriesId,
                        season,
                        episodes: bingeWatchSeasonEpisodes.value.map(serializeBingeWatchEpisode)
                    })
                });
                const data = await response.json().catch(() => ({}));
                if (!response.ok || !data?.token) {
                    throw new Error(data?.message || 'Unable to prepare binge watch session.');
                }
                const playbackUrl = buildBingeWatchPlaybackUrl(data.token);
                await startPlayback(playbackUrl, {
                    id: `binge-${data.token}`,
                    channelId: '',
                    name: seriesDetail.value?.name || bingeWatchButtonLabel.value,
                    logo: resolveLogoUrl(seriesDetail.value?.cover || ''),
                    accountId: currentContext.value.accountId || '',
                    categoryId,
                    seriesParentId: seriesId,
                    season,
                    bingeWatchToken: data.token,
                    type: 'channel',
                    mode: 'series',
                    playRequestUrl: playbackUrl
                });
            } catch (e) {
                console.error('Failed to start binge watch', e);
                playbackError.value = e?.message || 'Unable to start binge watch.';
            } finally {
                bingeWatchLoading.value = false;
            }
        };

        const playChannel = (channel, preserveNavigation = false) => {
            scrollToTop();
            const navigationItems = viewState.value === 'episodes'
                ? filteredSeriesEpisodes.value
                : filteredChannels.value;
            if (!preserveNavigation) {
                const contextSnapshot = capturePlaybackContext();
                setPlaybackNavigation(navigationItems, channel, target => playChannelFromNavigation(target, contextSnapshot));
            }
            const modeToUse = String(contentMode.value || 'itv').toLowerCase();
            const playbackCategoryId = resolvePlaybackCategoryIdForChannel(channel, modeToUse);
            const channelIdentifier = channel.dbId || channel.channelId || channel.id;
            const playbackUrl = buildPlayerUrlForChannel(channel, modeToUse);
            const nextChannel = {
                id: channelIdentifier,
                dbId: channel.dbId || '',
                channelId: channel.channelId || channelIdentifier,
                name: channel.name,
                logo: resolveLogoUrl(channel.logo),
                cmd: channel.cmd,
                drmType: channel.drmType,
                drmLicenseUrl: channel.drmLicenseUrl,
                clearKeysJson: channel.clearKeysJson,
                inputstreamaddon: channel.inputstreamaddon,
                manifestType: channel.manifestType,
                season: modeToUse === 'series' ? resolvePlaybackSeason(channel) : '',
                episodeNum: modeToUse === 'series' ? resolvePlaybackEpisodeNumber(channel) : '',
                seriesParentId: modeToUse === 'series' ? String(getModeState('series')?.selectedSeriesId || '') : '',
                accountId: currentContext.value.accountId,
                categoryId: playbackCategoryId,
                type: 'channel',
                mode: modeToUse,
                playRequestUrl: playbackUrl
            };
            recordRecentlyPlayedBookmark({...channel,
                channelId: nextChannel.channelId, channelName: channel.name,
                accountName: resolveAccountName(nextChannel.accountId), accountId: nextChannel.accountId,
                accountAction: modeToUse, sourceChannelDbId: channelIdentifier, sourceCategoryId: playbackCategoryId,
                playbackQuery: new URL(playbackUrl, window.location.origin).search
            });
            startPlayback(playbackUrl, nextChannel);
        };

        const playBookmark = (bookmark, preserveNavigation = false) => {
            scrollToTop();
            if (!preserveNavigation) {
                setPlaybackNavigation(filteredBookmarks.value, bookmark, target => playBookmark(target, true));
            }
            const bookmarkMode = String(bookmark.accountAction || bookmark.mode || 'itv').toLowerCase();
            if (bookmark.isUnsavedRecent) {
                const playbackUrl = `${window.location.origin}/player${bookmark.playbackQuery}`;
                const nextChannel = {...bookmark, id: bookmark.sourceChannelDbId || bookmark.channelId,
                    dbId: bookmark.sourceChannelDbId || '', name: bookmark.channelName,
                    accountId: resolveAccountId(bookmark.accountName) || bookmark.accountId,
                    categoryId: bookmark.sourceCategoryId, mode: bookmarkMode, type: 'channel', bookmarkId: '', playRequestUrl: playbackUrl};
                recordRecentlyPlayedBookmark(bookmark);
                startPlayback(playbackUrl, nextChannel);
                return;
            }
            const query = new URLSearchParams();
            query.set('bookmarkId', bookmark.dbId);
            appendPlaybackCompatParams(query, bookmarkMode);
            const playbackUrl = `${window.location.origin}/player?${query.toString()}`;

            const nextChannel = {
                id: bookmark.dbId,
                name: bookmark.channelName,
                logo: resolveLogoUrl(bookmark.logo),
                accountName: bookmark.accountName,
                accountId: resolveAccountId(bookmark.accountName),
                categoryId: bookmark.categoryId || '',
                channelId: bookmark.channelId || '',
                cmd: bookmark.cmd || '',
                seriesParentId: bookmark.seriesParentId || bookmark.seriesId || '',
                bookmarkId: bookmark.dbId,
                type: 'bookmark',
                mode: bookmarkMode,
                playRequestUrl: playbackUrl
            };
            const directQuery = new URLSearchParams();
            directQuery.set('accountId', nextChannel.accountId || '');
            directQuery.set('channelId', bookmark.channelId || '');
            let sourceCategory = {};
            try { sourceCategory = JSON.parse(bookmark.categoryJson || '{}'); } catch (_) { /* Legacy favourite. */ }
            directQuery.set('categoryId', sourceCategory.dbId || sourceCategory.categoryId || '');
            for (const field of ['cmd', 'drmType', 'drmLicenseUrl', 'clearKeysJson', 'inputstreamaddon', 'manifestType']) {
                if (bookmark[field]) directQuery.set(field, bookmark[field]);
            }
            directQuery.set('name', bookmark.channelName || '');
            appendPlaybackCompatParams(directQuery, bookmarkMode);
            recordRecentlyPlayedBookmark({...bookmark, accountId: nextChannel.accountId,
                sourceCategoryId: directQuery.get('categoryId'), playbackQuery: `?${directQuery.toString()}`});
            startPlayback(playbackUrl, nextChannel);
        };

        const handleChannelSelection = async (channel) => {
            if (contentMode.value === 'series' && viewState.value === 'channels') {
                const seriesId = channel.channelId || channel.id || channel.dbId;
                const modeState = getModeState('series');
                modeState.selectedSeriesId = String(seriesId || '');
                modeState.selectedSeriesCategoryId = String(channel?.categoryId || currentContext.value.categoryId || '');
                if (!watchingNowDrilldown.value) {
                    modeState.selectedSeason = '';
                    modeState.selectedEpisodeId = '';
                    modeState.selectedEpisodeNum = '';
                    modeState.selectedEpisodeName = '';
                }
                modeState.detail = {
                    name: channel.name || 'Series',
                    cover: resolveLogoUrl(channel.logo),
                    plot: '',
                    cast: '',
                    director: '',
                    genre: '',
                    releaseDate: '',
                    rating: '',
                    tmdb: '',
                    imdbUrl: '',
                    episodesMeta: []
                };
                seriesDetail.value = modeState.detail;
                seriesDetailLoading.value = true;
                await loadSeriesEpisodes(seriesId, modeState.selectedSeriesCategoryId);
                (async () => {
                    try {
                        const query = new URLSearchParams({
                            seriesId: String(seriesId || ''),
                            accountId: String(currentContext.value.accountId || ''),
                            categoryId: String(modeState.selectedSeriesCategoryId || currentContext.value.categoryId || ''),
                            seriesName: String(channel.name || '')
                        });
                        const response = await fetch(`${window.location.origin}/seriesDetails?${query}`);
                        if (!response.ok) throw new Error(`Series details unavailable (${response.status})`);
                        const data = await response.json();
                        if (!data || typeof data !== 'object') throw new Error('Invalid series details response');
                        if (String(modeState.selectedSeriesId || '') !== String(seriesId || '')) return;

                        const detail = {...(modeState.detail || {})};
                        if (data?.seasonInfo) {
                            const info = data.seasonInfo;
                            mergeDetailIfBlank(detail, info, 'name');
                            mergeDetailIfBlank(detail, info, 'cover');
                            mergeDetailIfBlank(detail, info, 'plot');
                            mergeDetailIfBlank(detail, info, 'cast');
                            mergeDetailIfBlank(detail, info, 'director');
                            mergeDetailIfBlank(detail, info, 'genre');
                            mergeDetailIfBlank(detail, info, 'releaseDate');
                            mergeDetailIfBlank(detail, info, 'rating');
                            mergeDetailIfBlank(detail, info, 'tmdb');
                            mergeDetailIfBlank(detail, info, 'imdbUrl');
                        }
                        if (Array.isArray(data?.episodesMeta)) {
                            detail.episodesMeta = data.episodesMeta;
                        }
                        if (Array.isArray(data?.episodes) && data.episodes.length > 0 && (!episodes.value || episodes.value.length === 0)) {
                            episodes.value = data.episodes.map(normalizeChannel);
                        }
                        episodes.value = enrichEpisodesFromMeta(episodes.value, detail);
                        modeState.episodes = [...episodes.value];
                        modeState.detail = detail;
                        seriesDetail.value = detail;
                        ensureSeriesSeasonSelected();
                    } catch (e) {
                        console.error('Failed to load series details', e);
                    } finally {
                        seriesDetailLoading.value = false;
                    }
                })();
                return;
            }
            if (contentMode.value === 'vod' && viewState.value === 'channels') {
                playChannel(channel);
                return;
            }
            playChannel(channel);
        };

        const applyMutePreference = (video) => {
            if (!video) return;
            const shouldMute = !!isMuted.value;
            video.muted = shouldMute;
            if (!shouldMute && video.volume === 0) {
                video.volume = 1;
            }
        };

        const readFiniteDuration = (video) => {
            const duration = Number(video?.duration || 0);
            return Number.isFinite(duration) && duration > 0 ? duration : 0;
        };

        const resetPlaybackProgress = () => {
            playbackCurrentTime.value = 0;
            playbackDuration.value = 0;
            playbackProgressDragging.value = false;
        };

        const syncPlaybackProgress = () => {
            const video = ensureVideoElement();
            if (!video) {
                resetPlaybackProgress();
                return;
            }
            playbackDuration.value = readFiniteDuration(video);
            if (!playbackProgressDragging.value) {
                const currentTime = Number(video.currentTime || 0);
                playbackCurrentTime.value = Number.isFinite(currentTime) && currentTime > 0 ? currentTime : 0;
            }
        };

        const formatPlaybackTime = (seconds) => {
            const totalSeconds = Math.max(0, Math.floor(Number(seconds || 0)));
            const hours = Math.floor(totalSeconds / 3600);
            const minutes = Math.floor((totalSeconds % 3600) / 60);
            const secs = totalSeconds % 60;
            const pad = (value) => String(value).padStart(2, '0');
            return hours > 0
                ? `${hours}:${pad(minutes)}:${pad(secs)}`
                : `${minutes}:${pad(secs)}`;
        };

        const seekPlayback = (event) => {
            const video = ensureVideoElement();
            if (!video || !playbackSeekable.value) return;
            const requestedTime = Number(event?.target?.value || 0);
            if (!Number.isFinite(requestedTime)) return;
            const nextTime = Math.min(Math.max(requestedTime, 0), playbackDuration.value);
            playbackProgressDragging.value = true;
            playbackCurrentTime.value = nextTime;
            try {
                video.currentTime = nextTime;
            } finally {
                playbackProgressDragging.value = false;
            }
        };

        const bindPlaybackEvents = (video) => {
            if (!video) return;
            applyMutePreference(video);
            video.onended = async () => {
                await triggerPlaybackEnded();
            };
            video.onerror = async () => {
                await triggerRepeatReload();
            };
            video.onvolumechange = () => {
                isMuted.value = video.muted || video.volume === 0;
            };
            video.ontimeupdate = syncPlaybackProgress;
            video.ondurationchange = syncPlaybackProgress;
            video.onloadedmetadata = syncPlaybackProgress;
            video.onprogress = syncPlaybackProgress;
            isMuted.value = video.muted || video.volume === 0;
            syncPlaybackProgress();
        };

        const clearActiveBingeWatch = () => {
            activeBingeWatch.value = {token: '', currentEpisodeId: '', items: []};
        };

        const normalizeBingeWatchItem = (item = {}) => ({
            episodeId: String(item.episodeId || '').trim(),
            episodeName: String(item.episodeName || '').trim(),
            season: String(item.season || '').trim(),
            episodeNumber: String(item.episodeNumber || item.episodeNum || '').trim()
        });

        const syncBingeWatchState = (channelData = {}) => {
            const binge = channelData?.bingeWatch;
            const items = Array.isArray(binge?.items)
                ? binge.items.map(normalizeBingeWatchItem).filter(item => item.episodeId)
                : [];
            const token = String(binge?.token || '').trim();
            if (!token || items.length === 0) {
                clearActiveBingeWatch();
                return;
            }

            const currentEpisodeId = String(binge.currentEpisodeId || items[0].episodeId || '').trim();
            activeBingeWatch.value = {token, currentEpisodeId, items};

            const resolvedChannel = channelData?.channel || {};
            if (currentChannel.value) {
                currentChannel.value = {
                    ...currentChannel.value,
                    id: currentEpisodeId || currentChannel.value.id,
                    channelId: currentEpisodeId || resolvedChannel.channelId || currentChannel.value.channelId,
                    name: channelData.title || resolvedChannel.name || currentChannel.value.name,
                    season: resolvedChannel.season || currentChannel.value.season,
                    episodeNum: resolvedChannel.episodeNum || currentChannel.value.episodeNum,
                    bingeWatchToken: token,
                    episodeId: currentEpisodeId
                };
            }
        };

        const buildBingeWatchPlaybackUrl = (token, episodeId = '') => {
            const query = new URLSearchParams();
            query.set('mode', 'series');
            query.set('accountId', currentChannel.value?.accountId || currentContext.value.accountId || '');
            query.set('categoryId', currentChannel.value?.categoryId || currentContext.value.categoryId || '');
            query.set('bingeWatchToken', token);
            if (episodeId) {
                query.set('episodeId', episodeId);
            }
            appendPlaybackCompatParams(query, 'series');
            return `${window.location.origin}/player?${query.toString()}`;
        };

        const playBingeWatchEpisodeAt = async (index) => {
            const state = activeBingeWatch.value;
            const item = state.items?.[index];
            if (!state.token || !item?.episodeId) return false;
            const playbackUrl = buildBingeWatchPlaybackUrl(state.token, item.episodeId);
            await startPlayback(playbackUrl, {
                id: item.episodeId,
                channelId: item.episodeId,
                name: item.episodeName || `Episode ${index + 1}`,
                logo: currentChannel.value?.logo || seriesDetail.value?.cover || '',
                accountId: currentChannel.value?.accountId || currentContext.value.accountId || '',
                categoryId: currentChannel.value?.categoryId || currentContext.value.categoryId || '',
                season: item.season || '',
                episodeNum: item.episodeNumber || '',
                bingeWatchToken: state.token,
                episodeId: item.episodeId,
                type: 'channel',
                mode: 'series',
                playRequestUrl: playbackUrl
            });
            return true;
        };

        const playNextBingeWatchIfAvailable = async () => {
            const state = activeBingeWatch.value;
            if (!state.token || !Array.isArray(state.items) || state.items.length === 0) return false;
            const currentIndex = state.items.findIndex(item => item.episodeId === state.currentEpisodeId);
            const nextIndex = currentIndex < 0 ? 1 : currentIndex + 1;
            if (nextIndex < 0 || nextIndex >= state.items.length) return false;
            return await playBingeWatchEpisodeAt(nextIndex);
        };

        const triggerPlaybackEnded = async () => {
            if (await playNextBingeWatchIfAvailable()) {
                return;
            }
            await triggerRepeatReload();
        };

        const triggerRepeatReload = async () => {
            if (!repeatEnabled.value || !currentChannel.value?.playRequestUrl || repeatReloadInFlight) return;
            repeatReloadInFlight = true;
            try {
                await startPlayback(currentChannel.value.playRequestUrl, currentChannel.value);
            } finally {
                repeatReloadInFlight = false;
            }
        };

        const buildStrategyKey = (channel) => {
            if (!channel) return '';
            const id = String(channel.channelId || channel.id || channel.dbId || '').trim();
            const accountId = String(channel.accountId || '').trim();
            const url = String(channel.playRequestUrl || channel.url || channel.cmd || '').trim();
            return [accountId, id, url].join('|');
        };

        const ensureVideoElement = () => {
            const container = document.getElementById('player');
            if (!container) return videoPlayer.value;
            let video = container.querySelector('[data-uiptv-media], video');
            if (!video || !video.isConnected) {
                container.innerHTML = '';
                video = document.createElement('video');
                video.autoplay = true;
                video.controls = true;
                video.setAttribute('playsinline', '');
                container.appendChild(video);
            }
            window.UIPTVModernPlayer.wrap(video);
            window.UIPTVModernPlayer.syncControls(video);
            videoPlayer.value = video;
            return video;
        };

        const resetVideoSource = (video) => {
            if (!video) return;
            video.pause();
            video.removeAttribute('src');
            if ('srcObject' in video) {
                video.srcObject = null;
            }
            video.load();
        };

        const clearVideoElement = (video) => {
            if (!video) return;
            video.onended = null;
            video.onerror = null;
            video.onvolumechange = null;
            video.ontimeupdate = null;
            video.ondurationchange = null;
            video.onloadedmetadata = null;
            video.onprogress = null;
            resetVideoSource(video);
            resetPlaybackProgress();
        };

        const isSamePlaybackTarget = (a, b) => {
            if (!a || !b) return false;
            const aId = String(a.channelId || a.id || '').trim();
            const bId = String(b.channelId || b.id || '').trim();
            if (!aId || !bId || aId !== bId) return false;
            if (String(a.accountId || '') !== String(b.accountId || '')) return false;
            if (String(a.mode || '') !== String(b.mode || '')) return false;
            if (String(a.season || '') !== String(b.season || '')) return false;
            if (String(a.episodeNum || '') !== String(b.episodeNum || '')) return false;
            if (String(a.bookmarkId || '') !== String(b.bookmarkId || '')) return false;
            return true;
        };

        const PLAYBACK_GESTURE_REQUIRED_MESSAGE = 'Click play to start playback.';

        const isPlaybackGestureError = (error) => {
            const text = `${error?.name || ''} ${error?.message || error || ''}`.toLowerCase();
            return text.includes('notallowederror')
                || text.includes('user gesture')
                || text.includes("didn't interact")
                || text.includes('did not interact')
                || text.includes('play() failed because')
                || text.includes('autoplay');
        };

        const isInterruptedPlaybackError = (error) => {
            const text = `${error?.name || ''} ${error?.message || error || ''}`.toLowerCase();
            return text.includes('aborterror')
                || text.includes('interrupted by a call to pause')
                || text.includes('interrupted by a new load request')
                || text.includes('interrupted because media was removed')
                || text.includes('the play() request was interrupted');
        };

        const clearPlaybackGestureRequirement = () => {
            playbackGestureRequired.value = false;
            playbackGestureResume = null;
        };

        const enableMutedAutoplayFallback = () => {
            const video = ensureVideoElement();
            if (!video) return false;
            video.muted = true;
            isMuted.value = true;
            return true;
        };

        const playWithGestureFallback = async (playAction) => {
            if (typeof playAction !== 'function') return true;
            try {
                await playAction();
                clearPlaybackGestureRequirement();
                return true;
            } catch (e) {
                // Chrome rejects pending play() promises when normal cleanup pauses, reloads, or removes
                // the media element. Treat those as benign cancellations instead of playback failures.
                if (isInterruptedPlaybackError(e)) {
                    return false;
                }

                if (!isPlaybackGestureError(e)) {
                    throw e;
                }
                if (enableMutedAutoplayFallback()) {
                    try {
                        await playAction();
                        playbackError.value = '';
                        clearPlaybackGestureRequirement();
                        return true;
                    } catch (mutedError) {
                        if (isInterruptedPlaybackError(mutedError)) {
                            return false;
                        }
                        if (!isPlaybackGestureError(mutedError)) {
                            throw mutedError;
                        }
                    }
                }
                playbackGestureRequired.value = true;
                playbackError.value = PLAYBACK_GESTURE_REQUIRED_MESSAGE;
                playbackGestureResume = playAction;
                return false;
            }
        };

        const resumeBlockedPlayback = async () => {
            const resume = playbackGestureResume;
            if (typeof resume !== 'function') {
                playbackGestureRequired.value = false;
                playbackError.value = '';
                await ensurePlaybackNotPaused();
                return;
            }
            try {
                playbackError.value = '';
                await resume();
                clearPlaybackGestureRequirement();
                isPlaying.value = true;
            } catch (e) {
                if (isInterruptedPlaybackError(e)) {
                    return;
                }
                if (isPlaybackGestureError(e)) {
                    playbackGestureRequired.value = true;
                    playbackError.value = PLAYBACK_GESTURE_REQUIRED_MESSAGE;
                    return;
                }
                playbackGestureRequired.value = false;
                playbackError.value = `Playback failed: ${e?.message || 'No supported source found'}`;
                console.warn('Playback resume failed.', e);
            }
        };

        const startPlayback = async (url, nextChannel = null, options = {}) => {
            const request = playbackRequestState.begin();
            const requestId = request.id;
            const controller = request.controller;
            try {
                // If another startPlayback is already running, abort it and process this request instead.
                if (playbackInFlight) {
                    // Fully reset video element to prevent blank screen on rapid stream switch.
                    const video = ensureVideoElement();
                    if (video) {
                        resetVideoSource(video);
                    }
                    await stopPlayback(true);
                    // Small delay to let cleanup complete before starting the new request.
                    await new Promise(resolve => setTimeout(resolve, 50));
                }
                playbackInFlight = true;

                controlsVisible.value = true;
                playerManuallyHidden.value = false;
                const targetChannel = nextChannel ? {...nextChannel} : currentChannel.value;
                const switching = targetChannel && currentChannel.value && !isSamePlaybackTarget(currentChannel.value, targetChannel);
                if (switching) {
                    await stopPlaybackAndHide({reason: 'switch', notify: true, resetStrategy: true, hideControls: false, invalidateRequest: false});
                }
                if (options.expandPlayer === true) {
                    playerExpanded.value = true;
                }
                const channelKey = buildStrategyKey(targetChannel);
                if (channelKey && channelKey !== strategyOverrideKey) {
                    strategyOverride.value = 'auto';
                    strategyOverrideKey = channelKey;
                }
                pendingPlaybackKey.value = buildPlaybackTargetKey({
                    id: targetChannel?.channelId || targetChannel?.id || '',
                    accountId: targetChannel?.accountId || '',
                    accountName: targetChannel?.accountName || '',
                    mode: targetChannel?.mode || '',
                    season: targetChannel?.season || '',
                    episodeNum: targetChannel?.episodeNum || '',
                    bookmarkId: targetChannel?.bookmarkId || ''
                });
                playbackLoading.value = true;
                playbackMode.value = 'loading';
                playbackError.value = '';
                clearPlaybackGestureRequirement();
                if (!switching) {
                    await stopPlayback(true);
                    await new Promise(resolve => setTimeout(resolve, 80));
                }
                if (!isCurrentPlaybackRequest(requestId)) return;
                currentChannel.value = targetChannel;
                isPlaying.value = true;
                const channelData = await withPlaybackStartupTimeout((async () => {
                    const response = await fetch(url, {signal: controller.signal});
                    if (!response.ok) {
                        throw new Error(`Playback request failed (${response.status})`);
                    }
                    return response.json();
                })(), 'Player resolution', () => controller.abort());
                if (!isCurrentPlaybackRequest(requestId)) return;
                syncBingeWatchState(channelData);
                await initPlayer(channelData, requestId);
                if (currentChannel.value?.mode === 'series') {
                    await refreshSeriesEpisodeWatchState();
                    await ensureSeriesWatchingNow();
                }
            } catch (e) {
                if (e?.name === 'AbortError') return;
                if (isInterruptedPlaybackError(e)) return;
                if (!isCurrentPlaybackRequest(requestId)) return;
                if (isBrowserUnsupportedMediaError(e)) {
                    console.warn(`Failed to start playback: ${e?.message || e}`);
                } else {
                    console.error('Failed to start playback', e);
                }
                playbackError.value = `Playback failed: ${e?.message || 'Unknown error'}`;
                isPlaying.value = false;
            } finally {
                if (playbackRequestState.finish(requestId, controller)) {
                    playbackLoading.value = false;
                    if (!isPlaying.value) {
                        playbackMode.value = '';
                    }
                    pendingPlaybackKey.value = '';
                    playbackInFlight = false;
                }
            }
        };

        const stopPlayback = async (preserveUi = false, invalidateRequest = !preserveUi) => {
            if (!preserveUi && invalidateRequest) {
                playbackRequestState.supersede();
                playbackInFlight = false;
                pendingPlaybackKey.value = '';
            }
            if (mkvPlayer) {
                mkvPlayer.destroy();
                mkvPlayer = null;
            }
            if (playerInstance.value) {
                try {
                    await playerInstance.value.destroy();
                } catch (e) {
                    console.warn('Error destroying Shaka player', e);
                }
                playerInstance.value = null;
                const video = ensureVideoElement();
                if (video) {
                    resetVideoSource(video);
                }
            }
            if (mpegtsPlayer.value) {
                try {
                    mpegtsPlayer.value.destroy();
                } catch (e) {
                    console.warn('Error destroying MPEGTS player', e);
                }
                mpegtsPlayer.value = null;
                const video = ensureVideoElement();
                if (video) {
                    resetVideoSource(video);
                }
            }

            if (hlsPlayer.value) {
                try {
                    hlsPlayer.value.destroy();
                } catch (e) {
                    console.warn('Error destroying hls.js player', e);
                }
                hlsPlayer.value = null;
                const video = ensureVideoElement();
                if (video) {
                    resetVideoSource(video);
                }
            }

            if (videoJsPlayer.value) {
                try {
                    videoJsPlayer.value.dispose();
                } catch (e) {
                    console.warn('Error destroying Video.js player', e);
                }
                videoJsPlayer.value = null;
            }

            const video = ensureVideoElement();
            clearVideoElement(video);

            if (!preserveUi) {
                playbackLoading.value = false;
                playbackMode.value = '';
                isPlaying.value = false;
                currentChannel.value = null;
                playbackError.value = '';
                clearPlaybackGestureRequirement();
                playerExpanded.value = false;
                playerManuallyHidden.value = false;
                clearActiveBingeWatch();
            }

            if (video) {
                window.UIPTVModernPlayer.syncControls(video);
            }
            videoTracks.value = [];
            audioTracks.value = [];
            textTracks.value = [];
            selectedTextTrackId.value = 'off';
        };

        const stopPlaybackAndHide = async (options = {}) => {
            const notify = options.notify !== false;
            const reason = options.reason || 'stop';
            const resetStrategy = options.resetStrategy !== false;
            const hideControls = options.hideControls !== false;
            const invalidateRequest = options.invalidateRequest !== false;
            if (reason !== 'switch') {
                clearPlaybackNavigation();
            }
            if (notify) {
                notifyPlayerClosed(reason);
            }
            if (resetStrategy) {
                resetPlaybackDefaults();
            }
            // Ensure UI hides immediately on explicit stop.
            playbackLoading.value = false;
            playbackMode.value = '';
            isPlaying.value = false;
            currentChannel.value = null;
            playbackError.value = '';
            clearPlaybackGestureRequirement();
            if (hideControls) {
                controlsVisible.value = false;
            }
            playerExpanded.value = false;
            playerManuallyHidden.value = false;
            await stopPlayback(false, invalidateRequest);
        };

        const initPlayer = async (channel, requestId = playbackRequestState.currentId()) => {
            throwIfPlaybackSuperseded(requestId);
            channel = {...channel, url: normalizeWebPlaybackUrl(channel.url)};
            const proxyUrl = buildProxyStreamUrl(channel.url, channel.accountId);
            if (proxyUrl) channel = {...channel, url: proxyUrl};
            const uri = channel.url;
            if (!uri) {
                console.error('No URL provided for playback.');
                playbackError.value = 'Playback failed: no stream URL returned.';
                isPlaying.value = false;
                return;
            }

            const initRequestId = playbackRequestState.currentId();
            await nextTick();
            throwIfPlaybackSuperseded(requestId);
            try {
                await window.UIPTVModernPlayer.ready();
            } catch (error) {
                console.warn('Modern controls unavailable; retaining native playback', error);
            }

            if (!isCurrentPlaybackRequest(initRequestId)) return;
            const video = ensureVideoElement();
            if (!video) {
                console.error('Video element not found.');
                playbackError.value = 'Playback failed: video element not available.';
                return;
            }

            bindPlaybackEvents(video);

            const override = String(strategyOverride.value || 'auto').toLowerCase();
            const userAgent = navigator.userAgent || '';
            const isIos = /iPhone|iPad|iPod/i.test(userAgent);
            const isSafari = /Safari/i.test(userAgent) && !/Chrome|CriOS|Chromium|Edg|OPR|Firefox|FxiOS/i.test(userAgent);
            const canNative = Boolean(video.canPlayType('application/vnd.apple.mpegurl'));
            const hasDRM = channel.drm != null;
            const strategyHint = String(channel.strategyHint || '').trim().toUpperCase();
            let mediaStrategy = String(channel?.mediaInfo?.strategy || '').trim().toLowerCase();
            const manifestType = String(channel?.drm?.manifestType || channel?.manifestType || '').toLowerCase();
            let isTs = isTsLikeUrl(uri, manifestType, channel.mode || currentChannel.value?.mode);
            let isHls = playbackUtils.isHlsLikeUrl(uri, manifestType);
            let isDash = playbackUtils.isDashLikeUrl(uri, manifestType);
            const prefersNativeHls = canNative && (isIos || isSafari);

            // Short provider links can redirect to HLS/DASH without a file suffix.
            // Probe only unresolved automatic routes; known formats and DRM keep their path.
            if (!hasDRM && override === 'auto' && (!mediaStrategy || mediaStrategy === 'unknown')
                && !isTs && !isHls && !isDash) {
                const probeUrl = uri;
                const detected = await playbackUtils.probeStreamFormat(probeUrl, playbackRequestState.controller?.signal);
                throwIfPlaybackSuperseded(requestId);
                if (detected) {
                    mediaStrategy = detected;
                    isHls = detected === 'hls';
                    isDash = detected === 'dash';
                    isTs = detected === 'mpegts';
                    channel = {...channel, detectedMediaStrategy: detected, url: uri,
                        manifestType: isHls ? 'm3u8' : isDash ? 'mpd' : channel.manifestType};
                }
            }

            if (!hasDRM && mediaStrategy && mediaStrategy !== 'unknown') {
                channel = {
                    ...channel,
                    detectedMediaStrategy: channel.detectedMediaStrategy || mediaStrategy,
                    manifestType: channel.manifestType || (mediaStrategy === 'hls' ? 'm3u8' : mediaStrategy === 'dash' ? 'mpd' : channel.manifestType)
                };
            }

            if (!hasDRM && override === 'auto' && (mediaStrategy === 'mkv' || playbackUtils.isMkvLikeUrl(uri))) {
                await loadMkv(channel, requestId);
                return;
            }

            if (!hasDRM && override === 'auto' && mediaStrategy === 'unsupported') {
                const format = channel.mediaInfo?.formatName || '';
                const codecs = [channel.mediaInfo?.videoCodec, channel.mediaInfo?.audioCodec].filter(Boolean).join(', ');
                const details = [format, codecs].filter(Boolean).join('; ');
                throw new Error(`This stream uses a format or codec the web player cannot play directly${details ? ` (${details})` : ''}.`);
            }

            // Follow the server's explicit same-origin route. Chromium needs an
            // adaptive player for proxied HLS instead of native HLS playback.
            if (strategyHint === 'NATIVE_PROXY' && !hasDRM && override === 'auto') {
                // The response URL is already routed through the local proxy by the enabled switch.
                const proxyUrl = buildProxyStreamUrl(uri, channel.accountId) || uri;
                const proxiedChannel = {
                    ...channel,
                    url: proxyUrl,
                    manifestType: manifestType || (mediaStrategy === 'hls' ? 'm3u8' : mediaStrategy === 'dash' ? 'mpd' : channel.manifestType)
                };
                if (mediaStrategy === 'unsupported') {
                    const format = channel.mediaInfo?.formatName || '';
                    const codecs = [channel.mediaInfo?.videoCodec, channel.mediaInfo?.audioCodec].filter(Boolean).join(', ');
                    const details = [format, codecs].filter(Boolean).join('; ');
                    throw new Error(`This stream uses a format or codec the web player cannot play directly${details ? ` (${details})` : ''}.`);
                } else if (mediaStrategy === 'mpegts' || isTs) {
                    await loadMpegTs({...proxiedChannel, url: proxyUrl}, requestId);
                } else if ((mediaStrategy === 'hls' || isHls) && prefersNativeHls) {
                    await loadNative(proxiedChannel, requestId);
                } else if (mediaStrategy === 'hls' || isHls) {
                    try {
                        await loadVideoJs(proxiedChannel, requestId);
                    } catch (videoJsError) {
                        console.warn('Video.js proxy HLS playback failed, trying Shaka fallback', videoJsError);
                        await loadShaka(proxiedChannel, requestId);
                    }
                } else if (mediaStrategy === 'dash' || isDash) {
                    await loadShaka(proxiedChannel, requestId);
                } else if (mediaStrategy === 'native') {
                    await loadNative(proxiedChannel, requestId);
                } else if (channel.mediaInfo) {
                    const format = channel.mediaInfo.formatName || 'unknown format';
                    if (format === 'unknown format') {
                        throw new Error('The provider response did not identify a playable format, so the web player could not select a playback engine.');
                    }
                    throw new Error(`The server identified ${format}, which the web player cannot play directly.`);
                } else {
                    await loadNative(proxiedChannel, requestId);
                }
                return;
            }

            if (override === 'proxy') {
                const proxyUrl = buildProxyStreamUrl(uri, channel.accountId) || uri;
                await loadNative({...channel, url: proxyUrl}, requestId);
                return;
            }
            if (override === 'direct') {
                await loadNative(channel, requestId);
                return;
            }
            if (override === 'mpegts') {
                await loadMpegTs({...channel, url: resolveMpegTsPlaybackUrl(uri)}, requestId);
                return;
            }
            if (override === 'videojs') {
                if (hasDRM) await loadShaka(channel, requestId);
                else await loadVideoJs(channel, requestId);
                return;
            }
            if (override === 'shaka') {
                await loadShaka(channel, requestId);
                return;
            }
            if (override === 'native') {
                await loadNative(channel, requestId);
                return;
            }
            // 'hls' override — route to Native or Shaka (with native inline video controls)
            if (override === 'hls') {
                if (prefersNativeHls) {
                    await loadNative(channel, requestId);
                } else {
                    await loadHlsPlayback(channel, requestId);
                }
                return;
            }

            const isHlsPlayback = mediaStrategy === 'hls' || isHls;
            if (hasDRM) {
                await loadShaka(channel, requestId);
            } else if (mediaStrategy === 'mpegts' || isTs) {
                await loadMpegTs({...channel, url: resolveMpegTsPlaybackUrl(uri)}, requestId);
            } else if (isHlsPlayback && prefersNativeHls) {
                await loadNative(channel, requestId);
            } else if (isHlsPlayback) {
                await loadHlsPlayback(channel, requestId);
            } else if (mediaStrategy === 'dash' || isDash) {
                await loadShaka(channel, requestId);
            } else if (mediaStrategy === 'native') {
                await loadNative(channel, requestId);
            } else if (canNative) {
                await loadNative(channel, requestId);
            } else {
                await loadShaka(channel, requestId);
            }
        };

        const loadMkv = async (channel, requestId) => {
            throwIfPlaybackSuperseded(requestId);
            const video = ensureVideoElement();
            window.UIPTVModernPlayer.syncControls(video);
            bindPlaybackEvents(video);
            const sourceUrl = normalizeWebPlaybackUrl(channel.url);
            let rejectFailure;
            const failed = new Promise((_, reject) => { rejectFailure = reject; });
            const player = new window.UIPTVMkvPlayer.MkvPlayer(video,
                sourceUrl, {
                    label: key => epgLabel(key),
                    onError: error => {
                        if (mkvPlayer !== player || !isCurrentPlaybackRequest(requestId)) return;
                        playbackError.value = epgLabel('webMkvPlaybackFailed');
                        video.pause();
                        isPlaying.value = false;
                        rejectFailure(error);
                    }
                });
            mkvPlayer = player;
            try {
                await withPlaybackStartupTimeout(Promise.race([(async () => {
                    await player.start();
                    throwIfPlaybackSuperseded(requestId);
                    await withPlaybackMediaError(video, () => playWithGestureFallback(() => video.play()), 'MKV');
                })(), failed]), 'MKV');
                throwIfPlaybackSuperseded(requestId);
                playbackMode.value = resolvePlaybackModeLabel(sourceUrl, 'mkv');
            } catch (error) {
                player.destroy();
                if (mkvPlayer === player) mkvPlayer = null;
                if (error?.name === 'AbortError') throw error;
                const unsupported = epgLabel('webMkvUnsupportedCodec').split('{codec}')[0];
                throw new Error(unsupported && error.message?.startsWith(unsupported)
                    ? error.message : epgLabel('webMkvPlaybackFailed'));
            }
        };

        const loadMpegTs = async (channel, requestId = playbackRequestState.currentId()) => {
            throwIfPlaybackSuperseded(requestId);
            await nextTick();
            throwIfPlaybackSuperseded(requestId);
            const video = ensureVideoElement();
            if (!video) return;
            window.UIPTVModernPlayer.syncControls(video);

            if (mpegtsPlayer.value) {
                try {
                    mpegtsPlayer.value.destroy();
                } catch (e) {
                    console.warn('Error destroying previous MPEGTS player', e);
                }
                mpegtsPlayer.value = null;
            }

            bindPlaybackEvents(video);
            const sourceUrl = normalizeWebPlaybackUrl(channel.url);
            const engine = window.mpegts;
            if (!canUseMpegts()) {
                console.warn('MPEG-TS playback requires mpegts.js, which is not available or not supported. Falling back to native playback, which will likely fail for MPEG-TS streams.');
                await loadNative({...channel, url: sourceUrl}, requestId);
                return;
            }

            try {
                const player = engine.createPlayer(
                    {
                        type: 'mpegts',
                        isLive: String(currentChannel.value?.mode || 'itv') === 'itv',
                        url: sourceUrl
                    },
                    {
                        enableWorker: true,
                        lazyLoad: false
                    }
                );
                mpegtsPlayer.value = player;
                let rejectStartupOnMpegTsError;
                const mpegTsStartupError = new Promise((_, reject) => {
                    rejectStartupOnMpegTsError = reject;
                });
                player.on(engine.Events.ERROR, async (_, detail) => {
                    const message = detail?.msg || detail?.message || 'MPEGTS error';
                    // If this player was already destroyed by stopPlayback (e.g. user switched channels),
                    // do NOT reset the video element — it may now belong to a newer stream.
                    if (mpegtsPlayer.value !== player || !isCurrentPlaybackRequest(requestId)) {
                        return;
                    }
                    const diagnostic = [detail?.type, detail?.detail, message].filter(Boolean).join(': ');
                    const error = new Error(`MPEG-TS stream error${diagnostic ? ` (${diagnostic})` : ''}`);
                    playbackError.value = `Playback failed: ${error.message}`;
                    rejectStartupOnMpegTsError(error);
                    mpegtsPlayer.value = null;
                    try {
                        player.destroy();
                    } catch (destroyErr) {
                        console.warn('Error destroying MPEGTS player after async error', destroyErr);
                    }
                    const video = videoPlayer.value;
                    if (video) {
                        resetVideoSource(video);
                    }
                });
                player.attachMediaElement(video);
                player.load();
                const playAction = typeof player.play === 'function' ? () => player.play() : () => video.play();
                await withPlaybackStartupTimeout(
                    Promise.race([
                        withPlaybackMediaError(video, () => playWithGestureFallback(playAction), 'MPEG-TS'),
                        mpegTsStartupError
                    ]),
                    'MPEG-TS'
                );
                throwIfPlaybackSuperseded(requestId);
                playbackMode.value = resolvePlaybackModeLabel(sourceUrl, 'mpegts', channel.detectedMediaStrategy || channel.manifestType);
            } catch (e) {
                const message = describeMpegTsFailure(e);
                if (mpegtsPlayer.value) {
                    try {
                        mpegtsPlayer.value.destroy();
                    } catch (destroyErr) {
                        console.warn('Error destroying MPEGTS player after failure', destroyErr);
                    }
                    mpegtsPlayer.value = null;
                }
                if (isCurrentPlaybackRequest(requestId) && mpegtsPlayer.value === null) clearVideoElement(video);
                if (isBrowserUnsupportedMediaError(e)) {
                    console.warn(message);
                } else {
                    console.warn(message, e);
                }
                throw new Error(message);
            }
        };

        const loadNative = async (channel, requestId = playbackRequestState.currentId()) => {
            throwIfPlaybackSuperseded(requestId);
            await nextTick();
            throwIfPlaybackSuperseded(requestId);
            const video = ensureVideoElement();
            if (!video) return;
            window.UIPTVModernPlayer.syncControls(video);

            bindPlaybackEvents(video);
            let sourceUrl = normalizeWebPlaybackUrl(channel.url);
            video.src = sourceUrl;
            try {
                const started = await withPlaybackStartupTimeout(
                    withPlaybackMediaError(video, () => playWithGestureFallback(() => video.play()), 'Native'),
                    'Native'
                );
                throwIfPlaybackSuperseded(requestId);
                playbackMode.value = resolvePlaybackModeLabel(sourceUrl, 'native', channel.detectedMediaStrategy || channel.mediaInfo?.strategy || channel.manifestType);
                if (!started) return;
            } catch (e) {
                throwIfPlaybackSuperseded(requestId);
                if (String(strategyOverride.value || 'auto') !== 'auto') {
                    playbackError.value = `Playback failed: ${e?.message || 'No supported source found'}`;
                    console.warn('Native playback failed.', e);
                    clearVideoElement(video);
                    throw e;
                }
                // If backend proxy fails transiently, retry once with cache-busting query.
                const isProxyUrl = String(sourceUrl || '').includes('/proxy-stream');
                if (isProxyUrl) {
                    try {
                        const parsed = new URL(sourceUrl, window.location.origin);
                        parsed.searchParams.set('_retry', String(Date.now()));
                        sourceUrl = parsed.toString();
                        video.src = sourceUrl;
                        const started = await withPlaybackStartupTimeout(
                            withPlaybackMediaError(video, () => playWithGestureFallback(() => video.play()), 'Proxy'),
                            'Proxy'
                        );
                        throwIfPlaybackSuperseded(requestId);
                        playbackMode.value = resolvePlaybackModeLabel(sourceUrl, 'native', channel.detectedMediaStrategy || channel.mediaInfo?.strategy || channel.manifestType);
                        if (!started) return;
                        return;
                    } catch (retryProxyErr) {
                        if (retryProxyErr?.name === 'AbortError') throw retryProxyErr;
                        console.warn('Proxy retry failed.', retryProxyErr);
                    }
                }

                // Retry with explicit HTTP downgrade for known Stalker playback paths.
                const downgraded = downgradeHttpsToHttpForKnownPaths(sourceUrl);
                if (downgraded !== sourceUrl) {
                    try {
                        sourceUrl = downgraded;
                        video.src = sourceUrl;
                        const started = await withPlaybackStartupTimeout(
                            withPlaybackMediaError(video, () => playWithGestureFallback(() => video.play()), 'HTTP fallback'),
                            'HTTP fallback'
                        );
                        throwIfPlaybackSuperseded(requestId);
                        playbackMode.value = resolvePlaybackModeLabel(sourceUrl, 'native', channel.detectedMediaStrategy || channel.mediaInfo?.strategy || channel.manifestType);
                        if (!started) return;
                        return;
                    } catch (retryErr) {
                        if (retryErr?.name === 'AbortError') throw retryErr;
                        console.warn('HTTP fallback failed.', retryErr);
                    }
                }

                playbackError.value = `Playback failed: ${e?.message || 'No supported source found'}`;
                console.warn('Native playback failed.', e);
                    if (isCurrentPlaybackRequest(requestId)) clearVideoElement(video);
                throw e;
            }
        };

        const normalizeWebPlaybackUrl = (rawUrl) => playbackUtils.normalizeWebPlaybackUrl(rawUrl);
        const downgradeHttpsToHttpForKnownPaths = (url) => playbackUtils.downgradeHttpsToHttpForKnownPaths(url);

        const loadVideoJs = async (channel, requestId = playbackRequestState.currentId()) => {
            await window.UIPTVModernPlayer.ready();
            await nextTick();
            throwIfPlaybackSuperseded(requestId);
            if (videoJsPlayer.value) {
                videoJsPlayer.value.dispose();
                videoJsPlayer.value = null;
            }
            const container = document.getElementById('player');
            if (!container) throw new Error('Video player container is unavailable');
            const sourceUrl = normalizeWebPlaybackUrl(channel.url);
            const manifestType = String(channel.manifestType || '').toLowerCase();
            const isHls = playbackUtils.isHlsLikeUrl(sourceUrl, manifestType);
            const resolvedDash = playbackUtils.isDashLikeUrl(sourceUrl, manifestType);
            const video = window.UIPTVModernPlayer.mount(container, resolvedDash ? 'dash-video' : isHls ? 'hlsjs-video' : 'video');
            videoPlayer.value = video;
            bindPlaybackEvents(video);
            const player = window.UIPTVModernPlayer.connect(video, refreshVideoJsTracks);
            videoJsPlayer.value = player;
            player.maxPreferencePending = isMaxQualityEnabled();
            let videoJsStartupSucceeded = false;
            let proxyFallbackAttempted = false;
            video.addEventListener('error', () => {
                // A disposed adapter must never clear a newer channel's media.
                if (videoJsPlayer.value !== player || !isCurrentPlaybackRequest(requestId)) return;
                const mediaError = video.error;
                playbackError.value = `Playback error: ${mediaError?.message || 'Video.js error'}`;
                const override = String(strategyOverride.value || 'auto').toLowerCase();
                const retryableMediaError = Number(mediaError?.code) === 2 || Number(mediaError?.code) === 4;
                if (!videoJsStartupSucceeded || !isHls || !retryableMediaError || proxyFallbackAttempted
                    || !['auto', 'hls'].includes(override)) return;
                const proxyUrl = buildProxyStreamFallbackUrl(sourceUrl);
                if (!proxyUrl || proxyUrl === sourceUrl) return;

                proxyFallbackAttempted = true;
                videoJsStartupSucceeded = false;
                playbackError.value = '';
                videoJsPlayer.value = null;
                player.dispose();
                void (async () => {
                    try {
                        await loadVideoJs({...channel, url: proxyUrl}, requestId);
                    } catch (proxyError) {
                        if (!isCurrentPlaybackRequest(requestId)) return;
                        console.warn('Proxied HLS retry failed, trying Shaka fallback', proxyError);
                        try {
                            await loadShaka({...channel, url: proxyUrl}, requestId);
                        } catch (fallbackError) {
                            if (isCurrentPlaybackRequest(requestId)) {
                                playbackError.value = `Playback failed: ${fallbackError?.message || 'Unable to load stream'}`;
                            }
                        }
                    }
                })();
            });
            if (isHls || resolvedDash) {
                video.source = {src: sourceUrl, type: resolvedDash ? 'application/dash+xml' : 'application/vnd.apple.mpegurl'};
            } else {
                video.src = sourceUrl;
            }
            try {
                await withPlaybackStartupTimeout(
                    withPlaybackMediaError(video, () => playWithGestureFallback(() => video.play()), 'Video.js'),
                    'Video.js'
                );
                throwIfPlaybackSuperseded(requestId);
                videoJsStartupSucceeded = true;
                playbackMode.value = resolvePlaybackModeLabel(sourceUrl, 'videojs', channel.detectedMediaStrategy || channel.mediaInfo?.strategy || manifestType);
                refreshVideoJsTracks(player);
            } catch (error) {
                if (videoJsPlayer.value === player) {
                    videoJsPlayer.value = null;
                    player.dispose();
                    ensureVideoElement();
                }
                throw error;
            }
        };

        const refreshVideoJsTracks = (player) => {
            if (!player || videoJsPlayer.value !== player) return;
            const store = player.store;
            if (player.maxPreferencePending && store.videoRenditionList?.length) {
                player.maxPreferencePending = false;
                const best = [...store.videoRenditionList].sort((a, b) => (b.height || 0) - (a.height || 0) || (b.bitrate || 0) - (a.bitrate || 0))[0];
                store.selectVideoRendition(best.id);
            }
            const nextVideoTracks = (store.videoRenditionList || []).map(track => ({
                id: track.id, width: track.width || 0, height: track.height || 0,
                bandwidth: track.bitrate || 0,
                label: track.height ? `${track.height}p` : `${Math.round((track.bitrate || 0) / 1000)} kbps`,
                active: store.activeVideoRendition?.id === track.id
            }));
            const nextAudioTracks = (store.audioTrackList || []).map(track => ({
                id: track.id, language: track.language || '', label: track.label || track.language || '',
                active: !!track.enabled
            }));
            const nextTextTracks = (store.textTrackList || []).filter(track => ['captions', 'subtitles'].includes(track.kind)).map(track => ({
                id: track.id, label: track.label || track.language || '', active: track.mode === 'showing'
            }));
            // The v10 store also publishes time/buffer updates. Only replace menus
            // when tracks change, so a playing stream cannot steal menu focus.
            for (const [target, tracks] of [[videoTracks, nextVideoTracks], [audioTracks, nextAudioTracks], [textTracks, nextTextTracks]]) {
                if (JSON.stringify(target.value) !== JSON.stringify(tracks)) target.value = tracks;
            }
            selectedTextTrackId.value = String(nextTextTracks.find(track => track.active)?.id || 'off');
        };

        const loadShaka = async (channel, requestId = playbackRequestState.currentId()) => {
            throwIfPlaybackSuperseded(requestId);
            await nextTick();
            throwIfPlaybackSuperseded(requestId);
            const video = ensureVideoElement();
            if (!video) return;
            window.UIPTVModernPlayer.syncControls(video);

            if (playerInstance.value) {
                try {
                    await playerInstance.value.destroy();
                } catch (e) {
                    console.warn('Error destroying previous Shaka player', e);
                }
                playerInstance.value = null;
            }

            bindPlaybackEvents(video);
            shaka.polyfill.installAll();

            if (!shaka.Player.isBrowserSupported()) {
                console.error('Shaka Player is not supported by this browser.');
                return;
            }

            const player = new shaka.Player();
            playerInstance.value = player;

            player.addEventListener('error', (event) => {
                console.error('Shaka Player Error:', event.detail);
                // If this player was already destroyed by stopPlayback (e.g. user switched channels),
                // do NOT reset the video element — it may now belong to a newer stream.
                if (playerInstance.value !== player || !isCurrentPlaybackRequest(requestId)) {
                    return;
                }
                playbackError.value = `Playback error: ${event?.detail?.message || 'Shaka error'}`;
                playerInstance.value = null;
                const video = ensureVideoElement();
                if (video) {
                    resetVideoSource(video);
                }
                try {
                    player.destroy();
                } catch (destroyErr) {
                    console.warn('Error destroying Shaka player after error', destroyErr);
                }
            });

            if (channel.drm) {
                const drmConfig = {};
                if (channel.drm.licenseUrl) {
                    drmConfig.servers = {[channel.drm.type]: channel.drm.licenseUrl};
                }
                if (channel.drm.clearKeys) {
                    drmConfig.clearKeys = channel.drm.clearKeys;
                }
                player.configure({drm: drmConfig});
            }

            try {
                await player.attach(video);
                await withPlaybackStartupTimeout(player.load(channel.url), 'Shaka');
                await withPlaybackStartupTimeout(playWithGestureFallback(() => video.play()), 'Shaka');
                throwIfPlaybackSuperseded(requestId);
                playbackMode.value = resolvePlaybackModeLabel(channel.url, 'shaka', channel.detectedMediaStrategy || channel.mediaInfo?.strategy || channel.manifestType);
                refreshShakaTracks(player);
                player.addEventListener('trackschanged', () => refreshShakaTracks(player));
                player.addEventListener('variantchanged', () => refreshShakaTracks(player));
                player.addEventListener('adaptation', () => refreshShakaTracks(player));
            } catch (e) {
                console.error('Shaka: Error loading video:', e);
                if (!isCurrentPlaybackRequest(requestId)) {
                    throwIfPlaybackSuperseded(requestId);
                }
                playbackError.value = `Playback failed: ${e?.message || 'Unable to load stream'}`;
                if (playerInstance.value === player) {
                    try {
                        await player.destroy();
                    } catch (destroyErr) {
                        console.warn('Error destroying Shaka player after failure', destroyErr);
                    }
                    playerInstance.value = null;
                }
                if (isCurrentPlaybackRequest(requestId)) clearVideoElement(video);
                throw e;
            }
        };

        const loadHlsPlayback = async (channel, requestId) => {
            try {
                await loadVideoJs(channel, requestId);
                return;
            } catch (videoJsError) {
                throwIfPlaybackSuperseded(requestId);
                const override = String(strategyOverride.value || 'auto').toLowerCase();
                const sourceUrl = normalizeWebPlaybackUrl(channel.url);
                const proxyUrl = buildProxyStreamFallbackUrl(sourceUrl);
                if (['auto', 'hls'].includes(override) && proxyUrl && proxyUrl !== sourceUrl) {
                    try {
                        console.warn('Direct HLS playback failed, retrying through the local proxy', videoJsError);
                        await loadVideoJs({...channel, url: proxyUrl}, requestId);
                        return;
                    } catch (proxyError) {
                        throwIfPlaybackSuperseded(requestId);
                        console.warn('Proxied HLS playback failed, trying Shaka fallback', proxyError);
                    }
                } else {
                    console.warn('Video.js HLS playback failed, trying Shaka fallback', videoJsError);
                }
                await loadShaka({...channel, url: proxyUrl && proxyUrl !== sourceUrl ? proxyUrl : sourceUrl}, requestId);
            }
        };

        const selectHighestVariantTrack = (player) => {
            if (!player || typeof player.getVariantTracks !== 'function') return null;
            const variants = player.getVariantTracks() || [];
            const candidates = variants.filter(track => track && !track.audioOnly);
            if (candidates.length === 0) return null;
            candidates.sort((a, b) => (Number(b.height || 0) - Number(a.height || 0))
                || (Number(b.bandwidth || 0) - Number(a.bandwidth || 0)));
            const top = candidates[0];
            if (top && typeof player.selectVariantTrack === 'function') {
                player.selectVariantTrack(top, true);
            }
            return top;
        };

        const applyMaxQualityPreference = (player) => {
            if (!player || !isMaxQualityEnabled()) return false;
            if (typeof player.configure === 'function') {
                player.configure('abr.enabled', false);
            }
            return !!selectHighestVariantTrack(player);
        };

        const refreshShakaTracks = (player) => {
            if (!player) return;
            if (isMaxQualityEnabled()) {
                applyMaxQualityPreference(player);
            }
            const allVariants = typeof player.getVariantTracks === 'function' ? (player.getVariantTracks() || []) : [];
            videoTracks.value = allVariants
                .filter(track => track && !track.audioOnly)
                .filter((track, idx, arr) => arr.findIndex(other =>
                    Number(other.height || 0) === Number(track.height || 0)
                    && Number(other.bandwidth || 0) === Number(track.bandwidth || 0)
                ) === idx)
                .sort((a, b) => Number(a.height || 0) - Number(b.height || 0));

            const selectedVariant = allVariants.find(track => track && track.active) || null;
            const selectedAudioKey = selectedVariant
                ? `${String(selectedVariant.language || '')}|${String(selectedVariant.roles?.[0] || '')}|${String(selectedVariant.label || '')}`
                : '';
            const audioByKey = new Map();
            for (const track of allVariants) {
                if (!track || track.audioOnly) continue;
                const key = `${String(track.language || '')}|${String(track.roles?.[0] || '')}|${String(track.label || '')}`;
                if (!audioByKey.has(key)) {
                    audioByKey.set(key, {
                        id: key,
                        language: track.language || '',
                        role: track.roles?.[0] || '',
                        label: track.label || '',
                        active: key === selectedAudioKey
                    });
                } else if (key === selectedAudioKey) {
                    audioByKey.get(key).active = true;
                }
            }
            audioTracks.value = Array.from(audioByKey.values());

            const texts = typeof player.getTextTracks === 'function' ? (player.getTextTracks() || []) : [];
            textTracks.value = texts;
            const selectedText = texts.find(track => track && track.active);
            selectedTextTrackId.value = selectedText ? String(selectedText.id) : 'off';
        };

        const refreshHlsTracks = (hls) => {
            try {
                if (!hls || !Array.isArray(hls.levels)) {
                    videoTracks.value = [];
                } else {
                    // levels have attributes: {url, attrs: {BANDWIDTH}, bitrate, width, height}
                    const leveled = hls.levels.map((lvl, idx) => ({
                        id: `hls-${idx}`,
                        index: idx,
                        bandwidth: Number(lvl.bitrate || (lvl.attrs && Number(lvl.attrs.BANDWIDTH)) || 0),
                        width: Number(lvl.width || 0),
                        height: Number(lvl.height || 0),
                        label: lvl.height ? `${lvl.height}p (${Math.round((Number(lvl.bitrate||0)/1000)||0)} kbps)` : `${Math.round((Number(lvl.bitrate||0)/1000)||0)} kbps`,
                        active: idx === (typeof hls.currentLevel === 'number' ? hls.currentLevel : -1)
                    }));
                    // dedupe by resolution+bandwidth
                    const seen = new Map();
                    const filtered = [];
                    for (const t of leveled) {
                        const key = `${t.height}|${t.bandwidth}`;
                        if (!seen.has(key)) { seen.set(key, true); filtered.push(t); }
                    }
                    filtered.sort((a,b) => (Number(a.height||0) - Number(b.height||0)) || (Number(a.bandwidth||0)-Number(b.bandwidth||0)));
                    videoTracks.value = filtered;
                }

                // audio tracks
                const hlsAudio = Array.isArray(hls.audioTracks) ? hls.audioTracks : [];
                const audioByKey = new Map();
                let selectedAudioKey = '';
                if (typeof hls.audioTrack === 'number') {
                    const sel = hls.audioTracks[hls.audioTrack];
                    if (sel) selectedAudioKey = `${String(sel.lang||'')}|${String(sel.name||'')}`;
                }
                for (let i=0;i<hlsAudio.length;i++) {
                    const at = hlsAudio[i];
                    const key = `${String(at.lang||'')}|${String(at.name||'')}`;
                    if (!audioByKey.has(key)) {
                        audioByKey.set(key, {id: key, language: at.lang||'', label: at.name||'', active: key===selectedAudioKey});
                    } else if (key===selectedAudioKey) {
                        audioByKey.get(key).active = true;
                    }
                }
                audioTracks.value = Array.from(audioByKey.values());

                // text tracks rely on native video.textTracks
                const texts = Array.from((videoPlayer.value && videoPlayer.value.textTracks) || []).map(t => ({id: t.id || t.label || t.language || '', label: t.label || t.language || '', active: t.mode === 'showing'}));
                textTracks.value = texts;
                const selectedText = texts.find(t => t && t.active);
                selectedTextTrackId.value = selectedText ? String(selectedText.id) : 'off';
            } catch (e) {
                console.warn('Failed to refresh HLS tracks', e);
            }
        };

        const switchVideoTrack = (trackId) => {
            // Video.js 10 player store
            if (videoJsPlayer.value) {
                setMaxQualityEnabled(false);
                videoJsPlayer.value.store.selectVideoRendition(String(trackId));
                refreshVideoJsTracks(videoJsPlayer.value);
                return;
            }
            // Attempt SHAKA first
            if (playerInstance.value) {
                const track = playerInstance.value.getVariantTracks().find(t => t.id === trackId);
                if (track) {
                    setMaxQualityEnabled(false);
                    playerInstance.value.selectVariantTrack(track, true);
                    if (typeof playerInstance.value.configure === 'function') {
                        playerInstance.value.configure('abr.enabled', false);
                    }
                    refreshShakaTracks(playerInstance.value);
                    return;
                }
            }
            // Attempt HLS
            if (hlsPlayer.value) {
                const match = (videoTracks.value || []).find(t => String(t.id) === String(trackId));
                if (match && typeof hlsPlayer.value.currentLevel !== 'undefined') {
                    try {
                        setMaxQualityEnabled(false);
                        // match.index if present
                        const lvlIndex = (typeof match.index === 'number') ? match.index : (match.index || 0);
                        hlsPlayer.value.currentLevel = Number(lvlIndex);
                        refreshHlsTracks(hlsPlayer.value);
                    } catch (e) {
                        console.warn('Failed to switch hls level', e);
                    }
                }
            }
        };

        const switchVideoAuto = () => {
            if (videoJsPlayer.value) {
                setMaxQualityEnabled(false);
                videoJsPlayer.value.store.selectVideoRendition('auto');
                refreshVideoJsTracks(videoJsPlayer.value);
                return;
            }
            if (playerInstance.value) {
                setMaxQualityEnabled(false);
                if (typeof playerInstance.value.configure === 'function') {
                    playerInstance.value.configure('abr.enabled', true);
                }
                refreshShakaTracks(playerInstance.value);
                return;
            }
            if (hlsPlayer.value) {
                setMaxQualityEnabled(false);
                try {
                    // -1 is auto in hls.js
                    hlsPlayer.value.currentLevel = -1;
                    refreshHlsTracks(hlsPlayer.value);
                } catch (e) { console.warn('Failed to set hls auto level', e); }
            }
        };

        const switchVideoMax = () => {
            if (videoJsPlayer.value) {
                setMaxQualityEnabled(true);
                const tracks = [...(videoJsPlayer.value.store.videoRenditionList || [])];
                const best = tracks.sort((a, b) => (b.height || 0) - (a.height || 0) || (b.bitrate || 0) - (a.bitrate || 0))[0];
                if (best) videoJsPlayer.value.store.selectVideoRendition(best.id);
                refreshVideoJsTracks(videoJsPlayer.value);
                return;
            }
            if (playerInstance.value) {
                setMaxQualityEnabled(true);
                applyMaxQualityPreference(playerInstance.value);
                refreshShakaTracks(playerInstance.value);
                return;
            }
            if (hlsPlayer.value) {
                setMaxQualityEnabled(true);
                try {
                    // choose highest level index
                    const levels = hlsPlayer.value.levels || [];
                    if (levels.length > 0) {
                        let best = 0;
                        for (let i=0;i<levels.length;i++) {
                            const h = levels[i];
                            if ((Number(h.height||0) > Number(levels[best].height||0)) || ((Number(h.height||0)===Number(levels[best].height||0)) && Number(h.bitrate||0) > Number(levels[best].bitrate||0))) {
                                best = i;
                            }
                        }
                        hlsPlayer.value.currentLevel = best;
                        refreshHlsTracks(hlsPlayer.value);
                    }
                } catch (e) { console.warn('Failed to set hls max level', e); }
            }
        };

        const switchAudioTrack = (trackId) => {
            // Video.js 10 player store
            if (videoJsPlayer.value) {
                videoJsPlayer.value.store.selectAudioTrack(String(trackId));
                refreshVideoJsTracks(videoJsPlayer.value);
                return;
            }
            // Shaka path
            if (playerInstance.value) {
                const [language, role, label] = String(trackId || '').split('|');
                const target = (audioTracks.value || []).find(track =>
                    String(track.id) === String(trackId)
                    || (
                        String(track.language || '') === String(language || '')
                        && String(track.role || '') === String(role || '')
                        && String(track.label || '') === String(label || '')
                    )
                );
                if (target && typeof playerInstance.value.selectAudioLanguage === 'function' && normalizeLanguageCode(target.language)) {
                    playerInstance.value.selectAudioLanguage(target.language || '', target.role || '');
                    refreshShakaTracks(playerInstance.value);
                    return;
                }
                const fallback = (playerInstance.value.getVariantTracks ? playerInstance.value.getVariantTracks() : [])
                    .find(track =>
                        String(track.language || '') === String(language || '')
                        && String(track.roles?.[0] || '') === String(role || '')
                    );
                if (fallback) {
                    playerInstance.value.selectVariantTrack(fallback, true);
                    refreshShakaTracks(playerInstance.value);
                    return;
                }
                return;
            }

            // HLS/native path
            if (hlsPlayer.value && Array.isArray(hlsPlayer.value.audioTracks)) {
                const [language, , label] = String(trackId || '').split('|');
                const audioList = hlsPlayer.value.audioTracks || [];
                let targetIndex = -1;
                for (let i = 0; i < audioList.length; i++) {
                    const at = audioList[i];
                    const key = `${String(at.lang||'')}|${String(at.name||'')}`;
                    if (String(key) === String(trackId) || String(at.lang||'') === String(language||'') || String(at.name||'') === String(label||'')) {
                        targetIndex = i; break;
                    }
                }
                if (targetIndex >= 0) {
                    try { hlsPlayer.value.audioTrack = Number(targetIndex); } catch (e) { console.warn('Failed to switch hls audio track', e); }
                    refreshHlsTracks(hlsPlayer.value);
                }
            }
        };

        const switchTextTrack = async (trackId) => {
            // Video.js 10 player store
            if (videoJsPlayer.value) {
                videoJsPlayer.value.store.selectSubtitlesTrack(trackId === 'off' ? null : String(trackId));
                refreshVideoJsTracks(videoJsPlayer.value);
                return;
            }
            // Shaka path
            if (playerInstance.value) {
                if (trackId === 'off') {
                    selectedTextTrackId.value = 'off';
                    if (typeof playerInstance.value.setTextTrackVisibility === 'function') {
                        await playerInstance.value.setTextTrackVisibility(false);
                    } else if (typeof playerInstance.value.selectTextLanguage === 'function') {
                        playerInstance.value.selectTextLanguage('');
                    }
                    refreshShakaTracks(playerInstance.value);
                    return;
                }
                const track = (playerInstance.value.getTextTracks ? playerInstance.value.getTextTracks() : [])
                    .find(t => String(t.id) === String(trackId));
                if (!track) return;
                if (typeof playerInstance.value.selectTextTrack === 'function') {
                    playerInstance.value.selectTextTrack(track);
                }
                if (typeof playerInstance.value.setTextTrackVisibility === 'function') {
                    await playerInstance.value.setTextTrackVisibility(true);
                }
                selectedTextTrackId.value = String(track.id);
                refreshShakaTracks(playerInstance.value);
                return;
            }

            // HLS / native path using video.textTracks
            const video = ensureVideoElement();
            if (!video) return;
            const texts = Array.from(video.textTracks || []);
            if (trackId === 'off') {
                for (const t of texts) {
                    try { t.mode = 'disabled'; } catch (e) {}
                }
                selectedTextTrackId.value = 'off';
                refreshHlsTracks(hlsPlayer.value);
                return;
            }
            // trackId might be id or label
            for (const t of texts) {
                const id = String(t.id || t.label || t.language || '');
                if (String(id) === String(trackId) || String(t.label || '') === String(trackId)) {
                    try { t.mode = 'showing'; } catch (e) { console.warn('Failed to show text track', e); }
                    selectedTextTrackId.value = id;
                } else {
                    try { t.mode = 'disabled'; } catch (e) {}
                }
            }
            refreshHlsTracks(hlsPlayer.value);
        };

        const toggleSeriesWatchingNow = async () => {
            const current = currentChannel.value;
            if (!current) return;
            const seriesId = resolveCurrentSeriesId(current);
            const episodeId = String(current.channelId || current.id || '').trim();
            const accountId = String(current.accountId || '').trim();
            if (!seriesId || !episodeId || !accountId) return;
            const payload = {
                accountId,
                categoryId: String(current.categoryId || currentContext.value.categoryId || ''),
                seriesId,
                episodeId,
                episodeName: current.name || current.channelName || '',
                season: current.season || '',
                episodeNum: current.episodeNum || ''
            };
            const shouldRemove = isCurrentSeriesInWatchingNow.value;
            try {
                await fetch(`${window.location.origin}/watchingNowSeriesAction`, {
                    method: shouldRemove ? 'DELETE' : 'POST',
                    headers: {'Content-Type': 'application/json'},
                    body: JSON.stringify(payload)
                });
                await loadWatchingNow({force: true, background: true});
            } catch (e) {
                console.error('Failed to update watching now series', e);
            }
        };

        const upsertSeriesWatchingNow = async () => {
            const current = currentChannel.value;
            if (!current) return;
            const seriesId = resolveCurrentSeriesId(current);
            const episodeId = String(current.channelId || current.id || '').trim();
            const accountId = String(current.accountId || '').trim();
            if (!seriesId || !episodeId || !accountId) return;
            const payload = {
                accountId,
                categoryId: String(current.categoryId || currentContext.value.categoryId || ''),
                seriesId,
                episodeId,
                episodeName: current.name || current.channelName || '',
                season: current.season || '',
                episodeNum: current.episodeNum || ''
            };
            try {
                await fetch(`${window.location.origin}/watchingNowSeriesAction`, {
                    method: 'POST',
                    headers: {'Content-Type': 'application/json'},
                    body: JSON.stringify(payload)
                });
                await loadWatchingNow({force: true, background: true});
            } catch (e) {
                console.error('Failed to update watching now series', e);
            }
        };

        const toggleVodWatchingNow = async () => {
            const current = currentChannel.value;
            if (!current) return;
            const vodId = resolveCurrentVodId(current);
            const accountId = String(current.accountId || '').trim();
            if (!vodId || !accountId) return;
            const payload = {
                accountId,
                categoryId: String(current.categoryId || currentContext.value.categoryId || ''),
                vodId,
                vodName: current.name || current.channelName || '',
                vodCmd: current.cmd || '',
                vodLogo: resolveLogoUrl(current.logo || '')
            };
            const shouldRemove = isCurrentVodInWatchingNow.value;
            try {
                await fetch(`${window.location.origin}/watchingNowVodAction`, {
                    method: shouldRemove ? 'DELETE' : 'POST',
                    headers: {'Content-Type': 'application/json'},
                    body: JSON.stringify(payload)
                });
                await loadWatchingNowVod({force: true, background: true});
            } catch (e) {
                console.error('Failed to update watching now vod', e);
            }
        };

        const ensureSeriesWatchingNow = async () => {
            const current = currentChannel.value;
            if (!current || normalizePlaybackMode(current.mode) !== 'series') return;
            await upsertSeriesWatchingNow();
        };

        const closeFavoriteCategoryPicker = (restorePreviousState = true) => {
            const channel = favoritePickerChannel.value;
            favoriteCategoryPickerOpen.value = false;
            favoriteCategoryPickerLoading.value = false;
            favoritePickerChannel.value = null;
            if (restorePreviousState && channel) {
                setPlayerFavoriteOverride(channel, !!findBookmarkForChannel(channel));
                clearPlayerFavoriteOverride(channel);
            }
        };

        const favoriteCategoryOptions = computed(() => (bookmarkCategories.value || [])
            .filter(category => String(category?.id || '').trim() && String(category?.name || '').trim()));

        const savePlayerFavorite = async category => {
            const channel = favoritePickerChannel.value;
            if (!channel || !category?.id) return;
            favoriteCategoryPickerOpen.value = false;
            favoriteCategoryPickerLoading.value = false;
            favoritePickerChannel.value = null;
            playerFavoritePending.value = true;
            try {
                const response = await fetch(`${window.location.origin}/bookmarks`, {
                    method: 'POST',
                    headers: {'Content-Type': 'application/json'},
                    body: JSON.stringify({
                        accountId: channel.accountId || '',
                        categoryId: channel.categoryId || currentContext.value.categoryId || '',
                        bookmarkCategoryId: category.id,
                        mode: channel.mode || 'itv',
                        channelId: channel.channelId || channel.id || '',
                        name: channel.name || channel.channelName || '',
                        logo: resolveLogoUrl(channel.logo || ''),
                        cmd: channel.cmd || '',
                        drmType: channel.drmType || '',
                        drmLicenseUrl: channel.drmLicenseUrl || '',
                        clearKeysJson: channel.clearKeysJson || '',
                        inputstreamaddon: channel.inputstreamaddon || '',
                        manifestType: channel.manifestType || ''
                    })
                });
                if (!response.ok) throw new Error(`Favorite save failed (${response.status})`);
                const result = await response.json();
                if (result.action === 'saved' && result.bookmarkId) {
                    const channelId = String(channel.channelId || channel.id || '');
                    const channelName = channel.name || channel.channelName || '';
                    const accountName = channel.accountName || resolveAccountName(channel.accountId);
                    bookmarks.value = [{
                        dbId: result.bookmarkId,
                        accountId: String(channel.accountId || ''),
                        accountName,
                        channelId,
                        channelName,
                        categoryId: String(category.id),
                        categoryTitle: String(category.name || ''),
                        logo: resolveLogoUrl(channel.logo || ''),
                        cmd: channel.cmd || ''
                    }, ...bookmarks.value];
                } else {
                    await loadBookmarks();
                }
                if (findBookmarkForChannel(channel)) clearPlayerFavoriteOverride(channel);
            } catch (e) {
                console.error('Failed to save favourite', e);
                setPlayerFavoriteOverride(channel, false);
                showFavoriteActionNotice('Unable to update favourite. Please try again.');
            } finally {
                playerFavoritePending.value = false;
            }
        };

        const chooseFavoriteCategory = async category => savePlayerFavorite(category);

        const toggleFavorite = async () => {
            const channel = currentChannel.value;
            if (!channel) return;
            const mode = normalizePlaybackMode(channel?.mode || contentMode.value);
            if (mode === 'series') {
                await toggleSeriesWatchingNow();
                return;
            }
            if (mode === 'vod') {
                await toggleVodWatchingNow();
                return;
            }
            const existing = findBookmarkForChannel(channel);
            if (!existing?.dbId) {
                if (favoriteCategoryPickerOpen.value || playerFavoritePending.value) return;
                setPlayerFavoriteOverride(channel, true);
                favoritePickerChannel.value = channel;
                favoriteCategoryPickerOpen.value = true;
                if (favoriteCategoryOptions.value.length === 0) {
                    favoriteCategoryPickerLoading.value = true;
                    playerFavoritePending.value = true;
                    try {
                        const loaded = await loadBookmarkCategories();
                        if (!loaded) {
                            closeFavoriteCategoryPicker();
                            showFavoriteActionNotice('Unable to load favourite categories. Please try again.');
                        }
                    } finally {
                        favoriteCategoryPickerLoading.value = false;
                        playerFavoritePending.value = false;
                    }
                }
                return;
            }

            setPlayerFavoriteOverride(channel, false);
            playerFavoritePending.value = true;
            try {
                const response = await fetch(`${window.location.origin}/bookmarks?bookmarkId=${encodeURIComponent(existing.dbId)}`, {
                    method: 'DELETE'
                });
                if (!response.ok) throw new Error(`Favorite removal failed (${response.status})`);
                bookmarks.value = bookmarks.value.filter(bookmark => String(bookmark.dbId) !== String(existing.dbId));
                clearPlayerFavoriteOverride(channel);
            } catch (e) {
                console.error('Failed to remove favourite', e);
                setPlayerFavoriteOverride(channel, true);
                showFavoriteActionNotice('Unable to update favourite. Please try again.');
            } finally {
                playerFavoritePending.value = false;
            }
        };

        const reloadPlayback = async () => {
            if (!currentChannel.value?.playRequestUrl) return;
            await startPlayback(currentChannel.value.playRequestUrl, currentChannel.value);
        };

        const toggleRepeat = () => {
            repeatEnabled.value = !repeatEnabled.value;
        };

        const togglePictureInPicture = async () => {
            const video = ensureVideoElement();
            if (!video || !document.pictureInPictureEnabled) return;
            try {
                const store = video.closest('video-player')?.store;
                if (store) {
                    if (store.isPictureInPicture) await store.exitPictureInPicture();
                    else await store.requestPictureInPicture();
                } else if (document.pictureInPictureElement === video) {
                    await document.exitPictureInPicture();
                } else {
                    await video.requestPictureInPicture();
                }
            } catch (e) {
                console.warn('Picture in Picture unavailable', e);
            }
        };

        const toggleMute = () => {
            const nextMuted = !isMuted.value;
            isMuted.value = nextMuted;
            const video = ensureVideoElement();
            if (!video) return;
            if (!nextMuted && video.volume === 0) {
                video.volume = 1;
            }
            video.muted = nextMuted;
        };

        const setPlaybackVolume = (val) => {
            const video = ensureVideoElement();
            const vol = parseFloat(val);
            if (!Number.isFinite(vol)) return;
            if (video) {
                video.volume = Math.max(0, Math.min(1, vol));
                video.muted = (vol === 0);
            }
            isMuted.value = (vol === 0);
        };

        const requestFullscreenPlayer = async () => {
            const video = ensureVideoElement();
            if (!video || !document.fullscreenEnabled) return;
            try {
                if (document.fullscreenElement) {
                    await document.exitFullscreen();
                } else {
                    const store = video.closest('video-player')?.store;
                    if (store) await store.requestFullscreen();
                    else await video.requestFullscreen();
                }
            } catch (e) {
                console.warn('Fullscreen request failed', e);
            }
        };

        const ensurePlaybackNotPaused = async () => {
            if (!isPlaying.value) return;
            const video = ensureVideoElement();
            if (!video) return;
            if (video.paused && !video.ended) {
                try {
                    await video.play();
                } catch (_) {
                    // Ignore autoplay/focus related resume issues.
                }
            }
        };

        const onPlayerControlClick = async (event, action, ...args) => {
            await window.UIPTVControls.onControlClick(event, action, ensurePlaybackNotPaused, ...args);
        };

        const toggleAspectMode = () => {
            const modes = ['contain', 'cover', 'fill'];
            const nextIdx = (modes.indexOf(playerAspectMode.value) + 1) % modes.length;
            playerAspectMode.value = modes[nextIdx];
            const playerEl = document.getElementById('player');
            if (playerEl) {
                playerEl.dataset.aspect = playerAspectMode.value;
            }
        };

        const mountSharedHeader = () => {
            const root = document.querySelector('[data-uiptv-shared-player]');
            if (!root || !window.UIPTVSharedPlayer) return;
            sharedHeader = window.UIPTVSharedPlayer.mount(root, {variant: root.dataset.variant || 'compact'});
            if (!sharedHeader) return;
            sharedHeader.bindActions({
                'previous-video': () => navigatePlayback(-1),
                'next-video': () => navigatePlayback(1),
                favorite: (event) => onPlayerControlClick(event, toggleFavorite),
                reload: (event) => onPlayerControlClick(event, reloadPlayback),
                repeat: (event) => onPlayerControlClick(event, toggleRepeat),
                pip: (event) => onPlayerControlClick(event, togglePictureInPicture),
                aspect: (event) => onPlayerControlClick(event, toggleAspectMode),
                mute: (event) => onPlayerControlClick(event, toggleMute),
                fullscreen: (event) => onPlayerControlClick(event, requestFullscreenPlayer),
                'hide-panel': hidePlayerPanel,
                'toggle-layout': () => {
                    if (!playerExpanded.value) {
                        toggleWideView();
                    }
                },
                stop: (event) => onPlayerControlClick(event, stopPlaybackAndHide),
                'quality-menu': () => {},
                'audio-menu': () => {},
                'subtitle-menu': () => {}
            }, {hideMissing: false});
            syncSharedHeader();
            syncSharedMenus();
        };

        const syncSharedHeader = () => {
            if (!sharedHeader) return;
            const headerVisible = controlsVisible.value;
            const baseTitle = headerVisible ? (currentChannelName.value || currentChannelDebugTitle.value || '') : '';
            const modeLabel = currentChannelName.value && headerVisible ? playbackMode.value : '';
            sharedHeader.setState({
                repeatEnabled: repeatEnabled.value,
                isMuted: isMuted.value,
                isFullscreen: isFullscreen.value,
                isFavorite: isCurrentFavorite.value,
                isFavoritePending: playerFavoritePending.value || favoriteCategoryPickerOpen.value,
                isPlaying: headerVisible,
                isPanelExpanded: playerExpanded.value ? false : wideViewLayoutActive.value
            });
            const navigation = playbackNavigation.value;
            const navigationAvailable = !!navigation && navigation.items.length > 1 && headerVisible;
            sharedHeader.setNavigationAvailability({
                available: navigationAvailable,
                canPrevious: navigationAvailable && navigation.currentIndex > 0,
                canNext: navigationAvailable && navigation.currentIndex < navigation.items.length - 1
            });
            sharedHeader.setTitle({
                title: baseTitle,
                mode: modeLabel,
                loading: playbackMode.value === 'loading' || playbackLoading.value,
                subtitle: ''
            });
        };

        const syncSharedMenus = () => {
            if (!sharedHeader) return;
            const maxEnabled = isMaxQualityEnabled();
            const abrEnabled = (() => {
                try {
                    if (playerInstance.value && typeof playerInstance.value.getConfiguration === 'function') {
                        return !!playerInstance.value.getConfiguration()?.abr?.enabled;
                    }
                } catch (_) {
                    // fall through
                }
                try {
                    if (videoJsPlayer.value) {
                        return !(videoJsPlayer.value.store.videoRenditionList || []).some(track => track.selected);
                    }
                } catch (_) {
                    return false;
                }
                return false;
            })();
            const qualityItems = [];
            qualityItems.push({
                label: 'Max',
                active: maxEnabled,
                onSelect: () => onPlayerControlClick(null, switchVideoMax)
            });
            qualityItems.push({
                label: 'Auto',
                active: abrEnabled && !maxEnabled,
                onSelect: () => onPlayerControlClick(null, switchVideoAuto)
            });
            (videoTracks.value || []).forEach((track) => {
                qualityItems.push({
                    label: formatVideoTrackLabel(track),
                    active: !!track.active && !abrEnabled && !maxEnabled,
                    onSelect: () => onPlayerControlClick(null, switchVideoTrack, track.id)
                });
            });

            const audioItems = [];
            if (!audioTracks.value || audioTracks.value.length === 0) {
                audioItems.push({label: 'No audio tracks', disabled: true, muted: true});
            } else {
                audioTracks.value.forEach((track, index) => {
                    audioItems.push({
                        label: formatAudioTrackLabel(track, index),
                        active: !!track.active,
                        onSelect: () => onPlayerControlClick(null, switchAudioTrack, track.id)
                    });
                });
            }

            const subtitleItems = [];
            subtitleItems.push({
                label: 'Off',
                active: String(selectedTextTrackId.value) === 'off',
                onSelect: () => onPlayerControlClick(null, switchTextTrack, 'off')
            });
            if (!textTracks.value || textTracks.value.length === 0) {
                subtitleItems.push({label: 'No subtitles', disabled: true, muted: true});
            } else {
                textTracks.value.forEach((track, index) => {
                    subtitleItems.push({
                        label: formatTextTrackLabel(track, index),
                        active: String(selectedTextTrackId.value) === String(track.id),
                        onSelect: () => onPlayerControlClick(null, switchTextTrack, track.id)
                    });
                });
            }

            sharedHeader.setMenus({
                quality: qualityItems,
                audio: audioItems,
                subtitle: subtitleItems
            });
        };

        const isImageFallbackElement = (element) => {
            return !!element && (
                element.classList.contains('icon-placeholder')
                || element.classList.contains('logo-box')
                || element.classList.contains('poster-fallback')
            );
        };

        const imageError = (e) => {
            const image = e.target;
            image.classList.add('image-load-failed');
            image.style.display = 'none';
            const fallback = image.nextElementSibling;
            if (isImageFallbackElement(fallback)) {
                fallback.classList.add('image-fallback-visible');
                fallback.style.display = '';
            }
        };

        const imageLoad = (e) => {
            const image = e.target;
            image.classList.remove('image-load-failed');
            image.style.display = '';
            const fallback = image.nextElementSibling;
            if (isImageFallbackElement(fallback)) {
                fallback.classList.remove('image-fallback-visible');
                fallback.style.display = 'none';
            }
        };

        const mediaImageError = (e) => {
            e.target.onerror = null;
            e.target.removeAttribute('src');
            e.target.style.display = 'none';
            const fallback = e.target.parentElement?.querySelector('.nf-media-fallback');
            if (fallback) {
                fallback.classList.add('show');
            }
        };

        const mediaImageLoad = (e) => {
            e.target.style.display = '';
            const fallback = e.target.parentElement?.querySelector('.nf-media-fallback');
            if (fallback) {
                fallback.classList.remove('show');
            }
        };

        const scrollToTop = () => {
            window.scrollTo({top: 0, behavior: 'smooth'});
        };

        const toggleTheme = () => {
            if (theme.value === 'system') {
                theme.value = 'dark';
            } else if (theme.value === 'dark') {
                theme.value = 'light';
            } else {
                theme.value = 'system';
            }
            localStorage.setItem('uiptv_theme', theme.value);
            applyTheme();
        };

        const applyTheme = () => {
            if (theme.value === 'system') {
                document.documentElement.removeAttribute('data-theme');
            } else {
                document.documentElement.setAttribute('data-theme', theme.value);
            }
            applyDesktopAccent(desktopThemeAccent);
        };
        const systemThemeQuery = window.matchMedia?.('(prefers-color-scheme: light)');
        const handleSystemThemeChange = () => {
            if (theme.value === 'system') applyTheme();
        };

        const clearWebCacheAndReload = async () => {
            try {
                await stopPlayback(true);
            } catch (_) {
                // Playback cleanup is best-effort before a full reload.
            }

            try {
                if ('serviceWorker' in navigator) {
                    const registrations = await navigator.serviceWorker.getRegistrations();
                    await Promise.all(registrations.map(registration => registration.unregister()));
                }
            } catch (_) {
                // Cache refresh should continue even when service worker cleanup fails.
            }

            try {
                if ('caches' in window) {
                    const keys = await caches.keys();
                    await Promise.all(keys.map(key => caches.delete(key)));
                }
            } catch (_) {
                // Browser cache APIs can be unavailable in restricted contexts.
            }

            window.location.reload();
        };

        const resetApp = () => {
            stopPlayback();
            activeTab.value = 'bookmarks';
            wideViewActive.value = false;
            playerManuallyHidden.value = false;
            viewState.value = 'accounts';
            contentMode.value = 'itv';
            categories.value = [];
            channels.value = [];
            episodes.value = [];
            stickyStates.value = createStickyStates();
            selectedAccountId.value = null;
            currentContext.value = {accountId: null, categoryId: null, accountType: null};
            clearSearch();
            selectedBookmarkCategoryId.value = RECENTLY_PLAYED_BOOKMARKS_CATEGORY_ID;
            watchingNowRows.value = [];
            selectedWatchingNowKey.value = '';
            watchingNowDrilldown.value = false;
            watchingNowLoadedAt.value = 0;
            watchingNowLoading.value = false;
            watchingNowVodRows.value = [];
            selectedWatchingNowVodKey.value = '';
            watchingNowVodLoadedAt.value = 0;
            watchingNowVodLoading.value = false;
            repeatEnabled.value = false;
            listLoading.value = false;
            bookmarksLoading.value = false;
            selectedSeriesSeason.value = '';
            seriesDetail.value = null;
            vodDetail.value = null;
            seriesDetailLoading.value = false;
            vodDetailLoading.value = false;
            draggedBookmarkId.value = '';
            dragOverBookmarkId.value = '';
            suppressNextBookmarkClick.value = false;
        };

        let desktopSettingsTimer, scheduleRefreshTimer;
        const refreshDesktopSettings = () => { if (!document.hidden) void loadConfig(); };
        onBeforeUnmount(() => {
            playerEpgController?.abort(); playerEpg.value = null; playerEpgLoading.value = false;
            document.removeEventListener('visibilitychange', refreshDesktopSettings);
            window.removeEventListener('focus', refreshDesktopSettings);
            systemThemeQuery?.removeEventListener?.('change', handleSystemThemeChange);
            window.clearInterval(desktopSettingsTimer);
        });
        onMounted(async () => {
            window.addEventListener('keydown', handleGlobalKeydown);
            window.addEventListener('resize', syncNarrowViewport, {passive: true});
            systemThemeQuery?.addEventListener?.('change', handleSystemThemeChange);
            desktopSettingsTimer = window.setInterval(async () => {
                if (!document.hidden) {
                    await loadConfig();
                }

            }, 60000);
            window.addEventListener('focus', refreshDesktopSettings);
            document.addEventListener('visibilitychange', refreshDesktopSettings);
            window.addEventListener('beforeunload', () => window.clearInterval(desktopSettingsTimer), {once: true});
            loadRecentBookmarkHistory();
            if (document.fullscreenEnabled) {
                document.addEventListener('fullscreenchange', () => {
                    isFullscreen.value = !!document.fullscreenElement;
                });
                isFullscreen.value = !!document.fullscreenElement;
            }
            mountSharedHeader();
            await loadConfig();
            void loadBookmarkCategories();
            void loadBookmarks();
            void loadAccounts({background: true});
            void loadWatchingNow({background: true});
            void loadWatchingNowVod({background: true});

            const storedTheme = localStorage.getItem('uiptv_theme');
            if (storedTheme) {
                theme.value = storedTheme;
            }
            applyTheme();

            const launchPayload = parseDrmLaunchPayload();
            if (launchPayload) {
                await launchPlaybackFromPayload(launchPayload);
            } else {
                await launchPlaybackFromQueryParams();
            }

            const stage = document.querySelector('.content-stage');
            if (stage && typeof ResizeObserver !== 'undefined') {
                const ro = new ResizeObserver(entries => {
                    for (const entry of entries) {
                        const isNarrow = entry.contentRect.width < 600;
                        contentStageNarrow.value = isNarrow;
                        if (isCompactDrilldown.value) {
                            updateWideDrilldownPanel();
                        }
                    }
                });
                ro.observe(stage);
            }
        });

        watch(currentChannelDebugTitle, () => {
            setBrowserTitle();
        }, {immediate: true});

        watch([isPlaying, controlsVisible, repeatEnabled, isMuted, isFullscreen, isCurrentFavorite, playerFavoritePending, favoriteCategoryPickerOpen, playbackMode, playbackLoading, currentChannelName, currentChannelDebugTitle, strategyOverride, playbackNavigation], () => {
            syncSharedHeader();
        }, {immediate: true});

        watch([videoTracks, audioTracks, textTracks, selectedTextTrackId], () => {
            syncSharedMenus();
        }, {deep: true});

        watch(playerExpanded, () => {
            if (playerExpanded.value && wideViewActive.value) {
                wideViewActive.value = false;
            }
            syncPlayerExpandedClass();
            nextTick(() => {
                mountSharedHeader();
                syncSharedHeader();
                syncSharedMenus();
            });
        }, {immediate: true});

        return {
            epgEnabled, epgLabels, epgLabel,
            thumbnailsEnabled, playerEpg, playerEpgLoading, playerProgrammeTime,
            activeTab,
            viewState,
            currentContext,
            searchQuery,
            searchVisible,
            bookmarks,
            bookmarkCategories,
            searchPlaceholder,
            searchFieldVisible,
            selectedAccountTypeFilter,
            filteredAccounts,
            filteredCategories,
            filteredChannels,
            isChannelBookmarked,
            filteredEpisodes,
            filteredSeriesEpisodes,
            filteredBookmarks,
            bookmarkCardTitle,
            bookmarkEmptyTitle,
            bookmarkEmptyDetail,
            bookmarkStatusText,
            watchingNowRows,
            filteredWatchingNowRows,
            filteredWatchingNowVodRows,
            selectedWatchingNowKey,
            watchingNowTab,
            selectedWatchingNowVodKey,
            watchingNowDrilldown,
            watchingNowLoading,
            watchingNowLoadingMessage,
            watchingNowVodRows,
            bookmarkCategoryTabs,
            recentBookmarkHistory,
            seriesSeasonTabs,
            selectedSeriesSeason,
            selectedBookmarkCategoryId,
            seriesDetail,
            vodDetail,
            seriesDetailLoading,
            vodDetailLoading,
            currentChannelName,
            currentChannelDebugTitle,
            currentAccountName,
            currentAccountTypeLabel,
            currentCategoryTitle,
            contentPanelTitle,
            playbackMode,
            playbackCurrentTime,
            playbackDuration,
            playbackSeekable,
            isActiveChannel,
            isActiveBookmark,
            isActiveWatchingNowRow,
            isActiveWatchingNowVodRow,
            isDisabledChannel,
            isDisabledBookmark,
            isCurrentFavorite,
            isPlaying,
            playbackError,
            playbackGestureRequired,
            showOverlay,
            showBookmarkModal,
            playerExpanded,
            wideViewActive, wideViewLayoutActive, narrowViewport,
            contentStageNarrow,
            isCompactDrilldown,
            isExpandedPlayerAccordion,
            wideDrilldownPanel,
            hasPlayerContent,
            playerPanelVisible,
            bingeWatchLoading,
            canBingeWatchSeason,
            bingeWatchButtonLabel,
            listLoading,
            listLoadingMessage,
            bookmarksLoading,
            bookmarksLoadingMessage,
            watchingNowVodLoading,
            canReorderBookmarks,
            isRecentlyPlayedBookmarksSelected,
            recentBookmarkHistory,
            settingsMenuOpen,
            clearRecentConfirmOpen,
            favoriteCategoryPickerOpen,
            favoriteCategoryPickerLoading,
            favoriteCategoryOptions,
            favoriteActionNotice,
            draggedBookmarkId,
            dragOverBookmarkId,
            videoPlayer,
            videoTracks,
            audioTracks,
            textTracks,
            selectedTextTrackId,
            repeatEnabled,
            isMuted,
            isFullscreen,
            playbackLoading,
            playClicksDisabled,
            theme,
            themeIcon,
            contentMode,
            contentModeLabels,
            supportsVodSeriesForSelectedAccount,
            isPinnedAccount,
            resolvePinSvg,
            resolvePinColor,
            selectedAccountId,
            formatAccountType,
            selectAccountTypeFilter,

            switchTab,
            setContentMode,
            selectAccount,
            loadCategories,
            loadChannels,
            loadSeriesEpisodes,
            goBackToAccounts,
            goBackToCategories,
            goBackToChannels,
            selectSeriesSeason,
            getEpisodeDisplayTitle,
            getEpisodeSubtitle,
            formatRating,
            getSeriesEpisodeAnchorId,
            getVodPlot,
            getImdbUrl,
            formatShortDate,
            fallbackInitials,
            playVodFromDetail,
            startBingeWatchSeason,
            selectBookmarkCategory,
            playChannel,
            handleChannelSelection,
            playBookmark,
            playWatchingNowVodRow,
            removeWatchingNowSeriesRow,
            toggleWatchingNowVodMenu,
            watchingNowActionMenuKey,
            removeWatchingNowVodRow,
            openWatchingNowSeriesDetail,
            goBackToWatchingNow,
            goToMainWebsite,
            setWatchingNowTab,
            toggleSearch,
            clearSearch,
            focusSearch,
            hidePlayerPanel,
            togglePlayerPanel,
            toggleWideView,
            formatPlaybackTime,
            seekPlayback,
            removeRecentlyPlayedBookmark,
            clearRecentlyPlayedBookmarks,
            toggleSettingsMenu,
            requestClearRecent,
            closeClearRecentConfirm,
            confirmClearRecent,
            onBookmarkCardClick,
            onBookmarkDragStart,
            onBookmarkDragOver,
            onBookmarkDrop,
            onBookmarkDragEnd,
            stopPlayback,
            stopPlaybackAndHide,
            toggleFavorite,
            chooseFavoriteCategory,
            closeFavoriteCategoryPicker,
            reloadPlayback,
            resumeBlockedPlayback,
            toggleRepeat,
            togglePictureInPicture,
            toggleMute,
            requestFullscreenPlayer,
            onPlayerControlClick,
            imageError,
            imageLoad,
            mediaImageError,
            mediaImageLoad,
            toggleTheme,
            clearWebCacheAndReload,
            resetApp,
            switchVideoTrack,
            switchVideoAuto,
            switchVideoMax,
            switchAudioTrack,
            switchTextTrack,
            formatVideoTrackLabel,
            formatAudioTrackLabel,
            formatTextTrackLabel,
            seriesDetailCollapsed,
            toggleSeriesDetailCollapsed,
            episodeDisplayMode,
            setEpisodeDisplayMode
        };
    }
}).mount('#app');
