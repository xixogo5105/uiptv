package com.uiptv.service.cache;

import com.uiptv.api.LoggerCallback;
import com.uiptv.application.StalkerCatalogueReader;
import com.uiptv.application.StalkerCatalogueReader.Page;
import com.uiptv.db.CategoryDb;
import com.uiptv.db.DatabaseAccessException;
import com.uiptv.model.Account;
import com.uiptv.model.Category;
import com.uiptv.model.CategoryType;
import com.uiptv.model.Channel;
import com.uiptv.service.CategoryService;
import com.uiptv.service.ChannelService;
import com.uiptv.service.HandshakeService;
import com.uiptv.util.AppLog;
import com.uiptv.util.FetchAPI;
import com.uiptv.util.HttpUtil;
import com.uiptv.util.ReloadRequestScope;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.StringReader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.stream.Collectors;
import org.json.JSONObject;

import static com.uiptv.model.Account.AccountAction.itv;
import static com.uiptv.model.Account.AccountAction.series;
import static com.uiptv.model.Account.AccountAction.vod;
import static com.uiptv.util.StringUtils.isBlank;
import static com.uiptv.util.StringUtils.isNotBlank;

public class StalkerPortalCacheReloader extends AbstractAccountCacheReloader {

    /**
     * Per-reload wall-clock budget. Reloaders are created per request by
     * {@link AccountCacheReloaderFactory}, so this field is scoped to a single account reload and
     * never shared across accounts.
     */
    private ReloadBudget budget = ReloadBudget.start();
    private long startNanos = System.nanoTime();
    private boolean sessionRetried;

    @Override
    public void reloadCache(Account account, LoggerCallback logger) {
        budget = ReloadBudget.start();
        startNanos = System.nanoTime();
        sessionRetried = false;

        boolean applyCategoryCensoring = shouldApplyCategoryCensoring(account);
        boolean applyChannelCensoring = shouldApplyChannelCensoring(account);
        HandshakeService.getInstance().connect(account);
        if (account.isNotConnected()) {
            String reason = account.getStalkerConnectionFailure();
            log(logger, "Handshake failed for: " + account.getAccountName());
            if (isNotBlank(reason)) log(logger, reason);
            return;
        }

        CensoringSummary summary = CensoringSummary.empty();
        if (account.getAction() == itv) {
            try {
                summary = reloadLive(account, logger, applyCategoryCensoring, applyChannelCensoring);
            } catch (PortalEndpointChanged _) {
                summary = reloadLive(account, logger, applyCategoryCensoring, applyChannelCensoring);
            }
            try {
                for (Account.AccountAction mode : List.of(vod, series)) {
                    account.setAction(mode);
                    if (budget.expired()) {
                        logBudgetExhausted(mode.name() + " cache", logger);
                    } else {
                        summary = summary.add(refreshMediaCategories(account, applyCategoryCensoring, logger));
                    }
                }
            } finally {
                account.setAction(itv);
            }
        } else if (account.getAction() == vod || account.getAction() == series) {
            summary = refreshMediaCategories(account, applyCategoryCensoring, logger);
        }
        logCensoringSummary(logger, summary);
    }

    private CensoringSummary refreshMediaCategories(Account account, boolean censor, LoggerCallback logger) {
        FetchAPI.FetchResult response = fetchCatalogue(getCategoryParams(account.getAction()), account,
                HttpUtil.RequestOptions.defaults());
        List<Category> raw = response == null || response.transportFailure() ? List.of()
                : CategoryService.getInstance().parseCompleteStalkerCategories(response.body());
        if (raw.isEmpty()) {
            log(logger, "No categories found. Keeping existing cache.");
            return CensoringSummary.empty();
        }

        List<Category> filtered = applyCategoryCensoring(raw, censor);
        List<Category> categories = normalizeCategoriesByTitle(filtered).categories();
        try {
            CategoryDb.get().replaceStalkerMediaCategories(account, categories);
        } catch (DatabaseAccessException e) {
            log(logger, "Global " + account.getAction().name().toUpperCase(Locale.ROOT)
                    + " category list failed: " + e.getMessage());
            return CensoringSummary.empty();
        }
        log(logger, "Found Categories " + categories.size());
        log(logger, categories.size() + " Categories & 0 Channels saved Successfully \u2713");
        return CensoringSummary.empty().addCategories(censoredItemCount(raw.size(), filtered.size(), censor));
    }

