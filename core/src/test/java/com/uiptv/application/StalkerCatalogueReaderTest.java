package com.uiptv.application;

import com.uiptv.service.ChannelService;
import com.uiptv.util.ReloadRequestScope;
import org.json.*;
import org.junit.jupiter.api.Test;
import java.io.StringReader;
import java.time.Duration;
import static org.junit.jupiter.api.Assertions.*;

class StalkerCatalogueReaderTest {
    @Test
    void shortPageWithNestedPaginationStillRequiresRemainingChannels() {
        var pagination = new JSONObject().put("total_items", 3).put("max_page_items", 2);
        var body = new JSONObject().put("js", new JSONObject()
                .put("data", new JSONArray().put(row("1"))).put("pagination", pagination));
        var page = new StalkerCatalogueReader().readPage(new StringReader(body.toString()));
        assertTrue(page.explicitlyPaged());
        assertEquals(2, page.pageSize());
    }

    private JSONObject row(String id) {
        return new JSONObject().put("id", id).put("name", "Station " + id).put("number", id)
                .put("cmd", "http://example.invalid/" + id).put("cmd_1", "").put("cmd_2", "")
                .put("cmd_3", "").put("logo", "").put("tv_genre_id", "provider-category")
                .put("provider_extra", new JSONObject().put("preserved", true));
    }
    @Test void streamingKeepsProviderMappingAndDeduplicationAndSkipsEnvelopeMetadata() {
        String json = new JSONObject().put("before", new JSONObject().put("escaped", "quote\\\"},]"))
                .put("js", new JSONObject().put("data", new JSONArray().put(row("7")).put(row("7")).put(row("8"))))
                .put("after", new JSONArray().put(new JSONObject().put("nested", new JSONArray().put("a,b")))).toString();
        try (var _ = new ReloadRequestScope(Duration.ofSeconds(5), Duration.ofSeconds(2), 4)) {
            var expected = ChannelService.getInstance().parseItvChannels(json, false);
            var actual = new StalkerCatalogueReader().read(new StringReader(json));
            assertEquals(2, actual.size());
            for (int i = 0; i < actual.size(); i++) {
                assertEquals(expected.get(i).getChannelId(), actual.get(i).getChannelId());
                assertEquals(expected.get(i).getCategoryId(), actual.get(i).getCategoryId());
                assertEquals(expected.get(i).getCmd(), actual.get(i).getCmd());
                assertEquals(expected.get(i).getExtraJson(), actual.get(i).getExtraJson());
            }
        }
    }
    @Test void nullAndMissingOptionalFieldsAreAcceptedByBothReaders() {
        JSONObject nullArtwork = new JSONObject().put("id", 17).put("name", "Fixture channel 17")
                .put("number", 12).put("logo", JSONObject.NULL).put("cmd_1", JSONObject.NULL)
                .put("cmd", "http://example.invalid/17").put("tv_genre_id", 23);
        JSONObject missingArtwork = new JSONObject().put("id", "18").put("name", JSONObject.NULL)
                .put("cmd", JSONObject.NULL).put("cmd_3", "http://example.invalid/18")
                .put("tv_genre_id", "23");
        String json = new JSONObject().put("js", new JSONObject().put("data",
                new JSONArray().put(nullArtwork).put(missingArtwork))).toString();

        try (var _ = new ReloadRequestScope(Duration.ZERO, Duration.ZERO, 0)) {
            var buffered = ChannelService.getInstance().parseItvChannels(json, false);
            var streamed = new StalkerCatalogueReader().read(new StringReader(json));
            for (var channels : java.util.List.of(buffered, streamed)) {
                assertEquals(2, channels.size());
                var first = channels.stream().filter(channel -> "17".equals(channel.getChannelId())).findFirst().orElseThrow();
                assertEquals("12", first.getNumber());
                assertEquals("23", first.getCategoryId());
                assertEquals("", first.getLogo());
                assertEquals("", first.getCmd_1());
                assertEquals("http://example.invalid/17", first.getCmd());

                var second = channels.stream().filter(channel -> "18".equals(channel.getChannelId())).findFirst().orElseThrow();
                assertEquals("18", second.getName());
                assertEquals("", second.getLogo());
                assertEquals("", second.getCmd());
                assertEquals("http://example.invalid/18", second.getCmd_3());
            }
        }
    }

    @Test void malformedLaterRowDoesNotReturnAPartialCatalogue() {
        String json = "{\"js\":{\"data\":[" + row("1") + ",{}]}}";
        try (var _ = new ReloadRequestScope(Duration.ofSeconds(5), Duration.ofSeconds(2), 4)) {
            StringReader reader = new StringReader(json);
            StalkerCatalogueReader catalogueReader = new StalkerCatalogueReader();
            assertThrows(JSONException.class, () -> catalogueReader.read(reader));
        }
    }
}
