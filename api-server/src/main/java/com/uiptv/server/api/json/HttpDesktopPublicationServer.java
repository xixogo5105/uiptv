package com.uiptv.server.api.json;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpHandler;
import com.uiptv.model.Configuration;
import com.uiptv.service.ConfigurationService;
import com.uiptv.service.M3U8PublicationService;
import com.uiptv.service.M3U8PublicationService.CategorySelectionKey;
import com.uiptv.service.M3U8PublicationService.ChannelSelectionKey;
import com.uiptv.service.M3U8PublicationService.PublicationSelections;
import com.uiptv.service.M3U8PublicationService.PublishedCategoryMode;
import com.uiptv.util.I18n;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;

import static com.uiptv.util.ServerUtils.getParam;
import static com.uiptv.util.ServerUtils.readRequestBodyText;
import static com.uiptv.util.ServerUtils.writeJsonResponse;

final class HttpDesktopPublicationServer implements HttpHandler {
    private final M3U8PublicationService publication = M3U8PublicationService.getInstance();

    @Override
    public void handle(HttpExchange exchange) throws IOException {
        switch (exchange.getRequestMethod()) {
            case "GET" -> read(exchange);
            case "PUT" -> save(exchange);
            default -> {
                exchange.getResponseHeaders().set("Allow", "GET,PUT");
                writeJsonResponse(exchange, 405, "{\"error\":\"Method not allowed\"}");
            }
        }
    }

    private void read(HttpExchange exchange) throws IOException {
        String accountId = getParam(exchange, "accountId");
        if (accountId != null) {
            var playlist = publication.getPlaylist(accountId);
            if (playlist == null) {
                writeJsonResponse(exchange, 404, "{\"error\":\"Publication playlist unavailable\"}");
                return;
            }
            JSONArray categories = new JSONArray();
            for (var category : playlist.categories()) {
                JSONArray channels = new JSONArray(category.channels().stream()
                        .map(channel -> new JSONObject().put("id", channel.channelId()).put("name", channel.title())).toList());
                categories.put(new JSONObject().put("name", category.categoryName()).put("channels", channels));
            }
            writeJsonResponse(exchange, 200, categories.toString());
            return;
        }
        var selections = publication.getSelections();
        JSONArray accounts = new JSONArray(publication.getAvailableAccounts().stream()
                .map(account -> new JSONObject().put("id", account.accountId()).put("name", account.accountName())).toList());
        JSONArray categories = new JSONArray();
        selections.categorySelections().forEach((key, selected) -> categories.put(new JSONObject()
                .put("accountId", key.accountId()).put("category", key.categoryName()).put("selected", selected)));
        JSONArray channels = new JSONArray();
        selections.channelSelections().forEach((key, selected) -> channels.put(new JSONObject()
                .put("accountId", key.accountId()).put("category", key.categoryName())
                .put("channelId", key.channelId()).put("selected", selected)));
        JSONArray modes = new JSONArray(Arrays.stream(PublishedCategoryMode.values())
                .map(mode -> new JSONObject().put("id", mode.persistedValue()).put("name", I18n.tr(mode.labelKey()))).toList());
        writeJsonResponse(exchange, 200, new JSONObject().put("accounts", accounts)
                .put("accountIds", new JSONArray(selections.accountIds())).put("categories", categories)
                .put("channels", channels).put("modes", modes)
                .put("mode", ConfigurationService.getInstance().getPublishedM3uCategoryMode().persistedValue()).toString());
    }

    private void save(HttpExchange exchange) throws IOException {
        try {
            JSONObject body = new JSONObject(readRequestBodyText(exchange));
            String mode = body.getString("mode");
            if (Arrays.stream(PublishedCategoryMode.values()).noneMatch(value -> value.persistedValue().equals(mode))) {
                throw new JSONException("Invalid publication category mode");
            }
            var accounts = new LinkedHashSet<String>();
            JSONArray accountIds = body.getJSONArray("accountIds");
            for (int i = 0; i < accountIds.length(); i++) accounts.add(accountIds.getString(i));
            var categories = new LinkedHashMap<CategorySelectionKey, Boolean>();
            for (Object value : body.getJSONArray("categories")) {
                if (!(value instanceof JSONObject row)) throw new JSONException("Invalid category selection");
                categories.put(new CategorySelectionKey(row.getString("accountId"), row.getString("category")), row.getBoolean("selected"));
            }
            var channels = new LinkedHashMap<ChannelSelectionKey, Boolean>();
            for (Object value : body.getJSONArray("channels")) {
                if (!(value instanceof JSONObject row)) throw new JSONException("Invalid channel selection");
                channels.put(new ChannelSelectionKey(row.getString("accountId"), row.getString("category"),
                        row.getString("channelId")), row.getBoolean("selected"));
            }
            publication.saveSelections(new PublicationSelections(accounts, categories, channels));
            var configurationService = ConfigurationService.getInstance();
            Configuration configuration = configurationService.read();
            if (configuration == null) configuration = new Configuration();
            configuration.setPublishedM3uCategoryMode(mode);
            configurationService.save(configuration);
            writeJsonResponse(exchange, 200, "{\"status\":\"ok\"}");
        } catch (com.uiptv.util.ServerUtils.RequestBodyTooLargeException _) {
            writeJsonResponse(exchange, 413, "{\"error\":\"Request body is too large\"}");
        } catch (JSONException _) {
            writeJsonResponse(exchange, 400, "{\"error\":\"Invalid publication selections\"}");
        }
    }
}
