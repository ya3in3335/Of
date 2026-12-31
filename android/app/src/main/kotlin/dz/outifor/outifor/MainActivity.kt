package dz.outifor.outifor

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Receives a place shared from Google Maps.
 *
 * Maps has no "give the result back" API, but every place has a Share button,
 * and the text it sends carries a link that pins the exact spot. The app reads
 * that link instead of asking anyone to copy and paste coordinates — and it
 * needs no Google API key, so the directory keeps working with no billing
 * account attached to it.
 *
 * Two channels, because a share arrives in two different ways: on a cold start
 * the text is already on the launch intent, and while the app is alive it comes
 * through onNewIntent.
 */
class MainActivity : FlutterActivity() {
    private val methodChannel = "dz.outifor/share"
    private val eventChannel = "dz.outifor/share-events"

    /** The launch intent's text, handed over once and then cleared. */
    private var initialText: String? = null
    private var sink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        initialText = textFrom(intent)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Consumed once: a rotation or a resume must not re-apply
                    // a place the user already saved.
                    "takeInitialShare" -> {
                        result.success(initialText)
                        initialText = null
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    sink = events
                }

                override fun onCancel(arguments: Any?) {
                    sink = null
                }
            })
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val text = textFrom(intent) ?: return
        val events = sink
        if (events != null) events.success(text) else initialText = text
    }

    private fun textFrom(intent: Intent?): String? {
        if (intent == null || intent.action != Intent.ACTION_SEND) return null
        if (intent.type != "text/plain") return null
        return intent.getStringExtra(Intent.EXTRA_TEXT)?.takeIf { it.isNotBlank() }
    }
}
