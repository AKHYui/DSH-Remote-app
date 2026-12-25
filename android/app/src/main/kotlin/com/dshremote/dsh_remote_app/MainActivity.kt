package com.dshremote.dsh_remote_app

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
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
                    "compressImage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val maxBytes = call.argument<Int>("maxBytes") ?: (2 * 1024 * 1024)
                        if (bytes == null) {
                            result.error("bad_args", "bytes required", null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            try {
                                val compressed = compressImageToJpeg(bytes, maxBytes)
                                runOnUiThread { result.success(compressed) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("compress_error", e.message, null) }
                            }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun compressImageToJpeg(bytes: ByteArray, maxBytes: Int): ByteArray {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        val rawMax = maxOf(bounds.outWidth, bounds.outHeight)
        var sample = 1
        while (rawMax / sample > 2400) {
            sample *= 2
        }
        val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sample }
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, decodeOpts)
            ?: throw IllegalArgumentException("无法解码图片")

        val base = if (decoded.hasAlpha()) {
            val flattened = Bitmap.createBitmap(decoded.width, decoded.height, Bitmap.Config.ARGB_8888)
            Canvas(flattened).apply {
                drawColor(Color.WHITE)
                drawBitmap(decoded, 0f, 0f, null)
            }
            decoded.recycle()
            flattened
        } else {
            decoded
        }

        try {
            val steps = listOf(
                2000 to 85,
                2000 to 72,
                1600 to 72,
                1600 to 60,
                1280 to 60,
                1280 to 48,
                1024 to 48,
                800 to 42,
                640 to 38,
            )
            var smallest = bytes
            for ((maxEdge, quality) in steps) {
                val longEdge = maxOf(base.width, base.height)
                val target = if (longEdge > maxEdge) {
                    val scale = maxEdge.toFloat() / longEdge
                    Bitmap.createScaledBitmap(
                        base,
                        maxOf(1, (base.width * scale).toInt()),
                        maxOf(1, (base.height * scale).toInt()),
                        true,
                    )
                } else {
                    base
                }
                val stream = ByteArrayOutputStream()
                target.compress(Bitmap.CompressFormat.JPEG, quality, stream)
                if (target !== base) {
                    target.recycle()
                }
                val out = stream.toByteArray()
                if (out.size < smallest.size) {
                    smallest = out
                }
                if (out.size <= maxBytes) {
                    return out
                }
            }
            return smallest
        } finally {
            base.recycle()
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
