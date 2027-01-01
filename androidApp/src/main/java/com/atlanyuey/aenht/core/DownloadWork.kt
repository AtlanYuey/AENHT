package com.atlanyuey.aenht.core

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.NetworkRequest
import android.net.NetworkCapabilities
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.annotation.RequiresApi
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.app.NotificationCompat
import com.atlanyuey.aenht.MainActivity
import com.atlanyuey.aenht.R
import com.atlanyuey.aenht.shared.app.Diagnostics
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Keeps downloads going while another app is in front, and says so in a
 * notification (how many pages, never which galleries); another one tells
 * when they're done. Android 14 and later: a data transfer the user
 * started; before: a foreground service.
 */
@SuppressLint("StaticFieldLeak") // The application's context.
object DownloadWork {
    private var context: Context? = null
    /** The app is in front: what happens shows there, without notifications. */
    var visible = false
    /** The notification was tapped: the app opens its downloads. */
    var opensList by mutableStateOf(false)
    /** Asks for the permission to show notifications (set by the activity). */
    var askPermission: (() -> Unit)? = null

    const val OPEN = "com.atlanyuey.aenht.DOWNLOADS"
    private const val PROGRESS = "downloads.progress"
    private const val RESULT = "downloads.result"
    const val PROGRESS_ID = 7301
    private const val RESULT_ID = 7302
    private const val JOB_ID = 7301

    private var working = false
    private var pending = false
    private var finished = 0
    private var failed = 0
    private var stoppedKind: String? = null

    // What runs now: one of these.
    private var service: DownloadService? = null
    private var job: Pair<JobService, JobParameters>? = null
    /** Asked for, and not running yet. */
    private var asked = false

    fun init(context: Context) {
        this.context = context.applicationContext
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(
            NotificationChannel(PROGRESS, L10n.string("Downloading"), NotificationManager.IMPORTANCE_LOW).apply { setShowBadge(false) },
        )
        manager.createNotificationChannel(NotificationChannel(RESULT, L10n.string("Downloads Finished"), NotificationManager.IMPORTANCE_DEFAULT))
    }

