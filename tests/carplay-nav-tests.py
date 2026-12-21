"""Tests for CarPlay Navigation Hook (carplay-nav-hook.[mh]) and Mazda HUD Mapping."""
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

root = Path(__file__).resolve().parents[1]


class CarPlayNavHookSourceTests(unittest.TestCase):
    """Validate carplay-nav-hook.h/.m contract, maneuver mapping, and diacritics handling."""

    def setUp(self):
        self.header = (root / "tweak/carplay-nav-hook.h").read_text()
        self.impl = (root / "tweak/carplay-nav-hook.m").read_text()
        self.google_hook = (root / "tweak/google-hook.m").read_text()
        self.makefile = (root / "tweak/Makefile").read_text()

    def test_header_exports(self):
        self.assertIn("GVMInstallCarPlayNavHook", self.header)
        self.assertIn("GVMMapCarPlayManeuverToMazdaHUD", self.header)
        self.assertIn("GVMStripVietnameseDiacritics", self.header)
        self.assertIn("GVMNormalizeVietnameseForHUD", self.header)
        self.assertIn("GVMExtractRoadName", self.header)

    def test_installed_in_google_hook(self):
        self.assertIn('#import "carplay-nav-hook.h"', self.google_hook)
        self.assertIn("GVMInstallCarPlayNavHook();", self.google_hook)

    def test_added_to_makefile(self):
        self.assertIn("carplay-nav-hook.m", self.makefile)

    def test_handles_dlopen_carplay_framework(self):
        self.assertIn("dlopen", self.impl)
        self.assertIn("CarPlay.framework/CarPlay", self.impl)

    def test_hooks_cp_navigation_session(self):
        self.assertIn("CPNavigationSession", self.impl)
        self.assertIn("updateTravelEstimates:forManeuver:", self.impl)
        self.assertIn("setManeuvers:", self.impl)
        self.assertIn("finishTrip", self.impl)
        self.assertIn("cancelTrip", self.impl)
        self.assertIn("pauseTripForReason:description:", self.impl)

    def test_roundabout_precedes_uturn_in_text_mapper(self):
        fn_idx = self.impl.index("uint16_t GVMMapInstructionTextToMazdaHUD(")
        fn_body = self.impl[fn_idx:fn_idx + 4000]
        self.assertLess(fn_body.index('"vong xuyen"'), fn_body.index('"arrow.uturn"'))

    def test_maneuver_mapping_coverage(self):
        self.assertIn("GVMMapCarPlayManeuverToMazdaHUD", self.impl)
        self.assertIn("case 1:  return 2;", self.impl)
        self.assertIn("case 2:  return 3;", self.impl)
        self.assertIn("case 3:  return 1;", self.impl)
        self.assertIn("case 4:", self.impl)
        self.assertIn("case 26: return 13;", self.impl)
        self.assertIn("case 8:  return 7;", self.impl)
        self.assertIn("case 9:  return 16;", self.impl)
        self.assertIn("case 10:", self.impl)
        self.assertIn("case 27: return 8;", self.impl)
        self.assertIn("type >= 28 && type <= 46", self.impl)

    def test_vietnamese_diacritic_handling(self):
        self.assertIn("CFStringTransform", self.impl)
        self.assertIn("kCFStringTransformStripCombiningMarks", self.impl)
        self.assertIn('@"đ"', self.impl)
        self.assertIn('@"d"', self.impl)
        self.assertIn('@"Đ"', self.impl)
        self.assertIn('@"D"', self.impl)

    def test_relay_call_non_blocking(self):
        self.assertIn("GVMCMURelaySetNav", self.impl)
        self.assertIn("@try", self.impl)
        self.assertIn("@catch", self.impl)

    def test_detects_turns_from_symbol_image_and_variants(self):
        self.assertIn("GVMDetectIconFromImage", self.impl)
        self.assertIn("GVMExtractUIImage", self.impl)
        self.assertIn("symbolSet", self.impl)
        self.assertIn("symbolImage", self.impl)
        self.assertIn("dashboardSymbolImage", self.impl)
        self.assertIn("instructionVariants", self.impl)
        self.assertIn("dashboardInstructionVariants", self.impl)
        self.assertIn("notificationInstructionVariants", self.impl)
        self.assertIn("turn_left", self.impl)
        self.assertIn("turn_right", self.impl)
        self.assertIn("arrow_left", self.impl)
        self.assertIn("arrow_right", self.impl)
        self.assertIn("⬅", self.impl)
        self.assertIn("➡", self.impl)

    def test_actual_carplay_symbol_is_preferred_before_text(self):
        image_marker = self.impl.index('// 0. Prefer the actual CarPlay maneuver symbol')
        text_marker = self.impl.index('// 1. Gather all potential text sources')
        self.assertLess(image_marker, text_marker)

    def test_header_declares_gms_and_mask24_helpers(self):
        self.assertIn("GVMMapGMSManeuverToMazdaHUD", self.header)
        self.assertIn("GVMClassifyManeuverMask24", self.header)

    def test_rgba_buffer_is_byte_addressed_endian_safe(self):
        self.assertIn("uint8_t rgbaBuffer[24 * 24 * 4]", self.impl)
        self.assertNotIn("uint32_t rgbaBuffer", self.impl)
        self.assertNotIn("rgbaBuffer[i] & 0xFF", self.impl)
        self.assertIn("GVMClassifyManeuverMask24(", self.impl)

    def test_symbol_metadata_and_semantic_enums_precede_pixel_heuristic(self):
        meta_idx = self.impl.index("GVMDetectIconFromImageMetadata(")
        gms_idx = self.impl.index("GVMMapGMSManeuverToMazdaHUD(")
        pix_idx = self.impl.index("GVMDetectIconFromImagePixels(")
        self.assertLess(meta_idx, pix_idx)
        # Inside GVMGetManeuverHUDIcon, semantic enums must run before pixel shape fallback
        fn_idx = self.impl.index("static uint16_t GVMGetManeuverHUDIcon")
        fn_body = self.impl[fn_idx:]
        self.assertLess(
            fn_body.index("GVMDetectIconFromImageMetadata("),
            fn_body.index("GVMMapGMSManeuverToMazdaHUD("),
        )
        self.assertLess(
            fn_body.index("GVMMapGMSManeuverToMazdaHUD("),
            fn_body.index("GVMDetectIconFromImagePixels("),
        )

    def test_strips_object_replacement_char_and_preserves_uppercase_vn(self):
        self.assertIn("0xFFFC", self.impl)
        self.assertIn("0x00C2", self.impl)
        self.assertIn("0x00CA", self.impl)
        self.assertIn("0x00D4", self.impl)
        self.assertIn("0x01AF", self.impl)

    def test_no_false_lookahead_overriding_straight_with_mismatched_estimates(self):
        hook_idx = self.impl.index("static void hook_updateTravelEstimates")
        hook_end = self.impl.index("static void (*orig_setManeuvers)", hook_idx)
        hook_body = self.impl[hook_idx:hook_end]
        self.assertNotIn("curIcon <= 1", hook_body)

    def test_nav_intercept_evidence_logging_runs_off_main_thread(self):
        self.assertIn("GVMNavLogQueue", self.impl)
        self.assertIn("gms=%lu src=%s", self.impl)
        self.assertIn(r'sym=\"%s\" dbg=\"%s\"', self.impl)

    def test_compiled_c_mappers_and_mask24_classifier(self):
        cc = shutil.which("cc") or shutil.which("gcc") or shutil.which("clang")
        self.assertIsNotNone(cc, "C compiler required to verify C maneuver logic")
        assert cc is not None

        def extract_c_func(source, signature_prefix):
            start = source.index(signature_prefix)
            brace = source.index("{", start)
            depth = 0
            i = brace
            while i < len(source):
                ch = source[i]
                if ch == "{":
                    depth += 1
                elif ch == "}":
                    depth -= 1
                    if depth == 0:
                        return source[start:i + 1]
                i += 1
            raise AssertionError(f"Unclosed function {signature_prefix}")

        fn_cp = extract_c_func(self.impl, "uint16_t GVMMapCarPlayManeuverToMazdaHUD(")
        fn_gms = extract_c_func(self.impl, "uint16_t GVMMapGMSManeuverToMazdaHUD(")
        fn_mask = extract_c_func(self.impl, "uint16_t GVMClassifyManeuverMask24(")

        harness = r'''
#include <assert.h>
#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
typedef unsigned long NSUInteger;

''' + fn_cp + "\n\n" + fn_gms + "\n\n" + fn_mask + r'''

static void fill_rect(uint8_t g[24 * 24], int x0, int y0, int x1, int y1) {
    for (int y = y0; y <= y1; y++) {
        if (y < 0 || y >= 24) continue;
        for (int x = x0; x <= x1; x++) {
            if (x < 0 || x >= 24) continue;
            g[y * 24 + x] = 255;
        }
    }
}

static void draw_line(uint8_t g[24 * 24], double x0, double y0, double x1, double y1, double r) {
    for (int i = 0; i <= 64; i++) {
        double t = (double)i / 64.0;
        double cx = x0 + (x1 - x0) * t;
        double cy = y0 + (y1 - y0) * t;
        for (int y = 0; y < 24; y++) {
            for (int x = 0; x < 24; x++) {
                double d2 = (x - cx) * (x - cx) + (y - cy) * (y - cy);
                if (d2 <= r * r) g[y * 24 + x] = 255;
                else if (d2 <= (r + 0.6) * (r + 0.6) && g[y * 24 + x] < 140) g[y * 24 + x] = 140;
            }
        }
    }
}

static void draw_ring(uint8_t g[24 * 24], double cx, double cy, double r_out, double r_in) {
    for (int y = 0; y < 24; y++) {
        for (int x = 0; x < 24; x++) {
            double d = hypot((double)x - cx, (double)y - cy);
            if (d >= r_in && d <= r_out) g[y * 24 + x] = 255;
        }
    }
}

static void check_mask(const char *name, const uint8_t g[24 * 24], uint16_t expected) {
    char dbg[96] = {0};
    uint16_t got = GVMClassifyManeuverMask24(g, dbg, sizeof(dbg));
    if (got != expected) {
        fprintf(stderr, "FAIL %s: got=%u expected=%u dbg=%s\n", name, (unsigned)got, (unsigned)expected, dbg);
        assert(got == expected);
    }
}

int main(void) {
    /* 1. CarPlay CPManeuverType fixes */
    assert(GVMMapCarPlayManeuverToMazdaHUD(0) == 0);
    assert(GVMMapCarPlayManeuverToMazdaHUD(255) == 0);
    assert(GVMMapCarPlayManeuverToMazdaHUD(1) == 2);
    assert(GVMMapCarPlayManeuverToMazdaHUD(2) == 3);
    assert(GVMMapCarPlayManeuverToMazdaHUD(3) == 1);
    assert(GVMMapCarPlayManeuverToMazdaHUD(4) == 13);
    assert(GVMMapCarPlayManeuverToMazdaHUD(6) == 43);
    assert(GVMMapCarPlayManeuverToMazdaHUD(7) == 43);
    assert(GVMMapCarPlayManeuverToMazdaHUD(20) == 2);
    assert(GVMMapCarPlayManeuverToMazdaHUD(21) == 3);
    assert(GVMMapCarPlayManeuverToMazdaHUD(24) == 33);
    assert(GVMMapCarPlayManeuverToMazdaHUD(25) == 34);
    assert(GVMMapCarPlayManeuverToMazdaHUD(27) == 8);
    assert(GVMMapCarPlayManeuverToMazdaHUD(28) == 40);
    assert(GVMMapCarPlayManeuverToMazdaHUD(29) == 43);
    assert(GVMMapCarPlayManeuverToMazdaHUD(30) == 46);
    assert(GVMMapCarPlayManeuverToMazdaHUD(31) == 37);

    /* 2. Google Maps GMSNavigationManeuver (0..65) */
    assert(GVMMapGMSManeuverToMazdaHUD(0) == 0);
    assert(GVMMapGMSManeuverToMazdaHUD(1) == 1);
    assert(GVMMapGMSManeuverToMazdaHUD(2) == 8);
    assert(GVMMapGMSManeuverToMazdaHUD(3) == 33);
    assert(GVMMapGMSManeuverToMazdaHUD(4) == 34);
    assert(GVMMapGMSManeuverToMazdaHUD(5) == 1);
    assert(GVMMapGMSManeuverToMazdaHUD(6) == 2);
    assert(GVMMapGMSManeuverToMazdaHUD(7) == 3);
    assert(GVMMapGMSManeuverToMazdaHUD(8) == 4);
    assert(GVMMapGMSManeuverToMazdaHUD(9) == 5);
    assert(GVMMapGMSManeuverToMazdaHUD(10) == 4);
    assert(GVMMapGMSManeuverToMazdaHUD(11) == 5);
    assert(GVMMapGMSManeuverToMazdaHUD(12) == 11);
    assert(GVMMapGMSManeuverToMazdaHUD(13) == 9);
    assert(GVMMapGMSManeuverToMazdaHUD(14) == 10); /* CW U-turn -> right */
    assert(GVMMapGMSManeuverToMazdaHUD(15) == 13); /* CCW U-turn -> left (never 6!) */
    assert(GVMMapGMSManeuverToMazdaHUD(16) == 16);
    assert(GVMMapGMSManeuverToMazdaHUD(17) == 16);
    assert(GVMMapGMSManeuverToMazdaHUD(18) == 17);
    assert(GVMMapGMSManeuverToMazdaHUD(19) == 15);
    assert(GVMMapGMSManeuverToMazdaHUD(20) == 14);
    assert(GVMMapGMSManeuverToMazdaHUD(32) == 7);
    assert(GVMMapGMSManeuverToMazdaHUD(33) == 30);
    assert(GVMMapGMSManeuverToMazdaHUD(34) == 7);
    assert(GVMMapGMSManeuverToMazdaHUD(44) == 43); /* RHT generic roundabout */
    assert(GVMMapGMSManeuverToMazdaHUD(46) == 43); /* RHT straight */
    assert(GVMMapGMSManeuverToMazdaHUD(48) == 46); /* RHT left */
    assert(GVMMapGMSManeuverToMazdaHUD(50) == 40); /* RHT right */
    assert(GVMMapGMSManeuverToMazdaHUD(60) == 37); /* RHT U-turn */
    assert(GVMMapGMSManeuverToMazdaHUD(45) == 55); /* LHT straight */
    assert(GVMMapGMSManeuverToMazdaHUD(47) == 58); /* LHT left */
    assert(GVMMapGMSManeuverToMazdaHUD(49) == 52); /* LHT right */
    assert(GVMMapGMSManeuverToMazdaHUD(59) == 49); /* LHT U-turn */
    assert(GVMMapGMSManeuverToMazdaHUD(65) == 1);
    assert(GVMMapGMSManeuverToMazdaHUD(255) == 0);

    /* Invariant: neither mapper may emit invalid Mazda ECU icon IDs (6, 31, 32, >60) */
    for (NSUInteger i = 0; i <= 255; i++) {
        uint16_t cIcon = GVMMapCarPlayManeuverToMazdaHUD(i);
        uint16_t gIcon = GVMMapGMSManeuverToMazdaHUD(i);
        assert(cIcon <= 60 && cIcon != 6 && cIcon != 31 && cIcon != 32);
        assert(gIcon <= 60 && gIcon != 6 && gIcon != 31 && gIcon != 32);
    }

    /* 3. 24x24 mask classifier synthetic vectors */
    uint8_t g[24 * 24];

    memset(g, 0, sizeof(g)); check_mask("empty", g, 0);

    memset(g, 0, sizeof(g)); fill_rect(g, 11, 7, 13, 21); draw_line(g, 12, 3, 8, 8, 1.25); draw_line(g, 12, 3, 16, 8, 1.25);
    check_mask("straight", g, 1);

    memset(g, 0, sizeof(g)); fill_rect(g, 15, 8, 17, 21); fill_rect(g, 6, 8, 17, 10); draw_line(g, 4, 9, 9, 5, 1.25); draw_line(g, 4, 9, 9, 13, 1.25);
    check_mask("left_90", g, 2);

    memset(g, 0, sizeof(g)); fill_rect(g, 6, 8, 8, 21); fill_rect(g, 6, 8, 17, 10); draw_line(g, 19, 9, 14, 5, 1.25); draw_line(g, 19, 9, 14, 13, 1.25);
    check_mask("right_90", g, 3);

    memset(g, 0, sizeof(g)); fill_rect(g, 14, 8, 17, 21); fill_rect(g, 6, 8, 17, 11); draw_line(g, 4, 9.5, 9, 5, 1.25); draw_line(g, 4, 9.5, 9, 14, 1.25);
    check_mask("left_90_thick", g, 2);

    memset(g, 0, sizeof(g)); fill_rect(g, 6, 8, 9, 21); fill_rect(g, 6, 8, 17, 11); draw_line(g, 19, 9.5, 14, 5, 1.25); draw_line(g, 19, 9.5, 14, 14, 1.25);
    check_mask("right_90_thick", g, 3);

    memset(g, 0, sizeof(g)); fill_rect(g, 13, 12, 15, 21); draw_line(g, 14, 12, 8, 5, 1.25); draw_line(g, 7, 4, 12, 4, 1.25); draw_line(g, 7, 4, 7, 9, 1.25);
    check_mask("slight_left", g, 4);

    memset(g, 0, sizeof(g)); fill_rect(g, 8, 12, 10, 21); draw_line(g, 9, 12, 15, 5, 1.25); draw_line(g, 16, 4, 11, 4, 1.25); draw_line(g, 16, 4, 16, 9, 1.25);
    check_mask("slight_right", g, 5);

    memset(g, 0, sizeof(g)); fill_rect(g, 15, 6, 17, 21); draw_line(g, 16, 6, 6, 16, 1.25); draw_line(g, 5, 17, 10, 17, 1.25); draw_line(g, 5, 17, 5, 12, 1.25);
    check_mask("sharp_left", g, 11);

    memset(g, 0, sizeof(g)); fill_rect(g, 6, 6, 8, 21); draw_line(g, 7, 6, 17, 16, 1.25); draw_line(g, 18, 17, 13, 17, 1.25); draw_line(g, 18, 17, 18, 12, 1.25);
    check_mask("sharp_right", g, 9);

    memset(g, 0, sizeof(g)); fill_rect(g, 16, 6, 18, 21); fill_rect(g, 6, 4, 17, 6); fill_rect(g, 6, 6, 8, 15); draw_line(g, 7, 17, 4, 13, 1.25); draw_line(g, 7, 17, 10, 13, 1.25);
    check_mask("uturn_left", g, 13);

    memset(g, 0, sizeof(g)); fill_rect(g, 5, 6, 7, 21); fill_rect(g, 6, 4, 17, 6); fill_rect(g, 15, 6, 17, 15); draw_line(g, 16, 17, 13, 13, 1.25); draw_line(g, 16, 17, 19, 13, 1.25);
    check_mask("uturn_right", g, 10);

    memset(g, 0, sizeof(g)); fill_rect(g, 16, 8, 18, 21); draw_ring(g, 12, 8, 5.5, 3.0); fill_rect(g, 6, 8, 8, 15);
    for (int y = 9; y <= 15; y++) for (int x = 9; x <= 14; x++) g[y * 24 + x] = 0;
    draw_line(g, 7, 17, 4, 13, 1.25); draw_line(g, 7, 17, 10, 13, 1.25);
    check_mask("uturn_left_round", g, 13);

    memset(g, 0, sizeof(g)); draw_ring(g, 12, 13, 5.5, 3.0); fill_rect(g, 11, 18, 13, 22); fill_rect(g, 11, 4, 13, 8); draw_line(g, 12, 2, 9, 5, 1.25); draw_line(g, 12, 2, 15, 5, 1.25);
    check_mask("rb_straight", g, 43);

    memset(g, 0, sizeof(g)); draw_ring(g, 13, 13, 5.5, 3.0); fill_rect(g, 12, 18, 14, 22); fill_rect(g, 4, 10, 8, 12); draw_line(g, 2, 11, 5, 8, 1.25); draw_line(g, 2, 11, 5, 14, 1.25);
    check_mask("rb_left", g, 46);

    memset(g, 0, sizeof(g)); draw_ring(g, 11, 13, 5.5, 3.0); fill_rect(g, 10, 18, 12, 22); fill_rect(g, 16, 10, 20, 12); draw_line(g, 22, 11, 19, 8, 1.25); draw_line(g, 22, 11, 19, 14, 1.25);
    check_mask("rb_right", g, 40);

    /* V2.1.5 regression vectors: destination pins (8/33/34) and ferry silhouettes (1) must never misclassify as roundabout */
    /* Center teardrop destination pin with small upper circular hole (holeCnt ~ 8) */
    memset(g, 0, sizeof(g));
    for (int y = 3; y <= 12; y++) {
        for (int x = 6; x <= 16; x++) {
            double d = hypot((double)x - 11.0, (double)y - 7.5);
            if (d <= 4.8 && d >= 1.7) g[y * 24 + x] = 255;
        }
    }
    for (int y = 13; y <= 19; y++) {
        int half = (19 - y) / 2;
        fill_rect(g, 11 - half, y, 11 + half, y);
    }
    check_mask("dest_center", g, 8);

    /* Two-component DESTINATION_LEFT (pin left + arrow right) */
    memset(g, 0, sizeof(g));
    for (int y = 5; y <= 13; y++) {
        for (int x = 2; x <= 10; x++) {
            double d = hypot((double)x - 6.0, (double)y - 9.0);
            if (d <= 3.8 && d >= 1.5) g[y * 24 + x] = 255;
        }
    }
    fill_rect(g, 4, 13, 8, 15); fill_rect(g, 5, 16, 7, 18);
    fill_rect(g, 15, 6, 19, 20); draw_line(g, 17, 4, 13, 8, 1.2); draw_line(g, 17, 4, 21, 8, 1.2);
    check_mask("dest_left", g, 33);

    /* Two-component DESTINATION_RIGHT (pin right + arrow left) */
    memset(g, 0, sizeof(g));
    for (int y = 5; y <= 13; y++) {
        for (int x = 13; x <= 21; x++) {
            double d = hypot((double)x - 17.0, (double)y - 9.0);
            if (d <= 3.8 && d >= 1.5) g[y * 24 + x] = 255;
        }
    }
    fill_rect(g, 15, 13, 19, 15); fill_rect(g, 16, 16, 18, 18);
    fill_rect(g, 4, 6, 8, 20); draw_line(g, 6, 4, 2, 8, 1.2); draw_line(g, 6, 4, 10, 8, 1.2);
    check_mask("dest_right", g, 34);

    /* Dense single-hole cabin (FERRY_BOAT geometry: ringCnt > 215) -> HUD_STRAIGHT (1) */
    memset(g, 0, sizeof(g));
    fill_rect(g, 2, 3, 21, 20);
    for (int y = 6; y <= 10; y++) for (int x = 8; x <= 15; x++) g[y * 24 + x] = 0;
    check_mask("ferry_dense", g, 1);

    /* Multi-window cabin (FERRY_TRAIN geometry: holeCompCnt >= 2) -> HUD_STRAIGHT (1) */
    memset(g, 0, sizeof(g));
    fill_rect(g, 4, 3, 19, 18);
    for (int y = 5; y <= 8; y++) for (int x = 6; x <= 17; x++) g[y * 24 + x] = 0;
    for (int y = 11; y <= 13; y++) for (int x = 6; x <= 9; x++) g[y * 24 + x] = 0;
    for (int y = 11; y <= 13; y++) for (int x = 14; x <= 17; x++) g[y * 24 + x] = 0;
    check_mask("ferry_multi_hole", g, 1);

    return 0;
}
'''
        with tempfile.TemporaryDirectory() as tmp:
            c_path = Path(tmp) / "carplay_nav_unit.c"
            bin_path = Path(tmp) / "carplay_nav_unit"
            c_path.write_text(harness)
            comp = subprocess.run(
                [cc, "-std=c11", "-Wall", "-Wextra", "-Werror", str(c_path), "-lm", "-o", str(bin_path)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(comp.returncode, 0, f"C compile failed:\n{comp.stderr}")
            run = subprocess.run([str(bin_path)], capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, f"C unit tests failed:\n{run.stderr}")


if __name__ == "__main__":
    unittest.main()
