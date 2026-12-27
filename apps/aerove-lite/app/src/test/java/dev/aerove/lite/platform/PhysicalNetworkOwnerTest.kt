package dev.aerove.lite.platform

import kotlinx.coroutines.*
import kotlinx.coroutines.flow.collect
import org.junit.Assert.*
import org.junit.Test

class PhysicalNetworkOwnerTest {
    private data class Caps(val wifi: Boolean = false, val internet: Boolean = true, val ssid: String? = null)
    private data class Links(val dns: String?, val address: String = "10.0.0.2")
    private class Driver : PhysicalNetworkDriver<String, Caps, Links> {
        override var activeNetwork: String? = "wifi"
        var initial = ObservedPhysicalNetworks(setOf("wifi"), mapOf("wifi" to Caps(wifi = true)), mapOf("wifi" to Links("1.1.1.1")))
        val callbacks = mutableListOf<PhysicalNetworkEvents<String, Caps, Links>>()
        val flags = mutableListOf<Boolean>()
        val preferredCallbacks = mutableListOf<PhysicalNetworkEvents<String, Caps, Links>>()
        var active = 0
        var maximum = 0
        var failNext = false
        var failNextPreferred = false
        var preferredActive = 0
        var closeFailures = 0
        override fun seed() = initial
        override fun register(includeLocation: Boolean, events: PhysicalNetworkEvents<String, Caps, Links>): AutoCloseable {
            if (failNext) { failNext = false; throw IllegalStateException("registration failed") }
            active++
            maximum = maxOf(maximum, active)
            check(active == 1)
            callbacks += events
            flags += includeLocation
            var released = false
            return AutoCloseable {
                if (!released) {
                    if (closeFailures > 0) { closeFailures--; throw IllegalStateException("unregister not acknowledged") }
                    active--; check(active == 0); released = true
                }
            }
        }
        override fun registerPreferred(events: PhysicalNetworkEvents<String, Caps, Links>): AutoCloseable {
            if (failNextPreferred) {
                failNextPreferred = false
                throw IllegalStateException("preferred registration failed")
            }
            check(++preferredActive == 1)
            preferredCallbacks += events
            return AutoCloseable { check(--preferredActive == 0) }
        }
    }
    private fun owner(driver: Driver) = LeasedPhysicalNetworks(driver, { it.internet }, { it.wifi },
        { network, links -> links.dns?.let { "$network:$it" } }, { it.firstOrNull()?.address })

    @Test fun appServiceAndFocusShareOneRegistrationAndLastReleaseKeepsSnapshot() {
        val driver = Driver()
        val owner = owner(driver)
        val maintenance = owner.acquire()
        val service = owner.acquire()
        val focusedUi = owner.acquire()
        val snapshot = owner.snapshots.value
        assertEquals("wifi", snapshot.preferred)
        assertEquals("10.0.0.2", snapshot.address)
        assertEquals(1L, owner.revision.value)
        focusedUi.close()
        assertEquals(1, driver.active)
        service.close()
        assertEquals(1, driver.active)
        driver.callbacks.single().lost("wifi")
        driver.preferredCallbacks.single().preferredLost("wifi")
        assertNull(owner.snapshots.value.preferred)
        driver.callbacks.single().available("wifi")
        driver.callbacks.single().capabilities("wifi", Caps(wifi = true))
        driver.callbacks.single().links("wifi", Links("1.1.1.1"))
        driver.preferredCallbacks.single().preferredAvailable("wifi")
        assertEquals(3L, owner.revision.value)
        val retained = owner.snapshots.value
        maintenance.close()
        assertEquals(0, driver.active)
        assertEquals(0, driver.preferredActive)
        assertEquals(retained, owner.snapshots.value)
        val revision = owner.revision.value
        driver.callbacks.single().lost("wifi")
        assertEquals(retained, owner.snapshots.value)
        assertEquals(revision, owner.revision.value)
        maintenance.close()
        val foregroundAgain = owner.acquire()
        assertEquals(1, driver.active)
        foregroundAgain.close()
        assertEquals(1, driver.maximum)
    }

