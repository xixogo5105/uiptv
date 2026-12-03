package com.uiptv.mobile.shared.ui

import kotlin.test.Test
import kotlin.test.assertEquals

class RemoteSyncRequestHostTest {
    @Test
    fun remoteSyncAlwaysUsesHttps() {
        assertEquals("https://192.168.1.20", remoteSyncRequestHost("192.168.1.20"))
        assertEquals("https://192.168.1.20", remoteSyncRequestHost("http://192.168.1.20"))
        assertEquals("https://192.168.1.20", remoteSyncRequestHost("https://192.168.1.20"))
        assertEquals("", remoteSyncRequestHost("  "))
    }
}
