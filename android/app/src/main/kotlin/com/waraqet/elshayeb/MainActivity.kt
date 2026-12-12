package com.waraqet.elshayeb

import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val importer = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val appContext = applicationContext
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.waraqet.elshayeb/local_music"
        ).setMethodCallHandler { call, result ->
            if (call.method != "copyDocument") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val uri = call.argument<String>("uri")?.let(Uri::parse)
            val entry = call.argument<String>("entry")
            val extension = call.argument<String>("extension")
            if (uri?.scheme != "content" || entry == null ||
                !entry.matches(Regex("track_[A-Za-z0-9_-]+")) ||
                extension == null || extension !in setOf("mp3", "aac", "m4a", "wav")
            ) {
                result.error("invalid_document", "Invalid local audio document", null)
                return@setMethodCallHandler
            }

            importer.execute {
                try {
                    val library = File(appContext.filesDir, "qada_audio").canonicalFile
                    val folder = File(library, entry).canonicalFile
                    if (folder.parentFile != library || !folder.isDirectory) {
                        throw IOException("Invalid destination")
                    }
                    val destination = File(folder, "audio.$extension")
                    val input = appContext.contentResolver.openInputStream(uri)
                        ?: throw IOException("Audio document unavailable")
                    input.use { source ->
                        destination.outputStream().use { source.copyTo(it) }
                    }
                    runOnUiThread { result.success(null) }
                } catch (_: IOException) {
                    runOnUiThread { result.error("read_failed", "Unable to read the audio document", null) }
                } catch (_: SecurityException) {
                    runOnUiThread { result.error("access_denied", "Audio document grant expired", null) }
                }
            }
        }
    }

    override fun onDestroy() {
        importer.shutdown()
        super.onDestroy()
    }
}
