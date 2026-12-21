"""Check the iOS provider wiring without requiring Theos."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class WiringTests(unittest.TestCase):
    def test_probe_uses_only_the_validated_overlay_and_is_not_a_sender(self):
        source = (ROOT / 'provider/vietmap-source.x').read_text()
        block = source.split('update = VMNavCopyOverlayArguments([call arguments]);', 1)[1]
        block = block.split('handler(call, result);', 1)[0]
        self.assertIn('if (valid)', block)
        self.assertIn('ObserveRoadSchema(', block.split('if (valid)', 1)[1])
        self.assertEqual(source.count('ObserveRoadSchema('), 2)
        probe = source.split('static void ObserveRoadSchema(', 1)[1].split('\n}', 1)[0]
        self.assertIn('gmaphud-road-probe.enable', probe)
        self.assertIn('GVMRoadProbeLine(', probe)
        self.assertIn('BridgeLog(line)', probe)
        self.assertNotIn('GVMCMURelay', probe)
        self.assertNotIn('SendNav', probe)
        self.assertNotIn('GVMVietMapOverlayObservation', probe)

    def test_schema_and_channel_probe_wiring_is_opt_in_and_never_sends(self):
        source = (ROOT / 'provider/vietmap-source.x').read_text()
        helper = source.split('static void GVMObserveRoadSchemaPayload(', 1)[1].split('\n}', 1)[0]
        self.assertIn('gmaphud-road-probe.enable', helper)
        self.assertIn('GVMRoadProbeGate(', helper)
        self.assertIn('GVMRoadProbeSchemaLine(', helper)
        self.assertIn('GVMFlushRoadProbeChannelsLocked(', helper)
        self.assertNotIn('GVMCMURelay', helper)
        self.assertNotIn('SendNav', helper)
        # All MethodChannel and EventChannel registrations are inventoried before target filtering.
        m_fn = source.split('static void SetMethodCallHandler(', 1)[1].split('static void InstallHook(', 1)[0]
        self.assertIn('GVMRecordRegisteredChannel(NO, name);', m_fn)
        self.assertIn('GVMRoadProbeShouldWrapExtraMethodChannel(name)', m_fn)
        self.assertIn('GVMObserveRoadSchemaPayload(GVMRoadProbeScopeMethod(@"mcall", name, cMethod)', m_fn)
        e_fn = source.split('static void SetEventStreamHandler(', 1)[1].split('originalEventSetHandler(channel, selector, handler);\n}', 1)[0]
        self.assertIn('GVMRecordRegisteredChannel(YES, name);', e_fn)
        self.assertIn('GVMRoadProbeShouldObserveEventChannel(name)', e_fn)
        self.assertIn('kGVMStreamChannelNameKey', e_fn)
        self.assertIn('kGVMStreamIsTPMSKey', e_fn)
        self.assertIn('if (!instChan && !isTPMSObj)', e_fn)
        self.assertIn('GVMRoadProbeScopeEvent(resolvedChan)', e_fn)
        # Native->Dart invokeMethod hooks also feed opt-in schema observation.
        inv_fn = source.split('static void HookedInvokeMethod(', 1)[1].split('static void GVMScanUserDefaultsForTPMS', 1)[0]
        self.assertIn('GVMRoadProbeShouldObserveInvokeChannel(chName)', inv_fn)
        self.assertIn('GVMRoadProbeScopeMethod(@"minvoke"', inv_fn)

    def test_build_and_runner_include_probe(self):
        self.assertIn('vietmap-road-probe.h', (ROOT / 'build-tweak.sh').read_text().split('cp -R')[-1].split('make -C')[0])
        self.assertIn('road-probe-tests.m', (ROOT / 'test.sh').read_text())
        self.assertIn('road-probe-integration-tests.py', (ROOT / 'test.sh').read_text())

    def test_v214_address_bar_road_parser_and_version_sync(self):
        parser = (ROOT / 'provider/hud-current-road.h').read_text()
        self.assertIn('GVMHUDAddressModelViewBlocksRoad', parser)
        self.assertIn('@"addressModelView"', parser)
        self.assertIn('@"addressShowArrow"', parser)
        self.assertIn('@"roadAddress"', parser)
        self.assertIn('@"roadName"', parser)
        source = (ROOT / 'provider/vietmap-source.x').read_text()
        self.assertIn('NSString *current=GVMHUDCurrentRoad(rawPatch,replace);', source)
        self.assertIn('if (current) GVMCMURelaySetCurrentRoad(current);', source)
        # VERSION file and tweak/control Version must stay in sync.
        version_file = (ROOT / 'VERSION').read_text().strip()
        control_lines = (ROOT / 'tweak/control').read_text().splitlines()
        control_ver = next((l.split(':', 1)[1].strip() for l in control_lines if l.startswith('Version:')), None)
        self.assertEqual(version_file, control_ver)


if __name__ == '__main__':
    unittest.main()
