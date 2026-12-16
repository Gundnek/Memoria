package cn.yooss.moodiary_native

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/// Decodes a compressed or raw audio file with the platform codec and resamples
/// it to mono 16 kHz float32 PCM for on-device speech recognition.
///
/// Decoding is bounded by [MAX_DECODED_SECONDS] and a stall deadline so a
/// corrupted file or a very long recording cannot exhaust memory or hang the
/// assistant tool call.
class AudioDecoder : AudioDecoderApi {
    override suspend fun decodeToPcm16k(path: String): DecodedAudio? =
        withContext(Dispatchers.IO) {
            decode(path)
        }

    private fun decode(path: String): DecodedAudio? {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            var trackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val candidate = extractor.getTrackFormat(i)
                val mime = candidate.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    trackIndex = i
                    format = candidate
                    break
                }
            }
            if (trackIndex < 0 || format == null) return null
            extractor.selectTrack(trackIndex)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: return null
            if (mime == "audio/raw" || mime == "audio/pcm") {
                return decodeRawPcm(extractor, format)
            }
            codec = try {
                MediaCodec.createDecoderByType(mime)
            } catch (_: Exception) {
                return null
            }
            codec.configure(format, null, null, 0)
            codec.start()

            val inputRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE, 0)
            val inputChannels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT, 0)
            var sampleRate = inputRate
            var channels = inputChannels
            var pcmFloat = false
            val samples = FloatSamples(
                initialSampleCapacity(
                    format = format,
                    sampleRate = inputRate,
                    channels = inputChannels,
                ),
            )
            val info = MediaCodec.BufferInfo()
            var sawInputEos = false
            var sawOutputEos = false
            var truncated = false
            var idleLoops = 0
            val deadlineNs = System.nanoTime() + MAX_DECODE_NANOS
            while (!sawOutputEos) {
                var progressed = false
                if (!sawInputEos) {
                    val inIndex = codec.dequeueInputBuffer(TIMEOUT_US)
                    if (inIndex >= 0) {
                        val inBuf = codec.getInputBuffer(inIndex)
                        if (inBuf != null) {
                            val sampleSize = extractor.readSampleData(inBuf, 0)
                            if (sampleSize < 0) {
                                codec.queueInputBuffer(
                                    inIndex,
                                    0,
                                    0,
                                    0,
                                    MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                                )
                                sawInputEos = true
                            } else {
                                codec.queueInputBuffer(
                                    inIndex,
                                    0,
                                    sampleSize,
                                    extractor.sampleTime,
                                    0,
                                )
                                extractor.advance()
                            }
                            progressed = true
                        }
                    }
                }
                when (val outIndex = codec.dequeueOutputBuffer(info, TIMEOUT_US)) {
                    MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val output = codec.outputFormat
                        if (output.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            sampleRate = output.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                        if (output.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            channels = output.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        }
                        if (output.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                            pcmFloat = output.getInteger(MediaFormat.KEY_PCM_ENCODING) ==
                                AudioFormat.ENCODING_PCM_FLOAT
                        }
                        progressed = true
                    }
                    MediaCodec.INFO_TRY_AGAIN_LATER -> Unit
                    else -> if (outIndex >= 0) {
                        val outBuf = codec.getOutputBuffer(outIndex)
                        if (outBuf != null && info.size > 0) {
                            outBuf.position(info.offset)
                            outBuf.limit(info.offset + info.size)
                            val bb = outBuf.order(ByteOrder.LITTLE_ENDIAN)
                            val cap = MAX_DECODED_SECONDS.toLong() *
                                max(sampleRate, 1) * max(channels, 1)
                            if (samples.size >= cap) {
                                truncated = true
                            } else if (pcmFloat) {
                                while (bb.remaining() >= 4) {
                                    if (samples.size >= cap) {
                                        truncated = true
                                        break
                                    }
                                    samples.add(bb.float)
                                }
                            } else {
                                while (bb.remaining() >= 2) {
                                    if (samples.size >= cap) {
                                        truncated = true
                                        break
                                    }
                                    samples.add(bb.short / 32768f)
                                }
                            }
                        }
                        codec.releaseOutputBuffer(outIndex, false)
                        progressed = true
                        if (truncated ||
                            (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                        ) {
                            sawOutputEos = true
                        }
                    }
                }
                if (!sawOutputEos) {
                    if (progressed) {
                        idleLoops = 0
                    } else {
                        idleLoops++
                        if (idleLoops > MAX_IDLE_LOOPS || System.nanoTime() > deadlineNs) {
                            if (samples.size > 0) truncated = true
                            sawOutputEos = true
                        }
                    }
                }
            }
            if (sampleRate <= 0 || channels <= 0 || samples.size == 0) return null
            return DecodedAudio(resampleMono16k(samples, sampleRate, channels), truncated)
        } catch (_: Exception) {
            return null
        } finally {
            try {
                codec?.stop()
            } catch (_: Exception) {
            }
            try {
                codec?.release()
            } catch (_: Exception) {
            }
            try {
                extractor.release()
            } catch (_: Exception) {
            }
        }
    }

    /// WAV and other PCM tracks come straight from the extractor without a codec.
    private fun decodeRawPcm(extractor: MediaExtractor, format: MediaFormat): DecodedAudio? {
        val sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE, 0)
        val channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT, 0)
        if (sampleRate <= 0 || channels <= 0) return null
        val encoding = if (format.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
            format.getInteger(MediaFormat.KEY_PCM_ENCODING)
        } else {
            AudioFormat.ENCODING_PCM_16BIT
        }
        val samples = FloatSamples(
            initialSampleCapacity(
                format = format,
                sampleRate = sampleRate,
                channels = channels,
            ),
        )
        val cap = MAX_DECODED_SECONDS.toLong() * sampleRate * channels
        var truncated = false
        val deadlineNs = System.nanoTime() + MAX_DECODE_NANOS
        val buffer = ByteBuffer.allocateDirect(RAW_CHUNK_BYTES).order(ByteOrder.LITTLE_ENDIAN)
        while (true) {
            buffer.clear()
            val size = extractor.readSampleData(buffer, 0)
            if (size <= 0) break
            buffer.position(0)
            buffer.limit(size)
            when (encoding) {
                AudioFormat.ENCODING_PCM_FLOAT -> while (buffer.remaining() >= 4) {
                    if (samples.size >= cap) {
                        truncated = true
                        break
                    }
                    samples.add(buffer.float)
                }
                AudioFormat.ENCODING_PCM_8BIT -> while (buffer.remaining() >= 1) {
                    if (samples.size >= cap) {
                        truncated = true
                        break
                    }
                    val v = (buffer.get().toInt() and 0xFF) - 128
                    samples.add(v / 128f)
                }
                else -> while (buffer.remaining() >= 2) {
                    if (samples.size >= cap) {
                        truncated = true
                        break
                    }
                    samples.add(buffer.short / 32768f)
                }
            }
            if (truncated) break
            if (System.nanoTime() > deadlineNs) {
                if (samples.size > 0) truncated = true
                break
            }
            if (!extractor.advance()) break
        }
        if (samples.size == 0) return null
        return DecodedAudio(resampleMono16k(samples, sampleRate, channels), truncated)
    }

    private fun resampleMono16k(samples: FloatSamples, srcRate: Int, channels: Int): ByteArray {
        val frames = samples.size / channels
        if (frames == 0) return ByteArray(0)
        val outFrames = max(1, (frames.toDouble() * TARGET_RATE / srcRate).roundToInt())
        val out = ByteBuffer.allocate(outFrames * 4).order(ByteOrder.LITTLE_ENDIAN)
        val step = srcRate.toDouble() / TARGET_RATE
        // A short box average before interpolation acts as a cheap low-pass, so
        // downsampling 44.1/48 kHz audio does not fold high frequencies into speech.
        val taps = max(1, srcRate / TARGET_RATE)
        for (i in 0 until outFrames) {
            val pos = i * step
            val center = pos.toInt().coerceAtMost(frames - 1)
            val frac = (pos - center).toFloat()
            val left = monoAverage(samples.array, center, channels, frames, taps)
            val right = if (center + 1 < frames) {
                monoAverage(samples.array, center + 1, channels, frames, taps)
            } else {
                left
            }
            val value = (left * (1f - frac) + right * frac).coerceIn(-1f, 1f)
            out.putFloat(value)
        }
        return out.array()
    }

    private fun monoAverage(
        samples: FloatArray,
        frame: Int,
        channels: Int,
        frames: Int,
        taps: Int,
    ): Float {
        val half = taps / 2
        val from = max(0, frame - half)
        val to = min(frames - 1, frame + half)
        var sum = 0f
        for (f in from..to) {
            var mixed = 0f
            val base = f * channels
            for (c in 0 until channels) mixed += samples[base + c]
            sum += mixed / channels
        }
        return sum / (to - from + 1)
    }

    private fun initialSampleCapacity(
        format: MediaFormat,
        sampleRate: Int,
        channels: Int,
    ): Int {
        val maxSamples = MAX_DECODED_SECONDS.toLong() * max(sampleRate, 1) * max(channels, 1)
        val declared = if (format.containsKey(MediaFormat.KEY_DURATION)) {
            val durationUs = format.getLong(MediaFormat.KEY_DURATION)
            (durationUs / 1_000_000.0 * max(sampleRate, 1) * max(channels, 1)).toLong()
        } else {
            0L
        }
        return declared.coerceIn(16L * 1024, maxSamples).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
    }

    private class FloatSamples(initial: Int = 16 * 1024) {
        var array = FloatArray(initial)
        var size = 0

        fun add(value: Float) {
            if (size == array.size) array = array.copyOf(array.size * 2)
            array[size++] = value
        }
    }

    private companion object {
        const val TARGET_RATE = 16000
        const val TIMEOUT_US = 10_000L
        const val MAX_DECODED_SECONDS = 300
        const val MAX_DECODE_NANOS = 60_000_000_000L
        const val MAX_IDLE_LOOPS = 300
        const val RAW_CHUNK_BYTES = 64 * 1024
    }
}
