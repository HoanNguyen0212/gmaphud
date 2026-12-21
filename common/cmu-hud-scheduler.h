#ifndef GVM_CMU_HUD_SCHEDULER_H
#define GVM_CMU_HUD_SCHEDULER_H

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

// Pure-C Mazda CMU HUD 4-tier scheduler, Kiểu B cruise alternation,
// 2-byte UTF-8 Vietnamese normalizer, garbage road-name filter, and
// 21-character word-boundary text fitter.
//
// Designed to be included directly by Objective-C relay/provider code
// AND compiled standalone in C unit tests with -Wall -Wextra -Werror.

#define GVM_HUD_ICON_NONE             0u
#define GVM_HUD_ICON_STRAIGHT         1u
#define GVM_HUD_ICON_CURRENT_ROAD     24u  // internal slot; not a CMU wire icon
#define GVM_HUD_ICON_VIETMAP_ALERT    25u  // internal slot; not a CMU wire icon

#ifndef GVM_HUD_MAX_DISPLAY_CHARS
#define GVM_HUD_MAX_DISPLAY_CHARS     21u
#endif

#ifndef GVM_AHEAD_WARNING_DISTANCE_METERS
#define GVM_AHEAD_WARNING_DISTANCE_METERS 500u
#endif

#define GVM_HUD_MAX_TEXT_BYTES        96u

// Speed-adaptive turn-lock thresholds (meters) with hysteresis.
#define GVM_HUD_LOCK_CITY_ENTER_M     150u
#define GVM_HUD_LOCK_CITY_EXIT_M      200u
#define GVM_HUD_LOCK_HIGHWAY_ENTER_M  250u
#define GVM_HUD_LOCK_HIGHWAY_EXIT_M   300u
#define GVM_HUD_LOCK_EXPRESS_ENTER_M  350u
#define GVM_HUD_LOCK_EXPRESS_EXIT_M   400u
#define GVM_HUD_SPEED_CITY_MAX_KMH    50
#define GVM_HUD_SPEED_HIGHWAY_MAX_KMH 75

// Kiểu B long-stretch cruise hysteresis (meters).
#define GVM_HUD_CRUISE_ENTER_M        1000u
#define GVM_HUD_CRUISE_EXIT_M         800u

// Close urgent alert (camera / speed drop) balanced cadence thresholds.
#define GVM_HUD_CLOSE_URGENT_DIST_M   200u
#define GVM_HUD_CLOSE_URGENT_NAV_M    500u

// Phase durations (seconds) aligned to CMU 0.5s /data_persist/nav cadence.
#define GVM_HUD_DUR_NAV_WITH_ALERT_S      3.0
#define GVM_HUD_DUR_ALERT_NORMAL_S        2.0
#define GVM_HUD_DUR_ALERT_REFLEX_S        2.5
#define GVM_HUD_DUR_CLOSE_URGENT_NAV_S    2.5
#define GVM_HUD_DUR_CLOSE_URGENT_ALERT_S  2.5
#define GVM_HUD_DUR_TWO_ALERTS_S          2.5
#define GVM_HUD_DUR_CRUISE_NAV_S          6.0
#define GVM_HUD_DUR_CRUISE_ROAD_S         2.5
#define GVM_HUD_DUR_RES_BANNER_NAV_S      3.5
#define GVM_HUD_DUR_RES_BANNER_IDLE_S     8.0

// Wire enum values mirrored from common/source-output.h (GVMRoadAlertType).
// Static assertions in cmu-hud-relay.m guarantee these never drift.
enum {
    GVM_ALERT_TYPE_CAMERA_AI                = 1,
    GVM_ALERT_TYPE_REST_AREA                = 2,
    GVM_ALERT_TYPE_RESIDENTIAL_START        = 3,
    GVM_ALERT_TYPE_SPEED_LIMIT              = 4,
    GVM_ALERT_TYPE_NO_ENTRY                 = 5,
    GVM_ALERT_TYPE_NO_ENTRY_LEFT            = 6,
    GVM_ALERT_TYPE_NO_ENTRY_RIGHT           = 7,
    GVM_ALERT_TYPE_NO_LEFT                  = 8,
    GVM_ALERT_TYPE_NO_LEFT_RIGHT            = 9,
    GVM_ALERT_TYPE_NO_LEFT_UTURN            = 10,
    GVM_ALERT_TYPE_NO_RIGHT                 = 11,
    GVM_ALERT_TYPE_NO_RIGHT_UTURN           = 12,
    GVM_ALERT_TYPE_NO_UTURN_LEFT            = 13,
    GVM_ALERT_TYPE_NO_UTURN_RIGHT           = 14,
    GVM_ALERT_TYPE_NO_PASSING_START         = 15,
    GVM_ALERT_TYPE_NO_PASSING_END           = 16,
    GVM_ALERT_TYPE_PENALTY_CAMERA           = 17,
    GVM_ALERT_TYPE_RAILWAY                  = 18,
    GVM_ALERT_TYPE_RESIDENTIAL_END          = 19,
    GVM_ALERT_TYPE_RESTRICTION              = 20,
    GVM_ALERT_TYPE_MANDATORY_RIGHT          = 21,
    GVM_ALERT_TYPE_SLOW_DOWN                = 22,
    GVM_ALERT_TYPE_SPEED_CAMERA             = 23,
    GVM_ALERT_TYPE_STOP_LANE                = 24,
    GVM_ALERT_TYPE_MANDATORY_STRAIGHT       = 25,
    GVM_ALERT_TYPE_MANDATORY_STRAIGHT_LEFT  = 26,
    GVM_ALERT_TYPE_MANDATORY_STRAIGHT_RIGHT = 27,
    GVM_ALERT_TYPE_TOLL                     = 28,
    GVM_ALERT_TYPE_TOLL_ETC                 = 29,
    GVM_ALERT_TYPE_TRAFFIC_CAMERA           = 30,
    GVM_ALERT_TYPE_TUNNEL                   = 31,
    GVM_ALERT_TYPE_MANDATORY_LEFT_RIGHT     = 32,
    GVM_ALERT_TYPE_MANDATORY_LEFT           = 33,
    GVM_ALERT_TYPE_RED_LIGHT_CAMERA         = 34,
    GVM_ALERT_TYPE_ACCIDENT                 = 35,
    GVM_ALERT_TYPE_ACCIDENT_MINOR           = 36,
    GVM_ALERT_TYPE_BLOCKED_LANE             = 40,
    GVM_ALERT_TYPE_BUS_LANE_CAM             = 42,
    GVM_ALERT_TYPE_CLOSED_LANE_CONSTRUCTION = 43,
    GVM_ALERT_TYPE_CLOSED_LANE_CRASH        = 44,
    GVM_ALERT_TYPE_CLOSURE                  = 45,
    GVM_ALERT_TYPE_DANGEROUS_CURVES         = 47,
    GVM_ALERT_TYPE_DANGEROUS_INTERSECTION   = 48,
    GVM_ALERT_TYPE_DISTANCE_CAMERA          = 49,
    GVM_ALERT_TYPE_HAZARD                   = 53,
    GVM_ALERT_TYPE_HAZARD_CONSTRUCTION      = 56,
    GVM_ALERT_TYPE_HAZARD_OBJECT            = 57,
    GVM_ALERT_TYPE_HAZARD_POTHOLE           = 58,
    GVM_ALERT_TYPE_HAZARD_STOPPED           = 60,
    GVM_ALERT_TYPE_HAZARD_ON_ROAD           = 66,
    GVM_ALERT_TYPE_HOV_CAMERA               = 68,
    GVM_ALERT_TYPE_INTERSECTION             = 69,
    GVM_ALERT_TYPE_NARROW_BRIDGE            = 74,
    GVM_ALERT_TYPE_NOISE_CAMERA             = 75,
    GVM_ALERT_TYPE_PHONE_CAMERA             = 76,
    GVM_ALERT_TYPE_POLICE                   = 77,
    GVM_ALERT_TYPE_POLICE_MOBILE_CAMERA     = 78,
    GVM_ALERT_TYPE_RED_LIGHT_AND_SPEED_CAM  = 80,
    GVM_ALERT_TYPE_SCHOOL_ZONE              = 83,
    GVM_ALERT_TYPE_SEATBELT_CAMERA          = 84,
    GVM_ALERT_TYPE_SLIPPERY_ROAD            = 85,
    GVM_ALERT_TYPE_SPEED_BUMPS              = 86,
    GVM_ALERT_TYPE_STOP_SIGN_CAMERA         = 87,
    GVM_ALERT_TYPE_TOPES                    = 88
};

