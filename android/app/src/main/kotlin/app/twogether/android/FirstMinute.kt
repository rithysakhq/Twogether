package app.twogether.android

import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.TextObfuscationMode
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.*
import androidx.compose.ui.unit.dp
import app.twogether.core.*
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

@Composable
fun LetterPage(
    compact: Boolean = false,
    footer: (@Composable () -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
        Column(Modifier.widthIn(max = 660.dp).fillMaxWidth().weight(1f)
            .verticalScroll(rememberScrollState())
            .padding(horizontal = Spacing.gutter, vertical = if (compact) Spacing.small else Spacing.gutter),
            verticalArrangement = Arrangement.spacedBy(if (compact) Spacing.small else Spacing.gap),
            content = content)
        if (footer != null) {
            Box(Modifier.widthIn(max = 660.dp).fillMaxWidth()
                .padding(horizontal = Spacing.gutter, vertical = Spacing.micro)) { footer() }
        }
    }
}

@Composable
private fun Example(sealed: Boolean) {
    Kicker(if (sealed) "2 of 3  /  Example" else "3 of 3  /  Example")
    Text(stringResource(R.string.example_question), style = MaterialTheme.typography.headlineMedium)
    Note("You", "Picking a loaf at the bakery. You always find the one with the crispiest crust.")
    if (sealed) PaperSurface {
        Text("Milo’s note is sealed", style = MaterialTheme.typography.titleMedium,
            color = MaterialTheme.colorScheme.secondary)
        Detail("You each get to answer in your own words before either of you can read the other’s note.")
    } else {
        Note("Milo", "The walk home with a warm loaf between us. We never make it back with both ends.", partner = true)
        Detail("Your real notes will stay in Memories. This example won’t be saved.")
    }
}

@Composable
fun FirstMinute(model: LetterViewModel, state: LetterState) {
    val letters = model.letters
    val focus = LocalFocusManager.current
    var name by remember(state.name) { mutableStateOf(state.name) }
    var email by remember(state.email) { mutableStateOf(state.email) }
    val verification = remember(state.step) { TextFieldState() }
    val previous = when (state.step) {
        Step.Sealed, Step.Email -> Step.Welcome
        Step.Example -> Step.Sealed
        Step.Code -> Step.Email
        else -> null
    }
    BackHandler(enabled = previous != null) { previous?.let { letters.move(it) } }
    key(state.step) {
        LetterPage {
            when (state.step) {
                Step.Welcome -> {
                    Row(verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(Spacing.small)) {
                        Mark(52)
                        Text(stringResource(R.string.app_name), style = MaterialTheme.typography.headlineMedium)
                    }
                    Kicker("1 of 3  /  A daily letter")
                    Text(stringResource(R.string.welcome), style = MaterialTheme.typography.headlineLarge)
                    Text(stringResource(R.string.intro), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    PaperSurface {
                        Kicker("Example question")
                        Text(stringResource(R.string.example_question), style = MaterialTheme.typography.headlineMedium)
                    }
                    Action(stringResource(R.string.show_me_how)) { letters.move(Step.Sealed) }
                    if (Demo.enabled) Quiet("I already have an account") { letters.move(Step.Email) }
                }
                Step.Sealed -> {
                    Example(true)
                    Action(stringResource(R.string.open_both)) { letters.move(Step.Example) }
                }
                Step.Example -> {
                    Example(false)
                    if (Demo.enabled) Action(stringResource(R.string.get_started)) { letters.move(Step.Email) }
                    else Detail("This build includes the example only. No account is connected.")
                }
                Step.Email, Step.Name -> {
                    Kicker("Local demo")
                    Text("What can we call you?", style = MaterialTheme.typography.headlineLarge)
                    OutlinedTextField(name, { name = it }, Modifier.fillMaxWidth(), label = { Text("First name") },
                        singleLine = true, shape = MaterialTheme.shapes.small,
                        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words))
                    if (state.step == Step.Email) {
                        OutlinedTextField(email, { email = it }, Modifier.fillMaxWidth(), label = { Text("Email") },
                            singleLine = true, shape = MaterialTheme.shapes.small,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email))
                        Detail("Use a local address like fern@example.test. Sign in on another device or recover access with the same email.")
                        Action("Send code", enabled = email.isNotBlank(), busy = state.busy) {
                            focus.clearFocus()
                            model.run { requestCode(name, email) }
                        }
                        if (state.codeRequested) Quiet("I already have a code") { letters.move(Step.Code) }
                    } else {
                        Action("Save my name", enabled = name.isNotBlank(), busy = state.busy) {
                            model.run { perform(Operation.Profile, mapOf("name" to name, "zone" to defaultTimeZone())) }
                        }
                        Quiet("Sign out") { model.run { signOut() } }
                    }
                }
                Step.Code -> {
                    Kicker("Local demo")
                    Text("Check your inbox", style = MaterialTheme.typography.headlineLarge)
                    Text("Enter the six digits sent to " + state.email + ". Your code lasts ten minutes.")
                    OutlinedSecureTextField(
                        state = verification, modifier = Modifier.fillMaxWidth(), label = { Text("Email code") },
                        inputTransformation = InputTransformation {
                            if (length > 6 || asCharSequence().any { it !in '0'..'9' }) revertAllChanges()
                        },
                        textObfuscationMode = TextObfuscationMode.Hidden,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                        shape = MaterialTheme.shapes.small)
                    Detail("Find your code in the local demo inbox on the computer running the service.")
                    Action("Continue", enabled = verification.text.length == 6, busy = state.busy) {
                        focus.clearFocus()
                        model.run { verify(verification.text.toString()) }
                    }
                    Quiet("Send another code") {
                        verification.clearText()
                        model.run { requestCode(state.name, state.email) }
                    }
                }
                else -> Unit
            }
            if (previous != null) Quiet("Back") { letters.move(previous) }
        }
    }
}

