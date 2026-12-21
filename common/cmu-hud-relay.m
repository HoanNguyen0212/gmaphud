#import "cmu-hud-relay.h"
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <net/if.h>
#include <ifaddrs.h>
#include <unistd.h>
#include <fcntl.h>
#include <string.h>
#include <math.h>
#include <time.h>
#include <errno.h>
#include <notify.h>
#include "hud-policy.h"
#import "source-transport.h"
#import "source-output.h"
#define GVM_CURRENT_ROAD_WORD_COUNT 6
#define GVM_CURRENT_ROAD_MAX_BYTES (8 * GVM_CURRENT_ROAD_WORD_COUNT)


#ifndef IP_BOUND_IF
#define IP_BOUND_IF 25
#endif
#ifndef IPV6_BOUND_IF
#define IPV6_BOUND_IF 125
#endif

// ── Configuration ──────────────────────────────────────────────────────────
#ifndef GVM_CMU_HUD_TARGET_IP
#define GVM_CMU_HUD_TARGET_IP "192.168.100.1"
#endif
#ifndef GVM_CMU_HUD_TARGET_IP_USB
#define GVM_CMU_HUD_TARGET_IP_USB "192.168.53.1"
#endif
#ifndef GVM_CMU_HUD_TARGET_IP_NCM
#define GVM_CMU_HUD_TARGET_IP_NCM "169.254.53.1"
#endif
#ifndef GVM_CMU_HUD_TARGET_PORT
#define GVM_CMU_HUD_TARGET_PORT 8888
#endif
static const NSTimeInterval kHeartbeatInterval = 2.5;
#ifndef GVM_AHEAD_WARNING_DISTANCE_METERS
#define GVM_AHEAD_WARNING_DISTANCE_METERS 500
#endif
#if !defined(GVM_RELAY_VIETMAP_SOURCE)
static const NSUInteger kAheadWarningIcon = 25; // Mazda HUD car-warning glyph (candidate)
static const NSUInteger kCurrentRoadIcon = 24; // Mazda HUD car-front glyph (candidate; 18 is blank on CX-5)
static GVMHudSchedulerState sPolicy;
static GVMHudSchedulerOutput sRendered;
static dispatch_source_t sFrameTimer;
static double sLastManeuver;
static const NSTimeInterval kCurrentRoadContentionGraceS = 2.0;
static NSString *sLastGoodCurrentRoad;
static double sLastGoodCurrentRoadAt;
static double sCurrentRoadContendedSince;
#else
static const NSTimeInterval kCurrentRoadRepublishIntervalS = 5.0;
static char sLastPublishedRoad[GVM_CURRENT_ROAD_MAX_BYTES + 1];
static size_t sLastPublishedRoadLen;
static NSTimeInterval sLastPublishedRoadAt;
static BOOL sLastPublishedRoadValid;
#endif

// ── State (serialized on sRelayQueue; sLastDatagram guarded by sLock) ──────
static id sLock;
static dispatch_queue_t sRelayQueue;
static int sSock = -1;
static int sSockUSB = -1; // Socket bound strictly to Lightning USB-NCM (en3)
static struct sockaddr_in sTarget __attribute__((unused));
static int sSock6 = -1;
static struct sockaddr_in6 sTarget6;
static BOOL sTarget6Resolved = NO;
static time_t sTarget6LastResolve = 0;
static unsigned int sTarget6BoundIf = 0;
static dispatch_source_t sTimer __attribute__((unused));
static BOOL sRelayStarted = NO;

static NSUInteger sCurrentLimit;
static BOOL sLimitSentOnce __attribute__((unused)); // YES after the first send (including LIMIT 0)
static NSTimeInterval sLastSend;  // mach_absolute_time based
static NSTimeInterval sLastSyncSend;
static const NSTimeInterval kLimitZeroGraceSeconds = 4.0;
static NSTimeInterval sLimitZeroSince;

static NSUInteger sNavIcon;
#if !defined(GVM_RELAY_VIETMAP_SOURCE)
static NSUInteger sNavDist;
static NSString *sNavRoad;
#endif
static NSTimeInterval sLastNavSend;

static NSUInteger sAheadLimit;
static NSUInteger sAheadDist;
static GVMResidentialAlertState sResidentialState;
static NSUInteger sResidentialDist;

// The source and Google Maps tweaks are injected into different processes.
// Darwin notify state is the small, process-safe bridge: VietMap publishes the
// upcoming signs, while Google Maps remains the sole normal UDP HUD writer.
static const char *kGoogleNavNotify = "com.chou.gmaphud.cmu.google-nav";
static const char *kGoogleHeartbeatNotify = "com.chou.gmaphud.cmu.google-heartbeat";
static const char *kAheadSpeedNotify = "com.chou.gmaphud.cmu.ahead-speed";
static const char *kResidentialAlertNotify = "com.chou.gmaphud.cmu.residential-alert";
static int sGoogleNavToken = -1;
static int sGoogleHeartbeatToken = -1;
static int sAheadSpeedToken = -1;
static int sResidentialAlertToken = -1;
static const char *kCurrentRoadNotifyHdr = "com.chou.gmaphud.cmu.current-road.hdr";
static const char *kCurrentRoadNotifyWords[GVM_CURRENT_ROAD_WORD_COUNT] = {
    "com.chou.gmaphud.cmu.current-road.w0",
    "com.chou.gmaphud.cmu.current-road.w1",
    "com.chou.gmaphud.cmu.current-road.w2",
    "com.chou.gmaphud.cmu.current-road.w3",
    "com.chou.gmaphud.cmu.current-road.w4",
    "com.chou.gmaphud.cmu.current-road.w5",
};
static int sCurrentRoadHdrToken = -1;
static int sCurrentRoadWordTokens[GVM_CURRENT_ROAD_WORD_COUNT] = {-1, -1, -1, -1, -1, -1};
static const NSTimeInterval kSharedStateTTL = 10.0;

typedef struct {
    NSUInteger limit;
    NSUInteger distance;
    NSTimeInterval updatedAt;
} GVMSharedAheadState;

typedef struct {
    GVMResidentialAlertState state;
    NSUInteger distance;
    NSTimeInterval updatedAt;
} GVMSharedResidentialState;

static void GVMEnsureNotifyTokens(void) __attribute__((unused));
static void GVMPublishGoogleHeartbeat(BOOL active) __attribute__((unused));
static void GVMPublishGoogleNavigation(BOOL active) __attribute__((unused));
static BOOL GVMGoogleProcessAlive(void) __attribute__((unused));
static void GVMPublishAheadState(NSUInteger limit, NSUInteger distance) __attribute__((unused));
static GVMSharedAheadState GVMReadSharedAheadState(void) __attribute__((unused));
static BOOL GVMRefreshSharedAheadState(void) __attribute__((unused));
static void GVMPublishResidentialState(GVMResidentialAlertState state, NSUInteger distance) __attribute__((unused));
static GVMSharedResidentialState GVMReadSharedResidentialState(void) __attribute__((unused));
static BOOL GVMRefreshSharedResidentialState(void) __attribute__((unused));
static BOOL ResidentialActive(void) __attribute__((unused));

static NSString *sLastDatagram;   // Test-only capture

// ── Internal helpers ───────────────────────────────────────────────────────

static dispatch_queue_t GVMRelayQueue(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sLock = [NSObject new];
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(
            DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0);
        sRelayQueue = dispatch_queue_create("com.chou.gmaphud.cmu-relay", attr);
    });
    return sRelayQueue;
}

static NSTimeInterval MonotonicNow(void) {
    return NSProcessInfo.processInfo.systemUptime;
}

static uint64_t GVMNowMilliseconds(void) {
    return (uint64_t)(MonotonicNow() * 1000.0);
}

static void GVMEnsureNotifyTokens(void) {
    if (sGoogleNavToken < 0) notify_register_check(kGoogleNavNotify, &sGoogleNavToken);
    if (sGoogleHeartbeatToken < 0) notify_register_check(kGoogleHeartbeatNotify, &sGoogleHeartbeatToken);
    if (sAheadSpeedToken < 0) notify_register_check(kAheadSpeedNotify, &sAheadSpeedToken);
    if (sResidentialAlertToken < 0) notify_register_check(kResidentialAlertNotify, &sResidentialAlertToken);
    if (sCurrentRoadHdrToken < 0) notify_register_check(kCurrentRoadNotifyHdr, &sCurrentRoadHdrToken);
    for (size_t i = 0; i < GVM_CURRENT_ROAD_WORD_COUNT; i++) {
        if (sCurrentRoadWordTokens[i] < 0) {
            notify_register_check(kCurrentRoadNotifyWords[i], &sCurrentRoadWordTokens[i]);
        }
    }
}