typedef enum {
    GVM_HUD_PHASE_NONE         = 0,
    GVM_HUD_PHASE_NAV          = 1,
    GVM_HUD_PHASE_ALERT0       = 2,
    GVM_HUD_PHASE_ALERT1       = 3,
    GVM_HUD_PHASE_CURRENT_ROAD = 4
} GVMHudPhase;

typedef struct {
    uint32_t type;
    uint32_t value;
    uint32_t dist;
    uint8_t  priority;
    uint8_t  isUrgent;
    uint8_t  isDirectionalArrow;
    char     label[GVM_HUD_MAX_TEXT_BYTES];
} GVMHudAlert;

typedef struct {
    uint16_t    navIcon;
    uint32_t    navDist;
    const char *navRoad;
    int         currentSpeedKmh;  // < 0 when unavailable
    uint32_t    currentLimitKmh;
    GVMHudAlert alerts[2];
    size_t      alertCount;
    const char *currentRoad;
} GVMHudSchedulerInput;

typedef struct {
    uint16_t    icon;
    uint32_t    dist;
    char        text[GVM_HUD_MAX_TEXT_BYTES];
    GVMHudPhase phase;
    int         turnLocked;
    int         longStretchActive;
} GVMHudSchedulerOutput;

typedef struct {
    int         turnLocked;
    int         longStretchActive;
    GVMHudPhase phase;
    double      phaseStartedAt;
    int         alertReflexActive;
    uint16_t    prevNavIcon;
    uint32_t    prevNavDist;
    char        prevNavRoad[GVM_HUD_MAX_TEXT_BYTES];
    uint64_t    prevPrimaryAlertKey;
} GVMHudSchedulerState;

// ── UTF-8 Helpers & 2-Byte Renderable Vietnamese Normalizer ────────────────

static inline size_t GVMHudUtf8CharLen(unsigned char lead) {
    if (lead < 0x80u) return 1u;
    if ((lead & 0xE0u) == 0xC0u) return 2u;
    if ((lead & 0xF0u) == 0xE0u) return 3u;
    if ((lead & 0xF8u) == 0xF0u) return 4u;
    return 1u;
}

static inline size_t GVMHudUtf8Decode(const char *s, size_t len, uint32_t *outCp) {
    if (!s || len == 0) { *outCp = 0; return 0; }
    unsigned char b0 = (unsigned char)s[0];
    if (b0 < 0x80u) { *outCp = b0; return 1u; }
    if ((b0 & 0xE0u) == 0xC0u && len >= 2u) {
        unsigned char b1 = (unsigned char)s[1];
        if ((b1 & 0xC0u) == 0x80u) {
            *outCp = ((uint32_t)(b0 & 0x1Fu) << 6) | (uint32_t)(b1 & 0x3Fu);
            return 2u;
        }
    } else if ((b0 & 0xF0u) == 0xE0u && len >= 3u) {
        unsigned char b1 = (unsigned char)s[1];
        unsigned char b2 = (unsigned char)s[2];
        if ((b1 & 0xC0u) == 0x80u && (b2 & 0xC0u) == 0x80u) {
            *outCp = ((uint32_t)(b0 & 0x0Fu) << 12) |
                     ((uint32_t)(b1 & 0x3Fu) << 6) |
                     (uint32_t)(b2 & 0x3Fu);
            return 3u;
        }
    } else if ((b0 & 0xF8u) == 0xF0u && len >= 4u) {
        unsigned char b1 = (unsigned char)s[1];
        unsigned char b2 = (unsigned char)s[2];
        unsigned char b3 = (unsigned char)s[3];
        if ((b1 & 0xC0u) == 0x80u && (b2 & 0xC0u) == 0x80u && (b3 & 0xC0u) == 0x80u) {
            *outCp = ((uint32_t)(b0 & 0x07u) << 18) |
                     ((uint32_t)(b1 & 0x3Fu) << 12) |
                     ((uint32_t)(b2 & 0x3Fu) << 6) |
                     (uint32_t)(b3 & 0x3Fu);
            return 4u;
        }
    }
    *outCp = b0;
    return 1u;
}

static inline size_t GVMHudUtf8Encode(uint32_t cp, char *out, size_t cap) {
    if (cp < 0x80u) {
        if (cap < 1u) return 0;
        out[0] = (char)cp;
        return 1u;
    }
    if (cp < 0x800u) {
        if (cap < 2u) return 0;
        out[0] = (char)(0xC0u | (cp >> 6));
        out[1] = (char)(0x80u | (cp & 0x3Fu));
        return 2u;
    }
    if (cp < 0x10000u) {
        if (cap < 3u) return 0;
        out[0] = (char)(0xE0u | (cp >> 12));
        out[1] = (char)(0x80u | ((cp >> 6) & 0x3Fu));
        out[2] = (char)(0x80u | (cp & 0x3Fu));
        return 3u;
    }
    if (cap < 4u) return 0;
    out[0] = (char)(0xF0u | (cp >> 18));
    out[1] = (char)(0x80u | ((cp >> 12) & 0x3Fu));
    out[2] = (char)(0x80u | ((cp >> 6) & 0x3Fu));
    out[3] = (char)(0x80u | (cp & 0x3Fu));
    return 4u;
}

