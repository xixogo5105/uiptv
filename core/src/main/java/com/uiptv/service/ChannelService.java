package com.uiptv.service;

import com.uiptv.api.LoggerCallback;
import com.uiptv.db.CategoryDb;
import com.uiptv.db.ChannelDb;
import com.uiptv.db.SeriesChannelDb;
import com.uiptv.db.VodChannelDb;
import com.uiptv.model.Account;
import com.uiptv.model.Category;
import com.uiptv.model.CategoryType;
import com.uiptv.model.Channel;
import com.uiptv.service.cache.M3uCacheReloader;
import com.uiptv.shared.Pagination;
import com.uiptv.shared.PlaylistEntry;
import com.uiptv.util.AppLog;
import com.uiptv.util.XtremeApiParser;
import com.uiptv.util.AccountType;
import com.uiptv.util.FetchAPI;
import com.uiptv.util.ServerUtils;
import com.uiptv.util.StringUtils;
import lombok.extern.slf4j.Slf4j;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;
import java.net.URI;
import java.util.*;
import java.util.function.BooleanSupplier;
import java.util.function.Consumer;
import java.util.function.Supplier;

import static com.uiptv.model.Account.AccountAction.*;
import static com.uiptv.model.Account.NOT_LIVE_TV_CHANNELS;
import static com.uiptv.util.AccountType.STALKER_PORTAL;
import static com.uiptv.util.AccountType.XTREME_API;
import static com.uiptv.util.FetchAPI.nullSafeInteger;
import static com.uiptv.util.FetchAPI.nullSafeString;
import static com.uiptv.util.StringUtils.isBlank;
import static com.uiptv.util.StringUtils.isNotBlank;

@Slf4j
@SuppressWarnings("java:S6548")
public class ChannelService {
    private static final String FIELD_CENSORED = "censored";
    private static final String FIELD_STATUS = "status";
    private static final int MAX_PAGES_WITHOUT_PAGINATION = 200;
    private static final String STALKER_BASE_DELAY_PROPERTY = "uiptv.stalker.page.delay.ms";
    private static final String STALKER_MAX_DELAY_PROPERTY = "uiptv.stalker.page.maxDelay.ms";
    private static final String STALKER_JITTER_PROPERTY = "uiptv.stalker.page.jitter.ms";
    private static final int STALKER_MAX_RETRIES_PER_PAGE = Integer.getInteger("uiptv.stalker.page.maxRetries", 2);
    private static final int VOD_SERIES_DB_PAGE_SIZE = 100;
    private static final Map<String, RequestThrottle> STALKER_THROTTLES = new java.util.concurrent.ConcurrentHashMap<>();
    private final CacheService cacheService;
    private final ContentFilterService contentFilterService;
    private final LogoResolverService logoResolverService;

    private ChannelService() {
        this.cacheService = new CacheServiceImpl();
        this.contentFilterService = ContentFilterService.getInstance();
        this.logoResolverService = LogoResolverService.getInstance();
    }

    public static Map<String, String> getChannelOrSeriesParams(String category, int pageNumber, Account.AccountAction accountAction, String movieId, String seriesId) {
        final Map<String, String> params = new HashMap<>();
        params.put("type", accountAction.name());
        params.put("action", "get_ordered_list");
        params.put("genre", category);
        params.put("force_ch_link_check", "");
        params.put("fav", "0");
        params.put("sortby", "added");
        if (accountAction == series) {
            params.put("movie_id", isBlank(movieId) ? "0" : movieId);
            params.put("category", category);
            params.put("season_id", isBlank(seriesId) ? "0" : seriesId);
            params.put("episode_id", "0");
        }
        params.put("hd", "1");
        params.put("p", String.valueOf(pageNumber));
        params.put("per_page", "999");
        params.put("max_count", "0");
        params.put("JsHttpRequest", System.currentTimeMillis() + "-xml");
        return params;
    }

    public static ChannelService getInstance() {
        return SingletonHelper.INSTANCE;
    }

    public List<Channel> get(String categoryId, Account account, String dbId) throws IOException {
        return get(categoryId, account, dbId, null, null, null);
    }

    public List<Channel> get(String categoryId, Account account, String dbId, LoggerCallback logger) throws IOException {
        return get(categoryId, account, dbId, logger, null, null);
    }

    public List<Channel> get(String categoryId, Account account, String dbId, LoggerCallback logger, Consumer<List<Channel>> callback) throws IOException {
        return get(categoryId, account, dbId, logger, callback, null);
    }

    public List<Channel> get(String categoryId, Account account, String dbId, LoggerCallback logger, Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled) throws IOException {
        return get(categoryId, account, dbId, logger, callback, isCancelled, null);
    }

    public List<Channel> get(String categoryId, Account account, String dbId, LoggerCallback logger, Consumer<List<Channel>> callback,
                             Supplier<Boolean> isCancelled, Consumer<PageProgress> progressCallback) throws IOException {
        if (!account.isCacheEnabled()) {
            if (NOT_LIVE_TV_CHANNELS.contains(account.getAction())) {
                return getNonLiveChannels(categoryId, account, dbId, logger, callback, isCancelled, progressCallback);
            }
            return getLiveChannelsWithoutCache(categoryId, account, logger, callback, isCancelled, progressCallback);
        }
        if (NOT_LIVE_TV_CHANNELS.contains(account.getAction())) {
            return getNonLiveChannels(categoryId, account, dbId, logger, callback, isCancelled, progressCallback);
        }
        List<Channel> channels = loadCachedLiveChannels(categoryId, dbId, account, logger);
        if (account.getAction() == itv && !channels.isEmpty()) {
            List<Channel> visibleChannels = maybeFilterChannels(dedupeChannels(channels), true, account);
            publishChannels(visibleChannels, callback);
            resolveChannelLogosAsync(visibleChannels, callback, () -> isCancelled != null && isCancelled.get());
            return visibleChannels;
        }
        channels.forEach(this::resolveLogoIfNeeded);
        if (account.getType() == STALKER_PORTAL && account.getAction() == itv && channels.isEmpty()) {
            fetchAndCacheMissingLiveChannels(categoryId, account, dbId, callback, isCancelled, logger, channels);
        }
        List<Channel> result = maybeFilterChannels(dedupeChannels(channels), true, account);
        return publishChannels(result, callback);
    }

    /** Loads one provider channel directly for playback when the account catalogue cache is disabled. */
    public Channel getLiveChannelByChannelId(String categoryKey, String channelId, Account account) throws IOException {
        if (account == null || isBlank(channelId)) {
            return null;
        }
        String fetchCategoryKey = resolveLiveCategoryKey(categoryKey, account);
        return get(fetchCategoryKey, account, categoryKey).stream()
                .filter(channel -> channel != null && channelId.equals(channel.getChannelId()))
                .findFirst()
                .orElse(null);
    }

    private String resolveLiveCategoryKey(String categoryKey, Account account) {
        if (isBlank(categoryKey) || CategoryType.isAll(categoryKey)) {
            return categoryKey;
        }
        String key = categoryKey.trim();
        String liveCategoryPrefix = "live:" + (account.getDbId() == null ? "" : account.getDbId()) + ":";
        if (!key.startsWith(liveCategoryPrefix)) {
            return categoryKey;
        }
        return key.substring(liveCategoryPrefix.length());
    }

