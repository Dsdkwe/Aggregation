// Overlay source, copied into android/app/src/main/kotlin/<namespace>/ by
// tools/apply_android_overlay.py. The `package` line below is a placeholder:
// the script replaces `__NAMESPACE__` with the real namespace (D1).
package __NAMESPACE__

import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.Settings
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Landscape immersive shell for the UI prototype.
 *
 * Contract (docs/ui/ROUND2/05_横屏沉浸模式方案.md §4):
 *  1. content draws behind the system bars (edge-to-edge),
 *  2. ONLY navigationBars are hidden, statusBars are kept visible,
 *  3. a swipe from the edge shows the navigation bar transiently,
 *  4. hiding the bar is re-applied whenever the window regains focus.
 *
 * The Dart side never calls SystemChrome.setEnabledSystemUIMode; it only
 * avoids the bars via MediaQuery.viewPaddingOf. Nothing here touches layout
 * or business logic.
 *
 * Storage channel (docs/ui/ROUND3/02_存储架构审计与方案.md §4 / §10), S4:
 *  * `isExternalStorageManager` -> bool, never prompts.
 *  * `requestManageAllFiles`    -> bool, may open the system settings page and
 *    replies with the *real* state after the user comes back.
 * Neither handler guesses: when the capability is missing the answer is false.
 */
class MainActivity : FlutterActivity() {

    /** Reply delivered after the settings page / permission dialog returns. */
    private var pendingStorageResult: MethodChannel.Result? = null

    private var micPending: MethodChannel.Result? = null
    private val audioPermission = android.Manifest.permission.RECORD_AUDIO
    private val prefs by lazy { getSharedPreferences("permission_guide", 0) }

    private fun micState(): String = when {
        !packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_MICROPHONE) -> "absent"
        androidx.core.content.ContextCompat.checkSelfPermission(this, audioPermission) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED -> "granted"
        !prefs.getBoolean("asked", false) -> "unasked"
        androidx.core.app.ActivityCompat.shouldShowRequestPermissionRationale(this, audioPermission) -> "denied"
        else -> "settings"
    }

    private fun finishMic() {
        val pending = micPending ?: return
        micPending = null
        pending.success(micState())
    }

    private fun audioChannel(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "aggregation/permissions")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "seen" -> result.success(prefs.getBoolean("seen_v1", false))
                        "finish" -> {
                            prefs.edit().putBoolean("seen_v1", true).apply()
                            result.success(null)
                        }
                        "status" -> result.success(micState())
                        "request" -> {
                            val state = micState()
                            when {
                                micPending != null || pendingStorageResult != null ->
                                    result.error("busy", "已有权限请求", null)
                                state == "settings" -> {
                                    micPending = result
                                    startActivityForResult(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                        Uri.parse("package:$packageName")), 4814)
                                }
                                state == "unasked" || state == "denied" -> {
                                    micPending = result
                                    androidx.core.app.ActivityCompat.requestPermissions(this, arrayOf(audioPermission), 4813)
                                }
                                else -> result.success(state)
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    if (micPending === result) micPending = null
                    result.error("permission", e.message, null)
                }
            }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyImmersiveNav()
    }

    // Coming back from background / notification shade / recents: the system
    // hands the navigation bar back, so hide it again.
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) applyImmersiveNav()
    }

    // ------------------------------------------------------------ channels
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        audioChannel(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORAGE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isExternalStorageManager" -> result.success(hasStorageAccess())
                    "requestManageAllFiles" -> requestManageAllFiles(result)
                    else -> result.notImplemented()
                }
            }
    }

    // Android 11+ (API 30): "所有文件访问权限" through Environment. Older builds
    // have no such switch; the legacy WRITE_EXTERNAL_STORAGE runtime permission
    // is the equivalent gate.
    private fun hasStorageAccess(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            ContextCompat.checkSelfPermission(
                this,
                android.Manifest.permission.WRITE_EXTERNAL_STORAGE,
            ) == PackageManager.PERMISSION_GRANTED
        }

    private fun requestManageAllFiles(result: MethodChannel.Result) {
        if (hasStorageAccess()) {
            result.success(true)
            return
        }
        // One system page at a time: a second concurrent call is refused
        // instead of silently overwriting the pending reply.
        if (pendingStorageResult != null) {
            result.success(false)
            return
        }
        pendingStorageResult = result
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val perApp = Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.parse("package:$packageName"),
                )
                try {
                    startActivityForResult(perApp, REQ_MANAGE_ALL_FILES)
                } catch (e: ActivityNotFoundException) {
                    // Some vendor ROMs drop the per-app page; the global list
                    // still exposes the same switch.
                    startActivityForResult(
                        Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION),
                        REQ_MANAGE_ALL_FILES,
                    )
                }
            } else {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(android.Manifest.permission.WRITE_EXTERNAL_STORAGE),
                    REQ_LEGACY_WRITE,
                )
            }
        } catch (e: Exception) {
            failPendingStorageRequest()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 4814) finishMic()
        if (requestCode == REQ_MANAGE_ALL_FILES) finishStorageRequest()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 4813) {
            if (grantResults.isNotEmpty()) prefs.edit().putBoolean("asked", true).apply()
            finishMic()
        }
        if (requestCode == REQ_LEGACY_WRITE) finishStorageRequest()
    }

    override fun onDestroy() {
        // Never leave a Dart Future hanging if the Activity dies mid-prompt.
        failPendingStorageRequest()
        micPending?.success("unknown")
        micPending = null
        super.onDestroy()
    }

    private fun finishStorageRequest() {
        val pending = pendingStorageResult ?: return
        pendingStorageResult = null
        pending.success(hasStorageAccess())
    }

    private fun failPendingStorageRequest() {
        val pending = pendingStorageResult ?: return
        pendingStorageResult = null
        try {
            pending.success(false)
        } catch (e: Exception) {
            // The Dart side is already gone; nothing left to report to.
        }
    }

    private fun applyImmersiveNav() {
        val w = window

        // (1) Let the Flutter view cover the whole window, including the areas
        //     behind the system bars.
        WindowCompat.setDecorFitsSystemWindows(w, false)

        // (2) Transparent bars and no system contrast scrim (API 29+).
        @Suppress("DEPRECATION")
        w.statusBarColor = Color.TRANSPARENT
        @Suppress("DEPRECATION")
        w.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            w.isNavigationBarContrastEnforced = false
            w.isStatusBarContrastEnforced = false
        }

        // (3) Display cutout: in landscape the punch-hole sits on a short edge.
        //     Content is allowed into that band; Dart avoids it with viewPadding.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            w.attributes = w.attributes.apply {
                layoutInDisplayCutoutMode =
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                    } else {
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                    }
            }
        }

        // (4) Hide navigationBars only. Never hide systemBars(): that would
        //     take the status bar with it, which the requirement forbids.
        val controller = WindowCompat.getInsetsController(w, w.decorView)
        controller.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.hide(WindowInsetsCompat.Type.navigationBars())
    }

    companion object {
        private const val STORAGE_CHANNEL = "com.dsdkwe.aggregation/storage"
        private const val REQ_MANAGE_ALL_FILES = 4811
        private const val REQ_LEGACY_WRITE = 4812
    }
}