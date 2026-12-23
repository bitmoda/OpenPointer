package com.openpointer.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.openpointer.app.AppModel
import com.openpointer.app.protocol.ProtocolVersion

@Composable
fun SettingsScreen(
    model: AppModel,
    onScan: () -> Unit,
    onCalibrate: () -> Unit,
    onDone: () -> Unit,
) {
    val settings = model.settings
    model.revision
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Theme.background())
            .windowInsetsPadding(WindowInsets.safeDrawing)
            .padding(20.dp)
            .verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(18.dp),
    ) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            Text("Settings", style = ThemeFont.display(24), color = Theme.text())
            TextButton(onClick = onDone) { Text("Done", color = Theme.accent) }
        }
        SectionTitle("Computers")
        settings.savedComputers.forEach { computer ->
            MachineRow(model, computer)
        }
        TextButton(onClick = onScan) { Text("Scan to pair", color = Theme.accent) }
        TextButton(onClick = { model.connection.disconnect() }) { Text("Disconnect", color = Theme.mic) }
        Text(
            if (settings.savedComputers.size > 1) {
                "Use the arrows at the top of the remote to switch computers."
            } else {
                "Scan another computer to control more than one machine from this phone."
            },
            style = ThemeFont.body(13),
            color = Theme.secondary(),
        )

        SectionTitle("Air mouse")
        SliderRow("Sensitivity", settings.sensitivity, 0.4..3.0) { settings.setSensitivity(it) }
        SliderRow("Acceleration", settings.acceleration, 0.4..2.4) { settings.setAcceleration(it) }
        SliderRow("Smoothing", settings.smoothing, 0.0..0.72) { settings.setSmoothing(it) }
        SliderRow("Dead zone", settings.deadZone, 0.0..0.12) { settings.setDeadZone(it) }
        ToggleRow("Invert X", settings.invertX) { settings.setInvertX(it) }
        ToggleRow("Invert Y", settings.invertY) { settings.setInvertY(it) }
        Button(
            onClick = onCalibrate,
            colors = ButtonDefaults.buttonColors(containerColor = Theme.accent),
        ) { Text("Calibrate") }

        SectionTitle("About")
        Labeled("App", "OpenPointer")
        Labeled("Protocol", "v${ProtocolVersion.current}")
        Text(
            "Hold the phone like a remote, point at the screen, and move your wrist. Three-finger tap recenters the pointer.",
            style = ThemeFont.body(13),
            color = Theme.secondary(),
        )
    }
}

@Composable
private fun SectionTitle(title: String) {
    Text(title, style = ThemeFont.body(13), color = Theme.secondary())
}

@Composable
private fun Labeled(title: String, value: String) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(title, style = ThemeFont.body(16), color = Theme.text())
        Text(value, style = ThemeFont.body(16), color = Theme.secondary())
    }
}

@Composable
private fun SliderRow(title: String, value: Double, range: ClosedFloatingPointRange<Double>, onChange: (Double) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(title, color = Theme.text())
            Text("%.2f".format(value), color = Theme.secondary())
        }
        Slider(
            value = value.toFloat(),
            onValueChange = { onChange(it.toDouble()) },
            valueRange = range.start.toFloat()..range.endInclusive.toFloat(),
            colors = SliderDefaults.colors(thumbColor = Theme.accent, activeTrackColor = Theme.accent),
        )
    }
}

@Composable
private fun ToggleRow(title: String, value: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
        Text(title, color = Theme.text())
        Switch(checked = value, onCheckedChange = onChange)
    }
}
