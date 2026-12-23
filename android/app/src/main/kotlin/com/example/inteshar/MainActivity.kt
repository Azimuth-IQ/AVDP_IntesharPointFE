package com.example.inteshar

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.os.BatteryManager
import android.os.Build
import android.os.IBinder
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import woyou.aidlservice.jiuiv5.ICallback
import woyou.aidlservice.jiuiv5.IWoyouService

class MainActivity : FlutterActivity() {
    private val channelName = "inteshar/sunmi_printer"
    private val rovoChannelName = "inteshar/rovo_printer"
    // Rovo/BLD devices print via an ACTION_SEND intent to their built-in print service
    // (text / file-path / image / pdf) — not Bluetooth, not ESC/POS.
    private val rovoPackage = "com.bld.settings.print"
    private var woyouService: IWoyouService? = null
    private var bindRequested = false

    // PROD-095: the Sunmi head announces its state by broadcast (paper out, cover open, overheating…). The last one
    // heard goes into the «ما طلع الوصل؟» doctor report.
    @Volatile private var sunmiState: String? = null
    @Volatile private var sunmiStateAt: Long = 0L
    private var sunmiReceiver: BroadcastReceiver? = null

    private fun listenSunmiState() {
        if (!isSunmi() || sunmiReceiver != null) return
        val names = listOf(
            "INIT_ACTION", "FIRMWARE_UPDATING_ACITON", "NORMAL_ACTION", "ERROR_ACTION", "OUT_OF_PAPER_ACTION",
            "OVER_HEATING_ACITON", "NORMAL_HEATING_ACITON", "COVER_OPEN_ACTION", "COVER_ERROR_ACTION",
            "KNIFE_ERROR_1_ACTION", "KNIFE_ERROR_2_ACTION", "PRINTER_NON_EXISTENT_ACITON", "BLACKLABEL_NON_EXISTENT_ACITON"
        )
        val filter = IntentFilter()
        for (prefix in listOf("woyou.aidlservice.jiuv5.", "woyou.aidlservice.jiuiv5.")) {
            for (n in names) filter.addAction(prefix + n)
        }
        val r = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                sunmiState = intent?.action?.substringAfterLast('.')
                sunmiStateAt = System.currentTimeMillis()
            }
        }
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                registerReceiver(r, filter, Context.RECEIVER_EXPORTED)
            } else {
                @Suppress("UnspecifiedRegisterReceiverFlag")
                registerReceiver(r, filter)
            }
            sunmiReceiver = r
        } catch (e: Exception) {
        }
    }

    // CR-06 transports. Both send the SAME ESC/POS bytes the Sunmi AIDL path
    // sends — unlike the Rovo intent below, which hands the content to another
    // app and lets it re-render. Neither touches flutter_blue_plus (BLE/GATT);
    // SPP is a different radio protocol on a different socket.
    private var sppPrinter: SppPrinterChannel? = null
    private var centermPrinter: CentermPrinterChannel? = null

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
            woyouService = IWoyouService.Stub.asInterface(service)
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            woyouService = null
            bindRequested = false // PROD-094: ask again on the next print
        }
    }

    // No-op callback: completion is reported back via the MethodChannel result
    // once the (synchronous) AIDL calls return; per-job status isn't needed here.
    private val noop = object : ICallback.Stub() {
        override fun onRunResult(isSuccess: Boolean) {}
        override fun onReturnString(result: String?) {}
        override fun onRaiseException(code: Int, msg: String?) {}
        override fun onPrintResult(code: Int, msg: String?) {}
    }

    private fun isSunmi(): Boolean = Build.MANUFACTURER.equals("SUNMI", ignoreCase = true)

    private fun bindPrinter() {
        if (bindRequested || !isSunmi()) return
        bindRequested = true
        val intent = Intent().apply {
            setPackage("woyou.aidlservice.jiuiv5")
            action = "woyou.aidlservice.jiuiv5.IWoyouService"
        }
        try {
            // PROD-094: bindService answers false (no exception) when Android refuses — the request then never
            // happened, so it must be asked again on the next print instead of waiting forever.
            if (!bindService(intent, connection, Context.BIND_AUTO_CREATE)) bindRequested = false
        } catch (e: Exception) {
            bindRequested = false
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bindPrinter()
        listenSunmiState()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAvailable" -> result.success(isSunmi())
                    // PROD-095: for the «ما طلع الوصل؟» doctor report.
                    "status" -> result.success(
                        hashMapOf(
                            "bound" to (woyouService != null),
                            "state" to sunmiState,
                            "stateAgoS" to (if (sunmiStateAt == 0L) null else (System.currentTimeMillis() - sunmiStateAt) / 1000)
                        )
                    )
                    "printRaw" -> {
                        val data = call.argument<ByteArray>("bytes")
                        if (data == null) {
                            result.error("ARG", "bytes missing", null)
                            return@setMethodCallHandler
                        }
                        if (!isSunmi()) {
                            result.error("UNSUPPORTED", "Not a Sunmi device", null)
                            return@setMethodCallHandler
                        }
                        if (woyouService == null) bindPrinter()
                        Thread {
                            try {
                                // The bind is async; give onServiceConnected a moment.
                                var svc = woyouService
                                var waited = 0
                                while (svc == null && waited < 5000) {
                                    if (waited == 1500 && woyouService == null) runOnUiThread { bindPrinter() } // PROD-094: one re-ask
                                    Thread.sleep(100)
                                    waited += 100
                                    svc = woyouService
                                }
                                if (svc == null) {
                                    runOnUiThread { result.error("NO_SERVICE", "Printer service not bound", null) }
                                } else {
                                    svc.printerInit(noop)
                                    svc.sendRAWData(data, noop)
                                    svc.lineWrap(3, noop)
                                    runOnUiThread { result.success(true) }
                                }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("PRINT_FAIL", e.message, null) }
                            }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, rovoChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAvailable" -> result.success(rovoAvailable())
                    "printText" -> {
                        val text = call.argument<String>("text")
                        if (text == null) {
                            result.error("ARG", "text missing", null)
                        } else {
                            try {
                                sendToRovo(text, "text/plain")
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("PRINT_FAIL", e.message, null)
                            }
                        }
                    }
                    "printImage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null) {
                            result.error("ARG", "bytes missing", null)
                        } else {
                            try {
                                // The print service reads a FILE path, so persist the PNG to the
                                // app's external files dir (world-readable on the Rovo's Android)
                                // and hand it that absolute path.
                                val dir = getExternalFilesDir(null) ?: cacheDir
                                val f = java.io.File(dir, "inteshar_receipt.png")
                                f.writeBytes(bytes)
                                sendToRovo(f.absolutePath, "image/*")
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("PRINT_FAIL", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        val spp = SppPrinterChannel(applicationContext)
        sppPrinter = spp
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SppPrinterChannel.CHANNEL)
            .setMethodCallHandler(spp)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UsbPrinterChannel.CHANNEL)
            .setMethodCallHandler(UsbPrinterChannel(applicationContext))

        // PROD-104: the device's state for the print check — a weak battery or a hot unit prints faint or not at all,
        // and two units of one model can run different system builds and print-service versions.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "inteshar/device_info")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "printerContext" -> try {
                        result.success(printerContext())
                    } catch (e: Exception) {
                        result.success(hashMapOf("error" to "${e.javaClass.simpleName}: ${e.message}"))
                    }
                    // PROD-143: free space for an app update — the smaller of the folder the update file is saved in
                    // and the app partition the installer unpacks into (one partition on most phones). Null if unknown.
                    "freeBytes" -> try {
                        val folder = applicationContext.getExternalFilesDir(null) ?: applicationContext.filesDir
                        val data = android.os.Environment.getDataDirectory()
                        result.success(minOf(android.os.StatFs(folder.path).availableBytes,
                                android.os.StatFs(data.path).availableBytes))
                    } catch (e: Exception) {
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Centerm/Rovo built-in head: raw ESC/POS over the vendor AIDL, the
        // direct counterpart of the Sunmi path above.
        val centerm = CentermPrinterChannel(applicationContext)
        centermPrinter = centerm
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CentermPrinterChannel.CHANNEL)
            .setMethodCallHandler(centerm)
    }

    private val printPackages = listOf(
        "com.centerm.printerservice",
        "com.iposprinter.iposprinterservice",
        "com.bld.settings.print",
        "woyou.aidlservice.jiuiv5",
    )

    /** PROD-104: battery, charging, temperature, system build and the print services' versions. */
    private fun printerContext(): HashMap<String, Any?> {
        val out = HashMap<String, Any?>()
        val bm = getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        val level = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
        if (level != null && level in 0..100) out["battery"] = level
        // The sticky battery broadcast: registering with no receiver only reads its last value.
        val sticky = try { registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) } catch (e: Exception) { null }
        if (sticky != null) {
            val status = sticky.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
            out["charging"] = status == BatteryManager.BATTERY_STATUS_CHARGING || status == BatteryManager.BATTERY_STATUS_FULL
            out["plugged"] = sticky.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0
            val tenths = sticky.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
            if (tenths != Int.MIN_VALUE) out["batteryTempC"] = tenths / 10.0
        }
        out["build"] = Build.DISPLAY
        out["incremental"] = Build.VERSION.INCREMENTAL
        val pkgs = HashMap<String, String>()
        for (p in printPackages) {
            try {
                val info = packageManager.getPackageInfo(p, 0)
                val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else @Suppress("DEPRECATION") info.versionCode.toLong()
                pkgs[p] = "${info.versionName} ($code)"
            } catch (e: Exception) {
            }
        }
        out["printServices"] = pkgs
        return out
    }

    // True if the built-in Rovo/BLD print service is installed on this device.
    private fun rovoAvailable(): Boolean = try {
        packageManager.getPackageInfo(rovoPackage, 0)
        true
    } catch (e: Exception) {
        false
    }

    // Hands [content] (plain text, or an absolute file path for image/pdf/etc.) to the
    // built-in print service via ACTION_SEND, exactly per the device's print-intent guide.
    private fun sendToRovo(content: String, mime: String) {
        val intent = Intent().apply {
            action = Intent.ACTION_SEND
            setPackage(rovoPackage)
            putExtra(Intent.EXTRA_TEXT, content)
            type = mime
        }
        startActivity(intent)
    }

    override fun onDestroy() {
        sunmiReceiver?.let { try { unregisterReceiver(it) } catch (e: Exception) { } }
        sunmiReceiver = null
        sppPrinter?.dispose()
        sppPrinter = null
        centermPrinter?.dispose()
        centermPrinter = null
        if (bindRequested) {
            try {
                unbindService(connection)
            } catch (e: Exception) {
            }
            bindRequested = false
        }
        super.onDestroy()
    }
}
