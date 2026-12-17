package com.isg32.fret_keyboard

import android.content.ClipData
import android.content.ClipDescription
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Paint
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Everything saved on the phone lives here: settings, recent emoji and clipboard history.
 * Nothing that is typed is ever stored. Clipboard history sits in noBackupFilesDir, so it
 * stays out of cloud backup.
 */
class Stores private constructor(private val ctx: Context) {
    private val prefs: SharedPreferences =
        ctx.getSharedPreferences("fret_settings", Context.MODE_PRIVATE)

    companion object {
        @Volatile
        private var instance: Stores? = null

        fun get(context: Context): Stores =
            instance ?: synchronized(this) {
                instance ?: Stores(context.applicationContext).also { instance = it }
            }

        const val CHIP_WINDOW_MS = 3 * 60 * 1000L
        const val UNDO_WINDOW_MS = 5000L
        const val MAX_UNPINNED = 20
        const val MAX_PINNED = 20
        private const val SENSITIVE_EXTRA = "android.content.extra.IS_SENSITIVE"
    }

    // ------------------------------------------------------------ settings

    fun settings(): Settings = Settings(
        autoCaps = prefs.getBoolean("autoCaps", true),
        numberRow = prefs.getBoolean("numberRow", false),
        numberRowPasswords = prefs.getBoolean("numberRowPasswords", true),
        cornerMarks = prefs.getBoolean("cornerMarks", false),
        doubleSpacePeriod = prefs.getBoolean("doubleSpacePeriod", true),
        swipeDeleteWord = prefs.getBoolean("swipeDeleteWord", true),
        swipeDownSymbols = prefs.getBoolean("swipeDownSymbols", true),
        twoFingerHide = prefs.getBoolean("twoFingerHide", true),
        spaceSlide = prefs.getBoolean("spaceSlide", true),
        vibrate = prefs.getBoolean("vibrate", true),
        sound = prefs.getBoolean("sound", false),
        preview = prefs.getBoolean("preview", true),
        longPressMs = prefs.getInt("longPressMs", 300).toLong(),
        pasteChip = prefs.getBoolean("pasteChip", true),
        keepHistory = prefs.getBoolean("keepHistory", true),
        clearAutomatically = prefs.getBoolean("clearAutomatically", false),
        clearAfterMinutes = prefs.getInt("clearAfterMinutes", 60).toLong(),
        theme = ThemeChoice.ofRaw(prefs.getInt("theme", ThemeChoice.AUTOMATIC.raw)) ?: ThemeChoice.AUTOMATIC,
        heightPercent = prefs.getInt("heightPercent", 100).toLong(),
    )

    fun saveSettings(s: Settings) {
        prefs.edit()
            .putBoolean("autoCaps", s.autoCaps)
            .putBoolean("numberRow", s.numberRow)
            .putBoolean("numberRowPasswords", s.numberRowPasswords)
            .putBoolean("cornerMarks", s.cornerMarks)
            .putBoolean("doubleSpacePeriod", s.doubleSpacePeriod)
            .putBoolean("swipeDeleteWord", s.swipeDeleteWord)
            .putBoolean("swipeDownSymbols", s.swipeDownSymbols)
            .putBoolean("twoFingerHide", s.twoFingerHide)
            .putBoolean("spaceSlide", s.spaceSlide)
            .putBoolean("vibrate", s.vibrate)
            .putBoolean("sound", s.sound)
            .putBoolean("preview", s.preview)
            .putInt("longPressMs", s.longPressMs.toInt().coerceIn(100, 700))
            .putBoolean("pasteChip", s.pasteChip)
            .putBoolean("keepHistory", s.keepHistory)
            .putBoolean("clearAutomatically", s.clearAutomatically)
            .putInt("clearAfterMinutes", s.clearAfterMinutes.toInt().coerceAtLeast(1))
            .putInt("theme", s.theme.raw)
            .putInt("heightPercent", s.heightPercent.toInt().coerceIn(70, 130))
            .apply()
    }

    fun onSettingsChanged(listener: () -> Unit): SharedPreferences.OnSharedPreferenceChangeListener {
        val l = SharedPreferences.OnSharedPreferenceChangeListener { _, _ -> listener() }
        prefs.registerOnSharedPreferenceChangeListener(l)
        return l
    }

