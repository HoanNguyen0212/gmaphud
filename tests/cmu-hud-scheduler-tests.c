#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "../common/cmu-hud-scheduler.h"

static void test_current_road_rejects_garbage(void) {
    GVMHudSchedulerState st={0}; GVMHudSchedulerInput in={0}; GVMHudSchedulerOutput out={0};
    in.currentSpeedKmh=-1; in.currentRoad="duong chua dat ten";
    GVMHudSchedulerStep(&st,&in,1.0,&out);
    assert(out.icon==GVM_HUD_ICON_NONE && out.text[0]==0);
}
static void test_turn_lock_thresholds(void) {
    uint32_t enter=0, exit=0;
    GVMHudTurnLockThresholds(-1, &enter, &exit);
    assert(enter==GVM_HUD_LOCK_CITY_ENTER_M && exit==GVM_HUD_LOCK_CITY_EXIT_M);
    GVMHudTurnLockThresholds(50, &enter, &exit);
    assert(enter==GVM_HUD_LOCK_CITY_ENTER_M && exit==GVM_HUD_LOCK_CITY_EXIT_M);
    GVMHudTurnLockThresholds(51, &enter, &exit);
    assert(enter==GVM_HUD_LOCK_HIGHWAY_ENTER_M && exit==GVM_HUD_LOCK_HIGHWAY_EXIT_M);
    GVMHudTurnLockThresholds(75, &enter, &exit);
    assert(enter==GVM_HUD_LOCK_HIGHWAY_ENTER_M && exit==GVM_HUD_LOCK_HIGHWAY_EXIT_M);
    GVMHudTurnLockThresholds(76, &enter, &exit);
    assert(enter==GVM_HUD_LOCK_EXPRESS_ENTER_M && exit==GVM_HUD_LOCK_EXPRESS_EXIT_M);
}
static void test_straight_never_turn_locks(void) {
    GVMHudSchedulerState st={0}; GVMHudSchedulerInput in={0}; GVMHudSchedulerOutput out={0};
    in.navIcon=GVM_HUD_ICON_STRAIGHT; in.navDist=50; in.currentSpeedKmh=40; in.navRoad="Main Street";
    GVMHudSchedulerStep(&st,&in,1.0,&out);
    assert(!out.turnLocked && out.icon==GVM_HUD_ICON_STRAIGHT);
}
static void test_free_drive_road_icon(void) {
    GVMHudSchedulerState st={0}; GVMHudSchedulerInput in={0}; GVMHudSchedulerOutput out={0};
    in.currentSpeedKmh=-1; in.currentRoad="Duong Tran Hung Dao";
    GVMHudSchedulerStep(&st,&in,1.0,&out);
    assert(out.icon==GVM_HUD_ICON_CURRENT_ROAD && out.dist==0 && out.text[0]);
}
static void test_utf8_fitter_limit(void) {
    char out[GVM_HUD_MAX_TEXT_BYTES];
    size_t n=GVMHudFitTextUTF8("Duong Nguyen Trai Noi Dai Phia Dong",GVM_HUD_MAX_DISPLAY_CHARS,0,out,sizeof(out));
    assert(n>0 && GVMHudUtf8CodepointCount(out,n)<=GVM_HUD_MAX_DISPLAY_CHARS);
}
static void test_alert_and_turn_alternation(void) {
    GVMHudSchedulerState st={0}; GVMHudSchedulerInput in={0}; GVMHudSchedulerOutput out={0};
    in.navIcon=2; in.navDist=1000; in.currentSpeedKmh=70; in.navRoad="Oak Street";
    in.alertCount=1; in.alerts[0].type=GVM_ALERT_TYPE_SPEED_CAMERA;
    in.alerts[0].dist=250; in.alerts[0].isUrgent=1;
    snprintf(in.alerts[0].label,sizeof(in.alerts[0].label),"Camera");
    GVMHudSchedulerStep(&st,&in,1.0,&out);
    assert(out.phase==GVM_HUD_PHASE_NAV && out.icon==2);
    GVMHudSchedulerStep(&st,&in,4.1,&out);
    assert(out.phase==GVM_HUD_PHASE_ALERT0 && out.icon==GVM_HUD_ICON_VIETMAP_ALERT);
}
static void test_long_stretch_road_alternates(void) {
    GVMHudSchedulerState st={0}; GVMHudSchedulerInput in={0}; GVMHudSchedulerOutput out={0};
    in.navIcon=2; in.navDist=1500; in.currentSpeedKmh=80; in.navRoad="Target Road"; in.currentRoad="Current Road";
    GVMHudSchedulerStep(&st,&in,1.0,&out);
    assert(out.icon==2 && out.phase==GVM_HUD_PHASE_NAV);
    GVMHudSchedulerStep(&st,&in,7.1,&out);
    assert(out.icon==GVM_HUD_ICON_CURRENT_ROAD && out.dist==0);
}
static void test_alert_label_bounded(void) {
    GVMHudAlert alert;
    assert(GVMHudClassifyAlert(GVM_ALERT_TYPE_SPEED_CAMERA,80,250,80,1,&alert));
    assert(alert.label[0] && GVMHudUtf8CodepointCount(alert.label,strlen(alert.label))<=GVM_HUD_MAX_DISPLAY_CHARS);
}
int main(void) {
    test_current_road_rejects_garbage(); test_turn_lock_thresholds(); test_straight_never_turn_locks(); test_free_drive_road_icon();
    test_utf8_fitter_limit(); test_alert_and_turn_alternation(); test_long_stretch_road_alternates(); test_alert_label_bounded();
    puts("cmu-hud-scheduler-tests: PASS (8 cases)"); return 0;
}
