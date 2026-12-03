package com.uiptv.service;

import com.uiptv.model.Account;
import com.uiptv.model.AccountInfo;
import com.uiptv.model.AccountStatus;
import com.uiptv.util.AccountCopyUtil;
import com.uiptv.util.AppLog;
import com.uiptv.util.FetchAPI;
import com.uiptv.util.HttpUtil;
import com.uiptv.util.ReloadRequestScope;
import com.uiptv.util.StringUtils;
import org.json.JSONArray;
import org.json.JSONObject;

import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;
import java.net.URI;
import java.security.SecureRandom;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeFormatterBuilder;
import java.time.format.DateTimeParseException;
import java.util.Arrays;
import java.util.Base64;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.function.Consumer;
import java.util.function.Supplier;

import static com.uiptv.service.StalkerPortalCompatibility.Refusal;
import static com.uiptv.util.FetchAPI.fetch;
import static com.uiptv.util.FetchAPI.nullSafeString;
import static com.uiptv.util.StringUtils.isBlank;
import static com.uiptv.util.StringUtils.isNotBlank;


public class HandshakeService {
    private static final String PARAM_ACTION = "action";
    private static final String PARAM_JS_HTTP_REQUEST = "JsHttpRequest";
    private static final String PARAM_TOKEN = "token";
    private static final String PASS_HASH_PREFIX = "pbkdf2_sha256";
    private static final int PASS_HASH_ITERATIONS = 120_000;
    private static final int PASS_SALT_BYTES = 16;
    private static final int PASS_HASH_BYTES = 32;
    private static final SecureRandom PASS_RANDOM = new SecureRandom();
    private static final String DEFAULT_STB_TYPE = "MAG250";
    private static final String DATE_ZERO = "0000-00-00 00:00:00";
    private static final String KEY_ACCOUNT_INFO = "account_info";
    private static final String KEY_TARIFF_NAME = "tariff_name";
    private static final String KEY_TARIFF_PLAN = "tariff_plan";
    private static final String KEY_DEFAULT_TIMEZONE = "default_timezone";
    private static final String KEY_TIMEZONE = "timezone";
    private static final String DATE_TIME_DASH_FORMAT = "yyyy-MM-dd HH:mm:ss";
    private static final String DATE_TIME_SLASH_FORMAT = "yyyy/MM/dd HH:mm:ss";
    private static final String DATE_TIME_US_FORMAT = "MM/dd/yyyy HH:mm:ss";
    private static final String DATE_TIME_EU_FORMAT = "dd/MM/yyyy HH:mm:ss";
    private static final String DATE_DASH_FORMAT = "yyyy-MM-dd";
    private static final String DATE_SLASH_FORMAT = "yyyy/MM/dd";
    private static final String DATE_US_FORMAT = "MM/dd/yyyy";
    private static final String DATE_EU_FORMAT = "dd/MM/yyyy";
    private static final String DATE_TIME_FULL_PATTERN = "MMMM d, yyyy, h:mm a";
    private static final String DATE_TIME_ABBR_PATTERN = "MMM d, yyyy, h:mm a";

    private static final DateTimeFormatter EXTEND_AT_FORMATTER =
            DateTimeFormatter.ofPattern(DATE_TIME_DASH_FORMAT).withZone(ZoneOffset.UTC);
    private static final DateTimeFormatter CANONICAL_DATE_TIME_FORMATTER = DateTimeFormatter.ofPattern(DATE_TIME_DASH_FORMAT);
    private static final List<DateTimeFormatter> ACCOUNT_INFO_EXPIRY_DATE_TIME_FORMATTERS = List.of(
            new DateTimeFormatterBuilder().parseCaseInsensitive().appendPattern(DATE_TIME_FULL_PATTERN).toFormatter(Locale.ENGLISH),
            new DateTimeFormatterBuilder().parseCaseInsensitive().appendPattern(DATE_TIME_ABBR_PATTERN).toFormatter(Locale.ENGLISH),
            DateTimeFormatter.ofPattern(DATE_TIME_DASH_FORMAT),
            DateTimeFormatter.ofPattern(DATE_TIME_SLASH_FORMAT),
            DateTimeFormatter.ofPattern(DATE_TIME_US_FORMAT),
            DateTimeFormatter.ofPattern(DATE_TIME_EU_FORMAT)
    );
    private static final List<DateTimeFormatter> ACCOUNT_INFO_EXPIRY_DATE_FORMATTERS = List.of(
            DateTimeFormatter.ofPattern(DATE_DASH_FORMAT),
            DateTimeFormatter.ofPattern(DATE_SLASH_FORMAT),
            DateTimeFormatter.ofPattern(DATE_US_FORMAT),
            DateTimeFormatter.ofPattern(DATE_EU_FORMAT)
    );

    private final Map<List<String>, CompletableFuture<ConnectionState>> activeConnections = new ConcurrentHashMap<>();

    private HandshakeService() {
    }

    private static class SingletonHelper {
        private static final HandshakeService INSTANCE = new HandshakeService();
    }

    public static HandshakeService getInstance() {
        return SingletonHelper.INSTANCE;
    }

