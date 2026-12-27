package com.follow.clash.service.models

import java.math.BigInteger
import java.net.InetAddress

internal class TunAddress(value: String?, fallback: String, ipv6: Boolean) {
    val text = value?.takeUnless { it.isBlank() } ?: fallback
    val cidr: CIDR
    val dns: InetAddress
    val custom = text != fallback

    init {
        val literal = text.substringBefore('/')
        require('%' !in literal && if (ipv6) ':' in literal else literal.matches(Regex("""(\d{1,3}\.){3}\d{1,3}"""))) {
            "Invalid VPN address: $text"
        }
        cidr = text.toCIDR()
        val ip = cidr.address
        val bytes = ip.address
        require((bytes.size == 16) == ipv6 && !ip.isAnyLocalAddress && !ip.isLoopbackAddress && !ip.isMulticastAddress) {
            "Invalid VPN address: $text"
        }
        val mask = BigInteger.ONE.shiftLeft(bytes.size * 8 - cidr.prefixLength) - BigInteger.ONE
        val host = BigInteger(1, bytes).and(mask)
        require(if (ipv6) host < mask else host.signum() > 0 && host + BigInteger.ONE < mask) {
            "No usable VPN address and DNS pair in $text"
        }
        for (index in bytes.indices.reversed()) {
            bytes[index]++
            if (bytes[index].toInt() != 0) break
        }
        dns = InetAddress.getByAddress(bytes)
        require(!dns.isAnyLocalAddress && !dns.isLoopbackAddress && !dns.isMulticastAddress) {
            "Invalid VPN DNS address derived from $text"
        }
    }

    fun coveredBy(route: CIDR): Boolean {
        val raw = route.address.address
        val target = dns.address
        if (raw.size != target.size) return false
        val shift = raw.size * 8 - route.prefixLength
        return BigInteger(1, raw).shiftRight(shift) == BigInteger(1, target).shiftRight(shift)
    }
}
