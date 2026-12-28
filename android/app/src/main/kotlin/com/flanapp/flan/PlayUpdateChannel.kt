package com.flanapp.flan

import android.app.Activity
import androidx.lifecycle.Lifecycle
import com.google.android.play.core.appupdate.AppUpdateInfo
import com.google.android.play.core.appupdate.AppUpdateManager
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** One Play listener per engine, including downloads started in a previous process. */
class PlayUpdateChannel(private val activity: FlutterActivity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "com.flanapp.flan/play_update")
    private val options = AppUpdateOptions.defaultOptions(AppUpdateType.FLEXIBLE)
    private var manager: AppUpdateManager? = null
    private var disposed = false
    private val listener = InstallStateUpdatedListener { state ->
        val status = statusName(state.installStatus()) ?: return@InstallStateUpdatedListener
        if (manager != null) channel.invokeMethod("status", status)
    }

    init {
        channel.setMethodCallHandler { call, result ->
            if (disposed) return@setMethodCallHandler
            val play = manager ?: AppUpdateManagerFactory.create(activity).also {
                it.registerListener(listener)
                manager = it
            }
            when (call.method) {
                "check", "start" -> play.appUpdateInfo.addOnCompleteListener { task ->
                    if (disposed) return@addOnCompleteListener
                    if (!task.isSuccessful) {
                        result.success(if (call.method == "check") "unavailable" else "failed")
                        return@addOnCompleteListener
                    }
                    val info = task.result
                    val status = statusOf(info)
                    if (call.method == "start" && status == "available" && isForeground()) {
                        // Each request must use a fresh, single-use AppUpdateInfo.
                        play.startUpdateFlow(info, activity, options).addOnCompleteListener { flow ->
                            val code = if (flow.isSuccessful) flow.result else null
                            val outcome = when (code) {
                                Activity.RESULT_OK -> "downloading"
                                Activity.RESULT_CANCELED -> "cancelled"
                                else -> "failed"
                            }
                            if (!disposed) result.success(outcome)
                        }
                    } else {
                        result.success(status)
                    }
                }
                "complete" -> {
                    if (isForeground()) {
                        play.completeUpdate().addOnCompleteListener {
                            if (!disposed) result.success(if (it.isSuccessful) "installing" else "failed")
                        }
                    } else {
                        result.success("downloaded")
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun isForeground() = manager != null && !activity.isFinishing &&
        activity.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)

    private fun statusOf(info: AppUpdateInfo): String {
        val status = statusName(info.installStatus())
        return when {
            status == "downloading" || status == "downloaded" || status == "installing" -> status
            info.updateAvailability() == UpdateAvailability.UPDATE_NOT_AVAILABLE -> "current"
            info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE &&
                info.isUpdateTypeAllowed(options) -> "available"
            else -> "unavailable"
        }
    }

    private fun statusName(status: Int) = when (status) {
        InstallStatus.PENDING, InstallStatus.DOWNLOADING -> "downloading"
        InstallStatus.DOWNLOADED -> "downloaded"
        InstallStatus.INSTALLING -> "installing"
        InstallStatus.INSTALLED -> "current"
        InstallStatus.CANCELED -> "cancelled"
        InstallStatus.FAILED -> "failed"
        else -> null
    }

    fun dispose() {
        disposed = true
        manager?.unregisterListener(listener)
        manager = null
        channel.setMethodCallHandler(null)
    }
}