    private static Map<String, String> getHandshakeParams() {
        final Map<String, String> params = new HashMap<>();
        params.put("type", "stb");
        params.put(PARAM_ACTION, "handshake");
        params.put(PARAM_TOKEN, "");
        params.put(PARAM_JS_HTTP_REQUEST, System.currentTimeMillis() + "-xml");
        return params;
    }

    private static Map<String, String> getProfileParams(Account c) {
        final Map<String, String> params = new HashMap<>();
        String stbType = resolveStbType(c);
        params.put("type", "stb");
        params.put(PARAM_ACTION, "get_profile");
        params.put("hd", "1");
        params.put("ver", "ImageDescription: 0.2.18-r23-250; ImageDate: Wed Aug 29 10:49:53 EEST 2018; PORTAL version: 5.6.9; API Version: JS API version: 343; STB API version: 146; Player Engine version: 0x58c");
        params.put("num_banks", "2");
        params.put("sn", c.getSerialNumber());
        params.put("stb_type", stbType);
        params.put("client_type", "STB");
        params.put("image_version", "218");
        params.put("video_out", "hdmi");
        params.put("device_id", c.getDeviceId1());
        params.put("device_id2", c.getDeviceId2() == null ? c.getDeviceId1() : c.getDeviceId2());
        params.put("signature", isBlank(c.getSignature()) ? generateSerialNumber() : c.getSignature());
        params.put("auth_second_step", "1");
        params.put("hw_version", "1.7-BD-00");
        params.put("not_valid_token", "0");
        params.put("metrics", "{\"mac\":\"" + c.getMacAddress() + "\",\"sn\":\"" + c.getSerialNumber() + "\",\"type\":\"STB\",\"model\":\"" + stbType + "\",\"uid\":\"\",\"random\":\"" + generateRandom() + "\"}");
        params.put("hw_version_2", generateRandom());
        params.put("api_signature", "262");
        params.put("prehash", "");
        params.put(PARAM_JS_HTTP_REQUEST, System.currentTimeMillis() + "-xml");


        return params;
    }

    private static Map<String, String> getAccountParams() {
        final Map<String, String> params = new HashMap<>();
        params.put("type", KEY_ACCOUNT_INFO);
        params.put(PARAM_ACTION, "get_main_info");
        params.put(PARAM_JS_HTTP_REQUEST, System.currentTimeMillis() + "-xml");
        return params;
    }

    private static String generateSerialNumber() {
        return (UUID.randomUUID().toString() + UUID.randomUUID()).replace("-", "").toUpperCase();
    }

    private static String generateRandom() {
        return (UUID.randomUUID().toString() + UUID.randomUUID()).replace("-", "").substring(0, 39);
    }

    public void connect(Account account) {
        if (account != null && !account.isTokenlessStalkerSession()) {
            connectAndShare(account, false);
        }
    }

    public AccountInfo fetchAccountInfo(Account account) {
        return connect(account, false, false);
    }

    public void hardTokenRefresh(Account account) {
        connectAndShare(account, false);
    }

    public void reconnectAfterCatalogueRejection(Account account) {
        connectAndShare(account, true);
    }

    private void connectAndShare(Account account, boolean revalidateCatalogue) {
        if (account == null) return;
        String accountKey = isNotBlank(account.getDbId()) ? account.getDbId() : account.getAccountName();
        List<String> identity = Arrays.asList(accountKey, account.getUrl(), account.getServerPortalUrl(),
                account.getMacAddress(), account.getUsername(), account.getPassword(), account.getSerialNumber(),
                account.getDeviceId1(), account.getDeviceId2(), account.getSignature(), account.getHttpMethod(),
                account.getTimezone());
        CompletableFuture<ConnectionState> pending = new CompletableFuture<>();
        CompletableFuture<ConnectionState> existing = activeConnections.putIfAbsent(identity, pending);
        if (existing != null) {
            awaitConnection(existing).apply(account);
            return;
        }
        try {
            connect(account, true, revalidateCatalogue);
            pending.complete(new ConnectionState(account.getServerPortalUrl(), account.getToken(),
                    account.isTokenlessStalkerSession(), account.getStalkerConnectionFailure()));
        } catch (RuntimeException | Error failure) {
            pending.completeExceptionally(failure);
            throw failure;
        } finally {
            activeConnections.remove(identity, pending);
        }
    }

    private ConnectionState awaitConnection(CompletableFuture<ConnectionState> existing) {
        while (true) {
            ReloadRequestScope.checkCurrent();
            try {
                return existing.get(100, TimeUnit.MILLISECONDS);
            } catch (TimeoutException _) {
                // A waiting refresh must still observe its own cancellation and deadline.
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                ReloadRequestScope.checkCurrent();
                throw new IllegalStateException("Stalker connection interrupted", e);
            } catch (ExecutionException e) {
                if (e.getCause() instanceof RuntimeException failure) throw failure;
                if (e.getCause() instanceof Error failure) throw failure;
                throw new IllegalStateException("Stalker connection failed", e.getCause());
            }
        }
    }

    private record ConnectionState(String endpoint, String token, boolean tokenless, String failure) {
        void apply(Account account) {
            account.setServerPortalUrl(endpoint);
            account.setToken(token);
            account.setTokenlessStalkerSession(tokenless);
            account.setStalkerConnectionFailure(failure);
        }
    }

