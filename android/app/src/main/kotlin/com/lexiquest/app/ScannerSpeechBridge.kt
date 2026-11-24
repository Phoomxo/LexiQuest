package com.lexiquest.app

import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale
import java.util.concurrent.Executors

internal class ScannerSpeechBridge(context: Context, messenger: BinaryMessenger) {
    companion object {
        private const val maxWavBytes = 512 * 1024
        private const val maxJobTimeMs = 6000L
        private const val orphanAgeMs = 10 * 60 * 1000L
        private val requestIdPattern = Regex("^[A-Za-z0-9_-]{1,80}$")
    }

    private class Job(
        val id: String,
        val text: String,
        val speed: Float,
        val reply: MethodChannel.Result,
    ) {
        var engine: TextToSpeech? = null
        var temporaryFile: File? = null
        var timeout: Runnable? = null
    }

    private val application = context.applicationContext
    private val channel = MethodChannel(messenger, "com.lexiquest.app/scanner_speech")
    private val main = Handler(Looper.getMainLooper())
    private val disk = Executors.newSingleThreadExecutor()
    private var current: Job? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "synthesize" -> synthesize(call, result)
                "cancel" -> {
                    val id = call.argument<String>("id")
                    current?.takeIf { it.id == id }?.let { finish(it) }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun synthesize(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id")
        val text = call.argument<String>("text")
        val speed = call.argument<Number>("speed")?.toFloat()
        if (current != null ||
            id == null || !requestIdPattern.matches(id) ||
            text.isNullOrBlank() || text.length > 120 || text.any { Character.isISOControl(it) } ||
            speed == null || !speed.isFinite() || speed !in 0.5f..1.5f
        ) {
            result.success(null)
            return
        }
        val job = Job(id, text, speed, result)
        current = job
        job.timeout = Runnable { finish(job) }.also {
            main.postDelayed(it, maxJobTimeMs)
        }
        try {
            job.engine = TextToSpeech(application) { status ->
                main.post { startSynthesis(job, status) }
            }
        } catch (_: Exception) {
            finish(job)
        }
    }

    private fun startSynthesis(job: Job, initialization: Int) {
        if (current !== job) return
        val engine = job.engine
        if (engine == null || initialization != TextToSpeech.SUCCESS) {
            finish(job)
            return
        }
        try {
            val selected = engine.voices.orEmpty()
                .filter {
                    it.locale.language == "en" &&
                        !it.isNetworkConnectionRequired &&
                        !it.features.orEmpty().contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)
                }
                .sortedWith(compareBy({ it.locale != Locale.US }, { -it.quality }, { it.name }))
                .firstOrNull { engine.setVoice(it) == TextToSpeech.SUCCESS }
            if (selected == null || engine.setSpeechRate(job.speed) != TextToSpeech.SUCCESS) {
                finish(job)
                return
            }

            val directory = File(application.cacheDir, "scanner-speech-staging")
            if (!directory.isDirectory && !directory.mkdirs()) {
                finish(job)
                return
            }
            disk.execute {
                val cutoff = System.currentTimeMillis() - orphanAgeMs
                directory.listFiles { _, name -> name.startsWith("scan-") && name.endsWith(".wav") }
                    ?.filter { it.isFile && it.lastModified() in 1L until cutoff }
                    ?.forEach { it.delete() }
            }
            val file = File.createTempFile("scan-", ".wav", directory)
            job.temporaryFile = file
            val listener = object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String) = Unit

                override fun onDone(utteranceId: String) {
                    if (utteranceId == job.id) main.post { readFile(job, file) }
                }

                @Deprecated("Deprecated in Android")
                override fun onError(utteranceId: String) {
                    if (utteranceId == job.id) main.post { finish(job) }
                }

                override fun onError(utteranceId: String, errorCode: Int) {
                    if (utteranceId == job.id) main.post { finish(job) }
                }

                override fun onStop(utteranceId: String, interrupted: Boolean) {
                    if (utteranceId == job.id) main.post { finish(job) }
                }
            }
            if (engine.setOnUtteranceProgressListener(listener) != TextToSpeech.SUCCESS ||
                engine.synthesizeToFile(job.text, Bundle(), file, job.id) != TextToSpeech.SUCCESS
            ) {
                finish(job)
            }
        } catch (_: Exception) {
            finish(job)
        }
    }

    private fun readFile(job: Job, file: File) {
        if (current !== job) return
        disk.execute {
            val bytes = try {
                if (file.length() in 44L..maxWavBytes.toLong()) file.readBytes() else null
            } catch (_: Exception) {
                null
            }
            main.post { finish(job, bytes?.takeIf { it.size in 44..maxWavBytes }) }
        }
    }

    private fun finish(job: Job, wav: ByteArray? = null) {
        if (current !== job) return
        current = null
        job.timeout?.let(main::removeCallbacks)
        runCatching { job.engine?.stop() }
        runCatching { job.engine?.shutdown() }
        runCatching { job.temporaryFile?.delete() }
        job.reply.success(wav)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        current?.let { finish(it) }
        disk.shutdownNow()
    }
}
