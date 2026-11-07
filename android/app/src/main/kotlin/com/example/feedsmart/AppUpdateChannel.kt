package com.example.feedsmart

import android.app.Activity
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import kotlin.concurrent.thread

/** Android's maintained PackageInstaller API, exposed only for self-updates. */
class AppUpdateChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val manager = activity.packageManager
    private val cache get() = File(activity.cacheDir, "app-updates").apply { mkdirs() }
    private var preparing = false

    init {
        MethodChannel(messenger, "swinesense/app_update").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "installedApp" -> {
                        val info = installed()
                        result.success(mapOf("version" to (info.versionName ?: ""),
                            "build" to versionCode(info), "packageName" to info.packageName))
                    }
                    "cacheDirectory" -> result.success(cache.canonicalPath)
                    "canInstall" -> result.success(canInstall())
                    "openInstallSettings" -> {
                        val intent = if (Build.VERSION.SDK_INT >= 26) {
                            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:${activity.packageName}"))
                        } else { Intent(Settings.ACTION_SECURITY_SETTINGS) }
                        activity.startActivity(intent)
                        result.success(null)
                    }
                    "takeInstallStatus" -> {
                        val prefs = activity.getSharedPreferences("update_installer", 0)
                        val status = prefs.getString("status", null)
                        prefs.edit().remove("status").apply()
                        result.success(status)
                    }
                    "install" -> {
                        val path = call.argument<String>("path")
                        val hash = call.argument<String>("sha256")
                        val code = call.argument<Number>("versionCode")?.toLong()
                        val size = call.argument<Number>("sizeBytes")?.toLong()
                        if (path == null || hash == null || code == null || size == null ||
                            !Regex("[a-f0-9]{64}").matches(hash)) {
                            result.error("invalid_apk", "Invalid update arguments", null)
                        } else if (!canInstall()) {
                            result.error("permission_denied", "Installation permission is required", null)
                        } else if (preparing) {
                            result.error("busy", "Installation already preparing", null)
                        } else {
                            preparing = true
                            thread(name = "swinesense-apk-install") {
                                try {
                                    install(File(path), hash, code, size)
                                    activity.runOnUiThread { preparing = false; result.success(null) }
                                } catch (e: UpdateException) {
                                    activity.runOnUiThread { preparing = false; result.error(e.code, e.message, null) }
                                } catch (_: Exception) {
                                    activity.runOnUiThread { preparing = false; result.error("install_failed", "Android could not prepare installation", null) }
                                }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("platform_error", "Android update action unavailable", null)
            }
        }
    }

    private fun canInstall() = Build.VERSION.SDK_INT < 26 || manager.canRequestPackageInstalls()

    @Suppress("DEPRECATION")
    private fun installed(): PackageInfo = manager.getPackageInfo(activity.packageName, signatureFlags())

    private fun signatureFlags() = if (Build.VERSION.SDK_INT >= 28)
        PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES

    @Suppress("DEPRECATION")
    private fun versionCode(info: PackageInfo): Long = if (Build.VERSION.SDK_INT >= 28)
        info.longVersionCode else info.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo): Set<String> {
        val signatures = if (Build.VERSION.SDK_INT >= 28)
            info.signingInfo?.apkContentsSigners else info.signatures
        return signatures?.map { signature ->
            MessageDigest.getInstance("SHA-256").digest(signature.toByteArray())
                .joinToString("") { "%02x".format(it) }
        }?.toSet() ?: emptySet()
    }

    @Suppress("DEPRECATION")
    private fun install(input: File, checksum: String, code: Long, size: Long) {
        val file = input.canonicalFile
        if (file.parentFile != cache.canonicalFile || !file.name.endsWith(".apk") ||
            !file.isFile || file.length() != size || size <= 0 || size > 536870912) {
            throw UpdateException("invalid_apk", "Invalid APK file")
        }
        val apk = manager.getPackageArchiveInfo(file.path, signatureFlags())
            ?: throw UpdateException("invalid_apk", "APK cannot be read")
        val current = installed()
        if (apk.packageName != activity.packageName || versionCode(apk) != code ||
            code <= versionCode(current)) {
            throw UpdateException("invalid_apk", "APK identity or version does not match")
        }
        val expectedSigners = signers(current)
        if (expectedSigners.isEmpty() || signers(apk) != expectedSigners) {
            throw UpdateException("signature_mismatch", "APK must use the existing signing certificate")
        }
        val installer = manager.packageInstaller
        val preferences = activity.getSharedPreferences("update_installer", 0)
        val previousSession = preferences.getInt("session_id", -1)
        if (previousSession >= 0) {
            try { installer.abandonSession(previousSession) } catch (_: Exception) { }
        }
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(activity.packageName)
        params.setSize(size)
        if (Build.VERSION.SDK_INT >= 31) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED)
        }
        val sessionId = installer.createSession(params)
        preferences.edit().putInt("session_id", sessionId).remove("status").apply()
        try {
            installer.openSession(sessionId).use { session ->
                val digest = MessageDigest.getInstance("SHA-256")
                file.inputStream().use { source ->
                    session.openWrite("base.apk", 0, size).use { destination ->
                        val buffer = ByteArray(64 * 1024)
                        var bytesCopied = 0L
                        while (true) {
                            val count = source.read(buffer)
                            if (count < 0) break
                            bytesCopied += count
                            if (bytesCopied > size) throw UpdateException("invalid_apk", "APK size changed")
                            digest.update(buffer, 0, count)
                            destination.write(buffer, 0, count)
                        }
                        if (bytesCopied != size) throw UpdateException("invalid_apk", "APK size changed")
                        session.fsync(destination)
                    }
                }
                if (digest.digest().joinToString("") { "%02x".format(it) } != checksum) {
                    throw UpdateException("invalid_apk", "APK checksum changed")
                }
                val intent = Intent(activity, UpdateInstallReceiver::class.java)
                    .setAction("${activity.packageName}.UPDATE_STATUS")
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                val callback = PendingIntent.getBroadcast(activity, sessionId, intent, flags)
                session.commit(callback.intentSender)
            }
        } catch (e: Exception) {
            try { installer.abandonSession(sessionId) } catch (_: Exception) { }
            throw e
        }
    }

    private class UpdateException(val code: String, message: String): Exception(message)
}