    fun removeListener(l: SharedPreferences.OnSharedPreferenceChangeListener) {
        prefs.unregisterOnSharedPreferenceChangeListener(l)
    }

    // ------------------------------------------------------------ emoji

    fun emojiState(): EmojiState {
        val recent = mutableListOf<String>()
        runCatching {
            val a = JSONArray(prefs.getString("emojiRecent", "[]"))
            for (i in 0 until a.length()) recent.add(a.getString(i))
        }
        val skins = mutableMapOf<String, String>()
        runCatching {
            val o = JSONObject(prefs.getString("emojiSkins", "{}"))
            for (k in o.keys()) skins[k] = o.getString(k)
        }
        return EmojiState(recent, skins)
    }

    fun addRecentEmoji(e: String) {
        val s = emojiState()
        val list = (listOf(e) + s.recent.filter { it != e }).take(48)
        prefs.edit().putString("emojiRecent", JSONArray(list).toString()).apply()
    }

    fun setSkin(base: String, variant: String) {
        val s = emojiState().skins.toMutableMap()
        s[base] = variant
        prefs.edit().putString("emojiSkins", JSONObject(s as Map<*, *>).toString()).apply()
    }

    private val paint = Paint()
    private val glyphCache = HashMap<String, Boolean>()

    /** Emoji this Android version cannot draw are left out, so there are no empty boxes. */
    @Synchronized
    fun emojiSupported(list: List<String>): List<Boolean> = list.map {
        glyphCache.getOrPut(it) { paint.hasGlyph(it) }
    }

    // ------------------------------------------------------------ clipboard

    private class Entry(val id: Long, val text: String, var pinned: Boolean, var timeMs: Long)

    private val file = File(ctx.noBackupFilesDir, "clipboard.json")
    private var entries: MutableList<Entry> = load()
    private var nextId = (entries.maxOfOrNull { it.id } ?: 0L) + 1

    // In memory only: never written to disk.
    private var sensitiveText: String? = null
    private var sensitiveAt = 0L
    private var lastText: String? = null
    private var lastAt = 0L
    private var lastUsed = false
    private var undoSnapshot: List<Entry>? = null
    private var undoAt = 0L

    private fun load(): MutableList<Entry> {
        val out = mutableListOf<Entry>()
        runCatching {
            if (file.exists()) {
                val a = JSONArray(file.readText())
                for (i in 0 until a.length()) {
                    val o = a.getJSONObject(i)
                    out.add(Entry(o.getLong("id"), o.getString("t"), o.getBoolean("p"), o.getLong("at")))
                }
            }
        }
        return out
    }

    private fun save() {
        runCatching {
            val a = JSONArray()
            for (e in entries) {
                a.put(JSONObject().put("id", e.id).put("t", e.text).put("p", e.pinned).put("at", e.timeMs))
            }
            file.writeText(a.toString())
        }
    }

    /**
     * Called when the phone clipboard changes. [privateField] is true while a password or
     * private-browsing field is focused: nothing is saved then.
     */
    @Synchronized
    fun onClipChanged(clip: ClipData?, privateField: Boolean) {
        sensitiveText = null
        lastText = null
        lastUsed = false
        if (clip == null || clip.itemCount == 0) return
        val desc = clip.description
        if (!desc.hasMimeType(ClipDescription.MIMETYPE_TEXT_PLAIN) &&
            !desc.hasMimeType(ClipDescription.MIMETYPE_TEXT_HTML)
        ) return
        val text = runCatching { clip.getItemAt(0).coerceToText(ctx)?.toString() }.getOrNull()
        if (text.isNullOrEmpty()) return
        val sensitive = runCatching { desc.extras?.getBoolean(SENSITIVE_EXTRA, false) == true }.getOrDefault(false)
        if (sensitive || privateField) {
            // Pasteable, shown as dots, never written to history.
            sensitiveText = text
            sensitiveAt = System.currentTimeMillis()
            return
        }
        lastText = text
        lastAt = System.currentTimeMillis()
        if (!settings().keepHistory) return
        val old = entries.firstOrNull { it.text == text }
        if (old != null) {
            old.timeMs = lastAt
        } else {
            entries.add(Entry(nextId++, text, false, lastAt))
        }
        trim()
        save()
    }

