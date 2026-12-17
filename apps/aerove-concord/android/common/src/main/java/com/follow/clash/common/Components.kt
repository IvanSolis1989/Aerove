package com.follow.clash.common

import android.content.ComponentName

object Components {
    const val PACKAGE_NAME = "dev.aerove.concord"

    // Android components still live in the upstream com.follow.clash Java
    // namespace; only the installable application id changed.
    private const val NAMESPACE = "com.follow.clash"

    val mainActivity =
        ComponentName(GlobalState.packageName, "${NAMESPACE}.MainActivity")

    val quickActionActivity =
        ComponentName(GlobalState.packageName, "${NAMESPACE}.QuickActionActivity")

    val serviceBroadcastReceiver =
        ComponentName(GlobalState.packageName, "${NAMESPACE}.ServiceBroadcastReceiver")

    val bootRestoreReceiver =
        ComponentName(GlobalState.packageName, "${NAMESPACE}.BootRestoreReceiver")
}
