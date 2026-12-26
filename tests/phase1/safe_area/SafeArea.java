import java.util.ArrayList;
import java.util.List;
import java.util.Objects;

/**
 * Phase-1 safe-area geometry prototype (pure Java, zero Android SDK dependency).
 *
 * Purpose: prove that a real game viewport can be inset so the in-framebuffer
 * top-left F3 debug rectangle stays inside rounded-corner safe circles and
 * outside display cutout avoid-rectangles, while keeping touch mapping in sync.
 *
 * Evidence scope: pure geometry verification on JVM. Android WindowInsets
 * integration and real-device visual checks remain [pending on-device].
 */
public final class SafeArea {
    private SafeArea() {}

    public enum ProtectionMode { PROTECTED, OFF }

    public record Point(double x, double y) {}

    public record Rect(double left, double top, double right, double bottom) {
        public double width() { return right - left; }
        public double height() { return bottom - top; }

        public boolean intersects(Rect other) {
            return left < other.right - 1e-9 && other.left < right - 1e-9
                && top < other.bottom - 1e-9 && other.top < bottom - 1e-9;
        }

        public boolean containsPoint(double x, double y) {
            return x >= left - 1e-9 && x <= right + 1e-9
                && y >= top - 1e-9 && y <= bottom + 1e-9;
        }
    }

    /** Rounded corner circle. For top-left, default center is (radius, radius). */
    public record Corner(double centerX, double centerY, double radius) {
        public static Corner none() { return new Corner(0, 0, 0); }
        public static Corner topLeft(double r) { return new Corner(r, r, r); }
        public static Corner topRight(double width, double r) { return new Corner(width - r, r, r); }
        public static Corner bottomLeft(double height, double r) { return new Corner(r, height - r, r); }
        public static Corner bottomRight(double width, double height, double r) {
            return new Corner(width - r, height - r, r);
        }
    }

    public record Config(
        int width,
        int height,
        Corner topLeft,
        Corner topRight,
        Corner bottomLeft,
        Corner bottomRight,
        List<Rect> avoidRects,
        double baseLeft, double baseTop, double baseRight, double baseBottom,
        double userExtraLeft, double userExtraTop, double userExtraRight, double userExtraBottom,
        double f3OffsetX, double f3OffsetY, double f3Width, double f3Height,
        double cornerSafetyPaddingPx,
        double softMaxInsetPx,
        double minViewportWidthPx,
        double minViewportHeightPx,
        ProtectionMode mode
    ) {
        public Config {
            Objects.requireNonNull(topLeft);
            Objects.requireNonNull(topRight);
            Objects.requireNonNull(bottomLeft);
            Objects.requireNonNull(bottomRight);
            avoidRects = List.copyOf(avoidRects == null ? List.of() : avoidRects);
            Objects.requireNonNull(mode);
            if (width <= 0 || height <= 0) throw new IllegalArgumentException("display size must be positive");
            if (f3Width <= 0 || f3Height <= 0) throw new IllegalArgumentException("F3 size must be positive");
        }
    }

    public record Result(
        Rect viewportRect,
        Rect f3ScreenRect,
        double leftInset,
        double topInset,
        double rightInset,
        double bottomInset,
        boolean hardFloorProtected,
        boolean geometryValid,
        List<String> warnings
    ) {
        public Result { warnings = List.copyOf(warnings); }

        /** Screen pixel -> game logical coordinate (same transform source as viewport layout). */
        public Point screenToGame(Point screen, double gameWidth, double gameHeight) {
            double vw = viewportRect.width();
            double vh = viewportRect.height();
            return new Point(
                (screen.x() - viewportRect.left()) * (gameWidth / vw),
                (screen.y() - viewportRect.top()) * (gameHeight / vh)
            );
        }

        /** Game logical coordinate -> screen pixel. */
        public Point gameToScreen(Point game, double gameWidth, double gameHeight) {
            return new Point(
                viewportRect.left() + game.x() * (viewportRect.width() / gameWidth),
                viewportRect.top() + game.y() * (viewportRect.height() / gameHeight)
            );
        }

        /** Touch should only be delivered to game when the finger lands inside the inset viewport. */
        public boolean isTouchInsideViewport(Point screen) {
            return viewportRect.containsPoint(screen.x(), screen.y());
        }
    }

