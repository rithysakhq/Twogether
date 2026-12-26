package app.twogether.core

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*

/** Re-encode the documented fields before handing content to the system picker. */
@Serializable
data class PersonalExport(val version: Int, val name: String, val zone: String, val entries: List<Entry>) {
    @Serializable data class Entry(val day: String, val question: String, val text: String, val voice: Boolean) {
        override fun toString() = "Entry(redacted)"
    }
    override fun toString() = "PersonalExport(redacted)"

    companion object {
        fun checked(response: JsonObject): ByteArray {
            val value = Wire.format.decodeFromJsonElement<PersonalExport>(response)
            if (value.version != 1) throw ServiceFailure("invalid")
            return Wire.format.encodeToString(value).toByteArray(Charsets.UTF_8)
        }
    }
}
