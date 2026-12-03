package com.uiptv.db;

import com.uiptv.model.Account;
import com.uiptv.util.AccountType;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.List;

import static com.uiptv.db.DatabaseUtils.DbTable.ACCOUNT_TABLE;
import static com.uiptv.db.DatabaseUtils.insertTableSql;
import static com.uiptv.db.DatabaseUtils.updateTableSql;
import static com.uiptv.db.DatabaseUtils.validatedTableName;
import static com.uiptv.db.SQLConnection.connect;
import static com.uiptv.util.StringUtils.isBlank;
import static com.uiptv.util.StringUtils.isNotBlank;

// The table name is a fixed DbTable constant and all account values are bound.
@SuppressWarnings("java:S2077")
public class AccountDb extends BaseDb {
    private static AccountDb instance;


    public static synchronized AccountDb get() {
        if (instance == null) {
            instance = new AccountDb();
        }
        return instance;
    }

    public AccountDb() {
        super(ACCOUNT_TABLE);
    }

    @Override
    Account populate(ResultSet resultSet) {
        Account account = new Account(nullSafeString(resultSet, "accountName"), nullSafeString(resultSet, "username"), nullSafeString(resultSet, "password"), nullSafeString(resultSet, "url"), nullSafeString(resultSet, "macAddress"),nullSafeString(resultSet, "macAddressList"), nullSafeString(resultSet, "serialNumber"), nullSafeString(resultSet, "deviceId1"), nullSafeString(resultSet, "deviceId2"), nullSafeString(resultSet, "signature"), isNotBlank(nullSafeString(resultSet, "type")) ? AccountType.valueOf(nullSafeString(resultSet, "type")) : AccountType.STALKER_PORTAL, nullSafeString(resultSet, "epg"), nullSafeString(resultSet, "m3u8Path"), safeBoolean(resultSet, "pinToTop"));
        account.setDbId(nullSafeString(resultSet, "id"));
        account.setServerPortalUrl(nullSafeString(resultSet, "serverPortalUrl"));
        account.setResolveChainAndDeepRedirects(safeBoolean(resultSet, "resolveChainAndDeepRedirects"));
        account.setWebPlaybackProxy(safeBoolean(resultSet, "webPlaybackProxy"));
        account.setHttpMethod(isNotBlank(nullSafeString(resultSet, "httpMethod")) ? nullSafeString(resultSet, "httpMethod") : "GET");
        account.setTimezone(isNotBlank(nullSafeString(resultSet, "timezone")) ? nullSafeString(resultSet, "timezone") : "Europe/London");
        account.setXtremeCredentialsJson(nullSafeString(resultSet, "xtremeCredentialsJson"));
        String parentalLockCol = nullSafeString(resultSet, "parentalLock");
        account.setParentalLock(parentalLockCol == null || parentalLockCol.isBlank() || "1".equals(parentalLockCol) || "true".equalsIgnoreCase(parentalLockCol));
        String cacheEnabledCol = nullSafeString(resultSet, "cacheEnabled");
        account.setCacheEnabled(cacheEnabledCol == null || cacheEnabledCol.isBlank() || "1".equals(cacheEnabledCol) || "true".equalsIgnoreCase(cacheEnabledCol));
        return account;
    }

    public List<Account> getAccounts() {
        return getAll("order by pinToTop desc, id", new String[]{});
    }

    public Account getAccountById(String id) {
        return getById(id);
    }

    public Account getAccountByName(String accountName) {
        List<Account> accounts = getAll(" WHERE accountName=?", new String[]{accountName});
        return accounts != null && !accounts.isEmpty() ? accounts.get(0) : null;
    }

    public void save(Account account) {
        Account dbAccount = getAccountByName(account.getAccountName());
        boolean accountExist = dbAccount != null;
        String saveQuery = accountExist ? updateTableSql(ACCOUNT_TABLE) : insertTableSql(ACCOUNT_TABLE);
        try (Connection conn = connect(); PreparedStatement statement = conn.prepareStatement(saveQuery)) {
            statement.setString(1, account.getAccountName());
            statement.setString(2, account.getUsername());
            statement.setString(3, account.getPassword());
            statement.setString(4, account.getXtremeCredentialsJson());
            statement.setString(5, account.getUrl());
            statement.setString(6, account.getMacAddress());
            statement.setString(7, account.getMacAddressList());
            statement.setString(8, account.getSerialNumber());
            statement.setString(9, account.getDeviceId1());
            statement.setString(10, account.getDeviceId2());
            statement.setString(11, account.getSignature());
            statement.setString(12, account.getEpg());
            statement.setString(13, account.getM3u8Path());
            statement.setString(14, account.getType().name());
            statement.setString(15, account.getServerPortalUrl());
            statement.setString(16, account.isPinToTop() ? "1" : "0");
            statement.setString(17, account.isResolveChainAndDeepRedirects() ? "1" : "0");
            statement.setString(18, account.isWebPlaybackProxy() ? "1" : "0");
            statement.setString(19, account.getHttpMethod());
            statement.setString(20, account.getTimezone());
            statement.setString(21, account.isParentalLock() ? "1" : "0");
            statement.setString(22, account.isCacheEnabled() ? "1" : "0");

            if (accountExist) {
                statement.setInt(23, Integer.valueOf(dbAccount.getDbId()));
            }
            int affectedRows = statement.executeUpdate();
            if (affectedRows != 1) {
                throw new DatabaseAccessException("Unable to save account: expected one row to be written, got " + affectedRows);
            }
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to execute query", e);
        }
    }

    public void saveServerPortalUrl(Account account) {
        if (account == null || isBlank(account.getDbId())) {
            return;
        }
        // Deliberately a single-column UPDATE scoped by primary key. The previous implementation
        // delegated to save(), a full 20-column upsert resolved by accountName. That made a cache
        // reload persist every field from its in-memory account object, silently reverting any
        // concurrent edit (account dialog, web API, sync) made after that object was materialised.
        try (Connection conn = connect()) {
            saveServerPortalUrl(conn, account, false);
        } catch (SQLException e) {
            throw new DatabaseAccessException("Unable to update serverPortalUrl", e);
        }
    }

    void saveServerPortalUrl(Connection connection, Account account, boolean onlyWhenUnset) throws SQLException {
        String sql = "UPDATE " + validatedTableName(DatabaseUtils.DbTable.ACCOUNT_TABLE)
                + " SET serverPortalUrl=? WHERE id=?"
                + (onlyWhenUnset ? " AND trim(coalesce(serverPortalUrl, ''))=''"
                    + " AND rtrim(coalesce(url, ''), '/')=rtrim(coalesce(?, ''), '/')" : "");
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            statement.setString(1, account.getServerPortalUrl() == null ? "" : account.getServerPortalUrl());
            statement.setString(2, account.getDbId());
            if (onlyWhenUnset) statement.setString(3, account.getUrl());
            statement.executeUpdate();
        }
    }
}
