package com.openpointer.app.input

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import com.openpointer.app.connection.ConnectionManager
import com.openpointer.app.protocol.TextInsertMode
import com.openpointer.app.settings.PreviewHistoryItem
import com.openpointer.app.settings.PreviewHistoryStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

class VoiceController(
    private val context: Context,
    private val connection: ConnectionManager,
    private val history: PreviewHistoryStore,
) {
    var isListening by mutableStateOf(false)
        private set
    var isHolding by mutableStateOf(false)
        private set
    var transcript by mutableStateOf("")
        private set
    var previewIsSent by mutableStateOf(false)
        private set
    var previewMode by mutableStateOf(TextInsertMode.Type)
        private set
    var activeHistoryID by mutableStateOf<String?>(null)
        private set
    var statusText by mutableStateOf("Hold to Speak")
        private set
    var lastError by mutableStateOf<String?>(null)

    private val main = Handler(Looper.getMainLooper())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var recognizer: SpeechRecognizer? = null
    private var restartWork: Runnable? = null
    private var holdActive = false
    private var finishing = false
    private var generation = 0
    private var latestTranscript = ""
    private var baseTranscript = ""
    private var baseMode = TextInsertMode.Type
    private var prefixTranscript = ""
    private var isFinal = false

    fun beginHold(append: Boolean = false) {
        if (holdActive || finishing) return
        holdActive = true
        isHolding = true
        statusText = "Listening…"
        generation += 1
        val existing = transcript.trim()
        baseTranscript = existing
        baseMode = if (existing.isEmpty()) TextInsertMode.Type else previewMode
        prefixTranscript = if (append && existing.isNotEmpty()) existing else ""
        if (!append || existing.isEmpty()) activeHistoryID = null
        connection.sendMute(true)
        start()
    }

    fun endHold(mode: TextInsertMode = TextInsertMode.Type) {
        cancelRestart()
        if (!holdActive && !isListening) return
        holdActive = false
        isHolding = false
        finishing = true
        scope.launch {
            finish(send = true, mode = mode)
            finishing = false
        }
    }

    fun cancel() {
        cancelRestart()
        holdActive = false
        isHolding = false
        finishing = true
        scope.launch {
            finish(send = false, mode = TextInsertMode.Type)
            finishing = false
        }
    }

    fun dismissSentPreview() {
        generation += 1
        holdActive = false
        isHolding = false
        resetRecognition()
        previewIsSent = false
        transcript = ""
        latestTranscript = ""
        baseTranscript = ""
        baseMode = TextInsertMode.Type
        prefixTranscript = ""
        previewMode = TextInsertMode.Type
        activeHistoryID = null
        statusText = "Hold to Speak"
    }

    fun updateTranscript(value: String) {
        transcript = value
        rememberActivePreview()
    }

    fun openHistoryItem(item: PreviewHistoryItem) {
        rememberActivePreview()
        generation += 1
        holdActive = false
        isHolding = false
        resetRecognition()
        activeHistoryID = item.id
        previewMode = item.mode
        previewIsSent = true
        transcript = item.text
        latestTranscript = item.text
        statusText = "Hold to Speak"
    }

    fun commitPreview(): Boolean {
        if (!previewIsSent) return false
        val trimmed = transcript.trim()
        if (trimmed.isEmpty()) {
            dismissSentPreview()
            return false
        }
        if (!connection.sendText(trimmed, previewMode)) return false
        dismissSentPreview()
        return true
    }

    private fun start() {
        val startGeneration = generation
        lastError = null
        previewIsSent = false
        transcript = if (prefixTranscript.isEmpty()) baseTranscript else prefixTranscript
        latestTranscript = ""
        isFinal = false

        if (ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            lastError = "Microphone permission is required."
            statusText = "Permission needed"
            abortStart()
            return
        }
        if (!SpeechRecognizer.isRecognitionAvailable(context)) {
            lastError = "Speech recognition is not available right now."
            statusText = "Unavailable"
            abortStart()
            return
        }
        resetRecognition()
        val created = SpeechRecognizer.createSpeechRecognizer(context)
        recognizer = created
        created.setRecognitionListener(listener(startGeneration))
        created.startListening(recognizeIntent())
        if (startGeneration != generation || !holdActive) {
            resetRecognition()
            return
        }
        isListening = true
        isHolding = true
        statusText = "Listening…"
    }

    private fun listener(startGeneration: Int) = object : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) = Unit
        override fun onBeginningOfSpeech() = Unit
        override fun onRmsChanged(rmsdB: Float) = Unit
        override fun onBufferReceived(buffer: ByteArray?) = Unit
        override fun onEndOfSpeech() = Unit
        override fun onEvent(eventType: Int, params: Bundle?) = Unit

        override fun onPartialResults(partialResults: Bundle?) {
            applyResults(startGeneration, partialResults, final = false)
        }

        override fun onResults(results: Bundle?) {
            applyResults(startGeneration, results, final = true)
            if (holdActive && generation == startGeneration) {
                restartListening(startGeneration)
            }
        }

        override fun onError(error: Int) {
            if (generation != startGeneration) return
            if (holdActive && (error == SpeechRecognizer.ERROR_NO_MATCH || error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT || error == SpeechRecognizer.ERROR_CLIENT)) {
                restartListening(startGeneration)
                return
            }
            if (latestTranscript.isNotEmpty() || !isListening) {
                isFinal = true
            } else if (isListening && latestTranscript.isEmpty() && holdActive) {
                lastError = "Could not transcribe speech."
            }
        }
    }

    private fun applyResults(startGeneration: Int, bundle: Bundle?, final: Boolean) {
        if (generation != startGeneration) return
        val text = bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty()
        if (text.isNotBlank()) {
            // Partial results replace the current utterance. Earlier finished utterances stay in front.
            latestTranscript = if (finishedUtterances.isBlank()) text else joined(finishedUtterances, text)
            transcript = if (latestTranscript.trim().isEmpty() && prefixTranscript.isEmpty()) {
                baseTranscript
            } else {
                joined(prefixTranscript, latestTranscript)
            }
        }
        if (final) {
            if (text.isNotBlank()) {
                finishedUtterances = if (finishedUtterances.isBlank()) text else joined(finishedUtterances, text)
                latestTranscript = finishedUtterances
                transcript = joined(prefixTranscript, latestTranscript)
            }
            isFinal = true
        }
    }

    private var finishedUtterances = ""

    private fun restartListening(startGeneration: Int) {
        if (!holdActive || generation != startGeneration) return
        isFinal = false
        cancelRestart()
        val work = Runnable {
            restartWork = null
            if (!holdActive || generation != startGeneration) return@Runnable
            runCatching { recognizer?.startListening(recognizeIntent()) }
        }
        restartWork = work
        main.postDelayed(work, 120)
    }

    private fun cancelRestart() {
        restartWork?.let(main::removeCallbacks)
        restartWork = null
    }

    private suspend fun finish(send: Boolean, mode: TextInsertMode) {
        val currentGeneration = generation
        val hadRequest = recognizer != null
        isListening = false
        isHolding = false
        connection.sendMute(false)
        if (!send) {
            generation += 1
            resetRecognition()
            statusText = "Hold to Speak"
            restoreBaseOrClear()
            finishedUtterances = ""
            return
        }
        if (!hadRequest && latestTranscript.isEmpty()) {
            generation += 1
            statusText = if (lastError == null) "Hold to Speak" else "Try again"
            restoreBaseOrClear()
            finishedUtterances = ""
            return
        }
        statusText = "Transcribing…"
        delay(250)
        if (currentGeneration != generation) return
        runCatching { recognizer?.stopListening() }
        val text = waitForBestTranscript(currentGeneration)
        if (currentGeneration != generation) return
        generation += 1
        resetRecognition()
        finishedUtterances = ""
        val composed = composedPreview(baseTranscript, baseMode, text, mode)
        if (composed != null) {
            transcript = composed.first
            previewMode = composed.second
            previewIsSent = true
            rememberActivePreview()
            baseTranscript = ""
            prefixTranscript = ""
            statusText = "Hold to Speak"
        } else {
            statusText = if (lastError == null) "Hold to Speak" else "Try again"
            restoreBaseOrClear()
        }
    }

    private fun restoreBaseOrClear() {
        if (baseTranscript.isNotEmpty()) {
            transcript = baseTranscript
            previewMode = baseMode
            previewIsSent = true
            rememberActivePreview()
        } else if (!previewIsSent) {
            transcript = ""
            latestTranscript = ""
        }
        baseTranscript = ""
        prefixTranscript = ""
    }

    private suspend fun waitForBestTranscript(generation: Int): String {
        var last = latestTranscript
        var stableTicks = 0
        repeat(50) {
            if (generation != this.generation) return latestTranscript
            if (isFinal) return latestTranscript
            if (latestTranscript.isNotEmpty()) {
                if (latestTranscript == last) {
                    stableTicks += 1
                    if (stableTicks >= 8) return latestTranscript
                } else {
                    last = latestTranscript
                    stableTicks = 0
                }
            }
            delay(80)
        }
        return latestTranscript
    }

    private fun rememberActivePreview() {
        if (!previewIsSent || isListening || isHolding) return
        activeHistoryID = history.upsert(activeHistoryID, transcript, previewMode)
    }

    private fun abortStart() {
        holdActive = false
        isHolding = false
        connection.sendMute(false)
        restoreBaseOrClear()
    }

    private fun resetRecognition() {
        cancelRestart()
        runCatching { recognizer?.cancel() }
        runCatching { recognizer?.destroy() }
        recognizer = null
        isFinal = false
    }

    private fun recognizeIntent(): Intent {
        return Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        }
    }

    companion object {
        fun joined(prefix: String, next: String): String {
            val head = prefix.trim()
            val tail = next.trim()
            if (head.isEmpty()) return tail
            if (tail.isEmpty()) return head
            return "$head $tail"
        }

        fun composedPreview(
            base: String,
            baseMode: TextInsertMode,
            spoken: String,
            mode: TextInsertMode,
        ): Pair<String, TextInsertMode>? {
            val head = base.trim()
            val tail = spoken.trim()
            if (tail.isEmpty()) {
                if (head.isEmpty()) return null
                return head to baseMode
            }
            if (mode == TextInsertMode.Replace) return tail to TextInsertMode.Replace
            return joined(head, tail) to TextInsertMode.Type
        }
    }
}
