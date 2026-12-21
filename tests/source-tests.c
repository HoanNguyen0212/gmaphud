#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "../common/hud-policy.h"

static GVMHudSchedulerOutput frame(const HUDObservation *obs,size_t n,unsigned limit,double now,double roadAt) {
    GVMHudSchedulerState s={0};
    GVMHudSchedulerInput in={.currentRoad="Lê Lợi",.currentLimitKmh=limit};
    return HUDPlan(&s,in,roadAt,100,obs,n,now);
}
int main(void) {
    // A publisher heartbeat must never change the original observation time.
    assert(HUDObservationStamp(100.25,104.0)==100250);
    assert(HUDObservationStamp(100.25,105.26)==0);
    assert(HUDObservationStamp(102,101)==0);
    assert(HUDObservationStamp(NAN,101)==0);
    HUDObservation crossing={19,0,0,100};
    assert(!strcmp(frame(&crossing,1,60,100,100).text,"Ra khu dân cư"));
    // Alert expires strictly after 5.0 s; road stays fresh through GVM_HUD_CURRENT_ROAD_TTL_S (15.0 s).
    assert(frame(&crossing,1,60,106,0).icon==0);
    assert(frame(&crossing,1,60,106,100).icon==24);
    assert(frame(&crossing,1,60,114.99,100).icon==24);
    assert(frame(&crossing,1,60,115.01,100).icon==0);
    HUDObservation obs[]={{3,60,400,100},{19,90,395,100},{83,30,100,100},{4,40,300,100},{4,50,200,100}};
    GVMHudSchedulerOutput zone=frame(obs,1,80,100,100);
    assert(zone.icon==25 && zone.dist==400 && !strcmp(zone.text,"Vào khu dân cư"));
    zone=frame(obs+1,1,0,100,0);
    assert(zone.icon==25 && zone.dist==395 && !strcmp(zone.text,"Ra khu dân cư"));
    GVMHudSchedulerInput route={.navIcon=2,.navDist=700,.navRoad="Lê Lợi",.currentLimitKmh=80};
    GVMHudSchedulerState s={0};
    assert(HUDPlan(&s,route,0,100,obs,2,100).icon==2);
    assert(HUDPlan(&s,route,0,100,obs,2,104).icon==2);
    route.navIcon=0; route.currentRoad="Lê Lợi";
    assert(HUDPlan(&s,route,104,100,obs,1,104).icon==25);
    obs[0].receivedAt=106; obs[0].distance=310;
    assert(HUDPlan(&s,route,106,100,obs,1,106.5).icon==24);
    obs[0].distance=200;
    assert(HUDPlan(&s,route,106,100,obs,1,106.6).icon==25);
    obs[0]=(HUDObservation){3,0,400,100};
    HUDObservation both[]={{3,0,400,100},{4,50,390,100}};
    GVMHudSchedulerReset(&s);
    assert(!strcmp(HUDPlan(&s,route,100,100,both,2,100).text,"Max 50 km/h"));
    assert(!strcmp(HUDPlan(&s,route,100,100,both,2,102.5).text,"Vào khu dân cư"));
    both[1].distance=200;
    assert(!strcmp(HUDPlan(&s,route,100,100,both,2,103).text,"Max 50 km/h"));
    assert(frame(obs,2,80,106,0).icon==0);
    assert(frame(obs,2,80,106,100).icon==24);
    assert(frame(obs,2,80,116,100).icon==0);
    assert(frame(obs,0,80,100,101).icon==0); // future road alone
    assert(frame(obs,1,80,100,101).icon==25); // valid zone survives
    assert(frame(obs+2,1,60,100,100).icon==25);
    assert(!strstr(frame(obs+2,1,60,100,100).text,"30"));
    assert(!strstr(frame(obs+2,1,60,100,100).text,"Max"));
    GVMHudSchedulerOutput o=frame(obs,4,60,100,100);
    assert(o.icon==25 && !strcmp(o.text,"Max 40 km/h") && o.dist==300);
    o=frame(obs,5,60,100,100);
    assert(o.dist==200 && !strcmp(o.text,"Max 50 km/h"));
    assert(frame(obs+3,1,40,100,100).icon==24);
    assert(frame(obs+3,1,30,100,100).icon==24);
    assert(frame(obs+3,1,0,100,100).icon==24);
    assert(frame(obs+3,1,200,100,100).icon==24);
    assert(frame(obs+3,1,60,111,111).icon==24);
    obs[3].receivedAt=111;assert(frame(obs+3,1,60,111,111).icon==24);
    obs[3].receivedAt=102; assert(frame(obs+3,1,60,100,100).icon==24);
    obs[3].receivedAt=100;obs[3].distance=501;assert(frame(obs+3,1,60,100,100).icon==24);
    obs[3].distance=0;assert(frame(obs+3,1,60,100,100).icon==24);
    obs[3].distance=200;assert(frame(obs+3,2,60,100,100).icon==24);
    obs[3].distance=300;obs[4].value=80;assert(frame(obs+3,2,60,100,100).icon==24);
    puts("source: no invented numbers, independent distance, speed ordering, freshness, conflicts PASS");
    return 0;
}