    private FetchAPI.FetchResult fetchCatalogue(Map<String, String> params, Account account, HttpUtil.RequestOptions options) {
        FetchAPI.FetchResult response = FetchAPI.fetchWithDiagnostics(params, account, options);
        if (response != null && HandshakeService.isCatalogueSessionRejected(response, account.getAction() == itv)
                && recoverSession(account)) {
            return FetchAPI.fetchWithDiagnostics(params, account, options);
        }
        return response;
    }

    private boolean recoverSession(Account account) {
        if (sessionRetried) return false;
        sessionRetried = true;
        String previousEndpoint = account.getServerPortalUrl();
        HandshakeService.getInstance().reconnectAfterCatalogueRejection(account);
        if (account.isConnected() && account.getAction() == itv
                && !Objects.equals(previousEndpoint, account.getServerPortalUrl())) {
            throw new PortalEndpointChanged();
        }
        return account.isConnected();
    }

    private static final class PortalEndpointChanged extends RuntimeException { }

    private CensoringSummary reloadLive(Account account, LoggerCallback logger,
                                        boolean applyCategoryCensoring, boolean applyChannelCensoring) {
        LiveCategories liveCategories = loadVisibleLiveCategories(account, logger, applyCategoryCensoring);
        if (liveCategories.stopReload()) {
            return liveCategories.summary();
        }

        List<Category> officialCategories = liveCategories.categories();
        Set<String> knownCategoryIds = categoryIds(liveCategories.categoryNormalization().categories());
        Set<String> visibleCategoryIds = categoryIds(officialCategories);
        // When categories had to be derived from the channel payload we already hold those
        // channels; reuse them instead of issuing a second get_all_channels round trip.
        List<Channel> prefetched = liveCategories.prefetchedChannels();
        List<Channel> rawChannels = (prefetched != null && !prefetched.isEmpty())
                ? prefetched
                : loadStalkerLiveChannels(account, liveCategories, visibleCategoryIds, logger);
        if (rawChannels.isEmpty()) {
            return liveCategories.summary();
        }

        CensoringSummary summary = liveCategories.summary();
        List<Channel> allChannels = applyChannelCensoring(rawChannels, applyChannelCensoring);

        if (liveCategories.derivedFromChannels()) {
            // Categories derived from tv_genre_id carry no title when the portal omits one, so
            // title-based category censoring cannot match them. Fall back to the channels: a
            // derived category whose channels were all removed by channel censoring is itself
            // censored and must not be published.
            DerivedCategoryCascade cascade = dropFullyCensoredDerivedCategories(officialCategories,
                    rawChannels, allChannels, liveCategories.categoryNormalization());
            officialCategories = cascade.categories();
            summary = summary.addCategories(cascade.removedCount());
            if (cascade.removedCount() > 0) {
                log(logger, "Removed " + cascade.removedCount()
                        + " derived categories whose channels were all filtered out");
            }
            if (officialCategories.isEmpty()) {
                logKeepingExistingCacheAfterFullCensoring(logger, "categories");
                return summary;
            }
            knownCategoryIds = categoryIds(officialCategories);
            visibleCategoryIds = categoryIds(officialCategories);
        }

        allChannels = retainChannelsForVisibleCategories(allChannels, knownCategoryIds, visibleCategoryIds,
                liveCategories.categoryNormalization().canonicalCategoryIdByOriginalId());
        summary = summary.addChannels(censoredItemCount(rawChannels.size(), allChannels.size(),
                applyCategoryCensoring || applyChannelCensoring));
        if (handleEmptyLiveChannels(account, officialCategories, rawChannels, allChannels,
                applyCategoryCensoring || applyChannelCensoring, logger)) {
            return summary;
        }

        saveStalkerLiveCache(account, officialCategories, allChannels, liveCategories.categoryNormalization(), logger);
        return summary;
    }

