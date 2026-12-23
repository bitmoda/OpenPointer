package com.openpointer.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import com.openpointer.app.AppModel
import com.openpointer.app.settings.SavedComputer

@Composable
fun MachinesScreen(
    model: AppModel,
    showsClose: Boolean,
    onScan: () -> Unit,
    onClose: () -> Unit,
) {
    model.revision
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Theme.background())
            .windowInsetsPadding(WindowInsets.safeDrawing)
            .padding(20.dp)
            .verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            Text("Computers", style = ThemeFont.display(24), color = Theme.text())
            if (showsClose) {
                TextButton(onClick = onClose) { Text("Close", color = Theme.accent) }
            }
        }
        model.settings.savedComputers.forEach { computer ->
            MachineRow(model, computer, closesManager = true)
        }
        TextButton(onClick = onScan) { Text("Scan to pair", color = Theme.accent) }
        if (model.connection.state.isActive || model.connection.isSeekingConnection) {
            TextButton(onClick = { model.connection.disconnect() }) { Text("Disconnect", color = Theme.mic) }
        }
        val error = model.connection.lastError
        if (!error.isNullOrEmpty()) {
            Text(error, style = ThemeFont.body(13), color = Theme.mic)
        }
        Text(
            if (model.settings.savedComputers.size > 1) {
                "Use the arrows at the top of the remote to switch computers."
            } else {
                "Scan another computer to control more than one machine from this phone."
            },
            style = ThemeFont.body(13),
            color = Theme.secondary(),
        )
    }
}

@Composable
fun MachineRow(model: AppModel, computer: SavedComputer, closesManager: Boolean = false) {
    val active = computer.computerId == model.settings.activeComputerId
    val connected = model.connection.isConnected(computer.computerId)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable {
                if (closesManager) model.chooseComputerFromManager(computer.computerId) else model.selectComputer(computer.computerId)
            }
            .padding(vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            Modifier
                .size(10.dp)
                .clip(CircleShape)
                .background(if (connected) Theme.connected else Theme.secondary()),
        )
        Column(Modifier.weight(1f)) {
            Text(computer.name, style = ThemeFont.body(16), color = Theme.text())
            Text(machineDetail(model, computer, connected, active), style = ThemeFont.body(13), color = Theme.secondary())
        }
        if (active) Text("✓", color = Theme.accent)
        TextButton(onClick = { model.forgetComputer(computer.computerId) }) {
            Text("Forget", color = Theme.mic)
        }
    }
}

fun machineDetail(model: AppModel, computer: SavedComputer, connected: Boolean, active: Boolean): String {
    val parts = mutableListOf<String>()
    if (active) parts.add("Controlling")
    parts.add(if (connected) "Connected" else "Not connected")
    return parts.joinToString(" · ")
}