static inline size_t GVMHudUtf8CodepointCount(const char *s, size_t byteLen) {
    size_t count = 0;
    size_t i = 0;
    while (i < byteLen && s[i] != '\0') {
        size_t step = GVMHudUtf8CharLen((unsigned char)s[i]);
        if (i + step > byteLen) break;
        i += step;
        count++;
    }
    return count;
}

// Map 3-byte Vietnamese vowels (U+1EA0..U+1EF9) to their 1- or 2-byte
// renderable base matching Mazda HUD font & carplay-nav-hook.m.
static inline uint32_t GVMHudRenderableBaseCP(uint32_t cp) {
    switch (cp) {
        case 0x1EA0: case 0x1EA2: return 'A';
        case 0x1EA4: case 0x1EA6: case 0x1EA8: case 0x1EAA: case 0x1EAC: return 0x00C2u; // Â
        case 0x1EAE: case 0x1EB0: case 0x1EB2: case 0x1EB4: case 0x1EB6: return 0x0102u; // Ă
        case 0x1EB8: case 0x1EBA: case 0x1EBC: return 'E';
        case 0x1EBE: case 0x1EC0: case 0x1EC2: case 0x1EC4: case 0x1EC6: return 0x00CAu; // Ê
        case 0x1EC8: case 0x1ECA: return 'I';
        case 0x1ECC: case 0x1ECE: return 'O';
        case 0x1ED0: case 0x1ED2: case 0x1ED4: case 0x1ED6: case 0x1ED8: return 0x00D4u; // Ô
        case 0x1EDA: case 0x1EDC: case 0x1EDE: case 0x1EE0: case 0x1EE2: return 0x01A0u; // Ơ
        case 0x1EE4: case 0x1EE6: return 'U';
        case 0x1EE8: case 0x1EEA: case 0x1EEC: case 0x1EEE: case 0x1EF0: return 0x01AFu; // Ư
        case 0x1EF2: case 0x1EF4: case 0x1EF6: case 0x1EF8: return 'Y';
        case 0x1EA1: case 0x1EA3: return 'a';
        case 0x1EA5: case 0x1EA7: case 0x1EA9: case 0x1EAB: case 0x1EAD: return 0x00E2u; // â
        case 0x1EAF: case 0x1EB1: case 0x1EB3: case 0x1EB5: case 0x1EB7: return 0x0103u; // ă
        case 0x1EB9: case 0x1EBB: case 0x1EBD: return 'e';
        case 0x1EBF: case 0x1EC1: case 0x1EC3: case 0x1EC5: case 0x1EC7: return 0x00EAu; // ê
        case 0x1EC9: case 0x1ECB: return 'i';
        case 0x1ECD: case 0x1ECF: return 'o';
        case 0x1ED1: case 0x1ED3: case 0x1ED5: case 0x1ED7: case 0x1ED9: return 0x00F4u; // ô
        case 0x1EDB: case 0x1EDD: case 0x1EDF: case 0x1EE1: case 0x1EE3: return 0x01A1u; // ơ
        case 0x1EE5: case 0x1EE7: return 'u';
        case 0x1EE9: case 0x1EEB: case 0x1EED: case 0x1EEF: case 0x1EF1: return 0x01B0u; // ư
        case 0x1EF3: case 0x1EF5: case 0x1EF7: case 0x1EF9: return 'y';
        default: return cp;
    }
}

static inline size_t GVMHudNormalizeVietnameseUTF8(const char *src, char *out, size_t outCap) {
    if (!out || outCap == 0) return 0;
    out[0] = '\0';
    if (!src || !src[0]) return 0;

    size_t srcLen = strlen(src);
    size_t i = 0;
    size_t outLen = 0;
    int prevSpace = 1;

    while (i < srcLen) {
        uint32_t cp = 0;
        size_t step = GVMHudUtf8Decode(src + i, srcLen - i, &cp);
        if (step == 0) break;
        i += step;

        if (cp == 0xFFFCu || cp == 0xFEFFu || cp == 0x200Bu) {
            continue;
        }
        if (cp == '\r' || cp == '\n' || cp == '\t' || cp == ' ') {
            if (!prevSpace && outLen + 1u < outCap) {
                out[outLen++] = ' ';
                prevSpace = 1;
            }
            continue;
        }
        // Skip combining diacritical marks (U+0300..U+036F) left by NFD inputs.
        if (cp >= 0x0300u && cp <= 0x036Fu) {
            continue;
        }
        cp = GVMHudRenderableBaseCP(cp);
        char enc[4];
        size_t encLen = GVMHudUtf8Encode(cp, enc, sizeof(enc));
        if (encLen == 0 || outLen + encLen >= outCap) break;
        memcpy(out + outLen, enc, encLen);
        outLen += encLen;
        prevSpace = 0;
    }
    while (outLen > 0 && out[outLen - 1] == ' ') outLen--;
    out[outLen] = '\0';
    return outLen;
}

// Fold ASCII + Vietnamese UTF-8 to lowercase ASCII for garbage-string checks.
static inline char GVMHudFoldToAsciiLower(uint32_t cp) {
    if (cp >= 'A' && cp <= 'Z') return (char)(cp + ('a' - 'A'));
    if (cp < 0x80u) return (char)cp;
    cp = GVMHudRenderableBaseCP(cp);
    switch (cp) {
        case 0x00C0: case 0x00C1: case 0x00C2: case 0x00C3: case 0x0102:
        case 0x00E0: case 0x00E1: case 0x00E2: case 0x00E3: case 0x0103: return 'a';
        case 0x0110: case 0x0111: return 'd';
        case 0x00C8: case 0x00C9: case 0x00CA:
        case 0x00E8: case 0x00E9: case 0x00EA: return 'e';
        case 0x00CC: case 0x00CD: case 0x0128:
        case 0x00EC: case 0x00ED: case 0x0129: return 'i';
        case 0x00D2: case 0x00D3: case 0x00D4: case 0x00D5: case 0x01A0:
        case 0x00F2: case 0x00F3: case 0x00F4: case 0x00F5: case 0x01A1: return 'o';
        case 0x00D9: case 0x00DA: case 0x0168: case 0x01AF:
        case 0x00F9: case 0x00FA: case 0x0169: case 0x01B0: return 'u';
        case 0x00DD: case 0x00FD: return 'y';
        default: return ' ';
    }
}

