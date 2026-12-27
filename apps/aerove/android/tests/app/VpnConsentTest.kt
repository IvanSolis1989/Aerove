package com.follow.clash.plugins

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class VpnConsentTest {
    @Test
    fun `a late grant or cancellation from the dismissed prompt cannot resolve its replacement`() {
        val consent = VpnConsent()
        val results = mutableListOf<String>()
        val dismissed = mutableListOf<Int>()
        val first: (Boolean) -> Unit = { results += "A=$it" }
        var oldCode = -1
        var newCode = -1
        consent.show(first, { dismissed += it }) { oldCode = it; true }
        consent.cancel(first)
        consent.show({ results += "B=$it" }, { dismissed += it }) { newCode = it; true }

        consent.cancel(first)
        assertTrue(consent.onResult(oldCode, true))
        assertTrue(consent.onResult(oldCode, false))
        assertTrue(results.isEmpty())
        assertEquals(listOf(oldCode), dismissed)
        assertTrue(consent.onResult(newCode, true))
        assertEquals(listOf("B=true"), results)
        assertEquals(listOf(oldCode), dismissed)
    }

    @Test
    fun `replacing and detaching finish only the dialog on its own launching Activity`() {
        val consent = VpnConsent()
        val results = mutableListOf<String>()
        val dismissals = mutableListOf<Pair<String, Int>>()
        var oldCode = -1
        var newCode = -1
        consent.show({ results += "A=$it" }, { dismissals += "first" to it }) { oldCode = it; true }
        consent.show({ results += "B=$it" }, { dismissals += "second" to it }) { newCode = it; true }

        assertEquals(listOf("A=false"), results)
        assertEquals(listOf("first" to oldCode), dismissals)

        consent.close()
        consent.close()
        assertTrue(consent.onResult(newCode, true))
        assertEquals(listOf("A=false", "B=false"), results)
        assertEquals(listOf("first" to oldCode, "second" to newCode), dismissals)
    }

    @Test
    fun `a failed launch completes false and a system denial does not dismiss the completed dialog`() {
        val consent = VpnConsent()
        val results = mutableListOf<Boolean>()
        val dismissed = mutableListOf<Int>()
        var currentCode = -1
        consent.show({ results += it }, { dismissed += it }) { false }
        consent.show({ results += it }, { dismissed += it }) { currentCode = it; true }

        assertFalse(consent.onResult(1002, true))
        assertEquals(listOf(false), results)
        assertTrue(consent.onResult(currentCode, false))
        consent.close()
        assertEquals(listOf(false, false), results)
        assertTrue(dismissed.isEmpty())
    }
}
