package com.uiptv.db;

import com.uiptv.model.Account;
import com.uiptv.model.Bookmark;
import com.uiptv.model.BookmarkCategory;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.Collection;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;

import static com.uiptv.db.DatabaseUtils.DbTable.*;
import static com.uiptv.db.DatabaseUtils.insertTableSql;
import static com.uiptv.db.DatabaseUtils.updateTableSql;
import static com.uiptv.db.SQLConnection.connect;
import static com.uiptv.util.StringUtils.isNotBlank;

public class BookmarkDb extends BaseDb {
    private static BookmarkDb instance;
    private static final int BULK_ID_BATCH_SIZE = 500;
    private static final String DELETE_FROM = "DELETE FROM ";
    private static final String WHERE_BOOKMARK_DB_ID = " WHERE bookmark_db_id = ?";
    private static final String AND_NULLABLE_CATEGORY_ID = " AND (category_id = ? OR (category_id IS NULL AND ? IS NULL))";
    private static final String WHERE_NULLABLE_CATEGORY_ID = " WHERE (category_id = ? OR (category_id IS NULL AND ? IS NULL))";

    public static synchronized BookmarkDb get() {
        if (instance == null) {
            instance = new BookmarkDb();
        }
        return instance;
    }

    public BookmarkDb() {
        super(BOOKMARK_TABLE);
    }

    public List<Bookmark> getBookmarks() {
        return getBookmarksOrdered(null);
    }

    public List<Bookmark> getBookmarksPage(int offset, int limit) {
        if (limit <= 0) {
            return getBookmarksOrdered(null);
        }
        return getBookmarksOrdered(null, Math.max(0, offset), limit);
    }

    public List<Bookmark> getBookmarksByCategory(String categoryId) {
        return getBookmarksOrdered(categoryId);
    }

    public List<Bookmark> getRecentlyPlayedBookmarks(int limit) {
        return BookmarkPlayHistoryDb.readRecentBookmarks(limit);
    }

    public int countRecentlyPlayedBookmarks(int limit) {
        return getRecentlyPlayedBookmarks(limit).size();
    }

