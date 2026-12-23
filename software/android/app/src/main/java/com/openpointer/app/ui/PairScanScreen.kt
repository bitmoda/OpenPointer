package com.openpointer.app.ui

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import com.google.mlkit.vision.barcode.BarcodeScannerOptions
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import com.openpointer.app.AppModel
import com.openpointer.app.connection.ConnectionState
import com.openpointer.app.protocol.PairingTicket
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

@Composable
fun PairScanScreen(
    model: AppModel,
    showsClose: Boolean,
    onClose: () -> Unit,
    onPaired: () -> Unit = onClose,
) {
    val context = LocalContext.current
    var denied by remember { mutableStateOf(false) }
    var started by remember { mutableStateOf(false) }
    var locked by remember { mutableStateOf(false) }
    var pairing by remember { mutableStateOf(false) }
    var finishedPairing by remember { mutableStateOf(false) }
    var rescan by remember { mutableIntStateOf(0) }
    var message by remember { mutableStateOf("Point the camera at the code in OpenPointer Companion.") }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        denied = !granted
        started = granted
    }

    LaunchedEffect(Unit) {
        if (model.connection.pairConnectCompleted) {
            finishedPairing = true
            onPaired()
            return@LaunchedEffect
        }
        model.connection.beginPairScan()
        model.connection.clearError()
        val granted = ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            started = true
        } else {
            permission.launch(Manifest.permission.CAMERA)
        }
    }

    val state = model.connection.state
    val paired = model.connection.pairConnectCompleted
    model.revision
    LaunchedEffect(state, pairing, locked, paired) {
        if (paired || (state is ConnectionState.Connected && pairing)) {
            if (!finishedPairing) {
                finishedPairing = true
                onPaired()
            }
            return@LaunchedEffect
        }
        when (state) {
            ConnectionState.Disconnected, is ConnectionState.Reconnecting -> if (locked) {
                locked = false
                pairing = false
                message = "Point the camera at the code in OpenPointer Companion."
            }
            else -> Unit
        }
    }

    Box(Modifier.fillMaxSize().background(Theme.background())) {
        if (denied) {
            Column(
                Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing).padding(28.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Spacer(Modifier.weight(1f))
                Text(
                    "Allow camera access to scan the pairing code.",
                    style = ThemeFont.body(16),
                    color = Theme.text(),
                    textAlign = TextAlign.Center,
                )
                Spacer(Modifier.padding(8.dp))
                Button(
                    onClick = {
                        context.startActivity(
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)),
                        )
                    },
                    colors = ButtonDefaults.buttonColors(containerColor = Theme.accent),
                ) { Text("Open Settings") }
                Spacer(Modifier.weight(1f))
            }
        } else if (started) {
            PairCamera(rescan = rescan) { value ->
                if (locked) return@PairCamera
                val ticket = PairingTicket.parse(value)
                if (ticket == null) {
                    message = "That is not an OpenPointer pairing code."
                    return@PairCamera
                }
                locked = true
                pairing = true
                message = "Connecting…"
                model.haptics.tick()
                model.connection.connect(ticket)
            }
        }

        if (!denied) {
            Box(
                Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .background(Theme.scanPlate())
                    .windowInsetsPadding(WindowInsets.safeDrawing)
                    .padding(horizontal = 8.dp, vertical = 4.dp),
            ) {
                if (showsClose) {
                    TextButton(onClick = onClose, modifier = Modifier.align(Alignment.CenterStart)) {
                        Text("Close", color = Theme.accent)
                    }
                }
                Text(
                    "Scan to pair",
                    style = ThemeFont.body(16),
                    color = Theme.text(),
                    modifier = Modifier.align(Alignment.Center),
                )
            }
            Column(
                Modifier
                    .align(Alignment.BottomCenter)
                    .windowInsetsPadding(WindowInsets.navigationBars)
                    .padding(16.dp)
                    .fillMaxWidth()
                    .background(Theme.scanPlate(), RoundedCornerShape(18.dp))
                    .border(0.8.dp, Theme.hairline(), RoundedCornerShape(18.dp))
                    .padding(16.dp),
            ) {
                Text(message, style = ThemeFont.body(15), color = Theme.text())
                val error = model.connection.lastError
                if (!error.isNullOrEmpty()) {
                    Text(error, style = ThemeFont.body(13), color = Theme.mic)
                }
                if (!locked && error != null) {
                    TextButton(onClick = {
                        model.connection.clearError()
                        rescan += 1
                        message = "Point the camera at the code in OpenPointer Companion."
                    }) { Text("Scan again", color = Theme.accent) }
                }
            }
        }
    }
}

@Composable
private fun PairCamera(rescan: Int, onCode: (String) -> Unit) {
    val lifecycleOwner = LocalLifecycleOwner.current
    val executor = remember { Executors.newSingleThreadExecutor() }
    val released = remember { AtomicBoolean(false) }
    val providerRef = remember { AtomicReference<ProcessCameraProvider?>(null) }
    val scannerRef = remember { AtomicReference<com.google.mlkit.vision.barcode.BarcodeScanner?>(null) }
    var seen by remember(rescan) { mutableStateOf<String?>(null) }
    fun releaseCamera() {
        released.set(true)
        providerRef.getAndSet(null)?.unbindAll()
        scannerRef.getAndSet(null)?.close()
    }
    DisposableEffect(Unit) {
        released.set(false)
        onDispose {
            releaseCamera()
            executor.shutdown()
        }
    }
    AndroidView(
        modifier = Modifier.fillMaxSize(),
        factory = { ctx ->
            PreviewView(ctx).also { previewView ->
                previewView.implementationMode = PreviewView.ImplementationMode.COMPATIBLE
                val providerFuture = ProcessCameraProvider.getInstance(ctx)
                providerFuture.addListener({
                    if (released.get()) return@addListener
                    val provider = providerFuture.get()
                    if (released.get()) {
                        provider.unbindAll()
                        return@addListener
                    }
                    val preview = Preview.Builder().build().also { it.surfaceProvider = previewView.surfaceProvider }
                    val analysis = ImageAnalysis.Builder()
                        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                        .build()
                    val scanner = BarcodeScanning.getClient(
                        BarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build(),
                    )
                    scannerRef.getAndSet(scanner)?.close()
                    analysis.setAnalyzer(executor) { imageProxy ->
                        val media = imageProxy.image
                        if (media == null) {
                            imageProxy.close()
                            return@setAnalyzer
                        }
                        val image = InputImage.fromMediaImage(media, imageProxy.imageInfo.rotationDegrees)
                        scanner.process(image)
                            .addOnSuccessListener { barcodes ->
                                val value = barcodes.firstOrNull()?.rawValue
                                if (!value.isNullOrEmpty() && value != seen) {
                                    seen = value
                                    previewView.post { onCode(value) }
                                }
                            }
                            .addOnCompleteListener { imageProxy.close() }
                    }
                    provider.unbindAll()
                    provider.bindToLifecycle(lifecycleOwner, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis)
                    providerRef.set(provider)
                    if (released.get()) {
                        provider.unbindAll()
                    }
                }, ContextCompat.getMainExecutor(ctx))
            }
        },
        onRelease = { releaseCamera() },
    )
}
