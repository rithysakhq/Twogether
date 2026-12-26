package app.twogether.android

import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import app.twogether.core.*
import kotlinx.coroutines.launch

@Composable
fun SundayInvitation(open: () -> Unit) {
    Surface(onClick = open, shape = MaterialTheme.shapes.medium,
        color = MaterialTheme.colorScheme.primaryContainer, modifier = Modifier.fillMaxWidth()) {
        Row(Modifier.padding(Spacing.gap), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Spacing.small)) {
            Mark(48)
            Column(Modifier.weight(1f)) {
                Text("Our Sunday Letter", style = MaterialTheme.typography.titleLarge.copy(fontFamily = FontFamily.Serif))
                Text("Make a letter from your favourite days.", style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}

@Composable
fun SundayEditor(model: LetterViewModel, state: LetterState, close: () -> Unit) {
    val snapshot = state.snapshot ?: return
    val pair = snapshot.pair ?: return
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val controller = model.letters
    var week by rememberSaveable { mutableStateOf("this") }
    var refresh by remember { mutableIntStateOf(0) }
    var letter by remember(week) { mutableStateOf<SundayLetter?>(null) }
    var draft by remember(week) { mutableStateOf("") }
    var review by remember(week) { mutableStateOf(false) }
    var loading by remember(week) { mutableStateOf(true) }
    var checking by remember { mutableStateOf(false) }
    var discard by remember { mutableStateOf(false) }

    LaunchedEffect(week, pair.id, refresh) {
        loading = true
        review = false
        val page = controller.sunday(week)
        letter = page
        draft = page?.let { controller.savedLetter(it) ?: it.compose(snapshot.me.name, pair.partner) }.orEmpty()
        loading = false
    }
    BackHandler(enabled = review) { review = false }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = Spacing.gap), verticalAlignment = Alignment.CenterVertically) {
            Text("Our Sunday Letter", style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f))
            TextButton(onClick = close) { Text("Done") }
        }
        key(week, review, refresh) {
            LetterPage {
                if (!review) SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    listOf("previous", "this").forEachIndexed { index, choice ->
                        SegmentedButton(
                            selected = week == choice,
                            onClick = { focus.clearFocus(); week = choice },
                            enabled = !checking,
                            shape = SegmentedButtonDefaults.itemShape(index, 2),
                            label = { Text(if (index == 0) "Last week" else "This week") }
                        )
                    }
                }
                val page = letter
                if (loading) {
                    LinearProgressIndicator(Modifier.fillMaxWidth())
                    Detail("Gathering your favourite days…")
                } else if (page == null || page.pairId != pair.id || page.author != snapshot.me.id) {
                    Detail("Couldn’t gather your favourites.")
                    Quiet("Try again") { refresh++ }
                } else {
                    Kicker("Week ending " + CivilDate.display(page.ending))
                    val original = page.compose(snapshot.me.name, pair.partner)
                    if (page.entries.isEmpty()) {
                        Mark()
                        Text("Which day would you keep?", style = MaterialTheme.typography.headlineMedium)
                        Detail("Choose Favourite on a day you both answered. Its question and your words will go here.")
                    } else if (review) {
                        Text("Review before sharing", style = MaterialTheme.typography.titleLarge)
                        PaperSurface { Text(draft, style = MaterialTheme.typography.bodyLarge.copy(fontFamily = FontFamily.Serif)) }
                        Detail("Only the text above will leave Twogether. Sharing makes a copy you can’t take back. Choose a recipient you trust.")
                        Action("Open share sheet") {
                            val intent = Intent(Intent.ACTION_SEND).setType("text/plain")
                                .putExtra(Intent.EXTRA_TEXT, draft)
                            try { context.startActivity(Intent.createChooser(intent, "Share your letter")) }
                            catch (_: ActivityNotFoundException) { controller.notice("No sharing apps are available.") }
                        }
                        Quiet("Back to editing") { review = false }
                    } else {
                        PaperSurface {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text("A letter in your words", style = MaterialTheme.typography.headlineMedium,
                                    modifier = Modifier.weight(1f))
                                Mark(46)
                            }
                            OutlinedTextField(draft, { text ->
                                if (text.codePointCount(0, text.length) <= 24000) {
                                    draft = text
                                    controller.editLetter(page, text.takeUnless { it == original })
                                } else controller.notice("Please keep your letter under 24,000 characters.")
                            }, modifier = Modifier.fillMaxWidth(), label = { Text("Letter text") },
                                textStyle = MaterialTheme.typography.bodyLarge.copy(fontFamily = FontFamily.Serif),
                                minLines = 8, maxLines = 14, enabled = !checking)
                        }
                        Detail("Your edits stay on this device. We keep up to 12 edited letters until you sign out, unpair or change the week’s favourites.")
                        Action("Review for sharing", enabled = draft.isNotBlank(), busy = checking) {
                            focus.clearFocus()
                            checking = true
                            scope.launch {
                                try {
                                    val fresh = controller.sunday(week) ?: return@launch
                                    if (fresh == page) review = true
                                    else {
                                        controller.notice("Your favourite days changed. We’ve gathered the latest version.")
                                        refresh++
                                    }
                                } finally { checking = false }
                            }
                        }
                        if (draft != original) Quiet("Start over") { discard = true }
                        if (discard) AlertDialog(
                            onDismissRequest = { discard = false },
                            title = { Text("Discard your edits?") },
                            confirmButton = { TextButton(onClick = {
                                discard = false
                                draft = original
                                controller.editLetter(page, null)
                            }) { Text("Restore the original") } },
                            dismissButton = { TextButton(onClick = { discard = false }) { Text("Cancel") } },
                        )
                    }
                }
            }
        }
    }
}
