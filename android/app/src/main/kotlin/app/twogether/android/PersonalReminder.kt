package app.twogether.android

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.text.format.DateFormat
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import app.twogether.core.*
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.CompletableDeferred

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ClockField(label: String, minute: Int, save: (Int) -> Unit) {
    var show by remember { mutableStateOf(false) }
    val time = LocalTime.of(minute / 60, minute % 60)
    val use24 = DateFormat.is24HourFormat(LocalContext.current)
    val formatted = if (use24) time.format(DateTimeFormatter.ofPattern("HH:mm"))
        else time.format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT))
    OutlinedButton(onClick = { show = true }, border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
        Text("$label · $formatted")
    }
    if (show) {
        val clock = rememberTimePickerState(initialHour = time.hour, initialMinute = time.minute, is24Hour = use24)
        AlertDialog(onDismissRequest = { show = false }, title = { Text(label) },
            text = { TimeInput(state = clock) },
            confirmButton = {
                TextButton(onClick = { save(clock.hour * 60 + clock.minute); show = false }) { Text("Set time") }
            },
            dismissButton = { TextButton(onClick = { show = false }) { Text("Cancel") } })
    }
}

@Composable
fun PersonalReminder(model: LetterViewModel, state: LetterState, back: () -> Unit) {
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences("display", Context.MODE_PRIVATE) }
    var from by remember { mutableIntStateOf(prefs.getInt("quietFrom", 1320)) }
    var until by remember { mutableIntStateOf(prefs.getInt("quietUntil", 480)) }
    var minute by remember { mutableIntStateOf(1140) }
    val pending = state.reminder
    val open = state.snapshot?.today?.state == Phase.Open
    var request by remember { mutableStateOf<CompletableDeferred<Boolean>?>(null) }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        request?.complete(it)
        request = null
    }
    DisposableEffect(Unit) { onDispose { request?.cancel() } }

    LetterPage {
        Quiet("Back to Us", back)
        Kicker("Personal reminder")
        Text("A little time for two", style = MaterialTheme.typography.headlineLarge)
        Detail("One quiet reminder on this device. It won’t include names, questions or replies.")
        if (pending != null) {
            Text("Set for " + localTime(pending.window.fire) + ".")
            Quiet("Cancel reminder") { model.run { cancelReminder() } }
        } else {
            if (open) ClockField("Remind me at", minute) { minute = it }
            else Detail("You can set a reminder when a new question opens.")
            HorizontalDivider()
            Text("Quiet hours", style = MaterialTheme.typography.titleLarge)
            ClockField("Start", from) { from = it; prefs.edit().putInt("quietFrom", it).apply() }
            ClockField("End", until) { until = it; prefs.edit().putInt("quietUntil", it).apply() }
            Detail("Times here use " + defaultTimeZone() + ". The quiet hours apply to this device.")
            if (from == until) Text("Choose two different quiet times.", color = MaterialTheme.colorScheme.error)
            if (open) {
                state.snapshot?.today?.resetTime?.let { Detail("Choose a time before " + localTime(it) + ".") }
                Action("Set one reminder", enabled = !state.offline && from != until, busy = state.busy) {
                    val choice = ReminderChoice(defaultTimeZone(), minute, from, until)
                    model.run {
                        arrangeReminder(choice) {
                            if (Build.VERSION.SDK_INT < 33 ||
                                context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                                PackageManager.PERMISSION_GRANTED) true
                            else {
                                val permission = CompletableDeferred<Boolean>()
                                request = permission
                                launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
                                permission.await()
                            }
                        }
                    }
                }
            }
        }
    }
}
