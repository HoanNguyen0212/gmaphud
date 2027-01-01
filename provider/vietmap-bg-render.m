#import "vietmap-bg-render.h"
#import "background-policy.h"
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <substrate.h>
#include <notify.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static NSString *const kVietMapBundleID = @"vn.vietmap.live";
static CFStringRef const kPrefsDomain = CFSTR("com.chou.gmaphud");
static CFStringRef const kPrefPauseMapRender = CFSTR("bgPauseMapRender");
static CFStringRef const kPrefFilterMapboxGPS = CFSTR("bgFilterMapboxGPS");
static CFStringRef const kPrefFastExitOnTerminate = CFSTR("bgFastExitOnTerminate");
static const NSTimeInterval kPrefsRefreshInterval = 3.0;

@interface GVMTrackedDisplayLinkState : NSObject
@property(atomic) BOOL requestedPaused;
@end
@implementation GVMTrackedDisplayLinkState
@end

@interface GVMTrackedMetalViewState : NSObject
@property(atomic) BOOL requestedPaused;
@property(atomic) BOOL drawablesReleased;
@end
@implementation GVMTrackedMetalViewState
@end

static const void *kDisplayLinkStateKey = &kDisplayLinkStateKey;
static const void *kMetalViewStateKey = &kMetalViewStateKey;

static id g_stateLock;
static NSHashTable *g_trackedDisplayLinks;
static NSHashTable *g_trackedMetalViews;
static NSMutableSet<NSString *> *g_hookedDisplayLinkTargets;

static _Atomic bool g_isVietMap = false;
static _Atomic bool g_pauseRenderEnabled = true;
static _Atomic bool g_filterMapboxGPSEnabled = true;
static _Atomic bool g_fastExitEnabled = true;
static _Atomic bool g_prepareExitRequested = false;
static _Atomic bool g_fastExitArmed = false;
static _Atomic bool g_fastExitCleanupDone = false;
static _Atomic bool g_atexitRegistered = false;
static _Atomic bool g_headlessEvaluated = false;
static _Atomic long g_appState = 0;
static _Atomic bool g_anySceneForeground = true;
static _Atomic bool g_imageRefreshQueued = false;
static _Atomic bool g_allHooksInstalled = false;
static int g_prepareExitToken = -1;
static void (*g_exitCleanupHandlers[4])(void);
static _Atomic int g_exitCleanupHandlerCount = 0;

static double g_prefsNextRefresh = -1.0;
static BOOL g_hasLoggedState = NO;
static BOOL g_lastLoggedPaused = NO;
static BOOL g_lastLoggedEnabled = YES;
static NSUInteger g_lastLoggedDisplayLinks = 0;
static NSUInteger g_lastLoggedMetalViews = 0;

static BOOL g_dlClassHooked = NO;
static BOOL g_dlPauseHooked = NO;
static BOOL g_dlTargetHooked = NO;
static BOOL g_mtkPauseHooked = NO;
static BOOL g_mtkMoveHooked = NO;
static BOOL g_uiAppTerminateHooked = NO;

static id (*origDisplayLinkWithTarget)(id, SEL, id, SEL) = NULL;
static void (*origDisplayLinkSetPaused)(id, SEL, BOOL) = NULL;
static void (*origMTKViewSetPaused)(id, SEL, BOOL) = NULL;
static void (*origMTKViewDidMoveToWindow)(id, SEL) = NULL;
static void (*origUIAppTerminateWithStatus)(id, SEL, int) = NULL;

static void EnsureContainers(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        g_stateLock = [NSObject new];
        g_trackedDisplayLinks = [NSHashTable weakObjectsHashTable];
        g_trackedMetalViews = [NSHashTable weakObjectsHashTable];
        g_hookedDisplayLinkTargets = [NSMutableSet new];
    });
}

static void RecordBG(NSString *message) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"gmaphud-location-session.log"];
    NSFileManager *fm = NSFileManager.defaultManager;
    if ([[fm attributesOfItemAtPath:path error:nil] fileSize] > 32768) {
        [fm removeItemAtPath:path error:nil];
    }
    if (![fm fileExistsAtPath:path]) {
        [fm createFileAtPath:path contents:nil attributes:nil];
    }
    NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:path];
    @try {
        [file seekToEndOfFile];
        NSString *line = [NSString stringWithFormat:@"%.3f %@\n", NSProcessInfo.processInfo.systemUptime, message];
        [file writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    } @catch (__unused NSException *exception) {
    } @finally {
        [file closeFile];
    }
}