    /** The user started a download: notifications may be asked for (once; Android asks no more often). */
    fun userStarted() {
        val context = context ?: return
        if (Build.VERSION.SDK_INT < 33 || !(AppSettings.downloadInBackground || AppSettings.downloadNotices)) return
        if (context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        val prefs = context.getSharedPreferences("downloads", Context.MODE_PRIVATE)
        if (prefs.getBoolean("askedNotifications", false)) return
        prefs.edit().putBoolean("askedNotifications", true).apply()
        askPermission?.invoke()
    }

    /** A download came to its end (finished or failed). */
    fun ended(record: DownloadRecord) {
        if (record.state == DownloadRecord.FINISHED) finished++ else failed++
    }

    /** E-Hentai's downloads were all paused ([kind]: [DownloadRecord.errorKind]). */
    fun stopped(kind: String) { stoppedKind = kind }

    /** A download changed: what shows follows, once a second at most. */
    fun changed() {
        if (pending || context == null) return
        pending = true
        AppScope.launch {
            delay(if (working) 1000 else 200)
            pending = false
            follow()
        }
    }

    private fun follow() {
        val context = context ?: return
        val active = Downloads.records.filter { it.isActive }
        if (active.isNotEmpty()) {
            if (!working) {
                working = true
                finished = 0
                failed = 0
                stoppedKind = null
                notifications(context)?.cancel(RESULT_ID)
            }
            if (AppSettings.downloadInBackground) {
                if (service == null && job == null && !asked) begin(context)
                if (service != null || job != null) notifications(context)?.notify(PROGRESS_ID, progress(context))
            } else {
                end()
            }
        } else if (working) {
            working = false
            end()
            if (!visible && AppSettings.downloadNotices) result(context)?.let { notifications(context)?.notify(RESULT_ID, it) }
        }
    }

    private fun notifications(context: Context) = context.getSystemService(NotificationManager::class.java)

    // MARK: Running in the background

    private fun begin(context: Context) {
        // Android lets an app begin this only while it is in front.
        if (!visible) return
        asked = true
        if (Build.VERSION.SDK_INT >= 34 && schedule(context)) return
        try {
            context.startForegroundService(Intent(context, DownloadService::class.java))
        } catch (e: RuntimeException) {
            asked = false
            Diagnostics.log("downloads", "background: ${e.message}")
        }
    }

    @RequiresApi(34)
    private fun schedule(context: Context): Boolean = try {
        val left = Downloads.records.filter { it.isActive }.sumOf { maxOf(1, it.totalPages - it.completed) }
        val info = JobInfo.Builder(JOB_ID, ComponentName(context, DownloadJob::class.java))
            .setUserInitiated(true)
            .setRequiredNetwork(NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build())
            .setEstimatedNetworkBytes(left * 600_000L, left * 2_000L)
            .build()
        context.getSystemService(JobScheduler::class.java)?.schedule(info) == JobScheduler.RESULT_SUCCESS
    } catch (e: RuntimeException) {
        Diagnostics.log("downloads", "background: ${e.message}")
        false
    }

    private fun end() {
        asked = false
        service?.stop()
        service = null
        if (Build.VERSION.SDK_INT >= 34) {
            job?.let { (service, params) -> service.jobFinished(params, false) }
            job = null
            context?.getSystemService(JobScheduler::class.java)?.cancel(JOB_ID)
        }
        context?.let { notifications(it)?.cancel(PROGRESS_ID) }
    }

    fun serviceStarted(started: DownloadService) {
        service = started
        asked = false
        // All done meanwhile.
        if (Downloads.records.none { it.isActive }) end()
    }

    fun serviceStopped(stopped: DownloadService) {
        if (service === stopped) service = null
    }

    /** The system started the job (also after the app was closed by it: the downloads go on). */
    fun jobStarted(service: JobService, params: JobParameters): Boolean {
        Downloads.resumeInterrupted()
        asked = false
        if (Downloads.records.none { it.isActive }) return false
        job = service to params
        working = true
        return true
    }

    fun jobStopped() { job = null }

    // MARK: Notifications

    private fun openIntent(context: Context): PendingIntent = PendingIntent.getActivity(
        context, 0, Intent(context, MainActivity::class.java).setAction(OPEN).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    fun progress(context: Context): Notification {
        val active = Downloads.records.filter { it.isActive }
        val total = active.sumOf { it.totalPages }
        val done = active.sumOf { it.completed }
        val pause = PendingIntent.getBroadcast(context, 1, Intent(context, PauseDownloads::class.java), PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(context, PROGRESS)
            .setSmallIcon(R.drawable.ic_stat_download)
            .setContentTitle(L10n.string("Downloading") + " · ${active.size}")
            .setContentText(if (Connectivity.isOnline) "$done / $total" else L10n.string("Waiting for Network"))
            .setProgress(maxOf(1, total), done, total == 0)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setContentIntent(openIntent(context))
            .addAction(0, L10n.string("Pause All"), pause)
            .build()
    }

    /** The downloads are over: how many were saved, what failed, or why they wait. Null: nothing to say (the user paused them). */
    fun result(context: Context): Notification? {
        val stopped = stoppedKind
        if (finished == 0 && failed == 0 && stopped == null) return null
        val text = listOfNotNull(
            stopped?.let(::stoppedText),
            if (finished > 0) L10n.string("Galleries downloaded: %lld", finished) else null,
            if (failed > 0) L10n.string("%lld couldn't be downloaded", failed) else null,
        ).joinToString("\n")
        return NotificationCompat.Builder(context, RESULT)
            .setSmallIcon(R.drawable.ic_stat_download)
            .setContentTitle(L10n.string(if (stopped != null) "Downloads Paused" else "Downloads Finished"))
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setAutoCancel(true)
            .setContentIntent(openIntent(context))
            .build()
    }

    /** Why E-Hentai's downloads wait, for the user. */
    fun stoppedText(kind: String): String = L10n.string(
        if (kind == DownloadRecord.EH_LIMIT) "The image limit of your E-Hentai account is used up. Resume the downloads once it has recovered."
        else "E-Hentai has paused access from this network for a while. Resume the downloads later.",
    )
}

/** "Pause All" in the notification. */
class PauseDownloads : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = Downloads.pauseAll()
}

/** Downloads in the background up to Android 13. */
class DownloadService : Service() {
    private var awake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            startForeground(DownloadWork.PROGRESS_ID, DownloadWork.progress(this), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } catch (e: RuntimeException) {
            Diagnostics.log("downloads", "background: ${e.message}")
            stopSelf()
            return START_NOT_STICKY
        }
        if (awake == null) {
            awake = getSystemService(PowerManager::class.java)?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "aenht:downloads")
                ?.apply { setReferenceCounted(false); acquire(6 * 3600_000L) }
        }
        DownloadWork.serviceStarted(this)
        return START_NOT_STICKY
    }

    fun stop() {
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    /** The system's time for it is up (6 hours a day): the downloads go on while the app is in front. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        DownloadWork.serviceStopped(this)
        stop()
    }

    override fun onDestroy() {
        awake?.release()
        DownloadWork.serviceStopped(this)
        super.onDestroy()
    }
}

/** Downloads in the background from Android 14 on: a data transfer the user started. */
@RequiresApi(34)
class DownloadJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        setNotification(params, DownloadWork.PROGRESS_ID, DownloadWork.progress(this), JOB_END_NOTIFICATION_POLICY_REMOVE)
        return DownloadWork.jobStarted(this, params)
    }

    /** No network, or the user stopped it: paused then; otherwise it goes on when it can. */
    override fun onStopJob(params: JobParameters): Boolean {
        DownloadWork.jobStopped()
        if (params.stopReason == JobParameters.STOP_REASON_USER) {
            Downloads.pauseAll()
            return false
        }
        return Downloads.records.any { it.isActive }
    }
}
