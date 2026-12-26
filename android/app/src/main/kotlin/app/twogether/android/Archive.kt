package app.twogether.android

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.twogether.core.*
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.delay

@Composable
fun Memories(model: LetterViewModel, state: LetterState, sunday: () -> Unit) {
    val pair = state.snapshot?.pair ?: return
    var query by remember { mutableStateOf(state.search) }
    var favourites by remember { mutableStateOf(state.favouritesOnly) }
    LaunchedEffect(query, favourites, pair.id, state.snapshot?.me?.language) {
        if (query.isNotBlank()) delay(260)
        model.letters.loadHistory(query, favourites)
    }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(Modifier.widthIn(max = 660.dp).fillMaxSize(), contentPadding = PaddingValues(Spacing.gutter),
            verticalArrangement = Arrangement.spacedBy(Spacing.gap)) {
            item {
                Kicker("Our letters")
                Text("Memories", style = MaterialTheme.typography.headlineLarge)
            }
            item { SundayInvitation(sunday) }
            item {
                OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth(),
                    label = { Text("Search questions and notes") }, singleLine = true)
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text("Favourites only", Modifier.weight(1f))
                    Switch(favourites, { favourites = it })
                }
            }
            if (state.history.isEmpty() && !state.loadingHistory) item {
                Mark(100)
                val filtered = favourites || query.isNotBlank()
                Text(if (filtered) "No matching notes" else "A home for your notes",
                    style = MaterialTheme.typography.headlineMedium)
                Detail(if (filtered) "Try a different phrase or turn off the favourites filter."
                    else "Once you both answer, your first question and both replies will appear here.")
            }
            items(state.history, key = { it.id }) { day ->
                Column(verticalArrangement = Arrangement.spacedBy(Spacing.gap)) {
                    HorizontalDivider()
                    Kicker(LocalDate.parse(day.id).format(DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG)))
                    Text(day.question, style = MaterialTheme.typography.headlineMedium)
                    Revealed(day, pair.partner, model)
                }
            }
            if (state.loadingHistory) item { LinearProgressIndicator(Modifier.fillMaxWidth()) }
            else if (state.next != null) item {
                Quiet("Earlier notes") { model.run { loadHistory(more = true) } }
            }
        }
    }
}

@Composable
fun Us(model: LetterViewModel, state: LetterState, reminder: () -> Unit) {
    val snapshot = state.snapshot ?: return
    val pair = snapshot.pair ?: return
    LetterPage {
        Mark()
        Text(snapshot.me.name + " & " + pair.partner, style = MaterialTheme.typography.headlineLarge)
        val since = Instant.parse(pair.since).atZone(ZoneId.of(pair.zone)).toLocalDate()
        Detail("Paired on " + CivilDate.display(since.toString()))
        Detail("Your shared day resets at midnight in " + city(pair.zone) + ".")
        if (pair.streak > 0) Detail(pair.streak.toString() + if (pair.streak == 1) " day of notes together" else " days of notes together")
        VisitPanel(model, state, snapshot, pair)
        HorizontalDivider()
        if (Demo.enabled) {
            Quiet("Personal reminder", reminder)
            state.reminder?.let { Detail("Set for " + localTime(it.window.fire) + " on this device.") }
        }
        ProfileControls(model, state)
        DisplayControls(model)
        HorizontalDivider()
        Text("Local demo", style = MaterialTheme.typography.titleLarge)
        Detail("Only synthetic notes belong here. This service forgets them when it shuts down.")
        AccountTools(model, state)
    }
}
