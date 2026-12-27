package dev.aerove.lite.data

import dev.aerove.lite.flutter.MeowRuntimeSnapshot
import dev.aerove.lite.flutter.RuntimeHandoffResource
import java.io.File
import java.io.FileOutputStream
import java.nio.file.Files
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import org.json.JSONObject

data class SealedFlutterResource(val relativePath: String, val sourcePath: String, val sha256: String)

internal class ResourceGenerationLease(val directory: File, private val release: () -> Unit) {
    private var closed = false
    @Synchronized fun close() { if (!closed) { try { release() } finally { closed = true } } }
}

/** Owns the manager's candidate protection until the caller has copied and read back every file. */
class FlutterResourceLease internal constructor(val yaml: String, val directory: File,
    val resources: List<SealedFlutterResource>, private val release: suspend () -> Unit) {
    suspend fun closeAndJoin() = withContext(NonCancellable + Dispatchers.IO) { release() }
}

/** No profile/preferences repository: the sole input is the shared client's already compiled YAML. */
class FlutterResourceSealer(private val manager: ResourceBundleManager, private val defaultUserAgent: String,
    private val clock: () -> Long = System::currentTimeMillis) {
    init { require(dev.aerove.lite.requests.RequestPreferences.validUserAgent(defaultUserAgent)) }

    fun requiresGeoCapture(source: String): Boolean = manager.requiresGeoCapture(source)

    internal class ModuleRefresh(val yaml: String, val resources: List<RuntimeHandoffResource>, val checks: JSONObject)

    internal suspend fun refreshModules(snapshot: MeowRuntimeSnapshot, manual: Boolean, begin: suspend () -> File): ModuleRefresh? {
        val original = snapshot.handoff
        val metadata = JSONObject(original.runtimeSettingsJson)
        val checks = metadata.optJSONObject("flutterModuleChecks") ?: JSONObject()
        val manifestFile = owned(snapshot, "manifest.json") ?: return null
        val manifest = JSONObject(manifestFile.readBoundedFile(1024 * 1024).strictUtf8())
        val rows = manifest.getJSONArray("records")
        val records = (0 until rows.length()).map(rows::getJSONObject).filter {
            it.getString("kind") == "surge-module" && !it.isNull("url")
        }
        val now = clock()
        val due = records.filter { record ->
            val receipt = checks.optJSONObject(record.getString("key"))
            val newerCheck = receipt?.takeIf { it.optString("sha256") == record.getString("sha256") }?.optLong("checkedAt") ?: 0
            val last = maxOf(record.getLong("updatedAt"), newerCheck)
            val interval = record.getLong("interval")
            require(interval in 0..315_360_000)
            manual || interval > 0 && (last > now || now - last >= interval * 1000)
        }
        if (due.isEmpty()) return null
        val staging = begin()
        val input = checkNotNull(owned(snapshot, "input.yaml"))
        require(sha256(input) == manifest.getString("compiledInputSha256")) { "Active module declaration changed" }
        val declarations = MeowSurgeModules.definitions(ConfigYaml.parse(input.readText()))
        val compiled = ConfigYaml.parse(original.compiledYaml)
        val modules = MeowSurgeModules.definitions(compiled).associateBy { it.getValue("name") }
        val requestPolicy = dev.aerove.lite.flutter.MeowRuntimeSnapshotSettings.decode(original.runtimeSettingsJson).requests
        val policy = ProviderRequestPolicy(requestPolicy.globalUserAgent ?: defaultUserAgent, checkCertificate = true)
        val replacements = linkedMapOf<String, RuntimeHandoffResource>()
        val downloaded = mutableMapOf<String, Pair<File, ResourceDigest>>()
        for (record in due) {
            currentCoroutineContext().ensureActive()
            val key = record.getString("key")
            val index = moduleIndex(key) ?: error("Invalid active module record key")
            val declaration = declarations[index]
            val source = MeowHttpRuleModule.source(index, declaration)
            val relative = record.getString("file")
            val previous = checkNotNull(owned(snapshot, relative))
            require(declaration["enabled"] != false && declaration["type"] == "http" &&
                source.url == record.getString("url") && source.interval == record.getLong("interval") &&
                sha256(previous) == record.getString("sha256")) { "Active module declaration does not match its resource" }
            val output = File(staging, relative).apply { parentFile.mkdirs() }
            val prior = downloaded[source.url]
            val digest = if (prior == null) manager.downloadHttpRuleModule(source, output, policy).also { downloaded[source.url] = output to it }
                else Files.newInputStream(prior.first.toPath()).use { copyResource(it, output, MeowHttpRuleModule.MAX_BYTES) }
            val checkedAt = clock()
            checks.put(key, JSONObject().put("sha256", digest.sha256).put("checkedAt", checkedAt))
            if (digest.sha256 == record.getString("sha256")) continue
            val prepared = checkNotNull(modules[declaration.getValue("name")])
            MeowSurgeModules.publishSnapshot(index, prepared, output)
            record.put("sha256", digest.sha256).put("bytes", digest.bytes).put("updatedAt", checkedAt)
            replacements[relative] = RuntimeHandoffResource(relative, output.path, digest.sha256)
        }
        if (replacements.isEmpty()) return ModuleRefresh(original.compiledYaml, original.resources, checks)
        val yaml = ConfigYaml.dump(compiled)
        val configFile = File(staging, "config.yaml")
        val manifestOutput = File(staging, "manifest.json")
        replacements["config.yaml"] = writeRefreshResource(configFile, yaml)
        manifest.put("configSha256", sha256(yaml))
        replacements["manifest.json"] = writeRefreshResource(manifestOutput, manifest.toString())
        val resources = original.resources.map { asset -> replacements[asset.relativePath] ?: asset }
        return ModuleRefresh(yaml, resources, checks)
    }

    private fun writeRefreshResource(file: File, text: String): RuntimeHandoffResource {
        FileOutputStream(file).use { out -> out.write(text.toByteArray()); out.fd.sync() }
        return RuntimeHandoffResource(file.name, file.path, sha256(file))
    }

    private fun owned(snapshot: MeowRuntimeSnapshot, relative: String): File? {
        val asset = snapshot.handoff.resources.singleOrNull { it.relativePath == relative } ?: return null
        val file = File(snapshot.resourceDirectory, relative)
        require(file.toPath() == file.toPath().toRealPath() && Files.isRegularFile(file.toPath(), java.nio.file.LinkOption.NOFOLLOW_LINKS) &&
            file.toPath().startsWith(snapshot.resourceDirectory.toPath()) && sha256(file) == asset.sha256) { "Previous remote resource changed" }
        return file
    }

    suspend fun borrow(source: String, directory: File): FlutterResourceLease {
        var retained: ResourceGenerationLease? = null
        try {
            return withContext(Dispatchers.IO) {
                val owner = manager.retainGeneration(directory).also { retained = it }
                FlutterResourceLease(source, owner.directory, SealedResourceInputs.readFiles(owner.directory)) { owner.close() }
            }
        } catch (failure: Throwable) {
            withContext(NonCancellable + Dispatchers.IO) { retained?.close() }
            throw failure
        }
    }

    suspend fun prepare(source: String, checkCertificate: Boolean, selectedMap: Map<String, String> = emptyMap(), tunReconciliation: MeowTunReconciliation? = null, geoResourceReader: HostGeoResourceReader? = null,
        refreshKeys: Set<String>? = null, replacements: Map<String, SealedFlutterResource> = emptyMap(),
        previous: dev.aerove.lite.flutter.MeowRuntimeSnapshot? = null, sourceOwnerSha256: String? = null,
        sourceBindings: Map<String, SealedFlutterResource> = emptyMap()): FlutterResourceLease {
        require(sourceOwnerSha256 == null || sourceOwnerSha256.matches(Regex("[0-9a-f]{64}")))
        val root = ConfigYaml.parse(source)
        val userAgent = root["global-ua"]?.let {
            it as? String ?: throw ConfigValidationException(listOf(ConfigIssue("$.global-ua", "Expected string host policy")))
        } ?: defaultUserAgent
        if (!dev.aerove.lite.requests.RequestPreferences.validUserAgent(userAgent))
            throw ConfigValidationException(listOf(ConfigIssue("$.global-ua", "Invalid HTTP User-Agent")))
        val policy = ProviderRequestPolicy(userAgent, checkCertificate)
        // This UUID identifies only the resource transaction, never a second user/profile record.
        val owner = UUID.randomUUID().toString()
        var inputs = SealedResourceInputs(emptyList())
        var bundle: ResourceBundle? = null
        try {
            withContext(Dispatchers.IO) { inputs = manager.retainSealedInputs(root, sourceBindings) }
            val manualOverrides = linkedMapOf<String, ProviderManualOverride>()
            for (namespace in listOf("proxy-providers", "rule-providers")) {
                (root[namespace] as? Map<*, *>)?.forEach { (name, raw) ->
                    val definition = raw as? Map<*, *> ?: return@forEach
                    val key = "$.$namespace.$name"
                    if (definition["type"] == "file" && key in replacements) {
                        val sourceOwner = checkNotNull(sourceOwnerSha256) { "A verified business owner is required for a persistent file-provider edit" }
                        val path = definition["path"] as String
                        val baseline = checkNotNull(inputs.resolve(path, key)) { "Original file-provider source is not captured" }
                        manualOverrides[key] = ProviderManualOverride(sourceOwner, definitionHash(definition), baseline.sha256)
                    }
                }
            }
            if (previous != null) {
                val preferred = previousRemoteInputs(previous, root)
                val shadowed = inputs.shared.filter { row -> preferred.any { it.key == row.key } }.flatMap { listOfNotNull(it.file, it.receiptFile) }
                inputs = SealedResourceInputs(inputs.origins, preferred + inputs.shared.filter { row -> preferred.none { it.key == row.key } }, inputs.witnesses + shadowed)
            }
            val executableSource=if(root.remove("aerove-native-resource-manifest")!=null) ConfigYaml.dump(root) else source
            val prepared = manager.prepare(owner, executableSource, logicalOriginalSource=source, policyFingerprint = sha256(policy.json().toString() + "\n" + JSONObject(selectedMap.toSortedMap())),
                requestPolicy = policy, selectedMap = selectedMap.toMap(), sealedInputs = inputs,tunReconciliation=tunReconciliation,geoResourceReader=geoResourceReader,
                refreshKeys = refreshKeys, replacements = replacements, manualOverrides = manualOverrides)
            bundle = prepared
            currentCoroutineContext().ensureActive()
            val directory = prepared.directory.toPath().toRealPath().toFile()
            val manifest = JSONObject(File(directory, "manifest.json").readText())
            require(manifest.getString("sourceSha256")==sha256(source) && manifest.getString("compiledInputSha256") == sha256(executableSource) &&
                manifest.getString("configSha256") == sha256(prepared.yaml)) { "Sealed Flutter source changed" }
            val resources = withContext(Dispatchers.IO) { inputs.verify(); SealedResourceInputs.readFiles(directory) }
            return FlutterResourceLease(prepared.yaml, directory, resources) {
                try { manager.discard(owner, prepared.generation) } finally { inputs.close() }
            }
        } catch (failure: Throwable) {
            withContext(NonCancellable + Dispatchers.IO) {
                try { bundle?.let { manager.discard(owner, it.generation) } } finally { inputs.close() }
            }
            throw failure
        }
    }

    private fun definitionHash(definition: Map<*, *>): String = dev.aerove.lite.flutter.nativeLiteJsonHash(definition)

    private fun previousRemoteInputs(snapshot: MeowRuntimeSnapshot, current: Map<String, Any?>): List<SealedResourceInputs.SharedInput> {
        val manifest = JSONObject(owned(snapshot, "manifest.json")?.readText() ?: return emptyList())
        val checks = JSONObject(snapshot.handoff.runtimeSettingsJson).optJSONObject("flutterModuleChecks")
        require(manifest.getString("coreVersion") == MeowUnsupportedOutbounds.CORE)
        val input = checkNotNull(owned(snapshot, "input.yaml"))
        require(sha256(input) == manifest.getString("compiledInputSha256"))
        val source = ConfigYaml.parse(input.readText())
        val beforeModules by lazy { MeowSurgeModules.definitions(source.toMutableMap()) }
        val afterModules by lazy { MeowSurgeModules.definitions(current.toMutableMap()) }
        val rows = manifest.getJSONArray("records")
        return (0 until rows.length()).map(rows::getJSONObject).mapNotNull { record ->
            val kind = record.getString("kind")
            val key = record.getString("key")
            val definition = if (kind == "surge-module") {
                if (record.isNull("url")) return@mapNotNull null
                previousModuleDefinition(beforeModules, afterModules, record) ?: return@mapNotNull null
            } else {
                val namespace = when {
                    kind == "source-proxy" -> "proxy-providers"
                    kind == "ruleset" && key.startsWith("$.rule-providers.") && !key.endsWith(".payload") -> "rule-providers"
                    else -> return@mapNotNull null
                }
                val name = key.removePrefix("$.$namespace.")
                val previousDefinition = (source[namespace] as? Map<*, *>)?.get(name) as? Map<*, *> ?: return@mapNotNull null
                val nextDefinition = (current[namespace] as? Map<*, *>)?.get(name) as? Map<*, *> ?: return@mapNotNull null
                if (previousDefinition["type"] != "http" || nextDefinition["type"] != "http") return@mapNotNull null
                previousDefinition
            }
            val manualOverride = record.optJSONObject("manualOverride")?.let(ProviderManualOverride::parse)
            val file = checkNotNull(owned(snapshot, record.getString("file")))
            require(sha256(file) == record.getString("sha256"))
            val updatedAt = record.getLong("updatedAt")
            val verifiedCheck = checks?.optJSONObject(key)?.takeIf { kind == "surge-module" && it.getString("sha256") == record.getString("sha256") }
                ?.optLong("checkedAt")?.takeIf { it in updatedAt..clock() } ?: updatedAt
            val metadata = JSONObject().put("sourceDefinition", JSONObject(definition)).put("nativeRecord", record)
                .put("updatedAt", verifiedCheck).put("checkedAt", verifiedCheck)
                .put("interval", if (record.optBoolean("localOverride")) 0 else record.getLong("interval"))
                .put("subscriptionUserInfo", record.optString("subscriptionUserInfo").takeUnless { it == "null" } ?: "")
            manifest.optJSONObject("requestPolicy")?.let { metadata.put("requestPolicy", it) }
            SealedResourceInputs.SharedInput(key, SealedFlutterResource(record.getString("file"), file.path, record.getString("sha256")), null, metadata, manualOverride)
        }
    }

    private fun previousModuleDefinition(previous: List<Map<String, Any?>>, current: List<Map<String, Any?>>, record: JSONObject): Map<*, *>? {
        val index = moduleIndex(record.getString("key")) ?: return null
        val before = previous.getOrNull(index) ?: return null
        val after = current.getOrNull(index) ?: return null
        if (before != after || before["type"] != "http" || before["enabled"] == false) return null
        val remote = MeowHttpRuleModule.source(index, before)
        require(remote.url == record.getString("url") && remote.interval == record.getLong("interval") &&
            record.getString("format") == "sgmodule" && record.getLong("bytes") in 1..MeowHttpRuleModule.MAX_BYTES) {
            "Previous module resource does not match its declaration"
        }
        return before + mapOf("url" to remote.url, "behavior" to "", "format" to "sgmodule")
    }

    private fun moduleIndex(key: String): Int? = Regex("""\$\.module\[(\d+)]""").matchEntire(key)?.groupValues?.get(1)?.toIntOrNull()
}