    public static boolean isCatalogueSessionRejected(FetchAPI.FetchResult response, boolean forbiddenMeansRejected) {
        return response.statusCode() == 401 || (forbiddenMeansRejected && response.statusCode() == 403)
                || isPlainTextAuthRefusal(response.body());
    }

    public static boolean isPlainTextAuthRefusal(String body) {
        return body != null && "Authorization failed.".equalsIgnoreCase(body.trim());
    }

    private AccountInfo connect(Account account, boolean persist, boolean revalidateCatalogue) {
        if (account == null) return null;
        Account attempt = AccountCopyUtil.detachedCopy(account);
        attempt.setToken(null);
        attempt.setTokenlessStalkerSession(false);
        account.setStalkerConnectionFailure(null);
        String savedEndpoint = account.getServerPortalUrl();
        attempt.setServerPortalUrl(AccountService.getInstance().resolveServerPortalUrl(account));
        PortalSession legacy = tryLegacySession(attempt, isNotBlank(savedEndpoint) && !revalidateCatalogue);
        PortalSession chosen = legacy;
        if (!legacy.verified() && legacy.refusal() == Refusal.NONE) {
            PortalSession recovered = findCompatibleSession(account, attempt.getServerPortalUrl());
            if (recovered.verified() || recovered.refusal() != Refusal.NONE) chosen = recovered;
        }
        if (revalidateCatalogue && !chosen.verified() && chosen.refusal() == Refusal.NONE) {
            chosen = PortalSession.unavailable();
        }
        return publishConnection(account, chosen, persist);
    }

    private PortalSession tryLegacySession(Account attempt, boolean savedEndpoint) {
        if (isBlank(attempt.getServerPortalUrl())) return PortalSession.unavailable();
        FetchAPI.FetchResult handshake = FetchAPI.fetchAuthentication(getHandshakeParams(), attempt);
        Refusal refusal = StalkerPortalCompatibility.refusal(handshake.body());
        if (refusal != Refusal.NONE) return PortalSession.rejected(refusal);
        if (handshake.transportFailure()) return PortalSession.unavailable();
        attempt.setToken(parseJasonToken(handshake.body()));
        if (attempt.isNotConnected()) return PortalSession.unavailable();

        FetchAPI.FetchResult profileResponse = FetchAPI.fetchAuthentication(getProfileParams(attempt), attempt);
        String profile = profileResponse.body();
        refusal = StalkerPortalCompatibility.refusal(profile);
        if (refusal == Refusal.LOGIN_REQUIRED) {
            return verifyProfile(attempt, login(attempt, profile));
        }
        if (refusal != Refusal.NONE) return new PortalSession(null, profile, false, refusal);
        JSONObject profileData = parsePortalResponse(profile);
        boolean hasProfile = !profileResponse.transportFailure() && profileData != null && profileData.isNull("error")
                && (!profileData.has("js") || profileData.opt("js") instanceof JSONObject);
        if (savedEndpoint && hasProfile) return PortalSession.verified(attempt, profile);
        if (isCatalogueSessionRejected(profileResponse, true)) return PortalSession.unavailable();
        if (StalkerPortalCompatibility.hasCatalogue(requestGenres(attempt))) {
            return PortalSession.verified(attempt, profile);
        }
        // Legacy variants may implement get_all_channels without a usable profile or genre list.
        // Allow catalogue calls using the token without persisting this candidate.
        return new PortalSession(attempt, hasProfile ? profile : "", false, Refusal.NONE);
    }

    private PortalSession findCompatibleSession(Account source, String failedEndpoint) {
        for (URI endpoint : StalkerPortalCompatibility.candidates(source.getUrl(), failedEndpoint)) {
            ReloadRequestScope.checkCurrent();
            Account attempt = AccountCopyUtil.detachedCopy(source);
            attempt.setServerPortalUrl(endpoint.toString());
            attempt.setToken(null);
            attempt.setTokenlessStalkerSession(false);
            PortalSession result = tryCompatibleSession(attempt);
            if (result.verified() || result.refusal() != Refusal.NONE) return result;
        }
        return PortalSession.unavailable();
    }

    private PortalSession tryCompatibleSession(Account attempt) {
        HttpUtil.HttpResult genres = requestGenres(attempt);
        if (StalkerPortalCompatibility.hasCatalogue(genres)) {
            attempt.setTokenlessStalkerSession(true);
            return PortalSession.verified(attempt, "");
        }
        Refusal refusal = StalkerPortalCompatibility.refusal(genres.body());
        if (refusal != Refusal.NONE && refusal != Refusal.LOGIN_REQUIRED) return PortalSession.rejected(refusal);

        HttpUtil.HttpResult handshake = StalkerPortalCompatibility.request(attempt, getHandshakeParams());
        Refusal handshakeRefusal = StalkerPortalCompatibility.refusal(handshake.body());
        if (handshakeRefusal != Refusal.NONE) return PortalSession.rejected(handshakeRefusal);
        if (handshake.statusCode() != HttpUtil.STATUS_OK) return PortalSession.unavailable();
        attempt.setToken(parseJasonToken(handshake.body()));
        if (attempt.isNotConnected()) return PortalSession.unavailable();

        HttpUtil.HttpResult profileResponse = StalkerPortalCompatibility.request(attempt, getProfileParams(attempt));
        String profile = profileResponse.body();
        Refusal profileRefusal = StalkerPortalCompatibility.refusal(profile);
        if (profileRefusal == Refusal.LOGIN_REQUIRED) return verifyProfile(attempt, login(attempt, profile));
        if (profileRefusal != Refusal.NONE) return new PortalSession(null, profile, false, profileRefusal);
        return profileResponse.statusCode() == HttpUtil.STATUS_OK
                ? verifyProfile(attempt, new ProfileAttempt(profile, Refusal.NONE)) : PortalSession.unavailable();
    }

