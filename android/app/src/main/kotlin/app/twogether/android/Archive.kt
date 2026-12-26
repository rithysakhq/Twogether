package app.twogether.android

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.twogether.core.*
import java.time.Instant
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.delay

@Composable
fun Memories(model: LetterViewModel, state: LetterState) {
    val pair = state.snapshot?.pair ?: return
    var query by remember { mutableStateOf(state.search) }
    var favourites by remember { mutableStateOf(state.favouritesOnly) }
    LaunchedEffect(query, favourites, pair.id) {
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
fun Us(model: LetterViewModel, state: LetterState) {
    val snapshot = state.snapshot ?: return
    val pair = snapshot.pair ?: return
    val theme by model.theme.collectAsStateWithLifecycle()
    var editing by remember { mutableStateOf(false) }
    var name by remember(state.name) { mutableStateOf(state.name) }
    var confirm by remember { mutableStateOf<Operation?>(null) }

    LetterPage {
        Mark()
        Text(snapshot.me.name + " & " + pair.partner, style = MaterialTheme.typography.headlineLarge)
        Detail("Paired on " + localTime(Instant.parse(pair.since)))
        Detail("Your shared day resets at midnight in " + city(pair.zone) + ".")
        if (pair.streak > 0) Detail(pair.streak.toString() + if (pair.streak == 1) " day of notes together" else " days of notes together")
        HorizontalDivider()
        if (editing) {
            OutlinedTextField(name, { name = it }, Modifier.fillMaxWidth(), label = { Text("First name") }, singleLine = true)
            Action("Save name", enabled = name.isNotBlank(), busy = state.busy) {
                model.run {
                    perform(Operation.Profile, mapOf("name" to name))
                    if (this.state.value.message == null) editing = false
                }
            }
        } else Quiet("Edit my name") { editing = true }
        Text("Appearance", style = MaterialTheme.typography.titleMedium)
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
            listOf("System", "Light", "Dark").forEachIndexed { index, label ->
                SegmentedButton(selected = label == theme, onClick = { model.chooseTheme(label) },
                    shape = SegmentedButtonDefaults.itemShape(index, 3), label = { Text(label) })
            }
        }
        HorizontalDivider()
        Text("Local demo", style = MaterialTheme.typography.titleLarge)
        Detail("Only synthetic notes belong here. This service forgets them when it shuts down.")
        Quiet("Sign out") { model.run { signOut() } }
        TextButton(onClick = { confirm = Operation.Unpair }) { Text("Unpair", color = MaterialTheme.colorScheme.error) }
        TextButton(onClick = { confirm = Operation.Delete }) { Text("Delete my account", color = MaterialTheme.colorScheme.error) }
    }

    confirm?.let { op ->
        val deleting = op == Operation.Delete
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text(if (deleting) "Permanently delete this account?" else "Unpair from " + pair.partner + "?") },
            text = { Text(if (deleting) "Your account and shared notes will be deleted for both people. This cannot be undone."
                else "You’ll both lose access to these notes and favourites. Pairing again starts a new history.") },
            confirmButton = {
                TextButton(onClick = {
                    confirm = null
                    model.run { perform(op, mapOf("confirm" to snapshot.me.id)) }
                }) { Text(if (deleting) "Delete account and history" else "Unpair", color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text("Cancel") } }
        )
    }
}
