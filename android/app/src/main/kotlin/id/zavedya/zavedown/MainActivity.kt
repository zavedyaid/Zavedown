package id.zavedya.zavedown

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Hosts the native channels: slide -> video encoding (MediaCodec), video+audio
 * remuxing (MediaMuxer) and APK delta patching (bsdiff). All of them take
 * seconds to a minute, so they never run on the UI thread; every result is
 * posted back to the main looper once the file is written.
 */
class MainActivity : FlutterActivity() {

    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pendingPick: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "renderSlides") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val paths = call.argument<List<String>>("paths")
                val output = call.argument<String>("output")
                val seconds = call.argument<Int>("secondsPerSlide") ?: 2
                if (paths.isNullOrEmpty() || output.isNullOrEmpty()) {
                    result.error("bad-args", "paths/output kosong", null)
                    return@setMethodCallHandler
                }
                worker.execute {
                    try {
                        SlideshowEncoder.render(paths, output, seconds)
                        main.post { result.success(output) }
                    } catch (t: Throwable) {
                        main.post {
                            result.error("encode-failed", t.message ?: t.toString(), null)
                        }
                    }
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MUX_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "remux") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val video = call.argument<String>("video")
                val audio = call.argument<String>("audio")
                val output = call.argument<String>("output")
                if (video.isNullOrEmpty() || audio.isNullOrEmpty() || output.isNullOrEmpty()) {
                    result.error("bad-args", "video/audio/output kosong", null)
                    return@setMethodCallHandler
                }
                worker.execute {
                    try {
                        MediaMux.remux(video, audio, output)
                        main.post { result.success(output) }
                    } catch (t: Throwable) {
                        main.post {
                            result.error("mux-failed", t.message ?: t.toString(), null)
                        }
                    }
                }
            }

        // Delta updates: the Dart side rebuilds the APK (bspatch in pure Dart);
        // it only needs the path of the APK this build was installed from.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "baseApk") {
                    result.success(ApkPatch.installedApk(applicationContext))
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PICK_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "pickVideo") {
                    pickVideo(result)
                } else {
                    result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        worker.shutdownNow()
        pendingPick?.let { it.error("destroyed", "Activity ditutup", null) }
        pendingPick = null
        super.onDestroy()
    }

    /**
     * Opens the system picker (no permission needed) and copies the chosen
     * video into the cache dir so Dart can stream it as a real file.
     */
    private fun pickVideo(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("busy", "Masih memilih video", null)
            return
        }
        pendingPick = result
        val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
            type = "video/*"
            addCategory(Intent.CATEGORY_OPENABLE)
        }
        startActivityForResult(Intent.createChooser(intent, "Pilih video"), REQ_PICK)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK) return
        val result = pendingPick ?: return
        pendingPick = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            val name = displayName(uri) ?: "video.mp4"
            val target = File(cacheDir, "picked-${System.currentTimeMillis()}-$name")
            val input = contentResolver.openInputStream(uri)
                ?: throw IllegalStateException("Tidak bisa membaca file")
            input.use { source -> target.outputStream().use { source.copyTo(it) } }
            result.success(
                mapOf(
                    "path" to target.absolutePath,
                    "name" to name,
                    "size" to target.length(),
                ),
            )
        } catch (t: Throwable) {
            result.error("pick-failed", t.message ?: t.toString(), null)
        }
    }

    private fun displayName(uri: Uri): String? {
        return try {
            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0 && cursor.moveToFirst()) cursor.getString(index) else null
            }
        } catch (_: Throwable) {
            null
        }
    }

    companion object {
        private const val CHANNEL = "id.zavedya.zavedown/slideshow"
        private const val MUX_CHANNEL = "id.zavedya.zavedown/mux"
        private const val PICK_CHANNEL = "id.zavedya.zavedown/picker"
        private const val UPDATE_CHANNEL = "id.zavedya.zavedown/update"
        private const val REQ_PICK = 4711
    }
}