    private List<Channel> loadCachedLiveChannels(String categoryId, String dbId, Account account, LoggerCallback logger) throws IOException {
        List<Channel> channels = resolveCachedLiveChannels(categoryId, dbId, account);
        if (!channels.isEmpty()) {
            return channels;
        }
        if (cacheService.getChannelCountForAccount(account.getDbId()) != 0) {
            return channels;
        }
        LoggerCallback reloadLogger = logger != null ? logger : log::info;
        cacheService.reloadCache(account, reloadLogger);
        return resolveCachedLiveChannels(categoryId, dbId, account);
    }

    private List<Channel> getNonLiveChannels(String categoryId, Account account, String dbId, LoggerCallback logger,
                                             Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled,
                                             Consumer<PageProgress> progressCallback) {
        if (account.getType() == STALKER_PORTAL) {
            ensureStalkerSession(account, logger);
        }
        if (shouldUseVodSeriesDbCache(account)) {
            return getCachedVodSeriesChannels(categoryId, account, dbId, logger, callback, isCancelled, progressCallback);
        }
        if (account.getType() == XTREME_API) {
            return fetchXtremeChannelsDirect(categoryId, account, callback,
                    isCancelled == null ? null : isCancelled::get, progressCallback);
        }
        return getVodOrSeries(categoryId, account, callback, isCancelled, logger, progressCallback);
    }

    private List<Channel> fetchXtremeChannelsDirect(String categoryId, Account account,
                                                     Consumer<List<Channel>> callback, BooleanSupplier isCancelled,
                                                     Consumer<PageProgress> progressCallback) {
        Consumer<List<Channel>> visibleCallback = callback == null ? null : batch -> {
            List<Channel> visible = maybeFilterChannels(batch, true, account);
            if (!visible.isEmpty()) callback.accept(visible);
        };
        List<Channel> fetched = XtremeApiParser.parseChannels(categoryId, account, visibleCallback, isCancelled);
        fetched.forEach(this::resolveLogoIfNeeded);
        List<Channel> visible = maybeFilterChannels(dedupeChannels(fetched), true, account);
        if (progressCallback != null) {
            progressCallback.accept(new PageProgress(visible.size(), visible.size(), 1, 1));
        }
        return visible;
    }

    private List<Channel> getLiveChannelsWithoutCache(String categoryId, Account account, LoggerCallback logger,
                                                       Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled,
                                                       Consumer<PageProgress> progressCallback) {
        List<Channel> fetched = fetchLiveChannelsWithoutCache(categoryId, account, logger, callback, isCancelled, progressCallback);
        fetched.forEach(this::resolveLogoIfNeeded);
        List<Channel> visible = maybeFilterChannels(dedupeChannels(fetched), true, account);
        boolean providerAlreadyStreamed = callback != null && account.getType() == XTREME_API;
        return providerAlreadyStreamed ? visible : publishChannels(visible, callback);
    }

    public List<Channel> fetchFreshLiveChannels(String providerKey, Account account, Supplier<Boolean> cancelled) {
        if (account.getType() != STALKER_PORTAL) {
            return fetchLiveChannelsWithoutCache(providerKey, account, log::info, null, cancelled, null);
        }
        ensureStalkerSession(account, null);
        // Compare the portal total against unfiltered rows before replacing a complete cache.
        int[] expected = {0};
        List<Channel> rows = getStalkerPortalChOrSeries(providerKey, account, null, "0", null,
                cancelled, false, null, progress -> expected[0] = progress.totalItems());
        return rows.size() < expected[0] ? List.of() : rows;
    }

    private List<Channel> fetchLiveChannelsWithoutCache(String categoryId, Account account, LoggerCallback logger,
                                                         Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled,
                                                         Consumer<PageProgress> progressCallback) {
        if (account.getType() == STALKER_PORTAL) {
            ensureStalkerSession(account, logger);
            return getStalkerPortalChOrSeries(categoryId, account, null, "0", callback, isCancelled,
                    true, logger, progressCallback);
        }
        if (account.getType() == XTREME_API) {
            return fetchXtremeLiveChannels(categoryId, account, callback,
                    isCancelled == null ? null : isCancelled::get, progressCallback);
        }
        if (account.getType() == AccountType.M3U8_LOCAL || account.getType() == AccountType.M3U8_URL) {
            List<Channel> fetched = new M3uCacheReloader().loadLiveChannels(account, categoryId, logger);
            reportSinglePageProgress(fetched, progressCallback);
            return fetched;
        }
        return List.of();
    }

    private List<Channel> fetchXtremeLiveChannels(String categoryId, Account account,
                                                   Consumer<List<Channel>> callback, BooleanSupplier isCancelled,
                                                   Consumer<PageProgress> progressCallback) {
        Consumer<List<Channel>> visibleCallback = callback == null ? null : batch -> {
            List<Channel> visible = maybeFilterChannels(batch, true, account);
            if (!visible.isEmpty()) callback.accept(visible);
        };
        List<Channel> fetched = XtremeApiParser.parseChannels(categoryId, account, visibleCallback,
                isCancelled);
        reportSinglePageProgress(fetched, progressCallback);
        return fetched;
    }

    private void reportSinglePageProgress(List<Channel> channels, Consumer<PageProgress> progressCallback) {
        if (progressCallback != null) {
            progressCallback.accept(new PageProgress(channels.size(), channels.size(), 1, 1));
        }
    }

    private List<Channel> getCachedVodSeriesChannels(String categoryId, Account account, String dbId, LoggerCallback logger,
                                                     Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled,
                                                     Consumer<PageProgress> progressCallback) {
        boolean streamingCallback = callback != null && (account.getType() == STALKER_PORTAL || account.getType() == XTREME_API);
        boolean streamCache = streamingCallback || progressCallback != null;
        if (isVodSeriesChannelsFresh(account, dbId)) {
            BooleanSupplier cancellationCheck = isCancelled == null ? () -> false : isCancelled::get;
            return loadFreshVodSeriesCache(categoryId, account, dbId, logger, callback, cancellationCheck,
                    progressCallback, streamCache);
        }
        return fetchAndCacheVodSeries(categoryId, account, dbId, logger, callback, isCancelled,
                progressCallback, streamingCallback);
    }

    @SuppressWarnings("java:S107")
    private List<Channel> loadFreshVodSeriesCache(String categoryId, Account account, String dbId, LoggerCallback logger,
                                                   Consumer<List<Channel>> callback, BooleanSupplier isCancelled,
                                                   Consumer<PageProgress> progressCallback, boolean streamCache) {
        List<Channel> cachedChannels = streamCache
                ? getVodSeriesFromDbCachePaged(account, dbId, callback, isCancelled, progressCallback)
                : getVodSeriesFromDbCache(account, dbId);
        log(logger, "Loaded channels from local cache for category " + categoryId + ".");
        List<Channel> resolved = maybeFilterChannels(dedupeChannels(cachedChannels), true, account);
        return streamCache ? resolved : publishChannels(resolved, callback);
    }

