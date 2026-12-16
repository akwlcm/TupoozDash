// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.nav

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.SystemClock
import com.zyfzsi.ninebotdash.core.navigation.AmapNavigationException
import com.zyfzsi.ninebotdash.core.navigation.AmapWebServiceClient
import com.zyfzsi.ninebotdash.core.navigation.GeoCoordMath
import com.zyfzsi.ninebotdash.core.navigation.NavigationGeoPoint
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.Future
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Fetches, dark-styles, and LRU-caches quantized 512x512 Amap static map tiles on Android.
 * Resolves a validated internet `Network` (preferring cellular when Wi-Fi is a no-internet dashboard AP)
 * and scopes all async fetches by generation so `clearCache()` immediately invalidates in-flight work.
 */
class AndroidDarkMapTileManager(private val appContext: Context) {

    enum class StyleMode(val keyPrefix: String) {
        DARK_COCKPIT("dark"),
        ORIGINAL_DAYLIGHT("day")
    }

    data class CachedTile(
        val cell: GeoCoordMath.QuantizedTileCell,
        val bitmap: Bitmap,
        val token: Int,
        val tileSizePx: Int = TILE_SIZE_PX,
        val styleMode: StyleMode = StyleMode.DARK_COCKPIT
    )

    companion object {
        const val TILE_ZOOM = 16
        const val TILE_SIZE_PX = 512
        const val FULL_SCREEN_TILE_SIZE_PX = 1024
        const val GRID_STEP_PX = 128.0
        const val FULL_SCREEN_GRID_STEP_PX = 192.0
        private const val MAX_CACHED_TILES = 24
        private const val MAX_FAILED_CELLS = 64
        private const val MAX_CONCURRENT_FETCHES = 2

        /** Finds a validated internet network so HTTPS map/route requests still succeed while on a no-internet dashboard AP. */
        fun openInternetConnection(context: Context, url: URL): HttpURLConnection {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            if (cm != null) {
                val chosen: Network? = runCatching {
                    @Suppress("DEPRECATION")
                    val nets = cm.allNetworks
                    var cellularFallback: Network? = null
                    var validatedWifi: Network? = null
                    for (net in nets) {
                        val caps = cm.getNetworkCapabilities(net) ?: continue
                        val hasNet = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                        if (!hasNet) continue
                        if (caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) {
                            cellularFallback = net
                        } else if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                            validatedWifi = net
                        }
                    }
                    validatedWifi ?: cellularFallback ?: cm.activeNetwork
                }.getOrNull()
                if (chosen != null) {
                    val conn = runCatching { chosen.openConnection(url) as? HttpURLConnection }.getOrNull()
                    if (conn != null) return conn
                }
            }
            return url.openConnection() as HttpURLConnection
        }