static void GVMPublishGoogleHeartbeat(BOOL active) {
#ifdef GVM_RELAY_GOOGLE_PROCESS
    GVMEnsureNotifyTokens();
    if (sGoogleHeartbeatToken >= 0) {
        notify_set_state(sGoogleHeartbeatToken, active ? GVMNowMilliseconds() : 0);
        notify_post(kGoogleHeartbeatNotify);
    }
#else
    (void)active;
#endif
}

static void GVMPublishGoogleNavigation(BOOL active) {
#ifdef GVM_RELAY_GOOGLE_PROCESS
    GVMEnsureNotifyTokens();
    if (sGoogleNavToken >= 0) {
        notify_set_state(sGoogleNavToken, active ? 1 : 0);
        notify_post(kGoogleNavNotify);
    }
#else
    (void)active;
#endif
}

static BOOL GVMGoogleProcessAlive(void) {
    GVMEnsureNotifyTokens();
    uint64_t heartbeat = 0;
    if (sGoogleHeartbeatToken < 0 ||
        notify_get_state(sGoogleHeartbeatToken, &heartbeat) != NOTIFY_STATUS_OK ||
        heartbeat == 0) return NO;
    uint64_t now = GVMNowMilliseconds();
    uint64_t ttl = (uint64_t)(kSharedStateTTL * 1000.0);
    return heartbeat <= now + 1000 && now >= heartbeat && now - heartbeat <= ttl;
}

static void GVMPublishAheadStateAt(NSUInteger limit, NSUInteger distance, NSTimeInterval receivedAt) {
    GVMEnsureNotifyTokens();
    if (sAheadSpeedToken < 0) return;
    uint64_t now = HUDObservationStamp(receivedAt, MonotonicNow());
    uint64_t packed = (now << 24) | ((uint64_t)(limit & 0xFF) << 16) | (uint64_t)(distance & 0xFFFF);
    notify_set_state(sAheadSpeedToken, packed);
    notify_post(kAheadSpeedNotify);
}

static void GVMPublishAheadState(NSUInteger limit, NSUInteger distance) {
    GVMPublishAheadStateAt(limit, distance, MonotonicNow());
}

static GVMSharedAheadState GVMReadSharedAheadState(void) {
    GVMSharedAheadState result = {0, 0, 0};
    GVMEnsureNotifyTokens();
    uint64_t packed = 0;
    if (sAheadSpeedToken < 0 ||
        notify_get_state(sAheadSpeedToken, &packed) != NOTIFY_STATUS_OK ||
        packed == 0) return result;
    uint64_t stamp = (packed >> 24) & 0xFFFFFFFFFFULL;
    result.limit = (NSUInteger)((packed >> 16) & 0xFF);
    result.distance = (NSUInteger)(packed & 0xFFFF);
    result.updatedAt = (NSTimeInterval)stamp / 1000.0;
    NSTimeInterval age = MonotonicNow() - result.updatedAt;
    if (age < 0 || age > kSharedStateTTL || result.limit > 140 || result.distance > GVM_AHEAD_WARNING_DISTANCE_METERS) {
        result.limit = 0;
        result.distance = 0;
    }
    return result;
}

static void GVMPublishResidentialStateAt(GVMResidentialAlertState state, NSUInteger distance, NSTimeInterval receivedAt) {
    GVMEnsureNotifyTokens();
    if (sResidentialAlertToken < 0) return;
    if (state != GVMResidentialAlertEnter && state != GVMResidentialAlertExit) {
        notify_set_state(sResidentialAlertToken, 0);
        notify_post(kResidentialAlertNotify);
        return;
    }
    uint64_t now = HUDObservationStamp(receivedAt, MonotonicNow());
    uint64_t packed = (now << 24) | ((uint64_t)((NSUInteger)state & 0xFF) << 16) | (uint64_t)(distance & 0xFFFF);
    notify_set_state(sResidentialAlertToken, packed);
    notify_post(kResidentialAlertNotify);
}

static void GVMPublishResidentialState(GVMResidentialAlertState state, NSUInteger distance) {
    GVMPublishResidentialStateAt(state, distance, MonotonicNow());
}

static GVMSharedResidentialState GVMReadSharedResidentialState(void) {
    GVMSharedResidentialState result = {GVMResidentialAlertNone, 0, 0};
    GVMEnsureNotifyTokens();
    uint64_t packed = 0;
    if (sResidentialAlertToken < 0 ||
        notify_get_state(sResidentialAlertToken, &packed) != NOTIFY_STATUS_OK ||
        packed == 0) return result;
    uint64_t stamp = (packed >> 24) & 0xFFFFFFFFFFULL;
    NSUInteger rawState = (NSUInteger)((packed >> 16) & 0xFF);
    result.distance = (NSUInteger)(packed & 0xFFFF);
    result.updatedAt = (NSTimeInterval)stamp / 1000.0;
    NSTimeInterval age = MonotonicNow() - result.updatedAt;
    if (age < 0 || age > kSharedStateTTL ||
        (rawState != GVMResidentialAlertEnter && rawState != GVMResidentialAlertExit) ||
        result.distance > GVM_AHEAD_WARNING_DISTANCE_METERS) {
        result.state = GVMResidentialAlertNone;
        result.distance = 0;
    } else {
        result.state = (GVMResidentialAlertState)rawState;
    }
    return result;
}

#if defined(GVM_RELAY_VIETMAP_SOURCE)
static void GVMPublishCurrentRoadState(NSString *road, BOOL force) {
    GVMEnsureNotifyTokens();
    if (sCurrentRoadHdrToken < 0) return;
    for (size_t i = 0; i < GVM_CURRENT_ROAD_WORD_COUNT; i++) {
        if (sCurrentRoadWordTokens[i] < 0) return;
    }
    char fitted[GVM_HUD_MAX_TEXT_BYTES]={0};
    GVMHudFitRoad(road.precomposedStringWithCanonicalMapping.UTF8String, fitted);
    size_t byteLen=strlen(fitted);
    if (byteLen>GVM_CURRENT_ROAD_MAX_BYTES) byteLen=0;
    uint64_t words[GVM_CURRENT_ROAD_WORD_COUNT]={0};
    for (size_t i=0;i<byteLen;i++) words[i/8] |= (uint64_t)(uint8_t)fitted[i] << ((i%8)*8);

    uint64_t prevHdr = 0;
    (void)notify_get_state(sCurrentRoadHdrToken, &prevHdr);
    uint64_t prevSeq = (prevHdr >> 46) & 0x3FFFFULL;
    size_t prevLen = (size_t)(prevHdr & 0x3FULL);
    NSTimeInterval nowMono = MonotonicNow();
    BOOL headerHealthy = (prevHdr != 0 && prevSeq != 0 && (prevSeq & 1ULL) == 0 && prevLen == byteLen);
    BOOL sameAsCached = (sLastPublishedRoadValid && sLastPublishedRoadLen == byteLen &&
                         memcmp(sLastPublishedRoad, fitted, byteLen) == 0);
    // Avoid rewriting unchanged road strings across 8 notifyd IPC calls on
    // every overlay tick; refresh periodically well inside the 15 s TTL, and
    // always publish changes or explicit clears immediately.
    if (!force && headerHealthy && sameAsCached) {
        if (byteLen == 0) return;
        if (nowMono >= sLastPublishedRoadAt &&
            (nowMono - sLastPublishedRoadAt) < kCurrentRoadRepublishIntervalS) {
            return;
        }
    }

    uint64_t oddSeq = ((prevSeq + 1ULL) | 1ULL) & 0x3FFFFULL;
    uint64_t commitSeq = (oddSeq + 1ULL) & 0x3FFFFULL;
    if (commitSeq == 0) commitSeq = 2;
    uint64_t nowMs = (uint64_t)(nowMono * 1000.0) & 0xFFFFFFFFFFULL;

    uint64_t oddHdr = (oddSeq << 46) | (nowMs << 6) | ((uint64_t)byteLen & 0x3FULL);
    uint64_t commitHdr = (commitSeq << 46) | (nowMs << 6) | ((uint64_t)byteLen & 0x3FULL);
    size_t wordsToWrite = (byteLen + 7) / 8;
    sLastPublishedRoadValid = NO;
    if (notify_set_state(sCurrentRoadHdrToken, oddHdr) != NOTIFY_STATUS_OK) return;
    for (size_t i = 0; i < wordsToWrite; i++) {
        if (notify_set_state(sCurrentRoadWordTokens[i], words[i]) != NOTIFY_STATUS_OK) return;
    }
    if (notify_set_state(sCurrentRoadHdrToken, commitHdr) != NOTIFY_STATUS_OK) return;
    memset(sLastPublishedRoad, 0, sizeof(sLastPublishedRoad));
    if (byteLen > 0) memcpy(sLastPublishedRoad, fitted, byteLen);
    sLastPublishedRoadLen = byteLen;
    sLastPublishedRoadAt = nowMono;
    sLastPublishedRoadValid = YES;
    notify_post(kCurrentRoadNotifyHdr);
}

