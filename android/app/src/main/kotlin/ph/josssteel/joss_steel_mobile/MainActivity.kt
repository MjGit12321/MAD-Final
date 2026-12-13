package ph.josssteel.joss_steel_mobile

import android.app.Activity
import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var backupBytes: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ph.josssteel/settings")
            .setMethodCallHandler { call, result ->
                if (call.method == "appInfo") {
                    @Suppress("DEPRECATION")
                    val info = packageManager.getPackageInfo(packageName, 0)
                    @Suppress("DEPRECATION")
                    val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
                    result.success(mapOf("version" to "${info.versionName}+$code"))
                } else if (call.method == "saveBackup" || call.method == "openBackup") {
                    if (pending != null) {
                        result.error("BUSY", "Finish the current file selection first.", null)
                        return@setMethodCallHandler
                    }
                    val saving = call.method == "saveBackup"
                    val bytes = call.argument<ByteArray>("bytes")
                    if (saving && bytes == null) {
                        result.error("INVALID_BACKUP", "The backup could not be prepared.", null)
                        return@setMethodCallHandler
                    }
                    val intent = Intent(if (saving) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = if (saving) "application/json" else "*/*"
                        if (saving) putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "Joss-Steel-backup.json")
                        else putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "application/octet-stream", "text/plain"))
                    }
                    pending = result
                    backupBytes = bytes
                    try {
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, if (saving) 5101 else 5102)
                    } catch (error: Exception) {
                        pending = null
                        backupBytes = null
                        result.error("FILE_PICKER", "The file picker could not be opened.", null)
                    }
                } else result.notImplemented()
            }
    }

    @Deprecated("Uses the existing Flutter activity result bridge")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 5101 && requestCode != 5102) return
        val result = pending ?: return
        val bytes = backupBytes
        pending = null
        backupBytes = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        Thread {
            try {
                val value: Any = if (requestCode == 5101) {
                    contentResolver.openOutputStream(uri, "wt")?.use { it.write(bytes ?: error("Missing backup")) }
                        ?: error("Cannot write the selected file")
                    true
                } else {
                    contentResolver.openInputStream(uri)?.use { stream ->
                        val output = java.io.ByteArrayOutputStream()
                        val buffer = ByteArray(8192)
                        while (true) {
                            val count = stream.read(buffer)
                            if (count < 0) break
                            if (output.size() + count > 50 * 1024 * 1024) error("Backup exceeds 50 MB")
                            output.write(buffer, 0, count)
                        }
                        output.toByteArray()
                    } ?: error("Cannot read the selected file")
                }
                runOnUiThread { result.success(value) }
            } catch (error: Exception) {
                runOnUiThread { result.error("BACKUP_FILE", "The backup file could not be read or saved.", null) }
            }
        }.start()
    }
}
