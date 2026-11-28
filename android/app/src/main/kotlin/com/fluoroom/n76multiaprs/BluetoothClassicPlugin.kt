package com.fluoroom.n76multiaprs

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Android RFCOMM/Serial Port Profile bridge for the radio control link.
 *
 * The radio accepts an insecure (null-authentication) RFCOMM socket. Its SDP
 * record sometimes advertises a channel that the firmware then refuses, so a
 * fixed channel scan is used as a fallback. This mirrors the approach used by
 * HTCommander (Apache-2.0).
 */
class BluetoothClassicPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    companion object {
        private const val TAG = "N76BtClassic"
        private const val METHOD_CHANNEL = "n76/classic"
        private const val EVENT_CHANNEL = "n76/classic/events"
        private val SPP_UUID: UUID =
            UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
        private val lastGoodChannel = ConcurrentHashMap<String, Int>()
    }

    private lateinit var context: Context
    private val mainHandler = Handler(Looper.getMainLooper())
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    @Volatile
    private var connection: RfcommConnection? = null
    private val connectionLock = Any()
    @Volatile
    private var connectGeneration = 0
    @Volatile
    private var detached = false
    private var receiver: BroadcastReceiver? = null
    private var discovering = false
    private val writeExecutor = Executors.newSingleThreadExecutor()
    private val writeWatchdog: ScheduledExecutorService =
        Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "n76-rfcomm-write-watchdog").apply { isDaemon = true }
        }

    private val adapter: BluetoothAdapter?
        get() = (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methodChannel = MethodChannel(binding.binaryMessenger, METHOD_CHANNEL)
        methodChannel?.setMethodCallHandler(this)
        eventChannel = EventChannel(binding.binaryMessenger, EVENT_CHANNEL)
        eventChannel?.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        detached = true
        synchronized(connectionLock) {
            connectGeneration++
            connection?.close()
            connection = null
        }
        stopDiscovery()
        methodChannel?.setMethodCallHandler(null)
        eventChannel?.setStreamHandler(null)
        methodChannel = null
        eventChannel = null
        eventSink = null
        writeExecutor.shutdownNow()
        writeWatchdog.shutdownNow()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> result.success(adapter != null)
            "bondedDevices" -> result.success(bondedDevices())
            "startDiscovery" -> result.success(startDiscovery())
            "stopDiscovery" -> {
                stopDiscovery()
                result.success(true)
            }
            "connect" -> connect(call.argument<String>("address"), result)
            "disconnect" -> {
                synchronized(connectionLock) {
                    connectGeneration++
                    connection?.close()
                    connection = null
                }
                result.success(true)
            }
            "write" -> write(call.argument<ByteArray>("bytes"), result)
            "pair" -> pair(call.argument<String>("address"), result)
            else -> result.notImplemented()
        }
    }

    private fun hasConnectPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.BLUETOOTH_CONNECT,
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun hasScanPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.BLUETOOTH_SCAN,
        ) == PackageManager.PERMISSION_GRANTED
    }

    @SuppressLint("MissingPermission")
    private fun bondedDevices(): List<Map<String, Any?>> {
        if (!hasConnectPermission()) return emptyList()
        val bonded = try {
            adapter?.bondedDevices
        } catch (error: SecurityException) {
            Log.w(TAG, "bondedDevices permission error", error)
            null
        } ?: return emptyList()
        return bonded.map { device ->
            mapOf(
                "id" to device.address,
                "name" to (device.name ?: device.address),
                "paired" to true,
                "rssi" to 0,
            )
        }
    }

    @SuppressLint("MissingPermission")
    private fun startDiscovery(): Boolean {
        val adapter = adapter ?: return false
        if (!hasScanPermission() || !hasConnectPermission()) return false
        if (discovering) return true
        // A previous discovery can finish without stopDiscovery() being called
        // (the system broadcast only flips `discovering`).  Always unregister
        // the old receiver before installing a new one.
        stopDiscovery()
        val filter = IntentFilter().apply {
            addAction(BluetoothDevice.ACTION_FOUND)
            addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
        }
        receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                when (intent?.action) {
                    BluetoothDevice.ACTION_FOUND -> {
                        val device: BluetoothDevice? =
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                intent.getParcelableExtra(
                                    BluetoothDevice.EXTRA_DEVICE,
                                    BluetoothDevice::class.java,
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                            }
                        if (device != null) emitDevice(device)
                    }
                    BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> {
                        discovering = false
                    }
                }
            }
        }
        try {
            ContextCompat.registerReceiver(
                context,
                receiver,
                filter,
                ContextCompat.RECEIVER_EXPORTED,
            )
            discovering = adapter.startDiscovery()
        } catch (error: SecurityException) {
            Log.w(TAG, "Discovery permission error", error)
            discovering = false
            stopDiscovery()
        }
        return discovering
    }

    private fun stopDiscovery() {
        try {
            if (adapter?.isDiscovering == true) adapter?.cancelDiscovery()
        } catch (_: SecurityException) {
        }
        receiver?.let {
            try {
                context.unregisterReceiver(it)
            } catch (_: IllegalArgumentException) {
            }
        }
        receiver = null
        discovering = false
    }

    @SuppressLint("MissingPermission")
    private fun emitDevice(device: BluetoothDevice) {
        val name = try {
            device.name
        } catch (_: SecurityException) {
            null
        }
        val bonded = try {
            device.bondState == BluetoothDevice.BOND_BONDED
        } catch (_: SecurityException) {
            false
        }
        val payload = mapOf(
            "id" to device.address,
            "name" to (name ?: device.address),
            "paired" to bonded,
            "rssi" to 0,
        )
        postEvent(mapOf("type" to "device", "device" to payload))
    }

    @SuppressLint("MissingPermission")
    private fun pair(address: String?, result: MethodChannel.Result) {
        if (address == null) {
            result.error("INVALID_ARGS", "Missing address", null)
            return
        }
        if (!hasConnectPermission()) {
            result.error("PERMISSION", "BLUETOOTH_CONNECT is not granted", null)
            return
        }
        try {
            val device = adapter?.getRemoteDevice(normalizeAddress(address))
            if (device == null) {
                result.error("NO_ADAPTER", "Bluetooth is not available", null)
                return
            }
            val started = device.createBond()
            result.success(started)
        } catch (error: Exception) {
            result.error("PAIR_FAILED", error.message, null)
        }
    }

    private fun connect(address: String?, result: MethodChannel.Result) {
        if (address == null) {
            result.error("INVALID_ARGS", "Missing address", null)
            return
        }
        if (!hasConnectPermission()) {
            result.error("PERMISSION", "BLUETOOTH_CONNECT is not granted", null)
            return
        }
        val adapter = adapter
        if (adapter == null) {
            result.error("NO_ADAPTER", "Bluetooth is not available", null)
            return
        }
        val generation = synchronized(connectionLock) {
            connectGeneration++
            connection?.close()
            connection = null
            connectGeneration
        }

        Thread {
            var socket: BluetoothSocket? = null
            try {
                try {
                    if (hasScanPermission()) adapter.cancelDiscovery()
                } catch (_: SecurityException) {
                }
                val device = adapter.getRemoteDevice(normalizeAddress(address))
                socket = openSocket(device)
                val rfcomm = RfcommConnection(device.address, socket)
                if (!rfcomm.startReading()) {
                    throw IOException("Could not open the RFCOMM input stream")
                }
                synchronized(connectionLock) {
                    if (detached || generation != connectGeneration) {
                        rfcomm.close()
                        throw IOException("Connection cancelled")
                    }
                    connection = rfcomm
                }
                postState("connected", device.address)
                mainHandler.post { result.success(true) }
            } catch (error: Exception) {
                try {
                    socket?.close()
                } catch (_: IOException) {
                }
                val message =
                    "${error.javaClass.simpleName}: ${error.message ?: "RFCOMM connect failed"}"
                Log.w(TAG, "connect failed: $message")
                postState("error", address, message)
                mainHandler.post { result.error("CONNECT_FAILED", message, null) }
            }
        }.start()
    }

    /**
     * The radio accepts an insecure socket. Try the SDP record first, then the
     * fixed channels that the firmware has been observed to accept.
     */
    @SuppressLint("MissingPermission")
    private fun openSocket(device: BluetoothDevice): BluetoothSocket {
        var lastError: Exception? = null
        fun attempt(label: String, factory: () -> BluetoothSocket): BluetoothSocket? {
            var candidate: BluetoothSocket? = null
            return try {
                candidate = factory()
                candidate.connect()
                Log.i(TAG, "RFCOMM connected via $label")
                candidate
            } catch (error: Exception) {
                lastError = error
                Log.w(TAG, "RFCOMM $label failed: ${error.message}")
                try {
                    candidate?.close()
                } catch (_: IOException) {
                }
                Thread.sleep(200)
                null
            }
        }

        val cached = lastGoodChannel[device.address]
        if (cached != null) {
            attempt("cached-ch$cached") {
                val method = device.javaClass.getMethod(
                    "createInsecureRfcommSocket",
                    Int::class.javaPrimitiveType,
                )
                method.invoke(device, cached) as BluetoothSocket
            }?.let {
                lastGoodChannel[device.address] = cached
                return it
            }
        }

        attempt("insecure-sdp") {
            device.createInsecureRfcommSocketToServiceRecord(SPP_UUID)
        }?.let {
            return it
        }
        attempt("secure-sdp") {
            device.createRfcommSocketToServiceRecord(SPP_UUID)
        }?.let {
            return it
        }

        for (channel in 1..12) {
            if (channel == cached) continue
            val socket = attempt("insecure-ch$channel") {
                val method = device.javaClass.getMethod(
                    "createInsecureRfcommSocket",
                    Int::class.javaPrimitiveType,
                )
                method.invoke(device, channel) as BluetoothSocket
            }
            if (socket != null) {
                lastGoodChannel[device.address] = channel
                return socket
            }
        }
        throw lastError ?: IOException("RFCOMM connect failed")
    }

    private fun write(bytes: ByteArray?, result: MethodChannel.Result) {
        val connection = connection
        if (connection == null || bytes == null) {
            result.error("NOT_CONNECTED", "Radio link is not connected", null)
            return
        }
        writeExecutor.execute {
            val ok = connection.write(bytes)
            mainHandler.post {
                if (ok) {
                    result.success(true)
                } else {
                    result.error("WRITE_FAILED", "RFCOMM write failed", null)
                }
            }
        }
    }

    private fun postState(state: String, address: String, message: String? = null) {
        val payload = HashMap<String, Any?>()
        payload["type"] = "state"
        payload["state"] = state
        payload["address"] = address
        if (message != null) payload["message"] = message
        postEvent(payload)
    }

    private fun postEvent(payload: Map<String, Any?>) {
        mainHandler.post { eventSink?.success(payload) }
    }

    private fun normalizeAddress(address: String): String =
        address.uppercase().replace('-', ':')

    private inner class RfcommConnection(
        private val address: String,
        private val socket: BluetoothSocket,
    ) {
        @Volatile
        private var closed = false
        private val writeLock = Any()
        private var readThread: Thread? = null

        fun startReading(): Boolean {
            val input = try {
                socket.inputStream
            } catch (_: IOException) {
                close()
                return false
            }
            readThread = Thread {
                val buffer = ByteArray(4096)
                while (!closed) {
                    val count = try {
                        input.read(buffer)
                    } catch (_: IOException) {
                        break
                    }
                    if (count < 0) break
                    if (count > 0) {
                        postEvent(
                            mapOf(
                                "type" to "data",
                                "bytes" to buffer.copyOf(count),
                            ),
                        )
                    }
                }
                close()
            }.apply {
                isDaemon = true
                name = "n76-rfcomm-reader"
                start()
            }
            return true
        }

        fun write(bytes: ByteArray): Boolean {
            if (closed) return false
            val finished = AtomicBoolean(false)
            val watchdog = writeWatchdog.schedule({
                if (!finished.get()) {
                    Log.w(TAG, "RFCOMM write timed out; closing socket")
                    close()
                }
            }, 4, TimeUnit.SECONDS)
            var ok = false
            try {
                synchronized(writeLock) {
                    if (!closed) {
                        socket.outputStream.write(bytes)
                        socket.outputStream.flush()
                        ok = true
                    }
                }
            } catch (_: IOException) {
                // Do not leave Dart believing a dead socket is still usable.
                ok = false
            } finally {
                finished.set(true)
                watchdog.cancel(false)
            }
            if (!ok) close()
            return ok
        }

        fun close() {
            if (closed) return
            closed = true
            synchronized(connectionLock) {
                if (connection === this) connection = null
            }
            try {
                socket.close()
            } catch (_: IOException) {
            }
            postState("disconnected", address)
        }
    }
}
