package com.uiptv.ui;

import com.uiptv.model.Account;
import com.uiptv.model.Bookmark;
import com.uiptv.model.Category;
import com.uiptv.model.Channel;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

import static com.uiptv.util.StringUtils.isBlank;

final class BookmarkLookup {
    private final boolean allView;
    private final Map<String, IndexedBookmark> byChannelId = new HashMap<>();
    private final Map<String, IndexedBookmark> byCommand = new HashMap<>();
    private final Map<String, IndexedBookmark> byName = new HashMap<>();
    private final Map<LookupKey, IndexedBookmark> byCategoryIdAndCommand = new HashMap<>();
    private final Map<LookupKey, IndexedBookmark> byCategoryTitleAndCommand = new HashMap<>();
    private final Map<LookupKey, IndexedBookmark> byCategoryIdAndName = new HashMap<>();
    private final Map<LookupKey, IndexedBookmark> byCategoryTitleAndName = new HashMap<>();

    BookmarkLookup(List<Bookmark> bookmarks, Account.AccountAction listAction, boolean allView) {
        this.allView = allView;
        if (bookmarks == null) {
            return;
        }
        int position = 0;
        for (Bookmark bookmark : bookmarks) {
            if (bookmark == null) {
                continue;
            }
            Account.AccountAction bookmarkAction = bookmark.getAccountAction();
            if (bookmarkAction != null && bookmarkAction != listAction) {
                continue;
            }

            String channelId = exact(bookmark.getChannelId());
            String command = exact(bookmark.getCmd());
            String name = lower(bookmark.getChannelName());
            Category sourceCategory = Category.fromJson(bookmark.getCategoryJson());
            String categoryId = sourceCategory != null && !isBlank(sourceCategory.getCategoryId())
                    ? exact(sourceCategory.getCategoryId())
                    : exact(bookmark.getCategoryId());
            String categoryTitle = sourceCategory != null && !isBlank(sourceCategory.getTitle())
                    ? lower(sourceCategory.getTitle())
                    : lower(bookmark.getCategoryTitle());
            IndexedBookmark indexed = new IndexedBookmark(position++, bookmark);

            putFirst(byChannelId, channelId, indexed);
            if (allView) {
                putFirst(byCommand, command, indexed);
                if (isBlank(channelId) && isBlank(command)) {
                    putFirst(byName, name, indexed);
                }
            } else {
                putFirst(byCategoryIdAndCommand, categoryId, command, indexed);
                putFirst(byCategoryTitleAndCommand, categoryTitle, command, indexed);
                if (isBlank(channelId) && isBlank(command)) {
                    putFirst(byCategoryIdAndName, categoryId, name, indexed);
                    putFirst(byCategoryTitleAndName, categoryTitle, name, indexed);
                }
            }
        }
    }

    Bookmark find(Channel channel, String contextCategoryId, String contextCategoryTitle) {
        if (channel == null) {
            return null;
        }
        String channelId = exact(channel.getChannelId());
        String command = exact(channel.getCmd());
        String name = lower(channel.getName());
        String categoryId = exact(contextCategoryId);
        String categoryTitle = lower(contextCategoryTitle);

        IndexedBookmark match = byChannelId.get(channelId);
        if (allView) {
            match = earliest(match, byCommand.get(command));
            if (isBlank(channelId) && isBlank(command)) {
                match = earliest(match, byName.get(name));
            }
        } else {
            match = earliest(match, byCategoryIdAndCommand.get(new LookupKey(categoryId, command)));
            match = earliest(match, byCategoryTitleAndCommand.get(new LookupKey(categoryTitle, command)));
            if (isBlank(channelId) && isBlank(command)) {
                match = earliest(match, byCategoryIdAndName.get(new LookupKey(categoryId, name)));
                match = earliest(match, byCategoryTitleAndName.get(new LookupKey(categoryTitle, name)));
            }
        }
        return match == null ? null : match.bookmark();
    }

    private static void putFirst(Map<String, IndexedBookmark> index, String key, IndexedBookmark bookmark) {
        if (!isBlank(key)) {
            index.putIfAbsent(key, bookmark);
        }
    }

    private static void putFirst(Map<LookupKey, IndexedBookmark> index, String category, String value, IndexedBookmark bookmark) {
        if (!isBlank(category) && !isBlank(value)) {
            index.putIfAbsent(new LookupKey(category, value), bookmark);
        }
    }

    private static IndexedBookmark earliest(IndexedBookmark left, IndexedBookmark right) {
        if (left == null) {
            return right;
        }
        if (right == null || left.position() <= right.position()) {
            return left;
        }
        return right;
    }

    private static String exact(String value) {
        return value == null ? "" : value.trim();
    }

    private static String lower(String value) {
        return value == null ? "" : value.trim().toLowerCase();
    }

    private record LookupKey(String category, String value) {
    }

    private record IndexedBookmark(int position, Bookmark bookmark) {
    }
}