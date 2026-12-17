package com.isg32.monotap

import android.content.BroadcastReceiver
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.content.res.Configuration
import android.inputmethodservice.InputMethodService
import android.media.AudioManager
import android.os.Build
import android.text.InputType
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.widget.FrameLayout
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * The keyboard service. Android needs this native class; the keys are drawn by Flutter.
 * The engine starts with the service and lives until it is destroyed, so showing the
 * keyboard again only re-attaches the view.
 *
 * Never log or store anything that is typed.
 */
class MonotapImeService : InputMethodService() {
    private var engine: FlutterEngine? = null
    private var flutterView: FlutterView? = null
    private var root: FrameLayout? = null
    private var navColor = 0xFF0F1112.toInt()
    private var flutter: KeyboardFlutter? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private lateinit var stores: Stores

    private var inputType = 0
    private var privateField = false
    private var lastField: FieldInfo? = null
    private var heightDp = 276.0

    private var deletedWord: String? = null
    private var deletedAt = 0L
    private var lastSpaceAt = 0L
    private var lastCaps: Boolean? = null
    private var selStart = -1
    private var selEnd = -1

    private var clipListener: ClipboardManager.OnPrimaryClipChangedListener? = null
    private var prefsListener: SharedPreferences.OnSharedPreferenceChangeListener? = null
    private var screenReceiver: BroadcastReceiver? = null

    // ------------------------------------------------------------ lifecycle

    override fun onCreate() {
        super.onCreate()
        stores = Stores.get(this)

        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)

