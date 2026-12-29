package com.follow.clash

import com.follow.clash.common.AccessControlMode
import com.follow.clash.common.RunId
import com.follow.clash.service.ManagedService
import com.follow.clash.service.models.AccessControlProps
import com.follow.clash.service.models.VpnOptions
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class ServiceRunnerTest {
    private val system = TestSystem()
    private val losses = mutableListOf<() -> Unit>()
    private val logs = mutableListOf<String>()
    private val runner = ServiceRunner(system, { logs.add(it) }) { current, release ->
        losses.add { if (current()) release() }
    }

    private suspend fun start() {
        assertTrue(runner.start(proxyOptions, { true }, { true }))
    }

    @Test
    fun `retirement with a missing binder never waits for a connection`() = runTest {
        start()
        system.bindings.single().connected = false
        system.events.clear()

        runner.retire()

        assertEquals(listOf("unbind", "stop services", "stop listener"), system.events)
        assertNull(runner.bindingIdentity)
    }

    @Test
    fun `explicit retirement does not leave a lost or late binding alive`() = runTest {
        start()
        val old = system.bindings.single()
        old.disconnect()
        old.onUnbind = { old.connected = true }
        system.events.clear()

        runner.retire()

        assertEquals(listOf("unbind", "stop services", "stop listener"), system.events)
        assertEquals(1, old.unbinds)
        start()
        val current = runner.bindingIdentity
        system.events.clear()

        old.disconnect()
        losses.forEach { it() }

        assertSame(current, runner.bindingIdentity)
        assertTrue(system.events.isEmpty())
    }

    @Test
    fun `failures stopping a connected service still attempt every teardown step`() = runTest {
        start()
        system.stopError = IllegalStateException("service stop failed")
        system.bindings.single().onUnbind = { throw IllegalStateException("unbind failed") }
        system.stopServicesError = IllegalStateException("Android stop failed")
        system.events.clear()

        runner.retire()

        assertEquals(listOf("stop bound service", "unbind", "stop services", "stop listener"), system.events)
        assertNull(runner.bindingIdentity)
        assertEquals(3, logs.size)
        for (message in listOf("service stop failed", "unbind failed", "Android stop failed")) {
            assertTrue(logs.any { it.contains(message) })
        }
    }

    private class TestSystem : ServiceSystem {
        val events = mutableListOf<String>()
        val bindings = mutableListOf<Binding>()
        var stopError: Exception? = null
        var stopServicesError: Exception? = null

        private val localService = object : ManagedService {
            override fun start(run: RunId, options: VpnOptions, admitted: () -> Boolean) = Unit

            override fun holds(run: RunId) = true

            override fun stop() {
                events.add("stop bound service")
                stopError?.let { throw it }
            }
        }

        override suspend fun bind(mode: ServiceMode, onLost: (String) -> Unit): ServiceBinding =
            Binding(onLost).also { bindings.add(it) }

        override fun stopServices() {
            events.add("stop services")
            stopServicesError?.let { throw it }
        }

        override fun startListener() = Result.success(Unit)

        override fun stopListener() {
            events.add("stop listener")
        }

        inner class Binding(private val onLost: (String) -> Unit) : ServiceBinding {
            var connected = true
            var unbinds = 0
            var onUnbind: () -> Unit = {}

            override suspend fun service(): ManagedService {
                events.add("await connection")
                return checkNotNull(connectedService())
            }

            override fun connectedService(): ManagedService? = localService.takeIf { connected }

            override fun unbind() {
                unbinds++
                events.add("unbind")
                onUnbind()
            }

            fun disconnect() {
                connected = false
                onLost("Disconnected")
            }
        }
    }
}

private val proxyOptions = VpnOptions(
    enable = false,
    port = 7890,
    ipv6 = false,
    dnsHijacking = false,
    accessControlProps = AccessControlProps(
        enable = false,
        mode = AccessControlMode.ACCEPT_SELECTED,
        acceptList = emptyList(),
        rejectList = emptyList(),
    ),
    allowBypass = false,
    systemProxy = false,
    bypassDomain = emptyList(),
    routeAddress = emptyList(),
)
