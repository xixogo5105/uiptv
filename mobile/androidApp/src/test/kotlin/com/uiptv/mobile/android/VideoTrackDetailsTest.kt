package com.uiptv.mobile.android

import org.junit.Assert.assertEquals
import org.junit.Test

class VideoTrackDetailsTest {
    @Test
    fun frameRatePrefersValidEstimateAndStopsQueryingOnceFound() {
        assertEquals(50.0, readVideoFrameRate { if (it == "estimated-vf-fps") "50" else error(it) })
        assertEquals(25.0, readVideoFrameRate { if (it.endsWith("demux-fps")) "25" else "NaN" })
        assertEquals(24.0, readVideoFrameRate { if (it == "container-fps") "24" else "0" })
        assertEquals(null, readVideoFrameRate { "Infinity" })
    }

    @Test
    fun adaptiveFrameRateKeepsFractionalRatesAndIgnoresUnavailableValues() {
        val track = VideoTrackDetails(1920, 1080, "AVC")
        assertEquals(null, track.fpsText())
        val updated = track.withInputFormat(1280, 720, "video/avc", 29.97f)
        assertEquals("29.97", updated.withInputFormat(-1, -1, null, -1f).fpsText())
        assertEquals("50", updated.withInputFormat(1920, 1080, null, 50f).fpsText())
    }

    @Test
    fun adaptiveInputFormatReplacesResolutionAndCodec() {
        val current = VideoTrackDetails(1280, 720, "AVC")

        val updated = current.withInputFormat(1920, 1080, "video/hevc")

        assertEquals(1920, updated.displayWidth)
        assertEquals(1080, updated.displayHeight)
        assertEquals("HEVC", updated.codec)
    }

    @Test
    fun incompleteInputFormatRetainsLastKnownResolutionAndCodec() {
        val current = VideoTrackDetails(1920, 1080, "AVC")

        val updated = current.withInputFormat(-1, -1, null)

        assertEquals(1920, updated.displayWidth)
        assertEquals(1080, updated.displayHeight)
        assertEquals("AVC", updated.codec)
    }
}