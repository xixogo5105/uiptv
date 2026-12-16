package com.uiptv.mobile.shared.ads

object AdCooldownPolicy {
    private const val COOLDOWN_MS = 30 * 60_000L

    fun shouldShowAd(playbackActive: Boolean, lastSeen: Long, now: Long): Boolean =
        !playbackActive && (lastSeen <= 0 || now - lastSeen >= COOLDOWN_MS)
}

/** One interstitial. Only foreground time counts, and only the first qualifying event wins. */
class AdExposure {
    private var remaining = 10_000L
    private var started: Long? = null
    private var seen = false

    fun resume(now: Long): Long {
        started = now
        return remaining
    }

    fun pause(now: Long): Boolean {
        val start = started ?: return false
        started = null
        remaining -= now - start
        return remaining <= 0 && qualify()
    }

    fun qualify(): Boolean {
        if (seen) return false
        seen = true
        return true
    }
}
