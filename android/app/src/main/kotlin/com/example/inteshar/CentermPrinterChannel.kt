package com.example.inteshar

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Parcel
import android.util.Log
import com.iposprinter.iposprinterservice.IPosPrinterCallback
import com.iposprinter.iposprinterservice.IPosPrinterService
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * The built-in thermal head on ROVOO MTHD-M1 terminals, driven natively with **raw ESC/POS** — the same bytes a
 * Sunmi head gets, so a Rovo receipt matches a Sunmi one exactly.
 *
 * PROD-079 (8 Dec 2026): the fleet has two firmwares. Android 13 units print through the Centerm print service
 * (`com.centerm.printerservice`, action `aidl.com.centerm.IPrinterService`, `sendEscPrintCommand` at binder
 * transaction 76 — measured with dexdump on such a unit). The newer Android 12 batch binds to that service but
 * refuses the print, every time. So a print now tries every route we know, in order, and remembers the one that
 * worked:
 *
 *  1. **Centerm, with this firmware's own numbers.** The transaction codes and descriptor are read at run time
 *     from the vendor's own `…IPrinterService$Stub` class (`createPackageContext(…, CONTEXT_INCLUDE_CODE)`), and
 *     from the class named by the binder's real descriptor when that differs. Falls back to 2/76 — exactly the
 *     old behaviour — when the classes cannot be read.
 *  2. **The maker's iPosPrinter service** (MHT «M1 SDK Document»): `com.iposprinter.iposprinterservice`,
 *     `sendUserCMDData` (ESC/POS) then `printerPerformPrint`, waiting for the service to confirm the job.
 *
 * When every route refuses, the error names each route and its reason; the Dart side reports it to the server
 * (`/api/logs/client`) and can still fall back to the vendor print app. A route refusing a transaction prints
 * nothing, so moving to the next route cannot double-print a voucher.
 */
