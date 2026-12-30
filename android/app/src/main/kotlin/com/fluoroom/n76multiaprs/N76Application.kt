package com.fluoroom.n76multiaprs

import android.app.Application
import android.content.Intent
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * Owns the process-wide FlutterEngine so the Dart beacon controller keeps
 * running after MainActivity is destroyed (task swiped away / Close all apps).
 */
class N76Application : Application() {
    lateinit var flutterEngine: FlutterEngine
        private set

    override fun onCreate() {
        super.onCreate()
        val engine = FlutterEngine(this)
        flutterEngine = engine

        engine.plugins.add(BluetoothClassicPlugin())
        MethodChannel(
            engine.dartExecutor.binaryMessenger,
            "n76/service",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val text = call.argument<String>("text")
                        ?: "Multi-beacon running"
                    val intent = BeaconForegroundService.intent(
                        this,
                        BeaconForegroundService.ACTION_START,
                        text,
                        call.argument<Boolean>("location") ?: false,
                    )
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            ContextCompat.startForegroundService(this, intent)
                        } else {
                            startService(intent)
                        }
                        result.success(null)
                    } catch (error: Exception) {
                        Log.e("N76Main", "Could not start beacon service", error)
                        result.error("SERVICE_START_FAILED", error.message, null)
                    }
                }
                "update" -> {
                    val text = call.argument<String>("text") ?: "Running"
                    val intent = BeaconForegroundService.intent(
                        this,
                        BeaconForegroundService.ACTION_UPDATE,
                        text,
                        call.argument<Boolean>("location") ?: false,
                    )
                    try {
                        startService(intent)
                        result.success(null)
                    } catch (error: Exception) {
                        Log.e("N76Main", "Could not update beacon service", error)
                        result.error("SERVICE_UPDATE_FAILED", error.message, null)
                    }
                }
                "isRunning" -> result.success(BeaconForegroundService.running)
                "stop" -> {
                    try {
                        stopService(Intent(this, BeaconForegroundService::class.java))
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("SERVICE_STOP_FAILED", error.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault(),
        )
    }
}