static inline int GVMHudIsGarbageRoadName(const char *road) {
    if (!road || !road[0]) return 1;
    char folded[128];
    size_t len = strlen(road);
    size_t i = 0, out = 0;
    int prevSpace = 1;
    int hasAlnum = 0;
    while (i < len && out + 1u < sizeof(folded)) {
        uint32_t cp = 0;
        size_t step = GVMHudUtf8Decode(road + i, len - i, &cp);
        if (step == 0) break;
        i += step;
        if (cp >= 0x0300u && cp <= 0x036Fu) continue;
        char c = GVMHudFoldToAsciiLower(cp);
        if (c == '\r' || c == '\n' || c == '\t' || c == ' ') {
            if (!prevSpace) { folded[out++] = ' '; prevSpace = 1; }
        } else {
            folded[out++] = c;
            prevSpace = 0;
            if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) hasAlnum = 1;
        }
    }
    while (out > 0 && folded[out - 1] == ' ') out--;
    folded[out] = '\0';

    if (out == 0 || !hasAlnum) return 1;

    static const char *const kExactGarbage[] = {
        "n/a", "na", "null", "none", "nil", "unknown",
        "unnamed", "unnamed road", "duong chua dat ten", "chua dat ten",
        "khong xac dinh", "dang kiem tra quyen", "dang tai",
        "dang dinh vi", "loading"
    };
    for (size_t k = 0; k < sizeof(kExactGarbage) / sizeof(kExactGarbage[0]); k++) {
        if (strcmp(folded, kExactGarbage[k]) == 0) return 1;
    }
    if (strstr(folded, "chua dat ten") != NULL) return 1;
    if (strstr(folded, "kiem tra quyen") != NULL) return 1;
    return 0;
}

// ── Smart 21-Char Road & Alert Text Fitter ─────────────────────────────────

static inline int GVMHudIsTrimPunct(char c) {
    return c == ' ' || c == '/' || c == '-' || c == ',' || c == ';' || c == ':' || c == '(';
}

static inline size_t GVMHudFitTextUTF8(const char *src, size_t maxChars, int allowHardCut,
                                       char *out, size_t outCap) {
    if (!out || outCap == 0) return 0;
    out[0] = '\0';
    if (!src || maxChars == 0) return 0;

    char norm[256];
    size_t normLen = GVMHudNormalizeVietnameseUTF8(src, norm, sizeof(norm));
    if (normLen == 0) return 0;

    char workBuf[256];
    memcpy(workBuf, norm, normLen + 1u);
    const char *work = workBuf;
    size_t workLen = normLen;
    size_t cpLen = GVMHudUtf8CodepointCount(work, workLen);

    // Step 1 (only if > maxChars): Smart Vietnamese prefix abbreviation.
    if (cpLen > maxChars) {
        typedef struct { const char *prefix; const char *replacement; } GVMPrefixRule;
        static const GVMPrefixRule kPrefixRules[] = {
            // Drop redundant leading "Đường " / "Duong " / "Đ. " / "D. "
            { "\xC4\x90\xC6\xB0\xC6\xA1ng ", "" },       // Đương 
            { "\xC4\x91\xC6\xB0\xC6\xA1ng ", "" },       // đương 
            { "Duong ", "" },
            { "duong ", "" },
            { "\xC4\x90. ", "" },                         // Đ. 
            { "\xC4\x91. ", "" },                         // đ. 
            { "D. ", "" },
            { "d. ", "" },
            // Quốc lộ -> QL
            { "Qu\xC3\xB4" "c l\xC3\xB4 ", "QL " },         // Quôc lô 
            { "qu\xC3\xB4" "c l\xC3\xB4 ", "QL " },         // quôc lô 
            { "Quoc lo ", "QL " },
            { "quoc lo ", "QL " },
            // Đại lộ -> ĐL (the HUD rendering of ộ is ô, not o)
            { "Đai lô ", "ĐL " },
            { "đai lô ", "ĐL " },
            { "\xC4\x90" "ai lo ", "\xC4\x90L " },   // Đại lộ
            { "\xC4\x91" "ai lo ", "\xC4\x90L " },
            { "Dai lo ", "\xC4\x90L " },
            { "dai lo ", "\xC4\x90L " },
            // Cao tốc -> CT
            { "Cao t\xC3\xB4" "c ", "CT " },                // Cao tôc 
            { "cao t\xC3\xB4" "c ", "CT " },                // cao tôc 
            { "Cao toc ", "CT " },
            { "cao toc ", "CT " },
            // Tỉnh lộ -> TL
            { "Tinh l\xC3\xB4 ", "TL " },                // Tinh lô 
            { "tinh l\xC3\xB4 ", "TL " },                // tinh lô 
            { "Tinh lo ", "TL " },
            { "tinh lo ", "TL " }
        };
        for (size_t i = 0; i < sizeof(kPrefixRules) / sizeof(kPrefixRules[0]); i++) {
            size_t pLen = strlen(kPrefixRules[i].prefix);
            if (workLen > pLen && memcmp(work, kPrefixRules[i].prefix, pLen) == 0) {
                const char *rest = work + pLen;
                size_t restLen = workLen - pLen;
                while (restLen > 0 && *rest == ' ') { rest++; restLen--; }
                if (restLen > 0) {
                    char replaced[256];
                    size_t repLen = strlen(kPrefixRules[i].replacement);
                    if (repLen + restLen < sizeof(replaced)) {
                        memcpy(replaced, kPrefixRules[i].replacement, repLen);
                        memcpy(replaced + repLen, rest, restLen);
                        replaced[repLen + restLen] = '\0';
                        memcpy(workBuf, replaced, repLen + restLen + 1u);
                        work = workBuf;
                        workLen = repLen + restLen;
                        cpLen = GVMHudUtf8CodepointCount(work, workLen);
                    }
                }
                break;
            }
        }
    }

    // Step 2 (if still > maxChars): keep primary route before " / " or " - ".
    if (cpLen > maxChars) {
        const char *slashSep = strstr(work, " / ");
        const char *dashSep = strstr(work, " - ");
        const char *sep = NULL;
        if (slashSep && dashSep) sep = (slashSep < dashSep) ? slashSep : dashSep;
        else sep = slashSep ? slashSep : dashSep;
        if (sep && (size_t)(sep - work) >= 2u) {
            workLen = (size_t)(sep - work);
            while (workLen > 0 && GVMHudIsTrimPunct(work[workLen - 1])) workLen--;
            cpLen = GVMHudUtf8CodepointCount(work, workLen);
        }
    }

    if (cpLen <= maxChars && workLen < outCap) {
        memcpy(out, work, workLen);
        out[workLen] = '\0';
        return workLen;
    }

    // Step 3: word-boundary truncation <= maxChars (hard-cut only if single long token).
    size_t pos = 0;
    size_t chars = 0;
    size_t lastSpaceByte = 0;
    size_t lastHardByte = 0;
    while (pos < workLen) {
        if (work[pos] == ' ' && pos > 0 && chars <= maxChars) {
            lastSpaceByte = pos;
        }
        size_t step = GVMHudUtf8CharLen((unsigned char)work[pos]);
        if (pos + step > workLen) break;
        if (chars + 1u > maxChars || pos + step >= outCap) break;
        pos += step;
        chars++;
        lastHardByte = pos;
    }

    size_t cutByte = 0;
    if (lastSpaceByte > 0) {
        cutByte = lastSpaceByte;
        while (cutByte > 0 && GVMHudIsTrimPunct(work[cutByte - 1])) cutByte--;
    }
    if (cutByte == 0) {
        if (!allowHardCut) return 0;
        cutByte = lastHardByte;
        while (cutByte > 0 && GVMHudIsTrimPunct(work[cutByte - 1])) cutByte--;
    }
    if (cutByte == 0) return 0;
    memcpy(out, work, cutByte);
    out[cutByte] = '\0';
    return cutByte;
}

