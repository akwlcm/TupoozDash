// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.renderer

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import com.zyfzsi.ninebotdash.core.telemetry.CustomWallpaperConfig
import java.util.EnumMap
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Pure Android software `Canvas` implementation of `DashCanvas`.
 *
 * Rendering onto an `ARGB_8888` Bitmap via software `Canvas` guarantees 100% consistent
 * `setShadowLayer`, `Path.FillType.EVEN_ODD`, `Paint.getFillPath`, `LinearGradient`, and
 * `RadialGradient` output across all Android OEM GPUs (Qualcomm, MediaTek, Exynos, Kirin).
 */
class AndroidDashCanvas(
    private var canvas: Canvas,
    override var screen: DashScreenProfile = DashScreenProfile.FIVE_INCH,
    private val imageProvider: ((String) -> Bitmap?)? = null,
    private val typefaceProvider: ((DashFontDesign) -> Typeface?)? = null
) : DashCanvas {

    private var customWallpaperBitmap: Bitmap? = null
    private var customWallpaperConfig: CustomWallpaperConfig? = null

    fun bind(
        newCanvas: Canvas,
        newScreen: DashScreenProfile,
        wallpaperBitmap: Bitmap? = null,
        wallpaperConfig: CustomWallpaperConfig? = null
    ) {
        canvas = newCanvas
        screen = newScreen
        customWallpaperBitmap = wallpaperBitmap
        customWallpaperConfig = wallpaperConfig
        shadowStack.clear()
        currentShadow = null
        fontDesignStack.clear()
        currentFontDesign = DashFontDesign.STANDARD
    }

    override val hasCustomWallpaper: Boolean
        get() {
            val bmp = customWallpaperBitmap
            return bmp != null && !bmp.isRecycled && customWallpaperConfig != null
        }

    override fun drawCustomWallpaper(rect: DashRect) {
        val bmp = customWallpaperBitmap ?: return
        val cfg = customWallpaperConfig ?: return
        if (rect.width <= 0.0 || rect.height <= 0.0 || bmp.isRecycled) return
        val dest = computeWallpaperDrawRect(
            imageWidth = bmp.width.toDouble(),
            imageHeight = bmp.height.toDouble(),
            target = rect,
            zoom = cfg.zoom,
            offsetX = cfg.offsetX,
            offsetY = cfg.offsetY
        )
        canvas.save()
        canvas.clipRect(
            rect.minX.toFloat(),
            rect.minY.toFloat(),
            rect.maxX.toFloat(),
            rect.maxY.toFloat()
        )
        tempRectF.set(
            dest.minX.toFloat(),
            dest.minY.toFloat(),
            dest.maxX.toFloat(),
            dest.maxY.toFloat()
        )
        bitmapPaint.alpha = 255
        bitmapPaint.xfermode = null
        canvas.drawBitmap(bmp, null, tempRectF, bitmapPaint)
        canvas.restore()
    }

    private data class ShadowState(val blur: Float, val colorInt: Int)

    private val shadowStack = ArrayDeque<ShadowState?>()
    private var currentShadow: ShadowState? = null
    private val fontDesignStack = ArrayDeque<DashFontDesign>()
    private var currentFontDesign: DashFontDesign = DashFontDesign.STANDARD

    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
    }
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
    }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
        style = Paint.Style.FILL
        textAlign = Paint.Align.LEFT
    }
    private val bitmapPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val additiveXfermode = PorterDuffXfermode(PorterDuff.Mode.ADD)
    private val tempRectF = RectF()
    private val tempTextBounds = Rect()

    override fun save() {
        canvas.save()
        shadowStack.addLast(currentShadow)
        fontDesignStack.addLast(currentFontDesign)
    }

    override fun restore() {
        canvas.restore()
        currentShadow = if (shadowStack.isNotEmpty()) shadowStack.removeLast() else null
        currentFontDesign = if (fontDesignStack.isNotEmpty()) fontDesignStack.removeLast() else DashFontDesign.STANDARD
    }

    override fun setFontDesign(design: DashFontDesign) {
        currentFontDesign = design
    }

    override fun translate(dx: Double, dy: Double) {
        canvas.translate(dx.toFloat(), dy.toFloat())
    }

    override fun scale(sx: Double, sy: Double) {
        canvas.scale(sx.toFloat(), sy.toFloat())
    }

    override fun clipRect(rect: DashRect) {
        canvas.clipRect(rect.minX.toFloat(), rect.minY.toFloat(), rect.maxX.toFloat(), rect.maxY.toFloat())
    }

    override fun clipPath(path: DashPath, evenOdd: Boolean) {
        val p = toAndroidPath(path)
        p.fillType = if (evenOdd) Path.FillType.EVEN_ODD else Path.FillType.WINDING
        canvas.clipPath(p)
    }

    override fun clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {
        val src = toAndroidPath(path)
        val helper = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = lineWidth.toFloat()
            strokeCap = toAndroidCap(cap)
            strokeJoin = toAndroidJoin(join)
        }
        val strokedOutline = Path()
        helper.getFillPath(src, strokedOutline)
        canvas.clipPath(strokedOutline)
    }

    override fun clipOutKeepouts() {
        val sp = screen
        val safeMinX = sp.leftInset.toFloat()
        val safeMinY = sp.topInset.toFloat()
        val safeMaxX = (sp.width - sp.rightInset).toFloat()
        val safeMaxY = (sp.height - sp.bottomInset).toFloat()
        canvas.clipRect(safeMinX, safeMinY, safeMaxX, safeMaxY)

        fun subtractRect(r: DashRect) {
            val x0 = r.minX.coerceIn(0.0, sp.width).toFloat()
            val y0 = r.minY.coerceIn(0.0, sp.height).toFloat()
            val x1 = r.maxX.coerceIn(0.0, sp.width).toFloat()
            val y1 = r.maxY.coerceIn(0.0, sp.height).toFloat()
            if (x1 <= x0 || y1 <= y0) return
            val p = Path()
            p.addRect(0f, 0f, sp.width.toFloat(), sp.height.toFloat(), Path.Direction.CW)
            p.addRect(x0, y0, x1, y1, Path.Direction.CW)
            p.fillType = Path.FillType.EVEN_ODD
            canvas.clipPath(p)
        }

        sp.floatingKeepout?.let { subtractRect(it) }
        for (extra in sp.extraKeepouts) {
            subtractRect(extra)
        }
    }

    override fun clipOutNinebotKeepouts() {
        clipOutKeepouts()
    }

    override fun setShadow(blur: Double, color: DashColor) {
        currentShadow = ShadowState(blur = max(0.5f, (blur * 0.85).toFloat()), colorInt = toArgb(color))
    }

    override fun clearShadow() {
        currentShadow = null
    }

    override fun fillRect(rect: DashRect, color: DashColor) {
        prepareFillPaint(color)
        canvas.drawRect(rect.minX.toFloat(), rect.minY.toFloat(), rect.maxX.toFloat(), rect.maxY.toFloat(), fillPaint)
    }

    override fun fillPath(path: DashPath, color: DashColor) {
        prepareFillPaint(color)
        canvas.drawPath(toAndroidPath(path), fillPaint)
    }

    override fun strokePath(
        path: DashPath,
        color: DashColor,
        lineWidth: Double,
        cap: DashLineCap,
        join: DashLineJoin,
        dash: List<Double>?
    ) {
        prepareStrokePaint(color, lineWidth, cap, join, dash)
        canvas.drawPath(toAndroidPath(path), strokePaint)
    }

    override fun fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) {
        prepareFillPaint(color)
        canvas.drawCircle(cx.toFloat(), cy.toFloat(), radius.toFloat(), fillPaint)
    }

    override fun drawLine(
        x1: Double,
        y1: Double,
        x2: Double,
        y2: Double,
        color: DashColor,
        width: Double,
        cap: DashLineCap
    ) {
        prepareStrokePaint(color, width, cap, DashLineJoin.MITER, null)
        canvas.drawLine(x1.toFloat(), y1.toFloat(), x2.toFloat(), y2.toFloat(), strokePaint)
    }

    override fun drawArc(
        cx: Double,
        cy: Double,
        radius: Double,
        startDeg: Double,
        endDeg: Double,
        color: DashColor,
        lineWidth: Double,
        cap: DashLineCap
    ) {
        prepareStrokePaint(color, lineWidth, cap, DashLineJoin.MITER, null)
        val r = radius.toFloat()
        tempRectF.set(cx.toFloat() - r, cy.toFloat() - r, cx.toFloat() + r, cy.toFloat() + r)
        val sweep = (endDeg - startDeg).toFloat()
        canvas.drawArc(tempRectF, startDeg.toFloat(), sweep, false, strokePaint)
    }

    override fun drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        tempRectF.set(rect.minX.toFloat(), rect.minY.toFloat(), rect.maxX.toFloat(), rect.maxY.toFloat())
        val rad = radius.toFloat()
        prepareFillPaint(fill)
        canvas.drawRoundRect(tempRectF, rad, rad, fillPaint)
        prepareStrokePaint(stroke, 1.2, DashLineCap.BUTT, DashLineJoin.MITER, null)
        canvas.drawRoundRect(tempRectF, rad, rad, strokePaint)
    }

    override fun drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        drawPill(rect, fill, stroke, radius)
    }

    override fun drawGlassCard(rect: DashRect) {
        drawSolidCard(
            rect = rect,
            fill = rgba(16.0, 24.0, 42.0, 0.78),
            stroke = rgba(95.0, 165.0, 255.0, 0.22),
            radius = 16.0
        )
    }

    override fun fillLinearGradient(
        rect: DashRect,
        x1: Double,
        y1: Double,
        x2: Double,
        y2: Double,
        colors: List<DashColor>,
        locations: List<Double>?
    ) {
        if (colors.isEmpty()) return
        val intColors = IntArray(colors.size) { toArgb(colors[it]) }
        val stops = locations?.let { loc -> FloatArray(loc.size) { loc[it].toFloat() } }
        val sx = x1.toFloat()
        val sy = y1.toFloat()
        var ex = x2.toFloat()
        var ey = y2.toFloat()
        if (sx == ex && sy == ey) {
            ey += 1f
        }
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            shader = LinearGradient(sx, sy, ex, ey, intColors, stops, Shader.TileMode.CLAMP)
        }
        canvas.drawRect(rect.minX.toFloat(), rect.minY.toFloat(), rect.maxX.toFloat(), rect.maxY.toFloat(), paint)
    }

    override fun drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {
        drawRadialGradient(
            cx = cx,
            cy = cy,
            radius = radius,
            colors = listOf(innerColor, outerColor),
            locations = listOf(0.0, 1.0)
        )
    }

    override fun drawRadialGradient(
        cx: Double,
        cy: Double,
        radius: Double,
        colors: List<DashColor>,
        locations: List<Double>
    ) {
        if (colors.isEmpty() || radius <= 0.0) return
        val intColors = IntArray(colors.size) { toArgb(colors[it]) }
        val stops = FloatArray(locations.size) { locations[it].toFloat() }
        val r = max(0.5f, radius.toFloat())
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            shader = RadialGradient(cx.toFloat(), cy.toFloat(), r, intColors, stops, Shader.TileMode.CLAMP)
        }
        canvas.drawCircle(cx.toFloat(), cy.toFloat(), r, paint)
    }

    override fun drawText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        weight: DashFontWeight,
        color: DashColor,
        align: DashTextAlign,
        monoDigits: Boolean,
        glowColor: DashColor?,
        skew: Double,
        kern: Double,
        strokeColor: DashColor?,
        strokeWidthPercent: Double
    ) {
        if (text.isEmpty()) return
        val effectiveSize = if (glowColor != null && size >= 36.0) {
            kotlin.math.round(size / 2.0) * 2.0
        } else {
            size
        }
        configureTextPaint(textPaint, effectiveSize, weight, monoDigits, skew, kern)
        val measured = measureLineWidth(textPaint, text, kern)
        val drawX = alignedX(x, measured, align)
        val capH = measureCapHeight(textPaint, effectiveSize)
        val baselineY = y.toFloat() + capH * 0.5f

        val shadowRadius = if (kern != 0.0) 10f else 12f

        if (strokeColor != null && strokeWidthPercent != 0.0) {
            val sPaint = Paint(textPaint).apply {
                style = Paint.Style.STROKE
                strokeWidth = (abs(strokeWidthPercent) / 100.0 * size).toFloat()
                strokeJoin = Paint.Join.ROUND
                this.color = toArgb(strokeColor)
                if (glowColor != null) {
                    setShadowLayer(shadowRadius, 0f, 0f, toArgb(glowColor))
                } else {
                    clearShadowLayer()
                }
            }
            canvas.drawText(text, drawX, baselineY, sPaint)

            // If strokeWidthPercent < 0 (CoreText convention: stroke AND fill), also draw fill pass
            if (strokeWidthPercent < 0.0) {
                textPaint.style = Paint.Style.FILL
                textPaint.color = toArgb(color)
                textPaint.clearShadowLayer()
                canvas.drawText(text, drawX, baselineY, textPaint)
            }
            return
        }

        textPaint.style = Paint.Style.FILL
        textPaint.color = toArgb(color)
        if (glowColor != null) {
            textPaint.setShadowLayer(shadowRadius, 0f, 0f, toArgb(glowColor))
        } else {
            textPaint.clearShadowLayer()
        }
        canvas.drawText(text, drawX, baselineY, textPaint)
        if (glowColor != null) {
            textPaint.clearShadowLayer()
        }
    }

    override fun drawGradientText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        colors: List<DashColor>,
        glowColor: DashColor,
        skew: Double,
        align: DashTextAlign,
        kern: Double,
        horizontal: Boolean
    ) {
        if (text.isEmpty()) return
        configureTextPaint(textPaint, size, DashFontWeight.HEAVY, monoDigits = true, skew = skew, kern = kern)
        val width = measureLineWidth(textPaint, text, kern)
        val x0 = alignedX(x, width, align)
        val cap = measureCapHeight(textPaint, size)
        val baseline = y.toFloat() + cap * 0.5f

        val fallback = colors.lastOrNull() ?: rgba(255.0, 255.0, 255.0)

        // 1. Glow pass
        textPaint.shader = null
        textPaint.color = toArgb(fallback)
        textPaint.setShadowLayer(if (size > 60.0) 22f else 10f, 0f, 0f, toArgb(glowColor))
        canvas.drawText(text, x0, baseline, textPaint)
        textPaint.clearShadowLayer()

        // 2. Gradient pass
        if (colors.size >= 2) {
            val intColors = IntArray(colors.size) { toArgb(colors[it]) }
            val grad = if (horizontal) {
                LinearGradient(x0, baseline, x0 + max(1f, width), baseline, intColors, null, Shader.TileMode.CLAMP)
            } else {
                LinearGradient(x0, baseline - cap, x0, baseline, intColors, null, Shader.TileMode.CLAMP)
            }
            textPaint.shader = grad
            canvas.drawText(text, x0, baseline, textPaint)
            textPaint.shader = null
        }
    }

    override fun drawImage(
        name: String,
        cx: Double,
        cy: Double,
        width: Double,
        height: Double,
        anchorX: Double,
        anchorY: Double,
        rotationDeg: Double,
        scaleX: Double,
        scaleY: Double,
        alpha: Double,
        additive: Boolean
    ) {
        if (alpha <= 0.004 || width <= 0.0 || height <= 0.0) return
        val bmp = imageProvider?.invoke(name) ?: return
        canvas.save()
        canvas.translate(cx.toFloat(), cy.toFloat())
        if (rotationDeg != 0.0) {
            canvas.rotate(rotationDeg.toFloat())
        }
        if (scaleX != 1.0 || scaleY != 1.0) {
            canvas.scale(scaleX.toFloat(), scaleY.toFloat())
        }
        val left = (-width * anchorX).toFloat()
        val top = (-height * anchorY).toFloat()
        tempRectF.set(left, top, left + width.toFloat(), top + height.toFloat())
        bitmapPaint.alpha = (alpha.coerceIn(0.0, 1.0) * 255.0).roundToInt()
        bitmapPaint.xfermode = if (additive) additiveXfermode else null
        canvas.drawBitmap(bmp, null, tempRectF, bitmapPaint)
        bitmapPaint.xfermode = null
        canvas.restore()
    }

    // MARK: - Internal Helpers

    private fun prepareFillPaint(color: DashColor) {
        fillPaint.shader = null
        fillPaint.color = toArgb(color)
        val sh = currentShadow
        if (sh != null) {
            fillPaint.setShadowLayer(sh.blur, 0f, 0f, sh.colorInt)
        } else {
            fillPaint.clearShadowLayer()
        }
    }

    private fun prepareStrokePaint(
        color: DashColor,
        lineWidth: Double,
        cap: DashLineCap,
        join: DashLineJoin,
        dash: List<Double>?
    ) {
        strokePaint.shader = null
        strokePaint.color = toArgb(color)
        strokePaint.strokeWidth = lineWidth.toFloat()
        strokePaint.strokeCap = toAndroidCap(cap)
        strokePaint.strokeJoin = toAndroidJoin(join)
        strokePaint.pathEffect = if (!dash.isNullOrEmpty()) {
            val arr = if (dash.size >= 2) {
                FloatArray(dash.size) { dash[it].toFloat() }
            } else {
                floatArrayOf(dash[0].toFloat(), dash[0].toFloat())
            }
            DashPathEffect(arr, 0f)
        } else {
            null
        }
        val sh = currentShadow
        if (sh != null) {
            strokePaint.setShadowLayer(sh.blur, 0f, 0f, sh.colorInt)
        } else {
            strokePaint.clearShadowLayer()
        }
    }

    private fun configureTextPaint(
        paint: Paint,
        size: Double,
        weight: DashFontWeight,
        monoDigits: Boolean,
        skew: Double,
        kern: Double
    ) {
        paint.shader = null
        paint.style = Paint.Style.FILL
        paint.typeface = when (currentFontDesign) {
            DashFontDesign.MECHA -> typefaceProvider?.invoke(DashFontDesign.MECHA) ?: Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            DashFontDesign.SERIF_OS -> Typeface.create(Typeface.SERIF, Typeface.BOLD)
            DashFontDesign.STANDARD -> typefaceFor(weight)
        }
        paint.textSize = size.toFloat()
        paint.fontFeatureSettings = if (monoDigits) "tnum" else null
        // CoreGraphics positive skew leans top right; Android negative textSkewX leans top right.
        paint.textSkewX = (-skew).toFloat()
        paint.letterSpacing = if (kern != 0.0 && size > 0.0) (kern / size).toFloat() else 0f
    }

    private fun measureLineWidth(paint: Paint, text: String, kern: Double): Float {
        var w = paint.measureText(text)
        if (kern != 0.0) {
            w = max(0f, w - kern.toFloat())
        }
        return w
    }

    private fun alignedX(x: Double, width: Float, align: DashTextAlign): Float = when (align) {
        DashTextAlign.LEFT -> x.toFloat()
        DashTextAlign.CENTER -> x.toFloat() - width * 0.5f
        DashTextAlign.RIGHT -> x.toFloat() - width
    }

    private fun measureCapHeight(paint: Paint, size: Double): Float {
        paint.getTextBounds("0", 0, 1, tempTextBounds)
        val h = tempTextBounds.height().toFloat()
        return if (h > 0f) h else (size * 0.72).toFloat()
    }

    private fun toArgb(c: DashColor): Int {
        val a = (c.a.coerceIn(0.0, 1.0) * 255.0).roundToInt()
        val r = c.r.coerceIn(0.0, 255.0).roundToInt()
        val g = c.g.coerceIn(0.0, 255.0).roundToInt()
        val b = c.b.coerceIn(0.0, 255.0).roundToInt()
        return Color.argb(a, r, g, b)
    }

    private fun toAndroidCap(cap: DashLineCap): Paint.Cap = when (cap) {
        DashLineCap.BUTT -> Paint.Cap.BUTT
        DashLineCap.ROUND -> Paint.Cap.ROUND
        DashLineCap.SQUARE -> Paint.Cap.SQUARE
    }

    private fun toAndroidJoin(join: DashLineJoin): Paint.Join = when (join) {
        DashLineJoin.MITER -> Paint.Join.MITER
        DashLineJoin.ROUND -> Paint.Join.ROUND
        DashLineJoin.BEVEL -> Paint.Join.BEVEL
    }

    private fun toAndroidPath(path: DashPath): Path {
        val out = Path()
        for (op in path.ops) {
            when (op) {
                is DashPathOp.MoveTo -> out.moveTo(op.x.toFloat(), op.y.toFloat())
                is DashPathOp.LineTo -> out.lineTo(op.x.toFloat(), op.y.toFloat())
                is DashPathOp.QuadTo -> out.quadTo(op.cpx.toFloat(), op.cpy.toFloat(), op.x.toFloat(), op.y.toFloat())
                is DashPathOp.AddRect -> out.addRect(
                    op.rect.minX.toFloat(),
                    op.rect.minY.toFloat(),
                    op.rect.maxX.toFloat(),
                    op.rect.maxY.toFloat(),
                    Path.Direction.CW
                )
                is DashPathOp.AddRoundedRect -> out.addRoundRect(
                    op.rect.minX.toFloat(),
                    op.rect.minY.toFloat(),
                    op.rect.maxX.toFloat(),
                    op.rect.maxY.toFloat(),
                    op.radius.toFloat(),
                    op.radius.toFloat(),
                    Path.Direction.CW
                )
                DashPathOp.Close -> out.close()
            }
        }
        return out
    }

    companion object {
        private val typefaceCache = EnumMap<DashFontWeight, Typeface>(DashFontWeight::class.java)

        private fun typefaceFor(weight: DashFontWeight): Typeface {
            typefaceCache[weight]?.let { return it }
            val tf = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val numeric = when (weight) {
                    DashFontWeight.MEDIUM -> 500
                    DashFontWeight.SEMIBOLD -> 600
                    DashFontWeight.BOLD -> 700
                    DashFontWeight.HEAVY -> 900
                }
                Typeface.create(Typeface.SANS_SERIF, numeric, false)
            } else {
                when (weight) {
                    DashFontWeight.MEDIUM -> Typeface.create("sans-serif-medium", Typeface.NORMAL)
                    DashFontWeight.SEMIBOLD -> Typeface.create("sans-serif-medium", Typeface.BOLD)
                    DashFontWeight.BOLD -> Typeface.DEFAULT_BOLD
                    DashFontWeight.HEAVY -> Typeface.create("sans-serif-black", Typeface.BOLD)
                }
            }
            typefaceCache[weight] = tf
            return tf
        }
    }
}
