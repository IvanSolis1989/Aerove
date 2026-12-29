package com.follow.clash.service

import com.follow.clash.service.models.NotificationParams
import com.follow.clash.service.models.Traffic
import com.follow.clash.service.models.speedText
import com.follow.clash.service.modules.NotificationContent
import com.follow.clash.service.modules.NotificationPublication
import com.follow.clash.service.modules.NotificationScreen
import com.follow.clash.service.modules.NotificationScreenSignal
import com.follow.clash.service.modules.NotificationUpdate
import com.follow.clash.service.modules.notificationScreens
import com.follow.clash.service.modules.notificationUpdates
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class NotificationUpdatesTest {
    private class Meter {
        data class Watch(val onlyProxy: Boolean, val lost: () -> Unit, val send: (Long, Long) -> Unit)

        val watches = mutableListOf<Watch>()
        var closed = 0
            private set

        fun watch(onlyProxy: Boolean, lost: () -> Unit, send: (Long, Long) -> Unit): AutoCloseable {
            watches += Watch(onlyProxy, lost, send)
            return AutoCloseable { closed++ }
        }
    }

    private class Window(scope: CoroutineScope) {
        val screen = MutableStateFlow(NotificationScreen())
        val params = MutableStateFlow(NotificationParams())
        val meter = Meter()
        val posts = mutableListOf<NotificationContent>()
        var interactive = false
        private val publication = NotificationPublication({ posts += it }, {})
        private val run = publication.start(params.value)

        init {
            scope.launch {
                notificationUpdates(screen, params) { speedTexts(it, meter::watch) }.collect { update ->
                    publication.update(run, update) { screen.value == update.screen && interactive }
                }
            }
        }

        fun signal(interactive: Boolean, unlocked: Boolean = false) {
            this.interactive = interactive
            screen.value = screen.value.observed(interactive, unlocked)
        }
    }

    @Test
    fun `the first power read follows registration and delayed broadcasts use current power`() = runTest {
        var interactive = true
        var registered = 0
        var closed = 0
        lateinit var receive: (NotificationScreenSignal) -> Unit
        val states = mutableListOf<NotificationScreen>()
        val signals = notificationScreens({
            assertEquals(1, registered)
            interactive
        }) { callback ->
            registered++
            interactive = false
            receive = callback
            AutoCloseable { closed++ }
        }
        val job = backgroundScope.launch { signals.toList(states) }
        runCurrent()

        receive(NotificationScreenSignal.ON)
        receive(NotificationScreenSignal.UNLOCKED)
        runCurrent()
        assertEquals(listOf(NotificationScreen()), states)

        interactive = true
        receive(NotificationScreenSignal.ON)
        receive(NotificationScreenSignal.UNLOCKED)
        runCurrent()
        assertEquals(NotificationScreen(true, 1, 1), states.last())
        val delivered = states.size

        job.cancel()
        runCurrent()
        interactive = false
        receive(NotificationScreenSignal.OFF)
        runCurrent()
        assertEquals(1, closed)
        assertEquals(delivered, states.size)
    }

    @Test
    fun `an off broadcast delivered during registration wins when power manager is unavailable`() = runTest {
        val states = mutableListOf<NotificationScreen>()
        val signals = notificationScreens({ null }) { callback ->
            callback(NotificationScreenSignal.OFF)
            AutoCloseable { }
        }
        backgroundScope.launch { signals.toList(states) }
        runCurrent()

        assertEquals(listOf(NotificationScreen()), states)
    }

    @Test
    fun `wake and unlock share one watch and unlock reposts its last reading`() = runTest {
        val window = Window(backgroundScope)
        window.signal(true)
        runCurrent()
        window.meter.watches.single().send(0, 0)
        runCurrent()
        assertEquals(listOf(idleSpeedText), window.posts.map { it.speed })

        val live = Traffic(up = 2048, down = 1024).speedText
        window.meter.watches.single().send(2048, 1024)
        runCurrent()
        repeat(3) { window.signal(true) }
        window.signal(true, unlocked = true)
        runCurrent()
        window.signal(true)
        runCurrent()

        assertEquals(1, window.meter.watches.size)
        assertEquals(0, window.meter.closed)
        assertEquals(listOf(idleSpeedText, live, live), window.posts.map { it.speed })
    }

    @Test
    fun `screen off cancels a pending reopen and still publishes the latest stop action`() = runTest {
        val window = Window(backgroundScope)
        window.signal(true)
        runCurrent()
        val oldWatch = window.meter.watches.single()
        oldWatch.lost()
        runCurrent()
        window.signal(false)
        window.params.value = NotificationParams(title = "New profile", onlyStatisticsProxy = true, showStopAction = false)
        runCurrent()

        oldWatch.send(2048, 0)
        advanceTimeBy(60_000)
        runCurrent()
        assertEquals(1, window.meter.closed)
        assertEquals(listOf(false), window.meter.watches.map { it.onlyProxy })
        assertEquals(NotificationContent("New profile", null, idleSpeedText), window.posts.last())
        assertEquals(2, window.posts.size)

        window.params.value = window.params.value.copy(stopText = "New stop label")
        runCurrent()
        assertEquals(2, window.posts.size)

        window.signal(true)
        runCurrent()
        window.meter.watches.last().send(3072, 1024)
        runCurrent()
        assertEquals(listOf(false, true), window.meter.watches.map { it.onlyProxy })
        assertEquals(Traffic(3072, 1024).speedText, window.posts.last().speed)
    }

    @Test
    fun `a changed traffic scope discards the old reading without reopening for a title change`() = runTest {
        val window = Window(backgroundScope)
        window.signal(true)
        runCurrent()
        val oldWatch = window.meter.watches.single()
        oldWatch.send(1024, 0)
        runCurrent()

        window.params.value = window.params.value.copy(title = "Current", stopText = "Disconnect")
        runCurrent()
        assertEquals(1, window.meter.watches.size)
        assertEquals(NotificationContent("Current", "Disconnect", Traffic(1024, 0).speedText), window.posts.last())

        window.params.value = window.params.value.copy(onlyStatisticsProxy = true)
        runCurrent()
        oldWatch.send(8192, 0)
        window.meter.watches.last().send(0, 2048)
        runCurrent()
        assertEquals(listOf(false, true), window.meter.watches.map { it.onlyProxy })
        assertEquals(1, window.meter.closed)
        assertEquals(Traffic(0, 2048).speedText, window.posts.last().speed)
        assertEquals(false, window.posts.any { it.speed == Traffic(8192, 0).speedText })
    }

    @Test
    fun `a queued sample after the display turns off cannot replace the shown speed`() = runTest {
        val window = Window(backgroundScope)
        window.signal(true)
        runCurrent()
        val watch = window.meter.watches.single()
        watch.send(1024, 0)
        runCurrent()

        window.interactive = false
        watch.send(8192, 0)
        window.params.value = window.params.value.copy(showStopAction = false)
        runCurrent()
        window.signal(false)
        runCurrent()

        assertEquals(NotificationContent("AEROVE", null, Traffic(1024, 0).speedText), window.posts.last())
        assertEquals(false, window.posts.any { it.speed == Traffic(8192, 0).speedText })
        assertEquals(1, window.meter.closed)
    }

    @Test
    fun `late updates after removal cannot affect the next run`() {
        val events = mutableListOf<String>()
        val publication = NotificationPublication({ events += it.title }, { events += "removed" })
        val screen = NotificationScreen(true, 1, 1)
        val old = publication.start(NotificationParams(title = "first"))
        val late = NotificationUpdate(screen, NotificationParams(title = "late"), "late")

        publication.stop()
        publication.stop()
        publication.update(old, late) { true }
        val next = publication.start(NotificationParams(title = "second"))
        publication.update(old, late) { true }
        publication.update(next, NotificationUpdate(screen, NotificationParams(title = "current"), "live")) { true }
        publication.stop()

        assertEquals(listOf("first", "removed", "second", "current", "removed"), events)
    }
}
