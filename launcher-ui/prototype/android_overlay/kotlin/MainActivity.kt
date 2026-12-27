// Overlay source, copied into android/app/src/main/kotlin/<namespace>/ by
// tools/apply_android_overlay.py. The `package` line below is a placeholder:
// the script replaces `__NAMESPACE__` with the real namespace (D1).
package __NAMESPACE__

import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity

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
 */
class MainActivity : FlutterActivity() {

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
}
