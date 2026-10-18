package io.github.peicheng0413.flexpomodoro

import android.app.Application
import android.content.Context
import io.github.peicheng0413.flexpomodoro.data.AppDatabase
import io.github.peicheng0413.flexpomodoro.data.HabitRepository
import io.github.peicheng0413.flexpomodoro.data.JsonBackup
import io.github.peicheng0413.flexpomodoro.data.SessionRepository
import io.github.peicheng0413.flexpomodoro.data.Settings
import io.github.peicheng0413.flexpomodoro.timer.Notifications
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.launch
import io.github.peicheng0413.flexpomodoro.timer.MINUTE_MS
import io.github.peicheng0413.flexpomodoro.timer.Phase
import io.github.peicheng0413.flexpomodoro.widget.HeatmapWidgets

class FlexApp : Application() {
    lateinit var db: AppDatabase
        private set
    lateinit var settings: Settings
        private set
    lateinit var sessions: SessionRepository
        private set
    lateinit var habits: HabitRepository
        private set
    lateinit var backup: JsonBackup
        private set

    /** 寫入資料用的全域 scope，畫面關掉也不會中斷。 */
    val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    override fun onCreate() {
        super.onCreate()
        db = AppDatabase.create(this)
        settings = Settings(this)
        sessions = SessionRepository(db, settings)
        habits = HabitRepository(db)
        backup = JsonBackup(db)
        Notifications.createChannels(this)
        keepWidgetsFresh()
    }

    /**
     * 習慣、目標、標記、紀錄或進行中的專注有變動就重畫桌面小工具。
     * 工作中每分鐘多畫一次，讓「今天 X 分」跟上；collectLatest 會在下一次變動時取消這個迴圈。
     */
    @OptIn(FlowPreview::class)
    private fun keepWidgetsFresh() {
        appScope.launch {
            combine(habits.habits, habits.goals, habits.marks, sessions.ended, sessions.active) { _, _, _, _, active -> active }
                .debounce(500)
                .collectLatest { active ->
                    while (true) {
                        HeatmapWidgets.refreshAll(this@FlexApp)
                        if (active?.phase != Phase.WORKING) break
                        delay(MINUTE_MS)
                    }
                }
        }
    }
}

val Context.app: FlexApp get() = applicationContext as FlexApp