// ── Alert Priority Classification & 2-Byte-Safe Vietnamese Labels ──────────

// Both transient HUD slots use the same road renderer. The caller supplies NFC.
// Only drop detached placeholders; a missing letter inside a name cannot be recovered.
static inline void GVMHudFitRoad(const char *src, char out[GVM_HUD_MAX_TEXT_BYTES]) {
    char cleaned[256];
    out[0]=0;
    if (!GVMHudNormalizeVietnameseUTF8(src,cleaned,sizeof(cleaned))) return;
    const char *p=cleaned;
    while (!strncmp(p,"? ",2)) p+=2;
    if (!strncmp(p,"d. ",3) || !strncmp(p,"D. ",3)) p+=3;
    else if (!strncmp(p,"Đ. ",4) || !strncmp(p,"đ. ",4)) p+=4;
    if (strchr(p,'?') || strstr(p,"�") || GVMHudIsGarbageRoadName(p)) return;
    GVMHudFitTextUTF8(p,GVM_HUD_MAX_DISPLAY_CHARS,1,out,GVM_HUD_MAX_TEXT_BYTES);
    if (GVMHudIsGarbageRoadName(out)) out[0]=0;
}

static inline int GVMHudClassifyAlert(uint32_t alertType,
                                      uint32_t value,
                                      uint32_t distMeters,
                                      uint32_t currentLimitKmh,
                                      int navigating,
                                      GVMHudAlert *out) {
    if (!out) return 0;
    memset(out, 0, sizeof(*out));
    if (distMeters > GVM_AHEAD_WARNING_DISTANCE_METERS) return 0;

    const char *label = NULL;
    uint8_t priority = 0;
    uint8_t isUrgent = 0;
    uint8_t isDir = 0;
    char dynamicLabel[GVM_HUD_MAX_TEXT_BYTES];
    dynamicLabel[0] = '\0';

    switch (alertType) {
        // Tier 1: Speed reduction ahead (strictly lower than current limit).
        case GVM_ALERT_TYPE_SPEED_LIMIT:
            if (currentLimitKmh < 5u || value < 5u || value > 140u ||
                value >= currentLimitKmh || distMeters == 0u) {
                return 0;
            }
            snprintf(dynamicLabel, sizeof(dynamicLabel), "Max %u km/h", (unsigned int)value);
            label = dynamicLabel;
            priority = 10u;
            isUrgent = 1u;
            break;

        // Tier 2: Cameras (urgent when close <= 200 m).
        case GVM_ALERT_TYPE_PENALTY_CAMERA:
            label = "Camera phat ngu\xC3\xB4i"; priority = 20u; isUrgent = 1u; break;
        case GVM_ALERT_TYPE_SPEED_CAMERA:
            label = "Camera t\xC3\xB4" "c \xC4\x91\xC3\xB4"; priority = 20u; isUrgent = 1u; break;
        case GVM_ALERT_TYPE_CAMERA_AI:
            label = "Camera AI"; priority = 20u; isUrgent = 1u; break;
        case GVM_ALERT_TYPE_RED_LIGHT_CAMERA:
            label = "Camera \xC4\x91\xC3\xA8n \xC4\x91o"; priority = 20u; isUrgent = 1u; break;
        case GVM_ALERT_TYPE_RED_LIGHT_AND_SPEED_CAM:
            label = "Cam \xC4\x91\xC3\xA8n \xC4\x91o & t\xC3\xB4" "c \xC4\x91\xC3\xB4"; priority = 20u; isUrgent = 1u; break;
        case GVM_ALERT_TYPE_TRAFFIC_CAMERA:
            label = "Camera giao th\xC3\xB4ng"; priority = 20u; isUrgent = 1u; break;
        case GVM_ALERT_TYPE_POLICE:
        case GVM_ALERT_TYPE_POLICE_MOBILE_CAMERA:
            label = "Camera CSGT"; priority = 20u; isUrgent = 1u; break;
        case GVM_ALERT_TYPE_BUS_LANE_CAM:
        case GVM_ALERT_TYPE_HOV_CAMERA:
            label = "Camera l\xC3\xA0" "n xe"; priority = 20u; isUrgent = 1u; break;
        case GVM_ALERT_TYPE_DISTANCE_CAMERA:
        case GVM_ALERT_TYPE_NOISE_CAMERA:
        case GVM_ALERT_TYPE_PHONE_CAMERA:
        case GVM_ALERT_TYPE_SEATBELT_CAMERA:
        case GVM_ALERT_TYPE_STOP_SIGN_CAMERA:
            label = "Camera gi\xC3\xA1m s\xC3\xA1t"; priority = 20u; isUrgent = 1u; break;

        // Tier 3: Residential zones & No-passing.
        case GVM_ALERT_TYPE_RESIDENTIAL_START:
            label = "Vào khu dân cư"; priority = 30u; break;
        case GVM_ALERT_TYPE_RESIDENTIAL_END:
            label = "Ra khu dân cư"; priority = 30u; break;
        case GVM_ALERT_TYPE_NO_PASSING_START:
            label = "C\xC3\xA2m v\xC6\xB0\xC6\xA1t"; priority = 30u; break;
        case GVM_ALERT_TYPE_NO_PASSING_END:
            label = "H\xC3\xAAt c\xC3\xA2m v\xC6\xB0\xC6\xA1t"; priority = 30u; break;

        // Tier 4: Road hazards, infrastructure, tolls, prohibitions.
        case GVM_ALERT_TYPE_RAILWAY:
            label = "\xC4\x90\xC6\xB0\xC6\xA1ng s\xC4\x83t"; priority = 40u; break;
        case GVM_ALERT_TYPE_TUNNEL:
            label = "H\xC3\xA2m \xC4\x91\xC6\xB0\xC6\xA1ng b\xC3\xB4"; priority = 40u; break;
        case GVM_ALERT_TYPE_TOLL:
            label = "Tram thu ph\xC3\xAD"; priority = 40u; break;
        case GVM_ALERT_TYPE_TOLL_ETC:
            label = "Tram thu ph\xC3\xAD ETC"; priority = 40u; break;
        case GVM_ALERT_TYPE_SLOW_DOWN:
            label = "Giam t\xC3\xB4" "c \xC4\x91\xC3\xB4"; priority = 40u; break;
        case GVM_ALERT_TYPE_NO_ENTRY:
            label = "\xC4\x90\xC6\xB0\xC6\xA1ng c\xC3\xA2m"; priority = 40u; break;
        case GVM_ALERT_TYPE_NO_ENTRY_LEFT:
            label = "C\xC3\xA2m v\xC3\xA0o b\xC3\xAAn tr\xC3\xA1i"; priority = 40u; break;
        case GVM_ALERT_TYPE_NO_ENTRY_RIGHT:
            label = "C\xC3\xA2m v\xC3\xA0o b\xC3\xAAn phai"; priority = 40u; break;
        case GVM_ALERT_TYPE_NO_LEFT:
            label = "C\xC3\xA2m re tr\xC3\xA1i"; priority = 40u; break;
        case GVM_ALERT_TYPE_NO_RIGHT:
            label = "C\xC3\xA2m re phai"; priority = 40u; break;
        case GVM_ALERT_TYPE_NO_LEFT_RIGHT:
            label = "C\xC3\xA2m re tr\xC3\xA1i phai"; priority = 40u; break;
        case GVM_ALERT_TYPE_NO_LEFT_UTURN:
        case GVM_ALERT_TYPE_NO_RIGHT_UTURN:
            label = "C\xC3\xA2m re & quay \xC4\x91\xC3\xA2u"; priority = 40u; break;
        case GVM_ALERT_TYPE_NO_UTURN_LEFT:
        case GVM_ALERT_TYPE_NO_UTURN_RIGHT:
            label = "C\xC3\xA2m quay \xC4\x91\xC3\xA2u"; priority = 40u; break;
        case GVM_ALERT_TYPE_RESTRICTION:
            label = "\xC4\x90oan \xC4\x91\xC6\xB0\xC6\xA1ng c\xC3\xA2m"; priority = 40u; break;
        case GVM_ALERT_TYPE_STOP_LANE:
            label = "L\xC3\xA0" "n d\xC6\xB0ng kh\xC3\xA2n c\xC3\xA2p"; priority = 40u; break;
        case GVM_ALERT_TYPE_REST_AREA:
            label = "Tram d\xC6\xB0ng nghi"; priority = 40u; break;
        case GVM_ALERT_TYPE_SCHOOL_ZONE:
            label = "Trường học"; priority = 40u; break;
        case GVM_ALERT_TYPE_DANGEROUS_CURVES:
            label = "Kh\xC3\xBA" "c cua nguy hi\xC3\xAAm"; priority = 40u; break;
        case GVM_ALERT_TYPE_DANGEROUS_INTERSECTION:
        case GVM_ALERT_TYPE_INTERSECTION:
            label = "Giao l\xC3\xB4 nguy hi\xC3\xAAm"; priority = 40u; break;
        case GVM_ALERT_TYPE_NARROW_BRIDGE:
            label = "C\xC3\xA2u hep"; priority = 40u; break;
        case GVM_ALERT_TYPE_SLIPPERY_ROAD:
            label = "\xC4\x90\xC6\xB0\xC6\xA1ng tr\xC6\xA1n tr\xC6\xB0\xC6\xA1t"; priority = 40u; break;
        case GVM_ALERT_TYPE_SPEED_BUMPS:
        case GVM_ALERT_TYPE_TOPES:
            label = "G\xC6\xA1 giam t\xC3\xB4" "c"; priority = 40u; break;
        case GVM_ALERT_TYPE_ACCIDENT:
        case GVM_ALERT_TYPE_ACCIDENT_MINOR:
            label = "Tai nạn phía trước"; priority = 40u; break;
        case GVM_ALERT_TYPE_HAZARD_CONSTRUCTION:
        case GVM_ALERT_TYPE_CLOSED_LANE_CONSTRUCTION:
            label = "C\xC3\xB4ng tr\xC6\xB0\xC6\xA1ng"; priority = 40u; break;
        case GVM_ALERT_TYPE_CLOSURE:
        case GVM_ALERT_TYPE_BLOCKED_LANE:
        case GVM_ALERT_TYPE_CLOSED_LANE_CRASH:
            label = "Tắc / Chặn làn"; priority = 40u; break;
        case GVM_ALERT_TYPE_HAZARD:
        case GVM_ALERT_TYPE_HAZARD_ON_ROAD:
        case GVM_ALERT_TYPE_HAZARD_OBJECT:
        case GVM_ALERT_TYPE_HAZARD_POTHOLE:
        case GVM_ALERT_TYPE_HAZARD_STOPPED:
            label = "Ch\xC6\xB0\xC6\xA1ng ngai v\xC3\xA2t"; priority = 40u; break;

        // Tier 5: Directional mandatory arrows — hidden during Google navigation.
        case GVM_ALERT_TYPE_MANDATORY_STRAIGHT:
            label = "Chi \xC4\x91i th\xC4\x83ng"; priority = 50u; isDir = 1u; break;
        case GVM_ALERT_TYPE_MANDATORY_LEFT:
            label = "Chi re tr\xC3\xA1i"; priority = 50u; isDir = 1u; break;
        case GVM_ALERT_TYPE_MANDATORY_RIGHT:
            label = "Chi re phai"; priority = 50u; isDir = 1u; break;
        case GVM_ALERT_TYPE_MANDATORY_STRAIGHT_LEFT:
            label = "\xC4\x90i th\xC4\x83ng & re tr\xC3\xA1i"; priority = 50u; isDir = 1u; break;
        case GVM_ALERT_TYPE_MANDATORY_STRAIGHT_RIGHT:
            label = "\xC4\x90i th\xC4\x83ng & re phai"; priority = 50u; isDir = 1u; break;
        case GVM_ALERT_TYPE_MANDATORY_LEFT_RIGHT:
            label = "Chi re tr\xC3\xA1i / phai"; priority = 50u; isDir = 1u; break;

        default:
            return 0;
    }

    if (isDir && navigating) return 0;

    out->type = alertType;
    out->value = value;
    out->dist = distMeters;
    out->priority = priority;
    out->isUrgent = isUrgent;
    out->isDirectionalArrow = isDir;
    GVMHudFitTextUTF8(label, GVM_HUD_MAX_DISPLAY_CHARS, 1, out->label, sizeof(out->label));
    return out->label[0] != '\0';
}

