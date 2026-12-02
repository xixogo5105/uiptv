package com.uiptv.mobile.shared.settings

import android.content.ContentValues
import android.database.sqlite.SQLiteDatabase
import com.uiptv.mobile.shared.db.AndroidUiptvDatabaseHelper
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class AndroidSQLiteThemeSettingsRepository(
    private val databaseHelper: AndroidUiptvDatabaseHelper
) : MobileThemeSettingsActions {
    override suspend fun load(): MobileThemeSettings = withContext(Dispatchers.IO) {
        databaseHelper.writableDatabase.rawQuery(
            "SELECT themeMode, themeAccent FROM Configuration ORDER BY id LIMIT 1", null
        ).use { cursor ->
            if (!cursor.moveToFirst()) MobileThemeSettings()
            else MobileThemeSettings(
                MobileThemeMode.fromPersisted(cursor.getString(0)),
                MobileThemeAccent.fromPersisted(cursor.getString(1))
            )
        }
    }

    override suspend fun saveMode(mode: MobileThemeMode): Unit = save("themeMode", mode.persistedValue)

    override suspend fun saveAccent(accent: MobileThemeAccent): Unit = save("themeAccent", accent.persistedValue)

    private suspend fun save(column: String, value: String): Unit = withContext(Dispatchers.IO) {
        val db = databaseHelper.writableDatabase
        val id = db.rawQuery("SELECT id FROM Configuration ORDER BY id LIMIT 1", null).use { cursor ->
            if (cursor.moveToFirst()) cursor.getLong(0) else db.insertWithOnConflict(
                "Configuration", null, ContentValues().apply { put("id", 1L) }, SQLiteDatabase.CONFLICT_REPLACE
            )
        }
        db.update("Configuration", ContentValues().apply { put(column, value) }, "id = ?", arrayOf(id.toString()))
    }
}
