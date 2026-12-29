package com.follow.clash.service

import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.system.OsConstants
import androidx.core.content.getSystemService
import com.follow.clash.common.GlobalState
import com.follow.clash.core.Core
import com.follow.clash.core.SESSION_REOPEN_DELAY_MILLIS
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress

data class PhysicalNetwork(val network: Network, val addresses: Set<String>)

data class AssignedAddress(val address: InetAddress, val prefix: Int, val temporary: Boolean)

fun dialableAddresses(linkProperties: LinkProperties): Set<String> = dialableAddresses(
    linkProperties.linkAddresses.map {
        val temporary = it.flags and OsConstants.IFA_F_TEMPORARY != 0
        AssignedAddress(it.address, it.prefixLength, temporary)
    },
)

// A temporary privacy address rotates inside a prefix that stays, so only that
// kind of IPv6 address counts by its prefix.
fun dialableAddresses(addresses: List<AssignedAddress>): Set<String> = addresses
    .filterNot { it.address.isLoopbackAddress || it.address.isLinkLocalAddress }
    .mapTo(mutableSetOf()) { (address, prefix, temporary) ->
        val bytes = address.address
        if (temporary && address is Inet6Address) {
            for (bit in prefix until bytes.size * 8) {
                bytes[bit / 8] = (bytes[bit / 8].toInt() and (0x80 shr bit % 8).inv()).toByte()
            }
        }
        "${InetAddress.getByAddress(bytes).hostAddress}/$prefix"
    }

private data class ObservedLink(val dns: List<String>, val addresses: Set<String>)

private fun LinkProperties.observedLink() = ObservedLink(
    dns = dnsServers.map { it.asSocketAddressText(DNS_PORT) }.distinct(),
    addresses = dialableAddresses(this),
)

private data class NetworkUpdate(val network: Network?, val dns: List<String>)

// Outlives every service run: the Core also tests delays and updates providers
// while stopped, and a `system` nameserver has no upstream until DNS arrives here.
object NetworkObserver {

    private val connectivity by lazy {
        GlobalState.application.getSystemService<ConnectivityManager>()
    }
    private val handler by lazy {
        Handler(HandlerThread("NetworkObserve").apply { start() }.looper)
    }
    private val listenerHandler by lazy { Handler(Looper.getMainLooper()) }
    private var selected: Network? = null
    private var properties: ObservedLink? = null
    private var latestUpdate = NetworkUpdate(null, emptyList())
    private var sentDns = listOf<String>()
    private var sentNetwork: Network? = null
    private var started = false
    private var updatePending = false
    private var retryPending = false
    private var retryDelay = SESSION_REOPEN_DELAY_MILLIS
    private val listeners = mutableMapOf<() -> Unit, Any>()

    @Volatile
    var physical: PhysicalNetwork? = null
        private set

    fun addListener(listener: () -> Unit): Boolean = synchronized(listeners) {
        if (listener in listeners) return@synchronized false
        listeners[listener] = Any()
        true
    }

    fun removeListener(listener: () -> Unit): Boolean = synchronized(listeners) {
        listeners.remove(listener) != null
    }

    private fun notifyListeners() {
        val registrations = synchronized(listeners) { listeners.toList() }
        if (registrations.isEmpty()) return
        // The app watcher registers and detaches on main. A queued notification
        // must not reach a removed listener or its replacement registration.
        listenerHandler.post {
            for ((listener, registration) in registrations) {
                if (synchronized(listeners) { listeners[listener] === registration }) listener()
            }
        }
    }

    private val request = NetworkRequest.Builder()
        .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
        .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_RESTRICTED)
        .build()

    private fun observe(action: () -> Unit) {
        if (Looper.myLooper() === handler.looper) action() else handler.post { action() }
    }

    private fun select(network: Network?) {
        if (selected == network) return
        selected = network
        properties = null
        schedule(restart = true)
    }

    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) = observe { select(network) }

        override fun onLost(network: Network) = observe {
            if (selected == network) select(null)
        }

        override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) = observe {
            if (selected == network) {
                val next = linkProperties.observedLink()
                if (properties != next) {
                    properties = next
                    schedule()
                }
            }
        }
    }

    @Synchronized
    fun start() {
        if (started) return
        runCatching {
            val manager = requireNotNull(connectivity)
            // From Android P the app's default can be its own VPN. Ask for the single best underlying network.
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ->
                    manager.registerBestMatchingNetworkCallback(request, callback, handler)
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.P -> manager.requestNetwork(request, callback, handler)
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.O -> manager.registerDefaultNetworkCallback(callback, handler)
                else -> manager.registerDefaultNetworkCallback(callback)
            }
        }.onSuccess { started = true }
            .onFailure { error -> GlobalState.log("Unable to observe networks: $error") }
    }

    private val update = Runnable {
        updatePending = false
        publish()
    }

    private val retry = Runnable {
        retryPending = false
        if (!updatePending) sendUpdate()
    }

    private fun schedule(restart: Boolean = false) {
        if (updatePending) {
            if (!restart) return
            handler.removeCallbacks(update)
        }
        updatePending = true
        handler.postDelayed(update, DNS_UPDATE_DELAY_MILLIS)
    }

    private fun publish() {
        val network = selected
        val link = properties ?: network?.let { connectivity?.getLinkProperties(it)?.observedLink() }
        val physicalNetwork = network?.let { PhysicalNetwork(it, link?.addresses.orEmpty()) }
        if (physicalNetwork != physical) {
            physical = physicalNetwork
            notifyListeners()
        }

        val next = NetworkUpdate(network, link?.dns.orEmpty())
        if (next != latestUpdate) {
            latestUpdate = next
            if (retryPending) handler.removeCallbacks(retry)
            retryPending = false
            retryDelay = SESSION_REOPEN_DELAY_MILLIS
        }
        if (!retryPending) sendUpdate()
    }

    private fun sendUpdate() {
        val (network, dns) = latestUpdate
        val changed = network != null && sentNetwork != null && network != sentNetwork
        if (dns != sentDns || changed) {
            if (!Core.updateNetwork(dns.takeIf { it != sentDns }, changed)) {
                retryPending = true
                handler.postDelayed(retry, retryDelay)
                retryDelay = (retryDelay * 2).coerceAtMost(MAX_RETRY_DELAY_MILLIS)
                return
            }
            sentDns = dns
        }
        retryDelay = SESSION_REOPEN_DELAY_MILLIS
        if (network != null) sentNetwork = network
    }
}

private const val DNS_PORT = 53
private const val DNS_UPDATE_DELAY_MILLIS = 200L
private const val MAX_RETRY_DELAY_MILLIS = 8_000L

private fun InetAddress.asSocketAddressText(port: Int): String = when (this) {
    is Inet6Address -> "[$hostAddress]:$port"
    is Inet4Address -> "$hostAddress:$port"
    else -> error("Unsupported address type: ${javaClass.name}")
}
