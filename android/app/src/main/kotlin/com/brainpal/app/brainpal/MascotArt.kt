package com.brainpal.app.brainpal

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.view.View

/**
 * Our own peach brain mascot, drawn in code (same art as the Flutter BrainMascotPainter).
 * Design box is 100 x 84.
 */
object MascotArt {
    const val HAPPY = 0
    const val OKAY = 1
    const val TIRED = 2
    const val PANIC = 3

    /** under 40% happy, under 70% okay, under 100% tired, at/over the limit panic */
    fun moodFor(count: Int, limit: Int): Int {
        if (limit <= 0) return HAPPY
        val f = count.toFloat() / limit
        return when {
            f >= 1f -> PANIC
            f >= 0.7f -> TIRED
            f >= 0.4f -> OKAY
            else -> HAPPY
        }
    }

    private val BODY = Color.parseColor("#F7B79B")
    private val OUTLINE = Color.parseColor("#C9714F")
    private val FOLD = Color.parseColor("#D98A68")
    private val INK = Color.parseColor("#2B1608")
    private val CHEEK = Color.parseColor("#EE8C7A")
    private val DROP = Color.parseColor("#9FD3F0")

    private val bodyPath: Path = Path().apply {
        moveTo(22f, 70f)
        cubicTo(6f, 68f, 4f, 48f, 14f, 42f)
        cubicTo(6f, 30f, 16f, 14f, 30f, 18f)
        cubicTo(34f, 6f, 52f, 4f, 58f, 14f)
        cubicTo(68f, 6f, 86f, 12f, 84f, 28f)
        cubicTo(98f, 32f, 98f, 54f, 86f, 60f)
        cubicTo(88f, 74f, 72f, 80f, 62f, 74f)
        cubicTo(56f, 82f, 36f, 82f, 30f, 74f)
        cubicTo(27f, 72f, 24f, 71f, 22f, 70f)
        close()
    }

    private fun fill(c: Int) = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = c; style = Paint.Style.FILL }
    private fun stroke(c: Int, w: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = c; style = Paint.Style.STROKE; strokeWidth = w
        strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
    }

    /** Draws the mascot centred inside [w] x [h]. */
    fun draw(canvas: Canvas, w: Float, h: Float, mood: Int) {
        val s = minOf(w / 100f, h / 84f)
        canvas.save()
        canvas.translate((w - 100f * s) / 2f, (h - 84f * s) / 2f)
        canvas.scale(s, s)

        canvas.drawPath(bodyPath, fill(BODY))
        canvas.drawPath(bodyPath, stroke(OUTLINE, 2.5f))
        val fold = stroke(FOLD, 2.5f)
        canvas.drawPath(Path().apply { moveTo(50f, 16f); cubicTo(46f, 26f, 54f, 30f, 50f, 40f) }, fold)
        canvas.drawPath(Path().apply { moveTo(28f, 30f); cubicTo(34f, 32f, 34f, 38f, 30f, 42f) }, fold)
        canvas.drawPath(Path().apply { moveTo(74f, 30f); cubicTo(68f, 32f, 68f, 38f, 72f, 42f) }, fold)

        val ink = fill(INK)
        val line = stroke(INK, 3f)
        val white = fill(Color.WHITE)

        fun drop(x: Float, y: Float) {
            canvas.drawPath(Path().apply {
                moveTo(x, y)
                quadTo(x + 4f, y + 6f, x, y + 8f)
                quadTo(x - 4f, y + 6f, x, y)
                close()
            }, fill(DROP))
        }

        when (mood) {
            OKAY -> {
                canvas.drawCircle(38f, 50f, 5f, ink); canvas.drawCircle(62f, 50f, 5f, ink)
                canvas.drawCircle(40f, 48f, 1.6f, white); canvas.drawCircle(64f, 48f, 1.6f, white)
                canvas.drawLine(43f, 63f, 57f, 63f, line)
            }
            TIRED -> {
                canvas.drawLine(32f, 50f, 44f, 50f, line); canvas.drawLine(56f, 50f, 68f, 50f, line)
                val brow = stroke(INK, 2f)
                canvas.drawPath(Path().apply { moveTo(33f, 47f); quadTo(38f, 43f, 43f, 46f) }, brow)
                canvas.drawPath(Path().apply { moveTo(57f, 46f); quadTo(62f, 43f, 67f, 47f) }, brow)
                canvas.drawOval(RectF(46f, 60f, 54f, 66f), ink)
                drop(80f, 22f)
            }
            PANIC -> {
                val rim = stroke(INK, 2f)
                for (x in floatArrayOf(38f, 62f)) {
                    canvas.drawCircle(x, 50f, 7f, white)
                    canvas.drawCircle(x, 50f, 7f, rim)
                    canvas.drawCircle(x, 51f, 3f, ink)
                }
                canvas.drawPath(Path().apply {
                    moveTo(40f, 66f); quadTo(45f, 61f, 50f, 66f); quadTo(55f, 71f, 60f, 66f)
                }, line)
                drop(14f, 26f); drop(86f, 26f)
            }
            else -> {
                canvas.drawCircle(38f, 50f, 5f, ink); canvas.drawCircle(62f, 50f, 5f, ink)
                canvas.drawCircle(40f, 48f, 1.6f, white); canvas.drawCircle(64f, 48f, 1.6f, white)
                canvas.drawOval(RectF(24f, 57f, 34f, 63f), fill(CHEEK))
                canvas.drawOval(RectF(66f, 57f, 76f, 63f), fill(CHEEK))
                canvas.drawPath(Path().apply { moveTo(42f, 60f); quadTo(50f, 68f, 58f, 60f) }, line)
            }
        }
        canvas.restore()
    }

    /** Mascot as a bitmap (for home screen widgets, which can't use custom views). */
    fun bitmap(widthPx: Int, mood: Int): Bitmap {
        val w = widthPx.coerceAtLeast(8)
        val h = (w * 0.84f).toInt().coerceAtLeast(8)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        draw(Canvas(bmp), w.toFloat(), h.toFloat(), mood)
        return bmp
    }
}

/** A plain View that shows the mascot; call [setMood] to change the face. */
class MascotView(context: Context) : View(context) {
    private var mood = MascotArt.HAPPY

    fun setMood(m: Int) {
        if (m != mood) {
            mood = m
            invalidate()
        }
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        MascotArt.draw(canvas, width.toFloat(), height.toFloat(), mood)
    }
}
