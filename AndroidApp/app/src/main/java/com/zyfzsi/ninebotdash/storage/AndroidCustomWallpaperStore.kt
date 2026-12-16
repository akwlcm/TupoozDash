// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.storage

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import com.zyfzsi.ninebotdash.core.telemetry.CustomWallpaperConfig
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import org.json.JSONObject

/**
 * Decoded, EXIF-rotated, alpha-flattened, EXIF-stripped static wallpaper image.
 */
data class SanitizedWallpaperResult(
    val bitmap: Bitmap,
    val jpegBytes: ByteArray,
    val luminance: Double,
    val width: Int,
    val height: Int
)

/**
 * Thread-safe per-theme app-private storage & image sanitization pipeline for static custom wallpapers.
 *
 * Each opted-in theme (`theme.capabilities.supportsCustomWallpaper`) stores its own sanitized
 * `<theme_id>.jpg` under `filesDir/custom_wallpapers/` (max long edge `1600 px`, EXIF rotated
 * including Android 8.0/8.1 API 26–27 support, transparent pixels flattened onto pure black, EXIF
 * metadata stripped) alongside per-theme framing & readability config in `configs.json`.
 */
class AndroidCustomWallpaperStore private constructor(
    private val baseDir: File
) {
    constructor(context: Context) : this(File(context.applicationContext.filesDir, "custom_wallpapers"))

    private val lock = Any()
    private val configsFile = File(baseDir, "configs.json")
    private val cachedConfigs = HashMap<String, CustomWallpaperConfig>()

    init {
        baseDir.mkdirs()
        cachedConfigs.putAll(readConfigsFile(configsFile))
    }

    private fun safeStem(themeId: String): String = themeId.replace('/', '_').replace("..", "_")

    fun imageFile(themeId: String): File = File(baseDir, "${safeStem(themeId)}.jpg")

    fun imageFile(theme: DashboardTheme): File = imageFile(theme.rawValue)

    fun configFor(themeId: String): CustomWallpaperConfig = synchronized(lock) {
        (cachedConfigs[themeId] ?: CustomWallpaperConfig()).clamped()
    }

    fun configFor(theme: DashboardTheme): CustomWallpaperConfig = configFor(theme.rawValue)

    fun allConfigsById(): Map<String, CustomWallpaperConfig> = synchronized(lock) {
        cachedConfigs.mapValues { it.value.clamped() }
    }

    fun allConfigs(): Map<DashboardTheme, CustomWallpaperConfig> {
        val snapshot = synchronized(lock) { HashMap(cachedConfigs) }
        val result = LinkedHashMap<DashboardTheme, CustomWallpaperConfig>()
        for (theme in DashboardTheme.entries) {
            if (theme.capabilities.supportsCustomWallpaper) {
                snapshot[theme.rawValue]?.let { result[theme] = it.clamped() }
            }
        }
        return result
    }

    fun hasImage(themeId: String, supportsCustomWallpaper: Boolean): Boolean {
        if (!supportsCustomWallpaper) return false
        val f = imageFile(themeId)
        return f.isFile && f.length() > 0L
    }

    fun hasImage(theme: DashboardTheme): Boolean =
        hasImage(theme.rawValue, theme.capabilities.supportsCustomWallpaper)

    fun themesWithImage(): Set<DashboardTheme> {
        val out = LinkedHashSet<DashboardTheme>()
        for (theme in DashboardTheme.entries) {
            if (hasImage(theme)) out.add(theme)
        }
        return out
    }

    fun loadBitmap(themeId: String, supportsCustomWallpaper: Boolean): Bitmap? {
        if (!supportsCustomWallpaper) return null
        val file = imageFile(themeId)
        if (!file.isFile || file.length() <= 0L) return null
        return runCatching {
            val opts = BitmapFactory.Options().apply {
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            BitmapFactory.decodeFile(file.absolutePath, opts)
        }.getOrNull()
    }

    /** Decodes the saved sanitized JPEG for [theme] from private storage (call off main & render threads). */
    fun loadBitmap(theme: DashboardTheme): Bitmap? =
        loadBitmap(theme.rawValue, theme.capabilities.supportsCustomWallpaper)

    fun saveImportedUri(
        context: Context,
        uri: Uri,
        themeId: String,
        supportsCustomWallpaper: Boolean
    ): Result<Pair<Bitmap, CustomWallpaperConfig>> {
        if (!supportsCustomWallpaper) {
            return Result.failure(IllegalArgumentException("当前主题未声明支持自定义静态壁纸"))
        }
        val rawBytes = runCatching {
            readBoundedBytes(context, uri, MAX_RAW_IMPORT_BYTES)
        }.getOrElse { err ->
            return Result.failure(IllegalArgumentException(err.message ?: "无法读取所选图片"))
        }
        return saveImportedBytes(rawBytes, themeId, supportsCustomWallpaper)
    }

    fun saveImportedUri(
        context: Context,
        uri: Uri,
        theme: DashboardTheme
    ): Result<Pair<Bitmap, CustomWallpaperConfig>> =
        saveImportedUri(context, uri, theme.rawValue, theme.capabilities.supportsCustomWallpaper)

    fun saveImportedBytes(
        rawBytes: ByteArray,
        themeId: String,
        supportsCustomWallpaper: Boolean
    ): Result<Pair<Bitmap, CustomWallpaperConfig>> {
        if (!supportsCustomWallpaper) {
            return Result.failure(IllegalArgumentException("当前主题未声明支持自定义静态壁纸"))
        }
        val sanitized = sanitizeAndAnalyze(rawBytes).getOrElse { return Result.failure(it) }
        baseDir.mkdirs()
        val dst = imageFile(themeId)
        val tmp = File(baseDir, "${safeStem(themeId)}.jpg.tmp")
        val writeOk = runCatching {
            tmp.writeBytes(sanitized.jpegBytes)
            if (dst.exists()) dst.delete()
            if (!tmp.renameTo(dst)) {
                tmp.copyTo(dst, overwrite = true)
                tmp.delete()
            }
        }.isSuccess
        if (!writeOk) {
            tmp.delete()
            return Result.failure(IllegalStateException("壁纸保存失败，请检查手机存储空间"))
        }

        val updatedConfig = synchronized(lock) {
            val prev = cachedConfigs[themeId] ?: CustomWallpaperConfig()
            val next = CustomWallpaperConfig(
                isEnabled = true,
                zoom = 1.0,
                offsetX = 0.0,
                offsetY = 0.0,
                dimStrength = prev.dimStrength,
                dynamicRidingVeil = prev.dynamicRidingVeil,
                imageLuminance = sanitized.luminance,
                revision = prev.revision + 1
            ).clamped()
            cachedConfigs[themeId] = next
            writeConfigsFile(cachedConfigs, configsFile)
            next
        }
        return Result.success(sanitized.bitmap to updatedConfig)
    }

    fun saveImportedBytes(
        rawBytes: ByteArray,
        theme: DashboardTheme
    ): Result<Pair<Bitmap, CustomWallpaperConfig>> =
        saveImportedBytes(rawBytes, theme.rawValue, theme.capabilities.supportsCustomWallpaper)

    fun updateConfig(config: CustomWallpaperConfig, themeId: String, supportsCustomWallpaper: Boolean): CustomWallpaperConfig {
        if (!supportsCustomWallpaper) {
            return CustomWallpaperConfig(isEnabled = false)
        }
        baseDir.mkdirs()
        return synchronized(lock) {
            val prevRev = cachedConfigs[themeId]?.revision ?: 0
            val clamped = config.clamped()
            val next = clamped.copy(revision = max(prevRev + 1, clamped.revision))
            cachedConfigs[themeId] = next
            writeConfigsFile(cachedConfigs, configsFile)
            next
        }
    }

    fun updateConfig(config: CustomWallpaperConfig, theme: DashboardTheme): CustomWallpaperConfig =
        updateConfig(config, theme.rawValue, theme.capabilities.supportsCustomWallpaper)

    fun clearWallpaper(themeId: String) {
        runCatching { imageFile(themeId).delete() }
        synchronized(lock) {
            cachedConfigs.remove(themeId)
            writeConfigsFile(cachedConfigs, configsFile)
        }
    }

    fun clearWallpaper(theme: DashboardTheme) = clearWallpaper(theme.rawValue)

    companion object {
        const val MAX_PIXEL_DIMENSION = 1600
        const val MIN_PIXEL_DIMENSION = 16
        const val JPEG_QUALITY = 90
        const val MAX_RAW_IMPORT_BYTES = 40 * 1024 * 1024

        fun forTesting(dir: File): AndroidCustomWallpaperStore = AndroidCustomWallpaperStore(dir)

        private fun readBoundedBytes(context: Context, uri: Uri, maxBytes: Int): ByteArray {
            val resolver = context.contentResolver
            val stream = resolver.openInputStream(uri)
                ?: throw IllegalArgumentException("无法打开所选图片，请重新选择")
            stream.use { input ->
                val out = ByteArrayOutputStream(65_536)
                val buf = ByteArray(16_384)
                var total = 0
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    total += n
                    if (total > maxBytes) {
                        throw IllegalArgumentException("所选图片体积超过 40 MB，请选择常规静态照片")
                    }
                    out.write(buf, 0, n)
                }
                if (total == 0) {
                    throw IllegalArgumentException("所选图片为空，请重新选择")
                }
                return out.toByteArray()
            }
        }

        /**
         * Decodes raw image bytes with full EXIF orientation handling (API 28+ `ImageDecoder` and
         * API 26–27 `BitmapFactory` + `ExifInterface`), caps longest edge to [maxDimension],
         * flattens alpha onto opaque pure black, computes Rec.709 mean luminance, and encodes
         * an EXIF-free baseline JPEG.
         */
        fun sanitizeAndAnalyze(
            rawBytes: ByteArray,
            maxDimension: Int = MAX_PIXEL_DIMENSION
        ): Result<SanitizedWallpaperResult> {
            if (rawBytes.isEmpty()) {
                return Result.failure(IllegalArgumentException("所选图片为空，请重新选择"))
            }
            val cappedMax = max(64, maxDimension)
            val decoded = runCatching {
                decodeOrientedBounded(rawBytes, cappedMax)
            }.getOrElse {
                return Result.failure(IllegalArgumentException("无法解码所选图片，请选择 JPG / PNG / WebP / HEIC 静态照片"))
            } ?: return Result.failure(IllegalArgumentException("无法解码所选图片，请选择 JPG / PNG / WebP / HEIC 静态照片"))

            if (decoded.width < MIN_PIXEL_DIMENSION || decoded.height < MIN_PIXEL_DIMENSION) {
                decoded.recycle()
                return Result.failure(IllegalArgumentException("图片尺寸过小，请选择更清晰的照片"))
            }

            // Flatten onto opaque black ARGB_8888 canvas so transparent PNG/WebP never produce artifacts.
            val flattened = Bitmap.createBitmap(decoded.width, decoded.height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(flattened)
            canvas.drawColor(Color.BLACK)
            canvas.drawBitmap(decoded, 0f, 0f, null)
            if (decoded !== flattened) {
                decoded.recycle()
            }

            val luminance = computeMeanLuminance(flattened)

            val jpegStream = ByteArrayOutputStream(131_072)
            val ok = flattened.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, jpegStream)
            if (!ok) {
                flattened.recycle()
                return Result.failure(IllegalStateException("壁纸编码失败，请重试"))
            }

            return Result.success(
                SanitizedWallpaperResult(
                    bitmap = flattened,
                    jpegBytes = jpegStream.toByteArray(),
                    luminance = luminance,
                    width = flattened.width,
                    height = flattened.height
                )
            )
        }

        private fun decodeOrientedBounded(rawBytes: ByteArray, maxDimension: Int): Bitmap? {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val src = ImageDecoder.createSource(ByteBuffer.wrap(rawBytes))
                return ImageDecoder.decodeBitmap(src) { decoder, info, _ ->
                    decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                    decoder.isMutableRequired = false
                    val srcW = info.size.width
                    val srcH = info.size.height
                    val longest = max(srcW, srcH)
                    if (longest > maxDimension && srcW > 0 && srcH > 0) {
                        val scale = maxDimension.toDouble() / longest.toDouble()
                        val targetW = max(1, (srcW * scale).roundToInt())
                        val targetH = max(1, (srcH * scale).roundToInt())
                        decoder.setTargetSize(targetW, targetH)
                    }
                }
            }

            // API 26–27 fallback: bounded BitmapFactory decode + explicit ExifInterface orientation transform.
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, bounds)
            val rawW = bounds.outWidth
            val rawH = bounds.outHeight
            if (rawW <= 0 || rawH <= 0) return null

            var sample = 1
            while (max(rawW / sample, rawH / sample) > maxDimension * 2) {
                sample *= 2
            }
            val decodeOpts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            var bmp = BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, decodeOpts) ?: return null

            val orientation = runCatching {
                ExifInterface(ByteArrayInputStream(rawBytes))
                    .getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
            }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)

            val matrix = exifMatrix(orientation)
            val postW = if (orientation == ExifInterface.ORIENTATION_ROTATE_90 ||
                orientation == ExifInterface.ORIENTATION_ROTATE_270 ||
                orientation == ExifInterface.ORIENTATION_TRANSPOSE ||
                orientation == ExifInterface.ORIENTATION_TRANSVERSE
            ) bmp.height else bmp.width
            val postH = if (postW == bmp.height) bmp.width else bmp.height
            val longest = max(postW, postH)
            if (longest > maxDimension) {
                val scale = maxDimension.toFloat() / longest.toFloat()
                matrix.postScale(scale, scale)
            }
            if (!matrix.isIdentity) {
                val transformed = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true)
                if (transformed !== bmp) {
                    bmp.recycle()
                }
                bmp = transformed
            }
            return bmp
        }

        internal fun exifMatrix(orientation: Int): Matrix {
            val m = Matrix()
            when (orientation) {
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.setScale(-1f, 1f)
                ExifInterface.ORIENTATION_ROTATE_180 -> m.setRotate(180f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> {
                    m.setRotate(180f)
                    m.postScale(-1f, 1f)
                }
                ExifInterface.ORIENTATION_TRANSPOSE -> {
                    m.setRotate(90f)
                    m.postScale(-1f, 1f)
                }
                ExifInterface.ORIENTATION_ROTATE_90 -> m.setRotate(90f)
                ExifInterface.ORIENTATION_TRANSVERSE -> {
                    m.setRotate(-90f)
                    m.postScale(-1f, 1f)
                }
                ExifInterface.ORIENTATION_ROTATE_270 -> m.setRotate(-90f)
            }
            return m
        }

        /** Computes average Rec.709 perceived luminance `[0, 1]` via a fast 32×32 downsample. */
        fun computeMeanLuminance(bitmap: Bitmap): Double {
            val sampleSize = 32
            val scaled = Bitmap.createScaledBitmap(bitmap, sampleSize, sampleSize, true)
            val pixels = IntArray(sampleSize * sampleSize)
            scaled.getPixels(pixels, 0, sampleSize, 0, 0, sampleSize, sampleSize)
            if (scaled !== bitmap) {
                scaled.recycle()
            }
            var sum = 0.0
            for (argb in pixels) {
                val r = ((argb shr 16) and 0xFF) / 255.0
                val g = ((argb shr 8) and 0xFF) / 255.0
                val b = (argb and 0xFF) / 255.0
                sum += 0.2126 * r + 0.7152 * g + 0.0722 * b
            }
            return (sum / pixels.size.toDouble()).coerceIn(0.0, 1.0)
        }

        private fun readConfigsFile(file: File): Map<String, CustomWallpaperConfig> {
            if (!file.isFile) return emptyMap()
            return runCatching {
                val root = JSONObject(file.readText(Charsets.UTF_8))
                val out = HashMap<String, CustomWallpaperConfig>()
                val keys = root.keys()
                while (keys.hasNext()) {
                    val key = keys.next()
                    val obj = root.optJSONObject(key) ?: continue
                    out[key] = CustomWallpaperConfig(
                        isEnabled = obj.optBoolean("isEnabled", true),
                        zoom = obj.optDouble("zoom", 1.0),
                        offsetX = obj.optDouble("offsetX", 0.0),
                        offsetY = obj.optDouble("offsetY", 0.0),
                        dimStrength = obj.optDouble("dimStrength", CustomWallpaperConfig.DEFAULT_DIM_STRENGTH),
                        dynamicRidingVeil = obj.optBoolean("dynamicRidingVeil", true),
                        imageLuminance = obj.optDouble("imageLuminance", CustomWallpaperConfig.DEFAULT_IMAGE_LUMINANCE),
                        revision = obj.optInt("revision", 0)
                    ).clamped()
                }
                out
            }.getOrDefault(emptyMap())
        }

        private fun writeConfigsFile(configs: Map<String, CustomWallpaperConfig>, file: File) {
            runCatching {
                val root = JSONObject()
                for ((k, v) in configs) {
                    val c = v.clamped()
                    val obj = JSONObject()
                    obj.put("isEnabled", c.isEnabled)
                    obj.put("zoom", c.zoom)
                    obj.put("offsetX", c.offsetX)
                    obj.put("offsetY", c.offsetY)
                    obj.put("dimStrength", c.dimStrength)
                    obj.put("dynamicRidingVeil", c.dynamicRidingVeil)
                    obj.put("imageLuminance", c.imageLuminance)
                    obj.put("revision", c.revision)
                    root.put(k, obj)
                }
                val tmp = File(file.parentFile, "${file.name}.tmp")
                tmp.writeText(root.toString(), Charsets.UTF_8)
                if (file.exists()) file.delete()
                if (!tmp.renameTo(file)) {
                    tmp.copyTo(file, overwrite = true)
                    tmp.delete()
                }
            }
        }
    }
}