static BOOL ReadBoolPreference(CFStringRef key, BOOL defaultValue) {
    CFPropertyListRef value = CFPreferencesCopyAppValue(key, kPrefsDomain);
    if (!value) return defaultValue;
    BOOL result = defaultValue;
    CFTypeID typeID = CFGetTypeID(value);
    if (typeID == CFBooleanGetTypeID()) {
        result = CFBooleanGetValue((CFBooleanRef)value) ? YES : NO;
    } else if (typeID == CFNumberGetTypeID()) {
        int number = 0;
        if (CFNumberGetValue((CFNumberRef)value, kCFNumberIntType, &number)) {
            result = (number != 0);
        }
    }
    CFRelease(value);
    return result;
}

static void RefreshPreferences(BOOL force) {
    EnsureContainers();
    double now = NSProcessInfo.processInfo.systemUptime;
    @synchronized(g_stateLock) {
        if (!force && g_prefsNextRefresh >= 0 && now < g_prefsNextRefresh) return;
        g_prefsNextRefresh = now + kPrefsRefreshInterval;
    }
    CFPreferencesAppSynchronize(kPrefsDomain);
    BOOL pauseEnabled = ReadBoolPreference(kPrefPauseMapRender, YES);
    BOOL filterEnabled = ReadBoolPreference(kPrefFilterMapboxGPS, YES);
    BOOL fastExitEnabled = ReadBoolPreference(kPrefFastExitOnTerminate, YES);
    atomic_store(&g_pauseRenderEnabled, pauseEnabled ? true : false);
    atomic_store(&g_filterMapboxGPSEnabled, filterEnabled ? true : false);
    atomic_store(&g_fastExitEnabled, fastExitEnabled ? true : false);
}

static BOOL IsBoolTypeEncoding(const char *typeEncoding) {
    return typeEncoding && (typeEncoding[0] == 'B' || typeEncoding[0] == 'c') && typeEncoding[1] == '\0';
}

static BOOL VerifyMethodSignature(Method method, NSUInteger expectedArgs, const char *expectedReturn,
    const char *arg2, const char *arg3) {
    if (!method) return NO;
    const char *encoding = method_getTypeEncoding(method);
    if (!encoding) return NO;
    NSMethodSignature *sig = nil;
    @try {
        sig = [NSMethodSignature signatureWithObjCTypes:encoding];
    } @catch (__unused NSException *exception) {
        return NO;
    }
    if (!sig || sig.numberOfArguments != expectedArgs) return NO;
    if (expectedReturn && strcmp(sig.methodReturnType, expectedReturn) != 0) return NO;
    if (arg2) {
        const char *actual = [sig getArgumentTypeAtIndex:2];
        if (strcmp(arg2, "BOOL") == 0) {
            if (!IsBoolTypeEncoding(actual)) return NO;
        } else if (!actual || strcmp(actual, arg2) != 0) {
            return NO;
        }
    }
    if (arg3) {
        const char *actual = [sig getArgumentTypeAtIndex:3];
        if (!actual || strcmp(actual, arg3) != 0) return NO;
    }
    return YES;
}

static BOOL ShouldPauseRenderNow(void) {
    return GVMVietMapShouldPauseRender(
        atomic_load(&g_pauseRenderEnabled),
        atomic_load(&g_appState),
        atomic_load(&g_anySceneForeground)
    ) ? YES : NO;
}

static void EvaluateHeadlessBackground(long *outAppState, BOOL *outAnySceneFG) {
    UIApplication *app = UIApplication.sharedApplication;
    if (!app) {
        if (outAppState) *outAppState = 0;
        if (outAnySceneFG) *outAnySceneFG = YES;
        return;
    }
    long appState = (long)app.applicationState;
    BOOL anyFG = NO;
    for (UIScene *scene in app.connectedScenes) {
        UISceneActivationState st = scene.activationState;
        if (st == UISceneActivationStateForegroundActive || st == UISceneActivationStateForegroundInactive) {
            anyFG = YES;
            break;
        }
    }
    atomic_store(&g_appState, appState);
    atomic_store(&g_anySceneForeground, anyFG ? true : false);
    atomic_store(&g_headlessEvaluated, true);
    if (outAppState) *outAppState = appState;
    if (outAnySceneFG) *outAnySceneFG = anyFG;
}

