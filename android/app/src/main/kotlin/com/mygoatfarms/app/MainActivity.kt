package com.mygoatfarms.app

import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.mygoatfarms.app/whatsapp"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "sharePdfToNumber" -> sharePdfToNumber(call, result)
                else -> result.notImplemented()
            }
        }
    }

    /**
     * Opens the WhatsApp chat of [phone] with the PDF at [path] already
     * attached. The user only taps WhatsApp's Send button.
     *
     * [phone] is digits only with country code (e.g. 919876543210).
     * Tries WhatsApp first, then WhatsApp Business.
     *
     * Replies: "opened" or "not_installed".
     */
    private fun sharePdfToNumber(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val phone = call.argument<String>("phone")
        val caption = call.argument<String>("caption") ?: ""

        if (path.isNullOrEmpty() || phone.isNullOrEmpty()) {
            result.error("bad_args", "path and phone are required", null)
            return
        }

        val file = File(path)
        if (!file.exists()) {
            result.error("no_file", "The PDF file was not found", null)
            return
        }

        val uri = try {
            FileProvider.getUriForFile(
                applicationContext,
                "${applicationContext.packageName}.whatsappfileprovider",
                file
            )
        } catch (e: IllegalArgumentException) {
            result.error("bad_file", e.message, null)
            return
        }

        for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "application/pdf"
                putExtra(Intent.EXTRA_STREAM, uri)
                if (caption.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, caption)
                // Makes WhatsApp open this number's chat directly.
                putExtra("jid", "$phone@s.whatsapp.net")
                setPackage(pkg)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }

            try {
                startActivity(intent)
                result.success("opened")
                return
            } catch (e: ActivityNotFoundException) {
                // Not installed — try the next package.
            }
        }

        result.success("not_installed")
    }
}