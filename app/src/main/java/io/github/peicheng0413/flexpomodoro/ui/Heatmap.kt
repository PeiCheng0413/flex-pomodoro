package io.github.peicheng0413.flexpomodoro.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.ui.text.style.TextAlign
import java.time.YearMonth
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.peicheng0413.flexpomodoro.habit.weekStart
import java.time.LocalDate
import java.time.temporal.ChronoUnit

/** 熱圖四階的顏色：底色到休息綠。 */
@Composable
fun heatColors(): List<Color> {
    val empty = MaterialTheme.colorScheme.surfaceVariant
    val green = LocalStateColors.current.rest
    return listOf(empty, lerp(empty, green, 0.35f), lerp(empty, green, 0.65f), green)
}

/**
 * GitHub 式熱圖：一欄一週（星期一在上），最新的一週在最右邊。
 * 資料比畫面寬時可以往左滑看更早的週；比畫面窄時往前補空白週，把寬度填滿。
 *
 * @param level 某天的顏色階（0–3）
 * @param weekMet 每欄下方的週達標圓點（只畫達標的週）；null 表示不畫
 * @param onDayClick 點某一天（今天以後的格子不能點）
 */
@Composable
fun Heatmap(
    today: LocalDate,
    firstDay: LocalDate,
    level: (LocalDate) -> Int,
    modifier: Modifier = Modifier,
    weekMet: ((LocalDate) -> Boolean)? = null,
    cell: Dp = 16.dp,
    gap: Dp = 3.dp,
    labels: Boolean = true,
    selected: LocalDate? = null,
    onDayClick: ((LocalDate) -> Unit)? = null,
) {
    val colors = heatColors()
    val labelColor = MaterialTheme.colorScheme.onSurfaceVariant
    val todayColor = MaterialTheme.colorScheme.onSurface
    val selectedColor = MaterialTheme.colorScheme.primary
    val measurer = rememberTextMeasurer()
    val labelStyle = TextStyle(fontSize = 11.sp, color = labelColor)
    val click by rememberUpdatedState(onDayClick)

    val gutter = if (labels) 18.dp else 0.dp
    val monthRow = if (labels) 16.dp else 0.dp
    val marker = if (weekMet != null) 12.dp else 0.dp
    val step = cell + gap
    val height = monthRow + step * 7 - gap + marker

    BoxWithConstraints(modifier) {
        val fit = ((maxWidth - gutter + gap) / step).toInt().coerceAtLeast(1)
        val thisWeek = today.weekStart()
        val dataWeeks = ChronoUnit.WEEKS.between(firstDay.weekStart(), thisWeek).toInt() + 1
        val weeks = maxOf(fit, dataWeeks)
        val start = thisWeek.minusWeeks(weeks - 1L)

        Row {
            if (labels) {
                // 星期標籤固定在左邊，不跟著滑動
                Canvas(Modifier.size(gutter, height)) {
                    listOf(0 to "一", 2 to "三", 4 to "五").forEach { (row, text) ->
                        drawText(measurer, text, Offset(0f, (monthRow + step * row).toPx() + (cell.toPx() - 14.sp.toPx()) / 2), labelStyle)
                    }
                    // 週達標圓點那一列標「週」，跟日期格子區分開
                    if (weekMet != null) {
                        drawText(measurer, "週", Offset(0f, (monthRow + step * 7 - gap).toPx() + (marker.toPx() - 14.sp.toPx()) / 2), labelStyle)
                    }
                }
            }
            Box(Modifier.horizontalScroll(rememberScrollState(Int.MAX_VALUE))) {
                Canvas(
                    Modifier
                        .size(step * weeks - gap, height)
                        // 不能點的熱圖（例如卡片上的小熱圖）不攔截點擊，讓外層卡片收得到
                        .then(
                            if (onDayClick == null) Modifier
                            else Modifier.pointerInput(start, weeks, today) {
                                detectTapGestures { o ->
                                    val col = (o.x / step.toPx()).toInt()
                                    val row = ((o.y - monthRow.toPx()) / step.toPx()).toInt()
                                    if (o.y < monthRow.toPx() || row !in 0..6 || col !in 0 until weeks) return@detectTapGestures
                                    val date = start.plusDays(col * 7L + row)
                                    if (!date.isAfter(today)) click?.invoke(date)
                                }
                            }
                        ),
                ) {
                    val c = cell.toPx()
                    val s = step.toPx()
                    val top = monthRow.toPx()
                    val radius = CornerRadius(c * 0.2f)
                    var lastLabelCol = -10
                    for (col in 0 until weeks) {
                        val monday = start.plusWeeks(col.toLong())
                        val x = col * s
                        // 月份標在包含 1 號的那一欄
                        if (labels) {
                            val first = (0L until 7L).map { monday.plusDays(it) }.firstOrNull { it.dayOfMonth == 1 }
                            if (first != null && col - lastLabelCol >= 3) {
                                drawText(measurer, "${first.monthValue}月", Offset(x, 0f), labelStyle)
                                lastLabelCol = col
                            }
                        }
                        for (row in 0 until 7) {
                            val date = monday.plusDays(row.toLong())
                            if (date.isAfter(today)) break
                            val topLeft = Offset(x, top + row * s)
                            drawRoundRect(colors[level(date).coerceIn(0, 3)], topLeft, Size(c, c), radius)
                            when (date) {
                                selected -> drawRoundRect(selectedColor, topLeft, Size(c, c), radius, style = Stroke(2.dp.toPx()))
                                today -> drawRoundRect(todayColor, topLeft, Size(c, c), radius, style = Stroke(1.dp.toPx()))
                            }
                        }
                        // 達標的週在欄下方畫圓點；沒達標留空，不畫成像格子的東西
                        if (weekMet != null && weekMet(monday)) {
                            drawCircle(
                                colors[3],
                                radius = 3.dp.toPx(),
                                center = Offset(x + c / 2, top + 7 * s - gap.toPx() + marker.toPx() / 2),
                            )
                        }
                    }
                }
            }
        }
    }
}

