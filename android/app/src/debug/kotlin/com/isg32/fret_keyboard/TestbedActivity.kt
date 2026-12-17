package com.isg32.fret_keyboard

import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Bundle
import android.os.PersistableBundle
import android.text.InputType
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView

/**
 * Debug builds only. One text box per run, so adb tests can type into a known field
 * type and read back exactly what arrived. Never part of a release build.
 *
 *   am start -n com.isg32.fret_keyboard/.TestbedActivity --es type email
 *   --es clip "text"  [--ez sensitive true]   puts text on the clipboard
 */
class TestbedActivity : Activity() {
    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        val kind = intent.getStringExtra("type") ?: "text"
        val result = TextView(this).apply { text = "result:none"; textSize = 14f }
        val et = EditText(this).apply { textSize = 20f }
        val cap = InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
        when (kind) {
            "text" -> et.inputType = InputType.TYPE_CLASS_TEXT or cap or InputType.TYPE_TEXT_FLAG_MULTI_LINE
            "plain" -> et.inputType = InputType.TYPE_CLASS_TEXT
            "search" -> { et.inputType = InputType.TYPE_CLASS_TEXT or cap; et.imeOptions = EditorInfo.IME_ACTION_SEARCH }
            "email" -> { et.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS; et.imeOptions = EditorInfo.IME_ACTION_NEXT }
            "url" -> { et.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI; et.imeOptions = EditorInfo.IME_ACTION_GO }
            "password" -> { et.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD; et.imeOptions = EditorInfo.IME_ACTION_DONE }
            "number" -> { et.inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL or InputType.TYPE_NUMBER_FLAG_SIGNED; et.imeOptions = EditorInfo.IME_ACTION_DONE }
            "phone" -> { et.inputType = InputType.TYPE_CLASS_PHONE; et.imeOptions = EditorInfo.IME_ACTION_DONE }
            "date" -> { et.inputType = InputType.TYPE_CLASS_DATETIME or InputType.TYPE_DATETIME_VARIATION_DATE; et.imeOptions = EditorInfo.IME_ACTION_DONE }
            "time" -> { et.inputType = InputType.TYPE_CLASS_DATETIME or InputType.TYPE_DATETIME_VARIATION_TIME; et.imeOptions = EditorInfo.IME_ACTION_DONE }
        }
        et.setOnEditorActionListener { _, id, _ -> result.text = "result:action=$id"; true }
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(24, 120, 24, 24)
            addView(result)
            addView(et)
        }
        setContentView(col)
        intent.getStringExtra("clip")?.let { c ->
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            val clip = ClipData.newPlainText("t", c)
            if (intent.getBooleanExtra("sensitive", false)) {
                clip.description.extras = PersistableBundle().apply {
                    putBoolean("android.content.extra.IS_SENSITIVE", true)
                }
            }
            et.post { cm.setPrimaryClip(clip) }
        }
        et.postDelayed({
            et.requestFocus()
            (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager)
                .showSoftInput(et, InputMethodManager.SHOW_IMPLICIT)
        }, 300)
    }
}
