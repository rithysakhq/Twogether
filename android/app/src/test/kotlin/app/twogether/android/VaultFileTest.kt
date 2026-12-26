package app.twogether.android

import java.io.File
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

// Robolectric has no device Keystore. Keep the substitution strictly in the
// test source set. File handling and authenticated encryption are unchanged.
internal class TrialKey : VaultKey {
    override val alias = "fixture.notes"
    var current: SecretKey? = null
        private set
    override fun key(create: Boolean): SecretKey {
        current?.let { return it }
        check(create)
        return KeyGenerator.getInstance("AES").apply { init(256) }.generateKey().also { current = it }
    }
    override fun remove() { current = null }
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [37])
class VaultFileTest {
    @Test fun foregroundAndReminderSeeOnlyCommittedSnapshots() = runBlocking {
        val path = File(RuntimeEnvironment.getApplication().noBackupFilesDir, "weekly-fixture")
        val key = TrialKey()
        val first = VaultFile(path, key)
        val reader = VaultFile(path, key)
        try {
            assertNull(first.read())
            val text = "At sunrise, by the jetty. ជួបគ្នា"
            first.write(text)
            val original = path.readBytes()
            assertFalse(original.toString(Charsets.ISO_8859_1).contains("At sunrise"))
            assertTrue(reader.read() == text)
            reader.write(text)
            assertFalse(original.contentEquals(path.readBytes()))
            val next = "A private voice draft " + "m".repeat(700_000)
            val reads = (1..6).map { async { reader.read() } }
            first.write(next)
            assertTrue(reads.awaitAll().all { it == text || it == next })
            assertTrue(VaultFile(path, key).read() == next)
            reader.write(null)
            assertNull(key.current)
            assertFalse(path.exists())
            assertNull(first.read())
        } finally {
            first.write(null)
        }
    }
}
