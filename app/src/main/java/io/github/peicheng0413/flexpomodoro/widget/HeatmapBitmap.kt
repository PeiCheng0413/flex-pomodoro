package io.github.peicheng0413.flexpomodoro.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import androidx.compose.ui.graphics.toArgb
import androidx.core.graphics.ColorUtils
import io.github.peicheng0413.flexpomodoro.habit.weekStart
import io.github.peicheng0413.flexpomodoro.ui.DarkStateColors
import io.github.peicheng0413.flexpomodoro.ui.LightStateColors
import java.time.LocalDate

/** 小工具熱圖的一組配色：四階格子色、月份文字、今天外框。 */
class HeatPalette(val levels: IntArray, val label: Int, val today: Int)

/**
 * 把熱圖畫成點陣圖給小工具用（小工具不能跑 Compose，格子太多也不適合拆成一格一個 View）。
 * 版面和 App 裡的熱圖一致：一欄一週、星期一在上、最新的一週靠右，月份標在包含 1 號的那一欄。
 */
object HeatmapBitmap {
    /** 淺色、深色兩組配色。底色取系統 Material You 色盤，綠色和 App 的休息綠一致。 */
    fun palettes(context: Context): Pair<HeatPalette, HeatPalette> {
        fun c(id: Int) = context.getColor(id)
        val light = HeatPalette(
            levels = gradient(c(android.R.color.system_neutral2_100), LightStateColors.rest.toArgb()),
            label = c(android.R.color.system_neutral2_600),
            today = c(android.R.color.system_neutral1_900),
        )
        val dark = HeatPalette(
            levels = gradient(c(android.R.color.system_neutral2_800), DarkStateColors.rest.toArgb()),
            label = c(android.R.color.system_neutral2_300),
            today = c(android.R.color.system_neutral1_50),
        )
        return light to dark
    }

    private fun gradient(empty: Int, green: Int) = intArrayOf(
        empty, ColorUtils.blendARGB(empty, green, 0.35f), ColorUtils.blendARGB(empty, green, 0.65f), green,
    )

    /**
     * @param weekMet 每欄下方的週達標綠條；null 表示不畫（總表）
     */
    fun render(
        widthPx: Int,
        heightPx: Int,
        density: Float,
        palette: HeatPalette,
        today: LocalDate,
        level: (LocalDate) -> Int,
        weekMet: ((LocalDate) -> Boolean)?,
    ): Bitmap {
        val bitmap = Bitmap.createBitmap(widthPx.coerceAtLeast(1), heightPx.coerceAtLeast(1), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val monthRow = 14 * density
        val marker = if (weekMet != null) 7 * density else 0f
        // 格子大小由高度決定，最大 20dp；寬度決定放幾週
        val step = ((heightPx - monthRow - marker) / 7f).coerceIn(4 * density, 20 * density)
        val cell = step * 0.82f
        val gap = step - cell
        val weeks = ((widthPx + gap) / step).toInt().coerceAtLeast(1)
        val left = widthPx - (weeks * step - gap)
        val thisWeek = today.weekStart()
        val start = thisWeek.minusWeeks(weeks - 1L)
        val radius = cell * 0.2f

        val fill = Paint(Paint.ANTI_ALIAS_FLAG)
        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1.5f * density
            color = palette.today
        }
        val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.label
            textSize = 11 * density
        }
        val rect = RectF()
        var lastLabelCol = -10

        for (col in 0 until weeks) {
            val monday = start.plusWeeks(col.toLong())
            val x = left + col * step
            val first = (0L until 7L).map { monday.plusDays(it) }.firstOrNull { it.dayOfMonth == 1 }
            if (first != null && col - lastLabelCol >= 3 && x + 2 * step < widthPx) {
                canvas.drawText("${first.monthValue}月", x, monthRow * 0.8f, text)
                lastLabelCol = col
            }
            for (row in 0 until 7) {
                val date = monday.plusDays(row.toLong())
                if (date.isAfter(today)) break
                val y = monthRow + row * step
                rect.set(x, y, x + cell, y + cell)
                fill.color = palette.levels[level(date).coerceIn(0, 3)]
                canvas.drawRoundRect(rect, radius, radius, fill)
                if (date == today) canvas.drawRoundRect(rect, radius, radius, stroke)
            }
            if (weekMet != null) {
                val met = weekMet(monday)
                // 本週還沒達標不畫，免得看起來像失敗
                if (met || monday != thisWeek) {
                    val y = monthRow + 7 * step - gap + 3 * density
                    rect.set(x, y, x + cell, y + 4 * density)
                    fill.color = if (met) palette.levels[3] else palette.levels[0]
                    canvas.drawRoundRect(rect, 2 * density, 2 * density, fill)
                }
            }
        }
        return bitmap
    }
}
