package app.twogether.android

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import app.twogether.core.ServiceFailure
import app.twogether.core.Vault
import java.io.File
import java.io.FileNotFoundException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

class SecureVault(context: Context) : Vault by VaultFile(
    File(context.noBackupFilesDir, "letters-v1"),
    DeviceKey(context.packageName + ".notes.v1"),
)

internal interface VaultKey {
    val alias: String
    fun key(create: Boolean): SecretKey
    fun remove()
}

private class DeviceKey(override val alias: String) : VaultKey {
    private val provider = "AndroidKeyStore"

    override fun remove() {
        KeyStore.getInstance(provider).apply { load(null) }.deleteEntry(alias)
    }

    override fun key(create: Boolean): SecretKey {
        val store = KeyStore.getInstance(provider).apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        if (!create) throw ServiceFailure("secure_storage")
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, provider).run {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setRandomizedEncryptionRequired(true)
                .build())
            generateKey()
        }
    }
}

// The reminder receiver and the foreground activity may have different
// Vault instances. AtomicFile needs coordination across both callers.
internal class VaultFile(path: File, private val keys: VaultKey) : Vault {
    private val file = AtomicFile(path)
    private companion object { val mutex = Mutex() }

    private suspend fun <T> transaction(block: () -> T): T = withContext(Dispatchers.IO) {
        mutex.withLock { block() }
    }

    override suspend fun read(): String? = transaction {
        val bytes = try { file.readFully() } catch (_: FileNotFoundException) { return@transaction null }
        if (bytes.size < 28) throw ServiceFailure("secure_storage")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, keys.key(false), GCMParameterSpec(128, bytes, 0, 12))
        cipher.updateAAD(keys.alias.toByteArray())
        String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.UTF_8)
    }

    override suspend fun write(value: String?) = transaction {
        if (value == null) {
            file.delete()
            keys.remove()
            return@transaction
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, keys.key(true))
        cipher.updateAAD(keys.alias.toByteArray())
        require(cipher.iv.size == 12)
        val bytes = cipher.iv + cipher.doFinal(value.toByteArray())
        val stream = file.startWrite()
        try {
            stream.write(bytes)
            file.finishWrite(stream)
        } catch (failure: Exception) {
            file.failWrite(stream)
            throw failure
        }
    }
}
