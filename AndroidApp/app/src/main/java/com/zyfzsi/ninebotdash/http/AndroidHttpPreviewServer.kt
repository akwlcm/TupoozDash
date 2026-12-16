// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.http

import android.os.Handler
import android.os.Looper
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.stream.AndroidNetworkAddress
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URLDecoder
import java.util.Locale
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference

data class PreviewStatusPayload(
    val theme: String = DashboardTheme.CYBER_SPORT.rawValue,
    val demoMode: Boolean = false,
    val demoNavEnabled: Boolean = false,
    val demoTirePressureEnabled: Boolean = true,
    val demoNitroState: String = "auto",
    val nitroColor: String = "purple",
    val nitroActive: Boolean = false,
    val speedKmh: Double = 0.0,
    val maxSpeedKmh: Double = 0.0,
    val tripDistanceKm: Double = 0.0,
    val leanAngleDeg: Double = 0.0,
    val vehiclePowerWatts: Double? = null,
    val vehicleBatteryPercent: Int? = null,
    val vehicleBatteryVoltage: Double? = null,
    val batterySource: String = "none",
    val batteryEstimated: Boolean = false,
    val vehicleRangeKm: Double? = null,
    val frontTireBar: Double? = null,
    val rearTireBar: Double? = null,
    val frontTireTempC: Double? = null,
    val rearTireTempC: Double? = null,
    val vehicleGearLabel: String? = null,
    val vehicleGearRaw: Int? = null,
    val vehicleGearSource: String = "none",
    val bleConnected: Boolean = false,
    val telemetrySource: String = "gps_imu",
    val ninebotRunning: Boolean = false,
    val ninebotConnected: Boolean = false,
    val ninebotStatus: String = "未启动",
    val ninebotTargetIP: String = "192.168.1.1",
    val currentFps: Double = 0.0,
    val currentKbps: Double = 0.0,
    val framesSent: Long = 0L,
    val localIP: String = "127.0.0.1",
    val httpPort: Int = 9888
) {
    fun toJson(): String {
        val pwr = vehiclePowerWatts?.let { String.format(Locale.US, "%.1f", it) } ?: "null"
        val bat = vehicleBatteryPercent?.toString() ?: "null"
        val volt = vehicleBatteryVoltage?.let { String.format(Locale.US, "%.2f", it) } ?: "null"
        val rng = vehicleRangeKm?.let { String.format(Locale.US, "%.2f", it) } ?: "null"
        val fBar = frontTireBar?.let { String.format(Locale.US, "%.2f", it) } ?: "null"
        val rBar = rearTireBar?.let { String.format(Locale.US, "%.2f", it) } ?: "null"
        val fTmp = frontTireTempC?.let { String.format(Locale.US, "%.1f", it) } ?: "null"
        val rTmp = rearTireTempC?.let { String.format(Locale.US, "%.1f", it) } ?: "null"
        val gearLabelJson = vehicleGearLabel?.let { "\"${esc(it)}\"" } ?: "null"
        val gearRawJson = vehicleGearRaw?.toString() ?: "null"
        return buildString(560) {
            append('{')
            append("\"theme\":\"").append(esc(theme)).append("\",")
            append("\"demoMode\":").append(demoMode).append(',')
            append("\"demoNavEnabled\":").append(demoNavEnabled).append(',')
            append("\"demoTirePressureEnabled\":").append(demoTirePressureEnabled).append(',')
            append("\"demoNitroState\":\"").append(esc(demoNitroState)).append("\",")
            append("\"nitroColor\":\"").append(esc(nitroColor)).append("\",")
            append("\"nitroActive\":").append(nitroActive).append(',')
            append("\"speedKmh\":").append(String.format(Locale.US, "%.2f", speedKmh)).append(',')
            append("\"maxSpeedKmh\":").append(String.format(Locale.US, "%.2f", maxSpeedKmh)).append(',')
            append("\"tripDistanceKm\":").append(String.format(Locale.US, "%.3f", tripDistanceKm)).append(',')
            append("\"leanAngleDeg\":").append(String.format(Locale.US, "%.2f", leanAngleDeg)).append(',')
            append("\"vehiclePowerWatts\":").append(pwr).append(',')
            append("\"vehicleBatteryPercent\":").append(bat).append(',')
            append("\"vehicleBatteryVoltage\":").append(volt).append(',')
            append("\"batterySource\":\"").append(esc(batterySource)).append("\",")
            append("\"batteryEstimated\":").append(batteryEstimated).append(',')
            append("\"vehicleRangeKm\":").append(rng).append(',')
            append("\"frontTireBar\":").append(fBar).append(',')
            append("\"rearTireBar\":").append(rBar).append(',')
            append("\"frontTireTempC\":").append(fTmp).append(',')
            append("\"rearTireTempC\":").append(rTmp).append(',')
            append("\"vehicleGearLabel\":").append(gearLabelJson).append(',')
            append("\"vehicleGearRaw\":").append(gearRawJson).append(',')
            append("\"vehicleGearSource\":\"").append(esc(vehicleGearSource)).append("\",")
            append("\"bleConnected\":").append(bleConnected).append(',')
            append("\"telemetrySource\":\"").append(esc(telemetrySource)).append("\",")
            append("\"ninebotRunning\":").append(ninebotRunning).append(',')
            append("\"ninebotConnected\":").append(ninebotConnected).append(',')
            append("\"ninebotStatus\":\"").append(esc(ninebotStatus)).append("\",")
            append("\"ninebotTargetIP\":\"").append(esc(ninebotTargetIP)).append("\",")
            append("\"currentFps\":").append(String.format(Locale.US, "%.2f", currentFps)).append(',')
            append("\"currentKbps\":").append(String.format(Locale.US, "%.1f", currentKbps)).append(',')
            append("\"framesSent\":").append(framesSent).append(',')
            append("\"localIP\":\"").append(esc(localIP)).append("\",")
            append("\"httpPort\":").append(httpPort)
            append('}')
        }
    }

    private fun esc(s: String): String =
        s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n")
}

