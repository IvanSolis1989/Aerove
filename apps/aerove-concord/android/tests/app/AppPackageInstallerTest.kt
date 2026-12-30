package com.follow.clash.plugins

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.File

class AppPackageInstallerTest {
    @get:Rule
    val folder = TemporaryFolder()

    @Test
    fun `only APKs directly inside the private update directory are accepted`() {
        val updates = folder.newFolder("update").canonicalFile
        val apk = File(updates, "aerove.apk").apply { writeText("abc") }
        val other = folder.newFolder("update-backup").resolve(apk.name).apply { writeText("abc") }
        val incomplete = File(updates, "aerove.apk.part").apply { writeText("abc") }
        val empty = File(updates, "empty.apk").apply { createNewFile() }

        assertEquals(apk, resolveUpdateApk(updates, apk))
        assertThrows(IllegalArgumentException::class.java) { resolveUpdateApk(updates, other) }
        assertThrows(IllegalArgumentException::class.java) {
            resolveUpdateApk(updates, File(updates, "../update-backup/${apk.name}"))
        }
        assertThrows(IllegalArgumentException::class.java) { resolveUpdateApk(updates, incomplete) }
        assertThrows(IllegalArgumentException::class.java) { resolveUpdateApk(updates, empty) }
    }

    @Test
    fun `package verification hashes the bytes written to the installation destination`() {
        val apk = folder.newFile("update.apk").apply { writeText("abc") }
        val sessionBytes = ByteArrayOutputStream()

        verifyUpdateSha256(apk, ABC_SHA256.uppercase(), sessionBytes)

        assertArrayEquals("abc".toByteArray(), sessionBytes.toByteArray())
    }

    @Test
    fun `a replaced cache entry fails verification even when its size matches the original`() {
        val apk = folder.newFile("update.apk").apply { writeText("abc") }
        verifyUpdateSha256(apk, ABC_SHA256)
        apk.writeText("xyz")

        assertThrows(IllegalStateException::class.java) {
            verifyUpdateSha256(apk, ABC_SHA256, ByteArrayOutputStream())
        }
        assertThrows(IllegalArgumentException::class.java) { verifyUpdateSha256(apk, "") }
    }

    private companion object {
        const val ABC_SHA256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    }
}
