package dev.aerove.lite.vpn

import android.app.PendingIntent
import android.net.Network
import android.os.ParcelFileDescriptor
import dev.aerove.lite.LiteApplication
import dev.aerove.lite.data.ProfileLease
import dev.aerove.lite.data.SystemDnsSnapshot
import dev.aerove.lite.networksettings.applyVpnNetworkPolicy
import dev.aerove.lite.networksettings.applyVpnTunPolicy
import dev.aerove.lite.networksettings.dnsHostRouteIfNeeded
import dev.aerove.lite.networksettings.vpnDnsAddresses
import java.io.File

/** Shared Builder policy; both backends use the same Android address/routes/app-filter/underlying rules. */
internal fun establishAndroidTun(service: LiteVpnService, plan: VpnPlan, port: Int, dnsEnabled: Boolean,
    dnsSnapshot: SystemDnsSnapshot, reservedRanges: List<String>, underlying: () -> Network?): ParcelFileDescriptor {
        check(android.net.VpnService.prepare(service) == null) { "VPN authorization is required" }
        val builder = service.Builder()
            .setSession("AEROVE Lite")
            .setBlocking(false)
            .setMetered(false)
            .setConfigureIntent(PendingIntent.getActivity(
                service, 0, dev.aerove.lite.platform.LiteLaunchIntent.create(service), PendingIntent.FLAG_IMMUTABLE,
            ))
        val networkPlan = vpnBuilderNetworkPlan(plan, port, reservedRanges)
        applyVpnNetworkPolicy(builder, networkPlan)
        applyVpnTunPolicy(builder, networkPlan)
        val builderSettings = plan.builderSettings()
        val applications = vpnApplicationPolicy(builderSettings.appFilterMode, builderSettings.packages, service.packageName)
        fun addApplication(name: String, include: Boolean) {
            try {
                if (include) builder.addAllowedApplication(name) else builder.addDisallowedApplication(name)
            } catch (_: android.content.pm.PackageManager.NameNotFoundException) {
                android.util.Log.w("AEROVE Lite", "VPN policy skipped an uninstalled application: $name")
            }
        }
        applications.allowed?.forEach { addApplication(it, true) }
        applications.disallowed.forEach { addApplication(it, false) }
        underlying()?.let { builder.setUnderlyingNetworks(arrayOf(it)) }
        val dns = if (dnsEnabled) vpnDnsAddresses(networkPlan.inet4Address, networkPlan.inet6Address)
            else physicalBuilderDns(dnsSnapshot, vpnBuilderIpv6(plan))
        check(dns.isNotEmpty()) { "The underlying network has no DNS server while custom DNS is disabled" }
        if (dnsEnabled) {
            dnsHostRouteIfNeeded(networkPlan.inet4Address, false, networkPlan.routes)?.let { builder.addRoute(it.substringBefore('/'), 32) }
            networkPlan.inet6Address?.let { dnsHostRouteIfNeeded(it, true, networkPlan.routes) }
                ?.let { builder.addRoute(it.substringBefore('/'), 128) }
        }
        dns.forEach(builder::addDnsServer)
        return checkNotNull(builder.establish()) { "VPN authorization was revoked" }.also { service.recordBuilderDns(dns) }

}

internal suspend fun releaseAndroidTunResources(application: LiteApplication, tun: ParcelFileDescriptor?, config: File?,
    profileLease: ProfileLease?, warn: (Exception) -> Unit, unlock: () -> Unit) {
    try {
        try { tun?.close() } finally {
            if (config != null && !config.delete() && config.exists()) warn(java.io.IOException("Runtime configuration cleanup failed"))
            profileLease?.let { application.profiles.release(it) }
        }
    } finally { unlock() }
}