static GVMTrackedDisplayLinkState *TrackDisplayLink(id displayLink, BOOL defaultRequestedPaused) {
    if (!displayLink) return nil;
    EnsureContainers();
    @synchronized(g_stateLock) {
        GVMTrackedDisplayLinkState *state = objc_getAssociatedObject(displayLink, kDisplayLinkStateKey);
        if (!state) {
            state = [GVMTrackedDisplayLinkState new];
            state.requestedPaused = defaultRequestedPaused;
            objc_setAssociatedObject(displayLink, kDisplayLinkStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [g_trackedDisplayLinks addObject:displayLink];
        }
        return state;
    }
}

static GVMTrackedMetalViewState *TrackMetalView(id view, BOOL defaultRequestedPaused) {
    if (!view) return nil;
    EnsureContainers();
    @synchronized(g_stateLock) {
        GVMTrackedMetalViewState *state = objc_getAssociatedObject(view, kMetalViewStateKey);
        if (!state) {
            state = [GVMTrackedMetalViewState new];
            state.requestedPaused = defaultRequestedPaused;
            state.drawablesReleased = NO;
            objc_setAssociatedObject(view, kMetalViewStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [g_trackedMetalViews addObject:view];
        }
        return state;
    }
}

static void SetDisplayLinkPausedRaw(id displayLink, BOOL paused) {
    if (!displayLink) return;
    SEL sel = @selector(setPaused:);
    @try {
        if (origDisplayLinkSetPaused) {
            origDisplayLinkSetPaused(displayLink, sel, paused);
        } else if ([displayLink respondsToSelector:sel]) {
            Method m = class_getInstanceMethod(object_getClass(displayLink), sel);
            if (VerifyMethodSignature(m, 3, "v", "BOOL", NULL)) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(displayLink, sel, paused);
            }
        }
    } @catch (__unused NSException *exception) {
    }
}

static void SetMetalViewPausedRaw(id view, BOOL paused) {
    if (!view) return;
    SEL sel = @selector(setPaused:);
    @try {
        if (origMTKViewSetPaused) {
            origMTKViewSetPaused(view, sel, paused);
        } else if ([view respondsToSelector:sel]) {
            Method m = class_getInstanceMethod(object_getClass(view), sel);
            if (VerifyMethodSignature(m, 3, "v", "BOOL", NULL)) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(view, sel, paused);
            }
        }
    } @catch (__unused NSException *exception) {
    }
}

static void ReleaseDrawablesIfNeeded(id view, GVMTrackedMetalViewState *state) {
    if (!view || !state || state.drawablesReleased) return;
    SEL sel = NSSelectorFromString(@"releaseDrawables");
    if (![view respondsToSelector:sel]) return;
    Method m = class_getInstanceMethod(object_getClass(view), sel);
    if (!VerifyMethodSignature(m, 2, "v", NULL, NULL)) return;
    state.drawablesReleased = YES;
    @try {
        ((void (*)(id, SEL))objc_msgSend)(view, sel);
    } @catch (__unused NSException *exception) {
    }
}

static id HookedDisplayLinkWithTarget(id self, SEL _cmd, id target, SEL selector) {
    id dl = origDisplayLinkWithTarget(self, _cmd, target, selector);
    if (dl && target) {
        const char *clsName = class_getName(object_getClass(target));
        if (GVMVietMapIsMapboxDisplayLinkTargetClass(clsName)) {
            TrackDisplayLink(dl, NO);
            if (ShouldPauseRenderNow()) {
                SetDisplayLinkPausedRaw(dl, YES);
            }
        }
    }
    return dl;
}

static void HookedDisplayLinkSetPaused(id self, SEL _cmd, BOOL paused) {
    GVMTrackedDisplayLinkState *state = objc_getAssociatedObject(self, kDisplayLinkStateKey);
    if (!state) {
        origDisplayLinkSetPaused(self, _cmd, paused);
        return;
    }
    state.requestedPaused = paused;
    origDisplayLinkSetPaused(self, _cmd, ShouldPauseRenderNow() ? YES : paused);
}

