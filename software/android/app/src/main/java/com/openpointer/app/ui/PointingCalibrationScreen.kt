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
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.openpointer.app.AppModel
import com.openpointer.app.input.AimMath
import com.openpointer.app.input.PointingCaptureResult
import kotlinx.coroutines.launch

@Composable
fun PointingCalibrationScreen(model: AppModel) {
    var index by remember { mutableIntStateOf(0) }
    var message by remember {
        mutableStateOf("Stand where you usually use the phone. Point the top of the phone at this computer, hold still, then tap Save.")
    }
    var saving by remember { mutableStateOf(false) }
    var aimReady by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val ids = model.pointingCalibrationIds
    val finished = index >= ids.size
    val computerName = if (finished) "All set" else model.settings.computer(ids[index])?.name ?: "Computer"
    LaunchedEffect(Unit) {
        model.airMouse.start()
        while (true) {
            aimReady = model.airMouse.currentAim() != null
            kotlinx.coroutines.delay(200)
        }
    }
    val instruction = when {
        finished -> message
        !aimReady -> "Move the phone in a figure eight so it can sense direction, then point at this computer and hold still."
        else -> message
    }
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Theme.background())
            .windowInsetsPadding(WindowInsets.safeDrawing)
            .padding(28.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("Pointing Calibration", style = ThemeFont.display(24), color = Theme.text())
        Spacer(Modifier.padding(8.dp))
        Text(computerName, style = ThemeFont.body(20), color = Theme.accent)
        Spacer(Modifier.padding(6.dp))
        Text(instruction, style = ThemeFont.body(16), color = Theme.secondary(), textAlign = TextAlign.Center)
        Spacer(Modifier.weight(1f))
        Icon(
            imageVector = if (finished) Icons.Filled.CheckCircle else Icons.Outlined.CenterFocusStrong,
            contentDescription = null,
            tint = if (finished) Theme.connected else Theme.accent,
            modifier = Modifier.padding(8.dp),
        )
        Spacer(Modifier.weight(1f))
        Text(
            if (finished) "Point at a computer, then hold to control it." else "Computer ${index + 1} of ${ids.size}",
            style = ThemeFont.body(13),
            color = Theme.secondary(),
        )
        Spacer(Modifier.padding(8.dp))
        Button(
            onClick = {
                if (finished) {
                    model.finishPointingCalibration()
                } else if (!saving) {
                    saving = true
                    val computerId = ids[index]
                    scope.launch {
                        when (model.capturePointingCalibration(computerId)) {
                            PointingCaptureResult.Saved -> {
                                index += 1
                                message = finishedMessage(model, index >= ids.size)
                            }
                            PointingCaptureResult.Moved -> {
                                message = "Hold the phone still while it records this direction, then tap Save again."
                            }
                            PointingCaptureResult.NotReady -> {
                                message = "The phone could not read its compass yet. Move it in a figure eight, then point at this computer and tap Save again."
                            }
                        }
                        saving = false
                    }
                }
            },
            enabled = !saving,
            modifier = Modifier.fillMaxWidth(),
            colors = ButtonDefaults.buttonColors(containerColor = if (finished) Theme.connected else Theme.accent),
        ) {
            Text(
                if (finished) "Done" else if (saving) "Hold still…" else "Save",
                style = ThemeFont.body(17),
                modifier = Modifier.padding(vertical = 6.dp),
                fontSize = 17.sp,
            )
        }
        if (!finished) {
            TextButton(onClick = {
                index += 1
                message = finishedMessage(model, index >= ids.size)
            }) { Text("Skip", color = Theme.secondary()) }
        }
    }
}

private fun finishedMessage(model: AppModel, finished: Boolean): String {
    if (!finished) {
        return "Stand where you usually use the phone. Point the top of the phone at this computer, hold still, then tap Save."
    }
    val overlapping = AimMath.overlappingNames(model.settings.savedComputers)
    return if (overlapping.isEmpty()) {
        "Point at a computer, then hold to control it. Let go before you choose another."
    } else {
        "${overlapping.joinToString(" and ")} sit close together from here. Recalibrate from your usual spot, pointing clearly at each screen."
    }
}