    public static Result compute(Config c) {
        if (c.mode() == ProtectionMode.OFF) {
            double l = c.baseLeft() + c.userExtraLeft();
            double t = c.baseTop() + c.userExtraTop();
            double r = c.baseRight() + c.userExtraRight();
            double b = c.baseBottom() + c.userExtraBottom();
            Rect vp = rectFromInsets(c.width(), c.height(), l, t, r, b);
            Rect f3 = f3Rect(vp, c);
            boolean protectedNow = meetsHardFloor(c, l, t, r, b);
            List<String> warnings = new ArrayList<>();
            warnings.add("PROTECTION_OFF_DIAGNOSTIC_ONLY");
            if (!protectedNow) warnings.add("F3_OR_VIEWPORT_HARD_FLOOR_NOT_PROTECTED");
            return new Result(vp, f3, l, t, r, b, protectedNow, protectedNow, warnings);
        }

        // Start auto-margin computation from system base insets only, so user extra margin is
        // strictly additive on top of the auto-required margin (never absorbed into minimization).
        double l = c.baseLeft();
        double t = c.baseTop();
        double r = c.baseRight();
        double b = c.baseBottom();

        // Directly exclude edge-attached cutout/avoid rectangles from the viewport itself.
        for (Rect a : c.avoidRects()) {
            // Touching top-left or left edge region: push left inset past its right edge.
            if (a.left() <= l + 1e-6 && a.top() < c.height() * 0.5) {
                l = Math.max(l, a.right());
            }
            if (a.right() >= c.width() - r - 1e-6 && a.top() < c.height() * 0.5) {
                r = Math.max(r, c.width() - a.left());
            }
            if (a.top() <= t + 1e-6 && a.left() >= c.width() * 0.2 && a.right() <= c.width() * 0.8) {
                // Center-top punch-hole / notch.
                t = Math.max(t, a.bottom());
            }
        }

        int maxSearch = Math.min(c.width(), c.height()) / 2;
        int foundExtra = -1;
        for (int extra = 0; extra <= maxSearch; extra++) {
            if (meetsHardFloor(c, l + extra, t + extra, r + extra, b + extra)) {
                foundExtra = extra;
                break;
            }
        }

        List<String> warnings = new ArrayList<>();
        if (foundExtra < 0) {
            Rect fallbackVp = rectFromInsets(c.width(), c.height(), l, t, r, b);
            warnings.add("IMPOSSIBLE_SAFE_GEOMETRY");
            return new Result(fallbackVp, f3Rect(fallbackVp, c), l, t, r, b, false, false, warnings);
        }

        double fl = l + foundExtra + Math.max(0, c.userExtraLeft());
        double ft = t + foundExtra + Math.max(0, c.userExtraTop());
        double fr = r + foundExtra + Math.max(0, c.userExtraRight());
        double fb = b + foundExtra + Math.max(0, c.userExtraBottom());
        // Extra margin cannot normally break safety, but guard against extreme opposite-corner collisions.
        int bumpGuard = 0;
        while (!meetsHardFloor(c, fl, ft, fr, fb) && bumpGuard < maxSearch) {
            fl += 1; ft += 1; fr += 1; fb += 1;
            bumpGuard++;
        }
        Rect vp = rectFromInsets(c.width(), c.height(), fl, ft, fr, fb);
        boolean valid = vp.width() >= c.minViewportWidthPx() && vp.height() >= c.minViewportHeightPx()
            && vp.width() > 0 && vp.height() > 0;
        if (!valid) warnings.add("VIEWPORT_BELOW_MINIMUM_SIZE");
        // Soft cap NEVER clamps down the inset; it only emits a warning.
        double softLimit = Math.min(fl, ft);
        if (softLimit > c.softMaxInsetPx() + 1e-9) warnings.add("SOFT_MARGIN_EXCEEDED");

        boolean protectedNow = meetsHardFloor(c, fl, ft, fr, fb);
        if (!protectedNow) {
            valid = false;
            warnings.add("HARD_FLOOR_UNSATISFIED_AFTER_USER_MARGIN");
        }
        return new Result(vp, f3Rect(vp, c), fl, ft, fr, fb, protectedNow, valid, warnings);
    }

    private static Rect rectFromInsets(int w, int h, double l, double t, double r, double b) {
        return new Rect(l, t, w - r, h - b);
    }

    private static Rect f3Rect(Rect vp, Config c) {
        return new Rect(vp.left() + c.f3OffsetX(), vp.top() + c.f3OffsetY(),
            vp.left() + c.f3OffsetX() + c.f3Width(), vp.top() + c.f3OffsetY() + c.f3Height());
    }

    /** Hard floor: F3 corners and whole F3 box protected from rounded corners and avoidRects. */
    public static boolean meetsHardFloor(Config c, double l, double t, double r, double b) {
        Rect vp = rectFromInsets(c.width(), c.height(), l, t, r, b);
        if (vp.width() <= 0 || vp.height() <= 0) return false;
        Rect f3 = f3Rect(vp, c);
        // Whole F3 rectangle must lie inside the inset viewport.
        if (f3.left() < vp.left() - 1e-9 || f3.top() < vp.top() - 1e-9
            || f3.right() > vp.right() + 1e-9 || f3.bottom() > vp.bottom() + 1e-9) {
            return false;
        }
        Point[] corners = {
            new Point(f3.left(), f3.top()), new Point(f3.right(), f3.top()),
            new Point(f3.left(), f3.bottom()), new Point(f3.right(), f3.bottom())
        };
        for (Point p : corners) {
            if (!cornerPointSafe(c.topLeft(), c.cornerSafetyPaddingPx(), p)) return false;
            if (!cornerPointSafe(c.topRight(), c.cornerSafetyPaddingPx(), p)) return false;
            if (!cornerPointSafe(c.bottomLeft(), c.cornerSafetyPaddingPx(), p)) return false;
            if (!cornerPointSafe(c.bottomRight(), c.cornerSafetyPaddingPx(), p)) return false;
        }
        // Also check F3 rectangle center in case an avoidRect is narrow and sits between F3 corners.
        for (Rect a : c.avoidRects()) {
            if (f3.intersects(a) || a.containsPoint(f3.left(), f3.top())) return false;
        }
        return true;
    }

    private static boolean cornerPointSafe(Corner corner, double padPx, Point p) {
        double radius = corner.radius();
        if (radius <= 0) return true;
        // Only the corner quadrant bounded by the circle center lies on the rounded arc;
        // once a point passes cx or cy (into the inner screen rectangle), it is clear of that corner arc.
        if (p.x() >= corner.centerX() || p.y() >= corner.centerY()) return true;
        double safeRadius = Math.max(0.0, radius - padPx);
        double dx = corner.centerX() - p.x();
        double dy = corner.centerY() - p.y();
        return dx * dx + dy * dy <= safeRadius * safeRadius + 1e-9;
    }
}
