package com.uiptv.mobile.android

import com.uiptv.mobile.shared.playback.MobileResolutionDisplay

internal data class VideoTrackDetails(
    val displayWidth: Int,
    val displayHeight: Int,
    val codec: String,
    val frameRate: Double? = null
) {
    val area: Int = displayWidth.coerceAtLeast(0) * displayHeight.coerceAtLeast(0)

    fun hasUsefulInfo(): Boolean =
        displayWidth > 0 || displayHeight > 0 || codec.isNotBlank()

    fun hasResolution(): Boolean =
        displayWidth > 0 && displayHeight > 0

    fun resolutionLabel(): String = MobileResolutionDisplay.shortText(displayWidth, displayHeight)

    fun fpsText(): String? = frameRate?.takeIf { it.isFinite() && it > 0.0 }
        ?.let { java.math.BigDecimal.valueOf(it).setScale(2, java.math.RoundingMode.HALF_UP).stripTrailingZeros().toPlainString() }

    fun withInputFormat(width: Int, height: Int, sampleMimeType: String?, fps: Float? = null): VideoTrackDetails {
        val codecName = sampleMimeType.orEmpty().substringAfter('/').uppercase()
        val hasResolution = width > 0 && height > 0
        return copy(
            displayWidth = if (hasResolution) width else displayWidth,
            displayHeight = if (hasResolution) height else displayHeight,
            codec = codecName.ifBlank { codec },
            frameRate = fps?.takeIf { it.isFinite() && it > 0f }?.toDouble() ?: frameRate
        )
    }
}

internal fun readVideoFrameRate(read: (String) -> String?): Double? {
    for (key in listOf("estimated-vf-fps", "current-tracks/video/demux-fps", "container-fps")) {
        val rate = read(key)?.toDoubleOrNull() ?: continue
        if (rate.isFinite() && rate > 0.0) return rate
    }
    return null
}