    @SuppressWarnings("java:S107")
    private List<Channel> fetchAndCacheVodSeries(String categoryId, Account account, String dbId, LoggerCallback logger,
                                                 Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled,
                                                 Consumer<PageProgress> progressCallback, boolean streamingCallback) {
        List<Channel> cachedChannels = getVodSeriesFromDbCache(account, dbId);
        log(logger, "No fresh cache found for category " + categoryId + ". Fetching from portal...");
        List<Channel> fetchedChannels = fetchVodSeriesFromProviderAllPages(categoryId, account, isCancelled, logger, callback, progressCallback);
        boolean cancelled = Thread.currentThread().isInterrupted() || (isCancelled != null && isCancelled.get());
        if (!fetchedChannels.isEmpty() && !cancelled) {
            try {
                saveVodSeriesToDbCache(account, dbId, fetchedChannels);
                log(logger, "Channel list complete for category " + categoryId + ". Saved " + fetchedChannels.size() + " channels to local cache.");
            } catch (Exception e) {
                log(logger, "Failed to save " + fetchedChannels.size() + " channels to local cache for category " + categoryId + ". Error: " + e.getMessage());
            }
        } else if (cancelled) {
            log(logger, "Channel fetch cancelled before cache save for category " + categoryId + ".");
        }
        List<Channel> resolved = fetchedChannels.isEmpty() ? cachedChannels : fetchedChannels;
        return publishChannels(maybeFilterChannels(dedupeChannels(resolved), true, account), streamingCallback ? null : callback);
    }

    private List<Channel> getVodSeriesFromDbCachePaged(Account account, String dbCategoryId,
                                                        Consumer<List<Channel>> callback, BooleanSupplier isCancelled,
                                                        Consumer<PageProgress> progressCallback) {
        int total = account.getAction() == vod
                ? VodChannelDb.get().getChannelCount(account, dbCategoryId)
                : SeriesChannelDb.get().getChannelCount(account, dbCategoryId);
        int pageCount = Math.max(1, (int) Math.ceil((double) total / VOD_SERIES_DB_PAGE_SIZE));
        List<Channel> channels = new ArrayList<>(total);
        for (int page = 0; page < pageCount; page++) {
            if (Thread.currentThread().isInterrupted() || isCancelled != null && isCancelled.getAsBoolean()) {
                break;
            }
            int offset = page * VOD_SERIES_DB_PAGE_SIZE;
            List<Channel> batch = loadVodSeriesPage(account, dbCategoryId, offset);
            batch = dedupeChannels(batch);
            normalizeCachedVodSeriesChannels(batch, account);
            channels.addAll(batch);
            if (progressCallback != null) {
                progressCallback.accept(new PageProgress(channels.size(), total, page + 1, pageCount));
            }
            publishVisibleBatch(batch, account, callback);
        }
        return channels;
    }

    private List<Channel> loadVodSeriesPage(Account account, String dbCategoryId, int offset) {
        return account.getAction() == vod
                ? VodChannelDb.get().getChannels(account, dbCategoryId, VOD_SERIES_DB_PAGE_SIZE, offset)
                : SeriesChannelDb.get().getChannels(account, dbCategoryId, VOD_SERIES_DB_PAGE_SIZE, offset);
    }

    private void publishVisibleBatch(List<Channel> batch, Account account, Consumer<List<Channel>> callback) {
        if (callback == null || batch.isEmpty()) return;
        List<Channel> visibleBatch = maybeFilterChannels(batch, true, account);
        if (!visibleBatch.isEmpty()) callback.accept(visibleBatch);
    }

    private void fetchAndCacheMissingLiveChannels(String categoryId, Account account, String dbId, Consumer<List<Channel>> callback,
                                                  Supplier<Boolean> isCancelled, LoggerCallback logger, List<Channel> channels) {
        log(logger, "No cached live channels for category " + categoryId + ". Fetching from portal...");
        List<Channel> fetchedChannels = getStalkerPortalChOrSeries(categoryId, account, null, "0", callback, isCancelled, false, logger);
        if (!fetchedChannels.isEmpty()) {
            ChannelDb.get().saveAll(fetchedChannels, dbId, account);
            channels.addAll(fetchedChannels);
            log(logger, "Saved " + fetchedChannels.size() + " live channels to local cache.");
        }
    }

    private List<Channel> publishChannels(List<Channel> channels, Consumer<List<Channel>> callback) {
        if (callback != null) {
            callback.accept(channels);
        }
        return channels;
    }

    private void resolveChannelLogosAsync(List<Channel> channels, Consumer<List<Channel>> callback, BooleanSupplier isCancelled) {
        if (channels == null || channels.isEmpty()) {
            return;
        }
        Thread logoThread = new Thread(() -> {
            if (resolveAnyLogos(channels, isCancelled) && shouldPublishResolvedLogos(callback, isCancelled)) {
                callback.accept(channels);
            }
        }, "channel-logo-resolver");
        logoThread.setDaemon(true);
        logoThread.start();
    }

    private boolean resolveAnyLogos(List<Channel> channels, BooleanSupplier isCancelled) {
        boolean updated = false;
        for (Channel channel : channels) {
            if (isLogoResolutionCancelled(isCancelled)) {
                return false;
            }
            updated |= resolveLogoIfChanged(channel);
        }
        return updated;
    }

    private boolean isLogoResolutionCancelled(BooleanSupplier isCancelled) {
        return Thread.currentThread().isInterrupted() || (isCancelled != null && isCancelled.getAsBoolean());
    }

    private boolean resolveLogoIfChanged(Channel channel) {
        String before = channel == null ? null : channel.getLogo();
        resolveLogoIfNeeded(channel);
        return !Objects.equals(before, channel == null ? null : channel.getLogo());
    }

    private boolean shouldPublishResolvedLogos(Consumer<List<Channel>> callback, BooleanSupplier isCancelled) {
        return callback != null && (isCancelled == null || !isCancelled.getAsBoolean());
    }

    private List<Channel> resolveCachedLiveChannels(String categoryId, String dbCategoryId, Account account) {
        if (!isAllCategoryForLocalCachedProvider(categoryId, account)) {
            return dedupeChannels(ChannelDb.get().getChannels(dbCategoryId));
        }

        // Primary path: if All itself is cached, use it directly.
        List<Channel> directAll = dedupeChannels(ChannelDb.get().getChannels(dbCategoryId));
        if (!directAll.isEmpty()) {
            return directAll;
        }

        // Fallback for legacy/stale caches where channels may still be under non-All categories.
        List<Channel> merged = new ArrayList<>();
        for (Category category : CategoryDb.get().getCategories(account)) {
            if (category == null || isBlank(category.getDbId())) {
                continue;
            }
            merged.addAll(ChannelDb.get().getChannels(category.getDbId()));
        }
        return dedupeChannels(merged);
    }

    private boolean isAllCategoryForLocalCachedProvider(String categoryId, Account account) {
        return CategoryType.ALL.displayName().equalsIgnoreCase(categoryId)
                && account != null;
    }

    @SuppressWarnings("java:S4276")
    private List<Channel> getVodOrSeries(String categoryId, Account account, Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled,
                                         LoggerCallback logger, Consumer<PageProgress> progressCallback) {
        List<Channel> cachedChannels = new ArrayList<>(getStalkerPortalChOrSeries(categoryId, account, null, "0", callback, isCancelled, true, logger, progressCallback));
        return maybeFilterChannels(cachedChannels, true, account);
    }

    private boolean shouldUseVodSeriesDbCache(Account account) {
        return account.isCacheEnabled()
                && (account.getAction() == vod || account.getAction() == series)
                && (account.getType() == STALKER_PORTAL || account.getType() == XTREME_API);
    }

