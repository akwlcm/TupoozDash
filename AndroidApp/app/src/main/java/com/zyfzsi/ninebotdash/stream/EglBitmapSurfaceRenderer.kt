// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.stream

import android.graphics.Bitmap
import android.graphics.Canvas
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES20
import android.opengl.GLUtils
import android.view.Surface
import com.zyfzsi.ninebotdash.core.stream.NinebotDashboardModel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Pure `EGL14` + `GLES20` bitmap feeder for hardware `MediaCodec.createInputSurface()`.
 *
 * Why this exists instead of `Surface.lockHardwareCanvas()` or `Surface.lockCanvas(null)`:
 * - `Surface.lockHardwareCanvas()` routes through HWUI `RenderThread -> Surface::enableFrameTimestamps()`,
 *   which triggers an uncatchable native `SIGABRT` (`DEAD_OBJECT` from vendor BufferQueue HIDL) on
 *   Xiaomi / HyperOS Android 12-14 devices (Issues #84 / #95).
 * - `Surface.lockCanvas(null)` connects the CPU software producer (`NATIVE_WINDOW_API_CPU`) to a
 *   hardware encoder input `Surface`, violating the `MediaCodec.createInputSurface()` contract; on
 *   Qualcomm `c2.qti.avc.encoder` / Android 16 devices (Xiaomi MIX Fold 4 & 14 Pro, Issues #106 / #109),
 *   the hardware encoder wedges after the first 3-4 frames and stops emitting output buffers while
 *   blocking `lockCanvas` / `codec.stop()`.
 * - Pure `EGL14` + `GLES20` connects `NATIVE_WINDOW_API_EGL` with `EGL_RECORDABLE_ANDROID` and
 *   strictly monotonic `EGLExt.eglPresentationTimeANDROID` timestamps without ever touching HWUI.
 */
internal class EglBitmapSurfaceRenderer(
    surface: Surface,
    private val width: Int,
    private val height: Int
) {
    private var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
    private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE

    private var programId: Int = 0
    private var textureId: Int = 0
    private var aPosLoc: Int = -1
    private var aTexCoordLoc: Int = -1
    private var uTextureLoc: Int = -1

    private var textureAllocated: Boolean = false
    private var texWidth: Int = 0
    private var texHeight: Int = 0
    private var stagingArgbBitmap: Bitmap? = null
    private var stagingArgbCanvas: Canvas? = null
    private var lastPresentedPtsNs: Long = Long.MIN_VALUE
    private var released: Boolean = false

    private val vertexBuffer: FloatBuffer = ByteBuffer
        .allocateDirect(QUAD_VERTICES.size * 4)
        .order(ByteOrder.nativeOrder())
        .asFloatBuffer()
        .apply {
            put(QUAD_VERTICES)
            position(0)
        }

    init {
        try {
            eglDisplay = SharedEglDisplay.acquire()
            val config = chooseConfig(eglDisplay)
            val ctxAttribs = intArrayOf(
                EGL14.EGL_CONTEXT_CLIENT_VERSION, 2,
                EGL14.EGL_NONE
            )
            val createdCtx = EGL14.eglCreateContext(eglDisplay, config, EGL14.EGL_NO_CONTEXT, ctxAttribs, 0)
            if (createdCtx == null || createdCtx == EGL14.EGL_NO_CONTEXT) {
                throw IllegalStateException("eglCreateContext failed (err=0x${Integer.toHexString(EGL14.eglGetError())})")
            }
            eglContext = createdCtx

            val surfaceAttribs = intArrayOf(EGL14.EGL_NONE)
            val createdSurface = EGL14.eglCreateWindowSurface(eglDisplay, config, surface, surfaceAttribs, 0)
            if (createdSurface == null || createdSurface == EGL14.EGL_NO_SURFACE) {
                throw IllegalStateException("eglCreateWindowSurface failed (err=0x${Integer.toHexString(EGL14.eglGetError())})")
            }
            eglSurface = createdSurface

            ensureCurrent()
            initGlPipeline()
        } catch (t: Throwable) {
            release()
            throw t
        }
    }

    fun render(bitmap: Bitmap) {
        if (released) throw IllegalStateException("EglBitmapSurfaceRenderer already released")
        ensureCurrent()

        val uploadBitmap = ensureArgb8888(bitmap)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textureId)
        val firstAlloc = !textureAllocated || uploadBitmap.width != texWidth || uploadBitmap.height != texHeight
        if (firstAlloc) {
            GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, uploadBitmap, 0)
            val err = GLES20.glGetError()
            if (err != GLES20.GL_NO_ERROR) {
                throw IllegalStateException("glTexImage2D failed (err=0x${Integer.toHexString(err)})")
            }
            texWidth = uploadBitmap.width
            texHeight = uploadBitmap.height
            textureAllocated = true
        } else {
            GLUtils.texSubImage2D(GLES20.GL_TEXTURE_2D, 0, 0, 0, uploadBitmap)
        }

        GLES20.glViewport(0, 0, width, height)
        GLES20.glClearColor(0f, 0f, 0f, 1f)
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)

        if (uploadBitmap.width != width || uploadBitmap.height != height) {
            val fit = NinebotDashboardModel.aspectFitRect(uploadBitmap.width, uploadBitmap.height, width, height)
            val fitX = fit.x.roundToInt().coerceIn(0, max(0, width - 1))
            val fitW = fit.width.roundToInt().coerceIn(1, width - fitX)
            val fitTop = fit.y.roundToInt().coerceIn(0, max(0, height - 1))
            val fitH = fit.height.roundToInt().coerceIn(1, height - fitTop)
            val fitYGl = (height - (fitTop + fitH)).coerceIn(0, max(0, height - fitH))
            GLES20.glViewport(fitX, fitYGl, fitW, fitH)
        }

        GLES20.glUseProgram(programId)
        GLES20.glUniform1i(uTextureLoc, 0)
        GLES20.glEnableVertexAttribArray(aPosLoc)
        GLES20.glEnableVertexAttribArray(aTexCoordLoc)
        vertexBuffer.position(0)
        GLES20.glVertexAttribPointer(aPosLoc, 2, GLES20.GL_FLOAT, false, STRIDE_BYTES, vertexBuffer)
        vertexBuffer.position(2)
        GLES20.glVertexAttribPointer(aTexCoordLoc, 2, GLES20.GL_FLOAT, false, STRIDE_BYTES, vertexBuffer)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)

        val nowNs = System.nanoTime()
        val ptsNs = if (lastPresentedPtsNs == Long.MIN_VALUE) {
            nowNs
        } else {
            max(nowNs, lastPresentedPtsNs + 1_000_000L)
        }
        lastPresentedPtsNs = ptsNs
        EGLExt.eglPresentationTimeANDROID(eglDisplay, eglSurface, ptsNs)

        if (!EGL14.eglSwapBuffers(eglDisplay, eglSurface)) {
            throw IllegalStateException("eglSwapBuffers failed (err=0x${Integer.toHexString(EGL14.eglGetError())})")
        }
    }

    fun release() {
        if (released) return
        released = true

        if (eglDisplay != EGL14.EGL_NO_DISPLAY) {
            if (eglContext != EGL14.EGL_NO_CONTEXT && eglSurface != EGL14.EGL_NO_SURFACE) {
                runCatching {
                    if (EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)) {
                        deleteGlResources()
                    }
                }
            }
            runCatching {
                EGL14.eglMakeCurrent(
                    eglDisplay,
                    EGL14.EGL_NO_SURFACE,
                    EGL14.EGL_NO_SURFACE,
                    EGL14.EGL_NO_CONTEXT
                )
            }
            if (eglSurface != EGL14.EGL_NO_SURFACE) {
                runCatching { EGL14.eglDestroySurface(eglDisplay, eglSurface) }
                eglSurface = EGL14.EGL_NO_SURFACE
            }
            if (eglContext != EGL14.EGL_NO_CONTEXT) {
                runCatching { EGL14.eglDestroyContext(eglDisplay, eglContext) }
                eglContext = EGL14.EGL_NO_CONTEXT
            }
        }
        // Release per-thread EGL state only; NEVER call eglTerminate(EGL_DEFAULT_DISPLAY)
        // because EGL_DEFAULT_DISPLAY is shared process-wide with HWUI / Jetpack Compose.
        runCatching { EGL14.eglReleaseThread() }
        runCatching { stagingArgbBitmap?.recycle() }
        stagingArgbBitmap = null
        stagingArgbCanvas = null
        textureAllocated = false
    }

    private fun ensureCurrent() {
        if (EGL14.eglGetCurrentContext() == eglContext &&
            EGL14.eglGetCurrentSurface(EGL14.EGL_DRAW) == eglSurface &&
            EGL14.eglGetCurrentSurface(EGL14.EGL_READ) == eglSurface
        ) {
            return
        }
        if (!EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)) {
            throw IllegalStateException("eglMakeCurrent failed (err=0x${Integer.toHexString(EGL14.eglGetError())})")
        }
    }

    private fun ensureArgb8888(bitmap: Bitmap): Bitmap {
        if (bitmap.config == Bitmap.Config.ARGB_8888) return bitmap
        val dst = stagingArgbBitmap?.takeIf { it.width == bitmap.width && it.height == bitmap.height }
            ?: Bitmap.createBitmap(bitmap.width, bitmap.height, Bitmap.Config.ARGB_8888).also {
                stagingArgbBitmap?.recycle()
                stagingArgbBitmap = it
                stagingArgbCanvas = Canvas(it)
            }
        stagingArgbCanvas?.drawBitmap(bitmap, 0f, 0f, null)
        return dst
    }

    private fun initGlPipeline() {
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glDisable(GLES20.GL_CULL_FACE)
        GLES20.glDisable(GLES20.GL_BLEND)
        GLES20.glDisable(GLES20.GL_SCISSOR_TEST)
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 4)

        val vs = compileShader(GLES20.GL_VERTEX_SHADER, VERTEX_SHADER)
        val fs = try {
            compileShader(GLES20.GL_FRAGMENT_SHADER, FRAGMENT_SHADER)
        } catch (t: Throwable) {
            GLES20.glDeleteShader(vs)
            throw t
        }
        val prog = GLES20.glCreateProgram()
        if (prog == 0) {
            GLES20.glDeleteShader(vs)
            GLES20.glDeleteShader(fs)
            throw IllegalStateException("glCreateProgram returned 0")
        }
        GLES20.glAttachShader(prog, vs)
        GLES20.glAttachShader(prog, fs)
        GLES20.glLinkProgram(prog)
        GLES20.glDeleteShader(vs)
        GLES20.glDeleteShader(fs)

        val linkStatus = IntArray(1)
        GLES20.glGetProgramiv(prog, GLES20.GL_LINK_STATUS, linkStatus, 0)
        if (linkStatus[0] != GLES20.GL_TRUE) {
            val log = GLES20.glGetProgramInfoLog(prog)
            GLES20.glDeleteProgram(prog)
            throw IllegalStateException("GL program link failed: $log")
        }
        programId = prog

        aPosLoc = GLES20.glGetAttribLocation(prog, "aPos")
        aTexCoordLoc = GLES20.glGetAttribLocation(prog, "aTexCoord")
        uTextureLoc = GLES20.glGetUniformLocation(prog, "uTexture")
        if (aPosLoc < 0 || aTexCoordLoc < 0 || uTextureLoc < 0) {
            throw IllegalStateException("GL shader attribute/uniform lookup failed ($aPosLoc/$aTexCoordLoc/$uTextureLoc)")
        }

        val textures = IntArray(1)
        GLES20.glGenTextures(1, textures, 0)
        if (textures[0] == 0) {
            throw IllegalStateException("glGenTextures returned 0")
        }
        textureId = textures[0]
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textureId)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
    }

    private fun compileShader(type: Int, source: String): Int {
        val shader = GLES20.glCreateShader(type)
        if (shader == 0) {
            throw IllegalStateException("glCreateShader($type) returned 0")
        }
        GLES20.glShaderSource(shader, source)
        GLES20.glCompileShader(shader)
        val status = IntArray(1)
        GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, status, 0)
        if (status[0] != GLES20.GL_TRUE) {
            val log = GLES20.glGetShaderInfoLog(shader)
            GLES20.glDeleteShader(shader)
            throw IllegalStateException("GL shader compile($type) failed: $log")
        }
        return shader
    }

    private fun deleteGlResources() {
        if (textureId != 0) {
            GLES20.glDeleteTextures(1, intArrayOf(textureId), 0)
            textureId = 0
        }
        if (programId != 0) {
            GLES20.glDeleteProgram(programId)
            programId = 0
        }
    }

    private fun chooseConfig(display: EGLDisplay): EGLConfig {
        val withRecordable = intArrayOf(
            EGL14.EGL_RED_SIZE, 8,
            EGL14.EGL_GREEN_SIZE, 8,
            EGL14.EGL_BLUE_SIZE, 8,
            EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT,
            EGL_RECORDABLE_ANDROID, 1,
            EGL14.EGL_NONE
        )
        val withoutRecordable = intArrayOf(
            EGL14.EGL_RED_SIZE, 8,
            EGL14.EGL_GREEN_SIZE, 8,
            EGL14.EGL_BLUE_SIZE, 8,
            EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT,
            EGL14.EGL_NONE
        )
        val configs = arrayOfNulls<EGLConfig>(1)
        val numConfigs = IntArray(1)
        if (EGL14.eglChooseConfig(display, withRecordable, 0, configs, 0, 1, numConfigs, 0) &&
            numConfigs[0] > 0 && configs[0] != null
        ) {
            return configs[0]!!
        }
        if (EGL14.eglChooseConfig(display, withoutRecordable, 0, configs, 0, 1, numConfigs, 0) &&
            numConfigs[0] > 0 && configs[0] != null
        ) {
            return configs[0]!!
        }
        throw IllegalStateException("eglChooseConfig found no matching ES2 config (err=0x${Integer.toHexString(EGL14.eglGetError())})")
    }

    private object SharedEglDisplay {
        private var display: EGLDisplay = EGL14.EGL_NO_DISPLAY

        @Synchronized
        fun acquire(): EGLDisplay {
            if (display != EGL14.EGL_NO_DISPLAY) return display
            val d = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            if (d == null || d == EGL14.EGL_NO_DISPLAY) {
                throw IllegalStateException("eglGetDisplay(DEFAULT) failed")
            }
            val version = IntArray(2)
            if (!EGL14.eglInitialize(d, version, 0, version, 1)) {
                throw IllegalStateException("eglInitialize failed (err=0x${Integer.toHexString(EGL14.eglGetError())})")
            }
            display = d
            return d
        }
    }

    companion object {
        private const val EGL_RECORDABLE_ANDROID = 0x3142
        private const val STRIDE_BYTES = 4 * 4

        // Interleaved (x, y, u, v) for GL_TRIANGLE_STRIP.
        // GLUtils.texImage2D maps Bitmap top row to v=0 and bottom row to v=1,
        // whereas OpenGL NDC maps y=+1 to top and y=-1 to bottom.
        private val QUAD_VERTICES = floatArrayOf(
            -1f, -1f, 0f, 1f,
             1f, -1f, 1f, 1f,
            -1f,  1f, 0f, 0f,
             1f,  1f, 1f, 0f
        )

        private const val VERTEX_SHADER = """
            attribute vec2 aPos;
            attribute vec2 aTexCoord;
            varying vec2 vTexCoord;
            void main() {
                gl_Position = vec4(aPos, 0.0, 1.0);
                vTexCoord = aTexCoord;
            }
        """

        private const val FRAGMENT_SHADER = """
            precision mediump float;
            uniform sampler2D uTexture;
            varying vec2 vTexCoord;
            void main() {
                gl_FragColor = texture2D(uTexture, vTexCoord);
            }
        """
    }
}
