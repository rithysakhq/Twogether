package app.twogether.android

import android.os.Build
import androidx.compose.foundation.selection.toggleable
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.twogether.core.*
import java.time.ZoneId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@Composable
fun ProfileControls(model: LetterViewModel, state: LetterState) {
    val person = state.snapshot?.me ?: return
    var editing by remember { mutableStateOf(false) }
    var name by remember(person.name) { mutableStateOf(person.name) }
    var choosing by remember { mutableStateOf(false) }

    if (editing) {
        OutlinedTextField(name, { name = it }, Modifier.fillMaxWidth(), label = { Text("First name") }, singleLine = true)
        Action("Save name", enabled = name.isNotBlank(), busy = state.busy) {
            model.run {
                perform(Operation.Profile, mapOf("name" to name.trim()))
                if (this.state.value.message == null) editing = false
            }
        }
        Quiet("Cancel") { editing = false }
    } else Quiet("Edit my name") { name = person.name; editing = true }
    Quiet("Time zone · " + person.zone.replace('_', ' ')) { choosing = true }
    Detail("Applies to invitations you create. Your current shared day stays the same.")
    Text("Question language", style = MaterialTheme.typography.titleMedium)
    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
        listOf("en" to "English", "es" to "Español").forEachIndexed { index, (code, label) ->
            SegmentedButton(selected = person.language == code, enabled = !state.busy,
                onClick = { model.run { perform(Operation.Language, mapOf("language" to code)) } },
                shape = SegmentedButtonDefaults.itemShape(index, 2), label = { Text(label) })
        }
    }
    Detail("Only your questions change. Both notes stay in the words you wrote.")
    if (choosing) {
        val zones = remember { (ZoneId.getAvailableZoneIds().filter { "/" in it }.sorted() + "UTC").distinct() }
        var search by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { choosing = false },
            title = { Text("Your time zone") },
            text = {
                Column {
                    OutlinedTextField(search, { search = it }, label = { Text("City or region") }, singleLine = true)
                    val matches = zones.filter { it.replace('_', ' ').contains(search, ignoreCase = true) }
                    LazyColumn(Modifier.heightIn(max = 330.dp)) {
                        if (matches.isEmpty()) item { Detail("No matching time zones") }
                        items(matches, key = { it }) { zone ->
                            TextButton(onClick = {
                                choosing = false
                                model.run { perform(Operation.Profile, mapOf("name" to person.name, "zone" to zone)) }
                            }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)
                                .semantics { selected = zone == person.zone }) {
                                Text(zone.replace('_', ' ') + if (zone == person.zone) " · Selected" else "")
                            }
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { choosing = false }) { Text("Cancel") } },
        )
    }
}

@Composable
fun DisplayControls(model: LetterViewModel) {
    val theme by model.theme.collectAsStateWithLifecycle()
    val large by model.largeReading.collectAsStateWithLifecycle()
    val colors by model.deviceColors.collectAsStateWithLifecycle()
    Text("Appearance", style = MaterialTheme.typography.titleMedium)
    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
        listOf("System", "Light", "Dark").forEachIndexed { index, label ->
            SegmentedButton(selected = label == theme, onClick = { model.chooseTheme(label) },
                shape = SegmentedButtonDefaults.itemShape(index, 3), label = { Text(label) })
        }
    }
    DisplaySwitch("Larger reading text", large, model::chooseSize)
    if (Build.VERSION.SDK_INT >= 31) {
        DisplaySwitch("Use device colors", colors, model::chooseDeviceColors)
        Detail("Adapt the paper and navigation while keeping each person’s accent.")
    }
}

@Composable
private fun DisplaySwitch(label: String, enabled: Boolean, update: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp)
        .toggleable(enabled, role = Role.Switch, onValueChange = update),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f))
        Switch(checked = enabled, onCheckedChange = null)
    }
}

@Composable
fun AccountTools(model: LetterViewModel, state: LetterState) {
    val snapshot = state.snapshot ?: return
    val owner = snapshot.me.id
    val pair = snapshot.pair
    var confirm by remember { mutableStateOf<Operation?>(null) }
    // Authorization is deliberately lost if the picker outlives this screen.
    var allowed by remember(owner, pair?.id) { mutableStateOf(false) }
    val resolver = LocalContext.current.applicationContext.contentResolver
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        val approved = allowed
        allowed = false
        if (approved && uri != null && uri.scheme == "content") {
            model.run {
                val data = personalExport(owner, pair?.id) ?: return@run
                try {
                    withContext(Dispatchers.IO) {
                        requireNotNull(resolver.openOutputStream(uri, "wt")).use { it.write(data) }
                    }
                    if (this.state.value.snapshot?.me?.id == owner) notice("Your export has been saved.")
                } catch (error: CancellationException) { throw error }
                catch (_: Exception) { notice("Couldn’t save your export. Choose another location and try again.") }
                finally { data.fill(0) }
            }
        }
    }
    Quiet("Export my notes") { confirm = Operation.Export }
    Quiet("Sign out") { model.run { signOut() } }
    if (pair != null) TextButton(onClick = { confirm = Operation.Unpair },
        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
        Text("Unpair", color = MaterialTheme.colorScheme.error)
    }
    TextButton(onClick = { confirm = Operation.Delete }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
        Text("Delete my account", color = MaterialTheme.colorScheme.error)
    }

    confirm?.let { op ->
        val deleting = op == Operation.Delete
        val exporting = op == Operation.Export
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text(when {
                exporting -> "Save an unencrypted copy?"
                deleting -> "Permanently delete this account?"
                else -> "Unpair from " + pair?.partner + "?"
            }) },
            text = { Text(when {
                exporting -> "The file includes your first name, time zone, dates, questions and your text from the current pairing. It marks voice notes without including recordings. Choose a private location."
                deleting -> "Your account and shared history will be deleted for both people. Saved exports remain outside Twogether. This cannot be undone."
                else -> "You’ll both lose access to these notes and favourites. Pairing again starts a new history."
            }) },
            confirmButton = {
                TextButton(onClick = {
                    confirm = null
                    if (exporting) {
                        allowed = true
                        picker.launch("Twogether.json")
                    } else model.run { perform(op, mapOf("confirm" to owner)) }
                }) {
                    Text(when {
                        exporting -> "Choose where to save"
                        deleting -> "Delete account and history"
                        else -> "Unpair both accounts"
                    }, color = if (exporting) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text("Cancel") } }
        )
    }
}
