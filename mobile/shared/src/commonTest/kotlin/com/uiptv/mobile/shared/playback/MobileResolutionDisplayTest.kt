package com.uiptv.mobile.shared.playback

import kotlin.test.Test
import kotlin.test.assertEquals

class MobileResolutionDisplayTest {
    @Test
    fun knownResolutionsUseDesktopLabels() {
        assertEquals("720p", MobileResolutionDisplay.shortText(1288, 718))
        assertEquals("1080p", MobileResolutionDisplay.shortText(1920, 1080))
        assertEquals("2K", MobileResolutionDisplay.shortText(2550, 1440))
        assertEquals("4K UHD", MobileResolutionDisplay.shortText(3840, 2160))
        assertEquals("8K UHD", MobileResolutionDisplay.shortText(7680, 4320))
    }

    @Test
    fun unknownAndSmallResolutionsKeepTheirDimensions() {
        assertEquals("640x480", MobileResolutionDisplay.shortText(640, 480))
        assertEquals("1111x777", MobileResolutionDisplay.shortText(1111, 777))
        assertEquals("0x-1", MobileResolutionDisplay.shortText(0, -1))
    }

    @Test
    fun streamTextPlacesFpsAfterResolutionWithoutSeparators() {
        assertEquals("4K UHD 60FPS", MobileResolutionDisplay.streamText(3840, 2160, 60.0))
        assertEquals("720p 59.94FPS", MobileResolutionDisplay.streamText(1280, 720, 59.94))
        assertEquals("4K UHD", MobileResolutionDisplay.streamText(3840, 2160, null))
        assertEquals("60FPS", MobileResolutionDisplay.streamText(0, 0, 60.0))
    }

    @Test
    fun estimatedFrameRateFillsMissingContainerMetadata() {
        assertEquals(
            50.0,
            MobileResolutionDisplay.preferredFrameRate(
                estimated = 50.0,
                demux = null,
                container = null
            )
        )
        assertEquals(
            59.94,
            MobileResolutionDisplay.preferredFrameRate(
                estimated = null,
                demux = 59.94,
                container = 25.0
            )
        )
        assertEquals(
            25.0,
            MobileResolutionDisplay.preferredFrameRate(
                estimated = null,
                demux = 0.0,
                container = 25.0
            )
        )
    }

    @Test
    fun decoderTextShowsHardwareOrSoftwareFromMpv() {
        assertEquals("HW", MobileResolutionDisplay.decoderText("videotoolbox"))
        assertEquals("HW", MobileResolutionDisplay.decoderText("mediacodec-copy"))
        assertEquals("SW", MobileResolutionDisplay.decoderText("no"))
        assertEquals("SW", MobileResolutionDisplay.decoderText("none"))
        assertEquals(null, MobileResolutionDisplay.decoderText(" "))
    }
}
