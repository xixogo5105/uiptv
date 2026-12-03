package com.uiptv.db;

import com.uiptv.model.Account;
import com.uiptv.model.Category;
import com.uiptv.model.Channel;
import com.uiptv.util.ReloadRequestScope;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

import static com.uiptv.db.DatabaseUtils.DbTable.CATEGORY_TABLE;
import static com.uiptv.db.DatabaseUtils.DbTable.CHANNEL_TABLE;
import static com.uiptv.db.DatabaseUtils.DbTable.SERIES_CATEGORY_TABLE;
import static com.uiptv.db.DatabaseUtils.DbTable.VOD_CATEGORY_TABLE;
import static com.uiptv.db.DatabaseUtils.updateTableSql;
import static com.uiptv.db.DatabaseUtils.insertTableSql;
import static com.uiptv.db.SQLConnection.connect;

public class CategoryDb extends BaseDb {
    private static CategoryDb instance;


    public static synchronized CategoryDb get() {
        if (instance == null) {
            instance = new CategoryDb();
        }
        return instance;
    }

    public CategoryDb() {
        super(CATEGORY_TABLE);
    }

    public List<Category> getCategories(Account account) {
        if (account == null || account.getAction() == null || account.getDbId() == null) {
            return List.of();
        }
        return getAll(" WHERE accountType=? AND accountId=?", new String[]{account.getAction().name(), account.getDbId()});
    }

    public List<Category> getAllAccountCategories(String accountId) {
        return getAll(" WHERE accountId=?", new String[]{accountId});
    }

    public Category getCategoryByDbId(String dbId, Account account) {
        if (account == null || account.getAction() == null || account.getDbId() == null) {
            return null;
        }
        List<Category> categories = getAll(
                " WHERE id=? AND accountType=? AND accountId=?",
                new String[]{dbId, account.getAction().name(), account.getDbId()}
        );
        return (categories != null && !categories.isEmpty()) ? categories.get(0) : null;
    }

    public void saveAll(List<Category> categories, Account account) {
        if (account == null || account.getAction() == null || account.getDbId() == null) {
            return;
        }
        deleteByAccount(account);
        categories.forEach(c -> insert(c, account));
    }

