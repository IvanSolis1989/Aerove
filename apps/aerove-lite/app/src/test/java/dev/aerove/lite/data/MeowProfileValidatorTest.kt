package dev.aerove.lite.data

import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class MeowProfileValidatorTest {
    @get:Rule val temporary = TemporaryFolder()
    private fun schema(native: NativeConfigValidator = NativeConfigValidator { null },
        prepared: NativePreparedConfigValidator = NativePreparedConfigValidator { _, _ -> null }) =
        CompatibilityValidator.forMeow(native, File(temporary.root, "runtime"), prepared) { emptySet() }
    private fun CompatibilityValidator.managedBlocking(yaml: String) = runBlocking { validateManagedSource(yaml) }
    private fun CompatibilityValidator.preparedBlocking(yaml: String, bundle: File) = runBlocking { validatePrepared(yaml, bundle) }

    @Test fun rawSelectionDeclarationsAreSourceOnlyAndDoNotOpenThePreparedRuntimeGate() = runBlocking<Unit> {
        var sourceCalls = 0
        val validator = schema(NativeConfigValidator { yaml ->
            sourceCalls++
            assertFalse(ConfigYaml.parse(yaml).containsKey("profile"))
            null
        })
        for (requested in listOf(true, false, null)) {
            val source = (requested?.let { "profile: {store-selected: $it}\n" } ?: "") + "rules: ['MATCH,DIRECT']\n"
            validator.validate(source)
            if (requested != null) {
                try { validator.validateManagedSource(source); fail("Runtime accepted an unconsumed source profile") }
                catch (error: ConfigValidationException) { assertEquals("$.profile", error.issues.first().path) }
            }
        }
        assertEquals(3, sourceCalls)
        val runtime = MeowProfileValidator(NativeConfigValidator { fail("Unconsumed runtime reached Native"); null },
            NativePreparedConfigValidator { _, _ -> fail("Unconsumed prepared runtime reached Native"); null },
            temporary.root, { emptySet() })
        for (requested in listOf(true, false)) {
            val source = "profile: {store-selected: $requested}\nrules: ['MATCH,DIRECT']\n"
            try { runtime.validate(source, false, null); fail("Unsealed runtime accepted source profile") }
            catch (error: ConfigValidationException) { assertEquals("$.profile", error.issues.first().path) }
            try { runtime.validate(source, true, temporary.root); fail("Prepared runtime accepted source profile") }
            catch (error: ConfigValidationException) { assertEquals("$.profile", error.issues.first().path) }
        }
    }

    @Test fun fixedSmartMainOutputUsesMeowSourceSchemaWithoutPrematureOfflineConversion() {
        val source = checkNotNull(javaClass.getResourceAsStream("/smart-config/meow-89abb221.json")).bufferedReader().use { it.readText() }
        var premature = 0
        val validator = schema(NativeConfigValidator { premature++; "offline cache miss must not be called before preparation" })
        val original = ConfigYaml.parse(source)
        validator.managedBlocking(source)
        assertEquals(0, premature)
        val actual = validator.resourceInput(source)
        assertEquals(149, (actual["rule-providers"] as Map<*, *>).size)
        assertEquals(168, (actual["rules"] as List<*>).size)
        for (field in listOf("dns", "hosts", "tun", "mode", "port", "external-controller", "secret", "sniffer")) assertEquals(original[field], actual[field])
        assertTrue((actual["rules"] as List<*>).any { (it as String).startsWith("AND,") })
        assertTrue((actual["rule-providers"] as Map<*, *>).values.all { (it as Map<*, *>)["proxy"] == "🚫 受限网站" })
        assertEquals("meow-rs/0.33.3-alpha/965877fa7674d28e8d6c1ffee05103c20b54ca12", validator.coreVersion)
    }

    @Test fun finalPreparedConversionReceivesActualRootAndExactNativeFieldFailure() {
        val bundle = temporary.newFolder("bundle")
        val file = File(bundle, "rules.txt").apply { writeText("example.com\n") }
        var calls = 0
        val validator = schema(prepared = NativePreparedConfigValidator { yaml, root ->
            calls++; assertEquals(bundle.canonicalFile, root)
            val engine = ConfigYaml.parse(yaml)
            assertEquals(listOf("AND,((DST-PORT,443),(NETWORK,UDP)),DIRECT"), engine["rules"])
            assertEquals(false, (engine["tun"] as Map<*, *>)["enable"])
            "$.rules[0]: fixed native conversion rejected fixture"
        })
        val source = ConfigYaml.dump(mapOf("rule-providers" to mapOf("r" to mapOf("type" to "file", "path" to file.path, "behavior" to "domain", "format" to "text")),
            "rules" to listOf("AND,((DST-PORT,443),(NETWORK,UDP)),DIRECT")))
        val error = assertThrows(ConfigValidationException::class.java) { validator.preparedBlocking(source, bundle) }
        assertEquals("$.rules[0]", error.issues.single().path)
        assertTrue(error.issues.single().reason.contains("fixed native conversion rejected fixture"))
        assertEquals(1, calls)
        val outside = source.replace(file.path, File(temporary.root, "outside.txt").apply { writeText("example.com") }.path)
        val escaped = assertThrows(ConfigValidationException::class.java) { validator.preparedBlocking(outside, bundle) }
        assertEquals("$.rule-providers.r.path", escaped.issues.single().path)
        assertEquals(1, calls)
    }

    @Test fun sourceTunAdmissionDefersOnlyTheRuntimeBuilderReceipt() = runBlocking {
        var nativeCalls = 0
        val validator = MeowProfileValidator(NativeConfigValidator { yaml ->
            nativeCalls++
            assertEquals(mapOf("enable" to false, "auto-route" to false), ConfigYaml.parse(yaml)["tun"])
            null
        }, NativePreparedConfigValidator { _, _ -> fail("Unreconciled runtime reached prepared Native"); null },
            temporary.root, { emptySet() })
        val source = "tun: {enable: true, stack: lwip, mtu: 1500, auto-route: true, dns-hijack: ['any:53']}"
        validator.validate(source, false, null, sourceAdmission = true)
        assertEquals(1, nativeCalls)
        for ((managed, bundle, admission) in listOf(
            Triple(false, null, false), Triple(true, null, true),
            Triple(true, temporary.root, true), Triple(false, temporary.root, true))) {
            try {
                validator.validate(source, managed, bundle, sourceAdmission = admission)
                fail("Runtime accepted source TUN without a Builder receipt")
            } catch (error: ConfigValidationException) { assertEquals("$.tun.enable", error.issues.first().path) }
        }
        assertEquals(1, nativeCalls)
    }

    @Test fun sourceTunAdmissionKeepsCapabilityFieldAndNetworkValidation() = runBlocking {
        val validator = MeowProfileValidator(NativeConfigValidator { fail("Invalid source reached Native"); null },
            NativePreparedConfigValidator { _, _ -> fail("Invalid source reached prepared Native"); null },
            temporary.root, { emptySet() })
        for ((tun, path) in listOf(
            "stack: system" to "$.tun.stack",
            "stack: gvisor" to "$.tun.stack",
            "stack: mixed" to "$.tun.stack",
            "stack: lwip, unknown: true" to "$.tun.unknown",
            "stack: lwip, mtu: 1" to "$.tun.mtu",
            "stack: lwip, route-address: [invalid]" to "$.tun.route-address",
            "stack: lwip, dns-hijack: ['invalid']" to "$.tun.dns-hijack")) {
            try { validator.validate("tun: {$tun}", false, null, sourceAdmission = true); fail("Invalid TUN accepted") }
            catch (error: ConfigValidationException) { assertEquals(path, error.issues.first().path) }
        }
        try { validator.validate("sourceAdmission: true\ntun: {stack: lwip}", false, null); fail("Input flag bypassed runtime gate") }
        catch (error: ConfigValidationException) { assertEquals("$.tun.stack", error.issues.first().path) }
        try { validator.validate("sourceAdmission: true\ntun: {stack: lwip}", false, null, sourceAdmission = true); fail("Input admission flag accepted") }
        catch (error: ConfigValidationException) { assertEquals("$.sourceAdmission", error.issues.first().path) }
    }

    @Test fun sourceTunEnableRequiresHostReconciliation() {
        val failure = assertThrows(ConfigValidationException::class.java) { schema().managedBlocking("tun: {enable: true}") }
        assertEquals("$.tun.enable", failure.issues.single().path)
    }

    @Test fun sourceHostOwnershipAndLegacyConstructorRemainSeparate() {
        val source = "tun: {enable: false, auto-route: true}"
        val failure = assertThrows(ConfigValidationException::class.java) { schema().managedBlocking(source) }
        assertEquals("$.tun.auto-route", failure.issues.single().path)
        val legacy = CompatibilityValidator(NativeConfigValidator { null })
        assertEquals(CompatibilityValidator.CORE_VERSION, legacy.coreVersion)
        assertThrows(ConfigValidationException::class.java) { runBlocking { legacy.validate("sniffer: {enable: true}") } }
        schema().validateRulePayload(listOf("AND,((UID,1000),(NOT,((NETWORK,UDP)))),DIRECT"), "$.payload")
    }
}
