package com.openpointer.app.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.openpointer.app.protocol.TextInsertMode

@Composable
fun SpeechPreview(
    transcript: String,
    onTranscript: (String) -> Unit,
    isListening: Boolean,
    mode: TextInsertMode,
    showsMode: Boolean,
    isEditable: Boolean,
    maxHeight: Float,
    onSubmit: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val shown = transcript.ifEmpty { if (isListening) "Listening…" else "Transcribing…" }
    val size = fittedFont(transcript)
    Column(
        modifier = modifier.fillMaxWidth().padding(horizontal = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (showsMode) {
            Text(
                if (mode == TextInsertMode.Replace) "Replace" else "Insert",
                style = ThemeFont.body(13),
                color = Theme.secondary(),
            )
        }
        if (isEditable) {
            BasicTextField(
                value = transcript,
                onValueChange = onTranscript,
                textStyle = TextStyle(
                    color = Theme.text(),
                    fontSize = size.sp,
                    fontWeight = FontWeight.SemiBold,
                    textAlign = TextAlign.Center,
                ),
                cursorBrush = SolidColor(Theme.accent),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 28.dp, max = maxHeight.dp)
                    .verticalScroll(rememberScrollState()),
            )
        } else {
            Text(
                shown,
                style = TextStyle(
                    color = Theme.text(),
                    fontSize = size.sp,
                    fontWeight = FontWeight.SemiBold,
                    textAlign = TextAlign.Center,
                ),
                modifier = Modifier.fillMaxWidth().padding(bottom = 6.dp),
            )
        }
    }
}

private fun fittedFont(transcript: String): Float {
    val start = 24f
    val comfortable = 16f
    val progress = (transcript.length / 320f).coerceIn(0f, 1f)
    return start - progress * (start - comfortable)
}