    public void deleteByAccount(Account account) {
        if (account == null || account.getAction() == null || account.getDbId() == null) {
            return;
        }
        String sql = "DELETE FROM " + CATEGORY_TABLE.getTableName() + " WHERE accountId=? AND accountType=?";
        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(sql)) {
            statement.setString(1, account.getDbId());
            statement.setString(2, account.getAction().name());
            statement.execute();
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to execute delete all query", e);
        }
    }

    public void insert(Category category, Account account) {
        if (account == null || account.getAction() == null || account.getDbId() == null) {
            return;
        }
        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(insertTableSql(CATEGORY_TABLE))) {
            bindCategory(statement, category, account);
            statement.execute();
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to execute query", e);
        }
    }

    public int replaceStalkerLiveCache(Account account, List<Category> categories,
                                       Map<String, List<Channel>> channelsByProviderCategory) {
        String accountScope = " WHERE accountId=? AND accountType=?";
        String categoryTable = CATEGORY_TABLE.getTableName();
        String deleteChannels = "DELETE FROM " + CHANNEL_TABLE.getTableName()
                + " WHERE categoryId IN (SELECT id FROM " + categoryTable + accountScope + ")";
        String deleteCategories = "DELETE FROM " + categoryTable + accountScope;
        String selectCategories = "SELECT id, categoryId FROM " + categoryTable + accountScope;
        try (Connection connection = connect()) {
            connection.setAutoCommit(false);
            try {
                executeInScope(connection, deleteChannels, account);
                executeInScope(connection, deleteCategories, account);
                try (PreparedStatement insert = connection.prepareStatement(insertTableSql(CATEGORY_TABLE))) {
                    Set<String> providerIds = new HashSet<>();
                    for (Category category : categories) {
                        if (!providerIds.add(category.getCategoryId())) continue;
                        bindCategory(insert, category, account);
                        insert.addBatch();
                    }
                    insert.executeBatch();
                }
                int saved = 0;
                try (PreparedStatement select = connection.prepareStatement(selectCategories)) {
                    bindAccountScope(select, account);
                    try (ResultSet rows = select.executeQuery()) {
                        while (rows.next()) {
                            ReloadRequestScope.checkCurrent();
                            List<Channel> channels = channelsByProviderCategory.get(rows.getString("categoryId"));
                            if (channels != null) saved += ChannelDb.get().insertBatch(connection, rows.getString("id"), channels);
                        }
                    }
                }
                if (com.uiptv.util.StringUtils.isNotBlank(account.getServerPortalUrl())) {
                    AccountDb.get().saveServerPortalUrl(connection, account, true);
                }
                ReloadRequestScope.checkCurrent();
                connection.commit();
                return saved;
            } catch (SQLException | RuntimeException e) {
                connection.rollback();
                throw e;
            }
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to replace Stalker Live TV cache", e);
        }
    }

    public void replaceStalkerMediaCategories(Account account, List<Category> categories) {
        DatabaseUtils.DbTable table = switch (account.getAction()) {
            case vod -> VOD_CATEGORY_TABLE;
            case series -> SERIES_CATEGORY_TABLE;
            default -> throw new IllegalArgumentException("Expected a VOD or Series category refresh");
        };
        try (Connection connection = connect()) {
            connection.setAutoCommit(false);
            try {
                replaceMediaRows(connection, table, account, categories);
                ReloadRequestScope.checkCurrent();
                connection.commit();
            } catch (SQLException | RuntimeException e) {
                connection.rollback();
                throw e;
            }
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to replace Stalker media categories", e);
        }
    }

    private static void replaceMediaRows(Connection connection, DatabaseUtils.DbTable table,
                                         Account account, List<Category> categories) throws SQLException {
        String scope = " WHERE accountId=? AND accountType=?";
        Map<String, String> existing = new HashMap<>();
        List<String> removedIds = new ArrayList<>();
        try (PreparedStatement select = connection.prepareStatement("SELECT id, categoryId FROM " + table.getTableName() + scope)) {
            bindAccountScope(select, account);
            try (ResultSet rows = select.executeQuery()) {
                while (rows.next()) {
                    String id = rows.getString("id");
                    if (existing.putIfAbsent(rows.getString("categoryId"), id) != null) removedIds.add(id);
                }
            }
        }
        try (PreparedStatement insert = connection.prepareStatement(insertTableSql(table));
             PreparedStatement update = connection.prepareStatement(updateTableSql(table))) {
            long cachedAt = System.currentTimeMillis();
            Set<String> receivedIds = new HashSet<>();
            for (Category category : categories) {
                if (!receivedIds.add(category.getCategoryId())) continue;
                String cachedId = existing.remove(category.getCategoryId());
                PreparedStatement statement = cachedId == null ? insert : update;
                bindMediaCategory(statement, category, account, cachedAt);
                if (cachedId != null) statement.setString(11, cachedId);
                statement.addBatch();
            }
            insert.executeBatch();
            update.executeBatch();
        }
        try (PreparedStatement delete = connection.prepareStatement("DELETE FROM " + table.getTableName() + " WHERE id=?")) {
            removedIds.addAll(existing.values());
            for (String id : removedIds) {
                delete.setString(1, id);
                delete.addBatch();
            }
            delete.executeBatch();
        }
    }

    private static void bindCategory(PreparedStatement statement, Category category, Account account) throws SQLException {
        statement.setString(1, category.getCategoryId());
        statement.setString(2, account.getDbId());
        statement.setString(3, account.getAction().name());
        statement.setString(4, category.getTitle());
        statement.setString(5, category.getAlias());
        statement.setInt(6, category.isActiveSub() ? 1 : 0);
        statement.setInt(7, category.getCensored());
    }

    private static void bindMediaCategory(PreparedStatement statement, Category category,
                                          Account account, long cachedAt) throws SQLException {
        statement.setString(1, category.getCategoryId());
        statement.setString(2, account.getDbId());
        statement.setString(3, account.getAction().name());
        statement.setString(4, category.getTitle());
        statement.setString(5, category.getAlias());
        statement.setString(6, null);
        statement.setInt(7, category.isActiveSub() ? 1 : 0);
        statement.setInt(8, category.getCensored());
        statement.setString(9, category.getExtraJson());
        statement.setLong(10, cachedAt);
    }

    private static void executeInScope(Connection connection, String sql, Account account) throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            bindAccountScope(statement, account);
            statement.executeUpdate();
        }
    }

    private static void bindAccountScope(PreparedStatement statement, Account account) throws SQLException {
        statement.setString(1, account.getDbId());
        statement.setString(2, account.getAction().name());
    }

    @Override
    Category populate(ResultSet resultSet) {
        Category c = new Category(nullSafeString(resultSet, "categoryId"), nullSafeString(resultSet, "title"), nullSafeString(resultSet, "alias"), "1".equals(nullSafeString(resultSet, "activeSub")), safeInteger(resultSet, "censored"));
        c.setDbId(nullSafeString(resultSet, "id"));
        return c;
    }
}
