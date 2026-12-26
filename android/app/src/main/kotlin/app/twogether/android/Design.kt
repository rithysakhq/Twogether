package app.twogether.android

import android.app.Activity
import androidx.compose.foundation.Image
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat

object Spacing {
    val gutter = 24.dp
    val inset = 20.dp
    val gap = 16.dp
    val small = 12.dp
    val micro = 8.dp
}

private val LightInk = lightColorScheme(
    background = Color(0xFFFFF8F3), surface = Color(0xFFFFF8F3), surfaceContainerLowest = Color.White,
    surfaceContainer = Color(0xFFFFF0EE), surfaceContainerLow = Color(0xFFFFF4EF),
    surfaceContainerHigh = Color(0xFFF9E6E7), surfaceContainerHighest = Color(0xFFF1DDE0),
    onBackground = Color(0xFF281B25), onSurface = Color(0xFF281B25), onSurfaceVariant = Color(0xFF725C68),
    primary = Color(0xFFAD2851), onPrimary = Color.White,
    primaryContainer = Color(0xFFF9DFE5), onPrimaryContainer = Color(0xFF731636),
    secondary = Color(0xFF246B62), onSecondary = Color.White,
    secondaryContainer = Color(0xFFF9DFE5), onSecondaryContainer = Color(0xFF731636),
    outline = Color(0xFF8B737B), outlineVariant = Color(0xFFE9D8D6), error = Color(0xFFA42830),
)
private val DarkInk = darkColorScheme(
    background = Color(0xFF191419), surface = Color(0xFF191419), surfaceContainerLowest = Color(0xFF271F27),
    surfaceContainer = Color(0xFF271F27), surfaceContainerLow = Color(0xFF211A21),
    surfaceContainerHigh = Color(0xFF342935), surfaceContainerHighest = Color(0xFF42323F),
    onBackground = Color(0xFFFFF5F1), onSurface = Color(0xFFFFF5F1), onSurfaceVariant = Color(0xFFD0B6C3),
    primary = Color(0xFFFF9BB3), onPrimary = Color(0xFF281B25),
    primaryContainer = Color(0xFF502635), onPrimaryContainer = Color(0xFFFFDDE5),
    secondary = Color(0xFF84D6C4), onSecondary = Color(0xFF122F29),
    secondaryContainer = Color(0xFF502635), onSecondaryContainer = Color(0xFFFFDDE5),
    outline = Color(0xFFB197A8), outlineVariant = Color(0xFF4B3944), error = Color(0xFFFFA9AB),
)
private val LetterType = Typography(
    headlineLarge = TextStyle(fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold, fontSize = 34.sp, lineHeight = 41.sp),
    headlineMedium = TextStyle(fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold, fontSize = 26.sp, lineHeight = 33.sp),
    titleLarge = TextStyle(fontSize = 20.sp, lineHeight = 26.sp, fontWeight = FontWeight.SemiBold),
    bodyLarge = TextStyle(fontSize = 17.sp, lineHeight = 25.sp),
    bodyMedium = TextStyle(fontSize = 14.sp, lineHeight = 20.sp),
    labelLarge = TextStyle(fontSize = 16.sp, lineHeight = 22.sp, fontWeight = FontWeight.SemiBold),
)
private val LetterShapes = Shapes(
    small = RoundedCornerShape(12.dp), medium = RoundedCornerShape(20.dp),
    large = RoundedCornerShape(24.dp), extraLarge = RoundedCornerShape(32.dp),
)

@Composable
fun LetterTheme(theme: String, content: @Composable () -> Unit) {
    val dark = when (theme) { "Light" -> false; "Dark" -> true; else -> isSystemInDarkTheme() }
    val view = LocalView.current
    SideEffect {
        val activity = view.context as? Activity ?: return@SideEffect
        WindowCompat.getInsetsController(activity.window, view).apply {
            isAppearanceLightStatusBars = !dark
            isAppearanceLightNavigationBars = !dark
        }
    }
    MaterialExpressiveTheme(
        colorScheme = if (dark) DarkInk else LightInk,
        typography = LetterType, shapes = LetterShapes, motionScheme = MotionScheme.expressive(),
        content = content
    )
}

@Composable
fun Mark(size: Int = 80) {
    Image(painterResource(R.drawable.notes), null, Modifier.size(size.dp))
}

@Composable
fun Kicker(text: String) {
    Text(text.uppercase(), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
        letterSpacing = 1.4.sp, color = MaterialTheme.colorScheme.primary)
}

@Composable
fun Action(title: String, enabled: Boolean = true, busy: Boolean = false, onClick: () -> Unit) {
    Button(onClick, enabled = enabled && !busy, modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp),
        shapes = ButtonDefaults.shapes(),
        colors = ButtonDefaults.buttonColors(
            disabledContentColor = MaterialTheme.colorScheme.onSurfaceVariant,
            disabledContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
        ),
        contentPadding = PaddingValues(horizontal = 24.dp, vertical = 14.dp)) {
        if (busy) {
            CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            Spacer(Modifier.width(12.dp))
        }
        Text(title, style = MaterialTheme.typography.labelLarge)
    }
}

@Composable
fun Quiet(title: String, onClick: () -> Unit) {
    TextButton(onClick, Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(title) }
}

@Composable
fun Detail(text: String) {
    Text(text, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
}

@Composable
fun PaperSurface(content: @Composable ColumnScope.() -> Unit) {
    Surface(Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.medium,
        color = MaterialTheme.colorScheme.surfaceContainerLowest,
        contentColor = MaterialTheme.colorScheme.onSurface) {
        Column(Modifier.padding(Spacing.inset), verticalArrangement = Arrangement.spacedBy(Spacing.small),
            content = content)
    }
}

@Composable
fun Note(author: String, text: String, partner: Boolean = false, reaction: String? = null,
         playback: @Composable () -> Unit = {}) {
    PaperSurface {
        Text(author, style = MaterialTheme.typography.titleMedium,
            color = if (partner) MaterialTheme.colorScheme.secondary else MaterialTheme.colorScheme.primary)
        if (text.isNotEmpty()) Text(text)
        playback()
        reaction?.let { Detail(when (it) { "heart" -> "Loved"; "smile" -> "Made me smile"; else -> "Let’s talk" }) }
    }
}