#else
typedef NS_ENUM(NSInteger, GVMCurrentRoadReadStatus) {
    GVMCurrentRoadReadClear = 0,
    GVMCurrentRoadReadOK = 1,
    GVMCurrentRoadReadContended = 2,
};
static const int kCurrentRoadReadMaxAttempts = 6;
static const useconds_t kCurrentRoadReadBaseBackoffUs = 250;

static int GVMCurrentRoadUnpackWords(const uint64_t words[GVM_CURRENT_ROAD_WORD_COUNT],
                                     size_t byteLen,
                                     char *out, size_t outCap) {
    if (!words || !out || outCap == 0) return 0;
    out[0] = '\0';
    if (byteLen > GVM_CURRENT_ROAD_MAX_BYTES || byteLen + 1 > outCap) return 0;
    for (size_t i = 0; i < byteLen; i++) {
        out[i] = (char)((words[i / 8] >> ((i % 8) * 8)) & 0xFFULL);
    }
    out[byteLen] = '\0';
    return 1;
}

static NSString *GVMReadSharedCurrentRoadState(double *roadAt, GVMCurrentRoadReadStatus *outStatus) {
    if (outStatus) *outStatus = GVMCurrentRoadReadClear;
    GVMEnsureNotifyTokens();
    if (sCurrentRoadHdrToken < 0) return @"";
    for (size_t i = 0; i < GVM_CURRENT_ROAD_WORD_COUNT; i++) {
        if (sCurrentRoadWordTokens[i] < 0) return @"";
    }
    BOOL sawContention = NO;
    for (int attempt = 0; attempt < kCurrentRoadReadMaxAttempts; attempt++) {
        uint64_t before = 0;
        if (notify_get_state(sCurrentRoadHdrToken, &before) != NOTIFY_STATUS_OK || before == 0) {
            if (outStatus) *outStatus = GVMCurrentRoadReadClear;
            return @"";
        }
        uint64_t seqBefore = (before >> 46) & 0x3FFFFULL;
        if (seqBefore == 0) {
            if (outStatus) *outStatus = GVMCurrentRoadReadClear;
            return @"";
        }
        if ((seqBefore & 1ULL) != 0) {
            sawContention = YES;
            if (attempt + 1 < kCurrentRoadReadMaxAttempts) {
                usleep((useconds_t)(kCurrentRoadReadBaseBackoffUs * (attempt + 1)));
            }
            continue;
        }
        size_t byteLen = (size_t)(before & 0x3FULL);
        uint64_t stampMs = (before >> 6) & 0xFFFFFFFFFFULL;
        NSTimeInterval age = MonotonicNow() - ((NSTimeInterval)stampMs / 1000.0);
        if (byteLen == 0 || byteLen > GVM_CURRENT_ROAD_MAX_BYTES ||
            age < 0 || age > GVM_HUD_CURRENT_ROAD_TTL_S) {
            if (outStatus) *outStatus = GVMCurrentRoadReadClear;
            return @"";
        }
        uint64_t words[GVM_CURRENT_ROAD_WORD_COUNT] = {0};
        size_t wordsToRead = (byteLen + 7) / 8;
        BOOL ok = YES;
        for (size_t i = 0; i < wordsToRead; i++) {
            if (notify_get_state(sCurrentRoadWordTokens[i], &words[i]) != NOTIFY_STATUS_OK) {
                ok = NO;
                break;
            }
        }
        if (!ok) {
            if (outStatus) *outStatus = GVMCurrentRoadReadClear;
            return @"";
        }
        uint64_t after = 0;
        if (notify_get_state(sCurrentRoadHdrToken, &after) != NOTIFY_STATUS_OK) {
            if (outStatus) *outStatus = GVMCurrentRoadReadClear;
            return @"";
        }
        if (after != before) {
            sawContention = YES;
            if (attempt + 1 < kCurrentRoadReadMaxAttempts) {
                usleep((useconds_t)(kCurrentRoadReadBaseBackoffUs * (attempt + 1)));
            }
            continue;
        }
        char buf[GVM_CURRENT_ROAD_MAX_BYTES + 1] = {0};
        if (!GVMCurrentRoadUnpackWords(words, byteLen, buf, sizeof(buf))) {
            if (outStatus) *outStatus = GVMCurrentRoadReadClear;
            return @"";
        }
        NSString *decoded = [[NSString alloc] initWithBytes:buf length:byteLen encoding:NSUTF8StringEncoding];
        if (!decoded) {
            if (outStatus) *outStatus = GVMCurrentRoadReadClear;
            return @"";
        }
        if (roadAt) *roadAt = (double)stampMs / 1000.0;
        if (outStatus) *outStatus = GVMCurrentRoadReadOK;
        return decoded;
    }
    if (outStatus) {
        *outStatus = sawContention ? GVMCurrentRoadReadContended : GVMCurrentRoadReadClear;
    }
    return @"";
}
#endif

void GVMCMURelaySetCurrentRoad(NSString *road) {
#if defined(GVM_RELAY_VIETMAP_SOURCE)
    (void)GVMRelayQueue();
    @synchronized(sLock) { GVMPublishCurrentRoadState(road ?: @"", NO); }
#else
    (void)road;
#endif
}

static void LogRelay(const char *targetIP, int targetPort, const char *buf, size_t len, ssize_t sent, int err) {
    static int logCount = 0;
    if (sent < 0 && (++logCount % 10 != 1)) return; // Debounce errors

    struct timeval tv;
    gettimeofday(&tv, NULL);
    time_t now = tv.tv_sec;
    struct tm tm_info;
    localtime_r(&now, &tm_info);
    char timeStr[40];
    strftime(timeStr, sizeof(timeStr), "%Y-%m-%dT%H:%M:%S%z", &tm_info);
    long long epochMs = (long long)now * 1000LL + (long long)(tv.tv_usec / 1000);

    char cleanBuf[256];
    size_t copyLen = (len < sizeof(cleanBuf) - 1) ? len : sizeof(cleanBuf) - 1;
    memcpy(cleanBuf, buf, copyLen);
    cleanBuf[copyLen] = '\0';
    if (copyLen > 0 && cleanBuf[copyLen - 1] == '\n') cleanBuf[copyLen - 1] = '\0';

    // Local log does not need a record of the current street.
    if (!strncmp(cleanBuf,"NAV 24 ",7)) snprintf(cleanBuf,sizeof(cleanBuf),"NAV 24 0 [road]");
    char logLine[512];
    const char *dstIP = targetIP ?: "unknown";
    if (sent >= 0) {
        snprintf(logLine, sizeof(logLine), "[%s][epoch_ms=%lld] [SENT %zdB] %s -> %s:%d\n",
                 timeStr, epochMs, sent, cleanBuf, dstIP, targetPort);
    } else {
        snprintf(logLine, sizeof(logLine), "[%s][epoch_ms=%lld] [FAIL errno=%d (%s)] %s -> %s:%d\n",
                 timeStr, epochMs, err, strerror(err), cleanBuf, dstIP, targetPort);
    }

    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"gmaphud-relay.log"];
    const char *cpath = path.UTF8String;
    if (!cpath) return;
    struct stat st;
    if (stat(cpath, &st) == 0 && st.st_size > 262144) {
        unlink(cpath);
    }
    FILE *f = fopen(cpath, "a");
    if (f) {
        fputs(logLine, f);
        fclose(f);
    }
}