    private List<Channel> getVodSeriesFromDbCache(Account account, String dbCategoryId) {
        List<Channel> channels;
        if (account.getAction() == vod) {
            channels = VodChannelDb.get().getChannels(account, dbCategoryId);
        } else if (account.getAction() == series) {
            channels = SeriesChannelDb.get().getChannels(account, dbCategoryId);
        } else {
            channels = Collections.emptyList();
        }
        channels = dedupeChannels(channels);
        normalizeCachedVodSeriesChannels(channels, account);
        return channels;
    }

    private void normalizeCachedVodSeriesChannels(List<Channel> channels, Account account) {
        channels.forEach(channel -> {
            channel.setLogo(normalizeLogoUrl(account, channel.getLogo()));
            if (isBlank(channel.getLogo())) {
                channel.setLogo(normalizeLogoUrl(account, extractLogoFromExtraJson(channel.getExtraJson())));
            }
        });
        channels.forEach(this::resolveLogoIfNeeded);
    }

    private boolean isVodSeriesChannelsFresh(Account account, String dbCategoryId) {
        long cacheTtlMs = ConfigurationService.getInstance().getCacheExpiryMs();
        if (account.getAction() == vod) {
            return VodChannelDb.get().isFresh(account, dbCategoryId, cacheTtlMs);
        }
        if (account.getAction() == series) {
            return SeriesChannelDb.get().isFresh(account, dbCategoryId, cacheTtlMs);
        }
        return false;
    }

    private void saveVodSeriesToDbCache(Account account, String dbCategoryId, List<Channel> channels) {
        if (account.getAction() == vod) {
            VodChannelDb.get().saveAll(channels, dbCategoryId, account);
            return;
        }
        if (account.getAction() == series) {
            SeriesChannelDb.get().saveAll(channels, dbCategoryId, account);
        }
    }

    @SuppressWarnings("java:S4276")
    private List<Channel> fetchVodSeriesFromProviderAllPages(String categoryId, Account account, Supplier<Boolean> isCancelled, LoggerCallback logger,
                                                             Consumer<List<Channel>> callback, Consumer<PageProgress> progressCallback) {
        List<Channel> channels;
        Consumer<List<Channel>> visibleCallback = callback == null ? null : batch -> {
            List<Channel> visibleBatch = maybeFilterChannels(batch, true, account);
            if (!visibleBatch.isEmpty()) {
                callback.accept(visibleBatch);
            }
        };
        if (account.getType() == XTREME_API) {
            channels = dedupeChannels(XtremeApiParser.parseChannels(categoryId, account, visibleCallback, isCancelled == null ? null : isCancelled::get));
            if (progressCallback != null) {
                progressCallback.accept(new PageProgress(channels.size(), channels.size(), 1, 1));
            }
        } else {
            // Stream pages to the UI as they arrive; full list is still returned for caching.
            channels = getStalkerPortalChOrSeries(categoryId, account, null, "0", visibleCallback, isCancelled, true, logger, progressCallback);
        }
        channels.forEach(this::resolveLogoIfNeeded);
        return channels;
    }

    public void reloadCache(Account account, LoggerCallback logger) throws IOException {
        cacheService.reloadCache(account, logger);
    }

    public int getChannelCountForAccount(String accountId) {
        return cacheService.getChannelCountForAccount(accountId);
    }

    public List<Channel> getCachedLiveChannelsByDbCategoryId(String dbCategoryId) {
        return dedupeChannels(ChannelDb.get().getChannels(dbCategoryId));
    }

    public boolean hasCachedLiveChannelsByDbCategoryId(String dbCategoryId) {
        return !getCachedLiveChannelsByDbCategoryId(dbCategoryId).isEmpty();
    }

    public Channel getChannelByChannelIdAndAccount(String channelId, String accountId) {
        return getChannelByChannelIdAndAccount(channelId, accountId, true);
    }

    public Channel getChannelByChannelIdAndAccount(String channelId, String accountId, boolean resolveLogo) {
        if (StringUtils.isBlank(channelId) || StringUtils.isBlank(accountId)) {
            return null;
        }
        Channel channel = ChannelDb.get().getChannelByChannelIdAndAccount(channelId, accountId);
        if (channel != null && resolveLogo) {
            resolveLogoIfNeeded(channel);
        }
        return channel;
    }

    public List<Channel> getChannelsByChannelIdsAndAccount(Collection<String> channelIds, String accountId) {
        return getChannelsByChannelIdsAndAccount(channelIds, accountId, true);
    }

    public List<Channel> getChannelsByChannelIdsAndAccount(Collection<String> channelIds, String accountId, boolean resolveLogo) {
        if (channelIds == null || channelIds.isEmpty() || StringUtils.isBlank(accountId)) {
            return List.of();
        }
        List<Channel> channels = ChannelDb.get().getChannelsByChannelIdsAndAccount(channelIds, accountId);
        if (resolveLogo) {
            channels.forEach(this::resolveLogoIfNeeded);
        }
        return channels;
    }

    public Channel findCachedLiveChannel(Account account, String channelId, String channelName) {
        if (account == null || !account.isCacheEnabled() || isBlank(account.getDbId())) {
            return null;
        }
        Channel byId = getChannelByChannelIdAndAccount(channelId, account.getDbId());
        if (byId != null) {
            return byId;
        }
        if (isBlank(channelName)) {
            return null;
        }
        String targetName = channelName.trim();
        for (Category category : CategoryDb.get().getCategories(account)) {
            if (category == null || isBlank(category.getDbId())) {
                continue;
            }
            Channel byName = ChannelDb.get().getChannels(category.getDbId()).stream()
                    .filter(c -> c != null && isNotBlank(c.getName()) && targetName.equalsIgnoreCase(c.getName().trim()))
                    .findFirst()
                    .orElse(null);
            if (byName != null) {
                resolveLogoIfNeeded(byName);
                return byName;
            }
        }
        return null;
    }

    public Channel findCachedVodChannel(Account account, String categoryHint, String channelId, String channelName) {
        return findCachedVodOrSeriesChannel(account, categoryHint, channelId, channelName, false);
    }

    public Channel findCachedSeriesChannel(Account account, String categoryHint, String channelId, String channelName) {
        return findCachedVodOrSeriesChannel(account, categoryHint, channelId, channelName, true);
    }

    private Channel findCachedVodOrSeriesChannel(Account account, String categoryHint, String channelId, String channelName, boolean seriesLookup) {
        if (account == null || !account.isCacheEnabled() || isBlank(account.getDbId())) {
            return null;
        }
        String dbCategoryId = resolveCategoryDbId(account, categoryHint);
        if (isBlank(dbCategoryId)) {
            return null;
        }
        List<Channel> channels = seriesLookup
                ? SeriesChannelDb.get().getChannels(account, dbCategoryId)
                : VodChannelDb.get().getChannels(account, dbCategoryId);
        if (channels == null || channels.isEmpty()) {
            return null;
        }
        if (isNotBlank(channelId)) {
            Channel byId = channels.stream()
                    .filter(c -> c != null && isNotBlank(c.getChannelId()) && channelId.trim().equals(c.getChannelId().trim()))
                    .findFirst()
                    .orElse(null);
            if (byId != null) {
                resolveLogoIfNeeded(byId);
                return byId;
            }
        }
        if (isNotBlank(channelName)) {
            Channel byName = channels.stream()
                    .filter(c -> c != null && isNotBlank(c.getName()) && channelName.trim().equalsIgnoreCase(c.getName().trim()))
                    .findFirst()
                    .orElse(null);
            if (byName != null) {
                resolveLogoIfNeeded(byName);
                return byName;
            }
        }
        return null;
    }

