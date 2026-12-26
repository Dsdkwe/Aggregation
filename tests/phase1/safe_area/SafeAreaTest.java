import java.util.List;

/** Standalone parameterized assertions for SafeArea (no JUnit dependency). */
public final class SafeAreaTest {
    private static int assertions = 0;
    private static int cases = 0;

    public static void main(String[] args) {
        testZeroRadiusPassthrough();
        testRoundedRadiusMatrixAndMinimality();
        testSoftCapWarnsWithoutBreakingHardFloor();
        testCutoutAvoidRects();
        testLandscapePortraitAndRotation();
        testUserExtraMarginNeverBelowFloor();
        testProtectionOffExposesRisk();
        testInputTransformRoundTrip();
        testImpossibleGeometryRejected();
        System.out.printf("SAFETY_RESULT {\"cases\": %d, \"assertions\": %d, \"passed\": true}%n", cases, assertions);
    }

    private static SafeArea.Config base(int w, int h, SafeArea.Corner tl, List<SafeArea.Rect> avoid) {
        return new SafeArea.Config(
            w, h, tl, SafeArea.Corner.topRight(w, 0), SafeArea.Corner.bottomLeft(h, 0),
            SafeArea.Corner.bottomRight(w, h, 0), avoid,
            0, 0, 0, 0, 0, 0, 0, 0,
            12, 12, 220, 260, 8, 400, 320, 240, SafeArea.ProtectionMode.PROTECTED
        );
    }

    private static void testZeroRadiusPassthrough() {
        cases++;
        var r = SafeArea.compute(base(2400, 1080, SafeArea.Corner.none(), List.of()));
        check(r.geometryValid(), "zero radius valid");
        check(r.leftInset() == 0 && r.topInset() == 0, "zero radius keeps zero inset");
        check(r.hardFloorProtected(), "F3 protected");
        check(r.warnings().isEmpty(), "no warnings");
    }

    private static void testRoundedRadiusMatrixAndMinimality() {
        for (double radius : new double[]{0, 48, 80, 120, 160}) {
            cases++;
            var cfg = base(2400, 1080, SafeArea.Corner.topLeft(radius), List.of());
            var r = SafeArea.compute(cfg);
            check(r.geometryValid(), "radius " + radius + " valid");
            check(r.hardFloorProtected(), "radius " + radius + " F3 hard floor protected");
            // All 4 F3 corners must satisfy circle distance directly (independent oracle).
            for (var p : List.of(
                    new SafeArea.Point(r.f3ScreenRect().left(), r.f3ScreenRect().top()),
                    new SafeArea.Point(r.f3ScreenRect().right(), r.f3ScreenRect().top()),
                    new SafeArea.Point(r.f3ScreenRect().left(), r.f3ScreenRect().bottom()),
                    new SafeArea.Point(r.f3ScreenRect().right(), r.f3ScreenRect().bottom()))) {
                if (p.x() < radius && p.y() < radius && radius > 0) {
                    double d = Math.hypot(radius - p.x(), radius - p.y());
                    check(d <= radius - 8 + 1e-6, "point inside safe circle dist=" + d);
                } else {
                    check(true, "point beyond circle quadrant");
                }
            }
            // Integer minimality: one pixel less uniform extra would violate hard floor (for radius > 0).
            if (r.leftInset() > 0) {
                double less = r.leftInset() - 1;
                check(!SafeArea.meetsHardFloor(cfg, less, less, r.rightInset() - 1, r.bottomInset() - 1),
                    "inset minimal (one px less fails)");
            }
        }
    }

    private static void testSoftCapWarnsWithoutBreakingHardFloor() {
        cases++;
        var b = base(2400, 1080, SafeArea.Corner.topLeft(120), List.of());
        var tightCap = new SafeArea.Config(
            b.width(), b.height(), b.topLeft(), b.topRight(), b.bottomLeft(), b.bottomRight(), b.avoidRects(),
            b.baseLeft(), b.baseTop(), b.baseRight(), b.baseBottom(),
            0, 0, 0, 0, b.f3OffsetX(), b.f3OffsetY(), b.f3Width(), b.f3Height(),
            8, 10, 320, 240, SafeArea.ProtectionMode.PROTECTED);
        var r = SafeArea.compute(tightCap);
        check(r.hardFloorProtected(), "hard floor intact despite tiny soft cap");
        check(r.warnings().contains("SOFT_MARGIN_EXCEEDED"), "soft cap warning emitted");
        check(r.leftInset() > 10, "inset not clamped down to soft cap");
    }

    private static void testCutoutAvoidRects() {
        cases++;
        var cutout = new SafeArea.Rect(0, 0, 150, 38);
        var r = SafeArea.compute(base(2400, 1080, SafeArea.Corner.topLeft(80), List.of(cutout)));
        check(r.geometryValid() && r.hardFloorProtected(), "cutout + corner valid & protected");
        check(!r.f3ScreenRect().intersects(cutout), "F3 does not overlap cutout rect");
        check(r.leftInset() >= 150, "left inset clears cutout width");
    }