static void HookedMTKViewSetPaused(id self, SEL _cmd, BOOL paused) {
    const char *clsName = class_getName(object_getClass(self));
    if (!GVMVietMapIsMapboxMetalViewClass(clsName)) {
        origMTKViewSetPaused(self, _cmd, paused);
        return;
    }
    GVMTrackedMetalViewState *state = TrackMetalView(self, paused);
    state.requestedPaused = paused;
    BOOL shouldPause = ShouldPauseRenderNow();
    origMTKViewSetPaused(self, _cmd, shouldPause ? YES : paused);
    if (shouldPause) {
        ReleaseDrawablesIfNeeded(self, state);
    } else {
        state.drawablesReleased = NO;
    }
}

static void HookedMTKViewDidMoveToWindow(id self, SEL _cmd) {
    origMTKViewDidMoveToWindow(self, _cmd);
    const char *clsName = class_getName(object_getClass(self));
    if (!GVMVietMapIsMapboxMetalViewClass(clsName)) return;
    BOOL initialPaused = NO;
    SEL isPausedSel = @selector(isPaused);
    if ([self respondsToSelector:isPausedSel]) {
        Method m = class_getInstanceMethod(object_getClass(self), isPausedSel);
        if (VerifyMethodSignature(m, 2, "B", NULL, NULL) || VerifyMethodSignature(m, 2, "c", NULL, NULL)) {
            @try {
                initialPaused = ((BOOL (*)(id, SEL))objc_msgSend)(self, isPausedSel);
            } @catch (__unused NSException *exception) {
                initialPaused = NO;
            }
        }
    }
    GVMTrackedMetalViewState *state = TrackMetalView(self, initialPaused);
    if (ShouldPauseRenderNow()) {
        SetMetalViewPausedRaw(self, YES);
        ReleaseDrawablesIfNeeded(self, state);
    }
}

static void InstallDisplayLinkTargetHook(Class targetCls, NSString *className) {
    if (!targetCls || !className) return;
    @synchronized(g_stateLock) {
        if ([g_hookedDisplayLinkTargets containsObject:className]) return;
    }
    SEL sel = NSSelectorFromString(@"updateWith:");
    Method m = class_getInstanceMethod(targetCls, sel);
    if (!VerifyMethodSignature(m, 3, "v", "@", NULL)) return;
    __block void (*originalUpdate)(id, SEL, id) = NULL;
    IMP wrapper = imp_implementationWithBlock(^(id selfObj, id sender) {
        if (ShouldPauseRenderNow()) {
            if (sender) {
                TrackDisplayLink(sender, NO);
                SetDisplayLinkPausedRaw(sender, YES);
            }
            return;
        }
        if (originalUpdate) {
            originalUpdate(selfObj, sel, sender);
        }
    });
    MSHookMessageEx(targetCls, sel, wrapper, (IMP *)&originalUpdate);
    @synchronized(g_stateLock) {
        [g_hookedDisplayLinkTargets addObject:className];
        g_dlTargetHooked = YES;
    }
}

static void PerformFastExitCleanup(void);
static BOOL ShouldTriggerFastExitNow(void);
static void HookedUIAppTerminateWithStatus(id self, SEL _cmd, int status);
static void GVMVietMapAtExitHandler(void);

