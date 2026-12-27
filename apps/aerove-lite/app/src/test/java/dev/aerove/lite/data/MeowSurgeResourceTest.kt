package dev.aerove.lite.data

import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class MeowSurgeResourceTest {
    @get:Rule val temporary = TemporaryFolder()

    @Test fun profileArchiveSealsLocalRulesAndRetainsLastValidGeneration() = runBlocking<Unit> {
        val home = File(temporary.root, "runtime")
        val profile = UUID.randomUUID().toString()
        val rules = "[Rule]\nDOMAIN,synthetic.test,REJECT\n"
        val source = """
            module:
              - {name: Archived, type: file, path: modules/local.sgmodule}
              - {name: Inactive, type: file, path: missing.sgmodule, enabled: false}
            rules: ['MATCH,DIRECT']
        """.trimIndent()
        val schema = CompatibilityValidator.forMeow(NativeConfigValidator { error("Expected a prepared generation") }, home,
            NativePreparedConfigValidator { yaml, _ ->
                val entries = ConfigYaml.parse(yaml)["module"] as List<*>
                val snapshot = entries.single() as Map<*, *>
                assertEquals("inline", snapshot["type"])
                assertFalse(snapshot.containsKey("path"))
                if (snapshot["content"] == rules) null else "$.module[0].content: synthetic rejection"
            }) { emptySet() }
        val manager = ResourceBundleManager(home, schema, NativeResourceValidator { _, _, _, _ -> error("Modules validate in the full converter") })
        val input = archive("config.yaml" to source, "modules/local.sgmodule" to rules)
        val first = manager.importArchive(profile, input.inputStream()) { yaml -> manager.prepare(profile, yaml) }
        assertEquals(source, File(first.directory, "input.yaml").readText())
        val manifest = JSONObject(File(first.directory, "manifest.json").readText())
        val record = manifest.getJSONArray("records").getJSONObject(0)
        assertEquals("surge-module", record.getString("kind"))
        assertEquals("$.module[0]", record.getString("key"))
        assertEquals(sha256(rules), record.getString("sha256"))
        assertEquals(rules, File(first.directory, record.getString("file")).readText())

        manager.importLocal(profile, "modules/local.sgmodule", "[Unrecognized]\n".byteInputStream())
        try {
            manager.prepare(profile, source, first, setOf("*"))
            fail("A rejected module reached the published generation")
        } catch (failure: ConfigValidationException) {
            assertTrue(failure.issues.any { it.path == "$.module[0].content" })
        }
        assertEquals(first.yaml, manager.load(profile, first.generation, source).yaml)
        assertEquals(listOf(first.generation), first.directory.parentFile.list()!!.toList())
    }

    @Test fun moduleShorthandUsesTheSameSourceIdentityAsTheNamedProjection() {
        val url = "https://example.invalid/alpha.sgmodule"
        val list = MeowSurgeModules.definitions(ConfigYaml.parse("module: ['$url']"))
        val block = MeowSurgeModules.definitions(ConfigYaml.parse("surge-modules: |\n  [Module]\n  # comment\n  $url\n"))
        assertEquals(list, block)
        assertEquals("url-${sha256(url).take(24)}", list.single()["name"])
    }

    private fun archive(vararg files: Pair<String, String>): ByteArray = ByteArrayOutputStream().also { bytes ->
        ZipOutputStream(bytes).use { zip ->
            for ((name, content) in files) {
                zip.putNextEntry(ZipEntry(name))
                zip.write(content.toByteArray(Charsets.UTF_8))
                zip.closeEntry()
            }
        }
    }.toByteArray()
}