    /**
     * Removes derived categories whose every channel was removed by channel censoring.
     * <p>
     * A category is only a candidate when it had channels to begin with: a synthetic
     * Uncategorized entry is not present in any channel's {@code tv_genre_id} and must survive.
     */
    private DerivedCategoryCascade dropFullyCensoredDerivedCategories(List<Category> categories,
                                                                     List<Channel> rawChannels,
                                                                     List<Channel> survivingChannels,
                                                                     CategoryNormalization normalization) {
        if (categories == null || categories.isEmpty()) {
            return new DerivedCategoryCascade(categories == null ? List.of() : categories, 0);
        }

        Set<String> categoryIdsBefore = collectCategoryIds(rawChannels, normalization);
        Set<String> categoryIdsAfter = collectCategoryIds(survivingChannels, normalization);

        List<Category> kept = new ArrayList<>();
        int removed = 0;
        for (Category category : categories) {
            if (category != null) {
                String categoryId = canonicalCategoryId(category.getCategoryId(),
                        normalization.canonicalCategoryIdByOriginalId());
                boolean hadChannels = categoryIdsBefore.contains(categoryId);
                boolean hasChannels = categoryIdsAfter.contains(categoryId);
                if (hadChannels && !hasChannels) {
                    removed++;
                } else {
                    kept.add(category);
                }
            }
        }
        return new DerivedCategoryCascade(kept, removed);
    }

    private Set<String> collectCategoryIds(List<Channel> channels, CategoryNormalization normalization) {
        Set<String> ids = new HashSet<>();
        if (channels == null) {
            return ids;
        }
        for (Channel channel : channels) {
            if (channel == null) {
                continue;
            }
            String categoryId = canonicalCategoryId(channel.getCategoryId(),
                    normalization.canonicalCategoryIdByOriginalId());
            if (isNotBlank(categoryId)) {
                ids.add(categoryId);
            }
        }
        return ids;
    }

    private LiveCategories loadVisibleLiveCategories(Account account, LoggerCallback logger, boolean applyCategoryCensoring) {
        List<Category> rawCategories = loadOfficialLiveCategories(account, logger);
        List<Channel> prefetchedChannels = null;
        boolean derivedFromChannels = false;

        if (rawCategories.isEmpty()) {
            // get_genres returned nothing usable. Stalker's get_all_channels still carries a
            // tv_genre_id on every channel, so the category list can be derived from the channel
            // payload rather than aborting the whole live reload and leaving the cache empty.
            log(logger, "get_genres returned no categories. Deriving categories from get_all_channels...");
            prefetchedChannels = parseGlobalLiveChannels(account, logger);
            List<Category> derived = deriveCategoriesFromChannels(prefetchedChannels);
            if (derived.isEmpty()) {
                if (prefetchedChannels.isEmpty()) {
                    log(logger, "No categories found. Keeping existing cache.");
                    return LiveCategories.stop(rawCategories, normalizeCategoriesByTitle(rawCategories),
                            List.of(), CensoringSummary.empty(), null, false);
                }
                // The portal names no genres at all. Publishing raw provider ids is not acceptable,
                // so keep every channel under a single Uncategorized category rather than
                // discarding a fetch that already succeeded.
                log(logger, "Portal returned no category names. Grouping " + prefetchedChannels.size()
                        + " channels under " + UNCATEGORIZED_NAME + ".");
                derived = List.of(new Category(UNCATEGORIZED_ID, UNCATEGORIZED_NAME, null, false, 0));
            } else {
                int unnamed = countUnnamedGenreIds(prefetchedChannels, derived);
                if (unnamed > 0) {
                    log(logger, unnamed + " genre ids had no category name; their channels will be grouped as "
                            + UNCATEGORIZED_NAME);
                }
            }
            log(logger, "Derived " + derived.size() + " categories from " + prefetchedChannels.size() + " channels");
            rawCategories = derived;
            derivedFromChannels = true;
        }

        CategoryNormalization categoryNormalization = normalizeCategoriesByTitle(rawCategories);
        List<Category> allCategories = categoryNormalization.categories();
        CensoringSummary summary = CensoringSummary.empty();
        if (allCategories.isEmpty()) {
            log(logger, "No categories found. Keeping existing cache.");
            return LiveCategories.stop(rawCategories, categoryNormalization, List.of(), summary,
                    prefetchedChannels, derivedFromChannels);
        }

        List<Category> categories = applyCategoryCensoring(allCategories, applyCategoryCensoring);
        summary = summary.addCategories(censoredItemCount(allCategories.size(), categories.size(), applyCategoryCensoring));
        if (categories.isEmpty()) {
            handleEmptyLiveCategories(account, allCategories.size(), categories, applyCategoryCensoring, logger);
            return LiveCategories.stop(rawCategories, categoryNormalization, categories, summary,
                    prefetchedChannels, derivedFromChannels);
        }
        log(logger, "Found Categories " + categories.size());
        return LiveCategories.continueWith(rawCategories, categoryNormalization, categories, summary,
                prefetchedChannels, derivedFromChannels);
    }

