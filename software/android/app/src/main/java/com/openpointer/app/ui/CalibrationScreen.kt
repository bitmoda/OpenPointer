package com.openpointer.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.outlined.CenterFocusStrong
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.openpointer.app.AppModel
import kotlinx.coroutines.delay

private enum class CalibrationPhase { Ready, Holding, Done }

@Composable
fun CalibrationScreen(model: AppModel, onDone: () -> Unit) {
    var phase by remember { mutableStateOf(CalibrationPhase.Ready) }
    val instruction = when (phase) {
        CalibrationPhase.Ready -> "Point your phone at the center of the screen, then tap Calibrate and keep it still."
        CalibrationPhase.Holding -> "Keep the phone still…"
        CalibrationPhase.Done -> "Centered. You can recenter anytime with a three-finger tap."
    }
    val buttonTitle = when (phase) {
        CalibrationPhase.Ready -> "Calibrate"
        CalibrationPhase.Holding -> "Hold still"
        CalibrationPhase.Done -> "Done"
    }
    LaunchedEffect(phase) {
        if (phase == CalibrationPhase.Holding) {
            delay(700)
            phase = CalibrationPhase.Done
        }
    }
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Theme.background())
            .windowInsetsPadding(WindowInsets.safeDrawing)
            .padding(28.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("Air Mouse Calibration", style = ThemeFont.display(24), color = Theme.text())
        Spacer(Modifier.padding(8.dp))
        Text(instruction, style = ThemeFont.body(16), color = Theme.secondary(), textAlign = TextAlign.Center)
        Spacer(Modifier.weight(1f))
        Icon(
            imageVector = if (phase == CalibrationPhase.Done) Icons.Filled.CheckCircle else Icons.Outlined.CenterFocusStrong,
            contentDescription = null,
            tint = if (phase == CalibrationPhase.Done) Theme.connected else Theme.accent,
            modifier = Modifier.padding(8.dp),
        )
        Spacer(Modifier.weight(1f))
        Button(
            onClick = {
                when (phase) {
                    CalibrationPhase.Ready -> {
                        phase = CalibrationPhase.Holding
                        model.calibrateAirMouse()
                    }
                    CalibrationPhase.Holding -> Unit
                    CalibrationPhase.Done -> onDone()
                }
            },
            modifier = Modifier.fillMaxWidth(),
            colors = ButtonDefaults.buttonColors(
                containerColor = if (phase == CalibrationPhase.Done) Theme.connected else Theme.accent,
            ),
        ) {
            Text(buttonTitle, style = ThemeFont.body(17), modifier = Modifier.padding(vertical = 6.dp), fontSize = 17.sp)
        }
    }
}