class CentermPrinterChannel(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "inteshar/centerm_printer"

        private const val CENTERM_PACKAGE = "com.centerm.printerservice"
        private const val CENTERM_ACTION = "aidl.com.centerm.IPrinterService"

        /** What `Parcel.writeInterfaceToken` must carry, or the binder rejects the call (SecurityException). */
        private const val DESCRIPTOR = "com.centerm.printerservice.IPrinterService"

        // Measured on an Android 13 unit (dexdump of IPrinterService$Stub). The fallback when the vendor classes
        // cannot be read. (IPrint$Stub numbers sendEscPrintCommand as 74 — a different interface, not this binder.)
        private const val TX_OPEN = 2
        private const val TX_SEND_ESC_PRINT_COMMAND = 76

        private const val IPOS_PACKAGE = "com.iposprinter.iposprinterservice"
        private const val IPOS_ACTION = "com.iposprinter.iposprinterservice.IPosPrintService"
        private const val IPOS_READY = 0 // getPrinterStatus: 0 ready, 1 paper out, 2 too hot, 3 busy, 4 error
        private const val IPOS_FEED_LINES = 2
        private const val IPOS_DONE_WAIT_MS = 20000L

        /** Feed the vendor parser in slices (logos + QR raster make a receipt large). */
        private const val CHUNK = 4096

        /** The first print of a session can race a cold bind. A print is worth waiting for. */
        private const val BIND_WAIT_MS = 12000L

        private const val TAG = "IntesharCenterm"
    }

    private enum class Route(val label: String) { CENTERM("centerm"), IPOS("ipos") }

    private data class Codes(val descriptor: String, val open: Int?, val esc: Int, val source: String)

    private val main = Handler(Looper.getMainLooper())

    /** The route that printed last; tried first next time. */
    @Volatile private var preferred: Route? = null

    private val centerm = Binding(CENTERM_ACTION, CENTERM_PACKAGE)
    private val ipos = Binding(IPOS_ACTION, IPOS_PACKAGE)

    /** This firmware's numbers for the Centerm service, read once. */
    private val centermCodes: Codes by lazy {
        resolve("$DESCRIPTOR\$Stub", DESCRIPTOR, TX_OPEN, TX_SEND_ESC_PRINT_COMMAND)
            ?: Codes(DESCRIPTOR, TX_OPEN, TX_SEND_ESC_PRINT_COMMAND, "measured on Android 13")
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> result.success(isAvailable())

            "printRaw" -> {
                val data = call.argument<ByteArray>("bytes")
                if (data == null) {
                    result.error("ARG", "bytes missing", null)
                    return
                }
                if (!isAvailable()) {
                    result.error("UNSUPPORTED", "No built-in print service on this device", null)
                    return
                }
                if (installed(CENTERM_PACKAGE)) centerm.bind()
                if (installed(IPOS_PACKAGE)) ipos.bind()
                Thread {
                    try {
                        val route = printAny(data)
                        main.post { result.success(route) }
                    } catch (e: Exception) {
                        // Logged unconditionally: release builds strip Dart's debugPrint, and a print failing on a
                        // voucher that is ALREADY SOLD is precisely when the reason has to be recoverable.
                        Log.e(TAG, "print failed, " + data.size + " bytes", e)
                        main.post { result.error("PRINT_FAIL", e.message ?: e.toString(), null) }
                    }
                }.start()
            }

            else -> result.notImplemented()
        }
    }

    /** True where any built-in print service we can drive is installed. */
    private fun isAvailable(): Boolean = installed(CENTERM_PACKAGE) || installed(IPOS_PACKAGE)

    private fun installed(pkg: String): Boolean = try {
        context.packageManager.getPackageInfo(pkg, 0)
        true
    } catch (e: Exception) {
        false
    }

    private fun printAny(bytes: ByteArray): String {
        val order = preferred?.let { p -> listOf(p) + Route.values().filter { it != p } } ?: Route.values().toList()
        val errors = mutableListOf<String>()
        for (route in order) {
            try {
                when (route) {
                    Route.CENTERM -> {
                        if (!installed(CENTERM_PACKAGE)) { errors += "centerm: not installed"; continue }
                        printCenterm(bytes)
                    }
                    Route.IPOS -> {
                        if (!installed(IPOS_PACKAGE)) { errors += "ipos: not installed"; continue }
                        printIpos(bytes)
                    }
                }
                if (preferred != route) Log.i(TAG, "printing through route ${route.label} from now on")
                preferred = route
                return route.label
            } catch (e: Exception) {
                Log.e(TAG, "route ${route.label} failed", e)
                errors += "${route.label}: ${e.javaClass.simpleName}: ${e.message}"
            }
        }
        throw IOException("No built-in route printed — " + errors.joinToString(" | "))
    }

    // ── Route 1: Centerm ─────────────────────────────────────────────────────────────────────────────────

    private fun printCenterm(bytes: ByteArray) {
        val service = centerm.await()
        val real = try { service.interfaceDescriptor } catch (e: Exception) { null }
        var codes = centermCodes
        if (real != null && real != codes.descriptor) {
            // A firmware whose service answers to another interface: its own Stub, if it has the method.
            codes = resolve("$real\$Stub", real, codes.open, null) ?: codes.copy(descriptor = real, source = "descriptor only")
        }
        Log.i(TAG, "centerm: printing " + bytes.size + " bytes with $codes")
        // open() is idempotent in practice and the service is normally already open; a refusal here is not fatal.
        codes.open?.let { op ->
            try { transact(service, codes.descriptor, op, null) } catch (_: Exception) {}
        }
        var offset = 0
        while (offset < bytes.size) {
            val end = minOf(offset + CHUNK, bytes.size)
            val ok = transact(service, codes.descriptor, codes.esc, bytes.copyOfRange(offset, end))
            if (!ok) throw IOException("Printer service rejected the ESC/POS transaction (descriptor ${codes.descriptor}, code ${codes.esc}, ${codes.source}, chunk at $offset)")
            offset = end
        }
    }

    /** False when the service refuses the transaction code; throws the vendor's own exception otherwise. */
    private fun transact(service: IBinder, descriptor: String, code: Int, bytes: ByteArray?): Boolean {
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        try {
            data.writeInterfaceToken(descriptor)
            if (bytes != null) data.writeByteArray(bytes)
            if (!service.transact(code, data, reply, 0)) return false
            // Surfaces a vendor-side error as an exception rather than a voucher believed printed.
            reply.readException()
            return true
        } finally {
            data.recycle()
            reply.recycle()
        }
    }

    /** Reads the vendor's own AIDL numbers. Null when the class or its print method is not there. */
    private fun resolve(stubClass: String, defaultDescriptor: String, defaultOpen: Int?, defaultEsc: Int?): Codes? {
        return try {
            val loader = context.createPackageContext(
                CENTERM_PACKAGE, Context.CONTEXT_INCLUDE_CODE or Context.CONTEXT_IGNORE_SECURITY
            ).classLoader
            val stub = loader.loadClass(stubClass)
            fun tx(name: String): Int? = try {
                stub.getDeclaredField("TRANSACTION_$name").apply { isAccessible = true }.getInt(null)
            } catch (_: Throwable) { null }
            val descriptor = try {
                stub.getDeclaredField("DESCRIPTOR").apply { isAccessible = true }.get(null) as? String
            } catch (_: Throwable) { null } ?: defaultDescriptor
            val esc = tx("sendEscPrintCommand") ?: defaultEsc ?: return null
            Codes(descriptor, tx("open") ?: defaultOpen, esc, "read from $stubClass").also { Log.i(TAG, "resolved $it") }
        } catch (e: Throwable) {
            Log.w(TAG, "cannot read $stubClass: $e")
            null
        }
    }

    // ── Route 2: iPosPrinter (the maker's documented service) ────────────────────────────────────────────

    private fun printIpos(bytes: ByteArray) {
        val svc = IPosPrinterService.Stub.asInterface(ipos.await())
        val status = svc.printerStatus
        if (status != IPOS_READY) throw IOException("iPosPrinter status $status (1 paper out, 2 too hot, 3 busy, 4 error)")
        val quiet = object : IPosPrinterCallback.Stub() {
            override fun onRunResult(isSuccess: Boolean) {}
            override fun onReturnString(result: String?) {}
        }
        val done = CountDownLatch(1)
        val ok = AtomicBoolean(false)
        val last = object : IPosPrinterCallback.Stub() {
            override fun onRunResult(isSuccess: Boolean) { ok.set(isSuccess); done.countDown() }
            override fun onReturnString(result: String?) {}
        }
        svc.printerInit(quiet)
        var offset = 0
        while (offset < bytes.size) {
            val end = minOf(offset + CHUNK, bytes.size)
            svc.sendUserCMDData(bytes.copyOfRange(offset, end), quiet)
            offset = end
        }
        svc.printerPerformPrint(IPOS_FEED_LINES, last)
        if (!done.await(IPOS_DONE_WAIT_MS, TimeUnit.MILLISECONDS)) {
            throw IOException("iPosPrinter did not confirm the print within ${IPOS_DONE_WAIT_MS / 1000} s")
        }
        if (!ok.get()) throw IOException("iPosPrinter reported the print failed")
    }

    // ── Binding ──────────────────────────────────────────────────────────────────────────────────────────

    /** One bound vendor service. The service only starts because of our bind, so the first print may wait. */
    private inner class Binding(private val action: String, private val pkg: String) {
        private val lock = Any()
        private var binder: IBinder? = null
        private var requested = false

        private val connection = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
                synchronized(lock) { binder = service }
            }

            override fun onServiceDisconnected(name: ComponentName?) {
                synchronized(lock) { binder = null }
            }
        }

        fun bind() {
            synchronized(lock) {
                if (requested && binder != null) return
                requested = true
            }
            try {
                if (!context.bindService(Intent(action).setPackage(pkg), connection, Context.BIND_AUTO_CREATE)) {
                    synchronized(lock) { requested = false }
                }
            } catch (e: Exception) {
                synchronized(lock) { requested = false }
            }
        }

        fun await(): IBinder {
            var waited = 0L
            while (waited < BIND_WAIT_MS) {
                synchronized(lock) { binder }?.let { return it }
                Thread.sleep(100)
                waited += 100
            }
            throw IOException("$pkg did not bind")
        }

        fun dispose() {
            synchronized(lock) {
                if (!requested) return
                requested = false
                binder = null
            }
            try {
                context.unbindService(connection)
            } catch (e: Exception) {
            }
        }
    }

    fun dispose() {
        centerm.dispose()
        ipos.dispose()
    }
}
