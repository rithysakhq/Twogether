package app.twogether.android

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class JourneyTest {
    @get:Rule val app = createAndroidComposeRule<MainActivity>()

    @Test fun exampleStaysOutOfRealHistory() {
        app.waitUntil(timeoutMillis = 10000) {
            app.onAllNodesWithText("Show me how").fetchSemanticsNodes().isNotEmpty()
        }
        app.onNodeWithText("Show me how").performScrollTo().performClick()
        app.onNodeWithText("Milo’s note is sealed").assertExists()
        app.onNodeWithText("Open both notes").performScrollTo().performClick()
        app.onNodeWithText("Milo").assertExists()
        app.onNodeWithText("Get started").performScrollTo().performClick()
        app.onNodeWithText("Email").assertExists()
        app.onNodeWithText("Memories").assertDoesNotExist()
    }
}
