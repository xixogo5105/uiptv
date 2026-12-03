package com.uiptv.service;

import com.uiptv.model.Account;
import com.uiptv.util.FetchAPI;
import com.uiptv.util.HttpUtil;
import com.uiptv.util.I18n;
import com.uiptv.util.ReloadRequestScope;
import org.json.JSONArray;
import org.json.JSONObject;

import java.io.IOException;
import java.net.URI;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

import static com.uiptv.util.StringUtils.isBlank;

final class StalkerPortalCompatibility {
    private static final HttpUtil.RequestOptions PROBE_OPTIONS =
            new HttpUtil.RequestOptions(false, true, 5, 5, 5).withMaxBodyChars(2 * 1024 * 1024);
    private static final int MAX_REDIRECTS = 3;

    private StalkerPortalCompatibility() {
    }

    static Set<URI> candidates(String submittedUrl, String failedEndpoint) {
        Set<URI> candidates = new LinkedHashSet<>();
        URI submitted = endpoint(submittedUrl);
        if (submitted == null) return candidates;

        String path = submitted.getRawPath();
        boolean explicitEndpoint = path.toLowerCase(Locale.ROOT).endsWith(".php");
        if (explicitEndpoint) candidates.add(submitted);
        String base = explicitEndpoint
                ? path.replaceFirst("(?i)/(?:server/load|[^/]+)\\.php$", "")
                : path.replaceFirst("(?i)/c(?:/index\\.html?)?$", "");
        candidates.add(withPath(submitted, base + "/portal.php"));
        candidates.add(withPath(submitted, base + "/server/load.php"));
        if (!base.toLowerCase(Locale.ROOT).endsWith("/stalker_portal")) {
            candidates.add(withPath(submitted, base + "/stalker_portal/server/load.php"));
        }

        URI failed = endpoint(failedEndpoint);
        if (failed != null && sameHost(submitted, failed)) {
            // The same endpoint may serve genres without a token even when handshake fails.
            candidates.add(failed);
        }
        return candidates;
    }

    static HttpUtil.HttpResult request(Account account, Map<String, String> parameters) {
        URI current = endpoint(account.getServerPortalUrl());
        if (current == null) return unavailable();
        URI submitted = endpoint(account.getUrl());
        if ("do_auth".equals(parameters.get("action"))
                && (submitted == null || !mayFollow(submitted, current))) {
            return unavailable();
        }

        String method = isBlank(account.getHttpMethod()) ? "GET" : account.getHttpMethod();
        boolean post = "POST".equalsIgnoreCase(method);
        String payload = FetchAPI.mapToString(parameters);
        try {
            for (int redirects = 0; redirects <= MAX_REDIRECTS; redirects++) {
                ReloadRequestScope.checkCurrent();
                String requestUrl = current + (post ? "" : "?" + payload);
                HttpUtil.HttpResult result = HttpUtil.sendRequest(requestUrl, FetchAPI.headers(account, post),
                        method, post ? payload : null, PROBE_OPTIONS);
                if (!isRedirect(result.statusCode())) {
                    if (result.statusCode() == HttpUtil.STATUS_OK) account.setServerPortalUrl(current.toString());
                    return result;
                }
                URI next = redirectTarget(current, result);
                if (next == null) return unavailable();
                current = next;
            }
        } catch (IOException | IllegalArgumentException _) {
            ReloadRequestScope.checkCurrent();
        }
        return unavailable();
    }

    private static boolean isRedirect(int status) {
        return status == 301 || status == 302 || status == 303 || status == 307 || status == 308;
    }

    private static URI redirectTarget(URI current, HttpUtil.HttpResult response) {
        for (var entry : response.responseHeaders().entrySet()) {
            if ("Location".equalsIgnoreCase(entry.getKey()) && !entry.getValue().isEmpty()) {
                URI next = endpoint(current.resolve(entry.getValue().getFirst()).toString());
                return next != null && mayFollow(current, next) ? next : null;
            }
        }
        return null;
    }

