package app.twogether.android

import androidx.compose.ui.graphics.Color
import org.junit.Assert.assertEquals
import org.junit.Test

class PaletteTest {
    @Test fun adaptOnlyLegibleSurfaces() {
        for ((base, safe) in listOf(LightInk to Color.White, DarkInk to Color.Black)) {
            val suggestion = base.copy(
                background = safe,
                surface = base.onSurface,
                surfaceContainer = base.onSurfaceVariant,
                surfaceContainerLow = safe.copy(alpha = 0.95f),
                surfaceContainerHigh = base.error,
                primary = Color.Yellow, secondary = Color.Magenta,
            )
            val applied = readableSurfaces(base, suggestion)
            assertEquals(safe, applied.background)
            assertEquals(base.surface, applied.surface)
            assertEquals(base.surfaceContainer, applied.surfaceContainer)
            assertEquals(base.surfaceContainerLow, applied.surfaceContainerLow)
            assertEquals(base.surfaceContainerHigh, applied.surfaceContainerHigh)
            assertEquals(base.primary, applied.primary)
            assertEquals(base.secondary, applied.secondary)
            assertEquals(base.onSurface, applied.onSurface)
        }
    }
}
