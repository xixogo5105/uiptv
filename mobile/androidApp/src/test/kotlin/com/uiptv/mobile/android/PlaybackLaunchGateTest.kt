package com.uiptv.mobile.android

import kotlinx.coroutines.*
import org.junit.Assert.*
import org.junit.Test

class PlaybackLaunchGateTest {
    @Test fun workingChannelBypassesBlockedProviderAndLateResponseCannotLaunch() = runBlocking {
        val gate = PlaybackLaunchGate()
        val started = CompletableDeferred<Unit>()
        val response = CompletableDeferred<Unit>()
        var staleLaunch = false
        val first = async {
            gate.launch({}) {
                withContext(NonCancellable) {
                    started.complete(Unit)
                    response.await()
                }
                currentCoroutineContext().ensureActive()
                staleLaunch = true
            }
        }
        started.await()
        try {
            assertEquals("working", withTimeout(2000) { gate.launch({}) { "working" } })
        } finally {
            response.complete(Unit)
        }
        first.join()
        assertTrue(first.isCancelled)
        assertFalse(staleLaunch)
    }

    @Test fun rapidSelectionsDuringAdOnlyLaunchLastChannel() = runBlocking {
        val gate = PlaybackLaunchGate()
        val ad = CompletableDeferred<Unit>()
        val opened = mutableListOf<Int>()
        val requests = (1..3).map { channel ->
            async(start = CoroutineStart.UNDISPATCHED) {
                gate.launch({ ad.await() }) { opened.add(channel) }
            }
        }
        withTimeout(2000) { requests.dropLast(1).joinAll() }
        assertTrue(requests.dropLast(1).all { it.isCancelled })
        assertFalse(ad.isCancelled)
        ad.complete(Unit)
        requests.joinAll()
        assertEquals(listOf(3), opened)
    }

    @Test fun lostPreRollCallbackCannotHoldNewSelection() = runBlocking {
        val gate = PlaybackLaunchGate()
        val abandoned = async(start = CoroutineStart.UNDISPATCHED) {
            gate.launch({ awaitCancellation() }) { fail("Abandoned playback") }
        }
        assertTrue(withTimeout(2000) { gate.launch({}) { true } })
        withTimeout(2000) { abandoned.join() }
        assertTrue(abandoned.isCancelled)
    }

    @Test fun failureDoesNotBlockNextChannel() = runBlocking {
        val gate = PlaybackLaunchGate()
        val result = runCatching { gate.launch({}) { error("expired") } }
        assertTrue(result.isFailure)
        assertTrue(gate.launch({}) { true })
    }
}
