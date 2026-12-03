package id.zavedya.zavedown

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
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
    private var pendingFallback: String? = null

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
                } else if (call.method == "pickImage") {
                    pickImage(result)
                } else {
                    result.notImplemented()
                }
            }

        // Folder simpan publik: /storage/emulated/0/Download/ZaveDown.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORAGE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "downloadsDir" -> downloadsDir(call.argument<Boolean>("prompt") ?: false, result)
                    "storageStatus" -> result.success(storageStatus())
                    "requestPermissions" -> {
                        requestStoragePermission()
                        result.success(storageStatus())
                    }
                    "openAllFilesSettings" -> {
                        openAllFilesSettings()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Izin simpan: Android 11+ pakai "akses semua file" (MANAGE_EXTERNAL_STORAGE),
     * Android 6–10 pakai WRITE_EXTERNAL_STORAGE. Dipanggil saat app baru dibuka
     * (bukan pas mau simpan) supaya user tidak kaget di tengah unduhan.
     */
    private fun storageStatus(): Map<String, Any> {
        val granted = when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.R -> Environment.isExternalStorageManager()
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M ->
                checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
                    PackageManager.PERMISSION_GRANTED
            else -> true
        }
        return mapOf(
            "granted" to granted,
            // Android 11+ tidak punya dialog runtime: satu-satunya jalan lewat Settings.
            "viaSettings" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R),
            "sdk" to Build.VERSION.SDK_INT,
        )
    }

    private fun requestStoragePermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (!Environment.isExternalStorageManager()) openAllFilesSettings()
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                REQ_STORAGE,
            )
        }
    }

    /**
     * Returns the absolute path of Download/ZaveDown, asking for the permission
     * that makes it writable. Android 11+ needs "all files access"; older
     * versions just need WRITE_EXTERNAL_STORAGE.
     *
     * The app calls this again after the user comes back from Settings, so a
     * permission error is a prompt, not a dead end.
     */
    private fun downloadsDir(prompt: Boolean, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (!Environment.isExternalStorageManager()) {
                if (prompt) openAllFilesSettings()
                result.error("permission", "Izinkan akses semua file", null)
                return
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            if (checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                if (prompt) {
                    requestPermissions(
                        arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                        REQ_STORAGE,
                    )
                }
                result.error("permission", "Izinkan penyimpanan", null)
                return
            }
        }
        try {
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                "ZaveDown",
            )
            if (!dir.exists() && !dir.mkdirs()) {
                result.error("mkdir", "Tidak bisa membuat ${dir.absolutePath}", null)
                return
            }
            result.success(dir.absolutePath)
        } catch (t: Throwable) {
            result.error("storage", t.message ?: t.toString(), null)
        }
    }

    private fun openAllFilesSettings() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        try {
            startActivity(
                Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.parse("package:$packageName"),
                ),
            )
        } catch (_: Throwable) {
            try {
                startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
            } catch (_: Throwable) {
                // No settings screen: the Dart side falls back to app storage.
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
     * file into the cache dir so Dart can stream it as a real file.
     */
    private fun pickVideo(result: MethodChannel.Result) = pickMedia("video/*", "video.mp4", "Pilih video", result)

    private fun pickImage(result: MethodChannel.Result) = pickMedia("image/*", "image.jpg", "Pilih foto", result)

    private fun pickMedia(
        mime: String,
        fallbackName: String,
        title: String,
        result: MethodChannel.Result,
    ) {
        if (pendingPick != null) {
            result.error("busy", "Masih memilih file", null)
            return
        }
        pendingPick = result
        pendingFallback = fallbackName
        val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
            type = mime
            addCategory(Intent.CATEGORY_OPENABLE)
        }
        startActivityForResult(Intent.createChooser(intent, title), REQ_PICK)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK) return
        val result = pendingPick ?: return
        pendingPick = null
        val fallback = pendingFallback ?: "file"
        pendingFallback = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            val name = displayName(uri) ?: fallback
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
        private const val STORAGE_CHANNEL = "id.zavedya.zavedown/storage"
        private const val REQ_PICK = 4711
        private const val REQ_STORAGE = 4712
    }
}

