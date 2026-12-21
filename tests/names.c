#include <assert.h>
#include <string.h>
#include <stdio.h>
#include "../common/cmu-hud-scheduler.h"

// Anonymity: input strings are supplied via stdin, output is never logged to disk.
// Reuse maneuver strings to test both renderers, NOT as a source of current names.
int main(void) {
    char input[4096];
    while(fgets(input,sizeof(input),stdin)) {
        input[strcspn(input,"\r\n")]=0;
        GVMHudSchedulerInput in={.currentRoad=input};
        GVMHudSchedulerOutput a,b; GVMHudSchedulerState s={0};
        GVMHudSchedulerStep(&s,&in,1.0,&a);
        in.navRoad=input;in.navIcon=2;in.navDist=90;in.currentRoad="Independent";
        GVMHudSchedulerStep(&s,&in,2.0,&b);
        assert(!strcmp(a.text,b.text) && b.icon==2 && b.dist==90 && b.turnLocked);
        assert(!strchr(a.text,'?') && a.dist==0 && a.icon==(a.text[0] ? 24 : 0));
        assert(GVMHudUtf8CodepointCount(b.text,strlen(b.text))<=GVM_HUD_MAX_DISPLAY_CHARS);
        puts(a.text);
    }
    return ferror(stdin) ? 1 : 0;
}
