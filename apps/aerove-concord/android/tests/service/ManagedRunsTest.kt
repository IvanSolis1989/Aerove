package com.follow.clash.service

import com.follow.clash.common.AccessControlMode
import com.follow.clash.common.RunId
import com.follow.clash.service.models.AccessControlProps
import com.follow.clash.service.models.VpnOptions
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

private val options = VpnOptions(
    enable = true,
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
    systemProxy = true,
    bypassDomain = emptyList(),
    routeAddress = emptyList(),
)

private class Resources : RunResources {
    val events = mutableListOf<String>()
    var failAttach = false
    var detachFailure: Exception? = null
    var duringOpen: () -> Unit = {}

    override fun startModules() {
        events += "modules up"
    }

    override fun stopModules() {
        events += "modules down"
    }

    override fun openTunnel(options: VpnOptions): Tunnel {
        duringOpen()
        return object : Tunnel {
            override fun attach() {
                events += "attach"
                check(!failAttach) { "the core is not running" }
            }

            override fun discard() {
                events += "discard"
            }

            override fun detach() {
                events += "detach"
                detachFailure?.let { throw it }
            }
        }
    }
}

class ManagedRunsTest {
    private val resources = Resources()
    private val runs = ManagedRuns(resources)

    private fun start(serial: Long, admitted: () -> Boolean = { true }) =
        runs.start(RunId(1, serial), options, admitted)

    @Test
    fun `a Core that fails to take the tunnel still has it detached`() {
        resources.failAttach = true

        val error = runCatching { start(1) }.exceptionOrNull()

        assertTrue(error is IllegalStateException)
        assertEquals(listOf("modules up", "attach", "modules down", "detach"), resources.events)
        assertNull(runs.end())
    }

    @Test
    fun `an end releases that run once and names it`() {
        start(1)

        assertTrue(runs.holds(RunId(1, 1)))
        assertEquals(RunId(1, 1), runs.end())
        assertFalse(runs.holds(RunId(1, 1)))
        assertNull(runs.end())
        assertEquals(listOf("modules up", "attach", "modules down", "detach"), resources.events)
    }

    @Test
    fun `revocation still reports the invalidated run when release and service stop throw`() {
        val releaseError = IllegalStateException("tunnel detach failed")
        val stopError = SecurityException("stopSelf failed")
        resources.detachFailure = releaseError
        start(1)
        val reported = mutableListOf<RunId>()
        val failures = mutableListOf<Exception>()
        var serviceStops = 0

        runs.revoke(
            stopService = {
                serviceStops++
                resources.detachFailure = null
                start(2)
                throw stopError
            },
            report = { reported.add(it) },
            logFailure = { _, error -> failures.add(error) },
        )

        assertEquals(1, serviceStops)
        assertEquals(listOf(RunId(1, 1)), reported)
        assertFalse(runs.holds(RunId(1, 1)))
        assertTrue(runs.holds(RunId(1, 2)))
        assertEquals(2, failures.size)
        assertSame(releaseError, failures[0])
        assertSame(stopError, failures[1])
        assertEquals(listOf("modules up", "attach", "modules down", "detach", "modules up", "attach"), resources.events)
    }

    @Test
    fun `revocation with no run still stops the service and reports no run`() {
        var serviceStopped = false

        runs.revoke(
            stopService = { serviceStopped = true },
            report = { error("No run to report") },
            logFailure = { _, error -> throw error },
        )

        assertTrue(serviceStopped)
    }

    @Test
    fun `a new run releases what the previous one still held before taking its own`() {
        start(1)
        start(2)

        assertEquals(
            listOf("modules up", "attach", "modules down", "detach", "modules up", "attach"),
            resources.events,
        )
        assertFalse(runs.holds(RunId(1, 1)))
        assertEquals(RunId(1, 2), runs.end())
    }

    @Test
    fun `a run no longer wanted discards its tunnel and never attaches it`() {
        val error = runCatching { start(1) { false } }.exceptionOrNull()

        assertTrue(error is IllegalStateException)
        assertEquals(listOf("modules up", "discard", "modules down"), resources.events)
    }

    @Test
    fun `a run ended while its tunnel opens discards it whatever the caller wants`() {
        resources.duringOpen = { runs.end() }

        val error = runCatching { start(1) }.exceptionOrNull()

        assertTrue(error is IllegalStateException)
        assertEquals(listOf("modules up", "modules down", "discard"), resources.events)
    }
}