static BOOL IsCandidateUSBInterface(struct ifaddrs *ifa) {
    if (!ifa || !ifa->ifa_name) return NO;
    if (strncmp(ifa->ifa_name, "en", 2) != 0) return NO;
    if (strcmp(ifa->ifa_name, "en0") == 0) return NO; // Skip main Wi-Fi (en0)

    unsigned int flags = ifa->ifa_flags;
    if ((flags & IFF_LOOPBACK) != 0) return NO;
    if ((flags & (IFF_UP | IFF_RUNNING)) != (IFF_UP | IFF_RUNNING)) return NO;

    return YES;
}

static unsigned int GetUSBInterfaceIndex(char *outName, size_t maxLen) {
    struct ifaddrs *ifas = NULL;
    if (getifaddrs(&ifas) != 0 || ifas == NULL) {
        return 0;
    }

    char bestName[IFNAMSIZ] = {0};
    int bestScore = 0;

    for (struct ifaddrs *ifa = ifas; ifa != NULL; ifa = ifa->ifa_next) {
        if (!IsCandidateUSBInterface(ifa)) continue;

        int score = 1; // en* (not en0) and IFF_UP | IFF_RUNNING
        if (ifa->ifa_addr) {
            sa_family_t family = ifa->ifa_addr->sa_family;
            if (family == AF_INET) {
                struct sockaddr_in *sin = (struct sockaddr_in *)ifa->ifa_addr;
                uint32_t ip = ntohl(sin->sin_addr.s_addr);
                if ((ip & 0xFFFFFF00) == 0xC0A83500) {
                    // IPv4 192.168.53.0/24 -> Definitely Mazda CMU USB link
                    score = 4;
                } else if ((ip & 0xFFFF0000) == 0xA9FE0000) {
                    // APIPA 169.254.0.0/16 -> Standard CarPlay USB-NCM
                    score = 3;
                } else {
                    score = 2;
                }
            } else if (family == AF_INET6 && score < 2) {
                score = 2; // Active IPv6 Link-Local (fe80::)
            }
        }

        if (score > bestScore) {
            bestScore = score;
            strncpy(bestName, ifa->ifa_name, sizeof(bestName) - 1);
            bestName[sizeof(bestName) - 1] = '\0';
        }
    }

    freeifaddrs(ifas);

    if (bestScore > 0 && bestName[0] != '\0') {
        unsigned int idx = if_nametoindex(bestName);
        if (idx > 0) {
            if (outName && maxLen > 0) {
                strncpy(outName, bestName, maxLen - 1);
                outName[maxLen - 1] = '\0';
            }
            return idx;
        }
    }
    return 0;
}

static size_t GetAllActiveUSBInterfaces(unsigned int *outIndices, char outNames[][IFNAMSIZ], size_t maxCount) {
    struct ifaddrs *ifas = NULL;
    if (getifaddrs(&ifas) != 0 || ifas == NULL || maxCount == 0) return 0;

    size_t count = 0;
    for (struct ifaddrs *ifa = ifas; ifa != NULL && count < maxCount; ifa = ifa->ifa_next) {
        if (!IsCandidateUSBInterface(ifa)) continue;

        unsigned int idx = if_nametoindex(ifa->ifa_name);
        if (idx == 0) continue;

        BOOL exists = NO;
        for (size_t i = 0; i < count; i++) {
            if (outIndices[i] == idx) {
                exists = YES;
                break;
            }
        }
        if (!exists) {
            outIndices[count] = idx;
            if (outNames) {
                strncpy(outNames[count], ifa->ifa_name, IFNAMSIZ - 1);
                outNames[count][IFNAMSIZ - 1] = '\0';
            }
            count++;
        }
    }

    freeifaddrs(ifas);
    return count;
}

static BOOL IsDefunctSocketError(int err) {
    return err == EPIPE || err == EBADF || err == ENOTCONN ||
           err == ECONNRESET || err == ENETRESET;
}

static void CloseSocketFD(int *sockPtr) {
    if (sockPtr && *sockPtr >= 0) {
        close(*sockPtr);
        *sockPtr = -1;
    }
}

static BOOL HasMazdaWiFiInterface(void) {
    struct ifaddrs *ifas = NULL;
    if (getifaddrs(&ifas) != 0 || ifas == NULL) return NO;
    BOOL found = NO;
    for (struct ifaddrs *ifa = ifas; ifa != NULL; ifa = ifa->ifa_next) {
        if (!ifa->ifa_name || !ifa->ifa_addr) continue;
        if (ifa->ifa_addr->sa_family != AF_INET) continue;
        if (strcmp(ifa->ifa_name, "en0") != 0) continue;
        if ((ifa->ifa_flags & (IFF_UP | IFF_RUNNING)) != (IFF_UP | IFF_RUNNING)) continue;
        struct sockaddr_in *sin = (struct sockaddr_in *)ifa->ifa_addr;
        char ip[INET_ADDRSTRLEN];
        if (inet_ntop(AF_INET, &sin->sin_addr, ip, sizeof(ip)) &&
            strncmp(ip, "192.168.100.", 12) == 0) {
            found = YES;
            break;
        }
    }
    freeifaddrs(ifas);
    return found;
}

static void EnsureSocketOpenForInterface(unsigned int usbIdx) {
    if (sSock < 0) {
        sSock = socket(AF_INET, SOCK_DGRAM, 0);
        if (sSock >= 0) {
            int flags = fcntl(sSock, F_GETFL, 0);
            if (flags >= 0) fcntl(sSock, F_SETFL, flags | O_NONBLOCK);
            int opt = 1;
            setsockopt(sSock, SOL_SOCKET, SO_NOSIGPIPE, &opt, sizeof(opt));
            setsockopt(sSock, SOL_SOCKET, SO_BROADCAST, &opt, sizeof(opt));
        }
    }
    if (sSockUSB < 0) {
        sSockUSB = socket(AF_INET, SOCK_DGRAM, 0);
        if (sSockUSB >= 0) {
            int flags = fcntl(sSockUSB, F_GETFL, 0);
            if (flags >= 0) fcntl(sSockUSB, F_SETFL, flags | O_NONBLOCK);
            int opt = 1;
            setsockopt(sSockUSB, SOL_SOCKET, SO_NOSIGPIPE, &opt, sizeof(opt));
            setsockopt(sSockUSB, SOL_SOCKET, SO_BROADCAST, &opt, sizeof(opt));
            if (usbIdx > 0) {
                setsockopt(sSockUSB, IPPROTO_IP, IP_BOUND_IF, &usbIdx, sizeof(usbIdx));
            }
        }
    }
    if (sSock6 < 0) {
        sSock6 = socket(AF_INET6, SOCK_DGRAM, 0);
        if (sSock6 >= 0) {
            int flags = fcntl(sSock6, F_GETFL, 0);
            if (flags >= 0) fcntl(sSock6, F_SETFL, flags | O_NONBLOCK);
            int opt = 1;
            setsockopt(sSock6, SOL_SOCKET, SO_NOSIGPIPE, &opt, sizeof(opt));
            if (usbIdx > 0) {
                setsockopt(sSock6, IPPROTO_IPV6, IPV6_BOUND_IF, &usbIdx, sizeof(usbIdx));
            }
        }
    }
}

static void EnsureSocketOpen(void) __attribute__((unused));
static void EnsureSocketOpen(void) {
    char usbIfName[IFNAMSIZ] = {0};
    unsigned int usbIdx = GetUSBInterfaceIndex(usbIfName, sizeof(usbIfName));
    EnsureSocketOpenForInterface(usbIdx);
}