    /**
     * Builds categories from the distinct {@code tv_genre_id} values present in a
     * {@code get_all_channels} payload.
     * <p>
     * Only genre ids the portal actually names are published as categories. A genre id with no
     * resolvable name is deliberately skipped rather than shown as a raw provider id; its channels
     * then fall through the normal orphan path and land in the Uncategorized category, so no
     * channel is lost and the category list stays readable.
     */
    private List<Category> deriveCategoriesFromChannels(List<Channel> channels) {
        if (channels == null || channels.isEmpty()) {
            return List.of();
        }
        Map<String, String> titleByGenreId = new LinkedHashMap<>();
        channels.stream()
                .filter(channel -> channel != null && isNotBlank(channel.getCategoryId()))
                .forEach(channel -> {
                    String title = resolveGenreTitle(channel);
                    if (isNotBlank(title)) {
                        titleByGenreId.putIfAbsent(channel.getCategoryId().trim(), title.trim());
                    }
                });
        return titleByGenreId.entrySet().stream()
                .map(entry -> new Category(entry.getKey(), entry.getValue(), null, false, 0))
                .toList();
    }

    private String resolveGenreTitle(Channel channel) {
        for (String key : List.of("category", "category_name", "genre", "genre_name", "tv_genre")) {
            String title = genreTitleFromChannelJson(channel, key);
            if (isNotBlank(title)) {
                return title;
            }
        }
        return null;
    }

    private String genreTitleFromChannelJson(Channel channel, String key) {
        if (channel == null || isBlank(channel.getExtraJson())) {
            return null;
        }
        try {
            Object value = new JSONObject(channel.getExtraJson()).opt(key);
            if (value == null || JSONObject.NULL.equals(value)) {
                return null;
            }
            String text = String.valueOf(value).trim();
            return text.isEmpty() || "null".equalsIgnoreCase(text) ? null : text;
        } catch (Exception _) {
            return null;
        }
    }

    /** Counts distinct genre ids seen in the channel payload that produced no named category. */
    private int countUnnamedGenreIds(List<Channel> channels, List<Category> derived) {
        if (channels == null || channels.isEmpty()) {
            return 0;
        }
        Set<String> named = derived.stream()
                .filter(category -> category != null && isNotBlank(category.getCategoryId()))
                .map(category -> category.getCategoryId().trim())
                .collect(java.util.stream.Collectors.toSet());
        return (int) channels.stream()
                .filter(channel -> channel != null && isNotBlank(channel.getCategoryId()))
                .map(channel -> channel.getCategoryId().trim())
                .distinct()
                .filter(genreId -> !named.contains(genreId))
                .count();
    }

    private void handleEmptyLiveCategories(Account account, int rawCategoryCount, List<Category> categories,
                                           boolean applyCategoryCensoring, LoggerCallback logger) {
        if (wasEverythingRemovedByActiveCensoring(rawCategoryCount, categories.size(), applyCategoryCensoring)) {
            logKeepingExistingCacheAfterFullCensoring(logger, "categories");
            return;
        }
        log(logger, "Found Categories 0");
        saveLiveCacheWithNoChannels(account, categories, logger,
                "All categories removed by active censoring. Clearing existing cache.");
    }