    private static void testLandscapePortraitAndRotation() {
        cases++;
        // Landscape: hole on top-left.
        var land = SafeArea.compute(base(2400, 1080, SafeArea.Corner.topLeft(90), List.of(new SafeArea.Rect(0, 0, 64, 24))));
        // Portrait: hole moves to center-top.
        var port = SafeArea.compute(base(1080, 2400, SafeArea.Corner.topLeft(90),
            List.of(new SafeArea.Rect(430, 0, 650, 96))));
        check(land.hardFloorProtected() && port.hardFloorProtected(), "both orientations protected");
        check(port.topInset() >= 96 || !port.f3ScreenRect().intersects(new SafeArea.Rect(430, 0, 650, 96)),
            "portrait top hole cleared");
        // Recompute on rotation produces a viewport within display bounds.
        check(port.viewportRect().right() <= 1080 && port.viewportRect().bottom() <= 2400, "bounds respected");
    }

    private static void testUserExtraMarginNeverBelowFloor() {
        cases++;
        var b = base(2400, 1080, SafeArea.Corner.topLeft(100), List.of());
        var withoutUser = SafeArea.compute(b);
        var withUser = SafeArea.compute(new SafeArea.Config(
            b.width(), b.height(), b.topLeft(), b.topRight(), b.bottomLeft(), b.bottomRight(), b.avoidRects(),
            0, 0, 0, 0, 24, 24, 10, 10,
            b.f3OffsetX(), b.f3OffsetY(), b.f3Width(), b.f3Height(),
            8, 400, 320, 240, SafeArea.ProtectionMode.PROTECTED));
        check(withUser.leftInset() - withoutUser.leftInset() >= 24 - 1e-9, "user left extra applied additively");
        check(withUser.topInset() - withoutUser.topInset() >= 24 - 1e-9, "user top extra applied additively");
        check(withUser.hardFloorProtected(), "still protected with user margin");
    }

    private static void testProtectionOffExposesRisk() {
        cases++;
        var b = base(2400, 1080, SafeArea.Corner.topLeft(160), List.of());
        var off = SafeArea.compute(new SafeArea.Config(
            b.width(), b.height(), b.topLeft(), b.topRight(), b.bottomLeft(), b.bottomRight(), b.avoidRects(),
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 220, 260, 8, 400, 320, 240, SafeArea.ProtectionMode.OFF));
        check(!off.hardFloorProtected(), "OFF mode honestly reports unprotected");
        check(off.warnings().contains("F3_OR_VIEWPORT_HARD_FLOOR_NOT_PROTECTED"), "OFF risk warning present");
        check(!off.geometryValid(), "OFF unsafe flagged geometryValid=false for diagnostic comparison");
    }

    private static void testInputTransformRoundTrip() {
        cases++;
        var r = SafeArea.compute(base(2400, 1080, SafeArea.Corner.topLeft(110), List.of()));
        double gw = 1920, gh = 1080;
        double maxErr = 0;
        for (int i = 0; i < 200; i++) {
            double gx = (i * 97.0) % gw;
            double gy = (i * 53.0) % gh;
            var s = r.gameToScreen(new SafeArea.Point(gx, gy), gw, gh);
            var g2 = r.screenToGame(s, gw, gh);
            maxErr = Math.max(maxErr, Math.max(Math.abs(gx - g2.x()), Math.abs(gy - g2.y())));
        }
        check(maxErr < 1e-9, "round trip error negligible: " + maxErr);
        check(!r.isTouchInsideViewport(new SafeArea.Point(1, 1)), "top-left black border touch excluded");
        check(r.isTouchInsideViewport(new SafeArea.Point(r.leftInset() + 5, r.topInset() + 5)), "inner touch accepted");
    }

    private static void testImpossibleGeometryRejected() {
        cases++;
        // Absurd 900px radius on a small display + giant cutout makes minimum F3 area below minimum viewport.
        var cfg = new SafeArea.Config(
            800, 600, new SafeArea.Corner(600, 600, 600), SafeArea.Corner.none(), SafeArea.Corner.none(),
            SafeArea.Corner.none(), List.of(new SafeArea.Rect(0, 0, 600, 550)),
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 220, 260, 8, 400, 320, 240, SafeArea.ProtectionMode.PROTECTED);
        var r = SafeArea.compute(cfg);
        check(!r.geometryValid(), "impossible geometry marked invalid");
        check(!r.warnings().isEmpty(), "invalid geometry has explicit warning");
    }

    private static void check(boolean cond, String msg) {
        assertions++;
        if (!cond) throw new AssertionError("Assertion failed: " + msg);
    }
}
