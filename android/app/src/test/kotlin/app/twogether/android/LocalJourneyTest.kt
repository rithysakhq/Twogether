package app.twogether.android

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.activity.ComponentActivity
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.unit.Density
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.twogether.core.*
import java.io.File
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Opt-in local integration with the Swift companion. Real network, controller,
 * ViewModel and Compose content. This JVM test does not exercise Android Keystore. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [37])
class LocalJourneyTest {
    @get:Rule val app = createAndroidComposeRule<ComponentActivity>()

    private class TestVault(private val path: File) : Vault {
        private val key = TrialKey()
        @Volatile var saved: String? = null
            private set
        override suspend fun read() = VaultFile(path, key).read()
        override suspend fun write(value: String?) {
            VaultFile(path, key).write(value)
            val restored = read()
            assertTrue(value == restored)
            saved = restored
        }
    }

    private fun capture(label: String) {
        val root = System.getenv("TW_EVIDENCE")?.takeIf { it.isNotBlank() } ?: return
        app.waitForIdle()
        val image = app.runOnIdle {
            val view = app.activity.window.decorView
            val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
            view.draw(Canvas(bitmap))
            bitmap
        }
        File(root, label + ".png").outputStream().use {
            assertTrue(image.compress(Bitmap.CompressFormat.PNG, 100, it))
        }
        image.recycle()
    }

    private fun waitFor(label: String) {
        app.waitUntil("Waiting for " + label, timeoutMillis = 12000) {
            app.onAllNodesWithText(label).fetchSemanticsNodes().isNotEmpty()
        }
    }

    private fun tap(label: String, scroll: Boolean = true) {
        waitFor(label)
        val node = app.onNodeWithText(label)
        if (scroll && !node.isDisplayed()) node.performScrollTo()
        node.assertIsDisplayed().performClick()
    }

    private fun type(value: String, index: Int = 0) {
        app.onAllNodes(hasSetTextAction())[index].performTextInput(value)
    }

