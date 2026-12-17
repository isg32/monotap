package com.isg32.monotap

import android.content.Context
import android.content.Intent
import android.provider.Settings as AndroidSettings
import android.view.inputmethod.InputMethodManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/** The settings and setup app. The keyboard itself is [MonotapImeService]. */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val stores = Stores.get(this)
        // Over-the-air updates, only when asked for in About (lib/app/updater.dart).
        Updater.register(this, flutterEngine.dartExecutor.binaryMessenger)
        AppHost.setUp(flutterEngine.dartExecutor.binaryMessenger, object : AppHost {
            override fun getSettings(): Settings = stores.settings()
            override fun saveSettings(settings: Settings) = stores.saveSettings(settings)
            override fun getEnvironment(): Environment = environment(this@MainActivity)

            override fun getSetupStatus(): SetupStatus {
                val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
                val enabled = imm.enabledInputMethodList.any { it.packageName == packageName }
                val current = AndroidSettings.Secure.getString(
                    contentResolver, AndroidSettings.Secure.DEFAULT_INPUT_METHOD,
                )
                return SetupStatus(enabled, current?.startsWith("$packageName/") == true)
            }

            override fun openImeSettings() {
                startActivity(Intent(AndroidSettings.ACTION_INPUT_METHOD_SETTINGS))
            }

            override fun showImePicker() {
                (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).showInputMethodPicker()
            }

            override fun clearClipboardHistory() = stores.clearEverything()
        })
    }
}
