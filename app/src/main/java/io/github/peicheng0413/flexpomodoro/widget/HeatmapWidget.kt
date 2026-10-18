package io.github.peicheng0413.flexpomodoro.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Bundle
import android.widget.RemoteViews
import androidx.core.content.edit
import io.github.peicheng0413.flexpomodoro.EXTRA_OPEN_HABIT
import io.github.peicheng0413.flexpomodoro.MainActivity
import io.github.peicheng0413.flexpomodoro.R
import io.github.peicheng0413.flexpomodoro.app
import io.github.peicheng0413.flexpomodoro.habit.HabitProgress
import io.github.peicheng0413.flexpomodoro.habit.buildProgress
import io.github.peicheng0413.flexpomodoro.habit.endedDailyByHabit
import io.github.peicheng0413.flexpomodoro.habit.overviewLevel
import io.github.peicheng0413.flexpomodoro.habit.toLocalDate
import io.github.peicheng0413.flexpomodoro.habit.weekStart
import io.github.peicheng0413.flexpomodoro.timer.MINUTE_MS
import io.github.peicheng0413.flexpomodoro.timer.SessionSummary
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.ZoneId

/** 小工具顯示的對象：某個習慣的 id，或 OVERVIEW（總表）。 */
const val OVERVIEW = -1L

/** 小工具標題右邊的今天狀態。 */
fun widgetStatus(progress: List<HabitProgress>, habitId: Long, today: LocalDate): String {
    if (habitId == OVERVIEW) {
        val current = progress.filter { !it.habit.archived }
        return "今天達成 ${current.count { it.done(today) }}/${current.size}"
    }
    val p = progress.firstOrNull { it.habit.id == habitId } ?: return ""
    val week = today.weekStart()
    return "今天 ${p.workMs(today) / MINUTE_MS}/${p.goal(today).dailyMinutes} 分 · 本週 ${p.daysDone(week)}/${p.weekTarget(week)}"
}

/** 熱圖小工具：設定存在 SharedPreferences（小工具 id → 習慣 id），畫面每次從資料庫重畫。 */
object HeatmapWidgets {
    private const val PREFS = "widgets"
    private const val ACTION_MIDNIGHT = "io.github.peicheng0413.flexpomodoro.widget.MIDNIGHT"

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** 還沒設定過回傳 null。 */
    fun habitOf(context: Context, widgetId: Int): Long? =
        prefs(context).getLong("w$widgetId", Long.MIN_VALUE).takeIf { it != Long.MIN_VALUE }

    fun setHabit(context: Context, widgetId: Int, habitId: Long) =
        prefs(context).edit { putLong("w$widgetId", habitId) }

    fun forget(context: Context, widgetIds: IntArray) =
        prefs(context).edit { widgetIds.forEach { remove("w$it") } }