    private HttpUtil.HttpResult requestGenres(Account account) {
        return StalkerPortalCompatibility.request(account, Map.of(
                "type", "itv", PARAM_ACTION, "get_genres",
                PARAM_JS_HTTP_REQUEST, System.currentTimeMillis() + "-xml"));
    }

    private PortalSession verifyProfile(Account attempt, ProfileAttempt response) {
        if (response.refusal() != Refusal.NONE) {
            return new PortalSession(null, response.body(), false, response.refusal());
        }
        JSONObject profile = StalkerPortalCompatibility.profile(response.body());
        return profile != null && profile.isNull("error") && StalkerPortalCompatibility.hasCatalogue(requestGenres(attempt))
                ? PortalSession.verified(attempt, response.body()) : PortalSession.unavailable();
    }

    private ProfileAttempt login(Account attempt, String profile) {
        if (isBlank(attempt.getUsername()) || isBlank(attempt.getPassword())) {
            return new ProfileAttempt(profile, Refusal.LOGIN_REQUIRED);
        }
        Map<String, String> params = new HashMap<>(Map.of(
                "type", "stb", PARAM_ACTION, "do_auth", "login", attempt.getUsername().trim(),
                "password", attempt.getPassword(), PARAM_JS_HTTP_REQUEST, System.currentTimeMillis() + "-xml"));
        if (isNotBlank(attempt.getDeviceId1())) params.put("device_id", attempt.getDeviceId1());
        if (isNotBlank(attempt.getDeviceId2())) params.put("device_id2", attempt.getDeviceId2());

        HttpUtil.HttpResult result = StalkerPortalCompatibility.request(attempt, params);
        Refusal refusal = StalkerPortalCompatibility.refusal(result.body());
        if (refusal != Refusal.NONE && refusal != Refusal.LOGIN_REQUIRED) return new ProfileAttempt(profile, refusal);
        JSONObject response = StalkerPortalCompatibility.object(result.body());
        if (result.statusCode() != HttpUtil.STATUS_OK || response == null || !Boolean.TRUE.equals(response.opt("js"))) {
            return new ProfileAttempt(profile, Refusal.LOGIN_REJECTED);
        }

        HttpUtil.HttpResult refreshed = StalkerPortalCompatibility.request(attempt, getProfileParams(attempt));
        refusal = StalkerPortalCompatibility.refusal(refreshed.body());
        if (refusal == Refusal.LOGIN_REQUIRED || (refusal == Refusal.NONE && refreshed.statusCode() != HttpUtil.STATUS_OK)) {
            refusal = Refusal.LOGIN_REJECTED;
        }
        return new ProfileAttempt(refreshed.body(), refusal);
    }

    private AccountInfo publishConnection(Account account, PortalSession session, boolean persist) {
        ReloadRequestScope.checkCurrent();
        Account connected = session.account();
        String previousEndpoint = account.getServerPortalUrl();
        if (connected != null) {
            account.setServerPortalUrl(connected.getServerPortalUrl());
            if (persist && session.verified() && !account.getServerPortalUrl().equals(previousEndpoint)) {
                com.uiptv.db.AccountDb.get().saveServerPortalUrl(account);
            }
        }
        account.setToken(connected == null ? null : connected.getToken());
        account.setTokenlessStalkerSession(connected != null && connected.isTokenlessStalkerSession());
        if (persist) AccountService.getInstance().syncSessionToken(account);

        if (session.refusal() != Refusal.NONE) {
            account.setStalkerConnectionFailure(session.refusal().message());
            AppLog.addWarningLog(HandshakeService.class, session.refusal().message());
        } else if (connected == null) {
            AppLog.addWarningLog(HandshakeService.class, "Unable to establish a Stalker session");
        }

        if (isBlank(session.profile())) return null;
        AccountInfo info = persist ? resolveAccountInfo(account) : createTransientAccountInfo(account);
        boolean updated = applyProfileDetails(info, session.profile());
        if (connected != null) {
            updated = applyAccountInfoDetails(info, fetch(getAccountParams(), account)) || updated;
        }
        if (updated && persist) persistAccountInfo(info);
        return updated ? info : null;
    }

    private record ProfileAttempt(String body, Refusal refusal) { }

    private record PortalSession(Account account, String profile, boolean verified, Refusal refusal) {
        static PortalSession verified(Account account, String profile) {
            return new PortalSession(account, profile, true, Refusal.NONE);
        }

