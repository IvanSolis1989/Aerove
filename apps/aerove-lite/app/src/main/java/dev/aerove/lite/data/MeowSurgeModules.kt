package dev.aerove.lite.data

import java.io.File

internal object MeowSurgeModules {
    const val MAX_MODULE_BYTES = 4 * 1024 * 1024
    private const val MAX_MODULES = 128

    fun definitions(root: MutableMap<String, Any?>): List<MutableMap<String, Any?>> {
        for (key in listOf("mitm", "surge-mitm", "script", "surge-scripts")) {
            if (root.containsKey(key)) fail("$.$key", "Lite accepts only Surge routing rules; HTTPS interception and HTTP scripts are unavailable")
        }
        if (root.containsKey("surge-modules")) {
            if (root.containsKey("module")) fail("$.surge-modules", "Duplicate alias for $.module")
            root["module"] = root.remove("surge-modules")
        }
        if (!root.containsKey("module")) return emptyList()
        val modules = when (val value = root["module"]) {
            is List<*> -> value
            is String -> {
                val rows = value.lineSequence().map(String::trim).filter { line ->
                    line.isNotEmpty() && !line.startsWith('#') && !line.startsWith(';') && !line.startsWith("//")
                }.take(MAX_MODULES + 2).toList()
                if (rows.firstOrNull()?.equals("[Module]", ignoreCase = true) != true) fail("$.module", "Expected a [Module] URL list")
                rows.drop(1)
            }
            else -> fail("$.module", "Expected named Surge sources or a [Module] URL list")
        }
        if (modules.size > MAX_MODULES) fail("$.module", "Expected at most $MAX_MODULES Surge sources")
        val names = hashSetOf<String>()
        val declarations = modules.mapIndexed { index, raw ->
            val field = "$.module[$index]"
            @Suppress("UNCHECKED_CAST")
            val source = when (raw) {
                is String -> linkedMapOf<String, Any?>("name" to "url-${sha256(raw).take(24)}", "type" to "http", "url" to raw)
                is MutableMap<*, *> -> raw as MutableMap<String, Any?>
                else -> fail(field, "Expected a named Surge source or HTTPS URL")
            }
            val name = source["name"] as? String
            if (name.isNullOrBlank() || name.any(Char::isISOControl) || !names.add(name)) fail("$field.name", "Empty, invalid or duplicate module name")
            val allowed = when (source["type"]) {
                "inline" -> setOf("content")
                "file" -> setOf("path")
                "http" -> setOf("url", "interval")
                else -> fail("$field.type", "Expected an inline, file or HTTPS module")
            } + setOf("type", "name", "enabled", "arguments")
            source.keys.firstOrNull { it !in allowed }?.let { fail("$field.$it", "Unknown module source field") }
            if (source.containsKey("enabled") && source["enabled"] !is Boolean) fail("$field.enabled", "Expected a boolean")
            if (source.containsKey("arguments") && (source["arguments"] as? Map<*, *>)?.entries?.all { it.key is String && it.value is String } != true) {
                fail("$field.arguments", "Expected string names and values")
            }
            when (source["type"]) {
                "inline" -> {
                    val content = source["content"] as? String ?: fail("$field.content", "Expected module text")
                    if (content.toByteArray(Charsets.UTF_8).size > MAX_MODULE_BYTES) fail("$field.content", "Module exceeds 4 MiB")
                }
                "file" -> {
                    val path = source["path"] as? String ?: fail("$field.path", "Expected a relative .sgmodule path")
                    if (!path.endsWith(".sgmodule") || path.any { it.isISOControl() || it == ':' || it == '\\' } ||
                        path.split('/').any { it.isEmpty() || it == "." || it == ".." }) {
                        fail("$field.path", "Expected a relative .sgmodule path inside the profile imports")
                    }
                }
                "http" -> MeowHttpRuleModule.source(index, source)
            }
            source
        }
        root["module"] = declarations
        return declarations
    }

    fun publishSnapshot(index: Int, source: MutableMap<String, Any?>, file: File) {
        val content = if (source["type"] == "http") MeowHttpRuleModule.read(index, file) else try {
            file.inputStream().use { it.readBounded(MAX_MODULE_BYTES).strictUtf8PreservingBom() }
        } catch (failure: Exception) {
            throw ConfigValidationException(listOf(ConfigIssue("$.module[$index].content", "Module must be UTF-8 and at most 4 MiB"))).also { it.initCause(failure) }
        }
        source.remove("path")
        source.remove("url")
        source.remove("interval")
        source["type"] = "inline"
        source["content"] = content
    }

    private fun fail(path: String, reason: String): Nothing = throw ConfigValidationException(listOf(ConfigIssue(path, reason)))
}
