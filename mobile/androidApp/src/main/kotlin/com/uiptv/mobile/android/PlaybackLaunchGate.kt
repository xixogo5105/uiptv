package com.uiptv.mobile.android

import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.job

internal class PlaybackLaunchGate {
    private val active = AtomicReference<Job?>()

    suspend fun <T> launch(play: suspend () -> T): T = coroutineScope {
        val request = coroutineContext.job
        try {
            active.getAndSet(request)?.cancel()
            ensureActive()
            play()
        } finally {
            active.compareAndSet(request, null)
        }
    }
}
