package io.github.peicheng0413.flexpomodoro.widget

import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.lifecycleScope
import io.github.peicheng0413.flexpomodoro.app
import io.github.peicheng0413.flexpomodoro.ui.FlexTheme
import kotlinx.coroutines.launch

/** 放上桌面或長按「重新設定」時，選小工具要顯示哪個習慣或總表。 */
class WidgetConfigActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val widgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }
        val result = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
        // 沒選就離開的話，系統會把剛放上去的小工具拿掉
        setResult(RESULT_CANCELED, result)
        val current = HeatmapWidgets.habitOf(this, widgetId)
        setContent {
            FlexTheme {
                WidgetConfigScreen(current) { habitId ->
                    HeatmapWidgets.setHabit(this, widgetId, habitId)
                    lifecycleScope.launch {
                        HeatmapWidgets.refresh(this@WidgetConfigActivity, intArrayOf(widgetId))
                        setResult(RESULT_OK, result)
                        finish()
                    }
                }
            }
        }
    }
}

@Composable
private fun WidgetConfigScreen(current: Long?, onPick: (Long) -> Unit) {
    val app = LocalContext.current.app
    val habits by app.habits.habits.collectAsStateWithLifecycle(emptyList())
    // 未封存的排前面
    val choices = listOf(OVERVIEW to "總表（所有習慣）") +
        habits.sortedBy { it.archived }.map { it.id to it.name + if (it.archived) "（已封存）" else "" }

    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().padding(16.dp)) {
            Text("小工具要顯示哪一個？", style = MaterialTheme.typography.headlineSmall)
            Text(
                "之後長按小工具可以重新選擇。",
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(top = 4.dp, bottom = 16.dp),
            )
            LazyColumn {
                items(choices, key = { it.first }) { (id, label) ->
                    Row(
                        Modifier.fillMaxWidth().clickable { onPick(id) }.padding(vertical = 18.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(label, style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f))
                        if (id == current) {
                            Text("目前", style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary)
                        }
                    }
                    HorizontalDivider()
                }
            }
        }
    }
}
