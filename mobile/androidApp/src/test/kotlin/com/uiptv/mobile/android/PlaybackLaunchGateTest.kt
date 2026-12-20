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
            gate.launch {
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
            assertEquals("working", withTimeout(2000) { gate.launch { "working" } })
        } finally {
            response.complete(Unit)
        }
        first.join()
        assertTrue(first.isCancelled)
        assertFalse(staleLaunch)
    }

    @Test fun rapidSelectionsLaunchOnlyLastChannel() = runBlocking {
        val gate = PlaybackLaunchGate()
        val started = (1..3).map { CompletableDeferred<Unit>() }
        val release = CompletableDeferred<Unit>()
        val opened = mutableListOf<Int>()
        val requests = (1..3).map { channel ->
            async(start = CoroutineStart.UNDISPATCHED) {
                gate.launch {
                    started[channel - 1].complete(Unit)
                    release.await()
                    opened.add(channel)
                }
            }
        }
        started.forEach { it.await() }
        release.complete(Unit)
        withTimeout(2000) { requests.joinAll() }
        assertTrue(requests.dropLast(1).all { it.isCancelled })
        assertEquals(listOf(3), opened)
    }

    @Test fun abandonedRequestCannotHoldNewSelection() = runBlocking {
        val gate = PlaybackLaunchGate()
        val abandoned = async(start = CoroutineStart.UNDISPATCHED) {
            gate.launch { awaitCancellation() }
        }
        assertTrue(withTimeout(2000) { gate.launch { true } })
        withTimeout(2000) { abandoned.join() }
        assertTrue(abandoned.isCancelled)
    }

    @Test fun failureDoesNotBlockNextChannel() = runBlocking {
        val gate = PlaybackLaunchGate()
        val result = runCatching { gate.launch { error("expired") } }
        assertTrue(result.isFailure)
        assertTrue(gate.launch { true })
    }
}