    @Test fun identicalSnapshotsDoNotJitterButDnsOrPhysicalHandleDo() {
        val driver = Driver()
        val owner = owner(driver)
        val lease = owner.acquire()
        val events = driver.callbacks.single()
        events.capabilities("wifi", Caps(wifi = true))
        val snapshot = owner.snapshots.value
        val revision = owner.revision.value
        events.capabilities("wifi", Caps(wifi = true))
        events.links("wifi", Links("1.1.1.1"))
        assertEquals(snapshot, owner.snapshots.value)
        assertEquals(revision, owner.revision.value)
        events.links("wifi", Links("9.9.9.9"))
        assertEquals("10.0.0.2", owner.snapshots.value.address)
        assertEquals(revision + 1, owner.revision.value)
        events.available("cell")
        events.capabilities("cell", Caps())
        events.links("cell", Links("9.9.9.9"))
        driver.preferredCallbacks.single().preferredAvailable("cell")
        assertEquals("cell", owner.snapshots.value.preferred)
        assertEquals(revision + 2, owner.revision.value)
        lease.close()
    }

    @Test fun locationUpgradeAndDowngradeInvalidateOldCallbacksWithoutOverlap() {
        val driver = Driver()
        val owner = owner(driver)
        val maintenance = owner.acquire()
        val old = driver.callbacks.last()
        val service = owner.acquire(true)
        assertEquals(listOf(false, true), driver.flags)
        assertTrue(owner.snapshots.value.observedCapabilities.isEmpty())
        old.lost("wifi")
        assertEquals("wifi", owner.snapshots.value.preferred)
        val authorized = driver.callbacks.last()
        authorized.capabilities("wifi", Caps(wifi = true, ssid = "Home"))
        owner.refresh()
        assertEquals("Home", owner.snapshots.value.capabilities["wifi"]!!.ssid)
        service.updateLocation(false)
        assertEquals(listOf(false, true, false), driver.flags)
        assertTrue(owner.snapshots.value.observedCapabilities.isEmpty())
        authorized.capabilities("wifi", Caps(wifi = true, ssid = "Late"))
        assertNull(owner.snapshots.value.capabilities["wifi"]!!.ssid)
        service.close()
        assertEquals(1, driver.active)
        maintenance.close()
        assertEquals(1, driver.maximum)
    }

    @Test fun bestPhysicalNetworkFollowsSystemWhileVpnAndBothTransportsStayConnected() {
        val driver = Driver()
        driver.activeNetwork = "vpn"
        driver.initial = ObservedPhysicalNetworks(
            linkedSetOf("cell", "wifi"),
            mapOf("cell" to Caps(), "wifi" to Caps(wifi = true)),
            mapOf("cell" to Links("8.8.8.8", "10.0.1.2"), "wifi" to Links("1.1.1.1")),
        )
        val owner = owner(driver)
        val lease = owner.acquire()
        val inventory = driver.callbacks.single()
        val preferred = driver.preferredCallbacks.single()
        assertNull(owner.snapshots.value.preferred)
        assertEquals(0L, owner.revision.value)

        preferred.preferredAvailable("wifi")
        assertEquals("wifi", owner.snapshots.value.preferred)
        assertEquals(1L, owner.revision.value)

        preferred.preferredAvailable("cell")
        preferred.preferredLost("wifi")
        inventory.links("wifi", Links("9.9.9.9"))
        owner.refresh()
        assertEquals(setOf("wifi", "cell"), owner.snapshots.value.networks)
        assertEquals("cell", owner.snapshots.value.preferred)
        assertEquals("10.0.1.2", owner.snapshots.value.address)
        assertEquals(2L, owner.revision.value)

        preferred.preferredAvailable("wifi")
        assertEquals("wifi", owner.snapshots.value.preferred)
        assertEquals(3L, owner.revision.value)
        inventory.lost("wifi")
        preferred.preferredLost("wifi")
        assertNull(owner.snapshots.value.preferred)
        assertEquals(4L, owner.revision.value)

        preferred.preferredAvailable("cell")
        assertEquals(5L, owner.revision.value)
        lease.close()
    }

    @Test fun newSelectionWaitsForDnsBeforeAdvancingRevision() {
        val driver = Driver()
        val owner = owner(driver)
        val lease = owner.acquire()
        val inventory = driver.callbacks.single()
        driver.preferredCallbacks.single().preferredAvailable("cell")
        assertEquals("cell", owner.snapshots.value.preferred)
        assertEquals(1L, owner.revision.value)
        inventory.capabilities("cell", Caps())
        inventory.links("cell", Links(null))
        assertEquals(1L, owner.revision.value)
        inventory.links("cell", Links("8.8.8.8"))
        assertEquals(2L, owner.revision.value)
        lease.close()
    }

