package dev.mohammednour.aldaawaldawaa

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * نشاط audio_service نفسه، ومعه قناة تفتح نافذة الملفات على مجلد التنزيلات
 * لاختيار النسخة الاحتياطية (file_picker لا يحدد مجلد البداية عند الفتح)
 */
class MainActivity : AudioServiceActivity() {
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        DeviceChannel.register(flutterEngine, this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFromDownloads" -> pickFromDownloads(result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun pickFromDownloads(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "A file is already being picked", null)
            return
        }
        pending = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            // كل الأنواع: ملف النسخة قد يصل من تيليجرام بلا نوع zip
            type = "*/*"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                putExtra(DocumentsContract.EXTRA_INITIAL_URI, DOWNLOADS)
            }
        }
        try {
            startActivityForResult(intent, REQUEST)
        } catch (e: Exception) {
            pending = null
            result.error("no_picker", e.message, null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        // القراءة خارج الخيط الرئيسي: قد تكون النسخة كبيرة بالتسجيلات
        Thread {
            try {
                val bytes = contentResolver.openInputStream(uri)!!.use { it.readBytes() }
                runOnUiThread { result.success(bytes) }
            } catch (e: Exception) {
                runOnUiThread { result.error("read", e.message, null) }
            }
        }.start()
    }

    companion object {
        private const val CHANNEL = "al_daa_wal_dawaa/backup_files"
        private const val REQUEST = 4711

        /** مجلد التنزيلات في الذاكرة الداخلية */
        val DOWNLOADS: Uri =
            Uri.parse("content://com.android.externalstorage.documents/document/primary%3ADownload")
    }
}