static inline int GVMHudAlertCompare(const GVMHudAlert *a, const GVMHudAlert *b) {
    if (a->priority != b->priority) return (a->priority < b->priority) ? -1 : 1;
    if (a->dist != b->dist) return (a->dist < b->dist) ? -1 : 1;
    if (a->type != b->type) return (a->type < b->type) ? -1 : 1;
    if (a->value != b->value) return (a->value < b->value) ? -1 : 1;
    return 0;
}

static inline void GVMHudInsertAlertCandidate(GVMHudAlert list[2], size_t *count,
                                              const GVMHudAlert *cand) {
    if (!list || !count || !cand || cand->label[0] == '\0') return;
    // Deduplicate identical (type, value): keep the closer distance.
    for (size_t i = 0; i < *count; i++) {
        if (list[i].type == cand->type && list[i].value == cand->value) {
            if (cand->dist < list[i].dist) {
                list[i] = *cand;
                if (*count == 2u && GVMHudAlertCompare(&list[1], &list[0]) < 0) {
                    GVMHudAlert tmp = list[0]; list[0] = list[1]; list[1] = tmp;
                }
            }
            return;
        }
    }
    if (*count == 0u) {
        list[0] = *cand;
        *count = 1u;
    } else if (*count == 1u) {
        if (GVMHudAlertCompare(cand, &list[0]) < 0) {
            list[1] = list[0];
            list[0] = *cand;
        } else {
            list[1] = *cand;
        }
        *count = 2u;
    } else {
        if (GVMHudAlertCompare(cand, &list[0]) < 0) {
            list[1] = list[0];
            list[0] = *cand;
        } else if (GVMHudAlertCompare(cand, &list[1]) < 0) {
            list[1] = *cand;
        }
    }
}