    private List<Channel> loadStalkerLiveChannels(Account account, LiveCategories liveCategories,
                                                  Set<String> visibleCategoryIds, LoggerCallback logger) {
        List<Channel> channels = parseGlobalLiveChannels(account, logger);
        if (!channels.isEmpty()) return channels;
        log(logger, "Global Stalker lookup failed. Trying category pages.");
        Map<String, Channel> collected = new LinkedHashMap<>();
        for (Category category : liveCategories.rawCategories()) {
            String canonical = canonicalCategoryId(category.getCategoryId(),
                    liveCategories.categoryNormalization().canonicalCategoryIdByOriginalId());
            if (isBlank(category.getCategoryId()) || !visibleCategoryIds.contains(canonical)) continue;
            for (Channel channel : fetchCategoryPages(account, category.getCategoryId())) {
                channel.setCategoryId(canonical);
                collected.putIfAbsent(normalizeCaseInsensitiveKey(channel.getChannelId()), channel);
            }
        }
        if (collected.isEmpty()) throw new IllegalStateException("No usable Stalker channels; keeping existing cache.");
        return new ArrayList<>(collected.values());
    }

    private List<Channel> fetchCategoryPages(Account account, String categoryId) {
        Map<String, Channel> channels = new LinkedHashMap<>();
        long expected = -1;
        for (int page = 0; ; page++) {
            ReloadRequestScope.checkCurrent();
            if (budget.expired()) throw new IllegalStateException("Category fetch time limit reached; keeping existing cache.");
            CategoryPage pageData = readCategoryPage(account, categoryId, page);
            expected = pageData.expected() >= 0 ? pageData.expected() : expected;
            List<Channel> rows = pageData.channels();
            int before = channels.size();
            for (Channel channel : rows) channels.putIfAbsent(normalizeCaseInsensitiveKey(channel.getChannelId()), channel);
            CategoryPageResult completed = categoryPageResult(page, expected, rows, channels, before);
            if (completed.complete()) return completed.channels();
        }
    }

    private record CategoryPageResult(List<Channel> channels, boolean complete) { }

    private CategoryPageResult categoryPageResult(int page, long expected, List<Channel> rows,
                                                  Map<String, Channel> channels, int before) {
        if (expected >= 0 && channels.size() >= expected) return new CategoryPageResult(new ArrayList<>(channels.values()), true);
        if (rows.isEmpty()) {
            if (page == 0 && expected != 0) return new CategoryPageResult(List.of(), false); // Some portals start at page one.
            if (expected > channels.size()) throw new IllegalStateException("Incomplete Stalker category; keeping existing cache.");
            return new CategoryPageResult(new ArrayList<>(channels.values()), true);
        }
        // Portals often treat p=0 as p=1. Allow that alias once, but reject an endless repeated page.
        if (channels.size() == before && page != 1) {
            throw new IllegalStateException("Stalker pagination stopped advancing; keeping existing cache.");
        }
        return new CategoryPageResult(List.of(), false);
    }

    private record CategoryPage(List<Channel> channels, long expected) { }

    private CategoryPage readCategoryPage(Account account, String categoryId, int page) {
        FetchAPI.FetchResult result = fetchCatalogue(
                ChannelService.getChannelOrSeriesParams(categoryId, page, itv, null, null), account,
                HttpUtil.RequestOptions.defaults());
        if (result.transportFailure() || isBlank(result.body())) {
            throw new IllegalStateException("Stalker category page failed; keeping existing cache.");
        }
        JSONObject root = new JSONObject(result.body());
        JSONObject payload = root.optJSONObject("js", root);
        if (payload.optJSONArray("data") == null) {
            throw new IllegalStateException("Invalid Stalker category page; keeping existing cache.");
        }
        org.json.JSONArray data = payload.getJSONArray("data");
        List<Channel> channels = java.util.stream.IntStream.range(0, data.length())
                .mapToObj(index -> ChannelService.getInstance().parseItvChannel(data.getJSONObject(index)))
                .toList();
        return new CategoryPage(channels, payload.optLong("total_items", -1));
    }