static BOOL SendDatagram(const char *buf, size_t len) {
    if (!buf || len == 0) return NO;

    char usbIfName[IFNAMSIZ] = {0};
    unsigned int usbIdx = GetUSBInterfaceIndex(usbIfName, sizeof(usbIfName));
    BOOL hasWiFi = HasMazdaWiFiInterface();
    if (usbIdx == 0 && !hasWiFi) {
        return NO; // No active vehicle link; avoid mDNS stalls and cellular/home-Wi-Fi spam.
    }

    EnsureSocketOpenForInterface(usbIdx);
    if (sSock < 0 && sSockUSB < 0 && sSock6 < 0) return NO;

    BOOL anySent = NO;

    static const char * const kUSBTargets[] = {
        GVM_CMU_HUD_TARGET_IP_USB, // "192.168.53.1" (CMU USB gateway)
        "192.168.53.255",          // (USB subnet broadcast)
        GVM_CMU_HUD_TARGET_IP_NCM,  // "169.254.53.1" (OEM-assigned NCM alias)
        "169.254.255.255",         // (USB-NCM APIPA link-local broadcast)
        "255.255.255.255"          // (Global broadcast)
    };
    const size_t kNumUSBTargets = sizeof(kUSBTargets) / sizeof(kUSBTargets[0]);

    static const char * const kWiFiTargets[] = {
        GVM_CMU_HUD_TARGET_IP,     // "192.168.100.1" (CMU Wi-Fi gateway)
        "192.168.100.255"          // (Wi-Fi subnet broadcast)
    };
    const size_t kNumWiFiTargets = sizeof(kWiFiTargets) / sizeof(kWiFiTargets[0]);

    // 1. IPv6 mDNS to cmu.local (native to wired Lightning CarPlay USB-NCM)
    if (usbIdx > 0 && sSock6 >= 0) {
        time_t now = time(NULL);
        if (!sTarget6Resolved && (now - sTarget6LastResolve >= 30)) {
            sTarget6LastResolve = now; // Always back off on failure too
            struct addrinfo hints, *res = NULL;
            memset(&hints, 0, sizeof(hints));
            hints.ai_family = AF_INET6;
            hints.ai_socktype = SOCK_DGRAM;
            if (getaddrinfo("cmu.local", "8888", &hints, &res) == 0 && res != NULL) {
                memcpy(&sTarget6, res->ai_addr, sizeof(sTarget6));
                sTarget6Resolved = YES;
                freeaddrinfo(res);
            }
        } else if (sTarget6Resolved && (now - sTarget6LastResolve >= 30)) {
            sTarget6LastResolve = now;
            struct addrinfo hints, *res = NULL;
            memset(&hints, 0, sizeof(hints));
            hints.ai_family = AF_INET6;
            hints.ai_socktype = SOCK_DGRAM;
            if (getaddrinfo("cmu.local", "8888", &hints, &res) == 0 && res != NULL) {
                memcpy(&sTarget6, res->ai_addr, sizeof(sTarget6));
                freeaddrinfo(res);
            }
        }
        if (sTarget6Resolved) {
            if (IN6_IS_ADDR_LINKLOCAL(&sTarget6.sin6_addr)) {
                sTarget6.sin6_scope_id = usbIdx;
            }
            // en3 is created after the injected process can start. Rebind the
            // already-open IPv6 socket when its interface index becomes live.
            // Without this, scoped cmu.local UDP sends can return EHOSTUNREACH
            // while the same peer still accepts TCP diagnostics.
            if (sTarget6BoundIf != usbIdx) {
                if (setsockopt(sSock6, IPPROTO_IPV6, IPV6_BOUND_IF,
                               &usbIdx, sizeof(usbIdx)) == 0) {
                    sTarget6BoundIf = usbIdx;
                }
            }
            ssize_t sent = sendto(sSock6, buf, len, 0, (struct sockaddr *)&sTarget6, sizeof(sTarget6));
            int err = (sent < 0) ? errno : 0;
            if (sent < 0 && IsDefunctSocketError(err)) {
                // XNU revokes sockets across app suspend/resume or USB-NCM link resets.
                CloseSocketFD(&sSock6);
                sTarget6BoundIf = 0;
                EnsureSocketOpenForInterface(usbIdx);
                if (sSock6 >= 0) {
                    if (setsockopt(sSock6, IPPROTO_IPV6, IPV6_BOUND_IF, &usbIdx, sizeof(usbIdx)) == 0) {
                        sTarget6BoundIf = usbIdx;
                    }
                    sent = sendto(sSock6, buf, len, 0, (struct sockaddr *)&sTarget6, sizeof(sTarget6));
                    err = (sent < 0) ? errno : 0;
                }
            }
            LogRelay("cmu.local", GVM_CMU_HUD_TARGET_PORT, buf, len, sent, err);
            if (sent >= 0) {
                anySent = YES;
            }
        }
    }

    // 2. Direct send via sSockUSB (Bound directly to active USB-NCM interfaces)
    if (usbIdx > 0 && sSockUSB >= 0) {
        int one = 1;
        setsockopt(sSockUSB, SOL_SOCKET, SO_BROADCAST, &one, sizeof(one));
        setsockopt(sSockUSB, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));

        unsigned int activeUSBIndices[8] = {0};
        char activeUSBNames[8][IFNAMSIZ] = {{0}};
        size_t usbCount = GetAllActiveUSBInterfaces(activeUSBIndices, activeUSBNames, 8);
        if (usbCount == 0 && usbIdx > 0) {
            activeUSBIndices[0] = usbIdx;
            strncpy(activeUSBNames[0], usbIfName, IFNAMSIZ - 1);
            usbCount = 1;
        }

        for (size_t u = 0; u < usbCount; u++) {
            unsigned int bindIdx = activeUSBIndices[u];
            // Dynamic re-bind to handle cable disconnect/reconnect cleanly
            if (sSockUSB >= 0) {
                setsockopt(sSockUSB, IPPROTO_IP, IP_BOUND_IF, &bindIdx, sizeof(bindIdx));
            }

            for (size_t i = 0; i < kNumUSBTargets; i++) {
                if (sSockUSB < 0) {
                    EnsureSocketOpenForInterface(bindIdx);
                    if (sSockUSB < 0) break;
                    setsockopt(sSockUSB, IPPROTO_IP, IP_BOUND_IF, &bindIdx, sizeof(bindIdx));
                }
                struct sockaddr_in dstUSB;
                memset(&dstUSB, 0, sizeof(dstUSB));
                dstUSB.sin_family = AF_INET;
                dstUSB.sin_port = htons(GVM_CMU_HUD_TARGET_PORT);
                if (inet_pton(AF_INET, kUSBTargets[i], &dstUSB.sin_addr) != 1) continue;

                ssize_t sent = sendto(sSockUSB, buf, len, 0, (struct sockaddr *)&dstUSB, sizeof(dstUSB));
                int err = (sent < 0) ? errno : 0;

                if (sent < 0 && IsDefunctSocketError(err)) {
                    CloseSocketFD(&sSockUSB);
                    EnsureSocketOpenForInterface(bindIdx);
                    if (sSockUSB >= 0) {
                        setsockopt(sSockUSB, IPPROTO_IP, IP_BOUND_IF, &bindIdx, sizeof(bindIdx));
                        sent = sendto(sSockUSB, buf, len, 0, (struct sockaddr *)&dstUSB, sizeof(dstUSB));
                        err = (sent < 0) ? errno : 0;
                    }
                }

                // Off-subnet bypass on XNU: force packet down USB link with MSG_DONTROUTE
                if (sent < 0 && (err == ENETUNREACH || err == EHOSTUNREACH || err == EADDRNOTAVAIL)) {
                    sent = sendto(sSockUSB, buf, len, MSG_DONTROUTE, (struct sockaddr *)&dstUSB, sizeof(dstUSB));
                    err = (sent < 0) ? errno : 0;
                }

                LogRelay(kUSBTargets[i], GVM_CMU_HUD_TARGET_PORT, buf, len, sent, err);
                if (sent >= 0) {
                    anySent = YES;
                }
            }
        }
    }

    // 3. Send via sSock (Mazda Wi-Fi 192.168.100.x only — never spam cellular/home Wi-Fi)
    if (hasWiFi && sSock >= 0) {
        int one = 1;
        setsockopt(sSock, SOL_SOCKET, SO_BROADCAST, &one, sizeof(one));
        setsockopt(sSock, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));

        for (size_t i = 0; i < kNumWiFiTargets; i++) {
            if (sSock < 0) {
                EnsureSocketOpenForInterface(usbIdx);
                if (sSock < 0) break;
            }
            struct sockaddr_in dst;
            memset(&dst, 0, sizeof(dst));
            dst.sin_family = AF_INET;
            dst.sin_port = htons(GVM_CMU_HUD_TARGET_PORT);
            if (inet_pton(AF_INET, kWiFiTargets[i], &dst.sin_addr) != 1) continue;

            ssize_t sent = sendto(sSock, buf, len, 0, (struct sockaddr *)&dst, sizeof(dst));
            int err = (sent < 0) ? errno : 0;
            if (sent < 0 && IsDefunctSocketError(err)) {
                CloseSocketFD(&sSock);
                EnsureSocketOpenForInterface(usbIdx);
                if (sSock >= 0) {
                    sent = sendto(sSock, buf, len, 0, (struct sockaddr *)&dst, sizeof(dst));
                    err = (sent < 0) ? errno : 0;
                }
            }
            if (sent < 0 && (err == ENETUNREACH || err == EHOSTUNREACH)) {
                sent = sendto(sSock, buf, len, MSG_DONTROUTE, (struct sockaddr *)&dst, sizeof(dst));
                err = (sent < 0) ? errno : 0;
            }

            LogRelay(kWiFiTargets[i], GVM_CMU_HUD_TARGET_PORT, buf, len, sent, err);
            if (sent >= 0) {
                anySent = YES;
            }
        }
    }

    if (anySent) {
        @synchronized(sLock) {
            sLastDatagram = [[NSString alloc] initWithBytes:buf length:len
                                                  encoding:NSUTF8StringEncoding];
        }
    }
    return anySent;
}