static void InstallHooksIfNeeded(void) {
    if (!atomic_load(&g_isVietMap) || !NSThread.isMainThread) return;
    EnsureContainers();

    Class dlClass = NSClassFromString(@"CADisplayLink");
    if (dlClass) {
        if (!g_dlPauseHooked) {
            SEL pauseSel = @selector(setPaused:);
            Method pauseMethod = class_getInstanceMethod(dlClass, pauseSel);
            if (VerifyMethodSignature(pauseMethod, 3, "v", "BOOL", NULL)) {
                MSHookMessageEx(dlClass, pauseSel, (IMP)HookedDisplayLinkSetPaused, (IMP *)&origDisplayLinkSetPaused);
                g_dlPauseHooked = YES;
            }
        }
        if (!g_dlClassHooked) {
            SEL factorySel = @selector(displayLinkWithTarget:selector:);
            Method factoryMethod = class_getClassMethod(dlClass, factorySel);
            Class dlMeta = object_getClass(dlClass);
            if (dlMeta && VerifyMethodSignature(factoryMethod, 4, "@", "@", ":")) {
                MSHookMessageEx(dlMeta, factorySel, (IMP)HookedDisplayLinkWithTarget, (IMP *)&origDisplayLinkWithTarget);
                g_dlClassHooked = YES;
            }
        }
    }

    if (!g_dlTargetHooked) {
        for (NSString *name in @[@"_TtC10MapboxMaps27ForwardingDisplayLinkTarget", @"MapboxMaps.ForwardingDisplayLinkTarget"]) {
            Class cls = NSClassFromString(name);
            if (cls) {
                InstallDisplayLinkTargetHook(cls, name);
            }
        }
    }

    Class mtkClass = NSClassFromString(@"MTKView");
    if (mtkClass) {
        if (!g_mtkPauseHooked) {
            SEL pauseSel = @selector(setPaused:);
            Method pauseMethod = class_getInstanceMethod(mtkClass, pauseSel);
            if (VerifyMethodSignature(pauseMethod, 3, "v", "BOOL", NULL)) {
                MSHookMessageEx(mtkClass, pauseSel, (IMP)HookedMTKViewSetPaused, (IMP *)&origMTKViewSetPaused);
                g_mtkPauseHooked = YES;
            }
        }
        if (!g_mtkMoveHooked) {
            SEL moveSel = @selector(didMoveToWindow);
            Method moveMethod = class_getInstanceMethod(mtkClass, moveSel);
            if (VerifyMethodSignature(moveMethod, 2, "v", NULL, NULL)) {
                MSHookMessageEx(mtkClass, moveSel, (IMP)HookedMTKViewDidMoveToWindow, (IMP *)&origMTKViewDidMoveToWindow);
                g_mtkMoveHooked = YES;
            }
        }
    }

    if (!g_uiAppTerminateHooked) {
        SEL termSel = NSSelectorFromString(@"_terminateWithStatus:");
        Method termMethod = class_getInstanceMethod(UIApplication.class, termSel);
        if (VerifyMethodSignature(termMethod, 3, "v", "i", NULL)) {
            MSHookMessageEx(UIApplication.class, termSel, (IMP)HookedUIAppTerminateWithStatus, (IMP *)&origUIAppTerminateWithStatus);
            g_uiAppTerminateHooked = YES;
            RecordBG(@"bg-fast-exit hook installed on UIApplication._terminateWithStatus:");
        }
    }

    if (g_dlClassHooked && g_dlPauseHooked && g_dlTargetHooked && g_mtkPauseHooked && g_mtkMoveHooked && g_uiAppTerminateHooked) {
        atomic_store(&g_allHooksInstalled, true);
    }
}

static void BGImageLoaded(__unused const struct mach_header *header, __unused intptr_t slide) {
    if (atomic_load(&g_allHooksInstalled)) return;
    bool expected = false;
    if (atomic_compare_exchange_strong(&g_imageRefreshQueued, &expected, true)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            atomic_store(&g_imageRefreshQueued, false);
            InstallHooksIfNeeded();
        });
    }
}

static void ReconcileTrackedObjects(BOOL shouldPause, long appState, BOOL anyFG, BOOL enabled) {
    NSArray *displayLinks = nil;
    NSArray *metalViews = nil;
    @synchronized(g_stateLock) {
        displayLinks = g_trackedDisplayLinks.allObjects;
        metalViews = g_trackedMetalViews.allObjects;
    }

    for (id dl in displayLinks) {
        GVMTrackedDisplayLinkState *state = objc_getAssociatedObject(dl, kDisplayLinkStateKey);
        if (!state) continue;
        SetDisplayLinkPausedRaw(dl, shouldPause ? YES : state.requestedPaused);
    }

    for (id mv in metalViews) {
        GVMTrackedMetalViewState *state = objc_getAssociatedObject(mv, kMetalViewStateKey);
        if (!state) continue;
        SetMetalViewPausedRaw(mv, shouldPause ? YES : state.requestedPaused);
        if (shouldPause) {
            ReleaseDrawablesIfNeeded(mv, state);
        } else {
            state.drawablesReleased = NO;
        }
    }

    BOOL shouldLog = (!g_hasLoggedState && shouldPause) ||
        (g_hasLoggedState && (shouldPause != g_lastLoggedPaused ||
            (appState == 2 && !anyFG && enabled != g_lastLoggedEnabled)));
    if (shouldLog) {
        g_hasLoggedState = YES;
        g_lastLoggedPaused = shouldPause;
        g_lastLoggedEnabled = enabled;
        g_lastLoggedDisplayLinks = displayLinks.count;
        g_lastLoggedMetalViews = metalViews.count;
        RecordBG([NSString stringWithFormat:@"bg-render paused=%d displayLinks=%lu metalViews=%lu app=%ld fgScenes=%d enabled=%d",
            shouldPause ? 1 : 0,
            (unsigned long)displayLinks.count,
            (unsigned long)metalViews.count,
            appState,
            anyFG ? 1 : 0,
            enabled ? 1 : 0]);
    } else if (shouldPause && g_hasLoggedState &&
        (displayLinks.count != g_lastLoggedDisplayLinks || metalViews.count != g_lastLoggedMetalViews)) {
        g_lastLoggedDisplayLinks = displayLinks.count;
        g_lastLoggedMetalViews = metalViews.count;
        RecordBG([NSString stringWithFormat:@"bg-render captured displayLinks=%lu metalViews=%lu paused=1",
            (unsigned long)displayLinks.count,
            (unsigned long)metalViews.count]);
    }
}

