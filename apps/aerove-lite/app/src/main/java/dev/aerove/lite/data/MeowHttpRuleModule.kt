package dev.aerove.lite.data

import dev.aerove.lite.requests.RequestPreferences
import java.io.File
import java.io.IOException
import java.nio.charset.CharacterCodingException

internal object MeowHttpRuleModule {
    const val MAX_BYTES = 4L * 1024 * 1024
    private const val DEFAULT_INTERVAL_SECONDS = 86_400L
    private const val MAX_INTERVAL_SECONDS = 10L * 365 * 86_400

    class Source(val url: String, val interval: Long)

    fun source(index: Int, entry: Map<*, *>): Source {
        val rawUrl = entry["url"] as? String ?: throw invalid(index, ".url", "Expected an HTTPS module URL")
        val authority = rawUrl.substringAfter("://", "").takeWhile { it !in "/?#" }
        if (!rawUrl.startsWith("https://", ignoreCase = true) || authority.isEmpty() || '@' in authority ||
            rawUrl.any { it.isWhitespace() || it.isISOControl() || it == '\\' }) {
            throw invalid(index, ".url", "Expected an HTTPS module URL without user-info or a fragment")
        }
        val url = try {
            SubscriptionDownloader.parseUrl(rawUrl)
        } catch (_: IllegalArgumentException) {
            throw invalid(index, ".url", "Expected an HTTPS module URL without user-info or a fragment")
        }
        val interval = when (val value = entry["interval"]) {
            null -> DEFAULT_INTERVAL_SECONDS
            is Int -> value.toLong()
            is Long -> value
            else -> throw invalid(index, ".interval", "Expected an integer number of seconds")
        }
        if (interval !in 0..MAX_INTERVAL_SECONDS) {
            throw invalid(index, ".interval", "Expected a refresh interval from zero to ten years")
        }
        return Source(url.toString(), interval)
    }

    suspend fun download(source: Source, destination: File, downloader: ResourceDownloader,
        requestPolicy: ProviderRequestPolicy?): ResourceDigest =
        downloader.download(source.url, destination, MAX_BYTES,
            RequestPreferences(globalUserAgent = requestPolicy?.userAgent, checkCertificate = true))

    fun read(index: Int, file: File): String = try {
        file.inputStream().use { it.readBounded(MAX_BYTES.toInt()).strictUtf8PreservingBom() }
    } catch (failure: CharacterCodingException) {
        throw invalid(index, ".url", "Module response must be valid UTF-8").also { it.initCause(failure) }
    } catch (failure: IOException) {
        throw invalid(index, ".url", "Module response could not be read within the 4 MiB limit").also { it.initCause(failure) }
    }

    private fun invalid(index: Int, field: String, reason: String): ConfigValidationException =
        ConfigValidationException(listOf(ConfigIssue("$.module[$index]$field", reason)))
}
