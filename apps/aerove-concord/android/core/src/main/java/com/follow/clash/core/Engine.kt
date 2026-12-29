package com.follow.clash.core

import com.google.gson.JsonElement

const val SESSION_REOPEN_DELAY_MILLIS = 1_000L

internal fun CoreClient.engineRunning(): Boolean {
    val opened = snapshot("engine.state", emptyMap())
    return opened?.getAsJsonObject("snapshot")?.get("state")?.asString == "running"
}

internal fun CoreClient.startEngine(): Result<Unit> =
    runCatching {
        if (!engineRunning()) call("engine.start")
    }

internal fun CoreClient.watchTunFault(onLost: () -> Unit, onFault: (String) -> Unit): AutoCloseable =
    watchTunFault(onLost, onFault, onState = {})

internal fun CoreClient.watchTunFault(
    onLost: () -> Unit,
    onFault: (String) -> Unit,
    onState: () -> Unit,
): AutoCloseable {
    fun inspect(status: JsonElement) {
        val state = status.asJsonObject
        val phase = state.get("state")
        if (phase?.isJsonPrimitive == true && phase.asJsonPrimitive.isString) onState()
        val faults = state.getAsJsonArray("faults") ?: return
        val tun = faults.firstOrNull { it.asJsonObject["service"].asString == "tun" } ?: return
        onFault(tun.asJsonObject["message"].asString)
    }
    return watch("engine.state", emptyMap(), onLost, onSnapshot = ::inspect, onEvent = ::inspect)
}
