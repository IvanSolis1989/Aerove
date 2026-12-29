package com.follow.clash.service.modules

import com.follow.clash.service.idleSpeedText
import com.follow.clash.service.models.NotificationParams
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.buffer
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart

internal enum class NotificationScreenSignal { ON, OFF, UNLOCKED }

internal data class NotificationScreen(
    val interactive: Boolean = false,
    val activation: Long = 0,
    val unlocks: Int = 0,
) {
    fun observed(interactive: Boolean, unlocked: Boolean) = NotificationScreen(
        interactive = interactive,
        activation = if (interactive && !this.interactive) activation + 1 else activation,
        unlocks = when {
            !interactive -> 0
            unlocked -> unlocks + 1
            else -> unlocks
        },
    )
}

internal fun notificationScreens(
    isInteractive: () -> Boolean?,
    register: ((NotificationScreenSignal) -> Unit) -> AutoCloseable,
): Flow<NotificationScreen> = callbackFlow {
    var current = NotificationScreen()
    var lastBroadcastWasInteractive = true
    val delivery = Any()

    fun refresh(signal: NotificationScreenSignal?): Unit = synchronized(delivery) {
        if (signal != null) lastBroadcastWasInteractive = signal != NotificationScreenSignal.OFF
        val next = current.observed(
            isInteractive() ?: lastBroadcastWasInteractive,
            signal == NotificationScreenSignal.UNLOCKED,
        )
        if (signal == null || next != current) {
            current = next
            trySend(next)
        }
    }

    val receiver = register(::refresh)
    try {
        refresh(null)
        awaitClose()
    } finally {
        receiver.close()
    }
}.conflate()

private data class TrafficRequest(val activation: Long, val onlyProxy: Boolean)

private data class TrafficReading(val request: TrafficRequest, val text: String)

private fun NotificationScreen.trafficRequest(params: NotificationParams) =
    if (interactive) TrafficRequest(activation, params.onlyStatisticsProxy) else null

internal data class NotificationUpdate(
    val screen: NotificationScreen,
    val params: NotificationParams,
    val speed: String?,
)

@OptIn(ExperimentalCoroutinesApi::class)
internal fun notificationUpdates(
    screens: StateFlow<NotificationScreen>,
    params: StateFlow<NotificationParams>,
    speeds: (Boolean) -> Flow<String>,
): Flow<NotificationUpdate> {
    val readings = combine(screens, params, NotificationScreen::trafficRequest)
        .distinctUntilChanged()
        .flatMapLatest { request ->
            if (request == null) flowOf(null)
            else speeds(request.onlyProxy).map { TrafficReading(request, it) }
        }
        .buffer(0)
        .onStart { emit(null) }

    return combine(screens, params, readings) { screen, current, reading ->
        val speed = reading?.takeIf { it.request == screen.trafficRequest(current) }?.text
        NotificationUpdate(screen, current, speed)
    }.distinctUntilChanged()
}

internal data class NotificationContent(val title: String, val stopText: String?, val speed: String)

private fun NotificationParams.content(speed: String) =
    NotificationContent(title, stopText.takeIf { showStopAction }, speed)

internal class NotificationPublication(
    private val post: (NotificationContent) -> Unit,
    private val remove: () -> Unit,
) {
    private var active: Any? = null
    private var last: NotificationContent? = null
    private var lastUnlock: NotificationScreen? = null

    @Synchronized
    fun start(params: NotificationParams): Any {
        check(active == null)
        val initial = params.content(idleSpeedText)
        post(initial)
        last = initial
        return Any().also { active = it }
    }

    @Synchronized
    fun update(run: Any, update: NotificationUpdate, canShowTraffic: () -> Boolean) {
        if (active !== run) return
        val screen = update.screen
        val previous = requireNotNull(last)
        val repost = screen.unlocks != 0 && lastUnlock != screen
        val speedChanged = update.speed != null && update.speed != previous.speed
        val visible = screen.interactive && (speedChanged || repost) && canShowTraffic()
        val content = update.params.content((if (visible) update.speed else null) ?: previous.speed)
        if (content == previous && !(visible && repost)) return

        post(content)
        last = content
        if (visible && repost) lastUnlock = screen
    }

    @Synchronized
    fun stop() {
        if (active == null) return
        active = null
        last = null
        lastUnlock = null
        remove()
    }
}