// ── Speed-Adaptive Turn-Lock & 4-Tier Scheduler State Machine ──────────────

static inline void GVMHudSchedulerReset(GVMHudSchedulerState *st) {
    if (!st) return;
    memset(st, 0, sizeof(*st));
}

static inline void GVMHudTurnLockThresholds(int speedKmh, uint32_t *enterM, uint32_t *exitM) {
    if (speedKmh < 0 || speedKmh <= GVM_HUD_SPEED_CITY_MAX_KMH) {
        *enterM = GVM_HUD_LOCK_CITY_ENTER_M;
        *exitM  = GVM_HUD_LOCK_CITY_EXIT_M;
    } else if (speedKmh <= GVM_HUD_SPEED_HIGHWAY_MAX_KMH) {
        *enterM = GVM_HUD_LOCK_HIGHWAY_ENTER_M;
        *exitM  = GVM_HUD_LOCK_HIGHWAY_EXIT_M;
    } else {
        *enterM = GVM_HUD_LOCK_EXPRESS_ENTER_M;
        *exitM  = GVM_HUD_LOCK_EXPRESS_EXIT_M;
    }
}

static inline uint64_t GVMHudAlertIdentityKey(const GVMHudAlert *a) {
    if (!a || a->type == 0u) return 0ULL;
    return ((uint64_t)a->type << 32) | (uint64_t)a->value | (1ULL << 63);
}

