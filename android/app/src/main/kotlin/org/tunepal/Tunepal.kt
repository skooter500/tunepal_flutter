package org.tunepal

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import androidx.core.content.IntentCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Named as in the original app, as home screen icons are lost if an update changes it
class Tunepal : FlutterActivity() {
    private val microphoneRequest = 1
    private var pending: MethodChannel.Result? = null

    // ABC files, as bytes or text, that arrive before Dart is listening
    private var files: MethodChannel? = null
    private val waiting = mutableListOf<Any>()
    private var listening = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Not again when Android recreates the activity, or reopens it from Recents
        val reopened = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !reopened) receive(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receive(intent)
    }

    private fun receive(intent: Intent) {
        val uri = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
            else -> return
        }
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        Thread {
            val file: Any = uri?.let { read(it) } ?: text ?: ""
            runOnUiThread {
                if (listening) files?.invokeMethod("opened", file) else waiting.add(file)
            }
        }.start()
    }

    private fun read(uri: Uri): ByteArray? {
        // Only what another app hands over, never a path to our own files
        if (uri.scheme != "content") return null
        val limit = 20 * 1024 * 1024
        return try {
            contentResolver.openInputStream(uri)?.use { input ->
                val out = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(64 * 1024)
                while (out.size() < limit) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    out.write(buffer, 0, count)
                }
                out.toByteArray()
            }
        } catch (e: Exception) {
            null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        listenForFiles(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.tunepal/audio")
            .setMethodCallHandler { call, result ->
                if (call.method == "keepAwake") {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                    result.success(null)
                } else if (call.method != "requestMicrophone") {
                    result.notImplemented()
                } else if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                    result.success(true)
                } else {
                    pending?.success(false)
                    pending = result
                    requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), microphoneRequest)
                }
            }
    }

    private fun listenForFiles(flutterEngine: FlutterEngine) {
        files = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.tunepal/files").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "ready") {
                    listening = true
                    result.success(waiting.toList())
                    waiting.clear()
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == microphoneRequest) {
            pending?.success(results.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pending = null
        }
    }
}
