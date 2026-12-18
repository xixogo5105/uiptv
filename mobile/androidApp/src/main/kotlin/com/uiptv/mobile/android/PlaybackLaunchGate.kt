package com.uiptv.mobile.android

import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.job

internal class PlaybackLaunchGate {
    private val active = AtomicReference<Job?>()

    suspend fun <T> launch(beforePlayback: suspend () -> Unit, play: suspend () -> T): T = coroutineScope {
        val request = coroutineContext.job
        try {
            // The ad has its own lifetime. Supersede the old waiter even during pre-roll.
            active.getAndSet(request)?.cancel()
            ensureActive()
            beforePlayback()
            ensureActive()
            play()
        } finally {
            active.compareAndSet(request, null)
        }
    }
}
