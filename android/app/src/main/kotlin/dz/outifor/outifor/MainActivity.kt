package dz.outifor.outifor

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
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
                    // Hands the downloaded APK to the system installer. The
                    // file never leaves the app's own folder, and the user
                    // never sees where it came from.
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("no_path", "No file to install", null)
                        } else {
                            result.success(install(java.io.File(path)))
                        }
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

    /**
     * Opens the system installer for [apk].
     *
     * Returns false when Android has not been told this app may install
     * packages; the settings page for that permission is opened instead, so
     * the person can allow it and tap the button again.
     */
    private fun install(apk: java.io.File): Boolean {
        if (!apk.exists()) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            return false
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", apk)
        startActivity(
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            },
        )
        return true
    }

    private fun textFrom(intent: Intent?): String? {
        if (intent == null || intent.action != Intent.ACTION_SEND) return null
        if (intent.type != "text/plain") return null
        return intent.getStringExtra(Intent.EXTRA_TEXT)?.takeIf { it.isNotBlank() }
    }
}
