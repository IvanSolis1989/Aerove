package com.follow.clash.service.modules

import android.app.Notification.FOREGROUND_SERVICE_IMMEDIATE
import android.app.Service
import android.app.Service.STOP_FOREGROUND_REMOVE
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.getSystemService
import com.follow.clash.common.Components
import com.follow.clash.common.GlobalState
import com.follow.clash.common.QuickAction
import com.follow.clash.common.ensureNotificationChannel
import com.follow.clash.common.quickIntent
import com.follow.clash.common.registerReceiverCompat
import com.follow.clash.common.startForeground
import com.follow.clash.common.toPendingIntent
import com.follow.clash.service.R
import com.follow.clash.service.ServiceConfig
import com.follow.clash.service.speedTexts
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

internal class NotificationModule(
    private val service: Service,
    private val scope: CoroutineScope,
) : ServiceModule {
    private var updates: Job? = null
    private val publication = NotificationPublication(::post, ::removeForeground)
    private val power by lazy { service.getSystemService<PowerManager>() }

    override fun start() {
        if (updates != null) return
        service.ensureNotificationChannel()
        val params = ServiceConfig.notificationParams
        val run = publication.start(params.value)
        updates = scope.launch {
            val screens = notificationScreens({ power?.isInteractive }, ::registerScreenReceiver)
                .stateIn(this, SharingStarted.Eagerly, NotificationScreen())
            notificationUpdates(screens, params) { speedTexts(it) }.collect { update ->
                if (params.value != update.params) return@collect
                publication.update(run, update) {
                    screens.value == update.screen && power?.isInteractive != false
                }
            }
        }
    }

    private fun registerScreenReceiver(onSignal: (NotificationScreenSignal) -> Unit): AutoCloseable {
        val context = service.applicationContext
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val signal = when (intent?.action) {
                    Intent.ACTION_SCREEN_ON -> NotificationScreenSignal.ON
                    Intent.ACTION_SCREEN_OFF -> NotificationScreenSignal.OFF
                    Intent.ACTION_USER_PRESENT -> NotificationScreenSignal.UNLOCKED
                    else -> return
                }
                onSignal(signal)
            }
        }
        // SystemUI sends the protected unlock signal needed to repost on ROMs that drop keyguard updates.
        context.registerReceiverCompat(receiver, IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_USER_PRESENT)
        }, exported = true)
        return AutoCloseable { context.unregisterReceiver(receiver) }
    }

    private val notificationBuilder: NotificationCompat.Builder by lazy {
        val intent = Intent().setComponent(Components.mainActivity)

        NotificationCompat.Builder(
            service,
            GlobalState.NOTIFICATION_CHANNEL,
        ).apply {
            setSmallIcon(R.drawable.ic_service)
            setContentIntent(intent.toPendingIntent)
            setPriority(NotificationCompat.PRIORITY_LOW)
            setCategory(NotificationCompat.CATEGORY_SERVICE)
            setOngoing(true)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                foregroundServiceBehavior = FOREGROUND_SERVICE_IMMEDIATE
            }
            setShowWhen(true)
            setOnlyAlertOnce(true)
        }
    }

    private val stopIntent by lazy { QuickAction.STOP.quickIntent.toPendingIntent }

    private fun post(content: NotificationContent) {
        service.startForeground(
            with(notificationBuilder) {
                setContentTitle(content.title)
                setContentText(content.speed)
                clearActions()
                content.stopText?.let { addAction(0, it, stopIntent) }
                build()
            },
        )
    }

    override fun stop() {
        updates?.cancel()
        updates = null
        publication.stop()
    }

    @Suppress("DEPRECATION")
    private fun removeForeground() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            service.stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            service.stopForeground(true)
        }
    }
}
