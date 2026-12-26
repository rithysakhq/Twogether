package app.twogether.android

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import app.twogether.core.*
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.FormatStyle
import java.time.format.DateTimeFormatter

@Composable
fun Today(model: LetterViewModel, state: LetterState, railMark: Boolean) {
    BoxWithConstraints(Modifier.fillMaxSize()) {
        // An unusually short landscape keyboard still needs room for a line of text.
        val compact = maxHeight < 630.dp
        val keepSendVisible = maxHeight >= 240.dp &&
            (compact || WindowInsets.isImeVisible || LocalDensity.current.fontScale >= 1.25f)
        TodayPage(model, state, compact, railMark, keepSendVisible)
    }
}

@Composable
private fun TodayPage(
    model: LetterViewModel, state: LetterState, compact: Boolean, railMark: Boolean, keepSendVisible: Boolean,
) {
    val pair = state.snapshot?.pair ?: return
    val day = state.snapshot?.today ?: return
    val focus = LocalFocusManager.current
    var recording by remember(day.id, day.state) { mutableStateOf(false) }
    val send: @Composable () -> Unit = {
        Action(if (state.pending) "Retry sending" else stringResource(R.string.send_note),
            enabled = !recording && (state.draft.isNotBlank() || state.voice != null) && state.length <= 1500,
            busy = state.busy) {
            focus.clearFocus()
            model.run { answer() }
        }
    }
    val pinned = keepSendVisible && day.state == Phase.Open && !recording
    LetterPage(compact, footer = if (pinned) send else null) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Kicker(if (day.unlocked) "Both notes are open" else "A note for " + pair.partner)
                Detail(LocalDate.parse(day.id).format(DateTimeFormatter.ofPattern("EEEE, d MMMM")))
            }
            if (!railMark) Mark(if (compact) 48 else 72)
        }
        Text(day.question, style = if (compact) MaterialTheme.typography.headlineMedium
            else MaterialTheme.typography.headlineLarge, modifier = Modifier.semantics { heading() })
        when (day.state) {
            Phase.Open -> {
                OutlinedTextField(
                    state.draft, model.letters::edit, Modifier.fillMaxWidth(),
                    enabled = !state.busy, minLines = if (compact) 3 else 4, maxLines = 12,
                    label = { Text(stringResource(R.string.write_note)) },
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                    isError = state.length > 1500,
                    shape = MaterialTheme.shapes.medium,
                    supportingText = {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(when {
                                state.pending -> "Pending"
                                state.draft.isEmpty() -> "Private until you both answer"
                                else -> "Private draft"
                            }, Modifier.weight(1f))
                            Text(state.length.toString() + " / 1,500")
                        }
                    })
                if (Demo.enabled) key(day.id) { VoiceControls(model, state, recording) { recording = it } }
                if (!pinned && !recording) send()
                if (!state.pending) when {
                    day.skipRequested -> Detail("You offered to skip. The day stays open unless you both agree.")
                    day.partnerSkip -> Detail("Your partner offered a day off. Agree to skip, or send a note to keep today’s question.")
                }
                if (!recording && !state.pending) Quiet(when {
                    day.skipRequested -> "Withdraw skip request"
                    day.partnerSkip -> "Agree to skip today"
                    else -> "Suggest skipping today"
                }) { model.run { skip() } }
            }
            Phase.Waiting -> {
                day.mine?.let { note -> Note("You", note.text) { if (note.voice) Detail("Voice note attached") } }
                Text("Sent and sealed", style = MaterialTheme.typography.titleLarge,
                    color = MaterialTheme.colorScheme.secondary,
                    modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
                Text("Your notes will open together after " + pair.partner + " answers. You can come back later.")
            }
            Phase.Revealed -> Revealed(day, pair.partner, model)
            Phase.Skipped -> Text("You both took today off. Tomorrow brings a new question.")
        }
        val zone = ZoneId.systemDefault()
        val local = day.resetTime.atZone(zone)
        val time = local.format(DateTimeFormatter.ofPattern("EEE")) + " " +
            local.format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT))
        val place = if (zone.id == pair.zone) " · " + city(pair.zone)
                    else " here · midnight in " + city(pair.zone)
        Detail("Next question " + time + place)
        if (state.offline) Quiet("Try connecting again") { model.run { refresh() } }
    }
}

@Composable
fun Revealed(day: Day, partner: String, model: LetterViewModel) {
    val mine = day.mine ?: return
    val theirs = day.theirs ?: return
    if (!day.unlocked) return
    var showOptions by remember { mutableStateOf(false) }
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        if (maxWidth >= 552.dp && LocalDensity.current.fontScale < 1.25f) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Spacing.small)) {
                Box(Modifier.weight(1f)) { ReplyNote(model, day, partner, theirs, false) }
                Box(Modifier.weight(1f)) { ReplyNote(model, day, "You", mine, true) }
            }
        } else Column(verticalArrangement = Arrangement.spacedBy(Spacing.small)) {
            ReplyNote(model, day, partner, theirs, false)
            ReplyNote(model, day, "You", mine, true)
        }
    }
    FlowRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Spacing.small)) {
        TextButton(onClick = {
            model.run { perform(Operation.Favourite, mapOf("day" to day.id, "enabled" to (!day.favourite).toString())) }
        }) { Text(if (day.favourite) "Favourited" else "Favourite") }
        Box {
            TextButton(onClick = { showOptions = true }) { Text("React") }
            DropdownMenu(expanded = showOptions, onDismissRequest = { showOptions = false }) {
                listOf("heart" to "Love this", "smile" to "Made me smile", "talk" to "Let’s talk",
                    "" to "Remove reaction").forEach { (value, label) ->
                    if (value.isNotEmpty() || theirs.reaction != null) DropdownMenuItem(
                        text = { Text(label) }, onClick = {
                            showOptions = false
                            model.run { perform(Operation.React, mapOf("day" to day.id, "reaction" to value)) }
                        })
                }
            }
        }
    }
}
