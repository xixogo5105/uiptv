package com.uiptv.service;

import com.uiptv.db.BookmarkDb;
import com.uiptv.model.Account;
import com.uiptv.model.Bookmark;
import org.junit.jupiter.api.Test;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;

import static com.uiptv.db.SQLConnection.connect;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class BookmarkBulkSaveTest extends DbBackedTest {

    @Test
    void bulkSaveAddsAndUpdatesBookmarksWithOnePostCommitNotification() throws Exception {
        BookmarkService service = BookmarkService.getInstance();
        Bookmark existing = bookmark("existing", "favorites-old");
        service.save(existing);
        Bookmark savedExisting = service.getBookmark(existing);
        String existingId = savedExisting.getDbId();
        savedExisting.setCategoryId("favorites-new");
        savedExisting.setLogo("updated-logo");

        Bookmark added = bookmark("added", "favorites-new");
        Bookmark duplicate = bookmark("added", "favorites-new");
        AtomicInteger notifications = new AtomicInteger();
        AtomicBoolean listenerSawCommittedBatch = new AtomicBoolean();
        BookmarkChangeListener listener = new BookmarkChangeListener() {
            @Override
            public void onBookmarksChanged(long revision, long updatedEpochMs) {
                notifications.incrementAndGet();
                Bookmark persistedExisting = BookmarkDb.get().getBookmarkById(existing);
                Bookmark persistedAdded = BookmarkDb.get().getBookmarkById(added);
                listenerSawCommittedBatch.set(persistedExisting != null
                        && "favorites-new".equals(persistedExisting.getCategoryId())
                        && persistedAdded != null
                        && countBookmarkOrderRows(persistedAdded.getDbId()) == 1);
            }

            @Override
            public void onBookmarksChanged(long revision, long updatedEpochMs, Set<String> removedBookmarkIds) {
                onBookmarksChanged(revision, updatedEpochMs);
            }
        };
        service.addChangeListener(listener);

        try {
            long beforeRevision = service.getChangeRevision();
            service.saveAll(List.of(savedExisting, added, duplicate));

            assertEquals(1, notifications.get());
            assertTrue(listenerSawCommittedBatch.get());
            assertEquals(beforeRevision + 1, service.getChangeRevision());
            assertEquals(existingId, savedExisting.getDbId());
            assertEquals(added.getDbId(), duplicate.getDbId());
            assertEquals(2, service.read().stream()
                    .filter(item -> "bulk-save-account".equals(item.getAccountName()))
                    .count());
            assertEquals("updated-logo", service.getBookmark(existing).getLogo());
            assertEquals("favorites-new", service.getBookmark(existing).getCategoryId());
            assertEquals(1, countBookmarkOrderRows(existingId));
            assertEquals(1, countBookmarkOrderRows(added.getDbId()));
        } finally {
            service.removeChangeListener(listener);
        }
    }

    @Test
    void bulkSaveRollsBackEveryRowAndPublishesNoNotificationOnFailure() throws Exception {
        BookmarkService service = BookmarkService.getInstance();
        Bookmark existing = bookmark("existing-before-failure", "favorites-old");
        service.save(existing);
        Bookmark savedExisting = service.getBookmark(existing);
        Bookmark attemptedUpdate = service.getBookmark(existing);
        attemptedUpdate.setCategoryId("favorites-new");
        Bookmark failingInsert = bookmark("fail-bulk-save", "favorites-new");
        AtomicInteger notifications = new AtomicInteger();
        BookmarkChangeListener listener = (revision, updatedEpochMs) -> notifications.incrementAndGet();
        service.addChangeListener(listener);
        long beforeRevision = service.getChangeRevision();

        try (Connection connection = connect(); Statement statement = connection.createStatement()) {
            statement.execute("CREATE TRIGGER fail_bulk_bookmark_insert BEFORE INSERT ON Bookmark "
                    + "WHEN NEW.channelId = 'fail-bulk-save' "
                    + "BEGIN SELECT RAISE(ABORT, 'intentional bulk save failure'); END");
        }

        try {
            assertThrows(RuntimeException.class, () -> service.saveAll(List.of(attemptedUpdate, failingInsert)));

            Bookmark persistedExisting = service.getBookmark(existing);
            assertNotNull(persistedExisting);
            assertEquals("favorites-old", persistedExisting.getCategoryId());
            assertTrue(service.read().stream().noneMatch(item -> "fail-bulk-save".equals(item.getChannelId())));
            assertEquals(1, countBookmarkOrderRows(savedExisting.getDbId()));
            assertEquals(beforeRevision, service.getChangeRevision());
            assertEquals(0, notifications.get());
        } finally {
            service.removeChangeListener(listener);
        }
    }

    @Test
    void bulkSaveHandlesOneThousandBookmarksInOneNotification() throws Exception {
        List<Bookmark> bookmarks = new ArrayList<>(1_000);
        for (int index = 0; index < 1_000; index++) {
            bookmarks.add(bookmark("bulk-save-" + index, "favorites"));
        }

        BookmarkService service = BookmarkService.getInstance();
        AtomicInteger notifications = new AtomicInteger();
        BookmarkChangeListener listener = (revision, updatedEpochMs) -> notifications.incrementAndGet();
        service.addChangeListener(listener);
        try {
            service.saveAll(bookmarks);

            assertEquals(1, notifications.get());
            assertTrue(bookmarks.stream().allMatch(bookmark -> bookmark.getDbId() != null));
            assertEquals(1_000, service.getBookmarksByAccountName("bulk-save-account").size());
            assertEquals(1_000, countBookmarkOrderRowsForAccount("bulk-save-account"));
        } finally {
            service.removeChangeListener(listener);
        }
    }

    private Bookmark bookmark(String channelId, String categoryId) {
        Bookmark bookmark = new Bookmark("bulk-save-account", "Sports", channelId, channelId,
                "cmd://" + channelId, "http://portal", "source-category");
        bookmark.setAccountAction(Account.AccountAction.itv);
        bookmark.setCategoryId(categoryId);
        bookmark.setCategoryJson("{\"catalogCacheEnabledAtSave\":true}");
        return bookmark;
    }

    private int countBookmarkOrderRows(String bookmarkDbId) {
        try (Connection connection = connect(); PreparedStatement statement = connection.prepareStatement(
                "SELECT COUNT(*) FROM BookmarkOrder WHERE bookmark_db_id = ?")) {
            statement.setString(1, bookmarkDbId);
            try (ResultSet resultSet = statement.executeQuery()) {
                return resultSet.next() ? resultSet.getInt(1) : 0;
            }
        } catch (Exception error) {
            throw new RuntimeException(error);
        }
    }

    private int countBookmarkOrderRowsForAccount(String accountName) throws Exception {
        try (Connection connection = connect(); PreparedStatement statement = connection.prepareStatement(
                "SELECT COUNT(*) FROM BookmarkOrder WHERE bookmark_db_id IN (SELECT id FROM Bookmark WHERE accountName = ?)")) {
            statement.setString(1, accountName);
            try (ResultSet resultSet = statement.executeQuery()) {
                return resultSet.next() ? resultSet.getInt(1) : 0;
            }
        }
    }
}