    /** 重畫所有熱圖小工具；桌面上沒有就什麼都不做。 */
    suspend fun refreshAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, HeatmapWidgetProvider::class.java))
        if (ids.isNotEmpty()) refresh(context, ids)
    }

    suspend fun refresh(context: Context, widgetIds: IntArray) {
        val manager = AppWidgetManager.getInstance(context)
        val zone = ZoneId.systemDefault()
        val now = System.currentTimeMillis()
        val progress = load(context, now, zone)
        val today = now.toLocalDate(zone)
        widgetIds.forEach { update(context, manager, it, progress, today) }
        scheduleMidnight(context, today, zone)
    }

    private suspend fun load(context: Context, now: Long, zone: ZoneId): List<HabitProgress> {
        val app = context.app
        val habitDao = app.db.habitDao()
        val sessionDao = app.db.sessionDao()
        val segments = sessionDao.getEndedSegments().groupBy { it.sessionId }
        val ended = sessionDao.getEnded().map { SessionSummary(it, segments[it.id].orEmpty()) }
        return buildProgress(
            habits = habitDao.getAll(),
            goalRows = habitDao.getGoals(),
            endedDaily = endedDailyByHabit(ended, zone),
            markRows = habitDao.getMarks(),
            active = app.sessions.snapshot(),
            now = now,
            zone = zone,
        )
    }

    private fun update(context: Context, manager: AppWidgetManager, widgetId: Int, progress: List<HabitProgress>, today: LocalDate) {
        val views = RemoteViews(context.packageName, R.layout.widget_heatmap)
        val habitId = habitOf(context, widgetId)
        val habit = habitId?.let { id -> progress.firstOrNull { it.habit.id == id } }
        when {
            habitId == null -> {
                views.setTextViewText(R.id.widget_title, "長按小工具選擇習慣")
                views.setTextViewText(R.id.widget_status, "")
            }
            habitId != OVERVIEW && habit == null -> {
                // 習慣被合併掉了
                views.setTextViewText(R.id.widget_title, "這個習慣已經不在了")
                views.setTextViewText(R.id.widget_status, "長按重新選擇")
            }
            else -> {
                views.setTextViewText(R.id.widget_title, habit?.habit?.name ?: "總表")
                views.setTextViewText(R.id.widget_status, widgetStatus(progress, habitId, today))
                val current = progress.filter { !it.habit.archived }
                val level: (LocalDate) -> Int = if (habit != null) habit::level else { d -> overviewLevel(current, d) }
                val weekMet: ((LocalDate) -> Boolean)? = habit?.let { it::weekMet }
                val (widthPx, heightPx) = heatSize(context, manager.getAppWidgetOptions(widgetId))
                val density = context.resources.displayMetrics.density
                val (light, dark) = HeatmapBitmap.palettes(context)
                // 深淺色各畫一張，桌面切換深色模式時系統自己換，不用等 App 重畫
                views.setIcon(
                    R.id.widget_heat, "setImageIcon",
                    Icon.createWithBitmap(HeatmapBitmap.render(widthPx, heightPx, density, light, today, level, weekMet)),
                    Icon.createWithBitmap(HeatmapBitmap.render(widthPx, heightPx, density, dark, today, level, weekMet)),
                )
            }
        }
        views.setOnClickPendingIntent(android.R.id.background, openIntent(context, widgetId, habitId))
        manager.updateAppWidget(widgetId, views)
    }

    /** 熱圖區塊的像素大小：小工具大小扣掉內距與標題列。直向手機是最小寬度 × 最大高度。 */
    private fun heatSize(context: Context, options: Bundle): Pair<Int, Int> {
        val density = context.resources.displayMetrics.density
        val widthDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).takeIf { it > 0 } ?: 250
        val heightDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT).takeIf { it > 0 } ?: 110
        val w = (widthDp - 24) * density
        val h = (heightDp - 24 - 30) * density
        return w.toInt().coerceAtLeast((60 * density).toInt()) to h.toInt().coerceAtLeast((42 * density).toInt())
    }

    /** 點小工具：沒設定就開設定畫面；單一習慣開詳細頁；總表開習慣首頁。 */
    private fun openIntent(context: Context, widgetId: Int, habitId: Long?): PendingIntent {
        val intent = if (habitId == null) {
            Intent(context, WidgetConfigActivity::class.java)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
        } else {
            Intent(context, MainActivity::class.java)
                .putExtra(EXTRA_OPEN_HABIT, habitId)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        return PendingIntent.getActivity(
            context, widgetId, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    /** 午夜過後重畫一次，換成新的一天。不需要準時，用不精確的鬧鐘。 */
    private fun scheduleMidnight(context: Context, today: LocalDate, zone: ZoneId) {
        val at = today.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli() + MINUTE_MS
        val intent = Intent(context, HeatmapWidgetProvider::class.java).setAction(ACTION_MIDNIGHT)
        val pi = PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        context.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(AlarmManager.RTC, at, pi)
    }

    fun isMidnight(intent: Intent) = intent.action == ACTION_MIDNIGHT
}

class HeatmapWidgetProvider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (HeatmapWidgets.isMidnight(intent)) async(context) { HeatmapWidgets.refreshAll(context) }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        async(context) { HeatmapWidgets.refresh(context, ids) }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) =
        async(context) { HeatmapWidgets.refresh(context, intArrayOf(id)) }

    override fun onDeleted(context: Context, ids: IntArray) = HeatmapWidgets.forget(context, ids)

    /** 讀資料庫要在背景做，goAsync 讓廣播撐到畫完。 */
    private fun async(context: Context, block: suspend () -> Unit) {
        val pending = goAsync()
        context.app.appScope.launch {
            try {
                block()
            } finally {
                pending.finish()
            }
        }
    }
}
