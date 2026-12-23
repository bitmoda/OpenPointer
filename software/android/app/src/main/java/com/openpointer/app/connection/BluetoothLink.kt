package com.openpointer.app.connection

import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import com.openpointer.app.protocol.LinkBluetooth
import com.openpointer.app.protocol.LinkFraming
import com.openpointer.app.protocol.ProtocolCodec
import org.json.JSONObject
import java.util.UUID

interface BluetoothLinkDelegate {
    fun bluetoothDidOpen(generation: Int)
    fun bluetoothDidReceive(text: String, generation: Int)
    fun bluetoothDidFail(error: String, generation: Int)
    fun bluetoothDidClose(generation: Int)
}

@SuppressLint("MissingPermission")
class BluetoothLink(private val context: Context) {
    var delegate: BluetoothLinkDelegate? = null
    @Volatile var generation = 0
        private set
    @Volatile var confirmedComputer = false
        private set

    private val main = Handler(Looper.getMainLooper())
    private val manager = context.getSystemService(BluetoothManager::class.java)
    private var gatt: BluetoothGatt? = null
    private var command: BluetoothGattCharacteristic? = null
    private var event: BluetoothGattCharacteristic? = null
    private var computerId = ""
    private var scanning = false
    private var finished = true
    private var opened = false
    private var writing = false
    private var mtu = 23
    private val skipped = mutableSetOf<String>()
    private val incoming = mutableListOf<Byte>()
    private val outgoing = ArrayDeque<Outgoing>()
    private var sending: Outgoing? = null
    private var sendingOffset = 0
    private var scanTimeout: Runnable? = null

    private data class Outgoing(val text: String, val fast: Boolean, val data: ByteArray)

    fun connect(computerId: String) {
        disconnect(notify = false)
        generation += 1
        finished = false
        this.computerId = computerId
        skipped.clear()
        incoming.clear()
        outgoing.clear()
        sending = null
        sendingOffset = 0
        writing = false
        opened = false
        confirmedComputer = false
        mtu = 23
        startScan()
    }

    fun sendFast(text: String) = enqueue(text, true)
    fun send(text: String) = enqueue(text, false)

    fun rejectAndContinue() {
        gatt?.device?.address?.let(skipped::add)
        closeGatt()
        startScan()
    }

    fun disconnect(notify: Boolean) {
        val current = generation
        val already = finished
        finished = true
        stopScan()
        closeGatt()
        outgoing.clear()
        sending = null
        sendingOffset = 0
        writing = false
        opened = false
        if (notify && !already) delegate?.bluetoothDidClose(current)
    }

    private fun startScan() {
        val adapter = manager?.adapter
        if (adapter == null || !adapter.isEnabled) {
            fail("Turn Bluetooth on to reach the computer.")
            return
        }
        scanning = true
        val filter = ScanFilter.Builder().setServiceUuid(ParcelUuid(LinkBluetooth.service)).build()
        val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
        try {
            adapter.bluetoothLeScanner?.startScan(listOf(filter), settings, scanCallback)
        } catch (_: SecurityException) {
            fail("Allow Bluetooth so OpenPointer can reach the computer.")
            return
        }
        scanTimeout?.let(main::removeCallbacks)
        val timeout = Runnable {
            if (!opened && scanning && !finished) {
                stopScan()
                fail("Could not find the computer over Bluetooth.")
            }
        }
        scanTimeout = timeout
        main.postDelayed(timeout, 12_000)
    }

    private fun stopScan() {
        scanTimeout?.let(main::removeCallbacks)
        scanTimeout = null
        if (!scanning) return
        scanning = false
        runCatching { manager?.adapter?.bluetoothLeScanner?.stopScan(scanCallback) }
    }

