"""Source-contract and invariant tests for VietMap headless-background optimization (v0.2.38~hud2.1.8-bgopt1)."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]


class VietMapBGOptTests(unittest.TestCase):
    def test_version_and_control_synced(self):
        version = (ROOT / "VERSION").read_text().strip()
        control = (ROOT / "tweak/control").read_text()
        self.assertEqual(version, "0.2.38~hud2.1.8-bgopt1")
        self.assertIn("Version: 0.2.38~hud2.1.8-bgopt1\n", control)

    def test_build_wiring_and_frameworks_unchanged(self):
        build_sh = (ROOT / "build-tweak.sh").read_text()
        makefile = (ROOT / "tweak/Makefile").read_text()
        self.assertIn('cp "$source_dir/provider/"vietmap-bg-render.[mh] "$build_dir/"', build_sh)

        vm_line = next(l for l in makefile.splitlines() if l.startswith("VietMapGoogleMapsSource_FILES ="))
        self.assertIn("vietmap-bg-render.m", vm_line)
        for line in makefile.splitlines():
            if line.endswith("_FILES =") or "_FILES =" in line:
                if not line.startswith("VietMapGoogleMapsSource_FILES ="):
                    self.assertNotIn("vietmap-bg-render", line)

        vm_fw = next(l for l in makefile.splitlines() if l.startswith("VietMapGoogleMapsSource_FRAMEWORKS ="))
        self.assertEqual(vm_fw.strip(), "VietMapGoogleMapsSource_FRAMEWORKS = UIKit Foundation CoreLocation")
        self.assertNotIn("MetalKit", vm_fw)
        self.assertNotIn("QuartzCore", vm_fw)

    def test_bg_render_module_invariants(self):
        hdr = (ROOT / "provider/vietmap-bg-render.h").read_text()
        src = (ROOT / "provider/vietmap-bg-render.m").read_text()

        for sym in (
            "GVMVietMapIsHeadlessBackground",
            "GVMVietMapBGFilterMapboxGPSEnabled",
            "GVMVietMapRefreshBackgroundRender",
        ):
            self.assertIn(sym, hdr)
            self.assertIn(sym, src)

        # Strict bundle gate.
        self.assertIn('@"vn.vietmap.live"', src)
        # Preferences domain & default-YES toggles.
        self.assertIn('CFSTR("com.chou.gmaphud")', src)
        self.assertIn('CFSTR("bgPauseMapRender")', src)
        self.assertIn('CFSTR("bgFilterMapboxGPS")', src)
        self.assertIn("ReadBoolPreference(kPrefPauseMapRender, YES)", src)
        self.assertIn("ReadBoolPreference(kPrefFilterMapboxGPS, YES)", src)
        self.assertIn("CFPreferencesAppSynchronize(kPrefsDomain)", src)

        # Required lifecycle notifications.
        for notif in (
            "UIApplicationDidEnterBackgroundNotification",
            "UIApplicationWillEnterForegroundNotification",
            "UIApplicationDidBecomeActiveNotification",
            "UISceneDidEnterBackgroundNotification",
            "UISceneWillEnterForegroundNotification",
            "UISceneDidActivateNotification",
            "UISceneWillDeactivateNotification",
            "UISceneDidDisconnectNotification",
            "UISceneWillConnectNotification",
        ):
            self.assertIn(notif, src)

        # Dynamic lookup only (no compile-time links to MetalKit/QuartzCore).
        self.assertNotIn("#import <MetalKit/", src)
        self.assertNotIn("#include <MetalKit/", src)
        self.assertNotIn("#import <QuartzCore/", src)
        self.assertNotIn("#include <QuartzCore/", src)
        self.assertIn('NSClassFromString(@"CADisplayLink")', src)
        self.assertIn('NSClassFromString(@"MTKView")', src)
        self.assertIn("displayLinkWithTarget:selector:", src)
        self.assertIn("updateWith:", src)
        self.assertIn("didMoveToWindow", src)
        self.assertIn("releaseDrawables", src)

        # ABSOLUTE INVARIANT: zero interference with Flutter, VMLocationEngine, audio, or channels.
        for forbidden in (
            "Flutter.framework",
            "FlutterMetalLayer",
            "VMLocationEngine",
            "AVAudioSession",
            "vm_sound",
            "just_audio",
            "audioplayers_darwin",
            "audio_session",
            "vml_main_channel",
            "vietmap_car_method_channel",
        ):
            self.assertNotIn(forbidden, src)
            self.assertNotIn(forbidden, hdr)

    def test_background_location_guards_and_fail_open(self):
        loc = (ROOT / "provider/background-location.m").read_text()
        self.assertIn('#if !GVM_GOFA_SOURCE && !GVM_WAZE_SOURCE\n#import "vietmap-bg-render.h"', loc)
        self.assertIn("GVMVietMapIsPrimaryLocationDelegate(nameUTF8)", loc)
        self.assertIn("GVMVietMapIsMapboxLocationDelegate(nameUTF8)", loc)
        self.assertIn("GVMVietMapShouldAllowLocationLease(", loc)
        self.assertIn("GVMVietMapShouldSuppressMapboxGPS(", loc)
        self.assertIn("GVMVietMapRefreshBackgroundRender();", loc)
        self.assertIn("primaryDelegateObserved", loc)
        self.assertIn("mapboxSuppressed", loc)
        self.assertIn("mapbox GPS suppressed in headless background", loc)
        # Cold-start forcedRunning must remain GOFA/Waze-only to avoid double-starting VietMap GPS.
        self.assertIn("#if GVM_GOFA_SOURCE || GVM_WAZE_SOURCE\n        // A native cold background launch", loc)
        # Check balanced #if/#endif preprocessor directives.
        depth = 0
        for line in loc.splitlines():
            stripped = line.strip()
            if re.match(r"^#(if|ifdef|ifndef)\b", stripped):
                depth += 1
            elif re.match(r"^#endif\b", stripped):
                depth -= 1
                self.assertGreaterEqual(depth, 0)
        self.assertEqual(depth, 0)

    def test_ci_workflow_runs_bgopt_tests_and_targets_branch(self):
        wf = (ROOT / ".github/workflows/build.yml").read_text()
        self.assertIn("hoan/v0.2.38-hud2.1.8-bgopt1", wf)
        self.assertIn("python3 tests/vietmap-bgopt-tests.py", wf)
        test_sh = (ROOT / "test.sh").read_text()
        self.assertIn("vietmap-bgopt-tests.py", test_sh)


if __name__ == "__main__":
    unittest.main()