// Format and send "LIMIT <kmh>\n".
static void SendTimeSync(void);
static void SendLimit(NSUInteger limitKmh) {
    if (sLastSyncSend == 0) SendTimeSync();
    char buf[32];
    int n = snprintf(buf, sizeof(buf), "LIMIT %lu\n", (unsigned long)limitKmh);
    if (n > 0 && (size_t)n < sizeof(buf)) {
        SendDatagram(buf, (size_t)n);
        sLastSend = MonotonicNow();
    }
}

// Opt-in preference: sending SYNC causes cmu_splim_listener to call
// clock_settime(CLOCK_REALTIME) (1970 -> current year jump), which stalls
// Mazda CMU's active iAP2 CarPlay NMEA GPS stream until cable replug.
// Default NO unless explicitly enabled in com.chou.gmaphud.
static BOOL IsCMUTimeSyncEnabled(void) __attribute__((unused));
static BOOL IsCMUTimeSyncEnabled(void) {
    CFStringRef domain = CFSTR("com.chou.gmaphud");
    CFPreferencesAppSynchronize(domain);
    CFPropertyListRef value = CFPreferencesCopyAppValue(CFSTR("cmuTimeSyncEnabled"), domain);
    if (!value) return NO;
    BOOL enabled = NO;
    if (CFGetTypeID(value) == CFBooleanGetTypeID()) {
        enabled = CFBooleanGetValue((CFBooleanRef)value);
    } else if (CFGetTypeID(value) == CFNumberGetTypeID()) {
        int n = 0;
        if (CFNumberGetValue((CFNumberRef)value, kCFNumberIntType, &n)) {
            enabled = (n != 0);
        }
    }
    CFRelease(value);
    return enabled;
}

static void SendTimeSync(void) {
    NSTimeInterval nowMono = MonotonicNow();
    if (!IsCMUTimeSyncEnabled()) {
        sLastSyncSend = nowMono;
        return;
    }
    long long epochMs = (long long)([NSDate date].timeIntervalSince1970 * 1000.0);
    unsigned long long monoMs = (unsigned long long)(nowMono * 1000.0);
    char buf[96];
    int n = snprintf(buf, sizeof(buf), "SYNC %lld %llu\n", epochMs, monoMs);
    if (n > 0 && (size_t)n < sizeof(buf)) {
        sLastSyncSend = nowMono;
        (void)SendDatagram(buf, (size_t)n);
    }
}

