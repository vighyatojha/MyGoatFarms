package com.mygoatfarms.app

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.widget.Toast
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
     * Opens WhatsApp with the PDF at [path] for the customer [phone].
     *
     * WhatsApp opens that customer's chat directly when it accepts the
     * "jid" hint. When it doesn't (it then shows its own contact list),
     * the customer's number is already copied to the clipboard and shown
     * in a pop-up over WhatsApp, so it can be pasted into the search bar.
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
        val label = call.argument<String>("label") ?: ""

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
                clipData = ClipData.newRawUri("bill", uri)
                if (caption.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, caption)
                // Makes WhatsApp open this number's chat directly.
                putExtra("jid", "$phone@s.whatsapp.net")
                setPackage(pkg)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }

            try {
                // Copy the number first, so it is ready to paste into
                // WhatsApp's search bar if its contact list opens.
                copyNumber("+$phone")
                startActivity(intent)
                showNumberToast(label, phone)
                result.success("opened")
                return
            } catch (e: ActivityNotFoundException) {
                // Not installed — try the next package.
            }
        }

        result.success("not_installed")
    }

    private fun copyNumber(number: String) {
        try {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText("customer number", number))
        } catch (_: Exception) {
        }
    }

    /** A toast stays visible on top of WhatsApp for a few seconds. */
    private fun showNumberToast(label: String, phone: String) {
        val who = if (label.isBlank()) "" else "$label\n"
        val text = "${who}+$phone (copied)\nIf the chat list opens, paste it in the search bar."
        runOnUiThread {
            Toast.makeText(applicationContext, text, Toast.LENGTH_LONG).show()
        }
    }
}