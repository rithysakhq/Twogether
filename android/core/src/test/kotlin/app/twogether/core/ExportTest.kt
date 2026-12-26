package app.twogether.core

import kotlinx.serialization.json.jsonObject
import kotlin.test.*

class ExportTest {
    @Test fun exportStripsUnknownFieldsAndRejectsNewVersions() {
        val input = Wire.format.parseToJsonElement("""
            {"version":1,"name":"Fern","zone":"UTC","session":"omit",
             "entries":[{"day":"2026-03-07","question":"What did you see?",
                         "text":"A garden","voice":false,"theirs":"omit"}]}
        """).jsonObject
        val checked = PersonalExport.checked(input).decodeToString()
        assertEquals("A garden", Wire.format.decodeFromString<PersonalExport>(checked).entries.single().text)
        assertFalse(checked.contains("omit"))
        val newer = Wire.format.parseToJsonElement("""
            {"version":2,"name":"Fern","zone":"UTC","entries":[]}
        """).jsonObject
        assertFailsWith<ServiceFailure> { PersonalExport.checked(newer) }
    }
}
