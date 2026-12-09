package com.uiptv.service;

import java.util.Set;

@FunctionalInterface
public interface BookmarkChangeListener {
    void onBookmarksChanged(long revision, long updatedEpochMs);

    default void onBookmarksChanged(long revision, long updatedEpochMs, Set<String> removedBookmarkIds) {
        onBookmarksChanged(revision, updatedEpochMs);
    }
}

