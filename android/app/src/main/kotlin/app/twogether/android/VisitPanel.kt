package app.twogether.android

import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.twogether.core.*
import java.time.Instant
import java.time.ZoneOffset

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun VisitPanel(model: LetterViewModel, state: LetterState, snapshot: Snapshot, pair: PairInfo) {
    val today = CivilDate.parse(snapshot.today?.id ?: return) ?: return
    val visit = pair.visit?.let { CivilDate.parse(it) }
    var choosing by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf(false) }
    var expected by remember { mutableStateOf("") }
    val enabled = !state.offline && !state.busy
    fun save(day: String) {
        val args = mapOf("pair" to pair.id, "expected" to expected, "visit" to day)
        model.run { perform(Operation.Visit, args) }
    }

    PaperSurface {
        Text("Our next visit", color = MaterialTheme.colorScheme.secondary, style = MaterialTheme.typography.titleMedium)
        if (visit != null) {
            val days = visit.toEpochDay() - today.toEpochDay()
            Text(when {
                days < 0 -> "That date has passed"
                days == 0L -> "Today"
                days == 1L -> "One more sleep"
                else -> "$days days to go"
            }, style = MaterialTheme.typography.headlineMedium)
            Detail(CivilDate.display(visit.toString()))
        }
        FilledTonalButton(onClick = { expected = pair.visit.orEmpty(); choosing = true },
            enabled = enabled, modifier = Modifier.heightIn(min = 48.dp)) {
            Text(if (visit == null) "Plan a visit" else "Change date")
        }
        if (visit != null) TextButton(onClick = { expected = pair.visit.orEmpty(); removing = true },
            enabled = enabled, modifier = Modifier.heightIn(min = 48.dp)) {
            Text("Remove date", color = MaterialTheme.colorScheme.error)
        }
    }
    if (choosing) {
        val first = today.atStartOfDay().toInstant(ZoneOffset.UTC).toEpochMilli()
        val available = remember(first) {
            object : SelectableDates {
                override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis >= first
                override fun isSelectableYear(year: Int) = year >= today.year
            }
        }
        val calendar = rememberDatePickerState(
            initialSelectedDateMillis = maxOf(today, visit ?: today).atStartOfDay().toInstant(ZoneOffset.UTC).toEpochMilli(),
            yearRange = today.year..maxOf(2100, today.year + 1, visit?.year ?: today.year),
            selectableDates = available,
        )
        DatePickerDialog(
            onDismissRequest = { choosing = false },
            confirmButton = {
                TextButton(onClick = {
                    val chosen = calendar.selectedDateMillis ?: return@TextButton
                    choosing = false
                    save(Instant.ofEpochMilli(chosen).atZone(ZoneOffset.UTC).toLocalDate().toString())
                }, enabled = enabled && calendar.selectedDateMillis != null) { Text("Save for both") }
            },
            dismissButton = { TextButton(onClick = { choosing = false }) { Text("Cancel") } },
        ) {
            DatePicker(calendar, title = {
                Text("Shared visit · " + city(pair.zone), modifier = Modifier.padding(start = 24.dp, top = 16.dp))
            })
        }
    }
    if (removing) AlertDialog(
        onDismissRequest = { removing = false },
        title = { Text("Remove this date for both of you?") },
        confirmButton = { TextButton(onClick = { removing = false; save("") }, enabled = enabled) {
            Text("Remove for both", color = MaterialTheme.colorScheme.error)
        } },
        dismissButton = { TextButton(onClick = { removing = false }) { Text("Cancel") } },
    )
}
