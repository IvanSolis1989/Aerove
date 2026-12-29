package com.follow.clash

import com.follow.clash.common.BroadcastAction
import com.follow.clash.core.Core
import com.follow.clash.core.SESSION_REOPEN_DELAY_MILLIS
import io.flutter.embedding.engine.FlutterEngine
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import java.util.concurrent.atomic.AtomicBoolean

object ServiceState {
    internal val machine = ServiceStateMachine(AndroidServiceStateHost)

    init {
        AndroidServiceStateHost.scope.launch { machine.observeTunFaults(Core::watchTunFault) }
    }

    val runState = machine.runState
    val tileState = machine.tileState

    val isRunRequested: Boolean
        get() = machine.isRunRequested

    fun attachFlutterEngine(engine: FlutterEngine) =
        AndroidServiceStateHost.attachFlutterEngine(engine)

    fun detachFlutterEngine(engine: FlutterEngine) =
        AndroidServiceStateHost.detachFlutterEngine(engine)

    fun handleToggleAction() = machine.handleToggleAction()

    fun handleStartAction() = machine.handleStartAction()

    fun handleStopAction() = machine.handleStopAction()

    fun handleBootCompleted() = machine.handleBootCompleted()

    fun handleBroadcast(action: BroadcastAction, extra: (String) -> Long?) =
        machine.handleBroadcast(action, extra)
}

// A new subscription includes the current fault even if the stack exited between attach and commit.
internal suspend fun ServiceStateMachine.observeTunFaults(
    watch: (onLost: () -> Unit, onFault: (String) -> Unit, onState: () -> Unit) -> AutoCloseable,
) {
    changes.map { state -> state?.run?.takeIf { state.actual?.options?.enable == true } }
        .distinctUntilChanged()
        .collectLatest { run ->
            if (run == null) return@collectLatest
            var retryDelay = SESSION_REOPEN_DELAY_MILLIS
            while (true) {
                val fault = CompletableDeferred<String?>()
                val receivedState = AtomicBoolean()
                val subscription = watch(
                    { fault.complete(null) },
                    { fault.complete(it) },
                    { receivedState.set(true) },
                )
                val reason = subscription.use { fault.await() }
                if (reason != null) {
                    handleTunFault(run, reason)
                    return@collectLatest
                }
                val received = receivedState.get()
                if (received) retryDelay = SESSION_REOPEN_DELAY_MILLIS
                delay(retryDelay)
                if (!received) retryDelay = (retryDelay * 2).coerceAtMost(MAX_TUN_WATCH_REOPEN_DELAY_MILLIS)
            }
        }
}

private const val MAX_TUN_WATCH_REOPEN_DELAY_MILLIS = 8_000L
