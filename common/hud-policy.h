#ifndef GVM_HUD_POLICY_V2_H
#define GVM_HUD_POLICY_V2_H
#include "cmu-hud-scheduler.h"
#include <math.h>

// Phone relay policy, not a producer. All inputs must refer to the same
// driving session and monotonic clock. Accept only classified, applicable
// signs on the current route. Never pass raw strings as speed values.
typedef struct {
    uint32_t type, value, distance;
    double receivedAt;
} HUDObservation;

// VietMap CarPlay updateMapOverlayData emits roadName at 2..13 s intervals
// (observed max 12.97 s in live road-probe; 6 s gaps when stationary caused
// periodic 1 s dropouts at 5 s TTL). Explicit empty/arrow clears still revoke
// immediately; keep alerts strictly at 5.0 s.
#define GVM_HUD_CURRENT_ROAD_TTL_S 15.0

static inline int HUDRecent(double stamp, double now, double ttl) {
    return isfinite(now) && isfinite(stamp) && stamp>0 && now>=stamp && now-stamp<=ttl;
}

// Never let another call to Publish() make an old observation fresh.
static inline uint64_t HUDObservationStamp(double original, double now) {
    if (!HUDRecent(original,now,5.0) || original>=1099511627.776) return 0;
    return (uint64_t)(original*1000.0);
}

// Input is copied; the current LIMIT and the outgoing speed channel are never changed.
// Caller owns the Google maneuver: clear on end/reroute; currentRoad must be an
// independently confirmed sample of the present road, never a navigation fallback.
static inline GVMHudSchedulerOutput HUDPlan(GVMHudSchedulerState *state,
    GVMHudSchedulerInput in, double roadAt, double limitAt, const HUDObservation *obs,
    size_t count, double now) {
    GVMHudSchedulerOutput out={0};
    if (!state || !isfinite(now)) return out;
    if (!HUDRecent(roadAt,now,GVM_HUD_CURRENT_ROAD_TTL_S)) in.currentRoad=NULL;
    in.alertCount=0;
    if (!obs || count>64) count=0;
    const HUDObservation *sign=NULL;
    int conflict=0;
    for (size_t i=0; i<count; ++i) {
        const HUDObservation *item=obs+i;
        int zone=(item->type==GVM_ALERT_TYPE_RESIDENTIAL_START || item->type==GVM_ALERT_TYPE_RESIDENTIAL_END);
        // Zero is reserved for a confirmed crossing, never for a future speed.
        if (!HUDRecent(item->receivedAt,now,5) || (!zone && !item->distance) ||
            item->distance>GVM_AHEAD_WARNING_DISTANCE_METERS) continue;
        if (item->type==GVM_ALERT_TYPE_SPEED_LIMIT) {
            // First resolve the nearest sign. Do not skip over an intervening
            // rise/equal limit to manufacture a warning for a more distant sign.
            if (!sign || item->distance<sign->distance) {sign=item; conflict=0;}
            else if (sign->distance==item->distance && sign->value!=item->value) conflict=1;
            continue;
        }
        // The zone signal arrives before LIMIT: retain it in free drive only.
        if (in.navIcon && zone) continue;
        GVMHudAlert a;
        if (GVMHudClassifyAlert(item->type,0,item->distance,in.currentLimitKmh,in.navIcon!=0,&a))
            GVMHudInsertAlertCandidate(in.alerts,&in.alertCount,&a);
    }
    if (sign && !conflict && HUDRecent(limitAt,now,10) && in.currentLimitKmh<=140) {
        GVMHudAlert signAlert;
        if (GVMHudClassifyAlert(GVM_ALERT_TYPE_SPEED_LIMIT,sign->value,sign->distance,
                                in.currentLimitKmh,in.navIcon!=0,&signAlert))
            GVMHudInsertAlertCandidate(in.alerts,&in.alertCount,&signAlert);
    }
    if (!in.navIcon && in.alertCount>1 &&
        in.alerts[0].type==GVM_ALERT_TYPE_SPEED_LIMIT &&
        in.alerts[0].dist<=GVM_HUD_CLOSE_URGENT_DIST_M) in.alertCount=1;
    GVMHudSchedulerStep(state,&in,now,&out);
    return out;
}
#endif
