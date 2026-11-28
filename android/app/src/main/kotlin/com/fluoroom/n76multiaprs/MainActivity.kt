package com.fluoroom.n76multiaprs

import android.content.Intent
import android.os.Build
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(BluetoothClassicPlugin())

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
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
                    )
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        ContextCompat.startForegroundService(this, intent)
                    } else {
                        startService(intent)
                    }
                    result.success(null)
                }
                "update" -> {
                    val text = call.argument<String>("text") ?: "Running"
                    val intent = BeaconForegroundService.intent(
                        this,
                        BeaconForegroundService.ACTION_UPDATE,
                        text,
                    )
                    startService(intent)
                    result.success(null)
                }
                "stop" -> {
                    stopService(Intent(this, BeaconForegroundService::class.java))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