    public boolean hasBookmarkIdentity(Bookmark bookmark) {
        if (bookmark == null || bookmark.getAccountName() == null || bookmark.getChannelId() == null) {
            return false;
        }
        String accountAction = bookmark.getAccountAction() == null
                ? Account.AccountAction.itv.name()
                : bookmark.getAccountAction().name();
        String sql = "SELECT 1 FROM Bookmark WHERE accountName = ? AND channelId = ? "
                + "AND COALESCE(NULLIF(accountAction, ''), 'itv') = ? LIMIT 1";
        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(sql)) {
            statement.setString(1, bookmark.getAccountName());
            statement.setString(2, bookmark.getChannelId());
            statement.setString(3, accountAction);
            try (ResultSet resultSet = statement.executeQuery()) {
                return resultSet.next();
            }
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to check bookmark identity", e);
        }
    }

    public List<Bookmark> getBookmarksByAccountName(String accountName) {
        return getBookmarksOrderedByAccount(accountName, -1, -1);
    }

    public List<Bookmark> getBookmarksByAccountName(String accountName, int offset, int limit) {
        if (limit <= 0) {
            return getBookmarksOrderedByAccount(accountName, -1, -1);
        }
        return getBookmarksOrderedByAccount(accountName, Math.max(0, offset), limit);
    }

    private List<Bookmark> getBookmarksOrdered(String categoryId) {
        return getBookmarksOrdered(categoryId, -1, -1);
    }

    private List<Bookmark> getBookmarksOrdered(String categoryId, int offset, int limit) {
        List<Bookmark> bookmarks = new ArrayList<>();
        StringBuilder sql = new StringBuilder("SELECT b.*, bo.display_order FROM ")
                .append(BOOKMARK_TABLE.getTableName()).append(" b ")
                .append("LEFT JOIN (SELECT bookmark_db_id, MIN(display_order) AS display_order FROM ")
                .append(BOOKMARK_ORDER_TABLE.getTableName())
                .append(" GROUP BY bookmark_db_id) bo ON b.id = bo.bookmark_db_id ");

        if (categoryId != null) {
            sql.append("WHERE b.categoryId = ? ");
        }

        sql.append("ORDER BY CASE WHEN bo.display_order IS NULL THEN 1 ELSE 0 END, bo.display_order ASC, b.id ASC");
        if (limit > 0) {
            sql.append(" LIMIT ? OFFSET ? ");
        }

        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(sql.toString())) {
            int index = 1;
            if (categoryId != null) {
                statement.setString(index++, categoryId);
            }
            if (limit > 0) {
                statement.setInt(index++, Math.max(0, limit));
                statement.setInt(index, Math.max(0, offset));
            }
            try (ResultSet resultSet = statement.executeQuery()) {
                while (resultSet.next()) {
                    bookmarks.add(populate(resultSet));
                }
            }
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to execute query for ordered bookmarks", e);
        }
        return bookmarks;
    }

    private List<Bookmark> getBookmarksOrderedByAccount(String accountName, int offset, int limit) {
        List<Bookmark> bookmarks = new ArrayList<>();
        StringBuilder sql = new StringBuilder("SELECT b.*, bo.display_order FROM ")
                .append(BOOKMARK_TABLE.getTableName()).append(" b ")
                .append("LEFT JOIN (SELECT bookmark_db_id, MIN(display_order) AS display_order FROM ")
                .append(BOOKMARK_ORDER_TABLE.getTableName())
                .append(" GROUP BY bookmark_db_id) bo ON b.id = bo.bookmark_db_id ")
                .append("WHERE b.accountName = ? ")
                .append("ORDER BY CASE WHEN bo.display_order IS NULL THEN 1 ELSE 0 END, bo.display_order ASC, b.id ASC");
        if (limit > 0) {
            sql.append(" LIMIT ? OFFSET ? ");
        }

        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(sql.toString())) {
            statement.setString(1, accountName);
            if (limit > 0) {
                statement.setInt(2, Math.max(0, limit));
                statement.setInt(3, Math.max(0, offset));
            }
            try (ResultSet resultSet = statement.executeQuery()) {
                while (resultSet.next()) {
                    bookmarks.add(populate(resultSet));
                }
            }
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to execute query for ordered bookmarks by account", e);
        }
        return bookmarks;
    }

    public Bookmark getBookmarkById(Bookmark b) {
        List<Bookmark> bookmarks = getAll(" where accountName=? AND categoryTitle=? AND channelId=? AND channelName=?", new String[]{b.getAccountName(), b.getCategoryTitle(), b.getChannelId(), b.getChannelName()});
        return (bookmarks != null && !bookmarks.isEmpty()) ? bookmarks.get(0) : null;
    }

    public boolean save(Bookmark bookmark) {
        Bookmark existing = getBookmarkById(bookmark);
        if (existing != null) {
            bookmark.setDbId(existing.getDbId());
            update(bookmark);
            return false;
        } else {
            insert(bookmark);
            return true;
        }
    }

    public int saveAll(Collection<Bookmark> bookmarks) {
        List<Bookmark> items = bookmarks == null ? List.of() : bookmarks.stream()
                .filter(Objects::nonNull)
                .toList();
        if (items.isEmpty()) {
            return 0;
        }

        List<String> savedIds = new ArrayList<>(items.size());
        try (Connection conn = connect()) {
            conn.setAutoCommit(false);
            try {
                int nextDisplayOrder = getNextDisplayOrder(conn);
                String findSql = "SELECT id FROM Bookmark WHERE accountName=? AND categoryTitle=? AND channelId=? AND channelName=?";
                String insertOrderSql = "INSERT INTO BookmarkOrder (bookmark_db_id, category_id, display_order) VALUES (?, NULL, ?)";
                try (PreparedStatement findStatement = conn.prepareStatement(findSql);
                     PreparedStatement insertStatement = conn.prepareStatement(insertTableSql(BOOKMARK_TABLE), Statement.RETURN_GENERATED_KEYS);
                     PreparedStatement updateStatement = conn.prepareStatement(updateTableSql(BOOKMARK_TABLE));
                     PreparedStatement orderStatement = conn.prepareStatement(insertOrderSql)) {
                    for (Bookmark bookmark : items) {
                        findStatement.setString(1, bookmark.getAccountName());
                        findStatement.setString(2, bookmark.getCategoryTitle());
                        findStatement.setString(3, bookmark.getChannelId());
                        findStatement.setString(4, bookmark.getChannelName());
                        String existingId = null;
                        try (ResultSet resultSet = findStatement.executeQuery()) {
                            if (resultSet.next()) {
                                existingId = resultSet.getString(1);
                            }
                        }

                        if (existingId != null) {
                            int nextIndex = bindBookmark(updateStatement, bookmark);
                            updateStatement.setString(nextIndex, existingId);
                            updateStatement.executeUpdate();
                            savedIds.add(existingId);
                        } else {
                            bindBookmark(insertStatement, bookmark);
                            insertStatement.executeUpdate();
                            String newId;
                            try (ResultSet generatedKeys = insertStatement.getGeneratedKeys()) {
                                if (!generatedKeys.next()) {
                                    throw new SQLException("Unable to retrieve the inserted bookmark ID");
                                }
                                newId = generatedKeys.getString(1);
                            }
                            orderStatement.setString(1, newId);
                            orderStatement.setInt(2, nextDisplayOrder++);
                            orderStatement.executeUpdate();
                            savedIds.add(newId);
                        }
                    }
                }
                conn.commit();
            } catch (SQLException | RuntimeException error) {
                try {
                    conn.rollback();
                } catch (SQLException rollbackError) {
                    error.addSuppressed(rollbackError);
                }
                if (error instanceof SQLException sqlError) {
                    throw new DatabaseAccessException("Unable to save bookmarks in bulk", sqlError);
                }
                throw error;
            }
        } catch (SQLException error) {
            throw new DatabaseAccessException("Unable to save bookmarks in bulk", error);
        }

        for (int index = 0; index < items.size(); index++) {
            items.get(index).setDbId(savedIds.get(index));
        }
        return items.size();
    }

    public List<Bookmark> getByIds(Collection<String> bookmarkDbIds) {
        LinkedHashSet<String> requestedIds = new LinkedHashSet<>();
        if (bookmarkDbIds != null) {
            bookmarkDbIds.stream().filter(id -> isNotBlank(id)).forEach(requestedIds::add);
        }
        if (requestedIds.isEmpty()) {
            return List.of();
        }

        try (Connection conn = connect()) {
            return loadBookmarksByIds(conn, new ArrayList<>(requestedIds));
        } catch (SQLException error) {
            throw new DatabaseAccessException("Unable to load bookmarks in bulk", error);
        }
    }

    private int bindBookmark(PreparedStatement statement, Bookmark bookmark) throws SQLException {
        int i = 1;
        statement.setString(i++, bookmark.getAccountName());
        statement.setString(i++, bookmark.getCategoryTitle());
        statement.setString(i++, bookmark.getChannelId());
        statement.setString(i++, bookmark.getChannelName());
        statement.setString(i++, bookmark.getLogo());
        statement.setString(i++, bookmark.getCmd());
        statement.setString(i++, bookmark.getServerPortalUrl());
        statement.setString(i++, bookmark.getCategoryId());
        statement.setString(i++, bookmark.getAccountAction() != null ? bookmark.getAccountAction().name() : null);
        statement.setString(i++, bookmark.getDrmType());
        statement.setString(i++, bookmark.getDrmLicenseUrl());
        statement.setString(i++, bookmark.getClearKeysJson());
        statement.setString(i++, bookmark.getInputstreamaddon());
        statement.setString(i++, bookmark.getManifestType());
        statement.setString(i++, bookmark.getCategoryJson());
        statement.setString(i++, bookmark.getChannelJson());
        statement.setString(i++, bookmark.getVodJson());
        statement.setString(i++, bookmark.getSeriesJson());
        return i;
    }

    private int getNextDisplayOrder(Connection conn) throws SQLException {
        String sql = "SELECT COALESCE(MAX(display_order), 0) + 1 FROM " + BOOKMARK_ORDER_TABLE.getTableName();
        try (PreparedStatement statement = conn.prepareStatement(sql); ResultSet resultSet = statement.executeQuery()) {
            return resultSet.next() ? resultSet.getInt(1) : 1;
        }
    }

    private void insert(Bookmark bookmark) {
        String sql = insertTableSql(BOOKMARK_TABLE);
        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(sql)) {
            int i = 1;
            statement.setString(i++, bookmark.getAccountName());
            statement.setString(i++, bookmark.getCategoryTitle());
            statement.setString(i++, bookmark.getChannelId());
            statement.setString(i++, bookmark.getChannelName());
            statement.setString(i++, bookmark.getLogo());
            statement.setString(i++, bookmark.getCmd());
            statement.setString(i++, bookmark.getServerPortalUrl());
            statement.setString(i++, bookmark.getCategoryId());
            statement.setString(i++, bookmark.getAccountAction() != null ? bookmark.getAccountAction().name() : null); // New field
            statement.setString(i++, bookmark.getDrmType());
            statement.setString(i++, bookmark.getDrmLicenseUrl());
            statement.setString(i++, bookmark.getClearKeysJson());
            statement.setString(i++, bookmark.getInputstreamaddon());
            statement.setString(i++, bookmark.getManifestType());
            statement.setString(i++, bookmark.getCategoryJson());
            statement.setString(i++, bookmark.getChannelJson());
            statement.setString(i++, bookmark.getVodJson());
            statement.setString(i++, bookmark.getSeriesJson());
            statement.execute();
            // Retrieve the generated ID for the new bookmark
            try (ResultSet rs = statement.getGeneratedKeys()) {
                if (rs.next()) {
                    bookmark.setDbId(rs.getString(1));
                }
            }
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to execute insert query for bookmark", e);
        }
    }

    private void update(Bookmark bookmark) {
        String sql = "UPDATE " + BOOKMARK_TABLE.getTableName() + " SET accountName=?, categoryTitle=?, channelId=?, channelName=?, logo=?, cmd=?, serverPortalUrl=?, categoryId=?, accountAction=?, drmType=?, drmLicenseUrl=?, clearKeysJson=?, inputstreamaddon=?, manifestType=?, categoryJson=?, channelJson=?, vodJson=?, seriesJson=? WHERE id=?";
        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(sql)) {
            int i = 1;
            statement.setString(i++, bookmark.getAccountName());
            statement.setString(i++, bookmark.getCategoryTitle());
            statement.setString(i++, bookmark.getChannelId());
            statement.setString(i++, bookmark.getChannelName());
            statement.setString(i++, bookmark.getLogo());
            statement.setString(i++, bookmark.getCmd());
            statement.setString(i++, bookmark.getServerPortalUrl());
            statement.setString(i++, bookmark.getCategoryId());
            statement.setString(i++, bookmark.getAccountAction() != null ? bookmark.getAccountAction().name() : null); // New field
            statement.setString(i++, bookmark.getDrmType());
            statement.setString(i++, bookmark.getDrmLicenseUrl());
            statement.setString(i++, bookmark.getClearKeysJson());
            statement.setString(i++, bookmark.getInputstreamaddon());
            statement.setString(i++, bookmark.getManifestType());
            statement.setString(i++, bookmark.getCategoryJson());
            statement.setString(i++, bookmark.getChannelJson());
            statement.setString(i++, bookmark.getVodJson());
            statement.setString(i++, bookmark.getSeriesJson());
            statement.setString(i++, bookmark.getDbId());
            statement.execute();
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to execute update query for bookmark", e);
        }
    }

    public void delete(Bookmark bookmark) {
        if (isNotBlank(bookmark.getDbId())) {
            delete(bookmark.getDbId());
            return;
        }
        deleteBookmark(bookmark);
    }

    @Override
    public void delete(String id) {
        deleteMatchingBookmarks("id=?", id);
    }

    public List<String> deleteByIds(Collection<String> bookmarkDbIds) {
        LinkedHashSet<String> requestedIds = new LinkedHashSet<>();
        if (bookmarkDbIds != null) {
            bookmarkDbIds.stream().filter(id -> isNotBlank(id)).forEach(requestedIds::add);
        }
        if (requestedIds.isEmpty()) {
            return List.of();
        }

        try (Connection conn = connect()) {
            conn.setAutoCommit(false);
            try {
                List<String> requested = new ArrayList<>(requestedIds);
                List<Bookmark> bookmarks = loadBookmarksByIds(conn, requested);
                if (bookmarks.isEmpty()) {
                    conn.rollback();
                    return List.of();
                }

                BookmarkPlayHistoryDb.preserveSnapshots(conn, bookmarks);
                List<String> deletedIds = bookmarks.stream()
                        .map(Bookmark::getDbId)
                        .filter(Objects::nonNull)
                        .toList();
                deleteRowsByIds(conn, "DELETE FROM BookmarkOrder WHERE bookmark_db_id IN (%s)", deletedIds);
                deleteRowsByIds(conn, "DELETE FROM Bookmark WHERE id IN (%s)", deletedIds);
                conn.commit();
                return deletedIds;
            } catch (SQLException | RuntimeException error) {
                try {
                    conn.rollback();
                } catch (SQLException rollbackError) {
                    error.addSuppressed(rollbackError);
                }
                if (error instanceof SQLException sqlError) {
                    throw new DatabaseAccessException("Unable to remove bookmarks in bulk", sqlError);
                }
                throw error;
            }
        } catch (SQLException error) {
            throw new DatabaseAccessException("Unable to remove bookmarks in bulk", error);
        }
    }

    private List<Bookmark> loadBookmarksByIds(Connection conn, List<String> bookmarkDbIds) throws SQLException {
        Map<String, Bookmark> bookmarksById = new HashMap<>();
        for (int start = 0; start < bookmarkDbIds.size(); start += BULK_ID_BATCH_SIZE) {
            List<String> batch = bookmarkDbIds.subList(start, Math.min(start + BULK_ID_BATCH_SIZE, bookmarkDbIds.size()));
            String sql = "SELECT * FROM Bookmark WHERE id IN (" + placeholders(batch.size()) + ")";
            try (PreparedStatement statement = conn.prepareStatement(sql)) {
                for (int index = 0; index < batch.size(); index++) {
                    statement.setString(index + 1, batch.get(index));
                }
                try (ResultSet resultSet = statement.executeQuery()) {
                    while (resultSet.next()) {
                        Bookmark bookmark = populate(resultSet);
                        bookmarksById.put(bookmark.getDbId(), bookmark);
                    }
                }
            }
        }
        return bookmarkDbIds.stream()
                .map(bookmarksById::get)
                .filter(Objects::nonNull)
                .toList();
    }

    private void deleteRowsByIds(Connection conn, String sqlTemplate, List<String> bookmarkDbIds) throws SQLException {
        for (int start = 0; start < bookmarkDbIds.size(); start += BULK_ID_BATCH_SIZE) {
            List<String> batch = bookmarkDbIds.subList(start, Math.min(start + BULK_ID_BATCH_SIZE, bookmarkDbIds.size()));
            String sql = sqlTemplate.formatted(placeholders(batch.size()));
            executeParameterizedUpdate(conn, sql, batch.toArray(String[]::new));
        }
    }

    private String placeholders(int count) {
        return String.join(",", java.util.Collections.nCopies(count, "?"));
    }

    private void deleteBookmark(Bookmark b) {
        deleteMatchingBookmarks("accountName=? AND categoryTitle=? AND channelId=? AND channelName=?",
                b.getAccountName(), b.getCategoryTitle(), b.getChannelId(), b.getChannelName());
    }

    private void deleteMatchingBookmarks(String predicate, String... values) {
        try (Connection conn = connect()) {
            deleteMatchingBookmarksTransaction(conn, predicate, values);
        } catch (SQLException error) {
            throw new DatabaseAccessException("Unable to delete bookmark and its order rows", error);
        }
    }

    private void deleteMatchingBookmarksTransaction(Connection conn, String predicate, String... values) throws SQLException {
        conn.setAutoCommit(false);
        try {
            for (String sql : List.of(
                    "DELETE FROM BookmarkOrder WHERE bookmark_db_id IN (SELECT id FROM Bookmark WHERE " + predicate + ")",
                    "DELETE FROM Bookmark WHERE " + predicate)) {
                executeParameterizedUpdate(conn, sql, values);
            }
            conn.commit();
        } catch (SQLException error) {
            conn.rollback();
            throw error;
        }
    }

    private void executeParameterizedUpdate(Connection conn, String sql, String... values) throws SQLException {
        try (PreparedStatement statement = conn.prepareStatement(sql)) {
            for (int i = 0; i < values.length; i++) statement.setString(i + 1, values[i]);
            statement.executeUpdate();
        }
    }

    public void deleteByAccountName(String accountName) {
        deleteMatchingBookmarks("accountName=?", accountName);
    }

    @Override
    Bookmark populate(ResultSet resultSet) {
        Bookmark bookmark = new Bookmark(
                nullSafeString(resultSet, "accountName"),
                nullSafeString(resultSet, "categoryTitle"),
                nullSafeString(resultSet, "channelId"),
                nullSafeString(resultSet, "channelName"),
                nullSafeString(resultSet, "cmd"),
                nullSafeString(resultSet, "serverPortalUrl"),
                nullSafeString(resultSet, "categoryId"));
        bookmark.setDbId(nullSafeString(resultSet, "id"));
        String accountActionStr = nullSafeString(resultSet, "accountAction");
        if (isNotBlank(accountActionStr)) {
            bookmark.setAccountAction(Account.AccountAction.valueOf(accountActionStr));
        }
        bookmark.setLogo(nullSafeString(resultSet, "logo"));
        bookmark.setDrmType(nullSafeString(resultSet, "drmType"));
        bookmark.setDrmLicenseUrl(nullSafeString(resultSet, "drmLicenseUrl"));
        bookmark.setClearKeysJson(nullSafeString(resultSet, "clearKeysJson"));
        bookmark.setInputstreamaddon(nullSafeString(resultSet, "inputstreamaddon"));
        bookmark.setManifestType(nullSafeString(resultSet, "manifestType"));
        bookmark.setCategoryJson(nullSafeString(resultSet, "categoryJson"));
        bookmark.setChannelJson(nullSafeString(resultSet, "channelJson"));
        bookmark.setVodJson(nullSafeString(resultSet, "vodJson"));
        bookmark.setSeriesJson(nullSafeString(resultSet, "seriesJson"));
        return bookmark;
    }

    public void saveBookmarkOrder(String bookmarkDbId, int displayOrder) {
        String deleteSql = DELETE_FROM + BOOKMARK_ORDER_TABLE.getTableName() + WHERE_BOOKMARK_DB_ID;
        String insertSql = "INSERT INTO " + BOOKMARK_ORDER_TABLE.getTableName() + " (bookmark_db_id, category_id, display_order) VALUES (?, NULL, ?)";

        Connection conn = null;
        try {
            conn = connect();
            conn.setAutoCommit(false);

            try (PreparedStatement deleteStmt = conn.prepareStatement(deleteSql)) {
                deleteStmt.setString(1, bookmarkDbId);
                deleteStmt.executeUpdate();
            }

            try (PreparedStatement insertStmt = conn.prepareStatement(insertSql)) {
                insertStmt.setString(1, bookmarkDbId);
                insertStmt.setInt(2, displayOrder);
                insertStmt.executeUpdate();
            }
            conn.commit();
        } catch (SQLException e) {
            try {
                conn.rollback();
            } catch (SQLException ex) {
                throw new DatabaseAccessException("Failed to rollback transaction", ex);
            }
            throw new DatabaseAccessException("Unable to save bookmark order", e);
        } finally {
            closeConnection(conn);
        }
    }

    public void updateBookmarkOrders(Map<String, Integer> bookmarkOrders) {
        String deleteSql = DELETE_FROM + BOOKMARK_ORDER_TABLE.getTableName();
        String insertSql = "INSERT INTO " + BOOKMARK_ORDER_TABLE.getTableName() + " (bookmark_db_id, category_id, display_order) VALUES (?, NULL, ?)";

        Connection conn = null;
        try {
            conn = connect();
            conn.setAutoCommit(false);

            try (PreparedStatement deleteStmt = conn.prepareStatement(deleteSql)) {
                deleteStmt.executeUpdate();
            }

            try (PreparedStatement insertStmt = conn.prepareStatement(insertSql)) {
                List<Map.Entry<String, Integer>> orderedEntries = bookmarkOrders.entrySet().stream()
                        .filter(entry -> isNotBlank(entry.getKey()) && entry.getValue() != null)
                        .sorted(Comparator.comparingInt(Map.Entry::getValue))
                        .toList();
                for (Map.Entry<String, Integer> entry : orderedEntries) {
                    insertStmt.setString(1, entry.getKey());
                    insertStmt.setInt(2, entry.getValue());
                    insertStmt.addBatch();
                }
                insertStmt.executeBatch();
            }
            conn.commit();
        } catch (SQLException e) {
            try {
                conn.rollback();
            } catch (SQLException ex) {
                throw new DatabaseAccessException("Failed to rollback transaction", ex);
            }
            throw new DatabaseAccessException("Unable to update bookmark orders", e);
        } finally {
            closeConnection(conn);
        }
    }

    private void closeConnection(Connection conn) {
        if (conn == null) {
            return;
        }
        try {
            conn.close();
        } catch (SQLException _) {
            // Best-effort close: connection cleanup failure should not mask the original DB result.
        }
    }

    public void deleteBookmarkOrder(String bookmarkDbId, String categoryId) {
        String sql = DELETE_FROM + BOOKMARK_ORDER_TABLE.getTableName() + WHERE_BOOKMARK_DB_ID + AND_NULLABLE_CATEGORY_ID;
        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(sql)) {
            statement.setString(1, bookmarkDbId);
            if (categoryId == null) {
                statement.setNull(2, java.sql.Types.VARCHAR);
                statement.setNull(3, java.sql.Types.VARCHAR);
            } else {
                statement.setString(2, categoryId);
                statement.setString(3, categoryId);
            }
            statement.execute();
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to delete bookmark order", e);
        }
    }

    public void deleteBookmarkOrders(String bookmarkDbId) {
        String sql = DELETE_FROM + BOOKMARK_ORDER_TABLE.getTableName() + WHERE_BOOKMARK_DB_ID;
        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(sql)) {
            statement.setString(1, bookmarkDbId);
            statement.execute();
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to delete bookmark orders", e);
        }
    }

    public int getNextDisplayOrder() {
        String sql = "SELECT COALESCE(MAX(display_order), 0) + 1 FROM " + BOOKMARK_ORDER_TABLE.getTableName();
        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(sql)) {
            try (ResultSet resultSet = statement.executeQuery()) {
                if (resultSet.next()) {
                    return resultSet.getInt(1);
                }
            }
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to read next bookmark display order", e);
        }
        return 1;
    }

    public void deleteBookmarkOrdersByCategory(String categoryId) {
        String sql = DELETE_FROM + BOOKMARK_ORDER_TABLE.getTableName() + WHERE_NULLABLE_CATEGORY_ID;
        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(sql)) {
            if (categoryId == null) {
                statement.setNull(1, java.sql.Types.VARCHAR);
                statement.setNull(2, java.sql.Types.VARCHAR);
            } else {
                statement.setString(1, categoryId);
                statement.setString(2, categoryId);
            }
            statement.execute();
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to delete bookmark orders by category", e);
        }
    }

    public void saveCategory(BookmarkCategory category) {
        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(insertTableSql(BOOKMARK_CATEGORY_TABLE))) {
            statement.setString(1, category.getName());
            statement.execute();
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to execute query", e);
        }
    }

    public void deleteCategory(BookmarkCategory category) {
        try (Connection conn = connect()) {
            deleteCategoryTransaction(conn, category);
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to execute delete query", e);
        }
    }

    private void deleteCategoryTransaction(Connection conn, BookmarkCategory category) throws SQLException {
        conn.setAutoCommit(false);
        try {
            // categoryId is the user's bookmark group, not the provider category in categoryJson.
            for (String sql : List.of("UPDATE Bookmark SET categoryId=NULL WHERE categoryId=?",
                    "DELETE FROM BookmarkOrder WHERE category_id=?", "DELETE FROM BookmarkCategory WHERE id=?")) {
                executeParameterizedUpdate(conn, sql, category.getId());
            }
            conn.commit();
        } catch (SQLException error) {
            conn.rollback();
            throw error;
        }
    }

    public List<BookmarkCategory> getAllCategories() {
        List<BookmarkCategory> categories = new ArrayList<>();
        String sql = "SELECT * FROM " + BOOKMARK_CATEGORY_TABLE.getTableName();
        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(sql); ResultSet resultSet = statement.executeQuery()) {
            while (resultSet.next()) {
                BookmarkCategory category = new BookmarkCategory(
                        resultSet.getString("id"),
                        resultSet.getString("name")
                );
                categories.add(category);
            }
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to execute query", e);
        }
        return categories;
    }
}