    private boolean handleEmptyLiveChannels(Account account, List<Category> categories, List<Channel> rawChannels,
                                            List<Channel> allChannels, boolean applyCensoring, LoggerCallback logger) {
        if (!allChannels.isEmpty()) {
            return false;
        }
        if (wasEverythingRemovedByActiveCensoring(rawChannels.size(), allChannels.size(), applyCensoring)) {
            logKeepingExistingCacheAfterFullCensoring(logger, "channels");
        } else {
            saveLiveCacheWithNoChannels(account, categories, logger,
                    "All channels removed by active censoring. Clearing existing cache.");
        }
        return true;
    }

    private void saveStalkerLiveCache(Account account, List<Category> officialCategories, List<Channel> allChannels,
                                      CategoryNormalization categoryNormalization, LoggerCallback logger) {
        ChannelGrouping grouping = groupChannelsByCategory(allChannels, officialCategories,
                categoryNormalization.canonicalCategoryIdByOriginalId());
        log(logger, "Found Channels " + allChannels.size() + ". Found " + grouping.orphanedChannels.size() + " Orphaned channels.");

        List<Category> categories = categoriesWithUncategorizedIfNeeded(officialCategories, grouping.orphanedChannels);
        if (!grouping.orphanedChannels.isEmpty()) {
            categories.stream().filter(this::isUncategorizedCategory).findFirst().ifPresent(category ->
                    grouping.matchedChannelsByCatId.computeIfAbsent(category.getCategoryId(), _ -> new ArrayList<>())
                            .addAll(grouping.orphanedChannels));
        }
        int saved = CategoryDb.get().replaceStalkerLiveCache(account, categories, grouping.matchedChannelsByCatId);
        log(logger, categories.size() + " Categories & " + saved + " Channels saved Successfully \u2713");
    }

    private void saveLiveCacheWithNoChannels(Account account, List<Category> categories, LoggerCallback logger, String reason) {
        log(logger, reason);
        CategoryDb.get().replaceStalkerLiveCache(account, categories == null ? List.of() : categories, Map.of());
        log(logger, "Found Channels 0. Found 0 Orphaned channels.");
        log(logger, (categories == null ? 0 : categories.size()) + " Categories & 0 Channels saved Successfully \u2713");
    }

    @SuppressWarnings("java:S2093")
    private List<Channel> fetchAllStalkerChannels(Account account, LoggerCallback logger) {
        List<Map<String, String>> attempts = List.of(
                getAllChannelsParams(null, null),
                getAllChannelsParams(0, 99999),
                getAllChannelsParams(1, 99999)
        );

        for (Map<String, String> params : attempts) {
            if (budget.expired()) {
                logBudgetExhausted("get_all_channels", logger);
                return Collections.emptyList();
            }
            FetchAttempt attempt = fetchStalkerAttempt(account, params, logger);
            if (attempt.stop()) return Collections.emptyList();
            if (attempt.page() != null && !attempt.page().channels().isEmpty()) {
                Page first = attempt.page();
                if (!first.explicitlyPaged()) return first.channels();
                log(logger, "Bulk Stalker response is paged. Fetching the remaining pages.");
                return loadRemainingBulkPages(account, first, logger);
            }
        }
        return Collections.emptyList();
    }

    private List<Channel> loadRemainingBulkPages(Account account, Page first, LoggerCallback logger) {
        Map<String, Channel> channels = new LinkedHashMap<>();
        first.channels().forEach(channel -> channels.putIfAbsent(channel.getChannelId(), channel));
        // A non-first page in the default response cannot establish a full snapshot.
        if (first.pageNumber() > 1 || first.pageSize() <= 0 || first.pageSize() > Integer.MAX_VALUE) return List.of();
        long page = first.pageNumber() < 0 ? 2 : first.pageNumber() + 1;
        while (channels.size() < first.totalItems() && !budget.expired() && page <= Integer.MAX_VALUE) {
            FetchAttempt attempt = fetchStalkerAttempt(account, getAllChannelsParams((int) page, (int) first.pageSize()), logger);
            Page next = attempt.page();
            if (next == null || next.channels().isEmpty()
                    || (next.pageNumber() >= 0 && next.pageNumber() != page)
                    || (next.totalItems() >= 0 && next.totalItems() != first.totalItems())) break;
            int before = channels.size();
            next.channels().forEach(channel -> channels.putIfAbsent(channel.getChannelId(), channel));
            if (channels.size() == before) break;
            page++;
        }
        if (channels.size() != first.totalItems()) {
            log(logger, "Bulk Stalker pagination did not produce a complete catalogue.");
            return List.of();
        }
        return new ArrayList<>(channels.values());
    }