/**
 * Pure Java `ServerSocket` local HTTP/MJPEG preview server matching iOS `HTTPPreviewServer.swift`:
 * - `GET /`            Interactive Chinese web dashboard preview & remote controls
 * - `GET /stream`      Live MJPEG stream (`multipart/x-mixed-replace; boundary=ninebotframe`)
 * - `GET /frame.jpg`   Latest 848x480 JPEG snapshot (optional `?keepout=1&theme=motosport` for verification)
 * - `GET /api/status`  JSON telemetry & stream metrics
 * - `GET /api/logs`    Plain text live diagnostic logs
 * - `GET /logs.txt`    Downloadable full diagnostic report
 * - `GET/POST /api/theme?name=cyber|track|daylight|motosport|hyper|blade|kinetik|cockpit|navhud`
 * - `GET/POST /api/demo?enabled=0|1`
 * - `GET/POST /api/action?name=zero_lean|reset_trip`
 * - `GET /api/selftest` On-device Android hardware verification (5 themes, MediaCodec H.264, loopback UDP, Keystore)
 */
class AndroidHttpPreviewServer {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val lifecycleLock = Any()
    private val acceptExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "NinebotDash-HttpAccept").apply { isDaemon = true }
    }
    /** Bounded pool reserved for short HTTP requests (`/`, `/frame.jpg`, `/api/status`, `/api/logs`). */
    private val requestPool = ThreadPoolExecutor(
        4, 4, 30L, TimeUnit.SECONDS, ArrayBlockingQueue(16)
    ) { r -> Thread(r, "NinebotDash-HttpReq").apply { isDaemon = true } }.apply {
        allowCoreThreadTimeOut(true)
    }
    /**
     * Isolated bounded pool strictly for MJPEG frame writes. Core size equals `MAX_STREAM_CLIENTS`
     * with `allowCoreThreadTimeOut(true)` so each concurrent viewer gets its own writer thread
     * (never blocked behind one slow viewer) while idling down to 0 threads when unused.
     */
    private val mjpegPool = ThreadPoolExecutor(
        MAX_STREAM_CLIENTS, MAX_STREAM_CLIENTS, 30L, TimeUnit.SECONDS, ArrayBlockingQueue(MAX_STREAM_CLIENTS * 2)
    ) { r -> Thread(r, "NinebotDash-HttpMjpeg").apply { isDaemon = true } }.apply {
        allowCoreThreadTimeOut(true)
    }
    private val writeWatchdog = Executors.newSingleThreadScheduledExecutor { r ->
        Thread(r, "NinebotDash-HttpWatchdog").apply { isDaemon = true }
    }

    private val running = AtomicBoolean(false)
    private val serverGeneration = AtomicLong(0L)
    private val jpegCachePrimed = AtomicBoolean(false)
    private val statusCachePrimed = AtomicBoolean(false)
    @Volatile
    private var serverSocket: ServerSocket? = null
    @Volatile
    var port: Int = 9888
        private set

    private val latestJpeg = AtomicReference<ByteArray?>(null)
    private val latestStatus = AtomicReference(PreviewStatusPayload())
    private val streamClients = CopyOnWriteArrayList<MjpegClient>()
    private val activeRequestSockets = LinkedHashSet<Socket>()

    val isRunning: Boolean get() = running.get()
    val hasActiveStreamClients: Boolean get() = streamClients.isNotEmpty()

    var onSelectTheme: ((DashboardTheme) -> Unit)? = null
    var onSetDemoMode: ((Boolean) -> Unit)? = null
    var onAction: ((String) -> Unit)? = null
    var onRequestLogs: (() -> String)? = null
    var onRenderSnapshot: ((theme: DashboardTheme?, keepout: Boolean) -> ByteArray?)? = null
    var onRequestStatus: (() -> PreviewStatusPayload?)? = null
    var onStreamClientCountChanged: ((Int) -> Unit)? = null
    var onRunSelfTest: (() -> String)? = null
    var onLog: ((String) -> Unit)? = null
    var onReady: ((Int) -> Unit)? = null

    /**
     * Bounded single-in-flight MJPEG stream client: at most 1 writer task runs per client,
     * intermediate frames collapse via latest-frame-wins, and any write blocked > 4.5s
     * triggers socket close & removal so sleeping/slow browsers never pile up threads or RAM.
     */
    private class MjpegClient(val socket: Socket, val out: OutputStream) {
        private val stateLock = Any()
        private var pendingFrame: ByteArray? = null
        private var writing = false
        private var writeTimeoutFuture: ScheduledFuture<*>? = null
        @Volatile
        var closed = false

        fun offerFrame(
            jpeg: ByteArray,
            executor: ExecutorService,
            watchdog: ScheduledExecutorService,
            onClosed: (MjpegClient) -> Unit
        ) {
            val shouldStartDrain: Boolean
            synchronized(stateLock) {
                if (closed || socket.isClosed) return
                pendingFrame = jpeg
                if (writing) return
                writing = true
                shouldStartDrain = true
            }
            if (!shouldStartDrain) return
            runCatching {
                executor.execute { drainLoop(watchdog, onClosed) }
            }.onFailure {
                close()
                onClosed(this)
            }
        }

        private fun drainLoop(watchdog: ScheduledExecutorService, onClosed: (MjpegClient) -> Unit) {
            while (true) {
                val frame: ByteArray? = synchronized(stateLock) {
                    if (closed || socket.isClosed) {
                        pendingFrame = null
                        writing = false
                        null
                    } else {
                        val next = pendingFrame
                        pendingFrame = null
                        if (next == null) {
                            writing = false
                        }
                        next
                    }
                }
                if (frame == null) {
                    if (closed || socket.isClosed) {
                        onClosed(this)
                    }
                    return
                }
                val timeoutTask = runCatching {
                    watchdog.schedule({ close() }, 4_500L, TimeUnit.MILLISECONDS)
                }.getOrNull()
                synchronized(stateLock) { writeTimeoutFuture = timeoutTask }
                val ok = try {
                    val hdr = "--ninebotframe\r\nContent-Type: image/jpeg\r\nContent-Length: ${frame.size}\r\n\r\n"
                    out.write(hdr.toByteArray(Charsets.US_ASCII))
                    out.write(frame)
                    out.write("\r\n".toByteArray(Charsets.US_ASCII))
                    out.flush()
                    true
                } catch (_: Throwable) {
                    false
                } finally {
                    timeoutTask?.cancel(false)
                    synchronized(stateLock) {
                        if (writeTimeoutFuture === timeoutTask) {
                            writeTimeoutFuture = null
                        }
                    }
                }
                if (!ok || closed) {
                    close()
                    synchronized(stateLock) {
                        pendingFrame = null
                        writing = false
                    }
                    onClosed(this)
                    return
                }
            }
        }

        fun close() {
            closed = true
            synchronized(stateLock) {
                pendingFrame = null
                writeTimeoutFuture?.cancel(false)
                writeTimeoutFuture = null
            }
            runCatching { socket.close() }
        }
    }

    private data class DetachedResources(
        val generation: Long,
        val streamClients: List<MjpegClient>,
        val requestSockets: List<Socket>
    )

    private fun detachAllLocked(): DetachedResources {
        val nextGen = serverGeneration.incrementAndGet()
        running.set(false)
        jpegCachePrimed.set(false)
        statusCachePrimed.set(false)
        val sock = serverSocket
        serverSocket = null
        // Close the previous listening ServerSocket inside lifecycleLock so a concurrent start()
        // cannot overtake close() and fail with BindException on the same port.
        runCatching { sock?.close() }
        val clients = streamClients.toList()
        streamClients.clear()
        val reqSockets = activeRequestSockets.toList()
        activeRequestSockets.clear()
        return DetachedResources(nextGen, clients, reqSockets)
    }

    private fun closeDetached(res: DetachedResources) {
        for (c in res.streamClients) c.close()
        for (s in res.requestSockets) runCatching { s.close() }
        if (res.streamClients.isNotEmpty()) notifyStreamClientCountChanged(0)
    }

    fun start(requestedPort: Int = 9888) {
        // Atomically stop any prior generation and claim the next generation in one critical section
        // so overlapping start() calls can never leave an older accept() blocking the executor.
        val detached = synchronized(lifecycleLock) { detachAllLocked() }
        closeDetached(detached)
        val expectedGen = detached.generation
        acceptExecutor.execute {
            if (synchronized(lifecycleLock) { serverGeneration.get() != expectedGen }) return@execute
            var ss: ServerSocket? = null
            try {
                val created = ServerSocket().apply {
                    reuseAddress = true
                    bind(InetSocketAddress(requestedPort))
                }
                ss = created
                val boundPort: Int
                val published = synchronized(lifecycleLock) {
                    if (serverGeneration.get() != expectedGen) {
                        false
                    } else {
                        serverSocket = created
                        port = created.localPort
                        running.set(true)
                        true
                    }
                }
                if (!published) {
                    runCatching { created.close() }
                    return@execute
                }
                boundPort = created.localPort
                val ip = AndroidNetworkAddress.preferredIPv4()
                emitLog("HTTP 预览服务已就绪：http://$ip:$boundPort")
                mainHandler.post {
                    if (running.get() && serverGeneration.get() == expectedGen) {
                        onReady?.invoke(boundPort)
                    }
                }

                while (running.get() && serverGeneration.get() == expectedGen && !created.isClosed) {
                    val client = try {
                        created.accept()
                    } catch (_: Throwable) {
                        break
                    }
                    val accepted = synchronized(lifecycleLock) {
                        if (!running.get() || serverGeneration.get() != expectedGen) {
                            false
                        } else {
                            activeRequestSockets.add(client)
                            true
                        }
                    }
                    if (!accepted) {
                        runCatching { client.close() }
                        continue
                    }
                    runCatching {
                        requestPool.execute { handleClient(client, expectedGen) }
                    }.onFailure {
                        synchronized(lifecycleLock) { activeRequestSockets.remove(client) }
                        runCatching { client.close() }
                    }
                }
            } catch (t: Throwable) {
                synchronized(lifecycleLock) {
                    if (serverGeneration.get() == expectedGen) {
                        running.set(false)
                    }
                }
                emitLog("无法启动 HTTP 预览服务：${t.message}")
            } finally {
                runCatching { ss?.close() }
            }
        }
    }

    private fun removeStreamClient(client: MjpegClient) {
        val newCount: Int? = synchronized(lifecycleLock) {
            if (streamClients.remove(client)) {
                if (streamClients.isEmpty()) {
                    jpegCachePrimed.set(false)
                    statusCachePrimed.set(false)
                }
                streamClients.size
            } else {
                null
            }
        }
        if (newCount != null) {
            notifyStreamClientCountChanged(newCount)
        }
    }

    private fun notifyStreamClientCountChanged(count: Int) {
        mainHandler.post { onStreamClientCountChanged?.invoke(count) }
    }

    fun stop() {
        val detached = synchronized(lifecycleLock) { detachAllLocked() }
        closeDetached(detached)
    }

    fun updateFrame(jpeg: ByteArray, status: PreviewStatusPayload) {
        latestJpeg.set(jpeg)
        latestStatus.set(status)
        if (streamClients.isNotEmpty()) {
            jpegCachePrimed.set(true)
            statusCachePrimed.set(true)
            for (client in streamClients) {
                client.offerFrame(jpeg, mjpegPool, writeWatchdog) { closedClient ->
                    removeStreamClient(closedClient)
                }
            }
        }
    }

    fun updateStatus(status: PreviewStatusPayload) {
        latestStatus.set(status)
        if (streamClients.isNotEmpty()) {
            statusCachePrimed.set(true)
        }
    }

    private fun handleClient(socket: Socket, expectedGen: Long) {
        var keepOpenForMjpeg = false
        try {
            if (!running.get() || serverGeneration.get() != expectedGen) return
            socket.soTimeout = 5_000
            val reader = BufferedReader(InputStreamReader(socket.getInputStream(), Charsets.UTF_8))
            val requestLine = reader.readLine() ?: return
            // Drain remaining request headers
            while (true) {
                val line = reader.readLine() ?: break
                if (line.isEmpty()) break
            }

            val parts = requestLine.split(' ')
            if (parts.size < 2) {
                sendResponse(socket, socket.getOutputStream(), "400 Bad Request", "text/plain", "Bad Request".toByteArray())
                return
            }
            val rawTarget = parts[1]
            val qIdx = rawTarget.indexOf('?')
            val path = if (qIdx >= 0) rawTarget.substring(0, qIdx) else rawTarget
            val query = parseQuery(if (qIdx >= 0) rawTarget.substring(qIdx + 1) else "")
            val out = socket.getOutputStream()

            when (path) {
                "/", "/index.html" -> {
                    val html = if (onSelectTheme != null) VIEWER_HTML_INTERACTIVE else VIEWER_HTML_READONLY_THEMES
                    sendResponse(socket, out, "200 OK", "text/html; charset=utf-8", html.toByteArray(Charsets.UTF_8))
                }

                "/frame.jpg", "/snapshot.jpg" -> {
                    val reqKeepout = query["keepout"] == "1" || query["keepout"] == "true"
                    val reqTheme = query["theme"]?.let { DashboardTheme.fromRaw(it) }
                    val useStreamCache = !reqKeepout && reqTheme == null && hasActiveStreamClients && jpegCachePrimed.get()
                    val jpg = if (useStreamCache) {
                        latestJpeg.get() ?: onRenderSnapshot?.invoke(reqTheme, reqKeepout)
                    } else {
                        onRenderSnapshot?.invoke(reqTheme, reqKeepout) ?: latestJpeg.get()
                    }
                    if (jpg != null) {
                        sendResponse(socket, out, "200 OK", "image/jpeg", jpg)
                    } else {
                        sendResponse(socket, out, "503 Service Unavailable", "text/plain; charset=utf-8", "No frame rendered yet".toByteArray())
                    }
                }

                "/stream" -> {
                    if (!running.get() || serverGeneration.get() != expectedGen) return
                    val hdrTimeout = runCatching {
                        writeWatchdog.schedule({ runCatching { socket.close() } }, 4_500L, TimeUnit.MILLISECONDS)
                    }.getOrNull()
                    try {
                        socket.soTimeout = 0
                        val hdr = "HTTP/1.1 200 OK\r\n" +
                            "Content-Type: multipart/x-mixed-replace; boundary=ninebotframe\r\n" +
                            "Cache-Control: no-store, no-cache, must-revalidate\r\n" +
                            "Pragma: no-cache\r\n" +
                            "Connection: keep-alive\r\n\r\n"
                        out.write(hdr.toByteArray(Charsets.US_ASCII))
                        out.flush()
                    } finally {
                        hdrTimeout?.cancel(false)
                    }
                    val client = MjpegClient(socket, out)
                    val registeredCount: Int? = synchronized(lifecycleLock) {
                        activeRequestSockets.remove(socket)
                        if (!running.get() || serverGeneration.get() != expectedGen || streamClients.size >= MAX_STREAM_CLIENTS) {
                            null
                        } else {
                            streamClients.add(client)
                            streamClients.size
                        }
                    }
                    if (registeredCount == null) {
                        client.close()
                        return
                    }
                    keepOpenForMjpeg = true
                    notifyStreamClientCountChanged(registeredCount)
                    val firstFrame = if (jpegCachePrimed.get()) {
                        latestJpeg.get() ?: onRenderSnapshot?.invoke(null, false)
                    } else {
                        onRenderSnapshot?.invoke(null, false) ?: latestJpeg.get()
                    }
                    if (firstFrame != null) {
                        client.offerFrame(firstFrame, mjpegPool, writeWatchdog) { closedClient ->
                            removeStreamClient(closedClient)
                        }
                    }
                }

                "/api/status" -> {
                    val useStreamCache = hasActiveStreamClients && statusCachePrimed.get()
                    val status = if (useStreamCache) {
                        latestStatus.get()
                    } else {
                        onRequestStatus?.invoke() ?: latestStatus.get()
                    }
                    val json = status.toJson().toByteArray(Charsets.UTF_8)
                    sendResponse(socket, out, "200 OK", "application/json; charset=utf-8", json)
                }

                "/api/logs" -> {
                    val text = onRequestLogs?.invoke() ?: "暂无日志\n"
                    sendResponse(socket, out, "200 OK", "text/plain; charset=utf-8", text.toByteArray(Charsets.UTF_8))
                }

                "/logs.txt" -> {
                    val text = onRequestLogs?.invoke() ?: "暂无日志\n"
                    sendResponse(
                        socket,
                        out,
                        "200 OK",
                        "text/plain; charset=utf-8",
                        text.toByteArray(Charsets.UTF_8),
                        extraHeaders = listOf("Content-Disposition: attachment; filename=\"NinebotDash-logs.txt\"")
                    )
                }

                "/api/theme" -> {
                    val handler = onSelectTheme
                    if (handler == null) {
                        sendResponse(
                            socket,
                            out,
                            "403 Forbidden",
                            "application/json",
                            "{\"ok\":false,\"error\":\"theme switching is only allowed in app\"}".toByteArray()
                        )
                    } else {
                        val name = query["name"]
                        val theme = DashboardTheme.fromRaw(name)
                        if (theme != null) {
                            mainHandler.post { handler.invoke(theme) }
                            sendResponse(socket, out, "200 OK", "application/json", "{\"ok\":true,\"theme\":\"${theme.rawValue}\"}".toByteArray())
                        } else {
                            sendResponse(socket, out, "400 Bad Request", "application/json", "{\"ok\":false,\"error\":\"invalid theme\"}".toByteArray())
                        }
                    }
                }

                "/api/demo" -> {
                    val enabled = query["enabled"] == "1" || query["enabled"] == "true"
                    mainHandler.post { onSetDemoMode?.invoke(enabled) }
                    sendResponse(socket, out, "200 OK", "application/json", "{\"ok\":true,\"demoMode\":$enabled}".toByteArray())
                }

                "/api/action" -> {
                    val action = query["name"]
                    if (!action.isNullOrBlank()) {
                        mainHandler.post { onAction?.invoke(action) }
                        sendResponse(socket, out, "200 OK", "application/json", "{\"ok\":true,\"action\":\"$action\"}".toByteArray())
                    } else {
                        sendResponse(socket, out, "400 Bad Request", "application/json", "{\"ok\":false}".toByteArray())
                    }
                }

                "/api/selftest" -> {
                    val json = onRunSelfTest?.invoke() ?: "{\"ok\":false,\"error\":\"unavailable\"}"
                    sendResponse(socket, out, "200 OK", "application/json; charset=utf-8", json.toByteArray(Charsets.UTF_8))
                }

                else -> {
                    sendResponse(socket, out, "404 Not Found", "text/plain", "Not Found".toByteArray())
                }
            }
        } catch (_: Throwable) {
            // Client disconnected
        } finally {
            synchronized(lifecycleLock) { activeRequestSockets.remove(socket) }
            if (!keepOpenForMjpeg) {
                runCatching { socket.close() }
            }
        }
    }

    private fun sendResponse(
        socket: Socket,
        out: OutputStream,
        status: String,
        contentType: String,
        body: ByteArray,
        extraHeaders: List<String> = emptyList()
    ) {
        val sb = StringBuilder(256)
        sb.append("HTTP/1.1 ").append(status).append("\r\n")
        sb.append("Content-Type: ").append(contentType).append("\r\n")
        sb.append("Content-Length: ").append(body.size).append("\r\n")
        sb.append("Cache-Control: no-store, no-cache, must-revalidate\r\n")
        sb.append("Access-Control-Allow-Origin: *\r\n")
        sb.append("Connection: close\r\n")
        for (h in extraHeaders) sb.append(h).append("\r\n")
        sb.append("\r\n")
        val timeoutTask = runCatching {
            writeWatchdog.schedule({ runCatching { socket.close() } }, 4_500L, TimeUnit.MILLISECONDS)
        }.getOrNull()
        try {
            out.write(sb.toString().toByteArray(Charsets.US_ASCII))
            out.write(body)
            out.flush()
        } finally {
            timeoutTask?.cancel(false)
        }
    }

    private fun parseQuery(qs: String): Map<String, String> {
        if (qs.isBlank()) return emptyMap()
        val out = LinkedHashMap<String, String>()
        for (pair in qs.split('&')) {
            val eq = pair.indexOf('=')
            if (eq > 0) {
                val k = runCatching { URLDecoder.decode(pair.substring(0, eq), "UTF-8") }.getOrDefault(pair.substring(0, eq))
                val v = runCatching { URLDecoder.decode(pair.substring(eq + 1), "UTF-8") }.getOrDefault(pair.substring(eq + 1))
                out[k] = v
            }
        }
        return out
    }

    private fun emitLog(msg: String) {
        mainHandler.post { onLog?.invoke(msg) }
    }

    companion object {
        private const val MAX_STREAM_CLIENTS = 6
        private fun escapeHtml(text: String): String = text
            .replace("&", "&amp;")
            .replace("<", "&lt;")
            .replace(">", "&gt;")
            .replace("\"", "&quot;")

        private val VIEWER_HTML_INTERACTIVE: String by lazy { buildViewerHtml(allowThemeSwitch = true) }
        private val VIEWER_HTML_READONLY_THEMES: String by lazy { buildViewerHtml(allowThemeSwitch = false) }

        private fun buildViewerHtml(allowThemeSwitch: Boolean): String {
            fun buttonHtml(t: DashboardTheme): String {
                val tip = escapeHtml("${t.tier.displayName} · 作者：${t.author} · ${t.compatibility.compactScreensSummary}")
                val badge = if (t.isCommunity) " [社区]" else ""
                return "<button id=\"btn-${t.rawValue}\" title=\"$tip\" onclick=\"setTheme('${t.rawValue}')\">${escapeHtml(t.displayName)}$badge</button>"
            }
            val officialHtml = DashboardTheme.officialThemes.joinToString("\n      ", transform = ::buttonHtml)
            val communityHtml = DashboardTheme.communityThemes.joinToString("\n      ", transform = ::buttonHtml)
            val themeButtonsHtml = if (!allowThemeSwitch) {
                "<span style=\"color:var(--muted);font-size:12px;\">主题切换仅支持在 App 内操作</span>"
            } else if (communityHtml.isEmpty()) {
                officialHtml
            } else {
                "$officialHtml\n      <span style=\"color:var(--muted);font-size:12px;margin:0 4px;\">| 社区：</span>\n      $communityHtml"
            }
            val themeIdsJs = DashboardTheme.entries.joinToString(",") { "'${it.rawValue}'" }
            return """
<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>NinebotDash Android · 九号 5 寸仪表实时预览</title>
  <style>
    :root { --bg:#080c14; --panel:#111827; --border:rgba(148,163,184,.2); --text:#f1f5f9; --muted:#94a3b8; --accent:#0ea5e9; --green:#10b981; --amber:#f59e0b; }
    * { box-sizing:border-box; }
    body { margin:0; padding:20px; background:radial-gradient(circle at top,#13203b 0%,var(--bg) 55%); color:var(--text); font-family:-apple-system,BlinkMacSystemFont,"Roboto","PingFang SC",sans-serif; min-height:100vh; display:flex; flex-direction:column; align-items:center; gap:18px; }
    .header,.controls,.stats,.log-panel { width:100%; max-width:900px; }
    .header { display:flex; flex-wrap:wrap; justify-content:space-between; align-items:center; gap:12px; }
    .title h1 { margin:0; font-size:20px; }
    .title p { margin:4px 0 0; font-size:13px; color:var(--muted); }
    .badge { display:inline-flex; align-items:center; gap:8px; padding:8px 14px; border-radius:999px; background:rgba(255,255,255,.06); border:1px solid var(--border); font-size:13px; font-weight:600; }
    .dot { width:9px; height:9px; border-radius:50%; background:var(--amber); }
    .dot.ok { background:var(--green); box-shadow:0 0 10px var(--green); }
    .bezel { width:100%; max-width:900px; padding:18px; border-radius:26px; background:linear-gradient(145deg,#1e293b,#0b1120); border:1px solid rgba(255,255,255,.12); box-shadow:0 24px 60px rgba(0,0,0,.55); }
    .screen { width:100%; aspect-ratio:848/480; border-radius:14px; overflow:hidden; background:#000; border:2px solid #020617; }
    .screen img { width:100%; height:100%; display:block; object-fit:contain; }
    .controls,.log-panel { padding:14px 16px; border-radius:16px; background:var(--panel); border:1px solid var(--border); }
    .controls { display:flex; flex-wrap:wrap; gap:10px; justify-content:space-between; align-items:center; }
    .group { display:flex; flex-wrap:wrap; gap:8px; align-items:center; }
    button,a.btn { appearance:none; border:1px solid var(--border); background:rgba(255,255,255,.05); color:var(--text); padding:8px 14px; border-radius:10px; font-size:13px; font-weight:600; cursor:pointer; text-decoration:none; }
    button.active { background:var(--accent); border-color:var(--accent); color:#031525; }
    button.nitro-on { background:linear-gradient(135deg,#9333ea,#d946ef); border-color:#e879f9; color:#fff; box-shadow:0 0 14px rgba(217,70,239,.45); }
    .stats { display:grid; grid-template-columns:repeat(auto-fit,minmax(150px,1fr)); gap:10px; }
    .stat { padding:12px 14px; border-radius:14px; background:var(--panel); border:1px solid var(--border); }
    .stat .k { font-size:12px; color:var(--muted); }
    .stat .v { font-size:18px; font-weight:700; margin-top:4px; font-variant-numeric:tabular-nums; }
    .log-head { display:flex; justify-content:space-between; align-items:center; gap:10px; margin-bottom:10px; }
    .log-box { margin:0; padding:12px; border-radius:10px; background:#05080f; border:1px solid rgba(148,163,184,.16); color:#cbd5e1; font-family:ui-monospace,monospace; font-size:12px; line-height:1.5; max-height:240px; overflow:auto; white-space:pre-wrap; word-break:break-all; }
  </style>
</head>
<body>
  <div class="header">
    <div class="title">
      <h1>NinebotDash Android · 九号 5 寸仪表实时预览</h1>
      <p>原生 848×480 跨平台统一渲染 · Wi-Fi Direct / 热点 UDP 5012/5013 H.264 投屏</p>
    </div>
    <div class="badge"><span id="statusDot" class="dot"></span><span id="statusText">连接中…</span></div>
  </div>
  <div class="bezel"><div class="screen"><img id="liveImg" src="/stream" alt="Ninebot 5-inch Live Dashboard" /></div></div>
  <div class="controls">
    <div class="group">
      $themeButtonsHtml
    </div>
    <div class="group">
      <button id="btn-demo" onclick="toggleDemo()">模拟骑行：关</button>
      <button id="btn-nitro" onclick="sendAction('toggle_demo_nitro')">氮气预览：自动</button>
      <button id="btn-nav" onclick="sendAction('toggle_demo_nav')">模拟导航：关</button>
      <button id="btn-tpms" onclick="sendAction('toggle_demo_tpms')">模拟胎压：开</button>
      <button onclick="sendAction('reset_trip')">里程清零</button>
      <a class="btn" href="/frame.jpg" download="ninebot-dash-848x480.jpg">下载截图</a>
      <a class="btn" href="/logs.txt" download="NinebotDash-logs.txt">导出日志</a>
    </div>
    <div class="group">
      <span style="font-size:12px;color:#94a3b8;align-self:center;margin-right:2px;">氮气配色：</span>
      <button id="nc-purple" onclick="sendAction('nitro_color_purple')"><span style="color:#b054ff;">●</span> 幻影紫</button>
      <button id="nc-cyan" onclick="sendAction('nitro_color_cyan')"><span style="color:#22d3ff;">●</span> 液氮蓝</button>
      <button id="nc-crimson" onclick="sendAction('nitro_color_crimson')"><span style="color:#ff3b5c;">●</span> 赤焰红</button>
      <button id="nc-gold" onclick="sendAction('nitro_color_gold')"><span style="color:#ffbe24;">●</span> 流金焰</button>
      <button id="nc-emerald" onclick="sendAction('nitro_color_emerald')"><span style="color:#2ef284;">●</span> 量子绿</button>
      <button id="nc-pink" onclick="sendAction('nitro_color_pink')"><span style="color:#ff4cbc;">●</span> 霓虹粉</button>
      <button id="nc-ice" onclick="sendAction('nitro_color_ice')"><span style="color:#d8eeff;">●</span> 极光银</button>
      <button id="nc-prism" onclick="sendAction('nitro_color_prism')">🌈 幻彩光</button>
    </div>
  </div>
  <div class="stats">
    <div class="stat"><div class="k">实时车速</div><div class="v" id="v-speed">-- km/h</div></div>
    <div class="stat"><div class="k">电机功率 / 回收</div><div class="v" id="v-power">-- W</div></div>
    <div class="stat"><div class="k">电量 / 续航</div><div class="v" id="v-veh">--</div></div>
    <div class="stat"><div class="k">前后胎压 / 胎温</div><div class="v" id="v-tpms">--</div></div>
    <div class="stat"><div class="k">推流帧率 / 码率</div><div class="v" id="v-stream">--</div></div>
  </div>
  <div class="log-panel">
    <div class="log-head">
      <strong style="font-size:14px;">诊断日志（默认已脱敏，支持完整导出排查）</strong>
      <div class="group">
        <button onclick="refreshLogs()">刷新日志</button>
        <a class="btn" href="/logs.txt" download="NinebotDash-logs.txt">下载 .txt</a>
      </div>
    </div>
    <pre id="logBox" class="log-box">正在加载日志…</pre>
  </div>
  <script>
    let currentDemo = false;
    async function setTheme(n){ await fetch('/api/theme?name='+encodeURIComponent(n),{method:'POST'}); refreshStatus(); }
    async function toggleDemo(){ await fetch('/api/demo?enabled='+(currentDemo?'0':'1'),{method:'POST'}); refreshStatus(); }
    async function sendAction(n){ await fetch('/api/action?name='+encodeURIComponent(n),{method:'POST'}); refreshStatus(); }
    async function refreshLogs(){ try{ const r=await fetch('/api/logs',{cache:'no-store'}); const t=await r.text(); const b=document.getElementById('logBox'); const atB=b.scrollHeight-b.scrollTop-b.clientHeight<40; b.textContent=t; if(atB)b.scrollTop=b.scrollHeight; }catch(e){} }
    async function refreshStatus(){ try{ const r=await fetch('/api/status',{cache:'no-store'}); const d=await r.json(); currentDemo=!!d.demoMode; document.getElementById('statusText').textContent=d.ninebotStatus||'运行中'; document.getElementById('statusDot').classList.toggle('ok',!!d.ninebotConnected); [$themeIdsJs].forEach(t=>{const el=document.getElementById('btn-'+t);if(el)el.classList.toggle('active',d.theme===t);}); const db=document.getElementById('btn-demo'); db.textContent='模拟骑行：'+(currentDemo?'开':'关'); db.classList.toggle('active',currentDemo); const ntb=document.getElementById('btn-nitro'); if(ntb){const ns=d.demoNitroState||'auto';const na=!!d.nitroActive; ntb.textContent=ns==='force'?'氮气预览：常开爆发 ⚡':(ns==='off'?'氮气预览：关':(na?'氮气预览：自动（爆发中⚡）':'氮气预览：自动')); ntb.classList.toggle('nitro-on',ns==='force'||na); ntb.classList.toggle('active',ns==='auto'&&!na);} const curNc=d.nitroColor||'purple'; ['purple','cyan','crimson','gold','emerald','pink','ice','prism'].forEach(c=>{const el=document.getElementById('nc-'+c);if(el)el.classList.toggle('active',curNc===c);}); const nb=document.getElementById('btn-nav'); if(nb){const non=!!d.demoNavEnabled; nb.textContent='模拟导航：'+(non?'开':'关'); nb.classList.toggle('active',non);} const tb=document.getElementById('btn-tpms'); if(tb){const ton=d.demoTirePressureEnabled!==false; tb.textContent='模拟胎压：'+(ton?'开':'关'); tb.classList.toggle('active',ton);} document.getElementById('v-speed').textContent=d.speedKmh.toFixed(1)+' km/h'; document.getElementById('v-power').textContent=typeof d.vehiclePowerWatts==='number'?(Math.round(d.vehiclePowerWatts)+' W'):'-- W'; const bp=d.batterySource==='xiaoha_ble'?'小哈 ':(d.batteryEstimated?'~':''); const bat=typeof d.vehicleBatteryPercent==='number'?bp+d.vehicleBatteryPercent+'%':'--'; const volt=typeof d.vehicleBatteryVoltage==='number'?d.vehicleBatteryVoltage.toFixed(1)+'V':''; const rng=typeof d.vehicleRangeKm==='number'?d.vehicleRangeKm.toFixed(1)+' km':''; const parts=[volt,bat,rng].filter(Boolean); document.getElementById('v-veh').textContent=parts.length?parts.join(' | '):'--'; const tpe=document.getElementById('v-tpms'); if(tpe){tpe.textContent=(typeof d.frontTireBar==='number'||typeof d.rearTireBar==='number')?((typeof d.frontTireBar==='number'?'F '+d.frontTireBar.toFixed(1):'F --')+' · '+(typeof d.rearTireBar==='number'?'R '+d.rearTireBar.toFixed(1):'R --')):'未接入（已拔出）';} document.getElementById('v-stream').textContent=d.ninebotRunning?(d.currentFps.toFixed(1)+' FPS | '+Math.round(d.currentKbps)+' kbps'):'仅预览中'; }catch(e){} }
    refreshStatus(); refreshLogs(); setInterval(refreshStatus,1000); setInterval(refreshLogs,2500);
  </script>
</body>
</html>
            """.trimIndent()
        }
    }
}
