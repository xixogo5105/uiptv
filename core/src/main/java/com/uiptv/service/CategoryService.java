package com.uiptv.service;

import com.uiptv.api.LoggerCallback;
import com.uiptv.db.CategoryDb;
import com.uiptv.db.SeriesCategoryDb;
import com.uiptv.db.VodCategoryDb;
import com.uiptv.model.Account;
import com.uiptv.model.Category;
import com.uiptv.model.CategoryType;
import com.uiptv.shared.PlaylistEntry;
import com.uiptv.util.AppLog;
import com.uiptv.util.AccountType;
import com.uiptv.util.FetchAPI;
import com.uiptv.util.ServerUtils;
import com.uiptv.service.cache.M3uCacheReloader;
import com.uiptv.util.XtremeApiParser;
import org.json.JSONArray;
import org.json.JSONObject;

import java.util.*;

import static com.uiptv.model.Account.AccountAction.itv;
import static com.uiptv.model.Account.AccountAction.series;
import static com.uiptv.model.Account.AccountAction.vod;
import static com.uiptv.model.Account.NOT_LIVE_TV_CHANNELS;
import static com.uiptv.util.AccountType.*;
import static com.uiptv.util.FetchAPI.nullSafeBoolean;
import static com.uiptv.util.FetchAPI.nullSafeInteger;
import static com.uiptv.util.M3U8Parser.parsePathCategory;
import static com.uiptv.util.M3U8Parser.parseSourceCategory;

public class CategoryService {
    private static final String LIVE_CATEGORY_ID_PREFIX = "live:";
    private final ContentFilterService contentFilterService;

    private CategoryService() {
        this.contentFilterService = ContentFilterService.getInstance();
    }

    private static class SingletonHelper {
        private static final CategoryService INSTANCE = new CategoryService();
    }

    public static CategoryService getInstance() {
        return SingletonHelper.INSTANCE;
    }

    private static Map<String, String> getCategoryParams(Account.AccountAction accountAction) {
        final Map<String, String> params = new HashMap<>();
        params.put("JsHttpRequest", System.currentTimeMillis() + "-xml");
        params.put("type", accountAction.name());
        params.put("action", accountAction == itv ? "get_genres" : "get_categories");
        return params;
    }

    public List<Category> get(Account account) {
        return get(account, true);
    }

    public List<Category> getCached(Account account) {
        if (account == null) {
            return Collections.emptyList();
        }
        if (!account.isCacheEnabled()) {
            return Collections.emptyList();
        }
        if (account.getAction() == vod) {
            return VodCategoryDb.get().getCategories(account);
        }
        if (account.getAction() == series) {
            return SeriesCategoryDb.get().getCategories(account);
        }
        return CategoryDb.get().getCategories(account);
    }

    public List<Category> get(Account account, boolean censor) {
        return get(account, censor, null);
    }

    public List<Category> get(Account account, boolean censor, LoggerCallback logger) {
        if (account == null) {
            return Collections.emptyList();
        }
        censor = censor && account.isParentalLock();
        if (!account.isCacheEnabled()) {
            return getUncachedCategories(account, censor, logger);
        }
        if (usesVodSeriesCategoryCache(account)) {
            return getVodSeriesCategories(account, censor, logger);
        }
        if (NOT_LIVE_TV_CHANNELS.contains(account.getAction())) {
            return getCachedNonLiveCategories(account, censor, logger);
        }
        return getCachedLiveCategories(account, censor, logger);
    }

    private List<Category> getUncachedCategories(Account account, boolean censor, LoggerCallback logger) {
        List<Category> categories = account.getType() == M3U8_LOCAL || account.getType() == M3U8_URL
                ? new M3uCacheReloader().loadLiveCategories(account, logger)
                : fetchCategoriesFromBackend(account, logger);
        List<Category> visible = maybeFilterCategories(categories, censor);
        assignLiveCategoryIds(account, visible);
        return visible;
    }

    private List<Category> getCachedNonLiveCategories(Account account, boolean censor, LoggerCallback logger) {
        if (account.getType() == STALKER_PORTAL || account.getType() == XTREME_API) {
            List<Category> cached = CategoryDb.get().getCategories(account);
            if (!cached.isEmpty()) {
                log(logger, "Loaded categories from local cache.");
                return maybeFilterCategories(cached, censor);
            }
            log(logger, "No cached categories found. Fetching from portal/provider...");
            List<Category> fetched = fetchCategoriesFromBackend(account, logger);
            if (!fetched.isEmpty()) {
                CategoryDb.get().saveAll(fetched, account);
                log(logger, "Saved " + fetched.size() + " categories to local cache.");
            }
            return maybeFilterCategories(fetched, censor);
        }
        hardReloadCategories(account, logger);
        return maybeFilterCategories(CategoryDb.get().getCategories(account), censor);
    }

