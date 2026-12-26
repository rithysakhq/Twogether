package app.twogether.android

import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.compose.*
import app.twogether.core.*

private val Destination.drawable: Int get() = when (this) {
    Destination.Today -> R.drawable.today
    Destination.Memories -> R.drawable.memories
    Destination.Us -> R.drawable.us
}
private val Destination.title: Int get() = when (this) {
    Destination.Today -> R.string.today
    Destination.Memories -> R.string.memories
    Destination.Us -> R.string.us
}

@Composable
fun LetterApp(model: LetterViewModel, state: LetterState) {
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize().safeDrawingPadding().imePadding()) {
            val message = state.message
            if (message != null) {
                Surface(color = MaterialTheme.colorScheme.primaryContainer) {
                    Row(Modifier.fillMaxWidth().padding(horizontal = Spacing.gap),
                        verticalAlignment = Alignment.CenterVertically) {
                        Text(message, Modifier.weight(1f).semantics { liveRegion = LiveRegionMode.Polite },
                            style = MaterialTheme.typography.bodyMedium)
                        TextButton(onClick = { model.letters.dismiss() }) { Text("Dismiss") }
                    }
                }
            }
            when {
                state.starting -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
                state.step == Step.Home -> key(state.snapshot?.pair?.id) { WithNotePlayer(model) { PairedHome(model, state) } }
                state.step == Step.Pair -> Pairing(model, state)
                else -> FirstMinute(model, state)
            }
        }
    }
}

@Composable
private fun PairedHome(model: LetterViewModel, state: LetterState) {
    val nav = rememberNavController()
    val entry by nav.currentBackStackEntryAsState()
    val selected = entry?.destination?.route ?: Destination.Today.name
    fun open(item: Destination) {
        nav.navigate(item.name) {
            popUpTo(nav.graph.findStartDestination().id) { saveState = true }
            launchSingleTop = true
            restoreState = true
        }
    }
    LaunchedEffect(state.openToday) {
        if (state.openToday) {
            open(Destination.Today)
            model.letters.handledReminder()
        }
    }
    val detail = selected == "Sunday" || selected == "Reminder"
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val rail = maxWidth >= 650.dp
        val railMark = maxHeight >= 420.dp
        Row(Modifier.fillMaxSize()) {
            if (rail && !detail) {
                NavigationRail(windowInsets = WindowInsets(0)) {
                    if (railMark) {
                        Spacer(Modifier.height(Spacing.gutter))
                        Mark(52)
                        Spacer(Modifier.height(Spacing.gutter))
                    }
                    Destination.entries.forEach { item ->
                        NavigationRailItem(selected = selected == item.name, onClick = { open(item) },
                            icon = { Icon(painterResource(item.drawable), null) },
                            label = { Text(stringResource(item.title)) })
                    }
                }
            }
            Column(Modifier.weight(1f)) {
                NavHost(nav, startDestination = Destination.Today.name, modifier = Modifier.weight(1f)) {
                    composable(Destination.Today.name) { Today(model, state, rail && railMark) }
                    composable(Destination.Memories.name) {
                        Memories(model, state) { nav.navigate("Sunday") { launchSingleTop = true } }
                    }
                    composable("Sunday") { SundayEditor(model, state) { nav.popBackStack() } }
                    composable(Destination.Us.name) {
                        Us(model, state) { nav.navigate("Reminder") { launchSingleTop = true } }
                    }
                    if (Demo.enabled) composable("Reminder") {
                        PersonalReminder(model, state) { nav.popBackStack() }
                    }
                }
                if (!rail && !detail && !WindowInsets.isImeVisible) {
                    NavigationBar(windowInsets = WindowInsets(0)) {
                        Destination.entries.forEach { item ->
                            NavigationBarItem(selected = selected == item.name, onClick = { open(item) },
                                icon = { Icon(painterResource(item.drawable), null) },
                                label = { Text(stringResource(item.title)) })
                        }
                    }
                }
            }
        }
    }
}
