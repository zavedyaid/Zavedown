package id.zavedya.zavedown

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File
import java.nio.ByteBuffer

/**
 * Copies a video-only stream and an audio track into one MP4.
 *
 * YouTube serves 720p+ as two separate streams and the app has no ffmpeg, so
 * this is the on-device equivalent of `ffmpeg -c copy`: MediaExtractor pulls the
 * encoded samples, MediaMuxer writes them into one container. No decoding, no
 * re-encode, so it runs in seconds even for a long video.
 */
object MediaMux {

    fun remux(videoPath: String, audioPath: String, output: String) {
        val out = File(output)
        out.parentFile?.mkdirs()
        if (out.exists()) out.delete()

        val muxer = MediaMuxer(output, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        val video = MediaExtractor()
        val audio = MediaExtractor()
        try {
            video.setDataSource(videoPath)
            audio.setDataSource(audioPath)

            val videoTrack = firstTrack(video, "video/")
                ?: throw IllegalStateException("stream video kosong")
            val audioTrack = firstTrack(audio, "audio/")
                ?: throw IllegalStateException("stream audio kosong")

            video.selectTrack(videoTrack)
            audio.selectTrack(audioTrack)
            val videoFormat = video.getTrackFormat(videoTrack)
            val audioFormat = audio.getTrackFormat(audioTrack)

            val videoOut = muxer.addTrack(videoFormat)
            val audioOut = muxer.addTrack(audioFormat)
            if (videoFormat.containsKey(MediaFormat.KEY_ROTATION)) {
                muxer.setOrientationHint(videoFormat.getInteger(MediaFormat.KEY_ROTATION))
            }
            muxer.start()

            val info = MediaCodec.BufferInfo()
            copyTrack(video, muxer, videoOut, info)
            copyTrack(audio, muxer, audioOut, info)

            muxer.stop()
        } finally {
            try { muxer.release() } catch (_: Throwable) {}
            try { video.release() } catch (_: Throwable) {}
            try { audio.release() } catch (_: Throwable) {}
        }

        if (!out.exists() || out.length() < 1024) {
            out.delete()
            throw IllegalStateException("hasil gabung kosong")
        }
    }

    private fun firstTrack(extractor: MediaExtractor, prefix: String): Int? {
        for (i in 0 until extractor.trackCount) {
            val mime = extractor.getTrackFormat(i).getString(MediaFormat.KEY_MIME) ?: continue
            if (mime.startsWith(prefix)) return i
        }
        return null
    }

    /** Sample copy: same bytes, same timestamps, no decoder involved. */
    private fun copyTrack(
        extractor: MediaExtractor,
        muxer: MediaMuxer,
        track: Int,
        info: MediaCodec.BufferInfo,
    ) {
        var buffer = ByteBuffer.allocateDirect(1 shl 20)
        while (true) {
            // MediaExtractor.getSampleSize() is a long; BufferInfo.size is Int.
            val size = extractor.sampleSize.toInt()
            if (size < 0) break
            if (size > buffer.capacity()) buffer = ByteBuffer.allocateDirect(size)
            info.offset = 0
            info.size = size
            info.presentationTimeUs = extractor.sampleTime
            info.flags = extractor.sampleFlags
            val read = extractor.readSampleData(buffer, 0)
            if (read < 0) break
            info.size = read
            muxer.writeSampleData(track, buffer, info)
            extractor.advance()
        }
    }
}
