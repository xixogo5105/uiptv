package com.uiptv.mobile.android

import android.app.Application
import com.uiptv.mobile.shared.settings.AndroidDataStorePreferencesRepository
import android.util.Log
import androidx.media3.common.util.Log as Media3Log
import androidx.work.Configuration
import com.uiptv.mobile.shared.logging.AndroidAppLog

class UiptvApplication : Application(), Configuration.Provider {
    val ads by lazy { AndroidAdMobManager(this, AndroidDataStorePreferencesRepository(this)) }

    override val workManagerConfiguration: Configuration
        get() = Configuration.Builder()
            .setMinimumLoggingLevel(Log.ASSERT)
            .build()

    @androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
    override fun onCreate() {
        super.onCreate()
        AndroidAppLog.configure(debugBuild = BuildConfig.DEBUG, explicitlyRequested = false)
        Media3Log.setLogLevel(Media3Log.LOG_LEVEL_OFF)
    }
}
