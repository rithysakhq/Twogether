package app.twogether.core

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.Proxy
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.*
import kotlinx.serialization.encodeToString

interface Letters {
    suspend fun requestCode(email: String)
    suspend fun verify(email: String, code: String): Session
    suspend fun signOut(session: Session)
    suspend fun post(session: Session, op: Operation, args: Map<String, String> = emptyMap()): JsonObject

    suspend fun snapshot(session: Session, op: Operation = Operation.State, args: Map<String, String> = emptyMap()): Snapshot =
        Wire.format.decodeFromJsonElement<Snapshot>(post(session, op, args)).validated(session)

    suspend fun page(session: Session, args: Map<String, String>): Page {
        val value = Wire.format.decodeFromJsonElement<Page>(post(session, Operation.History, args))
        if (value.pairId != args["pair"] || value.memories.any { !it.unlocked }) throw ServiceFailure("invalid")
        return value
    }
}

object Wire {
    val format = Json { ignoreUnknownKeys = true }
}

@Serializable private data class Envelope(val op: String, val arg: Map<String, String>)

/** Only the emulator's host alias or literal loopback is supported. No URL overrides. */
class LocalService(private val enabled: Boolean, emulator: Boolean = true) : Letters {
    private val base = if (emulator) "http://10.0.2.2:47832" else "http://127.0.0.1:47832"

    private suspend fun request(route: String, payload: String, token: String? = null): JsonObject =
        withContext(Dispatchers.IO) {
            if (!enabled) throw ServiceFailure("preview")
            val connection = URI.create(base + route).toURL().openConnection(Proxy.NO_PROXY) as HttpURLConnection
            try {
                connection.apply {
                    instanceFollowRedirects = false
                    useCaches = false
                    connectTimeout = 5000
                    readTimeout = 7500
                    requestMethod = "POST"
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                    setRequestProperty("Cache-Control", "no-store")
                    if (token != null) setRequestProperty("Authorization", "Bearer " + token)
                }
                connection.outputStream.use { it.write(payload.toByteArray(Charsets.UTF_8)) }
                val status = connection.responseCode
                if (status == 401) throw ServiceFailure("signed_out")
                if (status in 300..399) throw ServiceFailure("invalid")
                val stream = if (status in 200..299) connection.inputStream else connection.errorStream
                val result = stream?.bufferedReader()?.use { it.readText() } ?: throw ServiceFailure("invalid")
                val body = Wire.format.parseToJsonElement(result).jsonObject
                body["error"]?.jsonPrimitive?.content?.let { throw ServiceFailure(it) }
                if (status !in 200..299) throw ServiceFailure("invalid")
                body
            } catch (_: IOException) {
                throw ServiceFailure("offline")
            } catch (_: SerializationException) {
                throw ServiceFailure("invalid")
            } finally {
                connection.disconnect()
            }
        }

    override suspend fun requestCode(email: String) {
        request("/auth/v1/otp", Wire.format.encodeToString(mapOf("email" to email)))
    }

    override suspend fun verify(email: String, code: String): Session {
        val body = Wire.format.encodeToString(mapOf("email" to email, "token" to code, "type" to "email"))
        return Wire.format.decodeFromJsonElement(request("/auth/v1/verify", body))
    }

    override suspend fun signOut(session: Session) {
        try { request("/auth/v1/logout", "{}", session.accessToken) } catch (_: ServiceFailure) { }
    }

    override suspend fun post(session: Session, op: Operation, args: Map<String, String>) =
        request("/rest/v1/rpc/together_v1", Wire.format.encodeToString(Envelope(op.wire, args)), session.accessToken)
}