    private String resolveCategoryDbId(Account account, String categoryHint) {
        if (account == null || isBlank(account.getDbId()) || isBlank(categoryHint)) {
            return "";
        }
        String hint = categoryHint.trim();
        List<Category> categories = CategoryDb.get().getCategories(account);
        if (categories == null || categories.isEmpty()) {
            return "";
        }
        Category byDbId = categories.stream()
                .filter(c -> c != null && isNotBlank(c.getDbId()) && hint.equals(c.getDbId().trim()))
                .findFirst()
                .orElse(null);
        if (byDbId != null) {
            return byDbId.getDbId();
        }
        Category byTitle = categories.stream()
                .filter(c -> c != null && isNotBlank(c.getTitle()) && hint.equalsIgnoreCase(c.getTitle().trim()))
                .findFirst()
                .orElse(null);
        if (byTitle != null) {
            return byTitle.getDbId();
        }
        Category byProviderCategoryId = categories.stream()
                .filter(c -> c != null && isNotBlank(c.getCategoryId()) && hint.equals(c.getCategoryId().trim()))
                .findFirst()
                .orElse(null);
        return byProviderCategoryId == null ? "" : byProviderCategoryId.getDbId();
    }

    public List<Channel> getStalkerPortalChOrSeries(String category, Account account, String movieId, String seriesId, Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled) {
        return getStalkerPortalChOrSeries(category, account, movieId, seriesId, callback, isCancelled, true);
    }

    @SuppressWarnings("java:S107")
    public List<Channel> getStalkerPortalChOrSeries(String category, Account account, String movieId, String seriesId, Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled, LoggerCallback logger) {
        return getStalkerPortalChOrSeries(category, account, movieId, seriesId, callback, isCancelled, true, logger, null);
    }

    @SuppressWarnings("java:S107")
    public List<Channel> getStalkerPortalChOrSeries(String category, Account account, String movieId, String seriesId, Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled, boolean censor) {
        return getStalkerPortalChOrSeries(category, account, movieId, seriesId, callback, isCancelled, censor, null, null);
    }

    @SuppressWarnings("java:S107")
    public List<Channel> getStalkerPortalChOrSeries(String category, Account account, String movieId, String seriesId, Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled, boolean censor, LoggerCallback logger) {
        return getStalkerPortalChOrSeries(category, account, movieId, seriesId, callback, isCancelled, censor, logger, null);
    }

    @SuppressWarnings("java:S107")
    public List<Channel> getStalkerPortalChOrSeries(String category, Account account, String movieId, String seriesId, Consumer<List<Channel>> callback,
                                                    Supplier<Boolean> isCancelled, boolean censor, LoggerCallback logger,
                                                    Consumer<PageProgress> progressCallback) {
        log(logger, "Starting portal fetch for category " + category + ".");
        // Different portals are inconsistent on first page index (0 vs 1); try both.
        List<Channel> channelsFromPageZero = fetchPagedStalkerChannels(category, account, movieId, seriesId, callback, isCancelled, censor, 0, logger, progressCallback);
        if (!channelsFromPageZero.isEmpty()) {
            log(logger, "Portal fetch finished with " + channelsFromPageZero.size() + " channels.");
            return channelsFromPageZero;
        }
        log(logger, "No channels on page 0. Retrying from page 1...");
        List<Channel> fallback = dedupeChannels(fetchPagedStalkerChannels(category, account, movieId, seriesId, callback, isCancelled, censor, 1, logger, progressCallback));
        log(logger, "Portal fetch finished with " + fallback.size() + " channels.");
        return fallback;
    }

    @SuppressWarnings("java:S107")
    private List<Channel> fetchPagedStalkerChannels(String category, Account account, String movieId, String seriesId, Consumer<List<Channel>> callback,
                                                    Supplier<Boolean> isCancelled, boolean censor, int startPage, LoggerCallback logger,
                                                    Consumer<PageProgress> progressCallback) {
        List<Channel> channelList = new ArrayList<>();
        ensureStalkerAccountSession(account, logger);
        RequestThrottle throttle = resolveStalkerThrottle(account);
        StalkerPageRequest request = new StalkerPageRequest(category, account, movieId, seriesId, censor);
        PageFetchResult firstPage = fetchInitialPage(request, startPage, isCancelled, logger, throttle);
        if (firstPage == null) {
            return channelList;
        }
        if (isEmptyChannelPage(firstPage)) {
            log(logger, "Page " + startPage + " returned no channels.");
            return channelList;
        }

        appendFetchedPage(channelList, firstPage, startPage, callback, logger);
        PageAccumulator accumulator = new PageAccumulator();
        accumulator.update(firstPage);
        emitProgress(progressCallback, accumulator.fetchedItems, accumulator.totalItems, startPage + 1, accumulator.pageCount);

        PaginationPlan plan = new PaginationPlan(startPage, callback, isCancelled, logger, progressCallback, throttle, accumulator);
        paginateAdditionalPages(channelList, request, plan, firstPage);
        emitProgress(progressCallback, accumulator.fetchedItems, accumulator.totalItems > 0 ? accumulator.totalItems : accumulator.fetchedItems,
                accumulator.pageCount > 0 ? accumulator.pageCount : Math.max(1, (startPage + 1)), accumulator.pageCount);
        return dedupeChannels(channelList);
    }

    private PageFetchResult fetchInitialPage(StalkerPageRequest request, int startPage, Supplier<Boolean> isCancelled,
                                             LoggerCallback logger, RequestThrottle throttle) {
        PageAttempt attempt = fetchPageWithRetries(request, startPage, isCancelled, logger, throttle, true);
        if (attempt.page() == null) {
            return null;
        }
        return retryEmptyFirstPage(request, startPage, logger, attempt.page(), throttle);
    }

    private void paginateAdditionalPages(List<Channel> channelList, StalkerPageRequest request, PaginationPlan plan,
                                         PageFetchResult firstPage) {
        int maxAdditionalPages = resolveMaxAdditionalPages(firstPage);
        boolean stopPagination = false;
        for (int pageNumber = plan.startPage() + 1; pageNumber <= plan.startPage() + maxAdditionalPages && !stopPagination; pageNumber++) {
            PageAttempt attempt = fetchPageWithRetries(request, pageNumber, plan.isCancelled(), plan.logger(), plan.throttle());
            if (attempt.cancelled()) {
                stopPagination = true;
            } else {
                PageFetchResult page = attempt.page();
                if (page == null) {
                    stopPagination = true;
                } else if (isEmptyChannelPage(page)) {
                    log(plan.logger(), "Page " + pageNumber + " returned no channels. Stopping pagination.");
                    stopPagination = true;
                } else {
                    appendFetchedPage(channelList, page, pageNumber, plan.callback(), plan.logger());
                    plan.accumulator().update(page);
                    emitProgress(plan.progressCallback(), plan.accumulator().fetchedItems, plan.accumulator().totalItems,
                            pageNumber + 1, plan.accumulator().pageCount);
                }
            }
        }
    }

    private PageAttempt fetchPageWithRetries(StalkerPageRequest request, int pageNumber, Supplier<Boolean> isCancelled,
                                             LoggerCallback logger, RequestThrottle throttle) {
        return fetchPageWithRetries(request, pageNumber, isCancelled, logger, throttle, false);
    }