        /** Decodes Amap's original daylight static map PNG into an uncompressed ARGB_8888 Bitmap. */
        fun decodeOriginalDaylight(bytes: ByteArray): Bitmap? {
            val opts = BitmapFactory.Options().apply {
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: return null
            if (bmp.width <= 0 || bmp.height <= 0) {
                bmp.recycle()
                return null
            }
            return bmp
        }

        /** Deterministic daylight-to-dark-cockpit pixel transform matching iOS `DarkMapTileProcessor`. */
        fun decodeAndDarkStyle(bytes: ByteArray): Bitmap? {
            val opts = BitmapFactory.Options().apply {
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val raw = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: return null
            val w = raw.width
            val h = raw.height
            if (w <= 0 || h <= 0) {
                raw.recycle()
                return null
            }
            val pixels = IntArray(w * h)
            raw.getPixels(pixels, 0, w, 0, 0, w, h)
            raw.recycle()

            for (i in pixels.indices) {
                val px = pixels[i]
                val r = (px ushr 16) and 0xFF
                val g = (px ushr 8) and 0xFF
                val b = px and 0xFF
                pixels[i] = transformDaylightMapPixel(r, g, b)
            }
            return Bitmap.createBitmap(pixels, w, h, Bitmap.Config.ARGB_8888)
        }

        fun transformDaylightMapPixel(r: Int, g: Int, b: Int): Int {
            val maxC = max(r, max(g, b))
            val minC = min(r, min(g, b))
            val sat = maxC - minC
            val lum = (r * 77 + g * 150 + b * 29) ushr 8

            if (b > r + 18 && b > 175 && sat > 18) {
                return Color.argb(255, 7, 24, 48)
            }
            if (g > r + 10 && g >= b + 4 && lum > 150) {
                return Color.argb(255, 10, 30, 26)
            }
            if (r > b + 28 && g > b + 12 && r > 200) {
                return Color.argb(255, 54, 84, 118)
            }
            if (lum >= 249 && sat <= 6) {
                return Color.argb(255, 34, 50, 74)
            }
            if (lum >= 224 && sat <= 18) {
                return Color.argb(255, 9, 14, 24)
            }
            if (lum >= 186) {
                val k = max(0, min(255, 245 - lum))
                val cr = min(255, 16 + (k * 3) / 5)
                val cg = min(255, 24 + (k * 4) / 5)
                val cb = min(255, 38 + k)
                return Color.argb(255, cr, cg, cb)
            }
            val inv = max(0, min(255, 215 - lum))
            val cr = min(130, 28 + inv / 3)
            val cg = min(168, 44 + (inv * 2) / 5)
            val cb = min(204, 64 + inv / 2)
            return Color.argb(255, cr, cg, cb)
        }
    }

    private val lock = Any()
    private val client = AmapWebServiceClient(
        timeoutMs = 10_000,
        connectionOpener = { url -> openInternetConnection(appContext, url) }
    )
    private val executor = Executors.newFixedThreadPool(MAX_CONCURRENT_FETCHES) { r ->
        Thread(r, "NinebotDash-MapTiles").apply { isDaemon = true }
    }
    private val cache = LinkedHashMap<String, CachedTile>(32, 0.75f, true)
    private val inFlight = HashMap<String, Future<*>>()
    private val failedCooldownUntil = HashMap<String, Double>()
    private var nextToken = 1
    private var generation = 1L
    private var lastApiKeyHash = 0
    private var activeTile: CachedTile? = null

    var onLog: ((String) -> Unit)? = null

    fun clearCache() {
        val toCancel = synchronized(lock) {
            generation++
            val futures = ArrayList(inFlight.values)
            inFlight.clear()
            cache.clear()
            failedCooldownUntil.clear()
            activeTile = null
            futures
        }
        toCancel.forEach { it.cancel(true) }
    }

    fun resolveTile(
        gcjPoint: NavigationGeoPoint,
        apiKey: String,
        enabled: Boolean,
        uptimeSec: Double,
        styleMode: StyleMode = StyleMode.DARK_COCKPIT,
        fullScreenCoverage: Boolean = false
    ): CachedTile? {
        if (!enabled) return null
        val cleanKey = AmapWebServiceClient.normalizedKey(apiKey)
        if (cleanKey.isEmpty()) return null

        val reqSizePx = if (fullScreenCoverage) FULL_SCREEN_TILE_SIZE_PX else TILE_SIZE_PX
        val reqGridStep = if (fullScreenCoverage) FULL_SCREEN_GRID_STEP_PX else GRID_STEP_PX
        val targetCell = GeoCoordMath.quantizedTileCell(gcjPoint, TILE_ZOOM, reqGridStep)
        val key = if (styleMode == StyleMode.DARK_COCKPIT && !fullScreenCoverage) {
            targetCell.cacheKey
        } else {
            "${styleMode.keyPrefix}_${reqSizePx}_${targetCell.cacheKey}"
        }
        val keyHash = cleanKey.hashCode()
        val holdReachPx = if (fullScreenCoverage) 310.0 else 156.0

        var fetchGeneration: Long? = null
        var cancelledOld: List<Future<*>> = emptyList()
        val result: CachedTile? = synchronized(lock) {
            if (lastApiKeyHash != 0 && lastApiKeyHash != keyHash) {
                generation++
                cancelledOld = ArrayList(inFlight.values)
                inFlight.clear()
                cache.clear()
                failedCooldownUntil.clear()
                activeTile = null
            }
            lastApiKeyHash = keyHash

            val hit = cache[key]
            if (hit != null) {
                activeTile = hit
                return@synchronized hit
            }
            val cooldown = failedCooldownUntil[key] ?: 0.0
            if (!inFlight.containsKey(key) && inFlight.size < MAX_CONCURRENT_FETCHES && uptimeSec >= cooldown) {
                fetchGeneration = generation
            }
            val prev = activeTile
            if (prev != null && prev.styleMode == styleMode && prev.tileSizePx == reqSizePx) {
                val riderWorld = GeoCoordMath.latLngToWorldPx(gcjPoint, prev.cell.zoom)
                val dx = abs(riderWorld.x - prev.cell.centerWorldPx.x)
                val dy = abs(riderWorld.y - prev.cell.centerWorldPx.y)
                if (dx <= holdReachPx && dy <= holdReachPx) {
                    return@synchronized prev
                }
            }
            null
        }

        cancelledOld.forEach { it.cancel(true) }

        val gen = fetchGeneration
        if (gen != null) {
            val future = executor.submit { fetchAndStyle(key, targetCell, reqSizePx, styleMode, cleanKey, gen) }
            val stale = synchronized(lock) {
                if (generation != gen || inFlight.containsKey(key)) {
                    true
                } else {
                    inFlight[key] = future
                    false
                }
            }
            if (stale) {
                future.cancel(true)
            }
        }
        return result
    }

    private fun fetchAndStyle(
        key: String,
        cell: GeoCoordMath.QuantizedTileCell,
        sizePx: Int,
        styleMode: StyleMode,
        apiKey: String,
        expectedGeneration: Long
    ) {
        try {
            val bytes = client.fetchStaticMapBytes(apiKey, cell.center, cell.zoom, sizePx)
            if (Thread.currentThread().isInterrupted) return
            val bmp = when (styleMode) {
                StyleMode.DARK_COCKPIT -> decodeAndDarkStyle(bytes)
                StyleMode.ORIGINAL_DAYLIGHT -> decodeOriginalDaylight(bytes)
            } ?: throw AmapNavigationException("DECODE_ERROR", "地图服务返回格式异常，请稍后重试")
            synchronized(lock) {
                if (generation != expectedGeneration) return
                inFlight.remove(key)
                failedCooldownUntil.remove(key)
                val tok = nextToken++
                val actualTilePx = if (bmp.width == bmp.height && bmp.width >= 256) bmp.width else sizePx
                val entry = CachedTile(cell, bmp, tok, actualTilePx, styleMode)
                cache[key] = entry
                while (cache.size > MAX_CACHED_TILES) {
                    val eldestKey = cache.entries.firstOrNull()?.key ?: break
                    cache.remove(eldestKey)
                }
                activeTile = entry
            }
        } catch (t: Throwable) {
            if (t is InterruptedException || Thread.currentThread().isInterrupted) {
                synchronized(lock) {
                    if (generation == expectedGeneration) inFlight.remove(key)
                }
                return
            }
            val nowSec = SystemClock.elapsedRealtimeNanos() / 1_000_000_000.0
            val shouldLog = synchronized(lock) {
                if (generation != expectedGeneration) return@synchronized false
                inFlight.remove(key)
                failedCooldownUntil[key] = nowSec + 20.0
                trimFailedCooldownsLocked(nowSec)
                true
            }
            if (shouldLog) {
                val category = (t as? AmapNavigationException)?.diagnosticCategory ?: "tile_error"
                onLog?.invoke("暗黑街道底图加载降级（cell=$key, code=$category）")
            }
        }
    }

    private fun trimFailedCooldownsLocked(nowSec: Double) {
        if (failedCooldownUntil.size <= MAX_FAILED_CELLS) return
        val iter = failedCooldownUntil.entries.iterator()
        while (iter.hasNext()) {
            if (iter.next().value <= nowSec) iter.remove()
        }
        while (failedCooldownUntil.size > MAX_FAILED_CELLS) {
            val earliest = failedCooldownUntil.minByOrNull { it.value }?.key ?: break
            failedCooldownUntil.remove(earliest)
        }
    }
}