        static PortalSession unavailable() {
            return rejected(Refusal.NONE);
        }

        static PortalSession rejected(Refusal refusal) {
            return new PortalSession(null, "", false, refusal);
        }
    }

    public String parseJasonToken(String json) {
        JSONObject root = StalkerPortalCompatibility.object(json);
        if (root == null) return StringUtils.EMPTY;
        JSONObject js = root.optJSONObject("js");
        return (js == null ? root : js).optString(PARAM_TOKEN, "");
    }

    private boolean applyProfileDetails(AccountInfo info, String json) {
        JSONObject js = parsePortalResponse(json);
        if (js == null || info == null) {
            return false;
        }
        boolean updated = false;
        updated |= updateIfNotBlank(json, info::getProfileJson, info::setProfileJson);
        updated |= collectRecordedDates(info, js, "get_profile");
        String expireDate = deriveExpiryDate(js);
        updated |= updateIfNotBlank(expireDate, info::getExpireDate, info::setExpireDate);
        AccountStatus derivedStatus = deriveAccountStatus(js);
        updated |= updateIfNotBlank(derivedStatus, info::getAccountStatus, info::setAccountStatus);
        updated |= updateIfNotBlank(firstNonBlank(nullSafeString(js, KEY_TARIFF_PLAN), nullSafeString(js, "tariff_plan_id")),
                info::getTariffPlan, info::setTariffPlan);
        updated |= updateIfNotBlank(nullSafeString(js, KEY_TARIFF_NAME), info::getTariffName, info::setTariffName);
        updated |= updateIfNotBlank(firstNonBlank(nullSafeString(js, KEY_DEFAULT_TIMEZONE), nullSafeString(js, KEY_TIMEZONE)),
                info::getDefaultTimezone, info::setDefaultTimezone);
        updated |= applyAllowedStbTypes(info, js);
        updated |= applyPasswordHashes(info, js);
        return updated;
    }

    private boolean applyAccountInfoDetails(AccountInfo info, String json) {
        JSONObject js = parsePortalResponse(json);
        if (js == null || info == null) {
            return false;
        }
        JSONObject accountInfoJson = js.optJSONObject(KEY_ACCOUNT_INFO);
        if (accountInfoJson == null) {
            accountInfoJson = js;
        }
        boolean updated = false;
        updated |= collectRecordedDates(info, js, "get_main_info");
        String balance = firstNonBlank(
                nullSafeString(accountInfoJson, KEY_ACCOUNT_INFO),
                nullSafeString(accountInfoJson, "account_balance"),
                nullSafeString(accountInfoJson, "balance"),
                nullSafeString(js, KEY_ACCOUNT_INFO),
                nullSafeString(js, "account_balance"),
                nullSafeString(js, "balance")
        );
        updated |= updateIfNotBlank(balance, info::getAccountBalance, info::setAccountBalance);
        updated |= updateIfNotBlank(firstNonBlank(nullSafeString(accountInfoJson, KEY_TARIFF_NAME), nullSafeString(js, KEY_TARIFF_NAME)),
                info::getTariffName, info::setTariffName);
        updated |= updateIfNotBlank(firstNonBlank(nullSafeString(accountInfoJson, KEY_TARIFF_PLAN), nullSafeString(js, KEY_TARIFF_PLAN)),
                info::getTariffPlan, info::setTariffPlan);
        updated |= updateIfNotBlank(firstNonBlank(nullSafeString(accountInfoJson, KEY_DEFAULT_TIMEZONE), nullSafeString(js, KEY_DEFAULT_TIMEZONE),
                nullSafeString(accountInfoJson, KEY_TIMEZONE), nullSafeString(js, KEY_TIMEZONE)),
                info::getDefaultTimezone, info::setDefaultTimezone);
        updated |= updateIfNotBlank(firstAccountInfoExpiry(accountInfoJson, js),
                info::getExpireDate, info::setExpireDate);
        updated |= applyAllowedStbTypes(info, accountInfoJson);
        if (accountInfoJson != js) {
            updated |= applyAllowedStbTypes(info, js);
        }
        updated |= applyPasswordHashes(info, accountInfoJson);
        if (accountInfoJson != js) {
            updated |= applyPasswordHashes(info, js);
        }
        return updated;
    }

    private boolean collectRecordedDates(AccountInfo info, JSONObject response, String source) {
        JSONArray collected = new JSONArray();
        collectDateValues(response, "", source, collected);
        if (collected.isEmpty()) return false;
        JSONArray merged;
        try {
            merged = isBlank(info.getRecordedDatesJson()) ? new JSONArray() : new JSONArray(info.getRecordedDatesJson());
        } catch (Exception _) {
            merged = new JSONArray();
        }
        Map<String, JSONObject> byIdentity = new java.util.LinkedHashMap<>();
        for (int i = 0; i < merged.length(); i++) {
            JSONObject entry = merged.optJSONObject(i);
            if (entry != null) byIdentity.put(dateIdentity(entry), entry);
        }
        for (int i = 0; i < collected.length(); i++) {
            JSONObject entry = collected.optJSONObject(i);
            if (entry != null) byIdentity.put(dateIdentity(entry), entry);
        }
        JSONArray result = new JSONArray();
        byIdentity.values().forEach(result::put);
        String serialized = result.toString();
        if (serialized.equals(info.getRecordedDatesJson())) return false;
        info.setRecordedDatesJson(serialized);
        return true;
    }

