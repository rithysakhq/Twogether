package app.twogether.core

/** Accept only the single invitation route. The user still has to confirm. */
object InviteInput {
    const val prefix = "https://twogether.example.test/invite#"
    private val digits = Regex("[a-fA-F0-9]{10}")
    private fun exact(raw: String) = raw.takeIf { digits.matches(it) }?.uppercase()

    fun link(raw: String): String? =
        if (raw.length == prefix.length + 10 && raw.startsWith(prefix))
            exact(raw.substring(prefix.length)) else null

    fun manual(raw: String): String? =
        if (raw.length > 96) null else link(raw) ?: exact(raw.filterNot { it in " -\t\r\n" })
}