        val e = FlutterEngine(applicationContext)
        e.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(
                loader.findAppBundlePath(),
                "package:monotap/keyboard/keyboard_main.dart",
                "keyboardMain",
            )
        )
        KeyboardHost.setUp(e.dartExecutor.binaryMessenger, host)
        flutter = KeyboardFlutter(e.dartExecutor.binaryMessenger)
        engine = e

        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        clipListener = ClipboardManager.OnPrimaryClipChangedListener {
            stores.onClipChanged(runCatching { cm.primaryClip }.getOrNull(), privateField)
            pushChip()
            call { it.onClipboardChanged() }
        }.also { cm.addPrimaryClipChangedListener(it) }

        screenReceiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context?, i: Intent?) {
                // Private clipboard text is gone when the phone locks.
                stores.clearSensitive()
                pushChip()
                call { it.onClipboardChanged() }
            }
        }.also { registerReceiver(it, IntentFilter(Intent.ACTION_SCREEN_OFF)) }

        prefsListener = stores.onSettingsChanged {
            val s = stores.settings()
            call { f -> f.onSettingsChanged(s) }
        }
    }

    override fun onCreateInputView(): View {
        val e = engine!!
        // Detach the old view first: this runs again on rotation and theme changes.
        flutterView?.detachFromFlutterEngine()
        // Texture view: a SurfaceView inside the keyboard window can show a black frame.
        val view = FlutterView(this, FlutterTextureView(this))
        view.attachToFlutterEngine(e)
        flutterView = view
        // The keys sit above the system navigation bar: pad the bottom by its height and
        // paint that strip in the theme colour.
        val box = FrameLayout(this)
        box.setBackgroundColor(navColor)
        box.addView(view, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, heightPx()))
        box.setOnApplyWindowInsetsListener { v, insets ->
            val bottom = if (Build.VERSION.SDK_INT >= 30) {
                insets.getInsets(WindowInsets.Type.navigationBars()).bottom
            } else {
                @Suppress("DEPRECATION") insets.systemWindowInsetBottom
            }
            // Extra room so the system's keyboard-switch icon never touches the Enter key.
            v.setPadding(0, 0, 0, bottom + (EXTRA_BOTTOM_DP * resources.displayMetrics.density).toInt())
            insets
        }
        root = box
        return box
    }

    private companion object {
        const val EXTRA_BOTTOM_DP = 28
    }

    private fun heightPx(): Int = (heightDp * resources.displayMetrics.density).toInt()

    override fun onWindowShown() {
        super.onWindowShown()
        engine?.lifecycleChannel?.appIsResumed()
    }

    override fun onWindowHidden() {
        super.onWindowHidden()
        engine?.lifecycleChannel?.appIsPaused()
    }

    override fun onStartInputView(info: EditorInfo?, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        val i = info ?: return
        inputType = i.inputType
        val f = fieldInfo(i)
        privateField = f.privateField
        lastField = f
        lastCaps = null
        selStart = i.initialSelStart
        selEnd = i.initialSelEnd
        deletedWord = null
        stores.expire()
        call {
            it.onEnvironmentChanged(environment(this))
            it.onSettingsChanged(stores.settings())
            it.onStartInput(f)
        }
        pushChip()
    }

    override fun onFinishInputView(finishingInput: Boolean) {
        super.onFinishInputView(finishingInput)
        deletedWord = null
        call { it.onFinishInput() }
    }

    override fun onUpdateSelection(
        oldSelStart: Int, oldSelEnd: Int, newSelStart: Int, newSelEnd: Int,
        candidatesStart: Int, candidatesEnd: Int,
    ) {
        super.onUpdateSelection(oldSelStart, oldSelEnd, newSelStart, newSelEnd, candidatesStart, candidatesEnd)
        selStart = newSelStart
        selEnd = newSelEnd
        val on = capsWanted()
        if (on != lastCaps) {
            lastCaps = on
            call { it.onAutoCaps(on) }
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        call { it.onEnvironmentChanged(environment(this)) }
    }

    // The app stays visible above the keyboard, also in landscape.
    override fun onEvaluateFullscreenMode(): Boolean = false

    override fun onDestroy() {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        clipListener?.let { cm.removePrimaryClipChangedListener(it) }
        screenReceiver?.let { runCatching { unregisterReceiver(it) } }
        prefsListener?.let { stores.removeListener(it) }
        flutterView?.detachFromFlutterEngine()
        flutterView = null
        engine?.let {
            KeyboardHost.setUp(it.dartExecutor.binaryMessenger, null)
            it.destroy()
        }
        engine = null
        flutter = null
        scope.cancel()
        super.onDestroy()
    }

    // ------------------------------------------------------------ helpers

    private fun call(block: suspend (KeyboardFlutter) -> Unit) {
        val f = flutter ?: return
        scope.launch { runCatching { block(f) } }
    }

    private fun pushChip() {
        val chip = stores.chip(privateField)
        call { it.onChipChanged(chip) }
    }

    private fun fieldInfo(i: EditorInfo): FieldInfo {
        val cls = i.inputType and InputType.TYPE_MASK_CLASS
        val v = i.inputType and InputType.TYPE_MASK_VARIATION
        val kind = when (cls) {
            InputType.TYPE_CLASS_NUMBER ->
                if (v == InputType.TYPE_NUMBER_VARIATION_PASSWORD) FieldKind.PASSWORD else FieldKind.NUMBER
            InputType.TYPE_CLASS_PHONE -> FieldKind.PHONE
            InputType.TYPE_CLASS_DATETIME -> when (v) {
                InputType.TYPE_DATETIME_VARIATION_DATE -> FieldKind.DATE
                InputType.TYPE_DATETIME_VARIATION_TIME -> FieldKind.TIME
                else -> FieldKind.DATE_TIME
            }
            InputType.TYPE_CLASS_TEXT -> when (v) {
                InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
                InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS -> FieldKind.EMAIL
                InputType.TYPE_TEXT_VARIATION_URI -> FieldKind.URL
                InputType.TYPE_TEXT_VARIATION_PASSWORD,
                InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
                InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD -> FieldKind.PASSWORD
                else -> FieldKind.TEXT
            }
            else -> FieldKind.TEXT
        }
        val action = i.imeOptions and EditorInfo.IME_MASK_ACTION
        val enter = if (i.imeOptions and EditorInfo.IME_FLAG_NO_ENTER_ACTION != 0) {
            EnterAction.NEWLINE
        } else when (action) {
            EditorInfo.IME_ACTION_GO -> EnterAction.GO
            EditorInfo.IME_ACTION_SEARCH -> EnterAction.SEARCH
            EditorInfo.IME_ACTION_SEND -> EnterAction.SEND
            EditorInfo.IME_ACTION_NEXT -> EnterAction.NEXT
            EditorInfo.IME_ACTION_DONE -> EnterAction.DONE
            else -> EnterAction.NEWLINE
        }
        val priv = kind == FieldKind.PASSWORD ||
            (i.imeOptions and EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING != 0)
        return FieldInfo(
            kind = kind,
            enter = enter,
            autoCaps = kind == FieldKind.TEXT && capsWanted(),
            privateField = priv,
            multiLine = cls == InputType.TYPE_CLASS_TEXT && (i.inputType and InputType.TYPE_TEXT_FLAG_MULTI_LINE != 0),
        )
    }

    /** True when the app asked for capitals and the cursor sits at the start of one. */
    private fun capsWanted(): Boolean {
        val flags = inputType and (InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or
            InputType.TYPE_TEXT_FLAG_CAP_WORDS or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES)
        if (flags == 0) return false
        val ic = currentInputConnection ?: return false
        return runCatching { ic.getCursorCapsMode(inputType) != 0 }.getOrDefault(false)
    }

    private fun feedbackNow() {
        val s = stores.settings()
        if (s.vibrate) {
            flutterView?.performHapticFeedback(
                HapticFeedbackConstants.KEYBOARD_TAP,
                HapticFeedbackConstants.FLAG_IGNORE_GLOBAL_SETTING,
            )
        }
        if (s.sound) {
            (getSystemService(Context.AUDIO_SERVICE) as AudioManager)
                .playSoundEffect(AudioManager.FX_KEYPRESS_STANDARD, -1f)
        }
    }

    private fun sendKey(code: Int, ic: InputConnection) {
        ic.sendKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, code))
        ic.sendKeyEvent(KeyEvent(KeyEvent.ACTION_UP, code))
    }

    // ------------------------------------------------------------ the bridge

    private val host = object : KeyboardHost {
        override fun getFieldInfo(): FieldInfo = lastField ?: FieldInfo(
            FieldKind.TEXT, EnterAction.NEWLINE, autoCaps = false, privateField = false, multiLine = true,
        )

        override fun getSettings(): Settings = stores.settings()
        override fun getEnvironment(): Environment = environment(this@MonotapImeService)

        override fun commitText(text: String) {
            currentInputConnection?.commitText(text, 1)
            lastSpaceAt = 0
        }

        override fun typeSpace() {
            val ic = currentInputConnection ?: return
            val now = System.currentTimeMillis()
            val f = lastField
            val allowed = stores.settings().doubleSpacePeriod && f?.kind == FieldKind.TEXT
            if (allowed && now - lastSpaceAt < 1100) {
                val before = ic.getTextBeforeCursor(2, 0)?.toString()
                if (before != null && before.length == 2 && before[1] == ' ' &&
                    (before[0].isLetterOrDigit() || before[0] == ')' || before[0] == '"')
                ) {
                    ic.beginBatchEdit()
                    ic.deleteSurroundingText(1, 0)
                    ic.commitText(". ", 1)
                    ic.endBatchEdit()
                    lastSpaceAt = 0
                    return
                }
            }
            ic.commitText(" ", 1)
            lastSpaceAt = now
        }

        override fun deleteBackward() {
            val ic = currentInputConnection ?: return
            lastSpaceAt = 0
            val selected = ic.getSelectedText(0)
            if (!selected.isNullOrEmpty()) {
                ic.commitText("", 1)
                return
            }
            val before = ic.getTextBeforeCursor(32, 0)
            // No text before the cursor (or the app will not say): send the key itself, so
            // code boxes and recipient chips can step back.
            if (before.isNullOrEmpty()) {
                sendKey(KeyEvent.KEYCODE_DEL, ic)
                return
            }
            // Delete a whole character, so an emoji made of several parts goes in one press.
            val it = android.icu.text.BreakIterator.getCharacterInstance()
            val s = before.toString()
            it.setText(s)
            val start = it.preceding(s.length)
            ic.deleteSurroundingText(s.length - maxOf(start, 0), 0)
        }

        override fun deleteWord() {
            val ic = currentInputConnection ?: return
            lastSpaceAt = 0
            val before = ic.getTextBeforeCursor(80, 0)?.toString() ?: return
            val m = Regex("\\S+\\s*$").find(before) ?: return
            ic.deleteSurroundingText(m.value.length, 0)
            // Kept in memory for 4 seconds so a swipe right can bring it back. Not for passwords.
            if (lastField?.privateField != true) {
                deletedWord = m.value
                deletedAt = System.currentTimeMillis()
            }
        }

        override fun restoreWord(): Boolean {
            val w = deletedWord ?: return false
            if (System.currentTimeMillis() - deletedAt > 4000) {
                deletedWord = null
                return false
            }
            deletedWord = null
            currentInputConnection?.commitText(w, 1)
            return true
        }

        override fun moveCursor(delta: Long) {
            val ic = currentInputConnection ?: return
            val steps = kotlin.math.abs(delta).toInt().coerceAtMost(40)
            if (steps == 0) return
            val left = delta < 0
            val bi = android.icu.text.BreakIterator.getCharacterInstance()
            var pos = if (selStart < 0) -1 else if (left) minOf(selStart, selEnd) else maxOf(selStart, selEnd)
            if (pos < 0) {
                val x = ic.getExtractedText(android.view.inputmethod.ExtractedTextRequest(), 0)
                pos = x?.let { if (left) minOf(it.selectionStart, it.selectionEnd) else maxOf(it.selectionStart, it.selectionEnd) } ?: return
            }
            val moved: Int
            if (left) {
                val t = ic.getTextBeforeCursor(steps * 16, 0)?.toString() ?: return
                bi.setText(t)
                var at = t.length
                var n = 0
                while (n < steps && at > 0) {
                    val prev = bi.preceding(at)
                    if (prev == android.icu.text.BreakIterator.DONE) { at = 0; break }
                    at = prev
                    n++
                }
                moved = -(t.length - at)
            } else {
                val t = ic.getTextAfterCursor(steps * 16, 0)?.toString() ?: return
                bi.setText(t)
                var at = 0
                var n = 0
                while (n < steps && at < t.length) {
                    val next = bi.following(at)
                    if (next == android.icu.text.BreakIterator.DONE) { at = t.length; break }
                    at = next
                    n++
                }
                moved = at
            }
            if (moved == 0) return
            val np = pos + moved
            ic.setSelection(np, np)
            // The editor reports back later; keep our own count current for quick slides.
            selStart = np
            selEnd = np
        }

        override fun performEnter() {
            val ic = currentInputConnection ?: return
            lastSpaceAt = 0
            val f = lastField
            if (f == null || f.enter == EnterAction.NEWLINE) {
                sendKey(KeyEvent.KEYCODE_ENTER, ic)
                return
            }
            val a = when (f.enter) {
                EnterAction.GO -> EditorInfo.IME_ACTION_GO
                EnterAction.SEARCH -> EditorInfo.IME_ACTION_SEARCH
                EnterAction.SEND -> EditorInfo.IME_ACTION_SEND
                EnterAction.NEXT -> EditorInfo.IME_ACTION_NEXT
                else -> EditorInfo.IME_ACTION_DONE
            }
            ic.performEditorAction(a)
        }

        override fun hideKeyboard() {
            requestHideSelf(0)
        }

        override fun keyFeedback() = feedbackNow()

        override fun setHeightDp(dp: Double) {
            heightDp = dp
            val v = flutterView ?: return
            val lp = v.layoutParams ?: return
            lp.height = heightPx()
            v.layoutParams = lp
        }

        override fun setNavigationColor(argb: Long) {
            navColor = argb.toInt()
            root?.setBackgroundColor(navColor)
        }

        override fun openSettings() {
            val i = Intent(this@MonotapImeService, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            requestHideSelf(0)
            startActivity(i)
        }

        override fun pasteSystemClipboard() {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            val t = runCatching { cm.primaryClip?.getItemAt(0)?.coerceToText(this@MonotapImeService) }.getOrNull()
            if (!t.isNullOrEmpty()) currentInputConnection?.commitText(t, 1)
        }

        override fun getChip(): String? = stores.chip(privateField)

        override fun pasteChip() {
            val t = stores.chip(privateField) ?: return
            currentInputConnection?.commitText(t, 1)
            stores.markChipUsed()
            pushChip()
        }

        override fun getClipboard(): List<ClipItem> =
            if (lastField?.kind == FieldKind.PASSWORD) emptyList() else stores.list()

        override fun pasteClip(id: Long) {
            val t = stores.textOf(id) ?: return
            currentInputConnection?.commitText(t, 1)
        }

        override fun setPinned(id: Long, pinned: Boolean) = stores.setPinned(id, pinned)
        override fun deleteClip(id: Long) = stores.delete(id)
        override fun clearUnpinned() = stores.clearUnpinned()
        override fun undoClipboard() = stores.undo()

        override fun emojiSupported(emoji: List<String>): List<Boolean> = stores.emojiSupported(emoji)
        override fun getEmojiState(): EmojiState = stores.emojiState()
        override fun addRecentEmoji(emoji: String) {
            if (lastField?.privateField != true) stores.addRecentEmoji(emoji)
        }

        override fun setSkin(base: String, variant: String) = stores.setSkin(base, variant)
    }
}