    private void collectDateValues(Object value, String path, String source, JSONArray result) {
        if (value instanceof JSONObject object) {
            for (String key : object.keySet()) {
                String childPath = path.isBlank() ? key : path + "." + key;
                collectDateValues(object.opt(key), childPath, source, result);
            }
        } else if (value instanceof JSONArray array) {
            for (int i = 0; i < array.length(); i++) collectDateValues(array.opt(i), path + "[" + i + "]", source, result);
        } else if (value != null && value != JSONObject.NULL && isDateField(path)) {
            String text = String.valueOf(value).trim();
            String normalizedDate = normalizeRecordedDate(path, text);
            if (isNotBlank(normalizedDate)) {
                result.put(new JSONObject().put("title", path).put("value", normalizedDate).put("source", source));
            }
        }
    }

    private boolean isDateField(String path) {
        String key = path.toLowerCase(Locale.ROOT);
        return key.contains("date") || key.contains("expire") || key.contains("expiry")
                || key.contains("extend") || key.contains("start") || key.contains("end") || key.contains("created")
                || key.contains("updated") || key.contains("renew") || key.contains("valid") || key.contains("activation")
                || key.endsWith("_at") || key.endsWith("_until") || key.equals("phone") || key.endsWith(".phone")
                || key.equals("last_watchdog") || key.endsWith(".last_watchdog")
                || key.equals("last_active") || key.endsWith(".last_active")
                || key.equals("last_change_status") || key.endsWith(".last_change_status")
                || key.matches("(^|\\.)time_last_play_(tv|video)$");
    }

    private String normalizeRecordedDate(String path, String value) {
        if (isBlank(value) || DATE_ZERO.equals(value) || value.startsWith("0000-00-00")) return "";
        String normalized = normalizeAccountInfoExpiry(value);
        if (isNotBlank(normalized)) return normalized;
        if (path.toLowerCase(Locale.ROOT).endsWith("_at")) {
            String epochDate = resolveExtendAt(value);
            if (isNotBlank(epochDate)) return epochDate;
        }
        try {
            LocalDateTime dateTime = LocalDateTime.parse(value, DateTimeFormatter.ISO_LOCAL_DATE_TIME);
            return CANONICAL_DATE_TIME_FORMATTER.format(dateTime);
        } catch (DateTimeParseException _) {
            return "";
        }
    }

    private String dateIdentity(JSONObject entry) {
        return entry.optString("source") + "|" + entry.optString("title") + "|" + entry.optString("value");
    }

    private JSONObject parsePortalResponse(String json) {
        if (isBlank(json)) {
            return null;
        }
        try {
            JSONObject root = new JSONObject(json);
            JSONObject js = root.optJSONObject("js");
            return js != null ? js : root;
        } catch (Exception _) {
            return null;
        }
    }

    private boolean updateIfNotBlank(String value, Supplier<String> currentValue, Consumer<String> setter) {
        if (isBlank(value)) {
            return false;
        }
        String current = currentValue != null ? currentValue.get() : null;
        if (value.equals(current)) {
            return false;
        }
        setter.accept(value);
        return true;
    }

    private boolean applyPasswordHashes(AccountInfo info, JSONObject json) {
        if (info == null || json == null) {
            return false;
        }
        boolean updated = false;
        updated |= updatePasswordHash(nullSafeString(json, "pass"), info::getPassHash, info::setPassHash);
        updated |= updatePasswordHash(nullSafeString(json, "parent_password"), info::getParentPasswordHash, info::setParentPasswordHash);
        updated |= updatePasswordHash(nullSafeString(json, "password"), info::getPasswordHash, info::setPasswordHash);
        updated |= updatePasswordHash(nullSafeString(json, "settings_password"), info::getSettingsPasswordHash, info::setSettingsPasswordHash);
        updated |= updatePasswordHash(nullSafeString(json, "account_page_by_password"), info::getAccountPagePasswordHash, info::setAccountPagePasswordHash);
        return updated;
    }

    private boolean updatePasswordHash(String rawValue, Supplier<String> currentValue, Consumer<String> setter) {
        if (isBlank(rawValue)) {
            return false;
        }
        String existing = currentValue != null ? currentValue.get() : null;
        if (isNotBlank(existing) && verifyPassword(rawValue, existing)) {
            return false;
        }
        String hashed = hashPassword(rawValue);
        if (isBlank(hashed)) {
            return false;
        }
        setter.accept(hashed);
        return true;
    }

    private AccountStatus deriveAccountStatus(JSONObject js) {
        String blocked = nullSafeString(js, "blocked");
        if (isTruthy(blocked)) {
            return AccountStatus.SUSPENDED;
        }
        return AccountStatus.ACTIVE;
    }

    private boolean isTruthy(String value) {
        if (isBlank(value)) {
            return false;
        }
        String normalized = value.trim().toLowerCase();
        return "1".equals(normalized) || "true".equals(normalized) || "yes".equals(normalized);
    }

