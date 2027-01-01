"""Regression and source-contract tests for Mazda HUD v2.1.7-5SE."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class V217RegressionTests(unittest.TestCase):
    def test_version_and_control_match(self):
        self.assertEqual((ROOT / "VERSION").read_text().strip(), "0.2.38~hud2.1.8-bgopt2")
        self.assertIn("Version: 0.2.38~hud2.1.8-bgopt2\n", (ROOT / "tweak/control").read_text())

    def test_vietmap_main_speed_fallback_contract(self):
        nav_h = (ROOT / "provider/nav-source.h").read_text()
        nav_m = (ROOT / "provider/nav-source.m").read_text()
        vm_x = (ROOT / "provider/vietmap-source.x").read_text()
        self.assertIn("- (void)applyMainSpeed:(id)value receivedAt:(NSTimeInterval)received;", nav_h)
        self.assertIn("if (!samples[@\"speed\"] && _mainSpeedValue)", nav_m)
        self.assertIn("CFBooleanGetTypeID()", nav_m)
        self.assertIn("speed < 0 || speed > 400", nav_m)
        self.assertIn("[source applyMainSpeed:copiedSpeed receivedAt:received];", vm_x)
        self.assertIn("#include <math.h>", vm_x)

    def test_event_driven_output_refresh_contract(self):
        t_h = (ROOT / "common/source-transport.h").read_text()
        t_m = (ROOT / "common/source-transport.m").read_text()
        r_m = (ROOT / "tweak/refresh-loop.m").read_text()
        for sym in ("GVMOutputChangedName", "GVMObserveSourceOutput", "GVMObserveSelection"):
            self.assertIn(sym, t_h)
            self.assertIn(sym, t_m)
        self.assertIn("notify_post(GVMOutputChangedName(sourceID).UTF8String);", t_m)
        self.assertIn("GVMObserveSourceOutput(dispatch_get_main_queue()", r_m)
        self.assertIn("0.1-(NSProcessInfo.processInfo.systemUptime-lastRefresh)", r_m)

    def test_heartbeat_resume_and_springboard_restore(self):
        google_m = (ROOT / "tweak/google-hook.m").read_text()
        phone_m = (ROOT / "tweak/phone-overlay.m").read_text()
        relay_m = (ROOT / "tweak/placement-relay.m").read_text()
        self.assertIn("GVMHeartbeatResumed(now,lastBackgroundHeartbeat)", google_m)
        self.assertIn("if (resumed) notify_post(GVM_BACKGROUND_SIGNAL);", google_m)
        self.assertIn("GVMHeartbeatResumed(now,lastHeartbeat)", phone_m)
        self.assertIn("if (resumed) notify_post(GVM_BACKGROUND_PHONE_SIGNAL);", phone_m)
        self.assertIn(
            'if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) GVMRestoreOutputSelection();',
            relay_m,
        )

    def test_background_location_nil_guard_and_shown_signal(self):
        loc_m = (ROOT / "provider/background-location.m").read_text()
        self.assertIn("if (!name || [delegateClasses containsObject:name]) return;", loc_m)
        self.assertIn("GVM_BACKGROUND_SOURCE_SHOWN", loc_m)
        self.assertIn("UISceneWillEnterForegroundNotification", loc_m)
        self.assertIn("UISceneDidActivateNotification", loc_m)
        self.assertIn("PublishShown();", loc_m)

    def test_supervisor_safety_and_efficiency_contracts(self):
        sup_m = (ROOT / "tweak/background-supervisor.m").read_text()
        # Never key on raw clientPID > 0 (anti-battery-drain)
        self.assertIn("BOOL shouldRun = GVMBackgroundShouldRun(connected, carplayVisible, phoneVisible);", sup_m)
        self.assertNotIn("BOOL shouldRun = (connected || clientPID > 0 || phoneVisible);", sup_m)
        # Never close a source app shown on iPhone or CarPlay
        self.assertIn("if (pid==managedPID && !Shown(managedSource,pid) && !Visible(providerID))", sup_m)
        # Locked error does not burn launch attempts
        self.assertIn("LockedError(error)", sup_m)
        self.assertIn("attempts--;", sup_m)
        # Adaptive cadence + cached permission/installation checks + common runloop mode
        self.assertIn("GVMBackgroundTickInterval(false)", sup_m)
        self.assertIn("GVMBackgroundTickInterval(true)", sup_m)
        self.assertIn("cachedInstalled", sup_m)
        self.assertIn("NSRunLoopCommonModes", sup_m)
        self.assertIn("GVMObserveSelection(dispatch_get_main_queue(), tickNow);", sup_m)
        self.assertIn("GVM_BACKGROUND_SOURCE_SHOWN", sup_m)

    def test_no_unrequested_wake_fallback_or_forced_exit(self):
        policy_h = (ROOT / "tweak/background-policy.h").read_text()
        sup_m = (ROOT / "tweak/background-supervisor.m").read_text()
        for forbidden in ("GVMWakeFallbackSource", "GVMWakeOwnsProcess", "GVMHostExitDue"):
            self.assertNotIn(forbidden, policy_h)
            self.assertNotIn(forbidden, sup_m)


if __name__ == "__main__":
    unittest.main()