    @Test fun tradeNotesInBothOrders() {
        val bridge = System.getenv("TW_BRIDGE")
        assumeTrue("Requires the local synthetic companion", !bridge.isNullOrBlank())
        val folder = File(requireNotNull(bridge))
        fun write(name: String) = File(folder, name).writeText("ready")
        fun read(name: String): String {
            val marker = File(folder, name)
            app.waitUntil("Local companion", timeoutMillis = 60000) { marker.length() > 0 }
            return marker.readText()
        }
        fun otp(email: String) = Wire.format.parseToJsonElement(read(email)).jsonObject.getValue("token").jsonPrimitive.content
        val api = LocalService(enabled = true, emulator = false)
        val store = TestVault(File(app.activity.noBackupFilesDir, "journey-fixture"))
        val model = app.runOnIdle { LetterViewModel(app.activity.application, api, store) }
        var scale by mutableFloatStateOf(1f)
        var mode by mutableStateOf("Light")
        app.setContent {
            val state by model.letters.state.collectAsStateWithLifecycle()
            CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, scale)) {
                val large by model.largeReading.collectAsStateWithLifecycle()
                val colors by model.deviceColors.collectAsStateWithLifecycle()
                LetterTheme(mode, large, colors) { LetterApp(model, state) }
            }
        }

        waitFor("Show me how")
        capture("welcome")
        tap("Show me how")
        waitFor("Open both notes")
        capture("example-locked")
        tap("Open both notes")
        waitFor("Get started")
        capture("example-revealed")
        tap("Get started")
        waitFor("Send code")
        val email = "mika@example.test"
        type("Mika")
        type(email, 1)
        tap("Send code")
        waitFor("Continue")
        type(otp(email))
        tap("Continue")
        waitFor("Create an invitation")
        fun state() = model.letters.state.value
        fun stable() = app.waitUntil(timeoutMillis = 12000) { !state().busy }
        stable()
        tap("Your account")
        waitFor("Larger reading text")
        tap("Larger reading text")
        app.onNodeWithText("Larger reading text").assertIsOn()
        tap("Use device colors")
        app.onNodeWithText("Use device colors").assertIsOn()
        capture("display")
        tap("Use device colors")
        tap("Larger reading text")
        app.onNodeWithText("Larger reading text").assertIsOff()
        waitFor("Delete my account")
        tap("Delete my account")
        waitFor("Permanently delete this account?")
        tap("Cancel", scroll = false)
        tap("Back to pairing")
        val me = Wire.format.decodeFromJsonElement<Session>(
            Wire.format.parseToJsonElement(requireNotNull(store.saved)).jsonObject.getValue("session"))
        val guestEmail = "jo@example.test"
        runBlocking { api.requestCode(guestEmail) }
        val code = otp(guestEmail)
        val guest = runBlocking { api.verify(guestEmail, code) }
        fun denied(person: Session, key: DraftKey) {
            val failure = runCatching { runBlocking { api.page(person, key.arguments) } }.exceptionOrNull()
            assertEquals("pair_changed", (failure as? ServiceFailure)?.code)
        }

        var previous: String? = null
        for (turn in 1..2) {
            mode = if (turn == 1) "Light" else "Dark"
            capture("pair-" + turn)
            val invite = read("invite-" + turn)
            if (turn == 1) {
                app.runOnIdle { model.letters.receiveInvitation(InviteInput.prefix + invite) }
                waitFor("Pair with my partner")
                assertNull(state().snapshot?.pair)
                assertFalse(requireNotNull(store.saved).contains(invite))
            } else {
                tap("Enter a partner’s code")
                waitFor("Pair with my partner")
                type(invite)
            }
            tap("Pair with my partner")
            waitFor("Send my note")
            stable()
            val key = requireNotNull(state().snapshot?.key)
            assertNotEquals(previous, key.pair)
            previous = key.pair
            assertEquals("Fern", state().snapshot?.pair?.partner)
            assertEquals("Australia/Brisbane", state().snapshot?.pair?.zone)
            denied(guest, key)
            write("joined-" + turn)
            capture("today-" + turn)
            if (turn == 1) {
                tap("Us", scroll = false)
                tap("Personal reminder")
                waitFor("Set one reminder")
                capture("reminder")
                scale = 1.55f
                capture("reminder-large")
                scale = 1f
                assertNull(shadowOf(app.activity).lastRequestedPermission)
                tap("Back to Us")
                tap("Today", scroll = false)
                waitFor("Send my note")
                scale = 1.55f
                capture("today-large")
                app.onNodeWithText("Send my note").assertIsDisplayed().assertIsNotEnabled()
                scale = 1f
                tap("Record a voice note · 45 sec")
                app.runOnIdle {
                    val request = requireNotNull(shadowOf(app.activity).lastRequestedPermission)
                    assertArrayEquals(arrayOf(Manifest.permission.RECORD_AUDIO), request.requestedPermissions)
                    @Suppress("DEPRECATION")
                    app.activity.onRequestPermissionsResult(request.requestCode, request.requestedPermissions,
                        intArrayOf(PackageManager.PERMISSION_DENIED))
                }
                waitFor("Dismiss")
                assertTrue(state().message?.contains("Microphone access is off") == true)
                capture("denied")
                tap("Dismiss", scroll = false)
                assertNull(state().voice)
                read("sealed-1")
                runBlocking {
                    assertFalse(api.post(me, Operation.State).toString().contains("loaf"))
                    assertTrue(api.page(me, key.arguments).memories.isEmpty())
                }
                app.onNodeWithText("warm loaf", substring = true).assertDoesNotExist()
            }

            type("The rosemary by our gate")
            capture("writing-" + turn)
            tap("Send my note")
            if (turn == 2) {
                waitFor("Sent and sealed")
                assertNull(state().snapshot?.today?.theirs)
                capture("waiting")
                write("sealed-2")
                read("replied-2")
                app.runOnIdle { model.run { refresh() } }
            }
            waitFor("A warm loaf on the walk home")
            app.onNodeWithText("The rosemary by our gate").assertExists()
            stable()
            assertTrue(state().snapshot?.today?.unlocked == true)
            if (turn == 1) write("replied-1")
            capture("reveal-" + turn)
            tap("Favourite")
            waitFor("Favourited")
            tap("Memories", scroll = false)
            waitFor("Favourites only")
            app.waitUntil(timeoutMillis = 12000) { state().history.singleOrNull()?.favourite == true }
            assertEquals("A warm loaf on the walk home", state().history.single().theirs?.text)
            capture("memories-" + turn)
            tap("Our Sunday Letter")
            waitFor("Review for sharing")
            app.onNodeWithText("rosemary", substring = true).assertExists()
            app.onNodeWithText("loaf", substring = true).assertDoesNotExist()
            capture("sunday-" + turn)
            app.onNode(hasSetTextAction()).performTextReplacement("Dear Fern, our Sunday walk.")
            tap("Review for sharing")
            waitFor("Open share sheet")
            app.onNodeWithText("Dear Fern, our Sunday walk.").assertExists()
            capture("review-" + turn)
            app.onNodeWithText("Last week").assertDoesNotExist()
            tap("Back to editing")
            tap("Done", scroll = false)
            tap("Our Sunday Letter")
            waitFor("Review for sharing")
            app.onNodeWithText("Dear Fern, our Sunday walk.").assertExists()
            tap("Last week")
            waitFor("Which day would you keep?")
            tap("Done", scroll = false)
            tap("Us", scroll = false)
            waitFor("Edit my name")
            if (turn == 1) {
                tap("Plan a visit")
                tap("Save for both", scroll = false)
                waitFor("Change date")
                stable()
                assertEquals(key.day, state().snapshot?.pair?.visit)
                capture("visit")
                fun language(label: String, code: String) {
                    app.onNodeWithText(label).performScrollTo().assertIsDisplayed().assertIsEnabled().performClick()
                    // Drive the UI until the server-confirmed selection is visible.
                    app.waitUntil(timeoutMillis = 12000) {
                        app.onAllNodes(hasText(label) and isSelected()).fetchSemanticsNodes().isNotEmpty()
                    }
                    stable()
                    assertEquals(code, state().snapshot?.me?.language)
                    assertEquals(key, state().snapshot?.key)
                }
                language("Español", "es")
                capture("language-action")
                assertTrue(state().snapshot?.today?.question?.contains("¿") == true)
                language("English", "en")
            } else {
                assertNull(state().snapshot?.pair?.visit)
            }
            val personal = runBlocking { model.letters.personalExport(me.user.id,key.pair) }
            val json = requireNotNull(personal).decodeToString()
            assertTrue(json.contains("rosemary"))
            assertFalse(json.contains("loaf"))
            assertFalse(json.contains(me.accessToken))
            tap("Export my notes")
            waitFor("Save an unencrypted copy?")
            tap("Cancel", scroll = false)
            capture("us-" + turn)
            write("checked-" + turn)
            read("ended-" + turn)
            denied(me, key)
            app.runOnIdle { model.run { refresh() } }
            waitFor("Create an invitation")
            assertTrue(state().history.isEmpty())
            assertNull(state().snapshot?.today)
            // Flush the main dispatcher as the encrypted write and read return from IO.
            app.waitUntil("Purge the former couple's edits", timeoutMillis = 8000) {
                app.runOnIdle { store.saved?.contains("our Sunday walk") == false }
            }
            val retained = runBlocking { store.read() }
            assertFalse(requireNotNull(retained).contains("our Sunday walk"))
            assertFalse(retained.contains(key.pair))
            write("denied-" + turn)
        }
        tap("Sign out")
        waitFor("Show me how")
        app.waitUntil("Remove local account", timeoutMillis = 8000) {
            app.runOnIdle { store.saved == null }
        }
        assertNull(runBlocking { store.read() })
        runBlocking { api.signOut(guest) }
    }
}
