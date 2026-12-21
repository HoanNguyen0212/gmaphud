#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "../common/hud-policy.h"

// RX packets only. A zone is a label, not a numeric sign. No inferred road,
// future samples, or GPS. Speed data on the current channel is held separately.
int main(void) {
    GVMHudSchedulerInput in={0}; GVMHudSchedulerState s={0};
    HUDObservation a={0}; double limitAt=0,prev=0;
    unsigned ms,kind,value,d,rows=0,zone=0,speed=0,clears=0,limits=0;
    while(scanf("%u %u %u %u",&ms,&kind,&value,&d)==4) {
        double now=ms/1000.; assert(now>=prev);prev=now; ++rows;
        if(kind==1){in.currentLimitKmh=value;limitAt=now;++limits;}
        else if(kind==0){a=(HUDObservation){0};++clears;}
        else {a=(HUDObservation){kind,value,d,now};}
        GVMHudSchedulerOutput o=HUDPlan(&s,in,0,limitAt,&a,1,now);
        if(kind==3 || kind==19){++zone;
            assert(o.icon==GVM_HUD_ICON_VIETMAP_ALERT && o.dist==d);
            assert(!strcmp(o.text,kind==3?"Vào khu dân cư":"Ra khu dân cư"));}
        if(kind==4){char expected[48]; ++speed;
            snprintf(expected,sizeof(expected),"Max %u km/h",value);
            assert(o.icon==25 && !strcmp(o.text,expected) && o.dist==d);}
        if(!kind) assert(o.icon==0);
    }
    assert(feof(stdin) && rows && rows==zone+speed+clears+limits);
    printf("%u RX: %u LIMIT, %u zone-only, %u explicit Max, %u clears PASS\n",rows,limits,zone,speed,clears);
}
