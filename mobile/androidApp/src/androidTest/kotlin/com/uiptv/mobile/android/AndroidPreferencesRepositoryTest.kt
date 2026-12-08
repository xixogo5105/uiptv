package com.uiptv.mobile.android

import androidx.test.platform.app.InstrumentationRegistry
import com.uiptv.mobile.shared.settings.AndroidDataStorePreferencesRepository
import com.uiptv.mobile.shared.settings.EmbeddedPlayerBackendPreference
import com.uiptv.mobile.shared.settings.EmbeddedPlayerBufferSettings
import com.uiptv.mobile.shared.settings.EmbeddedPlayerRenderProfile
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Test

class AndroidPreferencesRepositoryTest {
    @Test
    fun previousFiveSecondDefaultsMigrateToStableDefaults() = runBlocking {
        val repository = AndroidDataStorePreferencesRepository(
            InstrumentationRegistry.getInstrumentation().targetContext
        )
        val original = repository.load().embeddedPlayerPreference
        try {
            repository.saveEmbeddedPlayerPreference(
                original.copy(
                    bufferSettings = EmbeddedPlayerBufferSettings(
                        networkCacheEnabled = true,
                        cacheSeconds = 5,
                        readAheadSeconds = 5,
                        pauseOnUnderrun = true,
                        prebufferAtStart = true,
                        recoverySeconds = 5,
                        forwardCacheMiB = 64,
                        backBufferMiB = 0,
                        streamBufferKiB = 128
                    )
                )
            )
            assertEquals(EmbeddedPlayerBufferSettings(), repository.load().embeddedPlayerPreference.bufferSettings)
        } finally {
            repository.saveEmbeddedPlayerPreference(original)
        }
    }

    @Test
    fun embeddedRenderProfilePersistsAndCanBeRestored() = runBlocking {
        val repository = AndroidDataStorePreferencesRepository(
            InstrumentationRegistry.getInstrumentation().targetContext
        )
        val original = repository.load().embeddedPlayerPreference
        try {
            val persisted = original.copy(
                renderProfile = EmbeddedPlayerRenderProfile.GPU,
                brightness = 0.63f,
                volumePercent = 42,
                zoomMode = "crop",
                bufferSettings = EmbeddedPlayerBufferSettings(
                    networkCacheEnabled = false,
                    cacheSeconds = 7,
                    readAheadSeconds = 9,
                    pauseOnUnderrun = false,
                    prebufferAtStart = false,
                    recoverySeconds = 3,
                    forwardCacheMiB = 128,
                    backBufferMiB = 32,
                    streamBufferKiB = 256
                )
            )
            repository.saveEmbeddedPlayerPreference(
                persisted
            )
            assertEquals(persisted, repository.load().embeddedPlayerPreference)
        } finally {
            repository.saveEmbeddedPlayerPreference(original)
        }
    }

    @Test
    fun embeddedBackendPreferencePersistsAndCanBeRestored() = runBlocking {
        val repository = AndroidDataStorePreferencesRepository(
            InstrumentationRegistry.getInstrumentation().targetContext
        )
        val original = repository.load().embeddedPlayerPreference
        try {
            val persisted = original.copy(backendPreference = EmbeddedPlayerBackendPreference.EXO)
            repository.saveEmbeddedPlayerPreference(persisted)
            assertEquals(persisted, repository.load().embeddedPlayerPreference)
        } finally {
            repository.saveEmbeddedPlayerPreference(original)
        }
    }
}