    private PageAttempt fetchPageWithRetries(StalkerPageRequest request, int pageNumber, Supplier<Boolean> isCancelled,
                                             LoggerCallback logger, RequestThrottle throttle, boolean ignoreCancellation) {
        for (int attempt = 0; attempt <= STALKER_MAX_RETRIES_PER_PAGE; attempt++) {
            if (!ignoreCancellation && isPageFetchCancelled(isCancelled)) {
                logFetchCancelled(logger, pageNumber);
                return PageAttempt.cancelledAttempt();
            }
            throttle.awaitPermit();
            if (!ignoreCancellation && isPageFetchCancelled(isCancelled)) {
                logFetchCancelled(logger, pageNumber);
                return PageAttempt.cancelledAttempt();
            }
            try {
                PageFetchResult page = fetchStalkerPage(request.category(), request.account(), request.movieId(),
                        request.seriesId(), request.censor(), pageNumber, logger);
                long nextDelay = throttle.onSuccess();
                logNextPageDelay(logger, nextDelay);
                return PageAttempt.success(page);
            } catch (Exception e) {
                long nextDelay = throttle.onFailure();
                logFetchFailure(logger, pageNumber, attempt + 1, nextDelay, e);
                if (attempt >= STALKER_MAX_RETRIES_PER_PAGE) {
                    logGivingUp(logger, pageNumber, attempt + 1);
                }
            }
        }
        return PageAttempt.failed();
    }

    private int resolveMaxAdditionalPages(PageFetchResult firstPage) {
        if (firstPage.pagination == null) {
            return MAX_PAGES_WITHOUT_PAGINATION;
        }
        return Math.max(firstPage.pagination.getPageCount() + 1, 2);
    }

    private void logNextPageDelay(LoggerCallback logger, long nextDelay) {
        log(logger, "Waiting " + nextDelay + "ms before next page fetch.");
    }

    private void logFetchFailure(LoggerCallback logger, int pageNumber, int attempt, long nextDelay, Exception e) {
        log(logger, "Failed to fetch page " + pageNumber + " (attempt " + attempt + "). Backing off " + nextDelay + "ms. Error: " + e.getMessage());
    }

    private void logGivingUp(LoggerCallback logger, int pageNumber, int attempts) {
        log(logger, "Giving up on page " + pageNumber + " after " + attempts + " attempts.");
    }

    private void logFetchCancelled(LoggerCallback logger, int pageNumber) {
        log(logger, "Portal fetch cancelled at page " + pageNumber + ".");
    }

    private void appendFetchedPage(List<Channel> channelList, PageFetchResult page, int pageNumber, Consumer<List<Channel>> callback, LoggerCallback logger) {
        channelList.addAll(page.channels);
        log(logger, "Fetched " + page.channels.size() + " channels from page " + pageNumber + ".");
        if (callback != null) {
            callback.accept(page.channels);
        }
    }

    private void ensureStalkerAccountSession(Account account, LoggerCallback logger) {
        if (account.getType() == STALKER_PORTAL) {
            ensureStalkerSession(account, logger);
        }
    }

    private PageFetchResult retryEmptyFirstPage(StalkerPageRequest request, int startPage, LoggerCallback logger,
                                                PageFetchResult firstPage, RequestThrottle throttle) {
        if (!isEmptyChannelPage(firstPage) || request.account().getType() != STALKER_PORTAL) {
            return firstPage;
        }
        log(logger, "No channels returned. Refreshing Stalker session and retrying page " + startPage + " once...");
        HandshakeService.getInstance().hardTokenRefresh(request.account());
        if (throttle != null) {
            throttle.awaitPermit();
        }
        try {
            PageFetchResult page = fetchStalkerPage(request.category(), request.account(), request.movieId(),
                    request.seriesId(), request.censor(), startPage, logger);
            if (throttle != null) {
                long nextDelay = throttle.onSuccess();
                logNextPageDelay(logger, nextDelay);
            }
            return page;
        } catch (Exception e) {
            if (throttle != null) {
                long nextDelay = throttle.onFailure();
                log(logger, "Failed to retry page " + startPage + ". Backing off " + nextDelay + "ms. Error: " + e.getMessage());
            }
            return firstPage;
        }
    }

    private boolean isEmptyChannelPage(PageFetchResult page) {
        return page.channels == null || page.channels.isEmpty();
    }

    private PageFetchResult fetchStalkerPage(String category, Account account, String movieId, String seriesId,
                                             boolean censor, int pageNumber, LoggerCallback logger) {
        log(logger, "Fetching page " + pageNumber + " for category " + category + "...");
        String json = FetchAPI.fetch(getChannelOrSeriesParams(category, pageNumber, account.getAction(), movieId, seriesId), account);
        Pagination pagination = ChannelService.getInstance().parsePagination(json, null);
        List<Channel> channels = account.getAction() == itv
                ? ChannelService.getInstance().parseItvChannels(json, censor)
                : ChannelService.getInstance().parseVodChannels(account, json, censor);
        return new PageFetchResult(channels, pagination);
    }

    @SuppressWarnings("java:S4276")
    private boolean isPageFetchCancelled(Supplier<Boolean> isCancelled) {
        return Thread.currentThread().isInterrupted() || (isCancelled != null && isCancelled.get());
    }

    private RequestThrottle resolveStalkerThrottle(Account account) {
        String portalHost = "";
        if (account != null && !isBlank(account.getServerPortalUrl())) {
            try {
                URI uri = URI.create(account.getServerPortalUrl());
                portalHost = uri.getHost() == null ? account.getServerPortalUrl() : uri.getHost();
            } catch (Exception _) {
                portalHost = account.getServerPortalUrl();
            }
        }
        String key = (account == null ? "" : account.getDbId()) + "|" + portalHost + "|" + (account == null ? "" : account.getAction());
        return STALKER_THROTTLES.computeIfAbsent(key, _ -> new RequestThrottle(stalkerBaseDelayMs(), stalkerMaxDelayMs(), stalkerJitterMs()));
    }

    private long stalkerBaseDelayMs() {
        return Long.getLong(STALKER_BASE_DELAY_PROPERTY, 800L);
    }

    private long stalkerMaxDelayMs() {
        return Long.getLong(STALKER_MAX_DELAY_PROPERTY, 8000L);
    }

    private long stalkerJitterMs() {
        return Long.getLong(STALKER_JITTER_PROPERTY, 200L);
    }

    private void emitProgress(Consumer<PageProgress> progressCallback, int fetchedItems, int totalItems, int pageNumber, int pageCount) {
        if (progressCallback == null) {
            return;
        }
        progressCallback.accept(new PageProgress(Math.max(0, fetchedItems), Math.max(0, totalItems), Math.max(1, pageNumber), Math.max(0, pageCount)));
    }

    private void ensureStalkerSession(Account account, LoggerCallback logger) {
        if (account == null || account.getType() != STALKER_PORTAL) {
            return;
        }
        if (account.isConnected() && isNotBlank(account.getServerPortalUrl())) {
            return;
        }
        log(logger, "Ensuring Stalker session...");
        HandshakeService.getInstance().connect(account);
    }

    private void log(LoggerCallback logger, String message) {
        if (logger != null) {
            logger.log(message);
        }
        log.info(message);
    }