// Format and send "NAV <icon_id> <dist_m> <road_name>\n".
static void SendNav(NSUInteger iconID, NSUInteger distM, NSString *road) __attribute__((unused));
static void SendNav(NSUInteger iconID, NSUInteger distM, NSString *road) {
    if (!road) road = @"";
    // Keep UTF-8: the CMU-side HUD sender normalizes only glyphs absent from
    // the Mazda font, so renderable Vietnamese marks must survive this hop.
    NSString *safe = [road stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    safe = [safe stringByReplacingOccurrencesOfString:@"\r" withString:@" "];
    if (safe.length > 128) safe = [safe substringToIndex:128];
    if (![safe dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO]) return;
    char buf[512];
    int n = snprintf(buf, sizeof(buf), "NAV %lu %lu %s\n",
                     (unsigned long)iconID, (unsigned long)distM,
                     safe.UTF8String ?: "");
    if (n > 0 && (size_t)n < sizeof(buf)) {
        SendDatagram(buf, (size_t)n);
        sLastNavSend = MonotonicNow();
    }
}

static BOOL AheadActive(void) {
    GVMRefreshSharedAheadState();
    return sAheadLimit >= 5 && sAheadLimit <= 140 &&
           sAheadDist > 0 && sAheadDist <= GVM_AHEAD_WARNING_DISTANCE_METERS &&
           sCurrentLimit >= 5 && sAheadLimit < sCurrentLimit;
}

static BOOL GVMRefreshSharedAheadState(void) {
#ifdef GVM_RELAY_GOOGLE_PROCESS
    GVMSharedAheadState shared = GVMReadSharedAheadState();
    BOOL changed = (sAheadLimit != shared.limit || sAheadDist != shared.distance);
    sAheadLimit = shared.limit;
    sAheadDist = shared.distance;
    return changed;
#else
    return NO;
#endif
}

static BOOL GVMRefreshSharedResidentialState(void) {
#ifdef GVM_RELAY_GOOGLE_PROCESS
    GVMSharedResidentialState shared = GVMReadSharedResidentialState();
    BOOL changed = (sResidentialState != shared.state || sResidentialDist != shared.distance);
    sResidentialState = shared.state;
    sResidentialDist = shared.distance;
    return changed;
#else
    return NO;
#endif
}

static BOOL ResidentialActive(void) {
    GVMRefreshSharedResidentialState();
    return (sResidentialState == GVMResidentialAlertEnter ||
            sResidentialState == GVMResidentialAlertExit) &&
           sResidentialDist <= GVM_AHEAD_WARNING_DISTANCE_METERS;
}

// Single writer: only the Google process owns UDP. Treat slot IDs separately
// from the CMU protocol. A turn always keeps its own icon, metres and road.
static void SendEffectiveNav(void) {
#if !defined(GVM_RELAY_VIETMAP_SOURCE)
    if (!sRelayStarted) return;
    double now=MonotonicNow();
    if (sNavIcon && (now < sLastManeuver || now-sLastManeuver>15.0)) {
        sNavIcon=0; sNavDist=0; sNavRoad=nil;
        GVMPublishGoogleNavigation(NO);
    }
    NSDictionary *sample=GVMReadSourceOutput(now);
    NSUInteger source=sample ? [sample[@"sourceID"] unsignedIntegerValue] : GVMSelectedSourceID();
    GVMHudSchedulerInput in={0};
    in.navIcon=(uint16_t)sNavIcon;
    in.navDist=(uint32_t)sNavDist;
    in.navRoad=sNavRoad.UTF8String;
    NSDictionary *speed=sample[@"speed"], *limit=sample[@"speedLimit"];
    in.currentSpeedKmh=HUDRecent([speed[@"receivedAt"] doubleValue],now,5.0)
        ? [speed[@"value"] intValue] : -1;
    double limitAt=[limit[@"receivedAt"] doubleValue];
    if ([limit[@"value"] unsignedIntegerValue]==sCurrentLimit) in.currentLimitKmh=(uint32_t)sCurrentLimit;
    double roadAt=0;
    NSString *road=nil;
    if (source==GVMSourceVietMap) {
        GVMCurrentRoadReadStatus roadStatus=GVMCurrentRoadReadClear;
        NSString *freshRoad=GVMReadSharedCurrentRoadState(&roadAt,&roadStatus);
        if (roadStatus==GVMCurrentRoadReadOK) {
            road=freshRoad;
            sLastGoodCurrentRoad=freshRoad;
            sLastGoodCurrentRoadAt=roadAt;
            sCurrentRoadContendedSince=0;
        } else if (roadStatus==GVMCurrentRoadReadContended && sLastGoodCurrentRoad.length) {
            if (sCurrentRoadContendedSince==0) sCurrentRoadContendedSince=now;
            if (HUDRecent(sLastGoodCurrentRoadAt,now,GVM_HUD_CURRENT_ROAD_TTL_S) &&
                now>=sCurrentRoadContendedSince &&
                now-sCurrentRoadContendedSince<=kCurrentRoadContentionGraceS) {
                road=sLastGoodCurrentRoad;
                roadAt=sLastGoodCurrentRoadAt;
            } else {
                sLastGoodCurrentRoad=nil;
                sLastGoodCurrentRoadAt=0;
                sCurrentRoadContendedSince=0;
            }
        } else {
            sLastGoodCurrentRoad=nil;
            sLastGoodCurrentRoadAt=0;
            sCurrentRoadContendedSince=0;
        }
    } else {
        sLastGoodCurrentRoad=nil;
        sLastGoodCurrentRoadAt=0;
        sCurrentRoadContendedSince=0;
    }
    in.currentRoad=road.UTF8String;
    HUDObservation obs[6]={0}; size_t count=0;
    if (source==GVMSourceVietMap) {
        GVMSharedAheadState ahead=GVMReadSharedAheadState();
        GVMSharedResidentialState zone=GVMReadSharedResidentialState();
        if (ahead.limit) obs[count++]=(HUDObservation){GVM_ALERT_TYPE_SPEED_LIMIT,
            (uint32_t)ahead.limit,(uint32_t)ahead.distance,ahead.updatedAt};
        if (!sNavIcon && zone.state!=GVMResidentialAlertNone) {
            uint32_t type=zone.state==GVMResidentialAlertEnter ? GVM_ALERT_TYPE_RESIDENTIAL_START : GVM_ALERT_TYPE_RESIDENTIAL_END;
            obs[count++]=(HUDObservation){type,0,(uint32_t)zone.distance,zone.updatedAt};
        }
    }
    // Non-speed alerts already passed the provider's schema and source checks.
    // Keep all sign candidates (even rises): HUDPlan resolves nearest/conflicts.
    for (NSDictionary *alert in sample[@"alerts"]) {
        if (source!=GVMSourceVietMap) break;
        if (count>=sizeof(obs)/sizeof(obs[0])) break;
        uint32_t type=[alert[@"type"] unsignedIntValue];
        if (type==GVM_ALERT_TYPE_RESIDENTIAL_START || type==GVM_ALERT_TYPE_RESIDENTIAL_END) continue;
        NSNumber *distance=alert[@"distance"];
        if (![distance isKindOfClass:NSNumber.class]) continue;
        NSNumber *value=alert[@"value"];
        uint32_t number=[value isKindOfClass:NSNumber.class] ? value.unsignedIntValue : 0;
        obs[count++]=(HUDObservation){type,number,distance.unsignedIntValue,[alert[@"receivedAt"] doubleValue]};
    }
    GVMHudSchedulerOutput frame=HUDPlan(&sPolicy,in,roadAt,limitAt,obs,count,now);
    BOOL changed=frame.icon!=sRendered.icon || frame.dist!=sRendered.dist || strcmp(frame.text,sRendered.text)!=0;
    if (!changed && (!frame.icon || now-sLastNavSend<kHeartbeatInterval)) return;
    NSUInteger icon=frame.icon;
    if (icon==GVM_HUD_ICON_VIETMAP_ALERT) icon=kAheadWarningIcon;
    else if (icon==GVM_HUD_ICON_CURRENT_ROAD) icon=kCurrentRoadIcon;
    NSString *label=[NSString stringWithUTF8String:frame.text];
    if (!label) return;
    SendNav(icon,frame.dist,label);
    sRendered=frame;
#endif
}

static void HeartbeatTick(void) __attribute__((unused));
static void HeartbeatTick(void) {
    BOOL sharedAheadChanged = NO;
    BOOL sharedResidentialChanged = NO;
#if defined(GVM_RELAY_GOOGLE_PROCESS)
    GVMPublishGoogleHeartbeat(YES);
    sharedAheadChanged = GVMRefreshSharedAheadState();
    sharedResidentialChanged = GVMRefreshSharedResidentialState();
#endif
    BOOL sharedWarningChanged = sharedAheadChanged || sharedResidentialChanged;
    if (!sRelayStarted) return;
    NSTimeInterval now = MonotonicNow();
    if (sLastSyncSend == 0 || now - sLastSyncSend >= 60.0) {
        SendTimeSync();
    }
    // Commit debounced LIMIT 0 only after continuous grace period expires.
    if (sCurrentLimit > 0 && sLimitZeroSince > 0 &&
        now - sLimitZeroSince >= kLimitZeroGraceSeconds) {
        sCurrentLimit = 0;
        sLimitZeroSince = 0;
        SendLimit(0);
        if (sNavIcon > 0 || sAheadLimit > 0 || AheadActive() || ResidentialActive()) {
            SendEffectiveNav();
        }
    } else if (sCurrentLimit > 0) {
        // Heartbeat: resend current limit every 2.5s if it's active (> 0).
        if (now - sLastSend >= kHeartbeatInterval) {
            SendLimit(sCurrentLimit);
        }
    }
    // Heartbeat: resend the active Google maneuver or the 500 m warnings.
    if (sharedWarningChanged) SendEffectiveNav();
}

// ── Public API ─────────────────────────────────────────────────────────────

void GVMCMURelayStart(void) {
    dispatch_queue_t queue = GVMRelayQueue();
#if defined(GVM_RELAY_VIETMAP_SOURCE)
    (void)queue;
    @synchronized(sLock) {
        GVMEnsureNotifyTokens();
        sAheadLimit = 0;
        sAheadDist = 0;
        sResidentialState = GVMResidentialAlertNone;
        sResidentialDist = 0;
        GVMPublishAheadState(0, 0);
        GVMPublishResidentialState(GVMResidentialAlertNone, 0);
        GVMPublishCurrentRoadState(@"", YES);
    }
    return;
#else
    dispatch_async(queue, ^{
        @synchronized(sLock) {
            GVMEnsureNotifyTokens();
        }
        if (sRelayStarted) {
            GVMPublishGoogleHeartbeat(YES);
            return; // Already started
        }

        // Target address
        memset(&sTarget, 0, sizeof(sTarget));
        sTarget.sin_family = AF_INET;
        sTarget.sin_port = htons(GVM_CMU_HUD_TARGET_PORT);
        inet_pton(AF_INET, GVM_CMU_HUD_TARGET_IP, &sTarget.sin_addr);

        // Create non-blocking UDP socket
        EnsureSocketOpen();
        sRelayStarted = YES;
        sCurrentLimit = 0;
        sLimitSentOnce = NO;
        sLimitZeroSince = 0;
        sLastSend = 0;
        sLastSyncSend = 0;
        sNavIcon = 0;
        sNavDist = 0;
        sNavRoad = nil;
        sLastGoodCurrentRoad = nil;
        sLastGoodCurrentRoadAt = 0;
        sCurrentRoadContendedSince = 0;
        sAheadLimit = 0;
        sAheadDist = 0;
        sResidentialState = GVMResidentialAlertNone;
        sResidentialDist = 0;
#if defined(GVM_RELAY_GOOGLE_PROCESS)
        GVMRefreshSharedAheadState();
        GVMRefreshSharedResidentialState();
        GVMPublishGoogleHeartbeat(YES);
        GVMPublishGoogleNavigation(NO);
#endif

        // Heartbeat timer on background utility queue (never blocks Google Maps main thread).
        sTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
        dispatch_source_set_timer(sTimer,
                                  dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)),
                                  (uint64_t)(1 * NSEC_PER_SEC),
                                  (uint64_t)(0.25 * NSEC_PER_SEC));
        dispatch_source_set_event_handler(sTimer, ^{ HeartbeatTick(); });
        dispatch_resume(sTimer);
        GVMHudSchedulerReset(&sPolicy);
        memset(&sRendered,0,sizeof(sRendered));
        // Same serial queue, independent clock; a phase tick is not a UDP heartbeat.
        sFrameTimer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,queue);
        dispatch_source_set_timer(sFrameTimer,DISPATCH_TIME_NOW,250*NSEC_PER_MSEC,20*NSEC_PER_MSEC);
        dispatch_source_set_event_handler(sFrameTimer, ^{ @autoreleasepool { SendEffectiveNav(); } });
        dispatch_resume(sFrameTimer);
    });
#endif
}

