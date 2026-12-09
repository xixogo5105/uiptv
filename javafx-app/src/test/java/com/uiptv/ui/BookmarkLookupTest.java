package com.uiptv.ui;

import com.uiptv.model.Account;
import com.uiptv.model.Bookmark;
import com.uiptv.model.Channel;
import org.junit.jupiter.api.Test;

import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;

class BookmarkLookupTest {

    @Test
    void preservesFirstMatchingBookmarkOrderAcrossIdentityIndexes() {
        Bookmark commandMatch = bookmark("other-id", "cmd://shared", "Command match", "sports", "Sports");
        Bookmark idMatch = bookmark("channel-id", "cmd://other", "ID match", "sports", "Sports");
        Channel channel = channel("channel-id", "cmd://shared", "Channel");

        Bookmark match = new BookmarkLookup(List.of(commandMatch, idMatch), Account.AccountAction.itv, false)
                .find(channel, "sports", "Sports");

        assertSame(commandMatch, match);
    }

    @Test
    void matchesCategoryTitleAndNameFallbackWithoutScanningBookmarks() {
        Bookmark fallback = bookmark("", "", "No provider identity", "different-id", "Sports");
        Channel channel = channel("", "", "No provider identity");

        Bookmark match = new BookmarkLookup(List.of(fallback), Account.AccountAction.itv, false)
                .find(channel, "current-id", "sports");
        Bookmark categoryMismatch = new BookmarkLookup(List.of(fallback), Account.AccountAction.itv, false)
                .find(channel, "current-id", "News");

        assertSame(fallback, match);
        assertNull(categoryMismatch);
    }

    @Test
    void allCategoryViewMatchesCommandAcrossCategories() {
        Bookmark bookmark = bookmark("different-id", "cmd://shared", "Channel", "sports", "Sports");
        Channel channel = channel("channel-id", "cmd://shared", "Channel");

        Bookmark match = new BookmarkLookup(List.of(bookmark), Account.AccountAction.itv, true)
                .find(channel, "news", "News");

        assertEquals(bookmark, match);
    }

    private static Bookmark bookmark(String channelId, String cmd, String name, String categoryId, String categoryTitle) {
        return new Bookmark("account", categoryTitle, channelId, name, cmd, "http://portal", categoryId);
    }

    private static Channel channel(String channelId, String cmd, String name) {
        Channel channel = new Channel();
        channel.setChannelId(channelId);
        channel.setCmd(cmd);
        channel.setName(name);
        return channel;
    }
}