@Composable
fun Pairing(model: LetterViewModel, state: LetterState) {
    var preferences by rememberSaveable { mutableStateOf(false) }
    var joining by rememberSaveable { mutableStateOf(false) }
    var preview by rememberSaveable { mutableStateOf(false) }
    var input by remember { mutableStateOf("") }
    val context = LocalContext.current
    LaunchedEffect(state.incomingCode) {
        state.incomingCode?.let {
            input = it
            joining = true
            preferences = false
            preview = false
            model.letters.consumeInvitation()
        }
    }
    BackHandler(joining || preview || preferences) {
        input = ""
        joining = false
        preview = false
        preferences = false
    }
    if (preferences) {
        LetterPage {
            Quiet("Back to pairing") { preferences = false }
            Text("Your account", style = MaterialTheme.typography.headlineLarge)
            ProfileControls(model, state)
            DisplayControls(model)
            HorizontalDivider()
            AccountTools(model, state)
        }
        return
    }
    LetterPage {
        if (preview) {
            Example(false)
            Quiet("Back to pairing") { preview = false }
            return@LetterPage
        }
        Mark()
        Kicker("A place for two")
        Text("Welcome, " + state.name + ".", style = MaterialTheme.typography.headlineLarge)
        val invite = state.invitation?.takeIf { it.valid() }
        when {
            joining -> {
                Text("Check that this code came from your partner. You’ll pair when you confirm below.")
                val normalized = InviteInput.manual(input)
                OutlinedTextField(input, { input = it.take(97) }, Modifier.fillMaxWidth(),
                    isError = input.isNotBlank() && normalized == null,
                    label = { Text("Invitation code") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters))
                if (input.isNotBlank() && normalized == null)
                    Detail("Use the ten letters and numbers in your invitation.")
                Action(stringResource(R.string.pair), enabled = normalized != null, busy = state.busy) {
                    normalized?.let { model.run { perform(Operation.Join, mapOf("code" to it)) } }
                }
                Quiet("Back") { input = ""; joining = false }
            }
            invite != null -> {
                PaperSurface {
                    Text("Waiting for your partner", style = MaterialTheme.typography.titleLarge)
                    SelectionContainer {
                        Text(invite.code, style = MaterialTheme.typography.headlineMedium,
                            fontFamily = FontFamily.Monospace,
                            modifier = Modifier.clearAndSetSemantics {
                                contentDescription = invite.code.toList().joinToString(" ")
                            })
                    }
                    Detail("Use once by " + localTime(Instant.parse(invite.expires)) + ".")
                    Action(stringResource(R.string.share_invite)) {
                        val share = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, "Join me on Twogether. My one-time invitation code is " + invite.code + ".")
                        }
                        context.startActivity(Intent.createChooser(share, "Share invitation"))
                    }
                }
                Quiet("Cancel invitation") { model.run { perform(Operation.CancelInvite) } }
            }
            state.snapshot?.invitationId != null -> {
                Detail("You have a code on another device. Replacing it here will make the old code stop working.")
                Action("Replace previous code", busy = state.busy) { model.run { perform(Operation.Invite) } }
                Quiet("Cancel invitation") { model.run { perform(Operation.CancelInvite) } }
            }
            else -> {
                Text("Invite the one person you’d like to trade notes with. Your code works once and expires after a day.")
                Action(stringResource(R.string.create_invite), busy = state.busy) { model.run { perform(Operation.Invite) } }
            }
        }
        if (!joining) {
            Quiet("Enter a partner’s code") { joining = true }
            Detail("Your shared day starts at midnight in the inviter’s time zone.")
            HorizontalDivider()
            Quiet("Explore an example") { preview = true }
            Quiet("Your account") { preferences = true }
        }
        Quiet("Sign out") { model.run { signOut() } }
    }
}

fun city(zone: String) = zone.substringAfterLast('/').replace('_', ' ')

fun localTime(instant: Instant): String = DateTimeFormatter
    .ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT).withZone(ZoneId.systemDefault()).format(instant)