    private record FetchAttempt(Page page, boolean stop, boolean sessionRejected) {
        FetchAttempt(Page page, boolean stop) {
            this(page, stop, false);
        }
    }

    private FetchAttempt fetchStalkerAttempt(Account account, Map<String, String> params, LoggerCallback logger) {
        FetchAPI.FetchResult result = fetchCatalogue(params, account, HttpUtil.RequestOptions.streamingCatalogue());
        if (result.transportFailure()) {
            logTransportFailure("get_all_channels", result, logger);
            return new FetchAttempt(null, result.statusCode() < 0);
        }
        if (result.catalogueStream() == null) return parseCatalogueJson(result.body());
        FetchAttempt attempt = readCatalogueStream(result.catalogueStream(), logger);
        if (attempt.sessionRejected() && recoverSession(account)) return fetchStalkerAttempt(account, params, logger);
        return attempt;
    }

    private FetchAttempt readCatalogueStream(HttpUtil.StreamResult stream, LoggerCallback logger) {
        boolean complete = false;
        try (stream) {
            BufferedReader reader = new BufferedReader(new InputStreamReader(stream.bodyStream(), StandardCharsets.UTF_8));
            if (isPlainTextAuthRefusal(reader)) return new FetchAttempt(null, false, true);
            Page page = new StalkerCatalogueReader().readPage(reader);
            complete = true;
            return new FetchAttempt(page, false);
        } catch (Exception failure) {
            ReloadRequestScope.checkCurrent();
            log(logger, "Unable to read bulk channel response: " + failure.getMessage());
            return new FetchAttempt(null, false);
        } finally {
            try { if (complete) stream.close(); else stream.abort(); }
            catch (IOException _) { /* The original failure is the actionable result. */ }
        }
    }

    private boolean isPlainTextAuthRefusal(BufferedReader reader) throws IOException {
        int limit = 64;
        reader.mark(limit + 1);
        StringBuilder text = new StringBuilder();
        while (text.length() < limit) {
            int next = reader.read();
            if (next == -1) break;
            if (text.isEmpty() && Character.isWhitespace(next)) {
                text.append((char) next);
                continue;
            }
            if (next == '{' || next == '<' || next == '[') break;
            if (next == '\n' && !text.toString().isBlank()) break;
            text.append((char) next);
        }
        reader.reset();
        return HandshakeService.isPlainTextAuthRefusal(text.toString());
    }

    private FetchAttempt parseCatalogueJson(String json) {
        if (isBlank(json)) return new FetchAttempt(null, false);
        try {
            return new FetchAttempt(new StalkerCatalogueReader().readPage(new StringReader(json)), false);
        } catch (Exception _) {
            ReloadRequestScope.checkCurrent();
            return new FetchAttempt(null, false);
        }
    }

    private void logBudgetExhausted(String operation, LoggerCallback logger) {
        log(logger, "Reload time budget exhausted during " + operation
                + " after " + elapsedSeconds() + "s. Stopping this account and keeping the existing cache.");
    }

    private long elapsedSeconds() {
        return Math.max(0, (System.nanoTime() - startNanos) / 1_000_000_000L);
    }

    private void logTransportFailure(String operation, FetchAPI.FetchResult result, LoggerCallback logger) {
        String message = "Stalker " + operation + " request failed (status=" + result.statusCode() + "): "
                + result.failureReason()
                + (isNotBlank(result.endpoint()) ? " [" + com.uiptv.util.HttpUtil.sanitizeUrlForLog(result.endpoint()) + "]" : "");
        // Surface in the per-account reload panel as well as the global log: "no channels loaded"
        // is otherwise indistinguishable from a provider that is simply empty or unreachable.
        log(logger, message);
        AppLog.addWarningLog(StalkerPortalCacheReloader.class, message);
    }

