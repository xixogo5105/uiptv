package com.uiptv.db;

import com.uiptv.model.Configuration;
import com.uiptv.model.ThemeAccent;
import com.uiptv.service.DbBackedTest;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class ConfigurationDbThemeAccentTest extends DbBackedTest {

    @Test
    void accentSelectionRoundTripsThroughConfigurationStorage() {
        ConfigurationDb configurationDb = ConfigurationDb.get();
        Configuration configuration = configurationDb.getConfiguration();
        configuration.applyThemeAccent(ThemeAccent.GREEN);

        configurationDb.save(configuration);

        assertEquals(ThemeAccent.GREEN, configurationDb.getConfiguration().resolveThemeAccent());
    }

    @Test
    void aMissingOrUnknownSelectionFallsBackToTheExistingBlueAccent() {
        assertEquals(ThemeAccent.BLUE, ThemeAccent.fromPersisted(null));
        assertEquals(ThemeAccent.BLUE, ThemeAccent.fromPersisted("future-accent"));
    }

    @Test
    void baselineIncludesTheAccentColumn() throws Exception {
        assertTrue(configurationColumnExists("themeAccent"), "The Configuration table must include themeAccent");
    }

    @Test
    void migrationAddsTheAccentColumnToAnExistingDatabase() throws Exception {
        try (var connection = SQLConnection.connect(); var statement = connection.createStatement()) {
            statement.executeUpdate("ALTER TABLE Configuration DROP COLUMN themeAccent");
            statement.executeUpdate("DELETE FROM schema_migrations WHERE name = '0225_add_configuration_theme_accent.sql'");
        }

        try (var connection = SQLConnection.connect()) {
            DatabasePatchesUtils.applyPatches(connection);
        }

        assertTrue(configurationColumnExists("themeAccent"));
    }

    private boolean configurationColumnExists(String columnName) throws Exception {
        try (var connection = SQLConnection.connect();
             var statement = connection.createStatement();
             var resultSet = statement.executeQuery("PRAGMA table_info(Configuration)")) {
            while (resultSet.next()) {
                if (columnName.equals(resultSet.getString("name"))) {
                    return true;
                }
            }
            return false;
        }
    }
}
