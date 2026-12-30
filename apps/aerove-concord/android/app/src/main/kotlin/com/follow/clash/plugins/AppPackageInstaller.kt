package com.follow.clash.plugins

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.os.Build
import androidx.core.content.IntentCompat
import com.follow.clash.common.Components
import com.follow.clash.common.GlobalState
import com.follow.clash.common.registerReceiverCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.io.File
import java.io.OutputStream
import java.security.MessageDigest

internal class AppPackageInstaller(
    private val application: Context,
    private val scope: () -> CoroutineScope,
    private val currentActivity: () -> Activity?,
    private val onMainThread: (() -> Unit) -> Unit,
) {
    private class Installation(val complete: (Int) -> Unit) {
        var sessionId: Int? = null
        var confirmationLaunched = false
    }

    private val installLock = Any()
    private var activeInstall: Installation? = null

    private val installStatusReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent == null) {
                return
            }
            val sessionId = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
            val installation = synchronized(installLock) {
                activeInstall?.takeIf { it.sessionId == sessionId }
            } ?: return
            val status = intent.getIntExtra(
                PackageInstaller.EXTRA_STATUS,
                PackageInstaller.STATUS_FAILURE,
            )
            if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                confirmInstall(installation, sessionId, intent)
                return
            }
            if (status != PackageInstaller.STATUS_SUCCESS) {
                val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
                GlobalState.log("Package install ended with $status: $message")
            }
            finish(installation, status)
        }
    }

    fun register(context: Context) {
        context.registerReceiverCompat(
            installStatusReceiver,
            IntentFilter(INSTALL_STATUS_ACTION),
        )
    }

    fun unregister(context: Context) {
        val installation = synchronized(installLock) {
            activeInstall.also { activeInstall = null }
        }
        context.unregisterReceiver(installStatusReceiver)
        if (installation != null) {
            if (!installation.confirmationLaunched) installation.sessionId?.let(::abandonSession)
            installation.complete(PackageInstaller.STATUS_FAILURE_ABORTED)
        }
    }

    fun verify(apk: File, sha256: String) {
        val cachedApk = cachedApk(apk)
        verifyUpdateSha256(cachedApk, sha256)
        verifyPackageIdentity(cachedApk)
    }

    fun install(apk: File, sha256: String, callback: (Int) -> Unit) {
        val installation = synchronized(installLock) {
            if (activeInstall == null) Installation(callback).also { activeInstall = it } else null
        }
        if (installation == null) {
            callback(PackageInstaller.STATUS_FAILURE_ABORTED)
            return
        }
        scope().launch(Dispatchers.IO) {
            try {
                check(Build.VERSION.SDK_INT < Build.VERSION_CODES.O || application.packageManager.canRequestPackageInstalls()) {
                    "Android has not granted permission to install updates from this app"
                }
                val cachedApk = cachedApk(apk)
                verifyPackageIdentity(cachedApk)
                commitInstallSession(installation, cachedApk, sha256)
            } catch (error: Exception) {
                GlobalState.log("Package install failed: $error")
                finish(installation, PackageInstaller.STATUS_FAILURE)
            }
        }
    }

    private fun finish(installation: Installation, status: Int) {
        synchronized(installLock) {
            if (activeInstall !== installation) return
            activeInstall = null
        }
        installation.complete(status)
    }

    private fun cachedApk(apk: File): File =
        resolveUpdateApk(File(application.filesDir.canonicalFile, "update"), apk)

    // The release channels intentionally share the active signer. Android verifies the staged APK again at commit.
    @Suppress("DEPRECATION")
    private fun verifyPackageIdentity(apk: File) {
        val manager = application.packageManager
        val signingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        val installed = manager.getPackageInfo(application.packageName, signingFlags)
        val candidate = requireNotNull(manager.getPackageArchiveInfo(apk.path, signingFlags)) {
            "Android could not read the update APK"
        }
        require(candidate.packageName == installed.packageName) { "Update APK package name differs from the installed app" }
        val signers = currentSigners(installed)
        require(signers.isNotEmpty() && currentSigners(candidate) == signers) {
            "Update APK signer differs from the installed app"
        }
        require(versionCode(candidate) > versionCode(installed)) { "Update APK version must exceed the installed version" }
    }

    @Suppress("DEPRECATION")
    private fun currentSigners(info: PackageInfo): Set<Signature> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        info.signingInfo?.apkContentsSigners.orEmpty().toSet()
    } else {
        info.signatures.orEmpty().toSet()
    }

    @Suppress("DEPRECATION")
    private fun versionCode(info: PackageInfo): Long = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        info.longVersionCode
    } else {
        info.versionCode.toLong()
    }

    private fun commitInstallSession(installation: Installation, apk: File, sha256: String) {
        val installer = application.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL,
        ).apply {
            setAppPackageName(application.packageName)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED)
            }
        }
        val sessionId = installer.createSession(params)
        try {
            installer.openSession(sessionId).use { session ->
                session.openWrite("base.apk", 0, apk.length()).use { output ->
                    verifyUpdateSha256(apk, sha256, output)
                    session.fsync(output)
                }
                synchronized(installLock) {
                    check(activeInstall === installation) { "Update installation already ended" }
                    installation.sessionId = sessionId
                    session.commit(installStatusIntent(sessionId).intentSender)
                }
            }
        } catch (error: Exception) {
            abandonSession(sessionId)
            throw error
        }
    }

    private fun abandonSession(sessionId: Int) {
        runCatching { application.packageManager.packageInstaller.abandonSession(sessionId) }
            .onFailure { GlobalState.log("Could not abandon package install session $sessionId: $it") }
    }

    private fun installStatusIntent(sessionId: Int): PendingIntent {
        val intent = Intent(INSTALL_STATUS_ACTION).setPackage(application.packageName)
        // The installer writes the status into the intent's extras.
        val mutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_MUTABLE
        } else {
            0
        }
        return PendingIntent.getBroadcast(
            application,
            sessionId,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or mutable,
        )
    }

    private fun confirmInstall(installation: Installation, sessionId: Int, intent: Intent) = onMainThread {
        if (!synchronized(installLock) { activeInstall === installation }) return@onMainThread
        try {
            val confirmation = checkNotNull(
                IntentCompat.getParcelableExtra(intent, Intent.EXTRA_INTENT, Intent::class.java),
            ) { "Android did not provide an update confirmation intent" }
            confirmation.flags = confirmation.flags and URI_GRANT_FLAGS.inv()
            val activity = currentActivity()
            if (activity != null) {
                activity.startActivity(confirmation)
            } else {
                application.startActivity(confirmation.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
            installation.confirmationLaunched = true
        } catch (error: Exception) {
            GlobalState.log("Could not open package install confirmation: $error")
            abandonSession(sessionId)
            finish(installation, PackageInstaller.STATUS_FAILURE)
        }
    }

    internal companion object {
        const val INSTALL_STATUS_ACTION = "${Components.PACKAGE_NAME}.action.INSTALL_STATUS"
        const val URI_GRANT_FLAGS =
            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
    }
}

internal fun resolveUpdateApk(updateDir: File, apk: File): File {
    val resolved = apk.canonicalFile
    require(updateDir.canonicalFile == updateDir && apk.isAbsolute &&
        apk.parentFile?.canonicalFile == updateDir && resolved == File(updateDir, apk.name) &&
        resolved.extension.equals("apk", ignoreCase = true) && resolved.isFile && resolved.length() > 0
    ) { "Update APK must be a file in the app update directory" }
    return resolved
}

private val sha256Pattern = Regex("[0-9a-fA-F]{64}")

internal fun verifyUpdateSha256(apk: File, expected: String, destination: OutputStream? = null) {
    require(sha256Pattern.matches(expected)) { "Invalid update APK SHA-256" }
    val digest = MessageDigest.getInstance("SHA-256")
    val buffer = ByteArray(1 shl 16)
    apk.inputStream().use { input ->
        while (true) {
            val count = input.read(buffer)
            if (count == -1) break
            digest.update(buffer, 0, count)
            destination?.write(buffer, 0, count)
        }
    }
    val actual = digest.digest().joinToString("") { "%02x".format(it) }
    check(actual.equals(expected, ignoreCase = true)) { "Update APK SHA-256 differs from the release checksum" }
}
