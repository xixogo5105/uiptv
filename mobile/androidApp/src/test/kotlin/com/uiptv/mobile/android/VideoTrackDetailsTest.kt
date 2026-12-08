package com.uiptv.mobile.android

import org.junit.Assert.assertEquals
import org.junit.Test

class VideoTrackDetailsTest {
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