    private List<Category> getCachedLiveCategories(Account account, boolean censor, LoggerCallback logger) {
        List<Category> cached = CategoryDb.get().getCategories(account);
        if (cached.isEmpty() || account.getAction() != itv) {
            hardReloadCategories(account, logger);
            cached = CategoryDb.get().getCategories(account);
        }
        return maybeFilterCategories(cached, censor);
    }

    private void assignLiveCategoryIds(Account account, List<Category> categories) {
        if (categories == null) {
            return;
        }
        for (Category category : categories) {
            assignLiveCategoryId(account, category);
        }
    }

    private void assignLiveCategoryId(Account account, Category category) {
        if (category == null) {
            return;
        }
        category.setAccountId(account.getDbId());
        category.setAccountType(account.getType() == null ? "" : account.getType().name());
        if (CategoryType.isAll(category.getTitle())) {
            category.setDbId(CategoryType.ALL.identifier());
            return;
        }
        // M3U catalogues are grouped by the playlist's group title. Its entry ID is
        // usually a channel tvg-id, so it cannot be used to fetch a category's items.
        String providerId = account.getType() == M3U8_LOCAL || account.getType() == M3U8_URL
                ? category.getTitle() : category.getCategoryId();
        if (providerId == null || providerId.isBlank()) {
            providerId = category.getTitle() == null ? "" : category.getTitle();
        }
        category.setDbId(LIVE_CATEGORY_ID_PREFIX + (account.getDbId() == null ? "" : account.getDbId()) + ":" + providerId);
    }

    private boolean usesVodSeriesCategoryCache(Account account) {
        Objects.requireNonNull(account, "account");
        AccountType type = account.getType();
        // account.getType() has default STALKER_PORTAL but could be null. Explicit null check.
        if (type == null) {
            return false;
        }
        return (account.getAction() == vod || account.getAction() == series)
                && (type == STALKER_PORTAL || type == XTREME_API);
    }

    private List<Category> getVodSeriesCategories(Account account, boolean censor, LoggerCallback logger) {
        List<Category> cached = getVodSeriesCachedCategories(account);
        if (!cached.isEmpty() && isVodSeriesCategoriesFresh(account)) {
            log(logger, "Loaded categories from local cache.");
            return maybeFilterCategories(cached, censor);
        }
        log(logger, "No fresh cached categories found. Fetching from portal/provider...");
        List<Category> fetched = fetchCategoriesFromSource(account);
        if (!fetched.isEmpty()) {
            saveVodSeriesCategories(account, fetched);
            log(logger, "Saved " + fetched.size() + " categories to local VOD/Series cache.");
            List<Category> stored = getVodSeriesCachedCategories(account);
            return maybeFilterCategories(stored.isEmpty() ? fetched : stored, censor);
        }
        return maybeFilterCategories(cached, censor);
    }

    private List<Category> fetchCategoriesFromSource(Account account) {
        List<Category> categories = new ArrayList<>();
        try {
            if (account.getType() == AccountType.XTREME_API) {
                categories.addAll(xtremeAPICategories(account));
            } else {
                List<Category> s = stalkerPortalCategories(account, null);
                if (s != null && !s.isEmpty()) categories.addAll(s);
            }
        } catch (Exception e) {
            com.uiptv.util.AppLog.addWarningLog(CategoryService.class, "Network Error: " + e.getMessage());
        }
        return categories;
    }

    private List<Category> getVodSeriesCachedCategories(Account account) {
        if (account.getAction() == vod) {
            return VodCategoryDb.get().getCategories(account);
        }
        if (account.getAction() == series) {
            return SeriesCategoryDb.get().getCategories(account);
        }
        return Collections.emptyList();
    }

    private boolean isVodSeriesCategoriesFresh(Account account) {
        long cacheTtlMs = ConfigurationService.getInstance().getCacheExpiryMs();
        if (account.getAction() == vod) {
            return VodCategoryDb.get().isFresh(account, cacheTtlMs);
        }
        if (account.getAction() == series) {
            return SeriesCategoryDb.get().isFresh(account, cacheTtlMs);
        }
        return false;
    }

    private void saveVodSeriesCategories(Account account, List<Category> categories) {
        if (account.getAction() == vod) {
            VodCategoryDb.get().saveAll(categories, account);
        } else if (account.getAction() == series) {
            SeriesCategoryDb.get().saveAll(categories, account);
        }
    }

    private void hardReloadCategories(Account account, LoggerCallback logger) {
        List<Category> categories = fetchCategoriesFromBackend(account, logger);
        CategoryDb.get().saveAll(categories, account);
    }

