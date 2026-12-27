package dev.aerove.lite.data

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.Proxy
import java.security.MessageDigest
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import okhttp3.Request
import dev.aerove.lite.requests.RequestPolicySource
import dev.aerove.lite.requests.forDownload
import dev.aerove.lite.requests.DownloadCancellation

internal data class ResourceDigest(val sha256: String, val bytes: Long, val subscriptionUserInfo: String? = null, val sourceUpdatedAt: Long? = null)

class ResourceDownloader(client: OkHttpClient, private val source: RequestPolicySource) {
    constructor(client: OkHttpClient = OkHttpClient()) : this(client, RequestPolicySource.secureDefaults)
    constructor(source: RequestPolicySource) : this(OkHttpClient(), source)
    private val http = client.newBuilder()
        .proxy(Proxy.NO_PROXY)
        .followRedirects(false)
        .followSslRedirects(false)
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .callTimeout(20, TimeUnit.SECONDS)
        .build()

    internal fun policyIdentity(preferences: dev.aerove.lite.requests.RequestPreferences): String =
        sha256(org.json.JSONObject().put("userAgent",preferences.globalUserAgent ?: source.defaultUserAgent)
            .put("checkCertificate",preferences.checkCertificate).toString())

    internal suspend fun download(url: String, destination: File, limit: Long): ResourceDigest =
        download(url,destination,limit,source.snapshot())

    internal suspend fun download(url: String, destination: File, limit: Long, preferences: dev.aerove.lite.requests.RequestPreferences): ResourceDigest = withTimeout(20_000) {
        withContext(Dispatchers.IO) { downloadBounded(url, destination, limit, preferences) }
    }

    private suspend fun downloadBounded(url: String, destination: File, limit: Long, preferences: dev.aerove.lite.requests.RequestPreferences): ResourceDigest {
        val scoped = http.forDownload(preferences)
        var target = SubscriptionDownloader.parseUrl(url)
        val cancellation = DownloadCancellation(currentCoroutineContext())
        try {
        repeat(6) { redirect ->
            currentCoroutineContext().ensureActive()
            val request = Request.Builder().url(target).header("User-Agent", preferences.globalUserAgent ?: source.defaultUserAgent)
                .header("Accept", "application/octet-stream,application/yaml,text/plain").build()
            cancellation.track(scoped.newCall(request)).awaitResponse().use { response ->
                if (response.code in setOf(301, 302, 303, 307, 308)) {
                    if (redirect == 5) throw IOException("Resource redirect limit exceeded")
                    val next = response.header("Location")?.let(target::resolve)
                        ?: throw IOException("Invalid resource redirect")
                    try {
                        SubscriptionDownloader.parseUrl(next.toString())
                    } catch (failure: IllegalArgumentException) {
                        throw IOException("Invalid resource redirect", failure)
                    }
                    if (target.isHttps && !next.isHttps) throw IOException("Resource HTTPS downgrade refused")
                    target = next
                } else {
                    if (!response.isSuccessful) throw IOException("Resource HTTP ${response.code}")
                    val body = response.body ?: throw IOException("Resource response is empty")
                    if (body.contentLength() > limit) throw IOException("Resource exceeds $limit bytes")
                    return body.byteStream().use { input ->
                        copyResource(input, destination, limit).copy(subscriptionUserInfo =
                            dev.aerove.lite.resources.ResourceSubscriptionInfo.parse(response.header("Subscription-Userinfo"))?.header())
                    }
                }
            }
        }
        throw IOException("Resource redirect limit exceeded")
        } catch (failure: IOException) {
            currentCoroutineContext().ensureActive()
            throw failure
        } finally {
            cancellation.close()
            if (scoped !== http) scoped.connectionPool.evictAll()
        }
    }
}

internal suspend fun copyResource(input: java.io.InputStream, destination: File, limit: Long): ResourceDigest {
    require(!destination.exists()) { "Immutable resource already exists" }
    val digest = MessageDigest.getInstance("SHA-256")
    var count = 0L
    try {
        FileOutputStream(destination).use { output ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                currentCoroutineContext().ensureActive()
                val size = input.read(buffer)
                if (size < 0) break
                count += size
                if (count > limit) throw IOException("Resource exceeds $limit bytes")
                digest.update(buffer, 0, size)
                output.write(buffer, 0, size)
            }
            output.fd.sync()
        }
        if (count == 0L) throw IOException("Resource is empty")
        return ResourceDigest(digest.digest().hex(), count)
    } catch (failure: Throwable) {
        destination.delete()
        throw failure
    }
}

internal fun ByteArray.hex(): String = joinToString("") { "%02x".format(it) }
internal fun sha256(value: String): String = MessageDigest.getInstance("SHA-256")
    .digest(value.toByteArray(Charsets.UTF_8)).hex()

internal fun sha256(file: File): String {
    val digest = MessageDigest.getInstance("SHA-256")
    file.inputStream().use { input ->
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val size = input.read(buffer)
            if (size < 0) break
            digest.update(buffer, 0, size)
        }
    }
    return digest.digest().hex()
}
