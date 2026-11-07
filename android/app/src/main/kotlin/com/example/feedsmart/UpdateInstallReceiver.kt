package com.example.feedsmart

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build

class UpdateInstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != "${context.packageName}.UPDATE_STATUS") return
        val prefs = context.getSharedPreferences("update_installer", 0)
        if (intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1) !=
            prefs.getInt("session_id", -2)) return
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                @Suppress("DEPRECATION")
                val confirmation = if (Build.VERSION.SDK_INT >= 33)
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                else intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                try {
                    checkNotNull(confirmation)
                    context.startActivity(confirmation.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                } catch (_: Exception) {
                    // A device policy or background-launch restriction may block confirmation.
                    val id = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
                    if (id >= 0) try { context.packageManager.packageInstaller.abandonSession(id) } catch (_: Exception) { }
                    prefs.edit().putString("status", "failed").apply()
                }
            }
            PackageInstaller.STATUS_SUCCESS -> prefs.edit().putString("status", "success").apply()
            PackageInstaller.STATUS_FAILURE_ABORTED -> prefs.edit().putString("status", "cancelled").apply()
            else -> prefs.edit().putString("status", "failed").apply()
        }
    }
}
