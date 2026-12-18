package dev.midigames.key_games

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private var pendingPack: MethodChannel.Result? = null
    private var maxPackBytes = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Kids play on the MIDI keyboard, which does not count as touching the
        // screen, so keep the screen on while the game is open.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "key_games/song_files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "libraryDirectory" -> result.success(noBackupFilesDir.resolve("songs").path)
                    "cleanupDirectory" -> {
                        val directory = getExternalFilesDir(null)
                        if (directory == null) result.error("storage", "Cleanup export storage is unavailable.", null)
                        else result.success(directory.path)
                    }
                    "pickSongPack" -> {
                        if (pendingPack != null) {
                            result.error("busy", "A file picker is already open.", null)
                        } else {
                            pickPack(result, call.arguments as? Int ?: 0)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun pickPack(result: MethodChannel.Result, maxBytes: Int) {
        maxPackBytes = maxBytes
        pendingPack = result
        val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain", "application/octet-stream"))
        }
        try {
            startActivityForResult(picker, PICK_SONG_PACK)
        } catch (_: ActivityNotFoundException) {
            pendingPack = null
            result.error("picker", "The system file picker is unavailable.", null)
        }
    }

    @Deprecated("Used by Android's Storage Access Framework picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK_SONG_PACK) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pendingPack ?: return
        pendingPack = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        val limit = maxPackBytes
        Thread {
            try {
                val contents = contentResolver.openInputStream(uri)?.use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        if (output.size() + read > limit) {
                            throw IllegalArgumentException("This song pack is too large.")
                        }
                        output.write(buffer, 0, read)
                    }
                    output.toByteArray()
                } ?: throw IllegalArgumentException("The selected file could not be read.")
                runOnUiThread { result.success(contents) }
            } catch (error: Exception) {
                runOnUiThread { result.error("read", error.message ?: "Could not read that file.", null) }
            }
        }.start()
    }

    companion object {
        private const val PICK_SONG_PACK = 7112
    }
}
