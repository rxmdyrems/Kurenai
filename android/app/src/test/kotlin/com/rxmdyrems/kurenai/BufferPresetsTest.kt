package com.rxmdyrems.kurenai

import androidx.media3.exoplayer.DefaultLoadControl
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [29, 34])
class BufferPresetsTest {
    private val mb = 1024 * 1024

    @Test
    fun `oversized buffers respect the heap cap and bound rewind memory`() {
        val control = control(Int.MAX_VALUE, 30_000)
        assertEquals(48 * mb, field(control, "targetBufferBytesOverwrite"))
        assertEquals(false, field(control, "prioritizeTimeOverSizeThresholds"))
        assertEquals(10_000_000L, field(control, "backBufferDurationUs"))
        assertEquals(120_000_000L, field(control, "maxBufferUs"))
    }

    @Test
    fun `automatic buffer sizing also receives a safe heap cap`() {
        assertEquals(48 * mb, field(control(0, 0), "targetBufferBytesOverwrite"))
    }

    @Test
    fun `a 192 MB heap cannot request a 512 MB buffer`() {
        val control = BufferPresets.loadControl(
            50_000, 120_000, 512 * mb, 30_000, maxHeapBytes = 192L * mb,
        )
        assertEquals(48 * mb, field(control, "targetBufferBytesOverwrite"))
        assertEquals(false, field(control, "prioritizeTimeOverSizeThresholds"))
    }

    @Test
    fun `smaller requested buffers and disabled rewind are preserved`() {
        val control = control(64 * 1024, 0)
        assertEquals(64 * 1024, field(control, "targetBufferBytesOverwrite"))
        assertEquals(0L, field(control, "backBufferDurationUs"))
    }

    private fun control(bytes: Int, backMs: Int) = BufferPresets.loadControl(
        minBufferMs = 50_000,
        maxBufferMs = 120_000,
        targetBufferBytes = bytes,
        backBufferMs = backMs,
        maxHeapBytes = 192L * mb,
    )

    private fun field(control: Any, name: String): Any =
        DefaultLoadControl::class.java.getDeclaredField(name).apply {
            isAccessible = true
        }.get(control)!!
}
