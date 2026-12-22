package com.dshremote.dsh_remote_app

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dsh_remote/pdf")
            .setMethodCallHandler { call, result ->
                if (call.method == "renderPdf") {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null) {
                        result.error("bad_args", "bytes required", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val pages = renderPdfPages(bytes)
                            runOnUiThread { result.success(pages) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("pdf_error", e.message, null) }
                        }
                    }.start()
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dsh_remote/app")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getVersion" -> {
                        try {
                            val info = packageManager.getPackageInfo(packageName, 0)
                            result.success(info.versionName ?: "0.3.0")
                        } catch (e: Exception) {
                            result.success("0.3.0")
                        }
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.error("bad_args", "url required", null)
                        } else {
                            try {
                                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                                startActivity(intent)
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("open_error", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun renderPdfPages(bytes: ByteArray): List<ByteArray> {
        val temp = File.createTempFile("dsh_preview_", ".pdf", cacheDir)
        try {
            temp.writeBytes(bytes)
            val pfd = ParcelFileDescriptor.open(temp, ParcelFileDescriptor.MODE_READ_ONLY)
            pfd.use { fd ->
                PdfRenderer(fd).use { renderer ->
                    val count = minOf(renderer.pageCount, 30)
                    val out = ArrayList<ByteArray>(count)
                    for (i in 0 until count) {
                        renderer.openPage(i).use { page ->
                            val targetWidth = 1280
                            val scale = targetWidth.toFloat() / maxOf(1, page.width)
                            val targetHeight = maxOf(1, (page.height * scale).toInt())
                            val bmp = Bitmap.createBitmap(targetWidth, targetHeight, Bitmap.Config.ARGB_8888)
                            Canvas(bmp).drawColor(Color.WHITE)
                            page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            val stream = ByteArrayOutputStream()
                            bmp.compress(Bitmap.CompressFormat.PNG, 90, stream)
                            bmp.recycle()
                            out.add(stream.toByteArray())
                        }
                    }
                    return out
                }
            }
        } finally {
            temp.delete()
        }
    }
}
