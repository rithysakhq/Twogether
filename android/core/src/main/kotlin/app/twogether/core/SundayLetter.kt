package app.twogether.core

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.temporal.ChronoUnit
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.decodeFromJsonElement

object CivilDate {
    fun parse(label: String): LocalDate? = runCatching { LocalDate.parse(label) }.getOrNull()
        ?.takeIf { label.length == 10 && it.toString() == label }

    fun display(label: String): String = parse(label)?.format(
        DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG)) ?: label
    fun distance(from: String, to: String): Long? {
        val start = parse(from) ?: return null
        val end = parse(to) ?: return null
        return ChronoUnit.DAYS.between(start, end)
    }
}

@Serializable
data class SundayLetter(
    val author: String, val pairId: String, val ending: String, val entries: List<PersonalExport.Entry>,
) {
    override fun toString() = "SundayLetter(redacted)"

    fun validated(owner: String, pair: String): SundayLetter {
        if (author != owner || pairId != pair || CivilDate.parse(ending)?.dayOfWeek != DayOfWeek.SUNDAY ||
            entries.size > 7) throw ServiceFailure("invalid")
        var last = ""
        entries.forEach {
            if (it.day <= last || (CivilDate.distance(it.day, ending) ?: -1) !in 0L..6L ||
                it.question.isEmpty() || (it.text.isEmpty() && !it.voice)) throw ServiceFailure("invalid")
            last = it.day
        }
        return this
    }

    fun compose(me: String, partner: String): String {
        if (entries.isEmpty()) return ""
        val notes = entries.map {
            "“" + it.question + "”\n" + it.text.ifEmpty { "I left this answer in a voice note." }
        }
        return (listOf("Dear $partner,", "Here’s what I want to remember from our week.") +
            notes + listOf("Until our next hello,\n$me")).joinToString("\n\n")
    }

    val key get() = SundayKey(author, pairId, ending, entries.map { it.day })
}

@Serializable data class SundayKey(val author: String, val pairId: String, val ending: String, val days: List<String>)
@Serializable data class SundayDraft(val key: SundayKey, val text: String) {
    override fun toString() = "SundayDraft(redacted)"
}

suspend fun Letters.sunday(session: Session, pair: String, week: String): SundayLetter {
    val data = post(session, Operation.History, mapOf("pair" to pair, "sunday" to week))
    return Wire.format.decodeFromJsonElement<SundayLetter>(data).validated(session.user.id, pair)
}
