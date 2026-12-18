package com.uiptv.application;

import com.uiptv.model.Channel;
import com.uiptv.service.ChannelService;
import com.uiptv.util.ReloadRequestScope;
import org.json.*;
import java.io.Reader;
import java.util.*;

/** Reads a bulk catalogue one channel at a time, without retaining the response JSON tree. */
public final class StalkerCatalogueReader {
    public List<Channel> read(Reader source) {
        return readPage(source).channels();
    }

    public Page readPage(Reader source) {
        JSONTokener input = new JSONTokener(source);
        Catalogue catalogue = new Catalogue();
        object(input, catalogue);
        return new Page(new ArrayList<>(catalogue.channels.values()), catalogue.rowCount,
                catalogue.totalItems, catalogue.pageSize, catalogue.pageNumber);
    }

    public record Page(List<Channel> channels, long rowCount, long totalItems, long pageSize, long pageNumber) {
        public boolean explicitlyPaged() {
            // Some unpaged bulk endpoints report an account-wide total including unavailable channels.
            return (pageSize > 0 || pageNumber >= 0) && totalItems > rowCount;
        }
    }

    private static final class Catalogue {
        private final Map<String, Channel> channels = new LinkedHashMap<>();
        private long rowCount;
        private long totalItems = -1;
        private long pageSize = -1;
        private long pageNumber = -1;
    }

    private void object(JSONTokener input, Catalogue catalogue) {
        expect(input, '{');
        if (input.nextClean() == '}') return;
        input.back();
        do {
            ReloadRequestScope.checkCurrent();
            readObjectEntry(input, catalogue);
            char next = input.nextClean();
            if (next == '}') return;
            if (next != ',') throw input.syntaxError("Expected catalogue object separator");
        } while (true);
    }

    private void readObjectEntry(JSONTokener input, Catalogue catalogue) {
        String key = String.valueOf(input.nextValue());
        expect(input, ':');
        char next = input.nextClean();
        input.back();
        if (("js".equals(key) || "pagination".equals(key)) && next == '{') {
            object(input, catalogue);
        } else if (("js".equals(key) || "data".equals(key)) && next == '[') {
            array(input, catalogue);
        } else if (next == '"' || next == '\'' || Character.isDigit(next) || next == '-') {
            switch (key) {
                case "total_items" -> catalogue.totalItems = number(input);
                case "max_page_items", "per_page", "page_size" -> catalogue.pageSize = number(input);
                case "cur_page", "current_page" -> catalogue.pageNumber = number(input);
                default -> skip(input);
            }
        } else {
            skip(input);
        }
    }

    private long number(JSONTokener input) {
        try {
            return Long.parseLong(String.valueOf(input.nextValue()));
        } catch (NumberFormatException _) {
            return -1;
        }
    }

    private void array(JSONTokener input, Catalogue catalogue) {
        expect(input, '[');
        if (input.nextClean() == ']') return;
        input.back();
        do {
            ReloadRequestScope.checkCurrent();
            JSONObject row = new JSONObject(input);
            Channel channel = ChannelService.getInstance().parseItvChannel(row);
            catalogue.rowCount++;
            String key = String.join("|", value(channel.getChannelId()), value(channel.getCmd()),
                    value(channel.getName()).toLowerCase(Locale.ROOT));
            catalogue.channels.putIfAbsent(key, channel);
            char next = input.nextClean();
            if (next == ']') return;
            if (next != ',') throw input.syntaxError("Expected channel separator");
        } while (true);
    }

    private String value(String value) { return value == null || value.isBlank() ? "" : value.trim(); }
    private void expect(JSONTokener input, char expected) {
        if (input.nextClean() != expected) throw input.syntaxError("Expected " + expected);
    }

    /** Skip unrelated envelope metadata without constructing potentially large JSON objects. */
    @SuppressWarnings("java:S3776")
    private void skip(JSONTokener input) {
        // This is a deliberately linear JSON tokenizer state machine. Splitting its quote,
        // escape, and nesting transitions would obscure the streaming parser invariants.
        int depth = 0;
        boolean quoted = false;
        boolean escaped = false;
        char quote = 0;
        do {
            ReloadRequestScope.checkCurrent();
            char next = input.next();
            if (next == 0) throw input.syntaxError("Unexpected end of catalogue");
            if (quoted) {
                if (escaped) escaped = false;
                else if (next == '\\') escaped = true;
                else if (next == quote) quoted = false;
                continue;
            }
            if (next == '"' || next == '\'') {
                quoted = true;
                quote = next;
            } else if (next == '[' || next == '{') {
                depth++;
            } else if (next == ']' || next == '}') {
                if (depth == 0) { input.back(); return; }
                depth--;
            } else if (next == ',' && depth == 0) {
                input.back();
                return;
            }
        } while (true);
    }
}
