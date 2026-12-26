package app.twogether.android

import android.app.Application
import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.*
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewModelScope
import app.twogether.core.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch

class LetterViewModel @JvmOverloads constructor(
    application: Application,
    api: Letters = LocalService(Demo.enabled),
    vault: Vault = SecureVault(application),
) : AndroidViewModel(application) {
    private val appearance = application.getSharedPreferences("display", 0)
    val largeReading = MutableStateFlow(appearance.getBoolean("largeReading", false))
    val deviceColors = MutableStateFlow(appearance.getBoolean("deviceColors", false))
    val theme = MutableStateFlow(appearance.getString("theme", null) ?: "System")
    val letters = LetterController(api, vault, viewModelScope,
        if (Demo.enabled) AlarmDevice(application) else null)
    val reminderTap = MutableStateFlow<String?>(null)
    init { viewModelScope.launch { letters.start() } }

    fun chooseSize(value: Boolean) {
        largeReading.value = value
        appearance.edit().putBoolean("largeReading", value).apply()
    }

    fun chooseDeviceColors(value: Boolean) {
        deviceColors.value = value
        appearance.edit().putBoolean("deviceColors", value).apply()
    }

    fun chooseTheme(value: String) {
        theme.value = value
        appearance.edit().putString("theme", value).apply()
    }

    fun run(block: suspend LetterController.() -> Unit) {
        viewModelScope.launch { letters.block() }
    }
}

class MainActivity : ComponentActivity() {
    private val model by viewModels<LetterViewModel>()
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (savedInstanceState == null) route(intent)
        // Secure the task switcher as well as the active surface.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) { model.letters.poll() }
        }
        setContent {
            val theme by model.theme.collectAsStateWithLifecycle()
            val state by model.letters.state.collectAsStateWithLifecycle()
            val tap by model.reminderTap.collectAsStateWithLifecycle()
            LaunchedEffect(tap, state.starting, state.busy) {
                val ticket = tap ?: return@LaunchedEffect
                if (!state.starting && !state.busy) {
                    model.reminderTap.value = null
                    model.run { followReminder(ticket) }
                }
            }
            val large by model.largeReading.collectAsStateWithLifecycle()
            val colors by model.deviceColors.collectAsStateWithLifecycle()
            LetterTheme(theme, large, colors) { LetterApp(model, state) }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        route(intent)
    }

    private fun route(delivery: Intent?) {
        if (!Demo.enabled || delivery == null) return
        when (delivery.action) {
            Intent.ACTION_VIEW -> delivery.dataString?.let(model.letters::receiveInvitation)
            OPEN_QUESTION -> delivery.getStringExtra("ticket")?.takeIf { it.length == 36 }?.let {
                model.reminderTap.value = it
            }
            else -> return
        }
        setIntent(Intent(this, MainActivity::class.java).setAction(Intent.ACTION_MAIN))
    }

    override fun onStop() {
        super.onStop()
        model.run { persist() }
    }
}