BOOL GVMVietMapIsHeadlessBackground(void) {
    if (!atomic_load(&g_isVietMap)) return NO;
    if (NSThread.isMainThread && !atomic_load(&g_headlessEvaluated)) {
        EvaluateHeadlessBackground(NULL, NULL);
    }
    return GVMVietMapShouldPauseRender(true, atomic_load(&g_appState), atomic_load(&g_anySceneForeground)) ? YES : NO;
}

BOOL GVMVietMapBGFilterMapboxGPSEnabled(void) {
    if (!atomic_load(&g_isVietMap)) return YES;
    return atomic_load(&g_filterMapboxGPSEnabled) ? YES : NO;
}

BOOL GVMVietMapBGFastExitOnTerminateEnabled(void) {
    if (!atomic_load(&g_isVietMap)) return YES;
    return atomic_load(&g_fastExitEnabled) ? YES : NO;
}

void GVMVietMapRegisterExitCleanupHandler(void (*handler)(void)) {
    if (!handler) return;
    EnsureContainers();
    @synchronized(g_stateLock) {
        int count = atomic_load(&g_exitCleanupHandlerCount);
        for (int i = 0; i < count; i++) {
            if (g_exitCleanupHandlers[i] == handler) return;
        }
        if (count < 4) {
            g_exitCleanupHandlers[count] = handler;
            atomic_store(&g_exitCleanupHandlerCount, count + 1);
        }
    }
}

static void PerformFastExitCleanup(void) {
    if (atomic_exchange(&g_fastExitCleanupDone, true)) return;
    if (NSThread.isMainThread) {
        ReconcileTrackedObjects(YES, atomic_load(&g_appState), atomic_load(&g_anySceneForeground), YES);
        int count = atomic_load(&g_exitCleanupHandlerCount);
        for (int i = 0; i < count; i++) {
            void (*fn)(void) = g_exitCleanupHandlers[i];
            if (fn) fn();
        }
    }
    @try {
        [NSUserDefaults.standardUserDefaults synchronize];
    } @catch (__unused NSException *exception) {}
    fflush(stdout);
    fflush(stderr);
}

static BOOL ShouldTriggerFastExitNow(void) {
    return GVMVietMapShouldFastExitOnTerminate(
        GVMVietMapBGFastExitOnTerminateEnabled(),
        GVMVietMapIsHeadlessBackground()
    ) ? YES : NO;
}

static void HookedUIAppTerminateWithStatus(id self, SEL _cmd, int status) {
    RefreshPreferences(YES);
    if (NSThread.isMainThread) {
        EvaluateHeadlessBackground(NULL, NULL);
    }
    if (ShouldTriggerFastExitNow()) {
        atomic_store(&g_fastExitArmed, true);
        RecordBG([NSString stringWithFormat:@"bg-fast-exit triggered app=%ld status=%d prepared=%d",
            (long)atomic_load(&g_appState),
            status,
            atomic_load(&g_prepareExitRequested) ? 1 : 0]);
        PerformFastExitCleanup();
        _exit(0);
    }
    if (origUIAppTerminateWithStatus) {
        origUIAppTerminateWithStatus(self, _cmd, status);
    }
}