    private static boolean mayFollow(URI current, URI next) {
        return sameHost(current, next)
                && (!"https".equalsIgnoreCase(current.getScheme()) || "https".equalsIgnoreCase(next.getScheme()));
    }

    private static boolean sameHost(URI current, URI next) {
        return current.getHost().equalsIgnoreCase(next.getHost());
    }

    private static URI endpoint(String value) {
        if (isBlank(value)) return null;
        try {
            String input = value.trim();
            URI uri = URI.create(input.contains("://") ? input : "http://" + input);
            if (uri.getHost() == null || uri.getUserInfo() != null
                    || (!"http".equalsIgnoreCase(uri.getScheme()) && !"https".equalsIgnoreCase(uri.getScheme()))) return null;
            return withPath(uri, uri.getRawPath().replaceFirst("/+$", ""));
        } catch (IllegalArgumentException _) {
            return null;
        }
    }

    private static URI withPath(URI uri, String path) {
        return URI.create(uri.getScheme() + "://" + uri.getRawAuthority() + path);
    }

    static boolean hasCatalogue(HttpUtil.HttpResult result) {
        if (result.statusCode() != HttpUtil.STATUS_OK) return false;
        JSONObject root = object(result.body());
        if (root == null || !root.isNull("error")) return false;
        Object data = root.opt("js");
        if (data instanceof JSONObject envelope && envelope.isNull("error")) data = envelope.opt("data");
        if (!(data instanceof JSONArray genres)) return false;
        for (int i = 0; i < genres.length(); i++) {
            JSONObject genre = genres.optJSONObject(i);
            if (genre == null || isBlank(genre.optString("id")) || !(genre.opt("title") instanceof String)) return false;
        }
        return true;
    }

    static JSONObject profile(String body) {
        JSONObject root = object(body);
        return root != null ? root.optJSONObject("js") : null;
    }

    static JSONObject object(String body) {
        if (isBlank(body)) return null;
        try {
            return new JSONObject(body);
        } catch (org.json.JSONException _) {
            return null;
        }
    }

    static Refusal refusal(String body) {
        JSONObject root = object(body);
        JSONObject profile = root == null ? null : root.optJSONObject("js");
        if (profile == null) profile = root;
        String message = profile == null ? (root == null && body != null ? body.trim() : "")
                : String.join(" ", profile.optString("msg"), profile.optString("block_msg"), profile.optString("error"),
                        profile.optString("message"));
        String lower = message.toLowerCase(Locale.ROOT);
        if (lower.contains("device conflict") || lower.contains("device_id mismatch") || lower.contains("device id mismatch")) {
            return Refusal.DEVICE_CONFLICT;
        }
        if (lower.contains("wrong password") || lower.contains("invalid credentials") || lower.contains("login rejected")) {
            return Refusal.LOGIN_REJECTED;
        }
        if ((profile != null && (profile.optInt("status") == 1
                || Set.of("1", "true", "yes").contains(profile.optString("blocked").toLowerCase(Locale.ROOT))))
                || lower.contains("account blocked") || lower.contains("account is blocked")) {
            return Refusal.BLOCKED;
        }
        if ((profile != null && profile.optInt("status") == 2) || lower.contains("login required")) {
            return Refusal.LOGIN_REQUIRED;
        }
        return Refusal.NONE;
    }

    private static HttpUtil.HttpResult unavailable() {
        return new HttpUtil.HttpResult(-1, "", Map.of(), Map.of());
    }

    enum Refusal {
        NONE(""), LOGIN_REQUIRED("reloadStalkerLoginRequired"),
        LOGIN_REJECTED("reloadStalkerLoginRejected"), BLOCKED("reloadStalkerAccountBlocked"),
        DEVICE_CONFLICT("reloadStalkerDeviceConflict");

        private final String translationKey;

        Refusal(String translationKey) {
            this.translationKey = translationKey;
        }

        String message() {
            return I18n.tr(translationKey);
        }
    }
}
