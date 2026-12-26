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

class SecureVault(context: Context) : Vault {
    private val alias = context.packageName + ".notes.v1"
    private val file = AtomicFile(File(context.noBackupFilesDir, "letters-v1"))
    private val provider = "AndroidKeyStore"

    private fun key(create: Boolean): SecretKey {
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

    override suspend fun read(): String? = withContext(Dispatchers.IO) {
        val bytes = try { file.readFully() } catch (_: FileNotFoundException) { return@withContext null }
        if (bytes.size < 28) throw ServiceFailure("secure_storage")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, bytes, 0, 12))
        cipher.updateAAD(alias.toByteArray())
        String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.UTF_8)
    }

    override suspend fun write(value: String?) = withContext(Dispatchers.IO) {
        if (value == null) {
            file.delete()
            KeyStore.getInstance(provider).apply { load(null) }.deleteEntry(alias)
            return@withContext
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(true))
        cipher.updateAAD(alias.toByteArray())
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
