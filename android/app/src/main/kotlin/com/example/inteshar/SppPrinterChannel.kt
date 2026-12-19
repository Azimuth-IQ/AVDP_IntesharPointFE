package com.example.inteshar

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID

/**
 * Bluetooth **Classic** (RFCOMM / Serial Port Profile) printing.
 *
 * Why this file exists: `flutter_blue_plus` is BLE/GATT only — there is no
 * `createRfcommSocket` anywhere in its Android source — while nearly every
 * external ESC/POS thermal printer (X-Printer X50, the terminals' internal
 * heads, generic 58 mm units) speaks Classic SPP. That mismatch, not the UI, is
 * why "connect" never worked for external printers.
 *
 * It sends the **same ESC/POS bytes** the Sunmi AIDL path sends, so the paper
 * comes out identical. No plugin, no re-rendering by a third app.
 */
class SppPrinterChannel(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "inteshar/spp_printer"

        /** The Serial Port Profile service. Fixed by the Bluetooth spec. */
        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")

        /**
         * Cheap printers have small input buffers and drop bytes when a whole
         * receipt lands at once; a chunk-and-breathe write is the standard
         * remedy (the same shape the BLE path uses, just with a bigger window).
         */
        private const val CHUNK = 256
        private const val CHUNK_PAUSE_MS = 15L
        private const val CONNECT_SETTLE_MS = 150L
        // PROD-079: how long a one-shot receipt waits before its link closes (longer for a bigger raster).
        private const val ONCE_SETTLE_MS = 1500L
        // PROD-079: how long to wait for the printer's paper-sensor answer.
        private const val PAPER_REPLY_WAIT_MS = 600L
        // PROD-101: the daily print check's «slow» way — smaller pieces, longer pauses, for printers that drop bytes.
        private const val SLOW_CHUNK = 128
        private const val SLOW_PAUSE_MS = 25L

        /**
         * PROD-100: a receipt is a picture sent as strips (GS v 0 — see receipt_raster.dart). If a link breaks after
         * part of a strip went out, the printer is still inside that picture and would read the next receipt's first
         * bytes as picture data, then print the rest as metres of random characters. Blank bytes finish the
         * unfinished strip (a short blank feed at worst; NUL is ignored outside a picture), and ESC @ resets the
         * printer before the receipt goes out again.
         *
         * PROD-124: strips are cut in white space, so one may be up to 256 rows × 48 bytes = 12,288 bytes
         * (`rasterStripMaxRows`); the blank bytes cover that.
         */
        private val RESYNC: ByteArray = ByteArray(12800) + byteArrayOf(0x1B, 0x40)
    }

    /** PROD-100: a write that broke after [sent] bytes had already gone out. */
    private class PartialWrite(val sent: Int, cause: IOException) : IOException(cause.message, cause)

    /** PROD-100: the last link broke mid-receipt — the next receipt starts with [RESYNC]. */
    @Volatile private var needsResync = false

    private val main = Handler(Looper.getMainLooper())
    private val lock = Any()
    private var socket: BluetoothSocket? = null
    private var connectedAddress: String? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(adapter()?.isEnabled == true && hasConnectPermission())

            // B-150: "absent" | "off" | "on". isEnabled needs no runtime grant, so
            // this answers before "Nearby devices" is allowed — exactly when the UI
            // has to tell "Bluetooth is off" apart from "not allowed to look".
            "adapterState" -> result.success(adapterState())

            "openBluetoothSettings" -> {
                try {
                    context.startActivity(
                        Intent(Settings.ACTION_BLUETOOTH_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }

            "bondedDevices" -> result.success(bondedDevices())

            "connect" -> {
                val address = call.argument<String>("address")
                if (address.isNullOrBlank()) {
                    result.error("ARG", "address missing", null)
                } else {
                    offMain(result) { synchronized(lock) { openSocket(address) } }
                }
            }

            "write" -> {
                val address = call.argument<String>("address")
                val bytes = call.argument<ByteArray>("bytes")
                val slow = call.argument<Boolean>("slow") == true
                if (address.isNullOrBlank() || bytes == null) {
                    result.error("ARG", "address/bytes missing", null)
                } else {
                    offMain(result) {
                        synchronized(lock) {
                            try {
                                openSocket(address)
                                writeReceipt(bytes, slow)
                            } catch (e: IOException) {
                                // PROD-094 (10 Dec): «Broken pipe» — the printer dropped the link (off, asleep, out of
                                // range) while the app kept the dead socket and failed the same way on every reprint.
                                // Close it, open a fresh link, and send once more — PROD-100: after finishing any
                                // picture the broken link left half-sent (writeReceipt adds RESYNC).
                                closeSocket()
                                openSocket(address)
                                writeReceipt(bytes, slow)
                            }
                        }
                    }
                }
            }

            // PROD-079 (10 Dec, «اسواق الرافدين»): the maker's VIRTUAL printer (the built-in head simulated over
            // Bluetooth) can drop a long-open link while Android still reports it connected — writes are then
            // accepted and go nowhere, and the app said «تمت الطباعة» with no paper. For it, every receipt gets a
            // FRESH link: connect → write → let the printer take the bytes → close (what the Printer Doctor does).
            "writeOnce" -> {
                val address = call.argument<String>("address")
                val bytes = call.argument<ByteArray>("bytes")
                val slow = call.argument<Boolean>("slow") == true
                if (address.isNullOrBlank() || bytes == null) {
                    result.error("ARG", "address/bytes missing", null)
                } else {
                    // PROD-095: answers what the paper sensor said ("ok", "near-end", "no-answer", …) for the print log.
                    offMainValue(result) {
                        synchronized(lock) {
                            closeSocket()
                            try {
                                openSocket(address)
                                writeReceipt(bytes, slow)
                                Thread.sleep(maxOf(ONCE_SETTLE_MS, bytes.size / (if (slow) 10L else 20L)))
                                checkPaper()
                            } finally {
                                closeSocket()
                            }
                        }
                    }
                }
            }

            // PROD-095 («ما طلع الوصل؟» doctor): asks the printer itself — over its current link, or a fresh one
            // closed afterwards — for its online status (DLE EOT 1) and paper sensor (DLE EOT 4). -1 = no answer.
            "status" -> {
                val address = call.argument<String>("address")
                if (address.isNullOrBlank()) {
                    result.error("ARG", "address missing", null)
                } else {
                    offMainValue(result) {
                        synchronized(lock) {
                            val out = HashMap<String, Any?>()
                            val reuse = socket != null && connectedAddress == address
                            out["reusedLink"] = reuse
                            val t0 = System.currentTimeMillis()
                            try {
                                if (!reuse) {
                                    closeSocket()
                                    openSocket(address)
                                }
                                out["linkMs"] = System.currentTimeMillis() - t0
                                out["printer"] = askStatus(0x01)
                                out["paper"] = askStatus(0x04)
                            } catch (e: Exception) {
                                out["linkError"] = e.message ?: e.toString()
                            } finally {
                                if (!reuse) closeSocket()
                            }
                            out
                        }
                    }
                }
            }

            "disconnect" -> {
                offMain(result) { synchronized(lock) { closeSocket() } }
            }

            else -> result.notImplemented()
        }
    }

    /** Close any open socket — called when the activity goes away. */
    fun dispose() {
        synchronized(lock) { closeSocket() }
    }

    // ------------------------------------------------------------------ lookup

    private fun adapter(): BluetoothAdapter? =
        (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    private fun adapterState(): String {
        val a = adapter() ?: return "absent"
        return try {
            if (a.isEnabled) "on" else "off"
        } catch (e: SecurityException) {
            "off"
        }
    }

    /** Android 12+ gates every Classic call behind a runtime permission. */
    private fun hasConnectPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED
    }

    /**
     * Every bonded Classic device, with the real `getName()` — headsets and
     * phones included. Deciding which of these is a printer is the Dart side's
     * job; this just reports what the stack knows, plus the imaging-class hint.
     */
    private fun bondedDevices(): List<Map<String, Any?>> {
        if (!hasConnectPermission()) return emptyList()
        val bonded = try {
            adapter()?.bondedDevices ?: emptySet<BluetoothDevice>()
        } catch (e: SecurityException) {
            emptySet<BluetoothDevice>()
        }
        return bonded.map { device ->
            val cls = try { device.bluetoothClass } catch (e: SecurityException) { null }
            mapOf(
                "address" to device.address,
                "name" to (try { device.name } catch (e: SecurityException) { null } ?: ""),
                // Major class IMAGING is what a printer that bothers to declare
                // itself reports. Most cheap ESC/POS units declare nothing
                // useful, so this is a hint the Dart name heuristic backs up.
                "isPrinterClass" to (cls?.majorDeviceClass == BluetoothClass.Device.Major.IMAGING),
                // PROD-104: classic, LE or both — a dual-mode printer joined over LE can be paired as classic instead.
                "type" to when (try { device.type } catch (e: SecurityException) { -1 }) {
                    BluetoothDevice.DEVICE_TYPE_CLASSIC -> "classic"
                    BluetoothDevice.DEVICE_TYPE_LE -> "le"
                    BluetoothDevice.DEVICE_TYPE_DUAL -> "dual"
                    else -> "unknown"
                },
            )
        }
    }

    // ------------------------------------------------------------------ socket

    /** Opens a socket to [address], reusing the live one when it already matches. */
    private fun openSocket(address: String) {
        val existing = socket
        if (existing != null && existing.isConnected && connectedAddress == address) return
        closeSocket()

        if (!hasConnectPermission()) throw IOException("Bluetooth permission not granted")
        val adapter = adapter() ?: throw IOException("No Bluetooth adapter")
        if (!adapter.isEnabled) throw IOException("Bluetooth is off")
        val device = adapter.getRemoteDevice(address)

        // Discovery starves the RFCOMM connect and is the usual cause of a
        // hanging pair-and-print.
        try { adapter.cancelDiscovery() } catch (e: SecurityException) { }

        var lastError: Exception? = null
        for (factory in socketFactories(device)) {
            try {
                val s = factory() ?: continue
                s.connect()
                socket = s
                connectedAddress = address
                Thread.sleep(CONNECT_SETTLE_MS)
                return
            } catch (e: Exception) {
                lastError = e
                closeSocket()
            }
        }
        throw IOException(lastError?.message ?: "Could not open a print channel to $address")
    }

    /**
     * Three ways to get an RFCOMM socket, in descending order of politeness.
     * The secure path is correct and works on most printers; the insecure one
     * covers units that never negotiate a link key; the reflection channel-1
     * call is the long-standing workaround for cheap modules whose SDP record is
     * wrong or missing — without it those printers simply never connect.
     */
    private fun socketFactories(device: BluetoothDevice): List<() -> BluetoothSocket?> = listOf(
        { device.createRfcommSocketToServiceRecord(SPP_UUID) },
        { device.createInsecureRfcommSocketToServiceRecord(SPP_UUID) },
        {
            try {
                val m = device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
                m.invoke(device, 1) as? BluetoothSocket
            } catch (e: Exception) {
                null
            }
        },
    )

    /**
     * One receipt: [RESYNC] first when the previous link broke mid-receipt (PROD-100), then [bytes]. Any break marks the
     * next receipt for a resync — even at byte 0 a socket may have taken part of a piece before failing, and an
     * unneeded resync costs only ~0.8 s and no paper.
     */
    private fun writeReceipt(bytes: ByteArray, slow: Boolean) {
        if (needsResync) {
            writeBytes(RESYNC, slow)
            needsResync = false
        }
        try {
            writeBytes(bytes, slow)
        } catch (e: PartialWrite) {
            needsResync = true
            throw e
        }
    }

    private fun writeBytes(bytes: ByteArray, slow: Boolean = false) {
        val s = socket ?: throw IOException("Printer not connected")
        val out = s.outputStream
        val chunk = if (slow) SLOW_CHUNK else CHUNK
        val pause = if (slow) SLOW_PAUSE_MS else CHUNK_PAUSE_MS
        var offset = 0
        while (offset < bytes.size) {
            val len = minOf(chunk, bytes.size - offset)
            try {
                out.write(bytes, offset, len)
                out.flush()
            } catch (e: IOException) {
                throw PartialWrite(offset, e)
            }
            offset += len
            if (offset < bytes.size) Thread.sleep(pause)
        }
        // Let the head finish before anything else touches the socket; cutting a
        // receipt short is worse than a 120 ms wait per sale.
        Thread.sleep(120)
    }

    /**
     * PROD-079: asks the printer for its paper-roll sensor (ESC/POS real-time status DLE EOT 4) and fails when it
     * answers «paper end», so a sale is not recorded as printed with nothing on paper. A printer that does not answer
     * within the wait is taken as fine — nothing changes for it.
     */
    private fun checkPaper(): String {
        if (socket == null) return "not-asked"
        val status = try {
            askStatus(0x04)
        } catch (e: IOException) {
            return "ask-failed" // any trouble asking is not a reason to fail a receipt that was sent
        }
        return when {
            status < 0 -> "no-answer"
            // Bits 5–6 (0x60) = paper end detected.
            (status and 0x60) == 0x60 -> throw IOException("Printer reports no paper")
            // Bits 2–3 (0x0C) = paper near end.
            (status and 0x0C) == 0x0C -> "near-end"
            else -> "ok"
        }
    }

    /** One ESC/POS real-time status request (DLE EOT [n]) on the open link; the reply byte, or -1 when none came. */
    private fun askStatus(n: Int): Int {
        val s = socket ?: return -2
        val input = s.inputStream
        while (input.available() > 0) input.read() // drop anything already waiting
        s.outputStream.write(byteArrayOf(0x10, 0x04, n.toByte()))
        s.outputStream.flush()
        var waited = 0L
        while (input.available() == 0 && waited < PAPER_REPLY_WAIT_MS) {
            Thread.sleep(50); waited += 50
        }
        return if (input.available() > 0) input.read() else -1
    }

    private fun closeSocket() {
        try { socket?.outputStream?.flush() } catch (e: Exception) { }
        try { socket?.close() } catch (e: Exception) { }
        socket = null
        connectedAddress = null
    }

    // ---------------------------------------------------------------- threading

    /** Runs blocking Bluetooth work off the UI thread and replies exactly once. */
    /** As [offMain], replying with what [block] returns. */
    private fun offMainValue(result: MethodChannel.Result, block: () -> Any?) {
        Thread {
            try {
                val v = block()
                main.post { result.success(v) }
            } catch (e: Exception) {
                main.post { result.error("SPP_FAIL", e.message ?: e.toString(), null) }
            }
        }.start()
    }

    private fun offMain(result: MethodChannel.Result, block: () -> Unit) {
        Thread {
            try {
                block()
                main.post { result.success(true) }
            } catch (e: Exception) {
                main.post { result.error("SPP_FAIL", e.message ?: e.toString(), null) }
            }
        }.start()
    }
}