    @Test fun providerDownloadWaitsForThisRegistrationAndItsSelectedLink() = runBlocking<Unit> {
        val driver = Driver()
        val owner = owner(driver)
        val earlier = owner.acquire()
        val retired = driver.preferredCallbacks.single()
        retired.preferredAvailable("wifi")
        earlier.close()
        assertTrue(owner.snapshots.value.preferredConfirmed)

        driver.activeNetwork = "vpn"
        driver.initial = driver.initial.copy(
            networks = setOf("wifi", "cell"),
            capabilities = mapOf("wifi" to Caps(wifi = true), "cell" to Caps()),
        )
        val download = async(start = CoroutineStart.UNDISPATCHED) {
            owner.withConfirmedNetwork(1_000) { network ->
                assertEquals(1, driver.preferredActive)
                network
            }
        }
        assertEquals("wifi", owner.snapshots.value.preferred)
        assertFalse(owner.snapshots.value.preferredConfirmed)
        retired.preferredAvailable("wifi")
        yield()
        assertFalse(download.isCompleted)

        driver.preferredCallbacks.last().preferredAvailable("cell")
        yield()
        assertFalse(download.isCompleted)
        driver.callbacks.last().links("cell", Links("8.8.8.8"))
        assertEquals("cell", download.await())
        assertEquals(0, driver.active)
        assertEquals(0, driver.preferredActive)
    }

    @Test fun cancelledProviderDownloadReleasesOnlyItsOwnLease() = runBlocking<Unit> {
        val driver = Driver()
        val owner = owner(driver)
        val service = owner.acquire(includeLocation = true)
        val download = async(start = CoroutineStart.UNDISPATCHED) {
            owner.withConfirmedNetwork(1_000) { fail("unconfirmed network must not be captured") }
        }
        assertFalse(download.isCompleted)
        download.cancelAndJoin()
        assertEquals(listOf(true), driver.flags)
        assertEquals(1, driver.preferredActive)

        driver.preferredCallbacks.single().preferredAvailable("wifi")
        assertEquals("wifi", owner.withConfirmedNetwork(1_000) { it })
        assertEquals(1, driver.preferredActive)
        service.close()
        assertEquals(0, driver.preferredActive)
    }

    @Test fun unconfirmedProviderDownloadTimesOutWithoutUsingSeededWifi() = runBlocking<Unit> {
        val driver = Driver()
        val owner = owner(driver)
        try {
            owner.withConfirmedNetwork(10) { fail("unconfirmed network must not be captured") }
            fail("provider download must report an unconfirmed network")
        } catch (failure: IllegalStateException) {
            assertEquals("Resource download physical network selection is not ready", failure.message)
        }
        assertEquals(0, driver.active)
        assertEquals(0, driver.preferredActive)
    }

    @Test fun disconnectedProviderDownloadReportsNoPhysicalNetwork() = runBlocking<Unit> {
        val driver = Driver()
        val owner = owner(driver)
        val service = owner.acquire()
        val preferred = driver.preferredCallbacks.single()
        preferred.preferredAvailable("wifi")
        preferred.preferredLost("wifi")
        try {
            owner.withConfirmedNetwork(1_000) { fail("disconnected network must not be captured") }
            fail("provider download must report a disconnected network")
        } catch (failure: IllegalStateException) {
            assertEquals("Resource download has no physical network", failure.message)
        } finally {
            service.close()
        }
        assertEquals(0, driver.preferredActive)
    }

    @Test fun failedPreferredRegistrationRetiresInventoryBeforeRestoringLocationDemand() {
        val driver = Driver()
        val owner = owner(driver)
        val app = owner.acquire()
        val retiredPreferred = driver.preferredCallbacks.single()
        driver.failNextPreferred = true
        try { owner.acquire(true); fail("must report preferred registration failure") } catch (_: IllegalStateException) { }
        assertEquals(listOf(false, true, false), driver.flags)
        assertEquals(1, driver.active)
        assertEquals(1, driver.preferredActive)
        retiredPreferred.preferredLost("wifi")
        assertEquals("wifi", owner.snapshots.value.preferred)
        app.close()
        assertEquals(0, driver.active)
        assertEquals(0, driver.preferredActive)
    }

