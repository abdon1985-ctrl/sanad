package org.sanad.sanad_app

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import com.chaquo.python.Python
import com.chaquo.python.android.AndroidPlatform
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "org.sanad/engine"
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val prefsName = "sanad_config"

    private fun ensurePythonStarted(): Python {
        if (!Python.isStarted()) {
            Python.start(AndroidPlatform(applicationContext))
        }
        return Python.getInstance()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "init" -> {
                        executor.execute {
                            try {
                                val py = ensurePythonStarted()
                                val dataDir = File(filesDir, "sanad_data")
                                if (!dataDir.exists()) dataDir.mkdirs()
                                val mod = py.getModule("sanad_mobile_engine")
                                val json = mod.callAttr("init_engine", dataDir.absolutePath).toString()
                                mainHandler.post { result.success(json) }
                            } catch (e: Throwable) {
                                mainHandler.post {
                                    result.error("PYTHON_INIT_ERROR", e.message ?: e.toString(), e.stackTraceToString())
                                }
                            }
                        }
                    }

                    "call" -> {
                        val action = call.argument<String>("action") ?: ""
                        val payloadJson = call.argument<String>("payload") ?: "{}"
                        executor.execute {
                            try {
                                val py = ensurePythonStarted()
                                val mod = py.getModule("sanad_mobile_engine")
                                val json = mod.callAttr("call_engine", action, payloadJson).toString()
                                mainHandler.post { result.success(json) }
                            } catch (e: Throwable) {
                                mainHandler.post {
                                    result.error("PYTHON_CALL_ERROR", e.message ?: e.toString(), e.stackTraceToString())
                                }
                            }
                        }
                    }

                    "getConfig" -> {
                        val prefs = getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                        result.success(
                            mapOf(
                                "mode" to (prefs.getString("mode", "local") ?: "local"),
                                "serverUrl" to (prefs.getString("serverUrl", "http://10.0.2.2:8000") ?: "http://10.0.2.2:8000"),
                                "apiKey" to (prefs.getString("apiKey", "dev-key-change-me") ?: "dev-key-change-me"),
                            )
                        )
                    }

                    "saveConfig" -> {
                        val prefs = getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                        prefs.edit()
                            .putString("mode", call.argument<String>("mode") ?: "local")
                            .putString("serverUrl", call.argument<String>("serverUrl") ?: "")
                            .putString("apiKey", call.argument<String>("apiKey") ?: "")
                            .apply()
                        result.success(true)
                    }

                    "shareText" -> {
                        val text = call.argument<String>("text") ?: ""
                        val subject = call.argument<String>("subject") ?: "ledger.jsonl"
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_SUBJECT, subject)
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        startActivity(Intent.createChooser(intent, "مشاركة سجل سند"))
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        executor.shutdown()
        super.onDestroy()
    }
}