// Secondary LIFO safety net if any path enters exit()/__cxa_finalize while armed.
// Note: Runner-2027-01-01-201517.ips and 191202.ips prove the 0x8BADF00D hang occurs earlier
// inside UIApplication._terminateWithStatus: -> UIApplicationWillTerminateNotification ->
// MapboxCommon CleanupManager::cleanup(), so HookedUIAppTerminateWithStatus is the primary fix.
static void GVMVietMapAtExitHandler(void) {
    if (atomic_load(&g_fastExitArmed) && atomic_load(&g_fastExitEnabled)) {
        _exit(0);
    }
}

void GVMVietMapRefreshBackgroundRender(void) {
    if (!atomic_load(&g_isVietMap) || !NSThread.isMainThread) return;
    EnsureContainers();
    InstallHooksIfNeeded();
    RefreshPreferences(NO);
    long appState = 0;
    BOOL anyFG = NO;
    EvaluateHeadlessBackground(&appState, &anyFG);
    BOOL enabled = atomic_load(&g_pauseRenderEnabled) ? YES : NO;
    BOOL shouldPause = GVMVietMapShouldPauseRender(enabled, appState, anyFG) ? YES : NO;
    ReconcileTrackedObjects(shouldPause, appState, anyFG, enabled);
}

__attribute__((constructor)) static void InitializeVietMapBGRender(void) {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:kVietMapBundleID]) return;
    atomic_store(&g_isVietMap, true);
    EnsureContainers();
    RefreshPreferences(YES);
    if (!atomic_exchange(&g_atexitRegistered, true)) {
        atexit(GVMVietMapAtExitHandler);
    }
    _dyld_register_func_for_add_image(BGImageLoaded);
    dispatch_async(dispatch_get_main_queue(), ^{
        InstallHooksIfNeeded();
        GVMVietMapRefreshBackgroundRender();

        notify_register_dispatch(GVM_VIETMAP_PREPARE_EXIT_SIGNAL, &g_prepareExitToken, dispatch_get_main_queue(), ^(__unused int token) {
            RefreshPreferences(YES);
            EvaluateHeadlessBackground(NULL, NULL);
            if (!GVMVietMapBGFastExitOnTerminateEnabled() || !GVMVietMapIsHeadlessBackground()) {
                return;
            }
            atomic_store(&g_prepareExitRequested, true);
            atomic_store(&g_fastExitArmed, true);
            RecordBG([NSString stringWithFormat:@"bg-fast-exit prepareExit received app=%ld", (long)atomic_load(&g_appState)]);
            PerformFastExitCleanup();
        });

        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillTerminateNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(__unused NSNotification *note) {
                RefreshPreferences(YES);
                if (ShouldTriggerFastExitNow()) {
                    atomic_store(&g_fastExitArmed, true);
                    RecordBG([NSString stringWithFormat:@"bg-fast-exit willTerminate armed app=%ld", (long)atomic_load(&g_appState)]);
                    PerformFastExitCleanup();
                }
            }];

        NSArray<NSNotificationName> *fgNotifications = @[
            UIApplicationWillEnterForegroundNotification,
            UIApplicationDidBecomeActiveNotification,
            UISceneWillEnterForegroundNotification,
            UISceneDidActivateNotification,
        ];
        NSArray<NSNotificationName> *bgNotifications = @[
            UIApplicationDidEnterBackgroundNotification,
            UISceneDidEnterBackgroundNotification,
            UISceneWillDeactivateNotification,
            UISceneDidDisconnectNotification,
            UISceneWillConnectNotification,
        ];

        for (NSNotificationName name in fgNotifications) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) {
                    RefreshPreferences(YES);
                    atomic_store(&g_prepareExitRequested, false);
                    atomic_store(&g_fastExitArmed, false);
                    atomic_store(&g_fastExitCleanupDone, false);
                    atomic_store(&g_anySceneForeground, true);
                    long appState = UIApplication.sharedApplication ? (long)UIApplication.sharedApplication.applicationState : 0;
                    BOOL enabled = atomic_load(&g_pauseRenderEnabled) ? YES : NO;
                    ReconcileTrackedObjects(NO, appState, YES, enabled);
                    dispatch_async(dispatch_get_main_queue(), ^{
                        GVMVietMapRefreshBackgroundRender();
                    });
                }];
        }
        for (NSNotificationName name in bgNotifications) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) {
                    RefreshPreferences(YES);
                    GVMVietMapRefreshBackgroundRender();
                    dispatch_async(dispatch_get_main_queue(), ^{
                        GVMVietMapRefreshBackgroundRender();
                    });
                }];
        }
    });
}
