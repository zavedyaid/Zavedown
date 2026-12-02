package id.zavedya.zavedown

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Hosts the slide -> video encoder channel. Encoding takes seconds to a minute,
 * so it never runs on the UI thread; the channel result is posted back to the
 * main looper once the MP4 is written.
 */
class MainActivity : FlutterActivity() {

    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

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
    }

    override fun onDestroy() {
        worker.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "id.zavedya.zavedown/slideshow"
    }
}

