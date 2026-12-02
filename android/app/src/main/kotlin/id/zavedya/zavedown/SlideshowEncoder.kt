package id.zavedya.zavedown

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File
import kotlin.math.max
import kotlin.math.min

/**
 * Encodes a list of still images into a plain H.264 MP4 using the platform's
 * MediaCodec + MediaMuxer, i.e. no ffmpeg binary and no extra APK weight.
 *
 * Frames are pushed as YUV420 input buffers (not a Surface) so every frame gets
 * an explicit presentation timestamp and the clip length is exactly
 * `images * secondsPerSlide`, independent of how fast the phone renders.
 */
object SlideshowEncoder {

    private const val FPS = 30
    private const val MIME = MediaFormat.MIMETYPE_VIDEO_AVC

    fun render(paths: List<String>, output: String, secondsPerSlide: Int) {
        require(paths.isNotEmpty()) { "no images" }
        val seconds = secondsPerSlide.coerceIn(1, 10)

        // Canvas size from the first image, capped so a huge photo does not
        // blow up memory, and forced even (H.264 requires it).
        val first = decode(paths.first())
        val aspect = first.width.toFloat() / first.height.toFloat()
        var width = 1080
        var height = (width / aspect).toInt()
        if (height > 1920) {
            height = 1920
            width = (height * aspect).toInt()
        }
        width -= width % 2
        height -= height % 2
        first.recycle()

        val file = File(output)
        file.parentFile?.mkdirs()
        if (file.exists()) file.delete()

        val format = MediaFormat.createVideoFormat(MIME, width, height).apply {
            setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible
            )
            setInteger(MediaFormat.KEY_BIT_RATE, max(2_500_000, width * height * 2))
            setInteger(MediaFormat.KEY_FRAME_RATE, FPS)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }

        val codec = MediaCodec.createEncoderByType(MIME)
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        codec.start()

        val muxer = MediaMuxer(file.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var trackIndex = -1
        var muxerStarted = false
        val info = MediaCodec.BufferInfo()

        val frame = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(frame)
        val paint = Paint(Paint.FILTER_BITMAP_FLAG)
        val framesPerImage = seconds * FPS

        var frameIndex = 0L
        var inputDone = false

        fun drain(endOfStream: Boolean) {
            while (true) {
                val index = codec.dequeueOutputBuffer(info, if (endOfStream) 10_000 else 0)
                when {
                    index == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                        if (!endOfStream) return
                    }
                    index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        if (!muxerStarted) {
                            trackIndex = muxer.addTrack(codec.outputFormat)
                            muxer.start()
                            muxerStarted = true
                        }
                    }
                    index >= 0 -> {
                        val buffer = codec.getOutputBuffer(index)
                        if (buffer != null && info.size > 0 && muxerStarted &&
                            (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0
                        ) {
                            buffer.position(info.offset)
                            buffer.limit(info.offset + info.size)
                            muxer.writeSampleData(trackIndex, buffer, info)
                        }
                        codec.releaseOutputBuffer(index, false)
                        if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return
                    }
                }
            }
        }

        try {
            for (path in paths) {
                val src = decode(path)
                canvas.drawColor(Color.BLACK)
                val scale = min(width.toFloat() / src.width, height.toFloat() / src.height)
                val dw = src.width * scale
                val dh = src.height * scale
                canvas.drawBitmap(
                    src, null,
                    RectF((width - dw) / 2f, (height - dh) / 2f, (width + dw) / 2f, (height + dh) / 2f),
                    paint
                )
                src.recycle()

                repeat(framesPerImage) {
                    val inIndex = codec.dequeueInputBuffer(10_000)
                    if (inIndex >= 0) {
                        val image = codec.getInputImage(inIndex)
                            ?: throw IllegalStateException(
                                "Encoder tidak menyediakan buffer YUV (COLOR_FormatYUV420Flexible)"
                            )
                        fillYuv(image, frame)
                        codec.queueInputBuffer(
                            inIndex, 0, imageSize(width, height),
                            frameIndex * 1_000_000L / FPS, 0
                        )
                        frameIndex++
                    }
                    drain(false)
                }
            }

            // End of stream.
            val inIndex = codec.dequeueInputBuffer(50_000)
            if (inIndex >= 0) {
                codec.queueInputBuffer(
                    inIndex, 0, 0,
                    frameIndex * 1_000_000L / FPS,
                    MediaCodec.BUFFER_FLAG_END_OF_STREAM
                )
            }
            drain(true)
            inputDone = true
        } finally {
            frame.recycle()
            try {
                codec.stop()
            } catch (_: Throwable) {
            }
            codec.release()
            if (muxerStarted) {
                try {
                    muxer.stop()
                } catch (_: Throwable) {
                }
            }
            muxer.release()
            if (!inputDone && file.exists()) file.delete()
        }
    }

    /** NV12-ish frame size: full-res Y + quarter-res U and V. */
    private fun imageSize(width: Int, height: Int): Int =
        width * height + 2 * (width / 2) * (height / 2)

    private fun decode(path: String): Bitmap {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        var sample = 1
        val longest = max(bounds.outWidth, bounds.outHeight)
        while (longest / sample > 1920) sample *= 2

        val opts = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        return BitmapFactory.decodeFile(path, opts)
            ?: throw IllegalStateException("Cannot decode $path")
    }

    /** ARGB bitmap -> the codec's YUV420 input image, respecting its strides. */
    private fun fillYuv(image: android.media.Image, bmp: Bitmap) {
        val w = bmp.width
        val h = bmp.height
        val pixels = IntArray(w * h)
        bmp.getPixels(pixels, 0, w, 0, 0, w, h)

        val yPlane = image.planes[0]
        val uPlane = image.planes[1]
        val vPlane = image.planes[2]
        val yBuf = yPlane.buffer
        val uBuf = uPlane.buffer
        val vBuf = vPlane.buffer

        for (y in 0 until h) {
            var yOffset = y * yPlane.rowStride
            val uvRow = (y / 2)
            for (x in 0 until w) {
                val c = pixels[y * w + x]
                val r = (c shr 16) and 0xFF
                val g = (c shr 8) and 0xFF
                val b = c and 0xFF

                val luma = ((66 * r + 129 * g + 25 * b + 128) shr 8) + 16
                yBuf.put(yOffset, luma.coerceIn(0, 255).toByte())
                yOffset += yPlane.pixelStride

                if ((y and 1) == 0 && (x and 1) == 0) {
                    val u = ((-38 * r - 74 * g + 112 * b + 128) shr 8) + 128
                    val v = ((112 * r - 94 * g - 18 * b + 128) shr 8) + 128
                    val uvCol = x / 2
                    uBuf.put(uvRow * uPlane.rowStride + uvCol * uPlane.pixelStride,
                        u.coerceIn(0, 255).toByte())
                    vBuf.put(uvRow * vPlane.rowStride + uvCol * vPlane.pixelStride,
                        v.coerceIn(0, 255).toByte())
                }
            }
        }
    }
}
