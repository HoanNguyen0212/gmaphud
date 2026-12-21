#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "../common/cmu-hud-scheduler.h"

static GVMHudSchedulerOutput tick(GVMHudSchedulerState *s,GVMHudSchedulerInput in,double t) {
    GVMHudSchedulerOutput out;
    GVMHudSchedulerStep(s,&in,t,&out);
    return out;
}
static void names(void) {
    GVMHudSchedulerState s={0};
    GVMHudSchedulerInput in={.currentRoad="? ? Ho Chi Minh / Nguyen Tat"};
    GVMHudSchedulerOutput o=tick(&s,in,1);
    assert(!strcmp(o.text,"Ho Chi Minh"));
    in.currentRoad="? d. Hung Vuong";
    assert(!strcmp(tick(&s,in,2).text,"Hung Vuong"));
    in.currentRoad="Đường chưa đặt tên";
    assert(tick(&s,in,3).icon==0);
    in.currentRoad="Trần Hưng Đạo";
    in.navIcon=2; in.navDist=300; in.navRoad="Unknown";
    o=tick(&s,in,4); assert(!*o.text && o.icon==2 && o.dist==300);
    in.navRoad="? ? Ho Chi Minh / Nguyen Tat";
    assert(!strcmp(tick(&s,in,5).text,"Ho Chi Minh"));
    in.navRoad="Nguyễn Văn Cừ";
    o=tick(&s,in,6); assert(!strcmp(o.text,"Nguyên Văn Cư"));
    in.navRoad="Tên ? lỗi";
    assert(!*tick(&s,in,7).text);
    in.navRoad="Đại lộ Nguyễn Tất Thành";
    assert(!strcmp(tick(&s,in,8).text,"ĐL Nguyên Tât Thành"));
    in.navRoad="QL 14 / CT 01";
    assert(!strcmp(tick(&s,in,9).text,"QL 14 / CT 01"));
    in.navRoad="   Đ. Lê   Lợi  ";
    assert(!strcmp(tick(&s,in,10).text,"Lê Lơi"));
    puts("names: current vs turn, old damaged prefixes, placeholders, UTF-8, 21-char fit PASS");
}
static void navigation(void) {
    GVMHudSchedulerState s={0};
    GVMHudSchedulerInput in={.navRoad="Lê Lợi",.navIcon=2,.navDist=1000,.currentSpeedKmh=40,.currentRoad="Trần Hưng Đạo"};
    GVMHudSchedulerOutput o=tick(&s,in,1);
    assert(o.icon==2 && !strcmp(o.text,"Lê Lơi"));
    assert(tick(&s,in,6.99).icon==2);
    in.navDist=850; o=tick(&s,in,7);
    assert(o.icon==24 && o.dist==0 && !strcmp(o.text,"Trân Hưng Đao"));
    assert(tick(&s,in,9.49).icon==24);
    assert(tick(&s,in,9.5).icon==2);
    in.navDist=799;assert(!tick(&s,in,16).longStretchActive);
    in.navDist=400; in.alertCount=1;
    assert(GVMHudClassifyAlert(GVM_ALERT_TYPE_SPEED_LIMIT,40,300,60,1,&in.alerts[0]));
    o=tick(&s,in,17);assert(o.icon==25 && o.dist==300 && !strcmp(o.text,"Max 40 km/h"));
    o=tick(&s,in,19.5);assert(o.icon==2 && o.dist==400 && !strcmp(o.text,"Lê Lơi"));
    assert(tick(&s,in,22.49).icon==2);
    assert(tick(&s,in,22.5).icon==25);
    assert(tick(&s,in,24.49).icon==25);
    assert(tick(&s,in,24.5).icon==2);
    const int speeds[]={40,65,90}; const unsigned locks[]={150,250,350};
    for(int i=0;i<3;i++) {
        GVMHudSchedulerReset(&s); in.currentSpeedKmh=speeds[i];in.navDist=locks[i]+1;
        tick(&s,in,30);assert(tick(&s,in,33).icon==25);
        in.navDist=locks[i];o=tick(&s,in,33.1);
        assert(o.turnLocked && o.icon==2 && !strcmp(o.text,"Lê Lơi"));
        in.navDist+=30; assert(tick(&s,in,37).turnLocked);
    }
    puts("navigation: 6/2.5 s, 1000/800 m, alerts 3/2 s, locks 150/250/350 m PASS");
}
static void free_drive(void) {
    GVMHudSchedulerState s={0};
    GVMHudSchedulerInput in={.currentRoad="Trần Hưng Đạo",.alertCount=1};
    assert(GVMHudClassifyAlert(GVM_ALERT_TYPE_SPEED_LIMIT,40,300,60,0,&in.alerts[0]));
    assert(tick(&s,in,5).icon==25);
    assert(tick(&s,in,7.49).icon==25);
    GVMHudSchedulerOutput o=tick(&s,in,7.5);
    assert(o.icon==24 && o.dist==0 && !strcmp(o.text,"Trân Hưng Đao"));
    in.alerts[0].dist=200; o=tick(&s,in,7.6);
    assert(o.icon==25 && o.dist==200);
    in.alertCount=0; assert(tick(&s,in,7.7).icon==24);
    in.currentRoad=NULL; assert(tick(&s,in,8).icon==0);
    puts("free drive: distant warning alternates with road, close warning stays, expiry clears PASS");
}
int main(void) {names(); navigation(); free_drive(); return 0;}
