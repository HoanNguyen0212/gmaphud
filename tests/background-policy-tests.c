#include "../tweak/background-policy.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    assert(!GVMBackgroundDisconnectDue(100,0));
    assert(!GVMBackgroundDisconnectDue(119.999,100));
    assert(GVMBackgroundDisconnectDue(120,100));
    assert(GVMBackgroundDisconnectDue(125,100));
    assert(!GVMBackgroundDisconnectDue(99,100));
    assert(!GVMBackgroundDisconnectDue(NAN,100));
    assert(!GVMBackgroundDisconnectDue(120,NAN));
    // Auto-exit holds only while neither CarPlay nor the iPhone map is in use.
    assert(GVMBackgroundExitHolds(true,false,false,100,false));
    assert(GVMBackgroundExitHolds(true,false,false,0,true));
    assert(!GVMBackgroundExitHolds(true,false,true,100,false));
    assert(!GVMBackgroundExitHolds(true,false,true,0,true));
    assert(!GVMBackgroundExitHolds(true,true,false,100,true));
    assert(!GVMBackgroundExitHolds(false,false,false,100,true));
    assert(!GVMBackgroundExitHolds(true,false,false,0,false));
    assert(GVMBackgroundSourceLocationActive(true,4,true,10,10000,0));
    assert(GVMBackgroundSourceLocationActive(true,3,true,10,0,10000));
    assert(!GVMBackgroundSourceLocationActive(false,4,true,10,10000,0));
    assert(!GVMBackgroundSourceLocationActive(true,2,true,10,10000,0));
    assert(!GVMBackgroundSourceLocationActive(true,4,false,10,10000,0));
    assert(!GVMBackgroundSourceLocationActive(true,4,true,22,10000,0));
    assert(!GVMBackgroundSourceLocationActive(true,4,true,9,10000,0));
    assert(!GVMBackgroundSourceLocationActive(true,4,true,10,0,0));

    assert(GVMBackgroundLocationAuthorized(3));
    assert(GVMBackgroundLocationAuthorized(4));
    for (int status=-1;status<=2;status++) assert(!GVMBackgroundLocationAuthorized(status));
    assert(!GVMBackgroundLocationAuthorized(5));
    assert(GVMBackgroundNeedsUsageContext(4,true));
    assert(!GVMBackgroundNeedsUsageContext(4,false));
    for (int status=-1;status<=5;status++) {
        if (status!=4) assert(!GVMBackgroundNeedsUsageContext(status,true));
    }
    assert(!GVMBackgroundActive(10,0));
    assert(GVMBackgroundActive(10,10000));
    assert(GVMBackgroundActive(21.999,10000));
    assert(!GVMBackgroundActive(22,10000));
    assert(!GVMBackgroundActive(9,10000));
    assert(!GVMBackgroundActive(NAN,10000));
    assert(GVMBackgroundAnyHostActive(10,10000,0));
    assert(GVMBackgroundAnyHostActive(10,0,10000));
    assert(GVMBackgroundAnyHostActive(22,10000,21000));
    assert(GVMBackgroundAnyHostActive(22,21000,10000));
    assert(!GVMBackgroundAnyHostActive(22,10000,10000));
    assert(!GVMBackgroundAnyHostActive(10,0,0));
    assert(!GVMBackgroundAnyHostActive(10,11000,0));
    assert(!GVMBackgroundAnyHostActive(NAN,10000,10000));
    // v2.1.7 heartbeat resume, adaptive tick cadence, anti-drain guard, shown guard, locked error.
    assert(GVMHeartbeatResumed(10,-1) && GVMHeartbeatResumed(10,NAN));
    assert(GVMHeartbeatResumed(16,10) && !GVMHeartbeatResumed(13,10) && !GVMHeartbeatResumed(15.9,10));
    assert(GVMBackgroundTickInterval(true)==0.9 && GVMBackgroundTickInterval(false)==4.9);
    assert(GVMBackgroundShouldRun(true,false,false));
    assert(GVMBackgroundShouldRun(false,true,false));
    assert(GVMBackgroundShouldRun(false,false,true));
    assert(!GVMBackgroundShouldRun(false,false,false));
    assert(GVMBackgroundProcessShown(42,42));
    assert(!GVMBackgroundProcessShown(42,43) && !GVMBackgroundProcessShown(0,0) && !GVMBackgroundProcessShown(-1,-1));
    assert(GVMBackgroundIsLockedError(true,7,false));
    assert(GVMBackgroundIsLockedError(false,1,true));
    assert(!GVMBackgroundIsLockedError(true,1,false) && !GVMBackgroundIsLockedError(false,7,false));
    assert(GVMBackgroundMayLaunch(15,15,1));
    assert(!GVMBackgroundMayLaunch(14,15,1));
    assert(!GVMBackgroundMayLaunch(100,15,3));
    assert(!GVMBackgroundMayLaunch(NAN,15,0));
    assert(GVMBackgroundRetryDelay(2)>GVMBackgroundRetryDelay(1));
    assert(!GVMBackgroundNewClient(0,17));
    assert(!GVMBackgroundNewClient(17,17));
    assert(!GVMBackgroundNewClient(17,0));
    assert(GVMBackgroundNewClient(17,18));
    assert(GVMBackgroundPermissionAllowed(100,GVMBackgroundPermissionState(100,true)));
    assert(!GVMBackgroundPermissionAllowed(106,GVMBackgroundPermissionState(100,true)));
    assert(!GVMBackgroundPermissionAllowed(99,GVMBackgroundPermissionState(100,true)));
    assert(!GVMBackgroundPermissionAllowed(100,GVMBackgroundPermissionState(100,false)));
    assert(!GVMBackgroundPermissionAllowed(100,0));
    assert(!GVMBackgroundPermissionAllowed(NAN,201));
    assert(GVMBackgroundPermissionState(NAN,true)==0);
    assert(!GVMBackgroundGPSRetryDue(29,30,1,false));
    assert(GVMBackgroundGPSRetryDue(30,30,1,false));
    assert(GVMBackgroundGPSRetryDue(90,90,2,false));
    assert(!GVMBackgroundGPSRetryDue(200,90,3,false));
    assert(!GVMBackgroundGPSRetryDue(30,30,1,true));
    assert(!GVMBackgroundGPSRetryDue(NAN,30,1,false));
    assert(!GVMBackgroundGPSRetryDue(30,NAN,1,false));
    assert(!GVMBackgroundGPSRetryDue(30,0,1,false));
    assert(!GVMBackgroundGPSRetryDue(30,30,0,false));
    // v2.1.8-bgopt1 VietMap Live headless-background optimization policy helpers.
    assert(GVMVietMapShouldPauseRender(true,2,false));
    assert(!GVMVietMapShouldPauseRender(false,2,false));
    assert(!GVMVietMapShouldPauseRender(true,2,true));
    assert(!GVMVietMapShouldPauseRender(true,0,false));
    assert(!GVMVietMapShouldPauseRender(true,1,false));
    assert(!GVMVietMapShouldPauseRender(true,3,false));
    assert(!GVMVietMapShouldPauseRender(true,-1,false));

    assert(GVMVietMapIsPrimaryLocationDelegate("VMLocationEngine.LocationEngine"));
    assert(GVMVietMapIsPrimaryLocationDelegate("_TtC16VMLocationEngine14LocationEngine"));
    assert(!GVMVietMapIsPrimaryLocationDelegate(NULL));
    assert(!GVMVietMapIsPrimaryLocationDelegate(""));
    assert(!GVMVietMapIsPrimaryLocationDelegate("VMLocationEngine.LocationEngine2"));
    assert(!GVMVietMapIsPrimaryLocationDelegate("MapboxMaps.CLLocationManagerDelegateProxy"));
    assert(!GVMVietMapIsPrimaryLocationDelegate("Prefix.VMLocationEngine.LocationEngine"));

    assert(GVMVietMapIsMapboxLocationDelegate("MapboxMaps.CLLocationManagerDelegateProxy"));
    assert(GVMVietMapIsMapboxLocationDelegate("_TtC10MapboxMaps30CLLocationManagerDelegateProxy"));
    assert(!GVMVietMapIsMapboxLocationDelegate(NULL));
    assert(!GVMVietMapIsMapboxLocationDelegate(""));
    assert(!GVMVietMapIsMapboxLocationDelegate("VMLocationEngine.LocationEngine"));
    assert(!GVMVietMapIsMapboxLocationDelegate("MapboxMaps.CLLocationManagerDelegateProxySub"));

    assert(GVMVietMapIsMapboxMetalViewClass("_TtC10MapboxMaps9MetalView"));
    assert(GVMVietMapIsMapboxMetalViewClass("MapboxMaps.MetalView"));
    assert(!GVMVietMapIsMapboxMetalViewClass(NULL));
    assert(!GVMVietMapIsMapboxMetalViewClass(""));
    assert(!GVMVietMapIsMapboxMetalViewClass("MTKView"));
    assert(!GVMVietMapIsMapboxMetalViewClass("FlutterMetalLayer"));
    assert(!GVMVietMapIsMapboxMetalViewClass("MapboxMaps.MetalView2"));

    assert(GVMVietMapIsMapboxDisplayLinkTargetClass("_TtC10MapboxMaps27ForwardingDisplayLinkTarget"));
    assert(GVMVietMapIsMapboxDisplayLinkTargetClass("MapboxMaps.ForwardingDisplayLinkTarget"));
    assert(!GVMVietMapIsMapboxDisplayLinkTargetClass(NULL));
    assert(!GVMVietMapIsMapboxDisplayLinkTargetClass(""));
    assert(!GVMVietMapIsMapboxDisplayLinkTargetClass("CADisplayLink"));
    assert(!GVMVietMapIsMapboxDisplayLinkTargetClass("MapboxMaps.ForwardingDisplayLinkTarget2"));

    // Location lease gating: always allow primary; block Mapbox only when filter on + primary observed.
    assert(GVMVietMapShouldAllowLocationLease(true,true,false,false));
    assert(GVMVietMapShouldAllowLocationLease(true,true,false,true));
    assert(GVMVietMapShouldAllowLocationLease(true,true,true,true));
    assert(!GVMVietMapShouldAllowLocationLease(true,false,true,true));
    assert(GVMVietMapShouldAllowLocationLease(true,false,true,false));
    assert(GVMVietMapShouldAllowLocationLease(false,false,true,true));
    assert(GVMVietMapShouldAllowLocationLease(true,false,false,true));
    assert(GVMVietMapShouldAllowLocationLease(false,false,false,false));

    // Mapbox GPS suppression: requires all 4 conditions.
    assert(GVMVietMapShouldSuppressMapboxGPS(true,true,true,true));
    assert(!GVMVietMapShouldSuppressMapboxGPS(false,true,true,true));
    assert(!GVMVietMapShouldSuppressMapboxGPS(true,false,true,true));
    assert(!GVMVietMapShouldSuppressMapboxGPS(true,true,false,true));
    assert(!GVMVietMapShouldSuppressMapboxGPS(true,true,true,false));
    assert(!GVMVietMapShouldSuppressMapboxGPS(false,false,false,false));

    // v2.1.8-bgopt2 Swift fileprivate/nested/P33/KVO delegate matching & negatives.
    assert(GVMVietMapIsPrimaryLocationDelegate("NSKVONotifying_VMLocationEngine.LocationEngine"));
    assert(GVMVietMapIsPrimaryLocationDelegate("NSKVONotifying__TtC16VMLocationEngine14LocationEngine"));
    assert(GVMVietMapIsPrimaryLocationDelegate("VMLocationEngine.Internal.LocationEngine"));
    assert(GVMVietMapIsPrimaryLocationDelegate("VMLocationEngine.(LocationEngine in _1234ABCD5678EF90)"));
    assert(GVMVietMapIsPrimaryLocationDelegate("_TtC16VMLocationEngineP33_1234567890ABCDEF14LocationEngine"));
    assert(GVMVietMapIsPrimaryLocationDelegate("_TtCC16VMLocationEngine5Outer14LocationEngine"));
    assert(!GVMVietMapIsPrimaryLocationDelegate("NSKVONotifying_VMLocationEngine.LocationEngine2"));
    assert(!GVMVietMapIsPrimaryLocationDelegate("VMLocationEngine.(LocationEngine in _1234)Extra"));
    assert(!GVMVietMapIsPrimaryLocationDelegate("OtherModule.(LocationEngine in _1234)"));
    assert(!GVMVietMapIsPrimaryLocationDelegate("_TtC16VMLocationEngine14LocationEngineExtra"));
    assert(!GVMVietMapIsPrimaryLocationDelegate("NSKVONotifying_MapboxMaps.CLLocationManagerDelegateProxy"));

    assert(GVMVietMapIsMapboxLocationDelegate("NSKVONotifying_MapboxMaps.CLLocationManagerDelegateProxy"));
    assert(GVMVietMapIsMapboxLocationDelegate("NSKVONotifying__TtC10MapboxMaps30CLLocationManagerDelegateProxy"));
    assert(GVMVietMapIsMapboxLocationDelegate("MapboxMaps.Internal.CLLocationManagerDelegateProxy"));
    assert(GVMVietMapIsMapboxLocationDelegate("MapboxMaps.(CLLocationManagerDelegateProxy in _ABCDEF0123456789)"));
    assert(GVMVietMapIsMapboxLocationDelegate("_TtC10MapboxMapsP33_ABCDEF012345678930CLLocationManagerDelegateProxy"));
    assert(GVMVietMapIsMapboxLocationDelegate("_TtCC10MapboxMaps8Location30CLLocationManagerDelegateProxy"));
    assert(!GVMVietMapIsMapboxLocationDelegate("NSKVONotifying_MapboxMaps.CLLocationManagerDelegateProxy2"));
    assert(!GVMVietMapIsMapboxLocationDelegate("MapboxMaps.(CLLocationManagerDelegateProxy in _ABC)Fake"));
    assert(!GVMVietMapIsMapboxLocationDelegate("Other.(CLLocationManagerDelegateProxy in _ABC)"));
    assert(!GVMVietMapIsMapboxLocationDelegate("_TtC10MapboxMaps30CLLocationManagerDelegateProxySub"));
    assert(!GVMVietMapIsMapboxLocationDelegate("MapboxMaps.FakeCLLocationManagerDelegateProxy"));
    assert(!GVMVietMapIsMapboxLocationDelegate("NSKVONotifying_VMLocationEngine.LocationEngine"));

    // Fast exit policy truth table & Darwin signal constants.
    assert(GVMVietMapShouldFastExitOnTerminate(true,true));
    assert(!GVMVietMapShouldFastExitOnTerminate(false,true));
    assert(!GVMVietMapShouldFastExitOnTerminate(true,false));
    assert(!GVMVietMapShouldFastExitOnTerminate(false,false));
    assert(strcmp(GVM_VIETMAP_PREPARE_EXIT_SIGNAL,"com.hoan.gmaphud.vietmap.prepareExit")==0);
    assert(strcmp(GVM_CARPLAY_STATE_SIGNAL,"com.hoan.gmaphud.carplay.state")==0);
    puts("background policy tests passed");
}