    private String deriveExpiryDate(JSONObject js) {
        String tariffExpired = normalizeExpiry(nullSafeString(js, "tariff_expired_date"));
        if (isNotBlank(tariffExpired)) {
            return tariffExpired;
        }
        String expireBilling = normalizeExpiry(nullSafeString(js, "expire_billing_date"));
        if (isNotBlank(expireBilling)) {
            return expireBilling;
        }
        String extendAt = nullSafeString(js, "extend_at");
        String extendResolved = resolveExtendAt(extendAt);
        if (isNotBlank(extendResolved)) {
            return extendResolved;
        }
        return "";
    }

    private String firstAccountInfoExpiry(JSONObject accountInfoJson, JSONObject rootJson) {
        String[] candidates = {
                normalizeAccountInfoExpiry(nullSafeString(accountInfoJson, "end_date")),
                normalizeAccountInfoExpiry(nullSafeString(rootJson, "end_date")),
                normalizeAccountInfoExpiry(nullSafeString(accountInfoJson, "phone")),
                normalizeAccountInfoExpiry(nullSafeString(rootJson, "phone"))
        };
        for (String candidate : candidates) {
            if (isNotBlank(candidate)) {
                return candidate;
            }
        }
        return "";
    }

    private String normalizeExpiry(String value) {
        if (isBlank(value)) {
            return "";
        }
        String trimmed = value.trim();
        if (DATE_ZERO.equals(trimmed) || "0".equals(trimmed)) {
            return "";
        }
        return trimmed;
    }

    private String normalizeAccountInfoExpiry(String value) {
        String normalized = normalizeExpiry(value);
        if (isBlank(normalized)) {
            return "";
        }
        for (DateTimeFormatter formatter : ACCOUNT_INFO_EXPIRY_DATE_TIME_FORMATTERS) {
            try {
                LocalDateTime dateTime = LocalDateTime.parse(normalized, formatter);
                return CANONICAL_DATE_TIME_FORMATTER.format(dateTime);
            } catch (DateTimeParseException _) {
                // Try the next formatter.
            }
        }
        for (DateTimeFormatter formatter : ACCOUNT_INFO_EXPIRY_DATE_FORMATTERS) {
            try {
                LocalDate date = LocalDate.parse(normalized, formatter);
                return CANONICAL_DATE_TIME_FORMATTER.format(date.atStartOfDay());
            } catch (DateTimeParseException _) {
                // Try the next formatter.
            }
        }
        return "";
    }

    private String resolveExtendAt(String value) {
        if (isBlank(value)) {
            return "";
        }
        String trimmed = value.trim();
        try {
            long epochSeconds = Long.parseLong(trimmed);
            if (epochSeconds <= 0) {
                return "";
            }
            return EXTEND_AT_FORMATTER.format(Instant.ofEpochSecond(epochSeconds));
        } catch (NumberFormatException _) {
            return "";
        }
    }

    private boolean applyAllowedStbTypes(AccountInfo info, JSONObject json) {
        if (info == null || json == null) {
            return false;
        }
        boolean updated = false;
        String allowed = normalizeArray(json.optJSONArray("allowed_stb_types"));
        String allowedRecording = normalizeArray(json.optJSONArray("allowed_stb_types_for_local_recording"));
        updated |= updateIfNotBlank(allowed, info::getAllowedStbTypesJson, info::setAllowedStbTypesJson);
        updated |= updateIfNotBlank(allowedRecording, info::getAllowedStbTypesForLocalRecordingJson, info::setAllowedStbTypesForLocalRecordingJson);
        if (isNotBlank(allowed)) {
            String preferred = selectPreferredStbType(allowed);
            updated |= updatePreferredStbType(preferred, info::getPreferredStbType, info::setPreferredStbType);
        }
        return updated;
    }

    private boolean updateIfNotBlank(AccountStatus value, Supplier<AccountStatus> currentValue, Consumer<AccountStatus> setter) {
        if (value == null) {
            return false;
        }
        AccountStatus current = currentValue != null ? currentValue.get() : null;
        if (value == current) {
            return false;
        }
        setter.accept(value);
        return true;
    }

    private static String resolveStbType(Account account) {
        if (account == null || isBlank(account.getDbId())) {
            return DEFAULT_STB_TYPE;
        }
        AccountInfo info = AccountInfoService.getInstance().getByAccountId(account.getDbId());
        if (info == null) {
            return DEFAULT_STB_TYPE;
        }
        String preferred = info.getPreferredStbType();
        if (isNotBlank(preferred)) {
            return preferred;
        }
        String allowed = info.getAllowedStbTypesJson();
        if (isNotBlank(allowed)) {
            return allowedContainsMag250(allowed) ? DEFAULT_STB_TYPE : firstAllowedStbType(allowed, DEFAULT_STB_TYPE);
        }
        return DEFAULT_STB_TYPE;
    }

