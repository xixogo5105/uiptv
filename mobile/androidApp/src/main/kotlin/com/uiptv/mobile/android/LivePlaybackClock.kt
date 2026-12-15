package com.uiptv.mobile.android

/** A network read can hang without either backend reporting an end event. */
internal class LivePlaybackClock {
    private var lastChange: Long? = null
    private var position = 0L
    private var advancingSince: Long? = null
    private var started = false

    fun reset() {
        lastChange = null
        advancingSince = null
        started = false
    }

    enum class State { WAITING, STABLE, STALLED }

    fun sample(now: Long, positionMs: Long, paused: Boolean): State {
        val since = lastChange
        val moved = positionMs != position
        position = positionMs
        if (paused) {
            lastChange = null
            advancingSince = null
            return State.WAITING
        }
        if (since == null || moved) {
            lastChange = now
            if (positionMs > 0L) started = true
            if (since != null && moved) {
                val first = advancingSince ?: now
                advancingSince = first
                if (now - first >= 60_000L) return State.STABLE
            }
            return State.WAITING
        }
        advancingSince = null
        // Allow initial manifest and decoder setup more time than a frozen live stream.
        val timeout = if (started) 1_000L else 15_000L
        return if (now - since >= timeout) State.STALLED else State.WAITING
    }
}