void GVMCMURelaySetLimit(NSUInteger limitKmh) {
    dispatch_queue_t queue = GVMRelayQueue();
#if defined(GVM_RELAY_VIETMAP_SOURCE)
    (void)queue;
    @synchronized(sLock) {
        sCurrentLimit = limitKmh;
    }
    return;
#else
    dispatch_async(queue, ^{
        NSTimeInterval now = MonotonicNow();
        if (limitKmh == 0 && sCurrentLimit > 0 && sLimitSentOnce) {
            // Hold last valid speed limit across brief VietMap background jitter (>5s).
            if (sLimitZeroSince == 0) {
                sLimitZeroSince = now;
                return;
            }
            if (now - sLimitZeroSince < kLimitZeroGraceSeconds) {
                return;
            }
            sLimitZeroSince = 0;
        } else {
            sLimitZeroSince = 0;
        }

        BOOL changed = (sCurrentLimit != limitKmh);
        sCurrentLimit = limitKmh;

        if (changed || !sLimitSentOnce) {
            SendLimit(limitKmh);
            sLimitSentOnce = YES;
        }
        // A changed current limit can make the upcoming reduction eligible or
        // ineligible; repaint the road strip/warning without touching the turn.
        if (changed && (sNavIcon > 0 || sAheadLimit > 0 || AheadActive() || ResidentialActive())) {
            SendEffectiveNav();
        }
    });
#endif
}

void GVMCMURelaySetUpcomingSpeed(NSUInteger limitKmh, NSUInteger distanceMeters) {
    GVMCMURelaySetUpcomingSpeedAt(limitKmh, distanceMeters, MonotonicNow());
}

void GVMCMURelaySetUpcomingSpeedAt(NSUInteger limitKmh, NSUInteger distanceMeters, NSTimeInterval receivedAt) {
#if !defined(GVM_RELAY_VIETMAP_SOURCE)
    (void)receivedAt;
#endif
    dispatch_queue_t queue = GVMRelayQueue();
    if (limitKmh < 5 || limitKmh > 140 || distanceMeters == 0 ||
        distanceMeters > GVM_AHEAD_WARNING_DISTANCE_METERS) {
        limitKmh = 0;
        distanceMeters = 0;
    }
#if defined(GVM_RELAY_VIETMAP_SOURCE)
    (void)queue;
    @synchronized(sLock) {
        sAheadLimit = limitKmh;
        sAheadDist = distanceMeters;
        GVMPublishAheadStateAt(limitKmh, distanceMeters, receivedAt);
    }
    // The source process publishes shared state only. Google Maps is the
    // single writer of LIMIT/NAV datagrams to the CMU.
    return;
#else
    dispatch_async(queue, ^{
        BOOL changed = (sAheadLimit != limitKmh) || (sAheadDist != distanceMeters);
        BOOL hadAhead = (sAheadLimit > 0 || sAheadDist > 0);
        sAheadLimit = limitKmh;
        sAheadDist = distanceMeters;
        GVMRefreshSharedAheadState();
        if (!changed) return;
        if (sNavIcon > 0 || hadAhead || AheadActive() || ResidentialActive()) {
            SendEffectiveNav();
        }
    });
#endif
}

void GVMCMURelaySetResidentialAlert(GVMResidentialAlertState state, NSUInteger distanceMeters) {
    GVMCMURelaySetResidentialAlertAt(state, distanceMeters, MonotonicNow());
}

void GVMCMURelaySetResidentialAlertAt(GVMResidentialAlertState state, NSUInteger distanceMeters, NSTimeInterval receivedAt) {
#if !defined(GVM_RELAY_VIETMAP_SOURCE)
    (void)receivedAt;
#endif
    dispatch_queue_t queue = GVMRelayQueue();
    if ((state != GVMResidentialAlertEnter && state != GVMResidentialAlertExit) ||
        distanceMeters > GVM_AHEAD_WARNING_DISTANCE_METERS) {
        state = GVMResidentialAlertNone;
        distanceMeters = 0;
    }
#if defined(GVM_RELAY_VIETMAP_SOURCE)
    (void)queue;
    @synchronized(sLock) {
        sResidentialState = state;
        sResidentialDist = distanceMeters;
        GVMPublishResidentialStateAt(state, distanceMeters, receivedAt);
    }
    // The source process publishes shared state only. Google Maps is the
    // single writer of LIMIT/NAV datagrams to the CMU.
    return;
#else
    dispatch_async(queue, ^{
        BOOL changed = (sResidentialState != state) || (sResidentialDist != distanceMeters);
        BOOL hadResidential = (sResidentialState != GVMResidentialAlertNone);
        sResidentialState = state;
        sResidentialDist = distanceMeters;
        GVMRefreshSharedResidentialState();
        if (!changed) return;
        if (sNavIcon > 0 || hadResidential || AheadActive() || ResidentialActive()) {
            SendEffectiveNav();
        }
    });
#endif
}

void GVMCMURelaySetNav(NSUInteger iconID, NSUInteger distanceMeters, NSString *roadName) {
#if defined(GVM_RELAY_VIETMAP_SOURCE)
    (void)iconID;
    (void)distanceMeters;
    (void)roadName;
    return;
#else
    NSString *safeRoad = [roadName precomposedStringWithCanonicalMapping] ?: @"";
    dispatch_async(GVMRelayQueue(), ^{
        if (sLastSyncSend == 0) SendTimeSync();

        // A zero icon ends Google navigation. Restore the independent VietMap
        // warning immediately if it is still inside the 500 m window.
        if (iconID == 0) {
            GVMPublishGoogleNavigation(NO);
            BOOL hadDisplayedNav = (sNavIcon > 0);
            sNavIcon = 0;
            sNavDist = 0;
            sNavRoad = @"";
            if (hadDisplayedNav) {
                SendEffectiveNav();
            }
            return;
        }

        sLastManeuver=MonotonicNow();
        BOOL changed = (sNavIcon != iconID) ||
                       (sNavDist != distanceMeters) ||
                       ![sNavRoad isEqualToString:safeRoad];
        if (!changed) {
            return;
        }

        sNavIcon = iconID;
        sNavDist = distanceMeters;
        sNavRoad = safeRoad;
        GVMPublishGoogleNavigation(YES);
        SendEffectiveNav();
    });
#endif
}

void GVMCMURelayStop(void) {
    dispatch_queue_t queue = GVMRelayQueue();
#if defined(GVM_RELAY_VIETMAP_SOURCE)
    (void)queue;
    @synchronized(sLock) {
        GVMPublishAheadState(0, 0);
        GVMPublishResidentialState(GVMResidentialAlertNone, 0);
        GVMPublishCurrentRoadState(@"", YES);
        sAheadLimit = 0;
        sAheadDist = 0;
        sResidentialState = GVMResidentialAlertNone;
        sResidentialDist = 0;
    }
    return;
#else
    dispatch_async(queue, ^{
        GVMPublishGoogleHeartbeat(NO);
        GVMPublishGoogleNavigation(NO);
        if (sFrameTimer) { dispatch_source_cancel(sFrameTimer); sFrameTimer=nil; }
        GVMHudSchedulerReset(&sPolicy);
        memset(&sRendered,0,sizeof(sRendered));
        if (sTimer) {
            dispatch_source_cancel(sTimer);
            sTimer = nil;
        }
        sRelayStarted = NO;
        if (sSock >= 0 || sSockUSB >= 0 || sSock6 >= 0) {
            // Send final "LIMIT 0" and clear navigation, ahead-speed, and residential warnings.
            SendLimit(0);
            sCurrentLimit = 0;
            sLimitZeroSince = 0;
            sAheadLimit = 0;
            sAheadDist = 0;
            sResidentialState = GVMResidentialAlertNone;
            sResidentialDist = 0;
            SendNav(0, 0, @"");
            if (sSock >= 0) {
                close(sSock);
                sSock = -1;
            }
            if (sSockUSB >= 0) {
                close(sSockUSB);
                sSockUSB = -1;
            }
            if (sSock6 >= 0) {
                close(sSock6);
                sSock6 = -1;
                sTarget6Resolved = NO;
                sTarget6BoundIf = 0;
            }
        }
        sCurrentLimit = 0;
        sLimitSentOnce = NO;
        sLimitZeroSince = 0;
        sNavIcon = 0;
        sNavDist = 0;
        sNavRoad = nil;
        sLastGoodCurrentRoad = nil;
        sLastGoodCurrentRoadAt = 0;
        sCurrentRoadContendedSince = 0;
    });
#endif
}

NSString *GVMCMURelayLastDatagram(void) {
    (void)GVMRelayQueue();
    @synchronized(sLock) {
        return [sLastDatagram copy];
    }
}
