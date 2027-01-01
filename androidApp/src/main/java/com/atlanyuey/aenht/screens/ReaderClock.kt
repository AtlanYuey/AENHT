package com.atlanyuey.aenht.screens

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsIgnoringVisibility
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.atlanyuey.aenht.ui.components.Txt
import com.atlanyuey.aenht.ui.theme.Type
import com.kyant.shapes.Capsule
import java.util.Date

/**
 * The time and the battery over the pages (Display › Show Clock and
 * Battery): in the corner at the top, on the side without a camera.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ReaderClock() {
    val context = LocalContext.current
    var time by remember { mutableStateOf(clockText(context)) }
    var battery by remember { mutableStateOf<Int?>(null) }
    DisposableEffect(Unit) {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(received: Context, intent: Intent) {
                if (intent.action == Intent.ACTION_BATTERY_CHANGED) battery = batteryPercent(intent)
                time = clockText(context)
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_TIME_TICK)
            addAction(Intent.ACTION_TIME_CHANGED)
            addAction(Intent.ACTION_TIMEZONE_CHANGED)
            addAction(Intent.ACTION_BATTERY_CHANGED)
        }
        // The battery as it is now comes back at once.
        androidx.core.content.ContextCompat.registerReceiver(context, receiver, filter, androidx.core.content.ContextCompat.RECEIVER_NOT_EXPORTED)
            ?.let { battery = batteryPercent(it) }
        onDispose { context.unregisterReceiver(receiver) }
    }
    val view = LocalView.current
    val bar = with(LocalDensity.current) { WindowInsets.statusBarsIgnoringVisibility.getTop(this).toDp() }
    val cameraOnRight = view.rootWindowInsets?.displayCutout?.boundingRects.orEmpty().any { it.top == 0 && it.centerX() > view.width * 0.66f }
    Box(
        Modifier.fillMaxWidth().heightIn(min = maxOf(bar, 28.dp)).padding(horizontal = 18.dp),
        contentAlignment = if (cameraOnRight) Alignment.CenterStart else Alignment.CenterEnd,
    ) {
        Row(
            Modifier.clip(Capsule()).background(Color.Black.copy(alpha = 0.45f)).padding(horizontal = 8.dp, vertical = 2.dp),
            horizontalArrangement = Arrangement.spacedBy(7.dp),
        ) {
            val style = Type.caption2.copy(fontWeight = FontWeight.SemiBold)
            Txt(time, style = style, color = Color.White.copy(alpha = 0.85f), maxLines = 1)
            battery?.let { Txt("$it%", style = style, color = Color.White.copy(alpha = 0.85f), maxLines = 1) }
        }
    }
}

private fun clockText(context: Context): String = android.text.format.DateFormat.getTimeFormat(context).format(Date())

private fun batteryPercent(intent: Intent): Int? {
    val level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
    val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
    return if (level >= 0 && scale > 0) level * 100 / scale else null
}