    @Test fun registrationFailureRestoresExistingDemandAndRejectsRetiredCallbacks() {
        val driver = Driver()
        val owner = owner(driver)
        val app = owner.acquire()
        val old = driver.callbacks.last()
        driver.failNext = true
        try { owner.acquire(true); fail("must report registration failure") } catch (_: IllegalStateException) { }
        assertEquals(1, driver.active)
        assertEquals(listOf(false, false), driver.flags)
        old.lost("wifi")
        assertEquals("wifi", owner.snapshots.value.preferred)
        app.close()
        assertEquals(0, driver.active)
        assertEquals(1, driver.maximum)
    }

    @Test fun cancelledFocusCollectionReleasesItsLeaseWhileServiceStillOwnsDemand() = runBlocking<Unit> {
        val driver = Driver()
        val owner = owner(driver)
        val service = owner.acquire()
        val started = CompletableDeferred<Unit>()
        val focus = launch {
            val ui = owner.acquire()
            try { owner.snapshots.collect { started.complete(Unit) } } finally { ui.close() }
        }
        started.await()
        focus.cancelAndJoin()
        assertTrue(focus.isCompleted)
        assertEquals(1, driver.active)
        service.close()
        assertEquals(0, driver.active)
    }
    @Test fun failedFinalUnregisterMustBeAcknowledgedBeforeNewRegistrationCanRecoverEvents() {
        val driver = Driver()
        val owner = owner(driver)
        val lease = owner.acquire()
        val retired = driver.callbacks.single()
        driver.closeFailures = 1
        try { lease.close(); fail("must report unconfirmed unregister") } catch (_: IllegalStateException) { }
        assertEquals(1, driver.active)
        val revision = owner.revision.value
        retired.lost("wifi")
        assertEquals("wifi", owner.snapshots.value.preferred)
        val next = owner.acquire()
        assertEquals(1, driver.active)
        assertEquals(2, driver.callbacks.size)
        retired.links("wifi", Links("8.8.8.8"))
        assertEquals(revision, owner.revision.value)
        driver.callbacks.last().links("wifi", Links("9.9.9.9"))
        assertEquals(revision + 1, owner.revision.value)
        next.close()
        assertEquals(0, driver.active)
        assertEquals(1, driver.maximum)
    }

    @Test fun failedLocationUpgradeCanRetryRetirementThroughExistingDemandRefresh() {
        val driver = Driver()
        val owner = owner(driver)
        val app = owner.acquire()
        driver.closeFailures = 2
        try { owner.acquire(true); fail("must report unconfirmed unregister") } catch (_: IllegalStateException) { }
        assertEquals(listOf(false), driver.flags)
        assertEquals(1, driver.active)
        owner.refresh()
        assertEquals(listOf(false, false), driver.flags)
        val revision = owner.revision.value
        driver.callbacks.last().lost("wifi")
        driver.preferredCallbacks.last().preferredLost("wifi")
        assertEquals(revision + 1, owner.revision.value)
        app.close()
        assertEquals(0, driver.active)
        assertEquals(1, driver.maximum)
    }

    @Test fun failedLocationDowngradeCanRecoverOnSameValueLeaseUpdateWithoutLocationDemand() {
        val driver = Driver()
        val owner = owner(driver)
        val app = owner.acquire()
        val service = owner.acquire(true)
        val retired = driver.callbacks.last()
        driver.closeFailures = 1
        try { service.close(); fail("must report unconfirmed unregister") } catch (_: IllegalStateException) { }
        retired.capabilities("wifi", Caps(wifi = true, ssid = "Late"))
        assertNull(owner.snapshots.value.capabilities["wifi"]!!.ssid)
        app.updateLocation(false)
        assertEquals(listOf(false, true, false), driver.flags)
        assertTrue(owner.snapshots.value.observedCapabilities.isEmpty())
        assertEquals(1, driver.active)
        app.close()
        assertEquals(0, driver.active)
        assertEquals(1, driver.maximum)
    }

    @Test fun closedLeaseCanRetryPendingFinalUnregisterWithoutReopeningDemand() {
        val driver = Driver()
        val owner = owner(driver)
        val lease = owner.acquire()
        driver.closeFailures = 1
        try { lease.close(); fail("must report unconfirmed unregister") } catch (_: IllegalStateException) { }
        lease.close()
        assertEquals(0, driver.active)
        assertEquals(listOf(false), driver.flags)
        lease.updateLocation(true)
        assertEquals(0, driver.active)
    }

}