private val WEEKDAY_LABELS = listOf("一", "二", "三", "四", "五", "六", "日")

/**
 * 週曆與月曆共用的日期格子：格子裡是日期，顏色階和熱圖一樣，達成的那天亮成綠色。
 * 今天加外框，還沒到的日子只畫淡框；onClick 不為 null 時今天以前的格子可以點（點擊會輕震）。
 */
@Composable
private fun DayCell(date: LocalDate, today: LocalDate, level: (LocalDate) -> Int, onClick: ((LocalDate) -> Unit)?, modifier: Modifier) {
    val colors = heatColors()
    val haptic = LocalHapticFeedback.current
    val shape = RoundedCornerShape(8.dp)
    val future = date.isAfter(today)
    val lv = if (future) 0 else level(date).coerceIn(0, 3)
    val fill = if (future) Color.Transparent else colors[lv]
    // 亮綠底上的字依底色深淺選黑或白，其他格子用一般文字色
    val textColor = when {
        future -> MaterialTheme.colorScheme.onSurfaceVariant
        lv == 3 -> if (fill.luminance() > 0.4f) Color.Black else Color.White
        else -> MaterialTheme.colorScheme.onSurface
    }
    Box(
        modifier
            .aspectRatio(1f)
            .clip(shape)
            .background(fill)
            .then(
                if (onClick == null || future) Modifier
                else Modifier.clickable {
                    haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                    onClick(date)
                }
            )
            .then(
                when {
                    date == today -> Modifier.border(2.dp, MaterialTheme.colorScheme.onSurface, shape)
                    future -> Modifier.border(1.dp, MaterialTheme.colorScheme.outlineVariant, shape)
                    else -> Modifier
                }
            ),
        contentAlignment = Alignment.Center,
    ) {
        Text("${date.dayOfMonth}", style = MaterialTheme.typography.titleSmall, color = textColor)
    }
}

@Composable
private fun WeekdayHeader(highlight: Int?) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        WEEKDAY_LABELS.forEachIndexed { i, label ->
            Text(
                label,
                style = MaterialTheme.typography.labelLarge,
                textAlign = TextAlign.Center,
                color = if (i == highlight) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.weight(1f),
            )
        }
    }
}

/** 一週七格（星期一到日）。weekStart 是那週的星期一。 */
@Composable
fun WeekStrip(
    weekStart: LocalDate,
    today: LocalDate,
    level: (LocalDate) -> Int,
    modifier: Modifier = Modifier,
    onDayClick: ((LocalDate) -> Unit)? = null,
) {
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        WeekdayHeader(highlight = if (today.weekStart() == weekStart) today.dayOfWeek.value - 1 else null)
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            for (i in 0L until 7L) DayCell(weekStart.plusDays(i), today, level, onDayClick, Modifier.weight(1f))
        }
    }
}

/** 月曆：星期一開頭，不屬於這個月的格子留空。 */
@Composable
fun MonthCalendar(
    month: YearMonth,
    today: LocalDate,
    level: (LocalDate) -> Int,
    modifier: Modifier = Modifier,
    onDayClick: ((LocalDate) -> Unit)? = null,
) {
    val first = month.atDay(1)
    val gridStart = first.weekStart()
    val weeks = ChronoUnit.WEEKS.between(gridStart, month.atEndOfMonth().weekStart()).toInt() + 1
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        WeekdayHeader(highlight = null)
        for (w in 0 until weeks) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                for (d in 0L until 7L) {
                    val date = gridStart.plusWeeks(w.toLong()).plusDays(d)
                    if (YearMonth.from(date) == month) {
                        DayCell(date, today, level, onDayClick, Modifier.weight(1f))
                    } else {
                        Spacer(Modifier.weight(1f).aspectRatio(1f))
                    }
                }
            }
        }
    }
}

/** 「‹ 10/20–10/26 ›」這種上一頁／下一頁的標題列，按鈕夠大給手指按。點中間的文字觸發 onLabelClick（例如回到本週）。 */
@Composable
fun PagerHeader(
    label: String,
    onPrev: () -> Unit,
    onNext: () -> Unit,
    canNext: Boolean,
    modifier: Modifier = Modifier,
    onLabelClick: (() -> Unit)? = null,
) {
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = onPrev) { Icon(Icons.AutoMirrored.Filled.KeyboardArrowLeft, "上一頁") }
        Text(
            label,
            style = MaterialTheme.typography.titleMedium,
            textAlign = TextAlign.Center,
            modifier = Modifier.weight(1f)
                .then(if (onLabelClick != null) Modifier.clickable(onClick = onLabelClick) else Modifier)
                .padding(vertical = 8.dp),
        )
        IconButton(onClick = onNext, enabled = canNext) { Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, "下一頁") }
    }
}

/** 熱圖下方的圖例。 */
@Composable
fun HeatLegend(labels: List<String>, modifier: Modifier = Modifier, weekDot: Boolean = false) {
    val colors = heatColors()
    @OptIn(ExperimentalLayoutApi::class)
    FlowRow(modifier, horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        labels.forEachIndexed { i, text ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Canvas(Modifier.size(12.dp)) { drawRoundRect(colors[i], cornerRadius = CornerRadius(2.dp.toPx())) }
                Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        if (weekDot) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Canvas(Modifier.size(12.dp)) { drawCircle(colors[3], radius = 3.dp.toPx()) }
                Text("那週達標", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}
