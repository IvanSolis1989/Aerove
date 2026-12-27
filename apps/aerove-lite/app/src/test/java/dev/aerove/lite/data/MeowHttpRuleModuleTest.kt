package dev.aerove.lite.data

import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import javax.net.ssl.SSLHandshakeException
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.tls.HandshakeCertificates
import okhttp3.tls.HeldCertificate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class MeowHttpRuleModuleTest {
    @get:Rule val temporary = TemporaryFolder()

    @Test fun validatesHttpsAndPreservesRefreshIntervalSemantics() {
        val url = "https://rules.example.test/list?version=1"
        assertEquals(86_400L, source(url).interval)
        assertEquals(0L, source(url, 0).interval)
        assertEquals(315_360_000L, source(url, 315_360_000L).interval)
        assertEquals(url, source(url).url)

        for (interval in listOf(-1, 315_360_001L, 1.25, "3600")) {
            val failure = assertThrows(ConfigValidationException::class.java) { source(url, interval) }
            assertEquals("$.module[2].interval", failure.issues.single().path)
        }
        for (invalid in listOf("http://rules.example.test/list", "file:///rules.sgmodule",
            "https:///rules.example.test/list", "https://rules.example.test/li st", "https://@rules.example.test/list",
            "https://user:marker@rules.example.test/list", "https://rules.example.test/list#marker")) {
            val failure = assertThrows(ConfigValidationException::class.java) { source(invalid) }
            assertEquals("$.module[2].url", failure.issues.single().path)
            assertFalse(failure.message.orEmpty().contains("marker"))
        }
    }

    @Test fun readsOnlyBoundedUtf8WithoutRewritingModuleText() {
        val file = temporary.newFile()
        val text = "\uFEFF#!name=规则\n[Rule]\nDOMAIN,rules.example.test,DIRECT\n"
        file.writeText(text)
        assertEquals(text, MeowHttpRuleModule.read(2, file))
        file.writeBytes(byteArrayOf(0xc3.toByte(), 0x28))
        val encoding = assertThrows(ConfigValidationException::class.java) { MeowHttpRuleModule.read(2, file) }
        assertEquals("$.module[2].url", encoding.issues.single().path)
        RandomAccessFile(file, "rw").use { it.setLength(MeowHttpRuleModule.MAX_BYTES + 1) }
        val size = assertThrows(ConfigValidationException::class.java) { MeowHttpRuleModule.read(2, file) }
        assertEquals("$.module[2].url", size.issues.single().path)
    }

    @Test fun resourceOwnerKeepsVerificationAndRefusesDowngradeWithCertificateSettingOff() {
        val certificate = HeldCertificate.Builder().commonName("localhost")
            .addSubjectAlternativeName("localhost").addSubjectAlternativeName("127.0.0.1").addSubjectAlternativeName("::1").build()
        val serverTls = HandshakeCertificates.Builder().heldCertificate(certificate).build()
        val testTrust = HandshakeCertificates.Builder().addTrustedCertificate(certificate.certificate).build()
        val client = OkHttpClient.Builder().sslSocketFactory(testTrust.sslSocketFactory(), testTrust.trustManager).build()
        val policy = ProviderRequestPolicy("AEROVE-Lite module test", checkCertificate = false)
        val text = "[Rule]\nDOMAIN,rules.example.test,DIRECT\n"

        MockWebServer().use { server ->
            server.useHttps(serverTls.sslSocketFactory(), false)
            server.start()
            server.enqueue(MockResponse().setBody(text))
            val remote = source(server.url("/rules.sgmodule").toString())
            val untrusted = File(temporary.root, "untrusted")
            assertThrows(SSLHandshakeException::class.java) {
                runBlocking { MeowHttpRuleModule.download(remote, untrusted, ResourceDownloader(), policy) }
            }
            assertFalse(untrusted.exists())

            val target = File(temporary.root, "module")
            val digest = runBlocking { MeowHttpRuleModule.download(remote, target, ResourceDownloader(client), policy) }
            assertEquals(text, MeowHttpRuleModule.read(2, target))
            assertEquals(sha256(target), digest.sha256)
            assertEquals(policy.userAgent, server.takeRequest().getHeader("User-Agent"))

            val cleartext = server.url("/cleartext").newBuilder().scheme("http").build()
            server.enqueue(MockResponse().setResponseCode(302).addHeader("Location", cleartext.toString()))
            val candidate = File(temporary.root, "redirect")
            val failure = assertThrows(IOException::class.java) {
                runBlocking { MeowHttpRuleModule.download(remote, candidate, ResourceDownloader(client), policy) }
            }
            assertEquals("Resource HTTPS downgrade refused", failure.message)
            assertEquals(2, server.requestCount)
            assertFalse(candidate.exists())
            assertEquals(text, MeowHttpRuleModule.read(2, target))

            val credentials = server.url("/next").newBuilder().username("private-marker").build().toString()
            for (location in listOf("/next#private-marker", credentials)) {
                server.enqueue(MockResponse().setResponseCode(302).addHeader("Location", location))
                val invalid = assertThrows(IOException::class.java) {
                    runBlocking { MeowHttpRuleModule.download(remote, candidate, ResourceDownloader(client), policy) }
                }
                assertEquals("Invalid resource redirect", invalid.message)
                assertFalse(invalid.message.orEmpty().contains("private-marker"))
                assertFalse(candidate.exists())
            }
            assertEquals(4, server.requestCount)
        }
    }

    private fun source(url: String, interval: Any? = null): MeowHttpRuleModule.Source =
        MeowHttpRuleModule.source(2, mapOf("url" to url, "interval" to interval))
}
