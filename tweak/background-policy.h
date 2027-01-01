#pragma once
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#define GVM_BACKGROUND_SIGNAL "com.chou.gmaphud.background.carplay"
#define GVM_BACKGROUND_PHONE_SIGNAL "com.chou.gmaphud.background.phone"
static inline bool GVMBackgroundActive(double now, uint64_t heartbeat) {
    double age = now - (double)heartbeat / 1000.0;
    return heartbeat && isfinite(now) && age >= 0 && age < 12;
}
static inline bool GVMBackgroundMayLaunch(double now, double next, unsigned attempts) {
    return isfinite(now) && isfinite(next) && now >= next && attempts < 3;
}
static inline bool GVMBackgroundAnyHostActive(double now, uint64_t carplay, uint64_t phone) {
    return GVMBackgroundActive(now,carplay) || GVMBackgroundActive(now,phone);
}
// A heartbeat after a gap (the map was hidden, or this is the first) is also posted, so the supervisor
// wakes the source at once instead of on its next idle tick.
static inline bool GVMHeartbeatResumed(double now, double last) {
    return last < 0 || !isfinite(last) || now - last >= 6;
}
// Adaptive supervisor cadence: ~0.9 s while busy (so a slightly early timer never skips a tick),
// ~4.9 s while idle to save SpringBoard wakeups and battery.
static inline double GVMBackgroundTickInterval(bool busy) {
    return busy ? 0.9 : 4.9;
}
// Anti-battery-drain invariant: only keep the source running when CarPlay is connected or Google Maps
// is actively visible on CarPlay/iPhone. Never key on raw clientPID > 0.
static inline bool GVMBackgroundShouldRun(bool connected, bool carplayVisible, bool phoneVisible) {
    return connected || carplayVisible || phoneVisible;
}
// Protect a source process that reported a foreground scene (iPhone or CarPlay).
static inline bool GVMBackgroundProcessShown(int shownPID, int pid) {
    return pid > 0 && shownPID == pid;
}
// FrontBoard refuses some launches while the phone is locked; that is not the source's failure.
static inline bool GVMBackgroundIsLockedError(bool isFBSOpenAppDomain, long code, bool descIsLocked) {
    return (isFBSOpenAppDomain && code == 7) || descIsLocked;
}
static inline double GVMBackgroundRetryDelay(unsigned attempts) {
    return attempts <= 1 ? 15 : attempts == 2 ? 30 : 60;
}
static inline bool GVMBackgroundNewClient(int previous, int current) {
    return previous > 0 && current > 0 && previous != current;
}

#define GVM_BACKGROUND_PERMISSION "com.chou.gmaphud.background.permission"
#define GVM_BACKGROUND_LOCATION_SESSION "com.chou.gmaphud.background.location-session"
static inline bool GVMBackgroundLocationAuthorized(int status) {
    // Core Location: 3 = Always; 4 = When In Use. Unknown/denied fail closed.
    return status==3 || status==4;
}
static inline bool GVMBackgroundNeedsUsageContext(int status, bool active) {
    return active && status==4;
}
static inline uint64_t GVMBackgroundPermissionState(double now, bool allowed) {
    if (!isfinite(now) || now<1 || now>UINT32_MAX) return 0;
    return ((uint64_t)now<<1) | (allowed ? 1 : 0);
}
static inline bool GVMBackgroundPermissionAllowed(double now, uint64_t state) {
    double age=now-(double)(state>>1);
    return (state&1) && isfinite(now) && age>=0 && age<6;
}

// A selected source may continue its own running GPS only while a real host is visible.
static inline bool GVMBackgroundSourceLocationActive(bool selected, int authorization, bool services,
    double now, uint64_t carplay, uint64_t phone) {
    return selected && services && GVMBackgroundLocationAuthorized(authorization) &&
        GVMBackgroundAnyHostActive(now,carplay,phone);
}

#define GVM_BACKGROUND_LOCATION_SOURCE "com.chou.gmaphud.background.location-source"
// A source app with a scene in the foreground, on the iPhone or on CarPlay, writes its pid here
// (`%u` is its source ID) and posts it. The supervisor never closes a process that has been shown.
#define GVM_BACKGROUND_SOURCE_SHOWN "com.chou.gmaphud.background.shown.%u"
#define GVM_BACKGROUND_BOOTSTRAP_CARPLAY "com.chou.gmaphud.background.bootstrap-carplay"
static inline bool GVMBackgroundDisconnectDue(double now,double disconnectedAt) {
    return disconnectedAt>0 && isfinite(now) && isfinite(disconnectedAt) && now-disconnectedAt>=20;
}
// Auto-exit after a CarPlay disconnect holds the source closed only while no Google Maps is
// visible on the iPhone; a visible phone map is still in use and may wake the source again.
static inline bool GVMBackgroundExitHolds(bool autoExit, bool connected, bool phoneVisible,
    double disconnectedAt, bool exitCompleted) {
    return autoExit && !connected && !phoneVisible && (disconnectedAt>0 || exitCompleted);
}

// Cold GPS recovery is bounded and ends once a genuinely fresh sample arrives.
static inline bool GVMBackgroundGPSRetryDue(double now, double next, unsigned attempts, bool confirmed) {
    return !confirmed && isfinite(now) && isfinite(next) && next>0 && now>=next && attempts>0 && attempts<3;
}

// VietMap Live headless-background optimization policy helpers.
// appState == 2 matches UIApplicationStateBackground.
static inline bool GVMVietMapShouldPauseRender(bool featureEnabled, long appState, bool anySceneForeground) {
    return featureEnabled && appState == 2 && !anySceneForeground;
}

static inline bool GVMVietMapIsPrimaryLocationDelegate(const char *className) {
    if (!className) return false;
    return strcmp(className, "VMLocationEngine.LocationEngine") == 0 ||
        strcmp(className, "_TtC16VMLocationEngine14LocationEngine") == 0;
}

static inline bool GVMVietMapIsMapboxLocationDelegate(const char *className) {
    if (!className) return false;
    return strcmp(className, "MapboxMaps.CLLocationManagerDelegateProxy") == 0 ||
        strcmp(className, "_TtC10MapboxMaps30CLLocationManagerDelegateProxy") == 0;
}

static inline bool GVMVietMapIsMapboxMetalViewClass(const char *className) {
    if (!className) return false;
    return strcmp(className, "_TtC10MapboxMaps9MetalView") == 0 ||
        strcmp(className, "MapboxMaps.MetalView") == 0;
}

static inline bool GVMVietMapIsMapboxDisplayLinkTargetClass(const char *className) {
    if (!className) return false;
    return strcmp(className, "_TtC10MapboxMaps27ForwardingDisplayLinkTarget") == 0 ||
        strcmp(className, "MapboxMaps.ForwardingDisplayLinkTarget") == 0;
}

static inline bool GVMVietMapShouldAllowLocationLease(bool filterMapboxGPS, bool isPrimary, bool isMapbox, bool primaryObserved) {
    if (isPrimary) return true;
    if (filterMapboxGPS && isMapbox && primaryObserved) return false;
    return true;
}

static inline bool GVMVietMapShouldSuppressMapboxGPS(bool filterMapboxGPS, bool headlessBackground, bool isMapbox, bool primaryObserved) {
    return filterMapboxGPS && headlessBackground && isMapbox && primaryObserved;
}