    private List<Category> loadOfficialLiveCategories(Account account, LoggerCallback logger) {
        FetchAPI.FetchResult result = fetchCatalogue(getCategoryParams(account.getAction()), account,
                HttpUtil.RequestOptions.defaults());
        if (result.transportFailure()) {
            logTransportFailure("get_genres", result, logger);
        }
        String jsonCategories = result.body();
        return CategoryService.getInstance().parseCategories(jsonCategories, false).stream()
                .filter(c -> !CategoryType.ALL.displayName().equalsIgnoreCase(c.getTitle()))
                .toList();
    }

    private List<Channel> parseGlobalLiveChannels(Account account, LoggerCallback logger) {
        try {
            return fetchAllStalkerChannels(account, logger);
        } catch (ReloadRequestScope.LimitExceeded | PortalEndpointChanged e) {
            throw e;
        } catch (Exception _) {
            log(logger, "Bulk Stalker lookup unavailable. Trying category pages.");
            return Collections.emptyList();
        }
    }

    private ChannelGrouping groupChannelsByCategory(List<Channel> allChannels, List<Category> officialCategories,
                                                    Map<String, String> canonicalCategoryIdByOriginalId) {
        Map<String, Category> officialCategoryMap = officialCategories.stream()
                .collect(Collectors.toMap(Category::getCategoryId, c -> c, (c1, c2) -> c1));
        Map<String, List<Channel>> matchedChannelsByCatId = new HashMap<>();
        List<Channel> orphanedChannels = new ArrayList<>();
        for (Channel channel : allChannels) {
            String categoryId = canonicalCategoryId(channel.getCategoryId(), canonicalCategoryIdByOriginalId);
            if (isNotBlank(categoryId) && officialCategoryMap.containsKey(categoryId)) {
                matchedChannelsByCatId.computeIfAbsent(categoryId, k -> new ArrayList<>()).add(channel);
            } else {
                orphanedChannels.add(channel);
            }
        }
        return new ChannelGrouping(matchedChannelsByCatId, orphanedChannels);
    }

    private List<Category> categoriesWithUncategorizedIfNeeded(List<Category> officialCategories, List<Channel> orphanedChannels) {
        List<Category> categoriesToSave = new ArrayList<>(officialCategories);
        if (!orphanedChannels.isEmpty() && officialCategories.stream().noneMatch(this::isUncategorizedCategory)) {
            categoriesToSave.add(new Category(UNCATEGORIZED_ID, UNCATEGORIZED_NAME, null, false, 0));
        }
        return categoriesToSave;
    }

    private boolean isUncategorizedCategory(Category category) {
        return UNCATEGORIZED_ID.equals(category.getCategoryId()) || UNCATEGORIZED_NAME.equalsIgnoreCase(category.getTitle());
    }

    private record ChannelGrouping(Map<String, List<Channel>> matchedChannelsByCatId, List<Channel> orphanedChannels) {
    }

    private record LiveCategories(List<Category> rawCategories,
                                  CategoryNormalization categoryNormalization,
                                  List<Category> categories,
                                  CensoringSummary summary,
                                  boolean stopReload,
                                  List<Channel> prefetchedChannels,
                                  boolean derivedFromChannels) {
        static LiveCategories stop(List<Category> rawCategories, CategoryNormalization categoryNormalization,
                                   List<Category> categories, CensoringSummary summary,
                                   List<Channel> prefetchedChannels, boolean derivedFromChannels) {
            return new LiveCategories(rawCategories, categoryNormalization, categories, summary, true,
                    prefetchedChannels, derivedFromChannels);
        }

        static LiveCategories continueWith(List<Category> rawCategories, CategoryNormalization categoryNormalization,
                                           List<Category> categories, CensoringSummary summary,
                                           List<Channel> prefetchedChannels, boolean derivedFromChannels) {
            return new LiveCategories(rawCategories, categoryNormalization, categories, summary, false,
                    prefetchedChannels, derivedFromChannels);
        }
    }

    private record DerivedCategoryCascade(List<Category> categories, int removedCount) {
    }
}