static inline void GVMHudSchedulerStep(GVMHudSchedulerState *st,
                                       const GVMHudSchedulerInput *in,
                                       double now,
                                       GVMHudSchedulerOutput *out) {
    if (!st || !in || !out) return;
    memset(out, 0, sizeof(*out));

    if (st->phaseStartedAt <= 0.0 || now < st->phaseStartedAt) {
        st->phaseStartedAt = now;
    }

    const int navActive = (in->navIcon > GVM_HUD_ICON_NONE);
    const int actionableTurn = (in->navIcon >= 2u);

    char fittedNavRoad[GVM_HUD_MAX_TEXT_BYTES];
    fittedNavRoad[0] = '\0';
    if (navActive && in->navRoad && in->navRoad[0]) {
        GVMHudFitRoad(in->navRoad, fittedNavRoad);
    }

    char fittedCurrentRoad[GVM_HUD_MAX_TEXT_BYTES];
    GVMHudFitRoad(in->currentRoad, fittedCurrentRoad);
    const int hasCurrentRoad = (fittedCurrentRoad[0] != '\0');

    const size_t alertCount = (in->alertCount > 2u) ? 2u : in->alertCount;
    const uint64_t primaryAlertKey = (alertCount > 0u) ? GVMHudAlertIdentityKey(&in->alerts[0]) : 0ULL;

    // Detect new Google Maps maneuver step (icon/road changed or distance jumped up > 150 m).
    int navStepChanged = 0;
    if (navActive) {
        if (st->prevNavIcon == 0u ||
            st->prevNavIcon != in->navIcon ||
            strcmp(st->prevNavRoad, fittedNavRoad) != 0 ||
            in->navDist > st->prevNavDist + 150u) {
            navStepChanged = 1;
        }
    }

    // Detect newly appeared primary VietMap alert.
    int alertAppeared = (primaryAlertKey != 0ULL && primaryAlertKey != st->prevPrimaryAlertKey);

    // Update speed-adaptive turn-lock hysteresis (never lock on Straight icon 1).
    if (!actionableTurn) {
        st->turnLocked = 0;
    } else {
        uint32_t lockEnter = 0, lockExit = 0;
        GVMHudTurnLockThresholds(in->currentSpeedKmh, &lockEnter, &lockExit);
        if (st->turnLocked) {
            if (in->navDist > lockExit) st->turnLocked = 0;
        } else {
            if (in->navDist <= lockEnter) st->turnLocked = 1;
        }
    }

    // Update Kiểu B long-stretch cruise hysteresis (>= 1000 m enter, < 800 m exit).
    if (!navActive || st->turnLocked || alertCount > 0u || !hasCurrentRoad) {
        st->longStretchActive = 0;
    } else if (st->longStretchActive) {
        if (in->navDist < GVM_HUD_CRUISE_EXIT_M) st->longStretchActive = 0;
    } else {
        if (in->navDist >= GVM_HUD_CRUISE_ENTER_M) st->longStretchActive = 1;
    }

    // ── TIER 1: Actionable turn locked — solid Google Maps maneuver ────────
    if (navActive && st->turnLocked) {
        st->phase = GVM_HUD_PHASE_NAV;
        st->phaseStartedAt = now;
        st->alertReflexActive = 0;
        out->icon = in->navIcon;
        out->dist = in->navDist;
        snprintf(out->text, sizeof(out->text), "%s", fittedNavRoad);
    }
    // ── TIER 2: Navigating + VietMap alert(s) outside lock — alternate ─────
    else if (navActive && alertCount > 0u) {
        const GVMHudAlert *a0 = &in->alerts[0];
        const int closeUrgent = (a0->isUrgent != 0u) &&
                                (a0->dist > 0u && a0->dist <= GVM_HUD_CLOSE_URGENT_DIST_M) &&
                                (!actionableTurn || in->navDist > GVM_HUD_CLOSE_URGENT_NAV_M);

        if (navStepChanged && !alertAppeared) {
            st->phase = GVM_HUD_PHASE_NAV;
            st->phaseStartedAt = now;
            st->alertReflexActive = 0;
        } else if (alertAppeared && !(navStepChanged && actionableTurn)) {
            // Reflex flash: immediately show newly arrived VietMap alert for 2.5 s.
            st->phase = GVM_HUD_PHASE_ALERT0;
            st->phaseStartedAt = now;
            st->alertReflexActive = 1;
        } else if (navStepChanged && alertAppeared && actionableTurn) {
            // Simultaneous new turn + new alert: show new turn first, keep reflex queued.
            st->phase = GVM_HUD_PHASE_NAV;
            st->phaseStartedAt = now;
            st->alertReflexActive = 1;
        } else if (st->phase != GVM_HUD_PHASE_NAV && st->phase != GVM_HUD_PHASE_ALERT0) {
            st->phase = GVM_HUD_PHASE_ALERT0;
            st->phaseStartedAt = now;
            st->alertReflexActive = 1;
        } else {
            double elapsed = now - st->phaseStartedAt;
            if (st->phase == GVM_HUD_PHASE_NAV) {
                double navDur = closeUrgent ? GVM_HUD_DUR_CLOSE_URGENT_NAV_S : GVM_HUD_DUR_NAV_WITH_ALERT_S;
                if (elapsed >= navDur) {
                    st->phase = GVM_HUD_PHASE_ALERT0;
                    st->phaseStartedAt = now;
                }
            } else {
                double alertDur = st->alertReflexActive
                    ? GVM_HUD_DUR_ALERT_REFLEX_S
                    : (closeUrgent ? GVM_HUD_DUR_CLOSE_URGENT_ALERT_S : GVM_HUD_DUR_ALERT_NORMAL_S);
                if (elapsed >= alertDur) {
                    st->phase = GVM_HUD_PHASE_NAV;
                    st->phaseStartedAt = now;
                    st->alertReflexActive = 0;
                }
            }
        }

        if (st->phase == GVM_HUD_PHASE_ALERT0) {
            out->icon = GVM_HUD_ICON_VIETMAP_ALERT;
            out->dist = a0->dist;
            snprintf(out->text, sizeof(out->text), "%s", a0->label);
        } else {
            out->icon = in->navIcon;
            out->dist = in->navDist;
            snprintf(out->text, sizeof(out->text), "%s", fittedNavRoad);
        }
    }
    // ── TIER 3A: Navigating only (no alerts) — solid or Kiểu B cruise ──────
    else if (navActive) {
        st->alertReflexActive = 0;
        if (st->longStretchActive) {
            if (navStepChanged ||
                (st->phase != GVM_HUD_PHASE_NAV && st->phase != GVM_HUD_PHASE_CURRENT_ROAD)) {
                st->phase = GVM_HUD_PHASE_NAV;
                st->phaseStartedAt = now;
            } else {
                double elapsed = now - st->phaseStartedAt;
                if (st->phase == GVM_HUD_PHASE_NAV) {
                    if (elapsed >= GVM_HUD_DUR_CRUISE_NAV_S) {
                        st->phase = GVM_HUD_PHASE_CURRENT_ROAD;
                        st->phaseStartedAt = now;
                    }
                } else {
                    if (elapsed >= GVM_HUD_DUR_CRUISE_ROAD_S) {
                        st->phase = GVM_HUD_PHASE_NAV;
                        st->phaseStartedAt = now;
                    }
                }
            }
        } else {
            st->phase = GVM_HUD_PHASE_NAV;
            st->phaseStartedAt = now;
        }

        if (st->phase == GVM_HUD_PHASE_CURRENT_ROAD && hasCurrentRoad) {
            out->icon = GVM_HUD_ICON_CURRENT_ROAD;
            out->dist = 0u;
            snprintf(out->text, sizeof(out->text), "%s", fittedCurrentRoad);
        } else {
            st->phase = GVM_HUD_PHASE_NAV;
            out->icon = in->navIcon;
            out->dist = in->navDist;
            snprintf(out->text, sizeof(out->text), "%s", fittedNavRoad);
        }
    }
    // ── TIER 3B: Free-drive + VietMap alert(s) — hold solid or 2.5s ↔ 2.5s ─
    else if (alertCount > 0u) {
        st->alertReflexActive = 0;
        if (alertCount == 1u) {
            // On a long approach make room for a confirmed current road. Inside
            // 200 m keep the warning uninterrupted; do not invent a distance.
            int alternate=hasCurrentRoad && in->alerts[0].dist>GVM_HUD_CLOSE_URGENT_DIST_M;
            if (!alternate || alertAppeared || st->prevNavIcon ||
                (st->phase!=GVM_HUD_PHASE_ALERT0 && st->phase!=GVM_HUD_PHASE_CURRENT_ROAD)) {
                st->phase=GVM_HUD_PHASE_ALERT0;
                st->phaseStartedAt=now;
            } else if (now-st->phaseStartedAt>=GVM_HUD_DUR_TWO_ALERTS_S) {
                st->phase=(st->phase==GVM_HUD_PHASE_ALERT0) ? GVM_HUD_PHASE_CURRENT_ROAD : GVM_HUD_PHASE_ALERT0;
                st->phaseStartedAt=now;
            }
        } else {
            if (alertAppeared ||
                (st->phase != GVM_HUD_PHASE_ALERT0 && st->phase != GVM_HUD_PHASE_ALERT1)) {
                st->phase = GVM_HUD_PHASE_ALERT0;
                st->phaseStartedAt = now;
            } else if (now - st->phaseStartedAt >= GVM_HUD_DUR_TWO_ALERTS_S) {
                st->phase = (st->phase == GVM_HUD_PHASE_ALERT0)
                    ? GVM_HUD_PHASE_ALERT1 : GVM_HUD_PHASE_ALERT0;
                st->phaseStartedAt = now;
            }
        }

        if (st->phase==GVM_HUD_PHASE_CURRENT_ROAD) {
            out->icon=GVM_HUD_ICON_CURRENT_ROAD;
            snprintf(out->text,sizeof(out->text),"%s",fittedCurrentRoad);
        } else {
            const GVMHudAlert *chosen = (st->phase == GVM_HUD_PHASE_ALERT1 && alertCount >= 2u)
                ? &in->alerts[1] : &in->alerts[0];
            out->icon = GVM_HUD_ICON_VIETMAP_ALERT;
            out->dist = chosen->dist;
            snprintf(out->text, sizeof(out->text), "%s", chosen->label);
        }
    }
    // ── TIER 4 (Background): Free-drive current road (Icon 24, dist=0) ─────
    else if (hasCurrentRoad) {
        st->alertReflexActive = 0;
        if (st->phase != GVM_HUD_PHASE_CURRENT_ROAD) {
            st->phase = GVM_HUD_PHASE_CURRENT_ROAD;
            st->phaseStartedAt = now;
        }
        out->icon = GVM_HUD_ICON_CURRENT_ROAD;
        out->dist = 0u;
        snprintf(out->text, sizeof(out->text), "%s", fittedCurrentRoad);
    }
    // ── Completely idle: clear lower HUD strip (LIMIT stays independent) ───
    else {
        st->phase = GVM_HUD_PHASE_NONE;
        st->phaseStartedAt = now;
        st->alertReflexActive = 0;
        out->icon = GVM_HUD_ICON_NONE;
        out->dist = 0u;
        out->text[0] = '\0';
    }

    // Record previous frame signatures for next step edge-detection.
    st->prevNavIcon = in->navIcon;
    st->prevNavDist = in->navDist;
    snprintf(st->prevNavRoad, sizeof(st->prevNavRoad), "%s", fittedNavRoad);
    st->prevPrimaryAlertKey = primaryAlertKey;

    out->phase = st->phase;
    out->turnLocked = st->turnLocked;
    out->longStretchActive = st->longStretchActive;
}

#endif // GVM_CMU_HUD_SCHEDULER_H
