#import "carplay-nav-hook.h"
#import "cmu-hud-relay.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#include <substrate.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

// ── Invisible/Attachment Placeholder Stripper ───────────────────────────────
// Google Maps CarPlay embeds NSTextAttachment highway shields inside
// attributedInstructionVariants; NSAttributedString.string represents them as
// U+FFFC (Object Replacement Character), which the Mazda HUD turns into '?'.
static NSString *GVMStripAttachmentPlaceholders(NSString *str) {
    if (!str || str.length == 0) return @"";
    static NSCharacterSet *sStripSet = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        unichar chars[3] = {0xFFFC, 0xFEFF, 0x200B};
        sStripSet = [NSCharacterSet characterSetWithCharactersInString:
                     [NSString stringWithCharacters:chars length:3]];
    });
    if ([str rangeOfCharacterFromSet:sStripSet].location == NSNotFound) {
        return str;
    }
    NSArray *parts = [str componentsSeparatedByCharactersInSet:sStripSet];
    return [parts componentsJoinedByString:@" "];
}

// ── Vietnamese Diacritics Stripper for Mazda CMU HUD ────────────────────────

NSString *GVMStripVietnameseDiacritics(NSString *str) {
    str = GVMStripAttachmentPlaceholders(str);
    if (!str || [str length] == 0) return @"";
    NSMutableString *ms = [str mutableCopy];
    // Replace đ / Đ explicitly first (case-sensitive so Đ stays D)
    [ms replaceOccurrencesOfString:@"đ" withString:@"d" options:NSLiteralSearch range:NSMakeRange(0, [ms length])];
    [ms replaceOccurrencesOfString:@"Đ" withString:@"D" options:NSLiteralSearch range:NSMakeRange(0, [ms length])];
    // Transliterate to Latin (turns composed characters like 'ễ' into base + combining)
    CFStringTransform((__bridge CFMutableStringRef)ms, NULL, kCFStringTransformToLatin, NO);
    // Strip all combining accent marks
    CFStringTransform((__bridge CFMutableStringRef)ms, NULL, kCFStringTransformStripCombiningMarks, NO);
    
    // Convert to 7-bit ASCII to guarantee 100% clean HUD display
    NSData *asciiData = [ms dataUsingEncoding:NSASCIIStringEncoding allowLossyConversion:YES];
    NSString *clean = [[NSString alloc] initWithData:asciiData encoding:NSASCIIStringEncoding];
    if (!clean) clean = ms;
    
    // Normalize newlines, carriage returns, and tabs to spaces
    NSMutableString *res = [clean mutableCopy];
    [res replaceOccurrencesOfString:@"\n" withString:@" " options:NSLiteralSearch range:NSMakeRange(0, [res length])];
    [res replaceOccurrencesOfString:@"\r" withString:@" " options:NSLiteralSearch range:NSMakeRange(0, [res length])];
    [res replaceOccurrencesOfString:@"\t" withString:@" " options:NSLiteralSearch range:NSMakeRange(0, [res length])];
    
    // Collapse consecutive whitespaces
    NSArray *parts = [res componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray *nonEmpty = [NSMutableArray array];
    for (NSString *p in parts) {
        if ([p length] > 0) [nonEmpty addObject:p];
    }
    return [[nonEmpty componentsJoinedByString:@" "] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

// ── Vietnamese Normalizer for Mazda CMU HUD ─────────────────────────────────
// Keep the renderable 2-byte Latin characters (á, à, â, ă, ê, ô, ơ, ư, đ,
// ...). Only U+1EA0..U+1EF9, whose UTF-8 form is 3 bytes and is missing from
// the Mazda HUD font, is reduced to its structural base character (preserving
// uppercase to match Mazda CMU hud_send.cpp vn_normalize_3byte_cp).
static unichar GVMHUDRenderableBase(unichar cp) {
    switch (cp) {
        // Uppercase
        case 0x1EA0: case 0x1EA2: return 'A';
        case 0x1EA4: case 0x1EA6: case 0x1EA8: case 0x1EAA: case 0x1EAC: return 0x00C2; // Â
        case 0x1EAE: case 0x1EB0: case 0x1EB2: case 0x1EB4: case 0x1EB6: return 0x0102; // Ă
        case 0x1EB8: case 0x1EBA: case 0x1EBC: return 'E';
        case 0x1EBE: case 0x1EC0: case 0x1EC2: case 0x1EC4: case 0x1EC6: return 0x00CA; // Ê
        case 0x1EC8: case 0x1ECA: return 'I';
        case 0x1ECC: case 0x1ECE: return 'O';
        case 0x1ED0: case 0x1ED2: case 0x1ED4: case 0x1ED6: case 0x1ED8: return 0x00D4; // Ô
        case 0x1EDA: case 0x1EDC: case 0x1EDE: case 0x1EE0: case 0x1EE2: return 0x01A0; // Ơ
        case 0x1EE4: case 0x1EE6: return 'U';
        case 0x1EE8: case 0x1EEA: case 0x1EEC: case 0x1EEE: case 0x1EF0: return 0x01AF; // Ư
        case 0x1EF2: case 0x1EF4: case 0x1EF6: case 0x1EF8: return 'Y';
        // Lowercase
        case 0x1EA1: case 0x1EA3: return 'a';
        case 0x1EA5: case 0x1EA7: case 0x1EA9: case 0x1EAB: case 0x1EAD: return 0x00E2; // â
        case 0x1EAF: case 0x1EB1: case 0x1EB3: case 0x1EB5: case 0x1EB7: return 0x0103; // ă
        case 0x1EB9: case 0x1EBB: case 0x1EBD: return 'e';
        case 0x1EBF: case 0x1EC1: case 0x1EC3: case 0x1EC5: case 0x1EC7: return 0x00EA; // ê
        case 0x1EC9: case 0x1ECB: return 'i';
        case 0x1ECD: case 0x1ECF: return 'o';
        case 0x1ED1: case 0x1ED3: case 0x1ED5: case 0x1ED7: case 0x1ED9: return 0x00F4; // ô
        case 0x1EDB: case 0x1EDD: case 0x1EDF: case 0x1EE1: case 0x1EE3: return 0x01A1; // ơ
        case 0x1EE5: case 0x1EE7: return 'u';
        case 0x1EE9: case 0x1EEB: case 0x1EED: case 0x1EEF: case 0x1EF1: return 0x01B0; // ư
        case 0x1EF3: case 0x1EF5: case 0x1EF7: case 0x1EF9: return 'y';
        default: return 0;
    }
}

static NSString *GVMNormalizeVietnameseForHUDLossless(NSString *src) {
    src = GVMStripAttachmentPlaceholders(src);
    if (!src || src.length == 0) return @"";
    NSMutableString *out = [NSMutableString stringWithCapacity:src.length];
    [src enumerateSubstringsInRange:NSMakeRange(0, src.length)
                             options:NSStringEnumerationByComposedCharacterSequences
                          usingBlock:^(NSString *substring, NSRange substringRange, NSRange enclosingRange, BOOL *stop) {
        (void)substringRange; (void)enclosingRange; (void)stop;
        if (substring.length == 1) {
            unichar ch = [substring characterAtIndex:0];
            if (ch == 0xFFFC || ch == 0xFEFF || ch == 0x200B) return;
            unichar base = GVMHUDRenderableBase(ch);
            if (base != 0) {
                [out appendFormat:@"%C", base];
                return;
            }
        }
        [out appendString:substring];
    }];
    [out replaceOccurrencesOfString:@"\n" withString:@" " options:0 range:NSMakeRange(0, out.length)];
    [out replaceOccurrencesOfString:@"\r" withString:@" " options:0 range:NSMakeRange(0, out.length)];
    [out replaceOccurrencesOfString:@"\t" withString:@" " options:0 range:NSMakeRange(0, out.length)];
    NSArray *parts = [out componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray *nonEmpty = [NSMutableArray arrayWithCapacity:parts.count];
    for (NSString *p in parts) {
        if (p.length > 0) [nonEmpty addObject:p];
    }
    return [nonEmpty componentsJoinedByString:@" "];
}

NSString *GVMNormalizeVietnameseForHUD(NSString *src) {
    return GVMNormalizeVietnameseForHUDLossless(src);
}


// ── Clean Road Name Extractor for Mazda CX-5 HUD ─────────────────────────────

NSString *GVMExtractRoadName(NSString *instruction) {
    // Use a folded copy only for matching instruction prefixes. Slice the
    // canonicalized original string so Vietnamese street names retain every renderable mark.
    NSString *stripped = GVMStripAttachmentPlaceholders(instruction ?: @"");
    stripped = [stripped precomposedStringWithCanonicalMapping];
    stripped = [stripped stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    stripped = [stripped stringByReplacingOccurrencesOfString:@"\r" withString:@" "];
    stripped = [stripped stringByReplacingOccurrencesOfString:@"\t" withString:@" "];
    NSArray *origParts = [stripped componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray *origNonEmpty = [NSMutableArray arrayWithCapacity:origParts.count];
    for (NSString *part in origParts) {
        if (part.length > 0) [origNonEmpty addObject:part];
    }
    NSString *original = [origNonEmpty componentsJoinedByString:@" "];
    NSString *folded = GVMStripVietnameseDiacritics(original);
    if (!folded || [folded length] == 0) return @"";
    
    NSString *lower = [folded lowercaseString];
    NSString *clean = original;
    NSArray *prefixes = @[
        @"re sang phai vao ", @"re sang trai vao ",
        @"re phai vao ", @"re trai vao ",
        @"queo sang phai vao ", @"queo sang trai vao ",
        @"queo phai vao ", @"queo trai vao ",
        @"chech sang phai vao ", @"chech sang trai vao ",
        @"chech phai vao ", @"chech trai vao ",
        @"ngoat sang phai vao ", @"ngoat sang trai vao ",
        @"ngoat phai vao ", @"ngoat trai vao ",
        @"nhap vao ", @"nhap lan vao ", @"di vao ",
        @"di tiep tren ", @"tiep tuc tren ", @"di theo ",
        @"di ve phia ", @"ve phia ", @"huong ve phia ", @"di ve huong ", @"ve huong ",
        @"re sang phai ", @"re sang trai ",
        @"re phai ", @"re trai ",
        @"queo phai ", @"queo trai ",
        @"chech sang phai ", @"chech sang trai ",
        @"chech phai ", @"chech trai ",
        @"turn right on ", @"turn left on ", @"turn right onto ", @"turn left onto ",
        @"keep right onto ", @"keep left onto "
    ];
    for (NSString *p in prefixes) {
        if ([lower hasPrefix:p] && [original length] >= [p length]) {
            clean = [original substringFromIndex:[p length]];
            break;
        }
    }
    clean = GVMNormalizeVietnameseForHUD(clean);
    // Mazda CX-5 HUD text field safe limit: 28 UTF-16 characters.
    // Fit at word boundaries in the final HUD renderer, not at UTF-16 offset 28.
    return [clean stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}

// ── Apple CarPlay CPManeuverType to Mazda CMU HUD Icon Mapping ───────────────

uint16_t GVMMapInstructionTextToMazdaHUD(NSString *instruction) {
    if (!instruction || instruction.length == 0) return 0;
    
    // 0. Direct Unicode arrow checks
    if ([instruction containsString:@"⬅"] || [instruction containsString:@"←"] ||
        [instruction containsString:@"↖"] || [instruction containsString:@"↙"] ||
        [instruction containsString:@"↰"] || [instruction containsString:@"↲"] ||
        [instruction containsString:@"↩"] || [instruction containsString:@"⇐"]) {
        return 2; // HUD_LEFT
    }
    if ([instruction containsString:@"➡"] || [instruction containsString:@"→"] ||
        [instruction containsString:@"↗"] || [instruction containsString:@"↘"] ||
        [instruction containsString:@"↱"] || [instruction containsString:@"↳"] ||
        [instruction containsString:@"↪"] || [instruction containsString:@"⇒"]) {
        return 3; // HUD_RIGHT
    }
    if ([instruction containsString:@"⬆"] || [instruction containsString:@"↑"] ||
        [instruction containsString:@"⇑"]) {
        return 1; // HUD_STRAIGHT
    }

    NSString *clean = GVMStripVietnameseDiacritics(instruction).lowercaseString;
    if ([clean containsString:@"vong xuyen"] || [clean containsString:@"bung binh"] || [clean containsString:@"roundabout"]) {
        if ([clean containsString:@"loi ra thu 1"] || [clean containsString:@"1st exit"]) return 40;
        if ([clean containsString:@"loi ra thu 2"] || [clean containsString:@"2nd exit"]) return 43;
        if ([clean containsString:@"loi ra thu 3"] || [clean containsString:@"3rd exit"]) return 46;
        if ([clean containsString:@"loi ra thu 4"] || [clean containsString:@"4th exit"]) return 37;
        if ([clean containsString:@"quay dau"] || [clean containsString:@"u-turn"] || [clean containsString:@"uturn"]) return 37;
        if ([clean containsString:@"gat phai"] || [clean containsString:@"gat sang phai"] || [clean containsString:@"sharp right"] || [clean containsString:@"sharp_right"]) return 39;
        if ([clean containsString:@"gat trai"] || [clean containsString:@"gat sang trai"] || [clean containsString:@"sharp left"] || [clean containsString:@"sharp_left"]) return 48;
        if ([clean containsString:@"chech phai"] || [clean containsString:@"chech sang phai"] || [clean containsString:@"slight right"] || [clean containsString:@"slight_right"]) return 42;
        if ([clean containsString:@"chech trai"] || [clean containsString:@"chech sang trai"] || [clean containsString:@"slight left"] || [clean containsString:@"slight_left"]) return 45;
        if ([clean containsString:@"re phai"] || [clean containsString:@"sang phai"] || [clean containsString:@"right"]) return 40;
        if ([clean containsString:@"re trai"] || [clean containsString:@"sang trai"] || [clean containsString:@"left"]) return 46;
        return 43; // HUD_ROUNDABOUT_RHT_STRAIGHT (12 o'clock; 37 is 6 o'clock U-turn)
    }
    if ([clean containsString:@"quay dau"] || [clean containsString:@"u-turn"] || [clean containsString:@"uturn"] || [clean containsString:@"arrow.uturn"]) {
        return 13; // HUD_U_TURN_LEFT
    }
    if ([clean containsString:@"gat sang trai"] || [clean containsString:@"gat trai"] || [clean containsString:@"sharp left"] || [clean containsString:@"sharp_left"]) {
        return 11; // HUD_SHARP_LEFT
    }
    if ([clean containsString:@"gat sang phai"] || [clean containsString:@"gat phai"] || [clean containsString:@"sharp right"] || [clean containsString:@"sharp_right"]) {
        return 9; // HUD_SHARP_RIGHT
    }
    if ([clean containsString:@"chech sang trai"] || [clean containsString:@"chech trai"] || [clean containsString:@"slight left"] || [clean containsString:@"slight_left"]) {
        return 4; // HUD_SLIGHT_LEFT
    }
    if ([clean containsString:@"chech sang phai"] || [clean containsString:@"chech phai"] || [clean containsString:@"slight right"] || [clean containsString:@"slight_right"]) {
        return 5; // HUD_SLIGHT_RIGHT
    }
    if ([clean containsString:@"re sang trai"] || [clean containsString:@"re trai"] ||
        [clean containsString:@"queo sang trai"] || [clean containsString:@"queo trai"] ||
        [clean containsString:@"ngoat sang trai"] || [clean containsString:@"ngoat trai"] ||
        [clean containsString:@"sang trai"] || [clean containsString:@"qua trai"] ||
        [clean containsString:@"ben trai"] || [clean containsString:@"phia trai"] ||
        [clean containsString:@"giu ben trai"] || [clean containsString:@"turn left"] ||
        [clean containsString:@"turn_left"] || [clean containsString:@"turn-left"] ||
        [clean containsString:@"left_turn"] || [clean containsString:@"left-turn"] ||
        [clean containsString:@"arrow_left"] || [clean containsString:@"arrow-left"] ||
        [clean containsString:@"arrow.turn.up.left"] || [clean containsString:@"arrow.left"] ||
        [clean containsString:@"keep left"] || [clean containsString:@"keep_left"]) {
        return 2; // HUD_LEFT
    }
    if ([clean containsString:@"re sang phai"] || [clean containsString:@"re phai"] ||
        [clean containsString:@"queo sang phai"] || [clean containsString:@"queo phai"] ||
        [clean containsString:@"ngoat sang phai"] || [clean containsString:@"ngoat phai"] ||
        [clean containsString:@"sang phai"] || [clean containsString:@"qua phai"] ||
        [clean containsString:@"ben phai"] || [clean containsString:@"phia phai"] ||
        [clean containsString:@"giu ben phai"] || [clean containsString:@"turn right"] ||
        [clean containsString:@"turn_right"] || [clean containsString:@"turn-right"] ||
        [clean containsString:@"right_turn"] || [clean containsString:@"right-turn"] ||
        [clean containsString:@"arrow_right"] || [clean containsString:@"arrow-right"] ||
        [clean containsString:@"arrow.turn.up.right"] || [clean containsString:@"arrow.right"] ||
        [clean containsString:@"keep right"] || [clean containsString:@"keep_right"]) {
        return 3; // HUD_RIGHT
    }
    if ([clean containsString:@"loi ra"] || [clean containsString:@"exit"] || [clean containsString:@"off-ramp"]) {
        return 7; // HUD_OFF_RAMP_RIGHT
    }
    if ([clean containsString:@"nhap lan"] || [clean containsString:@"nhap vao"] || [clean containsString:@"merge"]) {
        return 16; // HUD_MERGE_LEFT
    }
    if ([clean containsString:@"den noi"] || [clean containsString:@"diem den"] || [clean containsString:@"arrive"] || [clean containsString:@"destination"]) {
        return 8; // HUD_DESTINATION
    }
    if ([clean containsString:@"di thang"] || [clean containsString:@"tiep tuc"] || [clean containsString:@"straight"] || [clean containsString:@"follow"] || [clean containsString:@"arrow.up"]) {
        return 1; // HUD_STRAIGHT
    }
    return 0;
}

uint16_t GVMMapCarPlayManeuverToMazdaHUD(NSUInteger type) {
    switch (type) {
        case 0:  return 0;  // No turn / clear
        case 1:  return 2;  // LeftTurn -> HUD_LEFT (2)
        case 2:  return 3;  // RightTurn -> HUD_RIGHT (3)
        case 3:  return 1;  // StraightAhead -> HUD_STRAIGHT (1)
        case 4:             // UTurn
        case 18:            // StartRouteWithUTurn
        case 19:            // UTurnAtRoundabout
        case 26: return 13; // UTurnWhenPossible -> HUD_U_TURN_LEFT (13)
        case 5:  return 1;  // FollowRoad -> HUD_STRAIGHT (1)
        case 6:             // EnterRoundabout generic
        case 7:  return 43; // ExitRoundabout generic -> RHT 12 o'clock (43; 37 is 6 o'clock U-turn)
        case 8:  return 7;  // OffRamp (Right exit in RHT) -> HUD_OFF_RAMP_RIGHT (7)
        case 9:  return 16; // OnRamp (Merge left in RHT) -> HUD_MERGE_LEFT (16)
        case 10:            // ArriveEndOfNavigation
        case 12:            // ArriveAtDestination
        case 27: return 8;  // ArriveEndOfDirections -> HUD_DESTINATION (8)
        case 24: return 33; // ArriveAtDestinationLeft -> HUD_DESTINATION_LEFT (33)
        case 25: return 34; // ArriveAtDestinationRight -> HUD_DESTINATION_RIGHT (34)
        case 11: return 1;  // StartRoute -> HUD_STRAIGHT (1)
        case 13: return 15; // KeepLeft -> HUD_FORK_LEFT (15)
        case 14: return 14; // KeepRight -> HUD_FORK_RIGHT (14)
        case 15: case 16: case 17: return 1; // Ferry -> HUD_STRAIGHT (1)
        case 20: return 2;  // LeftTurnAtEnd (T-junction left) -> HUD_LEFT (2; 31 is invalid)
        case 21: return 3;  // RightTurnAtEnd (T-junction right) -> HUD_RIGHT (3; 32 is invalid)
        case 22: return 30; // HighwayOffRampLeft -> HUD_OFF_RAMP_LEFT (30)
        case 23: return 7;  // HighwayOffRampRight -> HUD_OFF_RAMP_RIGHT (7)
        case 47: return 11; // SharpLeftTurn -> HUD_SHARP_LEFT (11)
        case 48: return 9;  // SharpRightTurn -> HUD_SHARP_RIGHT (9)
        case 49: return 4;  // SlightLeftTurn -> HUD_SLIGHT_LEFT (4)
        case 50: return 5;  // SlightRightTurn -> HUD_SLIGHT_RIGHT (5)
        case 51: return 1;  // ChangeHighway -> HUD_STRAIGHT (1)
        case 52: return 15; // ChangeHighwayLeft -> HUD_FORK_LEFT (15)
        case 53: return 14; // ChangeHighwayRight -> HUD_FORK_RIGHT (14)
        case 255: return 0; // Unknown/sentinel value (never force straight)
        default:
            // Roundabout exits 1 through 19 (types 28..46).
            // Mazda CX-5 HUD RHT bank 37..48 verified live: 40=right, 43=straight, 46=left, 37=U-turn.
            if (type >= 28 && type <= 46) {
                static const uint16_t kRhtExits[4] = {40, 43, 46, 37};
                return kRhtExits[(type - 28) % 4];
            }
            return 0;
    }
}

// ── Google Maps GMSNavigationManeuver (0..65) to Mazda HUD Icon Mapping ─────
// Verified against official Google Maps iOS Navigation SDK enum and Mazda
// hud_send.cpp MazdaIcon / roundabout_icon tables (RHT 37..48, LHT 49..60).
uint16_t GVMMapGMSManeuverToMazdaHUD(NSUInteger gmsManeuver) {
    switch (gmsManeuver) {
        case 0:  return 0;  // Unknown
        case 1:  return 1;  // Depart -> HUD_STRAIGHT
        case 2:  return 8;  // Destination -> HUD_DESTINATION
        case 3:  return 33; // DestinationLeft -> HUD_DESTINATION_LEFT
        case 4:  return 34; // DestinationRight -> HUD_DESTINATION_RIGHT
        case 5:  return 1;  // Straight -> HUD_STRAIGHT
        case 6:  return 2;  // TurnLeft -> HUD_LEFT
        case 7:  return 3;  // TurnRight -> HUD_RIGHT
        case 8:  return 4;  // TurnKeepLeft -> HUD_SLIGHT_LEFT
        case 9:  return 5;  // TurnKeepRight -> HUD_SLIGHT_RIGHT
        case 10: return 4;  // TurnSlightLeft -> HUD_SLIGHT_LEFT
        case 11: return 5;  // TurnSlightRight -> HUD_SLIGHT_RIGHT
        case 12: return 11; // TurnSharpLeft -> HUD_SHARP_LEFT
        case 13: return 9;  // TurnSharpRight -> HUD_SHARP_RIGHT
        case 14: return 10; // TurnUTurnClockwise -> HUD_U_TURN_RIGHT
        case 15: return 13; // TurnUTurnCounterClockwise -> HUD_U_TURN_LEFT
        case 16: return 16; // MergeUnspecified -> HUD_MERGE_LEFT
        case 17: return 16; // MergeLeft -> HUD_MERGE_LEFT
        case 18: return 17; // MergeRight -> HUD_MERGE_RIGHT
        case 19: return 15; // ForkLeft -> HUD_FORK_LEFT
        case 20: return 14; // ForkRight -> HUD_FORK_RIGHT
        case 21: return 16; // OnRampUnspecified -> HUD_MERGE_LEFT
        case 22: return 2;  // OnRampLeft -> HUD_LEFT
        case 23: return 3;  // OnRampRight -> HUD_RIGHT
        case 24: return 4;  // OnRampKeepLeft -> HUD_SLIGHT_LEFT
        case 25: return 5;  // OnRampKeepRight -> HUD_SLIGHT_RIGHT
        case 26: return 4;  // OnRampSlightLeft -> HUD_SLIGHT_LEFT
        case 27: return 5;  // OnRampSlightRight -> HUD_SLIGHT_RIGHT
        case 28: return 11; // OnRampSharpLeft -> HUD_SHARP_LEFT
        case 29: return 9;  // OnRampSharpRight -> HUD_SHARP_RIGHT
        case 30: return 10; // OnRampUTurnClockwise -> HUD_U_TURN_RIGHT
        case 31: return 13; // OnRampUTurnCounterClockwise -> HUD_U_TURN_LEFT
        case 32: return 7;  // OffRampUnspecified -> HUD_OFF_RAMP_RIGHT
        case 33: return 30; // OffRampLeft -> HUD_OFF_RAMP_LEFT
        case 34: return 7;  // OffRampRight -> HUD_OFF_RAMP_RIGHT
        case 35: return 30; // OffRampKeepLeft -> HUD_OFF_RAMP_LEFT
        case 36: return 7;  // OffRampKeepRight -> HUD_OFF_RAMP_RIGHT
        case 37: return 30; // OffRampSlightLeft -> HUD_OFF_RAMP_LEFT
        case 38: return 7;  // OffRampSlightRight -> HUD_OFF_RAMP_RIGHT
        case 39: return 11; // OffRampSharpLeft -> HUD_SHARP_LEFT
        case 40: return 9;  // OffRampSharpRight -> HUD_SHARP_RIGHT
        case 41: return 10; // OffRampUTurnClockwise -> HUD_U_TURN_RIGHT
        case 42: return 13; // OffRampUTurnCounterClockwise -> HUD_U_TURN_LEFT
        case 43: return 55; // RoundaboutClockwise (LHT generic -> 12 o'clock)
        case 44: return 43; // RoundaboutCounterClockwise (RHT generic -> 12 o'clock)
        case 45: return 55; // RoundaboutStraightClockwise (LHT straight)
        case 46: return 43; // RoundaboutStraightCounterClockwise (RHT straight)
        case 47: return 58; // RoundaboutLeftClockwise (LHT left)
        case 48: return 46; // RoundaboutLeftCounterClockwise (RHT left)
        case 49: return 52; // RoundaboutRightClockwise (LHT right)
        case 50: return 40; // RoundaboutRightCounterClockwise (RHT right)
        case 51: return 57; // RoundaboutSlightLeftClockwise (LHT slight left)
        case 52: return 45; // RoundaboutSlightLeftCounterClockwise (RHT slight left)
        case 53: return 54; // RoundaboutSlightRightClockwise (LHT slight right)
        case 54: return 42; // RoundaboutSlightRightCounterClockwise (RHT slight right)
        case 55: return 60; // RoundaboutSharpLeftClockwise (LHT sharp left)
        case 56: return 48; // RoundaboutSharpLeftCounterClockwise (RHT sharp left)
        case 57: return 51; // RoundaboutSharpRightClockwise (LHT sharp right)
        case 58: return 39; // RoundaboutSharpRightCounterClockwise (RHT sharp right)
        case 59: return 49; // RoundaboutUTurnClockwise (LHT U-turn)
        case 60: return 37; // RoundaboutUTurnCounterClockwise (RHT U-turn)
        case 61: return 55; // RoundaboutExitClockwise (LHT exit)
        case 62: return 43; // RoundaboutExitCounterClockwise (RHT exit)
        case 63: return 1;  // FerryBoat -> HUD_STRAIGHT
        case 64: return 1;  // FerryTrain -> HUD_STRAIGHT
        case 65: return 1;  // NameChange -> HUD_STRAIGHT
        default: return 0;
    }
}

// ── Pure-C 24x24 Geodesic + Roundabout-Ring Maneuver Mask Classifier ────────
// Classifies a 24x24 foreground intensity mask (0..255, row 0 = visual top)
// into Mazda HUD icon IDs: straight(1), left(2), right(3), slight left(4),
// slight right(5), destination(8/33/34), sharp right(9), U-turn right(10),
// sharp left(11), U-turn left(13), roundabout right(40)/straight(43)/left(46).
uint16_t GVMClassifyManeuverMask24(const uint8_t mask[24 * 24], char *debugOut, size_t debugSize) {
    if (debugOut && debugSize > 0) debugOut[0] = '\0';
    if (!mask) return 0;

    const double kPi = 3.14159265358979323846;
    const double kRadToDeg = 180.0 / kPi;

    uint8_t ringFg[576];
    int ringCnt = 0;
    int brightCnt = 0;
    for (int i = 0; i < 576; i++) {
        ringFg[i] = (mask[i] >= 64) ? 1 : 0;
        ringCnt += ringFg[i];
        if (mask[i] >= 160) brightCnt++;
    }
    if (ringCnt < 12) {
        if (debugOut && debugSize > 0) snprintf(debugOut, debugSize, "empty cnt=%d", ringCnt);
        return 0;
    }

    // 1. Border 4-connected flood-fill on background to detect enclosed roundabout hole.
    uint8_t vis[576];
    memset(vis, 0, sizeof(vis));
    int bfsX[576];
    int bfsY[576];
    int bHead = 0, bTail = 0;

    for (int x = 0; x < 24; x++) {
        int topIdx = x;
        if (!ringFg[topIdx] && !vis[topIdx]) {
            vis[topIdx] = 1; bfsX[bTail] = x; bfsY[bTail] = 0; bTail++;
        }
        int botIdx = 23 * 24 + x;
        if (!ringFg[botIdx] && !vis[botIdx]) {
            vis[botIdx] = 1; bfsX[bTail] = x; bfsY[bTail] = 23; bTail++;
        }
    }
    for (int y = 1; y < 23; y++) {
        int lIdx = y * 24;
        if (!ringFg[lIdx] && !vis[lIdx]) {
            vis[lIdx] = 1; bfsX[bTail] = 0; bfsY[bTail] = y; bTail++;
        }
        int rIdx = y * 24 + 23;
        if (!ringFg[rIdx] && !vis[rIdx]) {
            vis[rIdx] = 1; bfsX[bTail] = 23; bfsY[bTail] = y; bTail++;
        }
    }

    static const int kDir4[4][2] = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};
    while (bHead < bTail) {
        int cx = bfsX[bHead];
        int cy = bfsY[bHead];
        bHead++;
        for (int d = 0; d < 4; d++) {
            int nx = cx + kDir4[d][0];
            int ny = cy + kDir4[d][1];
            if (nx >= 0 && nx < 24 && ny >= 0 && ny < 24) {
                int nidx = ny * 24 + nx;
                if (!ringFg[nidx] && !vis[nidx]) {
                    vis[nidx] = 1;
                    bfsX[bTail] = nx;
                    bfsY[bTail] = ny;
                    bTail++;
                }
            }
        }
    }

    int holeCnt = 0;
    double hxSum = 0.0, hySum = 0.0;
    for (int y = 0; y < 24; y++) {
        for (int x = 0; x < 24; x++) {
            int idx = y * 24 + x;
            if (!ringFg[idx] && !vis[idx]) {
                holeCnt++;
                hxSum += (double)x;
                hySum += (double)y;
            }
        }
    }

    // 1b. Distinguish destination map-pin icons (small circular head hole, 2..14 px)
    // from roundabout rings (single large center hole, >=15 px) and ferry silhouettes.
    if (holeCnt >= 2 && holeCnt <= 14) {
        uint8_t cVis[576];
        memset(cVis, 0, sizeof(cVis));
        int cStackX[576], cStackY[576];
        int comp0 = 0, comp1 = 0, compCount = 0;
        int largestId = -1;
        int compId[576];
        memset(compId, -1, sizeof(compId));
        for (int y = 0; y < 24; y++) {
            for (int x = 0; x < 24; x++) {
                int idx = y * 24 + x;
                if (!ringFg[idx] || cVis[idx]) continue;
                int cid = compCount++;
                int sp = 0, sz = 0;
                cVis[idx] = 1;
                cStackX[sp] = x; cStackY[sp] = y; sp++;
                while (sp > 0) {
                    sp--;
                    int cx = cStackX[sp], cy = cStackY[sp];
                    compId[cy * 24 + cx] = cid;
                    sz++;
                    for (int dy = -1; dy <= 1; dy++) {
                        for (int dx = -1; dx <= 1; dx++) {
                            if (dx == 0 && dy == 0) continue;
                            int nx = cx + dx, ny = cy + dy;
                            if (nx >= 0 && nx < 24 && ny >= 0 && ny < 24) {
                                int nidx = ny * 24 + nx;
                                if (ringFg[nidx] && !cVis[nidx]) {
                                    cVis[nidx] = 1;
                                    cStackX[sp] = nx; cStackY[sp] = ny; sp++;
                                }
                            }
                        }
                    }
                }
                if (sz > comp0) { comp1 = comp0; comp0 = sz; largestId = cid; }
                else if (sz > comp1) { comp1 = sz; }
            }
        }
        double hx = hxSum / (double)holeCnt;
        double hy = hySum / (double)holeCnt;
        if (compCount >= 2 && comp0 >= 45 && comp1 >= 45 && ringCnt <= 210) {
            if (debugOut && debugSize > 0) {
                snprintf(debugOut, debugSize, "dest2 h=%d hx=%.1f c=%d,%d", holeCnt, hx, comp0, comp1);
            }
            if (hx < 11.0) return 33; // HUD_DESTINATION_LEFT
            if (hx > 12.0) return 34; // HUD_DESTINATION_RIGHT
            return 8;
        }
        int rMinY = 23, rMaxY = 0;
        int rowW[24];
        memset(rowW, 0, sizeof(rowW));
        for (int y = 0; y < 24; y++) {
            for (int x = 0; x < 24; x++) {
                if (compId[y * 24 + x] == largestId) {
                    rowW[y]++;
                    if (y < rMinY) rMinY = y;
                    if (y > rMaxY) rMaxY = y;
                }
            }
        }
        int midY = rMinY + (rMaxY - rMinY) / 2;
        int topW = 0;
        for (int y = rMinY; y <= midY; y++) if (rowW[y] > topW) topW = rowW[y];
        int bot3 = 0;
        for (int y = (rMaxY >= 2 ? rMaxY - 2 : 0); y <= rMaxY; y++) bot3 += rowW[y];
        if (ringCnt >= 50 && ringCnt <= 155 &&
            hy < (double)(rMinY + rMaxY) * 0.52 &&
            topW >= 7 && bot3 <= 8) {
            if (debugOut && debugSize > 0) {
                snprintf(debugOut, debugSize, "dest h=%d n=%d tw=%d b3=%d", holeCnt, ringCnt, topW, bot3);
            }
            return 8; // HUD_DESTINATION
        }
    }

    if (holeCnt >= 15) {
        uint8_t hVis[576];
        memset(hVis, 0, sizeof(hVis));
        int holeCompCnt = 0;
        for (int y = 0; y < 24; y++) {
            for (int x = 0; x < 24; x++) {
                int idx = y * 24 + x;
                if (ringFg[idx] || vis[idx] || hVis[idx]) continue;
                holeCompCnt++;
                int hHead = 0, hTail = 0;
                hVis[idx] = 1;
                bfsX[hTail] = x; bfsY[hTail] = y; hTail++;
                while (hHead < hTail) {
                    int cx = bfsX[hHead], cy = bfsY[hHead];
                    hHead++;
                    for (int d = 0; d < 4; d++) {
                        int nx = cx + kDir4[d][0];
                        int ny = cy + kDir4[d][1];
                        if (nx >= 0 && nx < 24 && ny >= 0 && ny < 24) {
                            int nidx = ny * 24 + nx;
                            if (!ringFg[nidx] && !vis[nidx] && !hVis[nidx]) {
                                hVis[nidx] = 1;
                                bfsX[hTail] = nx; bfsY[hTail] = ny; hTail++;
                            }
                        }
                    }
                }
            }
        }
        if (ringCnt > 215 || holeCompCnt >= 2) {
            if (debugOut && debugSize > 0) {
                snprintf(debugOut, debugSize, "nonrb h=%d hc=%d n=%d", holeCnt, holeCompCnt, ringCnt);
            }
            return 1; // Dense cabin or multi-window ferry icon, never a roundabout
        }
        double hx = hxSum / (double)holeCnt;
        double hy = hySum / (double)holeCnt;
        double rIn = sqrt((double)holeCnt / kPi);
        double rExt = rIn + 3.2;
        double rbTop = 0.0, rbLeft = 0.0, rbRight = 0.0;
        for (int y = 0; y < 24; y++) {
            for (int x = 0; x < 24; x++) {
                uint8_t v = mask[y * 24 + x];
                if (v < 64) continue;
                double dx = (double)x - hx;
                double dy = (double)y - hy;
                double dist = hypot(dx, dy);
                if (dist <= rExt) continue;
                if (dy > rIn + 1.5 && fabs(dx) <= rIn + 2.0) continue;
                double norm = (double)v / 255.0;
                double w = norm * norm * norm * 255.0;
                if (dy < -fabs(dx) * 0.7) {
                    rbTop += w;
                } else if (dx < 0.0) {
                    rbLeft += w;
                } else {
                    rbRight += w;
                }
            }
        }
        if (debugOut && debugSize > 0) {
            snprintf(debugOut, debugSize, "rb h=%d T=%d L=%d R=%d",
                     holeCnt, (int)rbTop, (int)rbLeft, (int)rbRight);
        }
        if (rbLeft > rbTop * 1.15 && rbLeft > rbRight * 1.15 && rbLeft > 300.0) return 46;
        if (rbRight > rbTop * 1.15 && rbRight > rbLeft * 1.15 && rbRight > 300.0) return 40;
        return 43;
    }

    // 2. Active-branch threshold: prefer bright pixels (>=160) when present so
    // translucent grey inactive road branches in Google Maps icons are ignored.
    uint8_t thresh = (brightCnt >= 16) ? 160 : 64;
    uint8_t fg[576];
    int minX = 23, maxX = 0, minY = 23, maxY = 0;
    for (int y = 0; y < 24; y++) {
        for (int x = 0; x < 24; x++) {
            int idx = y * 24 + x;
            if (mask[idx] >= thresh) {
                fg[idx] = 1;
                if (x < minX) minX = x;
                if (x > maxX) maxX = x;
                if (y < minY) minY = y;
                if (y > maxY) maxY = y;
            } else {
                fg[idx] = 0;
            }
        }
    }
    int bw = maxX - minX + 1;
    int bh = maxY - minY + 1;
    if (bw < 3 || bh < 3) {
        if (debugOut && debugSize > 0) snprintf(debugOut, debugSize, "tiny %dx%d", bw, bh);
        return 0;
    }

    // 3. Chamfer 8-connected geodesic distance from bottom entry stem (y >= maxY - 1).
    const int kInf = 1000000000;
    int gDist[576];
    uint8_t inQ[576];
    for (int i = 0; i < 576; i++) {
        gDist[i] = kInf;
        inQ[i] = 0;
    }
    int qx[1024];
    int qy[1024];
    int qHead = 0, qTail = 0;
    double entryXSum = 0.0;
    int entryCnt = 0;
    int yStart = (maxY > 0) ? (maxY - 1) : 0;
    for (int y = yStart; y <= maxY; y++) {
        for (int x = minX; x <= maxX; x++) {
            int idx = y * 24 + x;
            if (fg[idx]) {
                gDist[idx] = 0;
                inQ[idx] = 1;
                qx[qTail & 1023] = x;
                qy[qTail & 1023] = y;
                qTail++;
                entryXSum += (double)x;
                entryCnt++;
            }
        }
    }
    if (entryCnt == 0) {
        if (debugOut && debugSize > 0) snprintf(debugOut, debugSize, "no_entry");
        return 0;
    }
    double entryX = entryXSum / (double)entryCnt;

    static const int kDir8[8][3] = {
        {1, 0, 10}, {-1, 0, 10}, {0, 1, 10}, {0, -1, 10},
        {1, 1, 14}, {1, -1, 14}, {-1, 1, 14}, {-1, -1, 14}
    };
    while (qHead != qTail) {
        int cx = qx[qHead & 1023];
        int cy = qy[qHead & 1023];
        qHead++;
        int cidx = cy * 24 + cx;
        inQ[cidx] = 0;
        int cd = gDist[cidx];
        for (int d = 0; d < 8; d++) {
            int nx = cx + kDir8[d][0];
            int ny = cy + kDir8[d][1];
            if (nx >= 0 && nx < 24 && ny >= 0 && ny < 24) {
                int nidx = ny * 24 + nx;
                int nd = cd + kDir8[d][2];
                if (fg[nidx] && nd < gDist[nidx]) {
                    gDist[nidx] = nd;
                    if (!inQ[nidx]) {
                        inQ[nidx] = 1;
                        qx[qTail & 1023] = nx;
                        qy[qTail & 1023] = ny;
                        qTail++;
                    }
                }
            }
        }
    }

    int maxD = 0;
    for (int i = 0; i < 576; i++) {
        if (gDist[i] < kInf && gDist[i] > maxD) maxD = gDist[i];
    }
    if (maxD < 40) {
        if (debugOut && debugSize > 0) snprintf(debugOut, debugSize, "short maxD=%d", maxD);
        return 1;
    }

    int loTip = (maxD > 25) ? (maxD - 25) : 0;
    int loNeck = (maxD > 90) ? (maxD - 90) : 0;
    int hiNeck = (maxD > 55) ? (maxD - 45) : 10;
    double tipX = 0.0, tipY = 0.0, tipW = 0.0;
    double neckX = 0.0, neckY = 0.0, neckW = 0.0;
    for (int y = 0; y < 24; y++) {
        for (int x = 0; x < 24; x++) {
            int d = gDist[y * 24 + x];
            if (d >= kInf) continue;
            double w = (double)mask[y * 24 + x];
            if (d >= loTip) {
                tipX += (double)x * w;
                tipY += (double)y * w;
                tipW += w;
            }
            if (d >= loNeck && d <= hiNeck) {
                neckX += (double)x * w;
                neckY += (double)y * w;
                neckW += w;
            }
        }
    }
    if (tipW <= 0.0 || neckW <= 0.0) {
        if (debugOut && debugSize > 0) snprintf(debugOut, debugSize, "noweight maxD=%d", maxD);
        return 1;
    }

    double tx = tipX / tipW;
    double ty = tipY / tipW;
    double nx = neckX / neckW;
    double ny = neckY / neckW;
    double angle = atan2(tx - nx, -(ty - ny)) * kRadToDeg;
    double dxEnt = tx - entryX;
    double absA = fabs(angle);
    if (debugOut && debugSize > 0) {
        snprintf(debugOut, debugSize, "ang=%.1f dxE=%.1f maxD=%d tip=%.1f,%.1f entX=%.1f",
                 angle, dxEnt, maxD, tx, ty, entryX);
    }

    if (absA >= 150.0) return (dxEnt < 0.0) ? 13 : 10;
    if (absA >= 112.0) return (angle < 0.0) ? 11 : 9;
    if (absA >= 58.0)  return (angle < 0.0) ? 2 : 3;
    if (dxEnt <= -2.5 || angle <= -22.0) return 4;
    if (dxEnt >= 2.5  || angle >= 22.0)  return 5;
    return 1;
}

// ── Maneuver Extraction & UDP Relay Dispatcher ──────────────────────────────

static dispatch_queue_t GVMNavLogQueue(void) {
    static dispatch_queue_t queue = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(
            DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0);
        queue = dispatch_queue_create("com.gmaphud.carplay.navlog", attr);
    });
    return queue;
}

static void GVMAppendNavLogAsync(NSString *line) {
    if (!line || line.length == 0) return;
    NSString *copy = [line copy];
    dispatch_async(GVMNavLogQueue(), ^{
        @autoreleasepool {
            NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"gmaphud-relay.log"];
            FILE *f = fopen(path.UTF8String, "a");
            if (f) {
                fputs(copy.UTF8String ?: "", f);
                fclose(f);
            }
        }
    });
}

static NSString *GVMSanitizeLogField(NSString *s, NSUInteger maxLen) {
    if (!s || s.length == 0) return @"";
    NSString *clean = GVMStripAttachmentPlaceholders(s);
    clean = [clean stringByReplacingOccurrencesOfString:@"\"" withString:@"'"];
    clean = [clean stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    clean = [clean stringByReplacingOccurrencesOfString:@"\r" withString:@" "];
    clean = [clean stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length > maxLen) clean = [clean substringToIndex:maxLen];
    return clean;
}

static NSString *GVMFirstNonEmptyVariant(NSArray *variants, BOOL isAttributed) {
    if (![variants isKindOfClass:[NSArray class]]) return nil;
    for (id item in variants) {
        NSString *raw = nil;
        if (isAttributed && [item respondsToSelector:@selector(string)]) {
            raw = ((id (*)(id, SEL))objc_msgSend)(item, @selector(string));
        } else if ([item isKindOfClass:[NSString class]]) {
            raw = (NSString *)item;
        }
        if (!raw || raw.length == 0) continue;
        NSString *stripped = [GVMStripAttachmentPlaceholders(raw)
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (stripped.length > 0) return stripped;
    }
    return nil;
}

static NSString *GVMGetManeuverInstructionText(id maneuver) {
    if (!maneuver) return @"";
    NSString *road = nil;
    if ([maneuver respondsToSelector:@selector(attributedInstructionVariants)]) {
        NSArray *attrVariants = ((id (*)(id, SEL))objc_msgSend)(maneuver, @selector(attributedInstructionVariants));
        road = GVMFirstNonEmptyVariant(attrVariants, YES);
    }
    if (!road && [maneuver respondsToSelector:@selector(instructionVariants)]) {
        NSArray *variants = ((id (*)(id, SEL))objc_msgSend)(maneuver, @selector(instructionVariants));
        road = GVMFirstNonEmptyVariant(variants, NO);
    }
    if (!road && [maneuver respondsToSelector:@selector(dashboardAttributedInstructionVariants)]) {
        NSArray *dAttr = ((id (*)(id, SEL))objc_msgSend)(maneuver, @selector(dashboardAttributedInstructionVariants));
        road = GVMFirstNonEmptyVariant(dAttr, YES);
    }
    if (!road && [maneuver respondsToSelector:@selector(dashboardInstructionVariants)]) {
        NSArray *dVars = ((id (*)(id, SEL))objc_msgSend)(maneuver, @selector(dashboardInstructionVariants));
        road = GVMFirstNonEmptyVariant(dVars, NO);
    }
    return road ?: @"";
}

static UIImage *GVMExtractUIImage(id obj) {
    if (!obj) return nil;
    if ([obj isKindOfClass:[UIImage class]]) return (UIImage *)obj;
    if ([obj respondsToSelector:@selector(lightImage)]) {
        id img = ((id (*)(id, SEL))objc_msgSend)(obj, @selector(lightImage));
        if ([img isKindOfClass:[UIImage class]]) return (UIImage *)img;
    }
    if ([obj respondsToSelector:@selector(darkImage)]) {
        id img = ((id (*)(id, SEL))objc_msgSend)(obj, @selector(darkImage));
        if ([img isKindOfClass:[UIImage class]]) return (UIImage *)img;
    }
    if ([obj respondsToSelector:@selector(image)]) {
        id img = ((id (*)(id, SEL))objc_msgSend)(obj, @selector(image));
        if ([img isKindOfClass:[UIImage class]]) return (UIImage *)img;
    }
    return nil;
}

static uint16_t GVMDetectIconFromImageMetadata(id imageObj, NSString **outSymInfo) {
    if (!imageObj) return 0;
    @autoreleasepool {
        UIImage *image = GVMExtractUIImage(imageObj);
        NSMutableArray *identStrings = [NSMutableArray new];
        NSString *symTag = nil;

        if ([imageObj respondsToSelector:@selector(accessibilityIdentifier)]) {
            NSString *s = [imageObj accessibilityIdentifier];
            if ([s isKindOfClass:[NSString class]] && s.length > 0) {
                [identStrings addObject:s];
                if (!symTag) symTag = s;
            }
        }
        if ([imageObj respondsToSelector:@selector(accessibilityLabel)]) {
            NSString *s = [imageObj accessibilityLabel];
            if ([s isKindOfClass:[NSString class]] && s.length > 0) {
                [identStrings addObject:s];
                if (!symTag) symTag = s;
            }
        }
        if (image && [image respondsToSelector:@selector(accessibilityIdentifier)]) {
            NSString *s = [image accessibilityIdentifier];
            if ([s isKindOfClass:[NSString class]] && s.length > 0) {
                [identStrings addObject:s];
                if (!symTag) symTag = s;
            }
        }
        if (image && [image respondsToSelector:@selector(accessibilityLabel)]) {
            NSString *s = [image accessibilityLabel];
            if ([s isKindOfClass:[NSString class]] && s.length > 0) {
                [identStrings addObject:s];
                if (!symTag) symTag = s;
            }
        }
        if (image && [image respondsToSelector:@selector(imageAsset)]) {
            id asset = ((id (*)(id, SEL))objc_msgSend)(image, @selector(imageAsset));
            if (asset && [asset respondsToSelector:@selector(assetName)]) {
                NSString *s = ((id (*)(id, SEL))objc_msgSend)(asset, @selector(assetName));
                if ([s isKindOfClass:[NSString class]] && s.length > 0) {
                    [identStrings addObject:s];
                    if (!symTag) symTag = s;
                }
            }
        }
        if (!symTag && image) {
            symTag = [NSString stringWithFormat:@"%dx%d@%.0f",
                      (int)round(image.size.width), (int)round(image.size.height), image.scale];
        }
        if (outSymInfo && symTag && (!*outSymInfo || (*outSymInfo).length == 0)) {
            *outSymInfo = GVMSanitizeLogField(symTag, 48);
        }

        NSString *descObj = [imageObj description];
        if (descObj && descObj.length > 0) [identStrings addObject:descObj];
        if (image) {
            NSString *descImg = [image description];
            if (descImg && descImg.length > 0) [identStrings addObject:descImg];
        }

        for (NSString *str in identStrings) {
            uint16_t mapped = GVMMapInstructionTextToMazdaHUD(str);
            if (mapped > 0) return mapped;
        }
    }
    return 0;
}

static uint16_t GVMDetectIconFromImagePixels(id imageObj, char *debugOut, size_t debugSize, NSString **outSymInfo) {
    if (debugOut && debugSize > 0) debugOut[0] = '\0';
    if (!imageObj) return 0;
    if (![NSThread isMainThread]) {
        __block uint16_t bgRes = 0;
        __block NSString *bgSym = nil;
        char localDbg[128] = {0};
        char *localPtr = localDbg;
        size_t localSize = sizeof(localDbg);
        dispatch_sync(dispatch_get_main_queue(), ^{
            NSString *tmpSym = nil;
            bgRes = GVMDetectIconFromImagePixels(imageObj, localPtr, localSize, &tmpSym);
            bgSym = tmpSym;
        });
        if (debugOut && debugSize > 0) {
            strncpy(debugOut, localDbg, debugSize - 1);
            debugOut[debugSize - 1] = '\0';
        }
        if (outSymInfo && bgSym && (!*outSymInfo || (*outSymInfo).length == 0)) {
            *outSymInfo = bgSym;
        }
        return bgRes;
    }
    @autoreleasepool {
        UIImage *image = GVMExtractUIImage(imageObj);
        if (!image) return 0;

        if (outSymInfo && (!*outSymInfo || (*outSymInfo).length == 0)) {
            *outSymInfo = [NSString stringWithFormat:@"%dx%d@%.0f",
                           (int)round(image.size.width), (int)round(image.size.height), image.scale];
        }

        // Render aspect-preserving 24x24 thumbnail through UIKit so orientation,
        // vector/PDF assets, and scale factors are normalized cleanly.
        CGSize thumbSize = CGSizeMake(24, 24);
        CGRect drawRect = CGRectMake(0, 0, 24, 24);
        CGSize imgSize = image.size;
        if (imgSize.width > 0.0 && imgSize.height > 0.0) {
            CGFloat fit = fmin(24.0 / imgSize.width, 24.0 / imgSize.height);
            CGFloat dw = imgSize.width * fit;
            CGFloat dh = imgSize.height * fit;
            drawRect = CGRectMake((24.0 - dw) * 0.5, (24.0 - dh) * 0.5, dw, dh);
        }

        UIGraphicsBeginImageContextWithOptions(thumbSize, NO, 1.0);
        [image drawInRect:drawRect];
        UIImage *thumb = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();

        CGImageRef cgImage = thumb.CGImage;
        if (!cgImage) cgImage = image.CGImage;
        if (!cgImage) return 0;

        size_t width = CGImageGetWidth(cgImage);
        size_t height = CGImageGetHeight(cgImage);
        if (width < 8 || height < 8) return 0;

        // Byte-addressed RGBA8888 buffer (endian-safe on ARM64 little-endian):
        // px[0]=R, px[1]=G, px[2]=B, px[3]=A with row 0 at visual top.
        uint8_t rgbaBuffer[24 * 24 * 4] = {0};
        CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(
            rgbaBuffer, 24, 24, 8, 24 * 4, colorSpace,
            (CGBitmapInfo)(kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big));
        CGColorSpaceRelease(colorSpace);
        if (!ctx) return 0;

        CGContextDrawImage(ctx, CGRectMake(0, 0, 24, 24), cgImage);
        CGContextRelease(ctx);

        BOOL hasTransparency = NO;
        double minOpaqueLum = 255.0;
        double maxOpaqueLum = 0.0;
        int opaqueCnt = 0;
        for (int i = 0; i < 24 * 24; i++) {
            const uint8_t *px = &rgbaBuffer[i * 4];
            uint8_t a = px[3];
            if (a < 50) {
                hasTransparency = YES;
            }
            if (a >= 180) {
                double premulLum = 0.299 * px[0] + 0.587 * px[1] + 0.114 * px[2];
                double unpremulLum = fmin(255.0, premulLum * 255.0 / (double)a);
                if (unpremulLum < minOpaqueLum) minOpaqueLum = unpremulLum;
                if (unpremulLum > maxOpaqueLum) maxOpaqueLum = unpremulLum;
                opaqueCnt++;
            }
        }

        uint8_t mask[24 * 24] = {0};
        if (hasTransparency) {
            BOOL brightForeground = (opaqueCnt > 0 && maxOpaqueLum >= 180.0);
            BOOL darkWithGreyInactive = (!brightForeground && opaqueCnt > 0 &&
                                         minOpaqueLum < 60.0 && maxOpaqueLum > 140.0);
            for (int i = 0; i < 24 * 24; i++) {
                const uint8_t *px = &rgbaBuffer[i * 4];
                uint8_t a = px[3];
                if (a < 20) continue;
                if (brightForeground) {
                    double premulLum = 0.299 * px[0] + 0.587 * px[1] + 0.114 * px[2];
                    mask[i] = (uint8_t)fmin(255.0, fmax(0.0, round(premulLum)));
                } else if (darkWithGreyInactive) {
                    double premulLum = 0.299 * px[0] + 0.587 * px[1] + 0.114 * px[2];
                    double unpremulLum = fmin(255.0, premulLum * 255.0 / (double)a);
                    double inv = (255.0 - unpremulLum) * ((double)a / 255.0);
                    mask[i] = (uint8_t)fmin(255.0, fmax(0.0, round(inv)));
                } else {
                    mask[i] = a;
                }
            }
        } else {
            static const int kCorners[4] = {0, 23, 23 * 24, 23 * 24 + 23};
            double cornerLumSum = 0.0;
            for (int c = 0; c < 4; c++) {
                const uint8_t *px = &rgbaBuffer[kCorners[c] * 4];
                cornerLumSum += 0.299 * px[0] + 0.587 * px[1] + 0.114 * px[2];
            }
            double bgLum = cornerLumSum * 0.25;
            BOOL isLightBg = (bgLum > 128.0);
            double diffs[24 * 24];
            double maxDiff = 0.0;
            for (int i = 0; i < 24 * 24; i++) {
                const uint8_t *px = &rgbaBuffer[i * 4];
                double lum = 0.299 * px[0] + 0.587 * px[1] + 0.114 * px[2];
                double d = isLightBg ? (bgLum - lum) : (lum - bgLum);
                if (d < 0.0) d = 0.0;
                diffs[i] = d;
                if (d > maxDiff) maxDiff = d;
            }
            if (maxDiff >= 30.0) {
                for (int i = 0; i < 24 * 24; i++) {
                    if (diffs[i] >= 25.0) {
                        mask[i] = (uint8_t)fmin(255.0, round((diffs[i] / maxDiff) * 255.0));
                    }
                }
            }
        }

        return GVMClassifyManeuverMask24(mask, debugOut, debugSize);
    }
}

static uint16_t GVMDetectIconFromImage(id imageObj) {
    uint16_t meta = GVMDetectIconFromImageMetadata(imageObj, NULL);
    if (meta > 0) return meta;
    return GVMDetectIconFromImagePixels(imageObj, NULL, 0, NULL);
}

static NSUInteger GVMExtractGMSManeuver(id maneuver) {
    if (!maneuver || ![maneuver respondsToSelector:@selector(userInfo)]) return 0;
    @try {
        id uInfo = ((id (*)(id, SEL))objc_msgSend)(maneuver, @selector(userInfo));
        if (!uInfo) return 0;
        if ([uInfo isKindOfClass:[NSDictionary class]]) {
            NSDictionary *dict = (NSDictionary *)uInfo;
            id stepObj = dict[@"stepInfo"];
            if (stepObj && [stepObj respondsToSelector:@selector(maneuver)]) {
                return ((NSUInteger (*)(id, SEL))objc_msgSend)(stepObj, @selector(maneuver));
            }
            id mVal = dict[@"maneuver"] ?: dict[@"gmsManeuver"];
            if ([mVal isKindOfClass:[NSNumber class]]) {
                return [(NSNumber *)mVal unsignedIntegerValue];
            }
            return 0;
        }
        id stepInfo = nil;
        if ([uInfo respondsToSelector:@selector(stepInfo)]) {
            stepInfo = ((id (*)(id, SEL))objc_msgSend)(uInfo, @selector(stepInfo));
        }
        if (stepInfo && [stepInfo respondsToSelector:@selector(maneuver)]) {
            return ((NSUInteger (*)(id, SEL))objc_msgSend)(stepInfo, @selector(maneuver));
        }
        if ([uInfo respondsToSelector:@selector(maneuver)]) {
            return ((NSUInteger (*)(id, SEL))objc_msgSend)(uInfo, @selector(maneuver));
        }
    } @catch (__unused NSException *e) {}
    return 0;
}

static uint16_t GVMGetManeuverHUDIcon(id maneuver,
                                      NSString **outText,
                                      NSUInteger *outGmsManeuver,
                                      const char **outSource,
                                      NSString **outSymInfo,
                                      char *outDebug,
                                      size_t debugSize) {
    if (outGmsManeuver) *outGmsManeuver = 0;
    if (outSource) *outSource = "none";
    if (outSymInfo) *outSymInfo = @"";
    if (outDebug && debugSize > 0) outDebug[0] = '\0';
    if (!maneuver) return 0;

    NSString *road = GVMGetManeuverInstructionText(maneuver);
    if (outText) *outText = road;

    // 0. Prefer the actual CarPlay maneuver symbol metadata (asset name / accessibility)
    // before text/enum heuristics, while deferring pixel-shape fallback until after
    // semantic enums and explicit instruction text.
    NSArray *imageProps = @[
        @"symbolSet", @"dashboardSymbolImageSet", @"notificationSymbolImageSet", @"junctionImageSet",
        @"symbolImage", @"dashboardSymbolImage", @"notificationSymbolImage"
    ];
    NSMutableArray *rawImages = [NSMutableArray arrayWithCapacity:4];
    NSString *symInfo = @"";
    for (NSString *prop in imageProps) {
        SEL sel = NSSelectorFromString(prop);
        if ([maneuver respondsToSelector:sel]) {
            id rawImg = ((id (*)(id, SEL))objc_msgSend)(maneuver, sel);
            if (rawImg) {
                [rawImages addObject:rawImg];
                uint16_t icon = GVMDetectIconFromImageMetadata(rawImg, &symInfo);
                if (icon > 0) {
                    if (outSymInfo) *outSymInfo = symInfo;
                    if (outSource) *outSource = "sym_meta";
                    return icon;
                }
            }
        }
    }
    if (outSymInfo) *outSymInfo = symInfo;

    // 1. Gather all potential text sources and semantic maneuver enums
    NSUInteger gmsManeuver = GVMExtractGMSManeuver(maneuver);
    if (outGmsManeuver) *outGmsManeuver = gmsManeuver;
    if (gmsManeuver > 0) {
        uint16_t icon = GVMMapGMSManeuverToMazdaHUD(gmsManeuver);
        if (icon > 0) {
            if (outSource) *outSource = "gms";
            return icon;
        }
    }

    if ([maneuver respondsToSelector:@selector(maneuverType)]) {
        NSUInteger mType = ((NSUInteger (*)(id, SEL))objc_msgSend)(maneuver, @selector(maneuverType));
        if (mType != 255 && mType != 0) {
            uint16_t icon = GVMMapCarPlayManeuverToMazdaHUD(mType);
            if (icon > 0) {
                if (outSource) *outSource = "cp";
                return icon;
            }
        }
    }

    NSMutableArray *candidates = [NSMutableArray new];
    if (road && road.length > 0) [candidates addObject:road];

    if ([maneuver respondsToSelector:@selector(instructionVariants)]) {
        NSArray *iVars = ((id (*)(id, SEL))objc_msgSend)(maneuver, @selector(instructionVariants));
        if ([iVars isKindOfClass:[NSArray class]]) {
            for (id v in iVars) {
                if ([v isKindOfClass:[NSString class]]) [candidates addObject:v];
            }
        }
    }
    if ([maneuver respondsToSelector:@selector(dashboardInstructionVariants)]) {
        NSArray *dVars = ((id (*)(id, SEL))objc_msgSend)(maneuver, @selector(dashboardInstructionVariants));
        if ([dVars isKindOfClass:[NSArray class]]) {
            for (id v in dVars) {
                if ([v isKindOfClass:[NSString class]]) [candidates addObject:v];
            }
        }
    }
    if ([maneuver respondsToSelector:@selector(notificationInstructionVariants)]) {
        NSArray *nVars = ((id (*)(id, SEL))objc_msgSend)(maneuver, @selector(notificationInstructionVariants));
        if ([nVars isKindOfClass:[NSArray class]]) {
            for (id v in nVars) {
                if ([v isKindOfClass:[NSString class]]) [candidates addObject:v];
            }
        }
    }
    if ([maneuver respondsToSelector:@selector(attributedInstructionVariants)]) {
        NSArray *aVars = ((id (*)(id, SEL))objc_msgSend)(maneuver, @selector(attributedInstructionVariants));
        if ([aVars isKindOfClass:[NSArray class]]) {
            for (id item in aVars) {
                if ([item respondsToSelector:@selector(string)]) {
                    NSString *s = ((id (*)(id, SEL))objc_msgSend)(item, @selector(string));
                    if (s && s.length > 0) [candidates addObject:s];
                }
            }
        }
    }
    if ([maneuver respondsToSelector:@selector(dashboardAttributedInstructionVariants)]) {
        NSArray *aVars = ((id (*)(id, SEL))objc_msgSend)(maneuver, @selector(dashboardAttributedInstructionVariants));
        if ([aVars isKindOfClass:[NSArray class]]) {
            for (id item in aVars) {
                if ([item respondsToSelector:@selector(string)]) {
                    NSString *s = ((id (*)(id, SEL))objc_msgSend)(item, @selector(string));
                    if (s && s.length > 0) [candidates addObject:s];
                }
            }
        }
    }

    for (NSString *cand in candidates) {
        uint16_t icon = GVMMapInstructionTextToMazdaHUD(cand);
        if (icon > 0) {
            if (outSource) *outSource = "text";
            return icon;
        }
    }

    // 2. Fallback to endian-safe 24x24 pixel-shape classifier on the CarPlay symbol.
    for (id rawImg in rawImages) {
        uint16_t icon = GVMDetectIconFromImagePixels(rawImg, outDebug, debugSize, &symInfo);
        if (icon > 0) {
            if (outSymInfo) *outSymInfo = symInfo;
            if (outSource) *outSource = "sym_px";
            return icon;
        }
    }

    // 3. Fallback to attributedInstructionVariants text attachment images.
    if ([maneuver respondsToSelector:@selector(attributedInstructionVariants)]) {
        NSArray *attrVariants = ((id (*)(id, SEL))objc_msgSend)(maneuver, @selector(attributedInstructionVariants));
        if ([attrVariants isKindOfClass:[NSArray class]]) {
            for (id item in attrVariants) {
                if ([item isKindOfClass:[NSAttributedString class]]) {
                    NSAttributedString *as = (NSAttributedString *)item;
                    __block uint16_t attIcon = 0;
                    [as enumerateAttributesInRange:NSMakeRange(0, as.length) options:0 usingBlock:^(NSDictionary *attrs, __unused NSRange range, BOOL *stop) {
                        id att = attrs[@"NSAttachment"];
                        if (att && [att respondsToSelector:@selector(image)]) {
                            id attImg = ((id (*)(id, SEL))objc_msgSend)(att, @selector(image));
                            uint16_t found = GVMDetectIconFromImage(attImg);
                            if (found > 0) {
                                attIcon = found;
                                *stop = YES;
                            }
                        }
                    }];
                    if (attIcon > 0) {
                        if (outSource) *outSource = "att";
                        return attIcon;
                    }
                }
            }
        }
    }

    return 0;
}

// State Memory Hysteresis (Drop-frame protection without false straight arrows)
static uint16_t sLastActiveTurnIcon = 0;
static NSUInteger sLastTurnDist = 0;
static time_t sLastTurnTime = 0;
static char sLastTurnRoad[128] = {0};

static void GVMResetNavHysteresis(void) {
    sLastActiveTurnIcon = 0;
    sLastTurnDist = 0;
    sLastTurnTime = 0;
    sLastTurnRoad[0] = '\0';
}

static double GVMExtractDistanceMeters(id estimates) {
    if (!estimates || ![estimates respondsToSelector:@selector(distanceRemaining)]) return 0.0;
    id distObj = ((id (*)(id, SEL))objc_msgSend)(estimates, @selector(distanceRemaining));
    if ([distObj isKindOfClass:[NSMeasurement class]]) {
        NSMeasurement *meas = (NSMeasurement *)distObj;
        Class unitClass = NSClassFromString(@"NSUnitLength");
        if (unitClass && [unitClass respondsToSelector:@selector(meters)]) {
            NSUnit *metersUnit = [unitClass performSelector:@selector(meters)];
            if ([meas canBeConvertedToUnit:(NSUnitLength *)metersUnit]) {
                NSMeasurement *inMeters = [meas measurementByConvertingToUnit:(NSUnitLength *)metersUnit];
                return [inMeters doubleValue];
            }
        }
        return [meas doubleValue];
    }
    if ([distObj respondsToSelector:@selector(doubleValue)]) {
        return [distObj doubleValue];
    }
    return 0.0;
}

static void ProcessManeuverAndEstimates(id maneuver, id estimates) {
    if (!maneuver) {
        GVMResetNavHysteresis();
        GVMCMURelaySetNav(0, 0, @"");
        return;
    }

    NSUInteger mType = 0;
    if ([maneuver respondsToSelector:@selector(maneuverType)]) {
        mType = ((NSUInteger (*)(id, SEL))objc_msgSend)(maneuver, @selector(maneuverType));
    }

    double distMeters = 0.0;
    if (estimates) {
        distMeters = GVMExtractDistanceMeters(estimates);
    } else if ([maneuver respondsToSelector:@selector(initialTravelEstimates)]) {
        id initEst = ((id (*)(id, SEL))objc_msgSend)(maneuver, @selector(initialTravelEstimates));
        distMeters = GVMExtractDistanceMeters(initEst);
    }

    NSString *road = nil;
    NSUInteger gmsManeuver = 0;
    const char *src = "none";
    NSString *symInfo = @"";
    char dbgBuf[128] = {0};
    uint16_t hudIcon = GVMGetManeuverHUDIcon(maneuver, &road, &gmsManeuver, &src,
                                             &symInfo, dbgBuf, sizeof(dbgBuf));

    NSUInteger finalDist = (NSUInteger)fmax(0.0, round(distMeters));

    NSString *cleanRoad = GVMExtractRoadName(road);
    if (!cleanRoad || [cleanRoad length] == 0) {
        cleanRoad = GVMNormalizeVietnameseForHUD(road);
    }

    time_t now = time(NULL);

    if (hudIcon >= 2) {
        // Active actionable turn (Left, Right, Roundabout, U-turn)
        sLastActiveTurnIcon = hudIcon;
        sLastTurnDist = finalDist;
        sLastTurnTime = now;
        strncpy(sLastTurnRoad, cleanRoad.UTF8String ?: "", sizeof(sLastTurnRoad) - 1);
        sLastTurnRoad[sizeof(sLastTurnRoad) - 1] = '\0';
    } else if (hudIcon == 1) {
        GVMResetNavHysteresis();
    } else if (hudIcon == 0 && finalDist > 0) {
        // If a single frame dropped the icon but vehicle is approaching the turn (< 15s, dist decreasing),
        // preserve the true turn icon rather than showing 0 or lying with Straight (1).
        if (sLastActiveTurnIcon >= 2 && (now - sLastTurnTime <= 15) &&
            (finalDist <= sLastTurnDist + 50) &&
            (sLastTurnRoad[0] == '\0' || strcmp(sLastTurnRoad, cleanRoad.UTF8String ?: "") == 0)) {
            hudIcon = sLastActiveTurnIcon;
            src = "hyst";
        } else {
            hudIcon = 0;
        }
    }

    struct tm tmLocal;
    localtime_r(&now, &tmLocal);
    char timeStr[32];
    strftime(timeStr, sizeof(timeStr), "%H:%M:%S", &tmLocal);
    NSString *safeRoad = GVMSanitizeLogField(cleanRoad, 64);
    NSString *safeSym = GVMSanitizeLogField(symInfo, 48);
    NSString *navLog = [NSString stringWithFormat:
        @"[%s] [NAV_INTERCEPT] mType=%lu gms=%lu src=%s hudIcon=%u dist=%lu road=\"%s\" sym=\"%s\" dbg=\"%s\"\n",
        timeStr, (unsigned long)mType, (unsigned long)gmsManeuver, src,
        (unsigned int)hudIcon, (unsigned long)finalDist,
        safeRoad.UTF8String ?: "", safeSym.UTF8String ?: "", dbgBuf];
    GVMAppendNavLogAsync(navLog);

    GVMCMURelaySetNav(hudIcon, finalDist, cleanRoad);
}

// ── Hook Implementations for CPNavigationSession ────────────────────────────

static void (*orig_updateTravelEstimates)(id self, SEL _cmd, id estimates, id maneuver) = NULL;
static void hook_updateTravelEstimates(id self, SEL _cmd, id estimates, id maneuver) {
    if (orig_updateTravelEstimates) {
        orig_updateTravelEstimates(self, _cmd, estimates, maneuver);
    }
    @try {
        // `estimates` belongs strictly to `maneuver`; never swap in a later
        // upcoming maneuver with mismatched distance estimates or override straight.
        ProcessManeuverAndEstimates(maneuver, estimates);
    } @catch (__unused NSException *e) {
        // Safe fail-safe: never disrupt CarPlay host application
    }
}

static void (*orig_setManeuvers)(id self, SEL _cmd, id maneuvers) = NULL;
static void hook_setManeuvers(id self, SEL _cmd, id maneuvers) {
    if (orig_setManeuvers) {
        orig_setManeuvers(self, _cmd, maneuvers);
    }
    @try {
        if ([maneuvers isKindOfClass:[NSArray class]] && [(NSArray *)maneuvers count] > 0) {
            NSArray *arr = (NSArray *)maneuvers;
            id chosenManeuver = [arr firstObject];
            uint16_t firstIcon = GVMGetManeuverHUDIcon(chosenManeuver, NULL, NULL, NULL, NULL, NULL, 0);

            // Only look ahead when the first maneuver truly produced no icon (0),
            // preserving explicit Straight (1) arrows and matching initial estimates.
            if (firstIcon == 0) {
                for (NSUInteger i = 1; i < [arr count]; i++) {
                    id m = arr[i];
                    uint16_t mIcon = GVMGetManeuverHUDIcon(m, NULL, NULL, NULL, NULL, NULL, 0);
                    if (mIcon >= 1) {
                        chosenManeuver = m;
                        break;
                    }
                }
            }
            ProcessManeuverAndEstimates(chosenManeuver, nil);
        }
    } @catch (__unused NSException *e) {}
}

static void (*orig_pauseTrip)(id self, SEL _cmd, NSUInteger reason, id description) = NULL;
static void hook_pauseTrip(id self, SEL _cmd, NSUInteger reason, id description) {
    if (orig_pauseTrip) {
        orig_pauseTrip(self, _cmd, reason, description);
    }
    GVMResetNavHysteresis();
    GVMCMURelaySetNav(0, 0, @"");
}

static void (*orig_finishTrip)(id self, SEL _cmd) = NULL;
static void hook_finishTrip(id self, SEL _cmd) {
    if (orig_finishTrip) {
        orig_finishTrip(self, _cmd);
    }
    GVMResetNavHysteresis();
    GVMCMURelaySetNav(0, 0, @"");
}

static void (*orig_cancelTrip)(id self, SEL _cmd) = NULL;
static void hook_cancelTrip(id self, SEL _cmd) {
    if (orig_cancelTrip) {
        orig_cancelTrip(self, _cmd);
    }
    GVMResetNavHysteresis();
    GVMCMURelaySetNav(0, 0, @"");
}

// ── Public Installer ────────────────────────────────────────────────────────

void GVMInstallCarPlayNavHook(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // Ensure CarPlay framework is loaded into Google Maps process
        dlopen("/System/Library/Frameworks/CarPlay.framework/CarPlay", RTLD_NOW);

        Class navSession = NSClassFromString(@"CPNavigationSession");
        if (navSession) {
            // Hook maneuver & estimates update
            SEL selUpdate = NSSelectorFromString(@"updateTravelEstimates:forManeuver:");
            if (class_getInstanceMethod(navSession, selUpdate)) {
                MSHookMessageEx(navSession, selUpdate, (IMP)hook_updateTravelEstimates, (IMP *)&orig_updateTravelEstimates);
            }

            // Hook upcoming maneuvers list (both setUpcomingManeuvers: and setManeuvers:)
            SEL selUpcoming = NSSelectorFromString(@"setUpcomingManeuvers:");
            if (class_getInstanceMethod(navSession, selUpcoming)) {
                MSHookMessageEx(navSession, selUpcoming, (IMP)hook_setManeuvers, (IMP *)&orig_setManeuvers);
            }
            SEL selManeuvers = NSSelectorFromString(@"setManeuvers:");
            if (class_getInstanceMethod(navSession, selManeuvers)) {
                MSHookMessageEx(navSession, selManeuvers, (IMP)hook_setManeuvers, (IMP *)&orig_setManeuvers);
            }

            // Hook trip pause, finish, and cancel
            SEL selPause = NSSelectorFromString(@"pauseTripForReason:description:");
            if (class_getInstanceMethod(navSession, selPause)) {
                MSHookMessageEx(navSession, selPause, (IMP)hook_pauseTrip, (IMP *)&orig_pauseTrip);
            }

            SEL selFinish = NSSelectorFromString(@"finishTrip");
            if (class_getInstanceMethod(navSession, selFinish)) {
                MSHookMessageEx(navSession, selFinish, (IMP)hook_finishTrip, (IMP *)&orig_finishTrip);
            }

            SEL selCancel = NSSelectorFromString(@"cancelTrip");
            if (class_getInstanceMethod(navSession, selCancel)) {
                MSHookMessageEx(navSession, selCancel, (IMP)hook_cancelTrip, (IMP *)&orig_cancelTrip);
            }
        }
    });
}
