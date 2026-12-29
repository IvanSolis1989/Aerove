package com.follow.clash.service

import com.follow.clash.common.RunId
import com.follow.clash.service.models.VpnOptions
import java.util.concurrent.atomic.AtomicReference

interface RunResources {
    fun startModules()

    fun stopModules()

    /** Null for a service that has none. */
    fun openTunnel(options: VpnOptions): Tunnel?
}

interface Tunnel {
    fun attach()

    fun discard()

    fun detach()
}

/** [end] invalidates the run at once, never waiting for a start in flight, and releases only what it took. */
class ManagedRuns(private val resources: RunResources) {
    private class Run(val id: RunId) {
        var modules = false
        var tunnel: Tunnel? = null
    }

    private val lock = Any()
    private val current = AtomicReference<Run?>()
    private var opened: Run? = null

    fun start(id: RunId, options: VpnOptions, admitted: () -> Boolean) {
        val run = Run(id)
        try {
            synchronized(lock) {
                opened?.let(::release)
                opened = run
                current.set(run)
                resources.startModules()
                run.modules = true
            }
            val tunnel = resources.openTunnel(options) ?: return
            synchronized(lock) {
                // Taken before the Core has it: a Core that fails to take the descriptor still
                // leaves the system routing into it, so the failure has to release it too.
                if (current.get() !== run || !admitted()) {
                    tunnel.discard()
                    error("The run ended before its tunnel was handed over")
                }
                run.tunnel = tunnel
                tunnel.attach()
            }
        } catch (error: Exception) {
            current.compareAndSet(run, null)
            synchronized(lock) { release(run) }
            throw error
        }
    }

    fun holds(id: RunId): Boolean = current.get()?.id == id

    fun end(): RunId? = end { }

    private fun end(invalidated: (RunId) -> Unit): RunId? {
        val run = current.getAndSet(null) ?: return null
        invalidated(run.id)
        synchronized(lock) { release(run) }
        return run.id
    }

    internal fun revoke(
        stopService: () -> Unit,
        report: (RunId) -> Unit,
        logFailure: (String, Exception) -> Unit,
    ) {
        var revoked: RunId? = null
        try {
            end { revoked = it }
        } catch (error: Exception) {
            logFailure("Unable to release revoked VPN resources", error)
        } finally {
            try {
                stopService()
            } catch (error: Exception) {
                logFailure("Unable to stop revoked VPN service", error)
            } finally {
                revoked?.let { run ->
                    try {
                        report(run)
                    } catch (error: Exception) {
                        logFailure("Unable to report VPN revocation", error)
                    }
                }
            }
        }
    }

    private fun release(run: Run) {
        if (opened === run) {
            opened = null
        }
        try {
            if (run.modules) {
                run.modules = false
                resources.stopModules()
            }
        } finally {
            run.tunnel?.let { tunnel ->
                run.tunnel = null
                tunnel.detach()
            }
        }
    }
}
