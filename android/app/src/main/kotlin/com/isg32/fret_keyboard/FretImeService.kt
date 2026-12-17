package com.isg32.fret_keyboard

import android.inputmethodservice.InputMethodService
import android.view.View
import android.view.ViewGroup
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * The keyboard service. Android needs this native class; the keys are drawn by Flutter.
 * The engine starts with the service and lives until it is destroyed, so showing the
 * keyboard again only re-attaches the view.
 *
 * Never log or store anything that is typed.
 */
class FretImeService : InputMethodService() {
    private var engine: FlutterEngine? = null
    private var flutterView: FlutterView? = null

    private val host = object : KeyboardHost {
        override fun insertText(text: String) {
            currentInputConnection?.commitText(text, 1)
        }
    }

    override fun onCreate() {
        super.onCreate()
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)

        val e = FlutterEngine(applicationContext)
        e.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "keyboardMain")
        )
        KeyboardHost.setUp(e.dartExecutor.binaryMessenger, host)
        engine = e
    }

    override fun onCreateInputView(): View {
        val e = engine!!
        // Texture view: a SurfaceView inside the keyboard window can show a black frame.
        val view = FlutterView(this, FlutterTextureView(this))
        val heightPx = (HEIGHT_DP * resources.displayMetrics.density).toInt()
        view.layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, heightPx)
        view.attachToFlutterEngine(e)
        e.lifecycleChannel.appIsResumed()
        flutterView = view
        return view
    }

    // The app stays visible above the keyboard, also in landscape.
    override fun onEvaluateFullscreenMode(): Boolean = false

    override fun onDestroy() {
        flutterView?.detachFromFlutterEngine()
        flutterView = null
        engine?.let {
            KeyboardHost.setUp(it.dartExecutor.binaryMessenger, null)
            it.destroy()
        }
        engine = null
        super.onDestroy()
    }

    private companion object {
        const val HEIGHT_DP = 44 + 4 + 54 // strip + fret + one row, placeholder for step 1
    }
}