    private static String selectPreferredStbType(String allowedJson) {
        if (isBlank(allowedJson)) {
            return "";
        }
        try {
            JSONArray array = new JSONArray(allowedJson);
            if (array.length() == 0) {
                return "";
            }
            boolean hasMag = false;
            for (int i = 0; i < array.length(); i++) {
                String value = array.optString(i, "");
                if (value.equalsIgnoreCase("mag250")) {
                    hasMag = true;
                    break;
                }
            }
            if (hasMag) {
                return "";
            }
            String first = array.optString(0, "");
            return isNotBlank(first) ? first : "";
        } catch (Exception _) {
            return "";
        }
    }

    private boolean updatePreferredStbType(String preferred, Supplier<String> currentValue, Consumer<String> setter) {
        String current = currentValue != null ? currentValue.get() : "";
        if (isBlank(preferred)) {
            if (isBlank(current)) {
                return false;
            }
            setter.accept("");
            return true;
        }
        if (preferred.equals(current)) {
            return false;
        }
        setter.accept(preferred);
        return true;
    }

    private static boolean allowedContainsMag250(String allowedJson) {
        if (isBlank(allowedJson)) {
            return false;
        }
        try {
            JSONArray array = new JSONArray(allowedJson);
            for (int i = 0; i < array.length(); i++) {
                String value = array.optString(i, "");
                if (value.equalsIgnoreCase("mag250")) {
                    return true;
                }
            }
        } catch (Exception _) {
            return false;
        }
        return false;
    }

    private static String firstAllowedStbType(String allowedJson, String fallback) {
        if (isBlank(allowedJson)) {
            return fallback;
        }
        try {
            JSONArray array = new JSONArray(allowedJson);
            String first = array.optString(0, "");
            return isNotBlank(first) ? first : fallback;
        } catch (Exception _) {
            return fallback;
        }
    }

    private String normalizeArray(JSONArray array) {
        if (array == null || array.length() == 0) {
            return "";
        }
        return array.toString();
    }

    private String hashPassword(String rawValue) {
        if (isBlank(rawValue)) {
            return "";
        }
        try {
            byte[] salt = new byte[PASS_SALT_BYTES];
            PASS_RANDOM.nextBytes(salt);
            byte[] hash = pbkdf2(rawValue.toCharArray(), salt, PASS_HASH_ITERATIONS, PASS_HASH_BYTES);
            return PASS_HASH_PREFIX + "$" + PASS_HASH_ITERATIONS + "$"
                    + Base64.getEncoder().encodeToString(salt) + "$"
                    + Base64.getEncoder().encodeToString(hash);
        } catch (java.security.GeneralSecurityException _) {
            return "";
        }
    }

    private boolean verifyPassword(String rawValue, String storedHash) {
        if (isBlank(rawValue) || isBlank(storedHash)) {
            return false;
        }
        String[] parts = storedHash.split("\\$");
        if (parts.length != 4) {
            return false;
        }
        if (!PASS_HASH_PREFIX.equals(parts[0])) {
            return false;
        }
        int iterations;
        try {
            iterations = Integer.parseInt(parts[1]);
        } catch (NumberFormatException _) {
            return false;
        }
        try {
            byte[] salt = Base64.getDecoder().decode(parts[2]);
            byte[] expectedHash = Base64.getDecoder().decode(parts[3]);
            byte[] actualHash = pbkdf2(rawValue.toCharArray(), salt, iterations, expectedHash.length);
            return slowEquals(expectedHash, actualHash);
        } catch (java.security.GeneralSecurityException _) {
            return false;
        }
    }

    private byte[] pbkdf2(char[] value, byte[] salt, int iterations, int length) throws java.security.GeneralSecurityException {
        PBEKeySpec spec = new PBEKeySpec(value, salt, iterations, length * 8);
        SecretKeyFactory factory = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256");
        return factory.generateSecret(spec).getEncoded();
    }

    private boolean slowEquals(byte[] left, byte[] right) {
        if (left == null || right == null) {
            return false;
        }
        int diff = left.length ^ right.length;
        int max = Math.max(left.length, right.length);
        for (int i = 0; i < max; i++) {
            byte a = i < left.length ? left[i] : 0;
            byte b = i < right.length ? right[i] : 0;
            diff |= a ^ b;
        }
        return diff == 0;
    }

    private String firstNonBlank(String... values) {
        if (values == null) {
            return "";
        }
        for (String value : values) {
            if (isNotBlank(value)) {
                return value;
            }
        }
        return "";
    }

    private AccountInfo resolveAccountInfo(Account account) {
        if (account == null || isBlank(account.getDbId())) {
            return null;
        }
        AccountInfo existing = AccountInfoService.getInstance().getByAccountId(account.getDbId());
        if (existing == null) {
            AccountInfo created = new AccountInfo();
            created.setAccountId(account.getDbId());
            return created;
        }
        existing.setAccountId(account.getDbId());
        return existing;
    }

    private void persistAccountInfo(AccountInfo info) {
        if (info == null || isBlank(info.getAccountId())) {
            return;
        }
        AccountInfoService.getInstance().save(info);
    }

    private AccountInfo createTransientAccountInfo(Account account) {
        AccountInfo info = new AccountInfo();
        if (account != null && isNotBlank(account.getDbId())) {
            info.setAccountId(account.getDbId());
        }
        return info;
    }
}