    public List<Channel> getSeries(String categoryId, String movieId, Account account, Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled) {
        // This method does not seem to be part of the caching logic, so it can stay here.
        // If it needs to be cached, it should be moved to CacheServiceImpl.
        Consumer<List<Channel>> visibleCallback = callback == null
                ? null
                : channels -> callback.accept(maybeFilterChannels(channels, true, account));
        List<Channel> channels = getStalkerPortalChOrSeries(categoryId, account, movieId, "0", visibleCallback, isCancelled);
        return maybeFilterChannels(channels, true, account);
    }

    public String readToJson(Category category, Account account) throws IOException {
        String categoryIdToUse;
        if (account.getType() == STALKER_PORTAL || account.getType() == XTREME_API) {
            categoryIdToUse = category.getCategoryId();
        } else {
            categoryIdToUse = category.getTitle();
        }
        return ServerUtils.objectToJson(get(categoryIdToUse, account, category.getDbId()));
    }

    public Pagination parsePagination(String json, LoggerCallback logger) {
        try {
            JSONObject js = new JSONObject(json);
            JSONObject pagination = js.optJSONObject("pagination");
            if (pagination == null) {
                pagination = js.optJSONObject("js");
            }
            if (pagination != null) {
                if (logger != null) {
                    logger.log("total_items " + nullSafeInteger(pagination, "total_items"));
                    logger.log("max_page_items " + nullSafeInteger(pagination, "max_page_items"));
                }
                return new Pagination(nullSafeInteger(pagination, "total_items"), nullSafeInteger(pagination, "max_page_items"));
            }
        } catch (Exception _) {
            AppLog.addErrorLog(ChannelService.class, "Error while processing response data");
        }
        return null;
    }

    public List<Channel> parseItvChannels(String json, boolean censor) {
        try {
            JSONObject root = new JSONObject(json);
            JSONObject js = root.optJSONObject("js", root);
            JSONArray list = js.getJSONArray("data");
            List<Channel> channelList = new ArrayList<>();
            for (int i = 0; i < list.length(); i++) {
                JSONObject jsonChannel = list.getJSONObject(i);
                Channel channel = parseItvChannel(jsonChannel);
                channelList.add(channel);
            }
            return maybeFilterChannels(dedupeChannels(channelList), censor);

        } catch (Exception _) {
            AppLog.addErrorLog(ChannelService.class, "Error while processing itv response data");
        }
        return Collections.emptyList();
    }

    /** Maps one provider row; shared by buffered and streaming catalogue readers. */
    public Channel parseItvChannel(JSONObject jsonChannel) {
        String id = stalkerIdentifier(jsonChannel, "id");
        if (isBlank(id)) {
            throw new JSONException("Stalker channel is missing a provider id");
        }
        String name = stalkerText(jsonChannel, "name");
        Channel channel = new Channel(id, isBlank(name) ? id : name, stalkerIdentifier(jsonChannel, "number"),
                stalkerText(jsonChannel, "cmd"), stalkerText(jsonChannel, "cmd_1"),
                stalkerText(jsonChannel, "cmd_2"), stalkerText(jsonChannel, "cmd_3"),
                normalizeLogoUrl(null, stalkerText(jsonChannel, "logo")),
                nullSafeInteger(jsonChannel, FIELD_CENSORED), nullSafeInteger(jsonChannel, FIELD_STATUS),
                nullSafeInteger(jsonChannel, "hd"), null, null, null, null, null);
        channel.setCategoryId(stalkerIdentifier(jsonChannel, "tv_genre_id"));
        channel.setRating(nullSafeString(jsonChannel, "rating"));
        channel.setExtraJson(com.uiptv.util.ChannelExtraJsonCompactor.compact(jsonChannel));
        resolveLogoIfNeeded(channel);
        return channel;
    }

    private static String stalkerText(JSONObject row, String key) {
        return row.opt(key) instanceof String text ? text : "";
    }

    private static String stalkerIdentifier(JSONObject row, String key) {
        Object value = row.opt(key);
        return value instanceof String || value instanceof Number ? value.toString() : "";
    }

    public List<Channel> parseVodChannels(Account account, String json, boolean censor) {
        try {
            JSONObject root = new JSONObject(json);
            JSONObject js = root.optJSONObject("js", root);
            JSONArray list = js.getJSONArray("data");
            List<Channel> channelList = new ArrayList<>();
            for (int i = 0; i < list.length(); i++) {
                channelList.addAll(parseVodRow(account, list.getJSONObject(i)));
            }
            List<Channel> censoredChannelList = maybeFilterChannels(dedupeChannels(channelList), censor, account);
            censoredChannelList.sort(Comparator.comparing(Channel::getCompareSeason).thenComparing(Channel::getCompareEpisode));
            return censoredChannelList;
        } catch (Exception _) {
            AppLog.addErrorLog(ChannelService.class, "Error while processing vod response data");
        }
        return Collections.emptyList();
    }

    private List<Channel> parseVodRow(Account account, JSONObject jsonChannel) {
        String name = nullSafeString(jsonChannel, "name");
        if (isBlank(name)) name = nullSafeString(jsonChannel, "o_name");
        String number = nullSafeString(jsonChannel, "id");
        String cmd = nullSafeString(jsonChannel, "cmd");
        String categoryId = nullSafeString(jsonChannel, "tv_genre_id");
        String preferredLogo = preferredVodLogo(jsonChannel);
        if (account.getAction() == series && isNotBlank(cmd)) {
            return parseSeriesEpisodes(account, jsonChannel, name, number, cmd, categoryId, preferredLogo);
        }
        Channel channel = new Channel(String.valueOf(jsonChannel.get("id")), name, number, cmd, null, null, null,
                normalizeLogoUrl(account, preferredLogo), nullSafeInteger(jsonChannel, FIELD_CENSORED),
                nullSafeInteger(jsonChannel, FIELD_STATUS), nullSafeInteger(jsonChannel, "hd"), null, null, null, null, null);
        channel.setCategoryId(categoryId);
        String rating = nullSafeString(jsonChannel, "rating");
        if (isBlank(rating)) rating = nullSafeString(jsonChannel, "rating_imdb");
        channel.setRating(rating);
        channel.setExtraJson(com.uiptv.util.ChannelExtraJsonCompactor.compact(jsonChannel));
        resolveLogoIfNeeded(channel);
        return List.of(channel);
    }

    private List<Channel> parseSeriesEpisodes(Account account, JSONObject jsonChannel, String name, String number,
                                              String cmd, String categoryId, String preferredLogo) {
        JSONArray seriesArray = jsonChannel.getJSONArray("series");
        List<Channel> episodes = new ArrayList<>(seriesArray.length());
        for (int i = 0; i < seriesArray.length(); i++) {
            String episodeId = String.valueOf(seriesArray.get(i));
            Channel channel = new Channel(episodeId, name + " - Episode " + episodeId, number, cmd, null, null, null,
                    normalizeLogoUrl(account, preferredLogo), nullSafeInteger(jsonChannel, FIELD_CENSORED),
                    nullSafeInteger(jsonChannel, FIELD_STATUS), nullSafeInteger(jsonChannel, "hd"), null, null, null, null, null);
            channel.setCategoryId(categoryId);
            channel.setExtraJson(com.uiptv.util.ChannelExtraJsonCompactor.compact(jsonChannel));
            resolveLogoIfNeeded(channel);
            episodes.add(channel);
        }
        return episodes;
    }