    private List<Category> fetchCategoriesFromBackend(Account account, LoggerCallback logger) {
        List<Category> categories = new ArrayList<>();
        try {
            if (Objects.requireNonNull(account.getType()) == AccountType.M3U8_LOCAL || account.getType() == M3U8_URL) {
                categories.addAll(m3u8Categories(account));
            } else if (account.getType() == AccountType.XTREME_API) {
                log(logger, "Fetching categories from Xtreme API...");
                categories.addAll(xtremeAPICategories(account));
            } else {
                log(logger, "Fetching categories from Stalker Portal...");
                List<Category> s = stalkerPortalCategories(account, logger);
                if (s != null && !s.isEmpty()) categories.addAll(s);
            }
        } catch (Exception e) {
            com.uiptv.util.AppLog.addWarningLog(CategoryService.class, "Network Error: " + e.getMessage());
            log(logger, "Network error while loading categories: " + e.getMessage());
        }
        return categories;
    }

    private List<Category> xtremeAPICategories(Account account) {
        return XtremeApiParser.parseCategories(account);
    }

    private List<Category> m3u8Categories(Account account) {
        Set<Category> categories = new LinkedHashSet<>();
        Set<PlaylistEntry> m3uEntries = account.getType() == M3U8_URL ? parseSourceCategory(account.getM3u8Path()) : parsePathCategory(account.getM3u8Path());
        m3uEntries.forEach(entry -> {
            Category c = new Category(entry.getId(), entry.getGroupTitle(), entry.getGroupTitle(), false, 0);
            categories.add(c);
        });
        return categories.stream().toList();
    }

    private List<Category> stalkerPortalCategories(Account account, LoggerCallback logger) {
        log(logger, "Performing portal handshake...");
        HandshakeService.getInstance().connect(account);
        if (account.isNotConnected()) {
            log(logger, "Handshake failed.");
            return List.of();
        }
        log(logger, "Handshake successful. Loading categories...");
        String jsonResponse = FetchAPI.fetch(getCategoryParams(account.getAction()), account);
        return parseCategories(jsonResponse, false);
    }

    public String readToJson(Account account) {
        return ServerUtils.objectToJson(get(account));
    }

    public List<Category> parseCategories(String json, boolean censor) {
        return parseCategories(json, censor, false);
    }

    public List<Category> parseCompleteStalkerCategories(String json) {
        return parseCategories(json, false, true);
    }

    private List<Category> parseCategories(String json, boolean censor, boolean requireComplete) {
        List<Category> categoryList = new ArrayList<>();
        try {
            JSONObject root = new JSONObject(json);
            JSONObject envelope = root.optJSONObject("js");
            if (requireComplete && (!root.isNull("error") || (envelope != null && !envelope.isNull("error")))) {
                return List.of();
            }
            JSONArray list = envelope == null ? root.getJSONArray("js") : envelope.getJSONArray("data");
            for (int i = 0; i < list.length(); i++) {
                JSONObject jsonCategory = list.getJSONObject(i);
                if (jsonCategory.isNull("id")) throw new org.json.JSONException("Missing Stalker category id");
                Category category = new Category(String.valueOf(jsonCategory.get("id")), jsonCategory.getString("title"), jsonCategory.optString("alias"), nullSafeBoolean(jsonCategory, "active_sub"), nullSafeInteger(jsonCategory, "censored"));
                category.setExtraJson(jsonCategory.toString());
                categoryList.add(category);
            }
        } catch (Exception e) {
            AppLog.addErrorLog(CategoryService.class, "Error while processing response data" + e.getMessage());
            if (requireComplete) return List.of();
        }
        return maybeFilterCategories(categoryList, censor);
    }

    private List<Category> maybeFilterCategories(List<Category> categories, boolean applyFilter) {
        List<Category> normalized = normalizeAllAndUncategorized(categories);
        return applyFilter ? contentFilterService.filterCategories(normalized) : normalized;
    }

    private List<Category> normalizeAllAndUncategorized(List<Category> categories) {
        if (categories == null || categories.isEmpty() || categories.size() != 2) {
            return categories;
        }
        boolean hasAll = categories.stream().anyMatch(c -> titleEquals(c, CategoryType.ALL.displayName()));
        boolean hasUncategorized = categories.stream().anyMatch(c -> titleEquals(c, CategoryType.UNCATEGORIZED.displayName()));
        if (!hasAll || !hasUncategorized) {
            return categories;
        }
        return categories.stream()
                .filter(c -> !titleEquals(c, CategoryType.UNCATEGORIZED.displayName()))
                .toList();
    }

    private boolean titleEquals(Category category, String value) {
        if (category == null || category.getTitle() == null || value == null) {
            return false;
        }
        return category.getTitle().trim().equalsIgnoreCase(value.trim());
    }

    private void log(LoggerCallback logger, String message) {
        if (logger != null) {
            logger.log(message);
        }
    }

}
