package app.twogether.android

import android.content.ContextWrapper
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.security.KeyStore
import java.util.UUID
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

/** A separate key alias and temporary directory, never the account's own file. */
@RunWith(AndroidJUnit4::class)
class DeviceVaultTest {
    @Test fun deviceKeySurvivesReopenAndIsRemovedOnSignOut() = runBlocking {
        val base = InstrumentationRegistry.getInstrumentation().targetContext
        val name = base.packageName + ".test." + UUID.randomUUID()
        val folder = File(base.noBackupFilesDir, name)
        check(folder.mkdir())
        val scoped = object : ContextWrapper(base) {
            override fun getPackageName(): String = name
            override fun getNoBackupFilesDir(): File = folder
        }
        val alias = name + ".notes.v1"
        fun keys() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val vault = SecureVault(scoped)
        try {
            assertFalse(keys().containsAlias(alias))
            val note = "Morning sunlight through the window"
            vault.write(note)
            assertNotNull(keys().getKey(alias, null))
            assertNull(keys().getKey(alias, null).encoded)
            assertFalse(File(folder, "letters-v1").readBytes().toString(Charsets.ISO_8859_1).contains(note))
            assertTrue(SecureVault(scoped).read() == note)
            vault.write(null)
            assertFalse(keys().containsAlias(alias))
            assertNull(vault.read())
        } finally {
            vault.write(null)
            folder.deleteRecursively()
        }
    }
}