    private String preferredVodLogo(JSONObject jsonChannel) {
        if (jsonChannel == null) {
            return "";
        }
        String logo = nullSafeString(jsonChannel, "screenshot_uri");
        if (isBlank(logo)) logo = nullSafeString(jsonChannel, "stream_icon");
        if (isBlank(logo)) logo = nullSafeString(jsonChannel, "cover");
        if (isBlank(logo)) logo = nullSafeString(jsonChannel, "movie_image");
        return logo;
    }

    private String extractLogoFromExtraJson(String extraJson) {
        if (isBlank(extraJson)) {
            return "";
        }
        try {
            JSONObject json = new JSONObject(extraJson);
            String logo = nullSafeString(json, "screenshot_uri");
            if (isBlank(logo)) logo = nullSafeString(json, "stream_icon");
            if (isBlank(logo)) logo = nullSafeString(json, "cover");
            if (isBlank(logo)) logo = nullSafeString(json, "movie_image");
            return logo == null ? "" : logo;
        } catch (Exception _) {
            return "";
        }
    }

    private String normalizeLogoUrl(Account account, String logo) {
        if (isBlank(logo)) {
            return "";
        }
        String value = trimWrappedLogo(logo);
        if (isBlank(value)) {
            return "";
        }
        if (value.matches("^[a-zA-Z][a-zA-Z0-9+.-]*://.*")) {
            return value;
        }
        PortalAddress portalAddress = resolvePortalAddress(account);
        if (value.startsWith("//")) {
            return portalAddress.scheme + ":" + value;
        }
        if (value.startsWith("/") && !isBlank(portalAddress.host)) {
            return portalAddress.origin() + value;
        }
        return value;
    }

    private String trimWrappedLogo(String logo) {
        String value = logo.trim().replace("\\/", "/");
        if ((value.startsWith("\"") && value.endsWith("\"")) || (value.startsWith("'") && value.endsWith("'"))) {
            value = value.substring(1, value.length() - 1).trim();
        }
        return value;
    }

    private PortalAddress resolvePortalAddress(Account account) {
        String portal = account != null ? account.getServerPortalUrl() : "";
        String scheme = "https";
        String host = "";
        int port = -1;
        try {
            if (!isBlank(portal)) {
                URI uri = URI.create(portal.trim());
                if (!isBlank(uri.getScheme())) scheme = uri.getScheme();
                if (!isBlank(uri.getHost())) host = uri.getHost();
                port = uri.getPort();
            }
        } catch (Exception _) {
            // Invalid portal URLs should fall back to the default scheme/host values.
        }
        return new PortalAddress(scheme, host, port);
    }

    public List<Channel> censor(List<Channel> channelList) {
        return contentFilterService.filterChannels(channelList);
    }

    private List<Channel> maybeFilterChannels(List<Channel> channels, boolean applyFilter) {
        return maybeFilterChannels(channels, applyFilter, null);
    }

    private List<Channel> maybeFilterChannels(List<Channel> channels, boolean applyFilter, Account account) {
        if (account != null && !account.isParentalLock()) {
            return channels;
        }
        return applyFilter ? contentFilterService.filterChannels(channels) : channels;
    }

    private List<Channel> dedupeChannels(List<Channel> channels) {
        if (channels == null || channels.isEmpty()) {
            return channels == null ? Collections.emptyList() : channels;
        }
        LinkedHashMap<String, Channel> unique = new LinkedHashMap<>();
        for (Channel c : channels) {
            if (c == null) continue;
            String key = String.join("|",
                    StringUtils.isBlank(c.getChannelId()) ? "" : c.getChannelId().trim(),
                    StringUtils.isBlank(c.getCmd()) ? "" : c.getCmd().trim(),
                    StringUtils.isBlank(c.getName()) ? "" : c.getName().trim().toLowerCase()
            );
            unique.putIfAbsent(key, c);
        }
        return new ArrayList<>(unique.values());
    }

    private void resolveLogoIfNeeded(Channel channel) {
        if (channel == null) {
            return;
        }
        String currentLogo = channel.getLogo();
        boolean hasAbsoluteLogo = isNotBlank(currentLogo)
                && (currentLogo.startsWith("http://") || currentLogo.startsWith("https://"));
        if (hasAbsoluteLogo) {
            return;
        }
        String resolved = logoResolverService.resolve(channel.getName(), currentLogo);
        if (isNotBlank(resolved)) {
            channel.setLogo(resolved);
        }
    }

    private static class SingletonHelper {
        private static final ChannelService INSTANCE = new ChannelService();
    }

    private record StalkerPageRequest(String category, Account account, String movieId, String seriesId,
                                      boolean censor) {
    }

    private record PaginationPlan(int startPage, Consumer<List<Channel>> callback, Supplier<Boolean> isCancelled,
                                  LoggerCallback logger, Consumer<PageProgress> progressCallback,
                                  RequestThrottle throttle,
                                  PageAccumulator accumulator) {
    }

    static final class RequestThrottle {
        private final long baseDelayMs;
        private final long maxDelayMs;
        private final long jitterMs;
        private long nextAllowedAtMs;
        private int failures;

        RequestThrottle(long baseDelayMs, long maxDelayMs, long jitterMs) {
            this.baseDelayMs = Math.max(0, baseDelayMs);
            this.maxDelayMs = Math.max(this.baseDelayMs, maxDelayMs);
            this.jitterMs = Math.max(0, jitterMs);
        }

        void awaitPermit() {
            long delay;
            synchronized (this) {
                long now = System.currentTimeMillis();
                delay = nextAllowedAtMs - now;
            }
            if (delay <= 0) {
                return;
            }
            try {
                Thread.sleep(delay);
            } catch (InterruptedException _) {
                Thread.currentThread().interrupt();
            }
        }

        synchronized long onSuccess() {
            failures = 0;
            return scheduleNext(baseDelayMs);
        }

        synchronized long onFailure() {
            failures = Math.min(failures + 1, 6);
            long backoff = baseDelayMs * (1L << failures);
            return scheduleNext(Math.min(backoff, maxDelayMs));
        }

        private long scheduleNext(long baseDelay) {
            long jitter = jitterMs == 0 ? 0 : java.util.concurrent.ThreadLocalRandom.current().nextLong(-jitterMs, jitterMs + 1);
            long delay = Math.max(0, baseDelay + jitter);
            nextAllowedAtMs = System.currentTimeMillis() + delay;
            return delay;
        }
    }

    private record PageFetchResult(List<Channel> channels, Pagination pagination) {
    }

    private record PageAttempt(PageFetchResult page, boolean cancelled) {
        static PageAttempt success(PageFetchResult page) {
            return new PageAttempt(page, false);
        }

        static PageAttempt failed() {
            return new PageAttempt(null, false);
        }

        static PageAttempt cancelledAttempt() {
            return new PageAttempt(null, true);
        }
    }

    private static final class PageAccumulator {
        private int fetchedItems;
        private int totalItems;
        private int pageCount;

        private void update(PageFetchResult page) {
            if (page == null) {
                return;
            }
            fetchedItems += page.channels.size();
            if (page.pagination != null) {
                totalItems = Math.max(totalItems, page.pagination.getMaxPageItems());
                pageCount = Math.max(pageCount, page.pagination.getPageCount());
            }
        }
    }

    public record PageProgress(int fetchedItems, int totalItems, int pageNumber, int pageCount) {
    }

    private record PortalAddress(String scheme, String host, int port) {
        private String origin() {
            return scheme + "://" + host + (port > 0 ? ":" + port : "");
        }
    }

}