    private fun closeGatt() {
        runCatching { gatt?.disconnect() }
        runCatching { gatt?.close() }
        gatt = null
        command = null
        event = null
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            if (finished || gatt != null) return
            val device = result.device ?: return
            if (device.address in skipped) return
            val record = result.scanRecord
            val serviceData = record?.getServiceData(ParcelUuid(LinkBluetooth.service))
            val name = record?.deviceName ?: device.name
            if (!LinkBluetooth.matches(computerId, serviceData, name)) return
            stopScan()
            gatt = device.connectGatt(context, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
        }

        override fun onScanFailed(errorCode: Int) {
            fail("The Bluetooth connection failed.")
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            if (finished) return
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                gatt.requestMtu(517)
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                val wasOpen = opened
                opened = false
                if (wasOpen) {
                    val current = generation
                    finished = true
                    delegate?.bluetoothDidClose(current)
                } else {
                    fail("The Bluetooth connection failed.")
                }
            }
        }

        override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS) {
                this@BluetoothLink.mtu = mtu
            }
            gatt.discoverServices()
        }

        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            val service = gatt.getService(LinkBluetooth.service)
            val commandChar = service?.getCharacteristic(LinkBluetooth.command)
            val eventChar = service?.getCharacteristic(LinkBluetooth.event)
            val identityChar = service?.getCharacteristic(LinkBluetooth.identity)
            if (commandChar == null || eventChar == null) {
                fail("The Bluetooth connection failed.")
                return
            }
            command = commandChar
            event = eventChar
            if (identityChar != null && computerId.isNotEmpty()) {
                gatt.readCharacteristic(identityChar)
            } else {
                enableEvents(gatt, eventChar)
            }
        }

        override fun onCharacteristicRead(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray,
            status: Int,
        ) {
            handleIdentity(gatt, characteristic, value, status)
        }

        @Deprecated("Deprecated in Java")
        override fun onCharacteristicRead(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic, status: Int) {
            if (Build.VERSION.SDK_INT >= 33) return
            handleIdentity(gatt, characteristic, characteristic.value, status)
        }

        override fun onDescriptorWrite(gatt: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            if (status != BluetoothGatt.GATT_SUCCESS) {
                fail("The Bluetooth connection failed.")
                return
            }
            markOpen()
        }

        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray,
        ) {
            acceptChunk(characteristic, value)
        }

        @Deprecated("Deprecated in Java")
        override fun onCharacteristicChanged(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic) {
            if (Build.VERSION.SDK_INT >= 33) return
            acceptChunk(characteristic, characteristic.value ?: return)
        }

        override fun onCharacteristicWrite(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic, status: Int) {
            writing = false
            if (status != BluetoothGatt.GATT_SUCCESS) {
                fail("The Bluetooth connection failed.")
                return
            }
            flush()
        }
    }

    private fun handleIdentity(
        gatt: BluetoothGatt,
        characteristic: BluetoothGattCharacteristic,
        value: ByteArray?,
        status: Int,
    ) {
        if (characteristic.uuid != LinkBluetooth.identity) return
        if (status != BluetoothGatt.GATT_SUCCESS) {
            fail("The Bluetooth connection failed.")
            return
        }
        val found = value?.toString(Charsets.UTF_8)?.trim().orEmpty()
        if (found.isEmpty() || (computerId.isNotEmpty() && !found.equals(computerId, ignoreCase = true))) {
            rejectAndContinue()
            return
        }
        confirmedComputer = true
        val eventChar = event
        if (eventChar == null) {
            fail("The Bluetooth connection failed.")
            return
        }
        enableEvents(gatt, eventChar)
    }

    private fun enableEvents(gatt: BluetoothGatt, eventChar: BluetoothGattCharacteristic) {
        gatt.setCharacteristicNotification(eventChar, true)
        val cccd = eventChar.getDescriptor(UUID.fromString("00002902-0000-1000-8000-00805f9b34fb"))
        if (cccd == null) {
            markOpen()
            return
        }
        if (Build.VERSION.SDK_INT >= 33) {
            gatt.writeDescriptor(cccd, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
        } else {
            @Suppress("DEPRECATION")
            cccd.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
            @Suppress("DEPRECATION")
            gatt.writeDescriptor(cccd)
        }
    }

    private fun acceptChunk(characteristic: BluetoothGattCharacteristic, chunk: ByteArray) {
        if (characteristic.uuid != LinkBluetooth.event) return
        chunk.forEach { incoming.add(it) }
        val current = generation
        while (true) {
            val text = LinkFraming.pop(incoming) ?: break
            delegate?.bluetoothDidReceive(text, current)
        }
    }

    private fun markOpen() {
        if (opened || finished) return
        opened = true
        scanTimeout?.let(main::removeCallbacks)
        delegate?.bluetoothDidOpen(generation)
        flush()
    }

    private fun enqueue(text: String, fast: Boolean) {
        if (finished) return
        if (fast && outgoing.isNotEmpty()) {
            val last = outgoing.last()
            val merged = coalesce(last.text, text)
            if (last.fast && merged != null) {
                outgoing.removeLast()
                outgoing.addLast(Outgoing(merged, true, LinkFraming.encode(merged)))
                main.post { flush() }
                return
            }
        }
        outgoing.addLast(Outgoing(text, fast, LinkFraming.encode(text)))
        main.post { flush() }
    }

    private fun flush() {
        val currentGatt = gatt ?: return
        val characteristic = command ?: return
        if (!opened || finished) return
        while (true) {
            if (writing) return
            if (sending == null) {
                sending = outgoing.removeFirstOrNull() ?: return
                sendingOffset = 0
            }
            val frame = sending ?: return
            val payloadMax = (mtu - 3).coerceAtLeast(20)
            val end = minOf(frame.data.size, sendingOffset + payloadMax)
            val chunk = frame.data.copyOfRange(sendingOffset, end)
            sendingOffset = end
            val complete = sendingOffset >= frame.data.size
            val writeType = if (frame.fast) {
                BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
            } else {
                BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            }
            val ok = write(currentGatt, characteristic, chunk, writeType)
            if (!ok) {
                sendingOffset -= chunk.size
                return
            }
            if (complete) {
                sending = null
                sendingOffset = 0
            }
            if (writeType == BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT) {
                writing = true
                return
            }
        }
    }

    private fun write(
        gatt: BluetoothGatt,
        characteristic: BluetoothGattCharacteristic,
        chunk: ByteArray,
        writeType: Int,
    ): Boolean {
        return if (Build.VERSION.SDK_INT >= 33) {
            gatt.writeCharacteristic(characteristic, chunk, writeType) == BluetoothStatusCodes.SUCCESS
        } else {
            @Suppress("DEPRECATION")
            characteristic.writeType = writeType
            @Suppress("DEPRECATION")
            characteristic.value = chunk
            @Suppress("DEPRECATION")
            gatt.writeCharacteristic(characteristic)
        }
    }

    private fun fail(message: String) {
        if (finished) return
        finished = true
        stopScan()
        closeGatt()
        delegate?.bluetoothDidFail(message, generation)
    }

    private fun coalesce(previous: String, next: String): String? {
        val earlier = motion(previous) ?: return null
        val later = motion(next) ?: return null
        if (earlier.first != later.first) return null
        return if (earlier.first == "mouse_move") {
            ProtocolCodec.mouseMove(earlier.second + later.second, earlier.third + later.third)
        } else {
            ProtocolCodec.scroll(earlier.second + later.second, earlier.third + later.third)
        }
    }

    private fun motion(text: String): Triple<String, Double, Double>? {
        val json = runCatching { JSONObject(text) }.getOrNull() ?: return null
        val kind = json.optString("type")
        if (kind != "mouse_move" && kind != "scroll") return null
        return Triple(kind, json.optDouble("dx"), json.optDouble("dy"))
    }
}
