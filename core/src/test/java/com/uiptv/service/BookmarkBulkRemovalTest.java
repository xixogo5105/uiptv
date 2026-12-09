package com.uiptv.service;

import com.uiptv.db.BookmarkDb;
import com.uiptv.model.Bookmark;
import org.junit.jupiter.api.Test;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.Statement;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import java.util.stream.Collectors;

import static com.uiptv.db.SQLConnection.connect;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class BookmarkBulkRemovalTest extends DbBackedTest {

    @Test
    void removingSeveralBookmarksPublishesOneChangeNotification() throws Exception {
        BookmarkService service = BookmarkService.getInstance();
        Bookmark first = saveBookmark(service, "bulk-1");
        Bookmark second = saveBookmark(service, "bulk-2");
        service.recordRecentPlayback(first);
        service.recordRecentPlayback(second);
        first.setLogo("updated-logo");
        BookmarkDb.get().save(first);
        AtomicInteger notifications = new AtomicInteger();
        AtomicInteger notificationsAfterCommit = new AtomicInteger();
        AtomicReference<Set<String>> removedIds = new AtomicReference<>();
        BookmarkChangeListener listener = new BookmarkChangeListener() {
            @Override
            public void onBookmarksChanged(long revision, long updatedEpochMs) {
                notifications.incrementAndGet();
            }

            @Override
            public void onBookmarksChanged(long revision, long updatedEpochMs, Set<String> ids) {
                removedIds.set(ids);
                if (ids.stream().allMatch(id -> BookmarkDb.get().getById(id) == null)) {
                    notificationsAfterCommit.incrementAndGet();
                }
                onBookmarksChanged(revision, updatedEpochMs);
            }
        };
        service.addChangeListener(listener);

        try {
            long beforeRevision = service.getChangeRevision();
            List<String> actuallyRemoved = service.removeSavedBookmarks(
                    List.of(first.getDbId(), second.getDbId(), first.getDbId(), "missing"));

            assertEquals(List.of(first.getDbId(), second.getDbId()), actuallyRemoved);
            assertEquals(1, notifications.get());
            assertEquals(1, notificationsAfterCommit.get());
            assertEquals(beforeRevision + 1, service.getChangeRevision());
            assertEquals(Set.copyOf(actuallyRemoved), removedIds.get());
            assertNull(service.getBookmark(first.getDbId()));
            assertNull(service.getBookmark(second.getDbId()));
            assertEquals(0, countBookmarkOrderRows(first.getDbId()));
            assertEquals(0, countBookmarkOrderRows(second.getDbId()));

            Map<String, String> recentLogos = service.readRecentBookmarks().stream()
                    .collect(Collectors.toMap(Bookmark::getChannelId, Bookmark::getLogo));
            assertEquals("updated-logo", recentLogos.get("bulk-1"));
            assertEquals("original-logo", recentLogos.get("bulk-2"));
            assertTrue(service.removeSavedBookmarks(List.of("missing")).isEmpty());
            assertEquals(1, notifications.get());
        } finally {
            service.removeChangeListener(listener);
        }
    }

    @Test
    void bulkRemovalRollsBackSnapshotAndOrderChangesWhenDeleteFails() throws Exception {
        BookmarkService service = BookmarkService.getInstance();
        Bookmark first = saveBookmark(service, "rollback-1");
        Bookmark second = saveBookmark(service, "rollback-2");
        service.recordRecentPlayback(first);
        String oldSnapshot = readSnapshot(first);
        first.setLogo("updated-logo");
        BookmarkDb.get().save(first);
        AtomicInteger notifications = new AtomicInteger();
        BookmarkChangeListener listener = (revision, updatedEpochMs) -> notifications.incrementAndGet();
        service.addChangeListener(listener);
        long beforeRevision = service.getChangeRevision();

        try (Connection connection = connect(); Statement statement = connection.createStatement()) {
            statement.execute("CREATE TRIGGER fail_bulk_bookmark_delete BEFORE DELETE ON Bookmark "
                    + "WHEN OLD.id = " + second.getDbId()
                    + " BEGIN SELECT RAISE(ABORT, 'intentional bulk removal failure'); END");
        }

        try {
            assertThrows(RuntimeException.class,
                    () -> service.removeSavedBookmarks(List.of(first.getDbId(), second.getDbId())));

            assertNotNull(service.getBookmark(first.getDbId()));
            assertNotNull(service.getBookmark(second.getDbId()));
            assertEquals(1, countBookmarkOrderRows(first.getDbId()));
            assertEquals(1, countBookmarkOrderRows(second.getDbId()));
            assertEquals(oldSnapshot, readSnapshot(first));
            assertEquals(beforeRevision, service.getChangeRevision());
            assertEquals(0, notifications.get());
        } finally {
            service.removeChangeListener(listener);
        }
    }

    @Test
    void removesOneThousandBookmarksAcrossDatabaseParameterBatches() throws Exception {
        try (Connection connection = connect(); PreparedStatement statement = connection.prepareStatement(
                "INSERT INTO Bookmark (accountName, categoryTitle, channelId, channelName, logo, cmd, serverPortalUrl, categoryId) "
                        + "VALUES ('bulk-thousand', 'Favorites', ?, ?, '', ?, 'http://portal', 'sports')")) {
            connection.setAutoCommit(false);
            for (int index = 0; index < 1_000; index++) {
                String channelId = "bulk-channel-" + index;
                statement.setString(1, channelId);
                statement.setString(2, channelId);
                statement.setString(3, "cmd://" + channelId);
                statement.addBatch();
            }
            statement.executeBatch();
            connection.commit();
        }

        List<String> bookmarkIds = BookmarkDb.get().getBookmarksByAccountName("bulk-thousand").stream()
                .map(Bookmark::getDbId)
                .toList();
        AtomicInteger notifications = new AtomicInteger();
        BookmarkChangeListener listener = (revision, updatedEpochMs) -> notifications.incrementAndGet();
        BookmarkService service = BookmarkService.getInstance();
        service.addChangeListener(listener);

        try {
            List<String> removedIds = service.removeSavedBookmarks(bookmarkIds);

            assertEquals(1_000, removedIds.size());
            assertEquals(1, notifications.get());
            assertTrue(BookmarkDb.get().getBookmarksByAccountName("bulk-thousand").isEmpty());
        } finally {
            service.removeChangeListener(listener);
        }
    }

    private Bookmark saveBookmark(BookmarkService service, String channelId) {
        Bookmark bookmark = new Bookmark("bulk-account", "Favorites", channelId, channelId,
                "cmd://" + channelId, "http://portal", "sports");
        bookmark.setLogo("original-logo");
        service.save(bookmark);
        return service.getBookmark(bookmark);
    }

    private int countBookmarkOrderRows(String bookmarkDbId) throws Exception {
        try (Connection connection = connect(); PreparedStatement statement = connection.prepareStatement(
                "SELECT COUNT(*) FROM BookmarkOrder WHERE bookmark_db_id = ?")) {
            statement.setString(1, bookmarkDbId);
            try (ResultSet resultSet = statement.executeQuery()) {
                return resultSet.next() ? resultSet.getInt(1) : 0;
            }
        }
    }

    private String readSnapshot(Bookmark bookmark) throws Exception {
        try (Connection connection = connect(); PreparedStatement statement = connection.prepareStatement(
                "SELECT snapshotJson FROM BookmarkPlayHistory WHERE accountName = ? AND accountAction = 'itv' AND channelId = ?")) {
            statement.setString(1, bookmark.getAccountName());
            statement.setString(2, bookmark.getChannelId());
            try (ResultSet resultSet = statement.executeQuery()) {
                return resultSet.next() ? resultSet.getString(1) : null;
            }
        }
    }
}