    private fun trim() {
        entries.sortByDescending { it.timeMs }
        var unpinned = 0
        var pinned = 0
        entries = entries.filter {
            if (it.pinned) ++pinned <= MAX_PINNED else ++unpinned <= MAX_UNPINNED
        }.toMutableList()
    }

    @Synchronized
    fun expire() {
        val s = settings()
        if (!s.clearAutomatically) return
        val cutoff = System.currentTimeMillis() - s.clearAfterMinutes * 60_000L
        val before = entries.size
        entries.removeAll { !it.pinned && it.timeMs < cutoff }
        if (entries.size != before) save()
    }

    @Synchronized
    fun clearSensitive() {
        sensitiveText = null
    }

    /** The text for the paste chip, or null. A 4 to 8 digit code wins over the rest. */
    @Synchronized
    fun chip(privateField: Boolean): String? {
        if (privateField || !settings().pasteChip || lastUsed) return null
        val t = lastText ?: return null
        if (System.currentTimeMillis() - lastAt > CHIP_WINDOW_MS) return null
        if (t.length <= 300) {
            Regex("(?<!\\d)\\d{4,8}(?!\\d)").find(t)?.let { return it.value }
        }
        return t.trim().ifEmpty { null }
    }

    @Synchronized
    fun chipText(): String? = chip(false)

    @Synchronized
    fun markChipUsed() {
        lastUsed = true
    }

    @Synchronized
    fun list(): List<ClipItem> {
        expire()
        val out = mutableListOf<ClipItem>()
        sensitiveText?.let { out.add(ClipItem(-1, "", false, true, sensitiveAt)) }
        for (e in entries) out.add(ClipItem(e.id, e.text, e.pinned, false, e.timeMs))
        return out
    }

    @Synchronized
    fun textOf(id: Long): String? =
        if (id == -1L) sensitiveText else entries.firstOrNull { it.id == id }?.text

    @Synchronized
    fun setPinned(id: Long, pinned: Boolean) {
        entries.firstOrNull { it.id == id }?.pinned = pinned
        save()
    }

    @Synchronized
    fun delete(id: Long) {
        if (id == -1L) {
            sensitiveText = null
            return
        }
        snapshot()
        entries.removeAll { it.id == id }
        save()
    }

    @Synchronized
    fun clearUnpinned() {
        snapshot()
        entries.removeAll { !it.pinned }
        sensitiveText = null
        save()
    }

    @Synchronized
    fun clearEverything() {
        entries.clear()
        sensitiveText = null
        lastText = null
        undoSnapshot = null
        save()
    }

    private fun snapshot() {
        undoSnapshot = entries.map { Entry(it.id, it.text, it.pinned, it.timeMs) }
        undoAt = System.currentTimeMillis()
    }

    @Synchronized
    fun undo() {
        val s = undoSnapshot ?: return
        if (System.currentTimeMillis() - undoAt > UNDO_WINDOW_MS) return
        entries = s.toMutableList()
        undoSnapshot = null
        save()
    }
}

/** Android 12+ system tones for the Wallpaper theme. Empty on older versions. */
fun wallpaperColors(ctx: Context): List<Long> {
    if (Build.VERSION.SDK_INT < 31) return emptyList()
    val ids = intArrayOf(
        android.R.color.system_neutral1_900,
        android.R.color.system_neutral1_1000,
        android.R.color.system_neutral2_700,
        android.R.color.system_neutral1_800,
        android.R.color.system_neutral1_50,
        android.R.color.system_neutral2_200,
        android.R.color.system_accent1_200,
        android.R.color.system_accent1_800,
        android.R.color.system_neutral2_800,
    )
    return ids.map { (ctx.getColor(it).toLong() and 0xFFFFFFFFL) }
}

fun environment(ctx: Context): Environment {
    val cfg = ctx.resources.configuration
    val night = (cfg.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
        android.content.res.Configuration.UI_MODE_NIGHT_YES
    val land = cfg.orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE
    return Environment(night, land, Build.VERSION.SDK_INT.toLong(), wallpaperColors(ctx))
}
