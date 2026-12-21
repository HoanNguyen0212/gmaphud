#import <Foundation/Foundation.h>
#include <assert.h>
#include <stdio.h>
#import "vietmap-road-probe.h"
#import "hud-current-road.h"
#include "../common/hud-policy.h"

// Synthetic fixtures only. A match is not evidence about VietMap's real schema.
int main(void) {
    @autoreleasepool {
        NSDictionary *turn=@{@"guide":@{@"streetName":@"Next"},@"nextStreetName":@"Next",@"roadName":@"Other"};
        assert(GVMHUDCurrentRoad(turn,NO)==nil);
        assert([GVMHUDCurrentRoad(turn,YES) isEqualToString:@""]);
        for (NSString *k in @[@"currentRoadName",@"currentStreetName",@"currentRoad",@"currentStreet",@"current_road_name",@"current_street_name"]) {
            assert([GVMHUDCurrentRoad(@{k:@"  Trần Phú  "},NO) isEqualToString:@"Trần Phú"]);
            assert([GVMHUDCurrentRoad(@{k:NSNull.null},NO) isEqualToString:@""]);
        }
        NSDictionary *ambiguous=@{@"currentRoadName":@"A",@"currentStreetName":@"B"};
        assert([GVMHUDCurrentRoad(ambiguous,NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"currentRoadName":@"A\nB"},NO) isEqualToString:@""]);
        puts("current-road: explicit, no maneuver fallback, clear, conflict, control chars PASS");
        // Synthetic overlay structures, never logged phone samples.
        NSDictionary *wrapped=@{@"currentRoad":@{@"name":@"  Lê Lợi  "},
                                @"roadName":@"Other",@"guide":@{@"streetName":@"Next"}};
        assert([GVMHUDCurrentRoad(wrapped,NO) isEqual:@"Lê Lợi"]);
        assert([GVMHUDCurrentRoad(@{@"currentStreet":@{@"streetName":@"Trần Phú"}},YES) isEqual:@"Trần Phú"]);
        assert([GVMHUDCurrentRoad(@{@"current_road":@{@"road_name":@"QL 14"}},NO) isEqual:@"QL 14"]);
        assert([GVMHUDCurrentRoad(@{@"current_street":@"Trần Phú"},NO) isEqual:@"Trần Phú"]);
        assert([GVMHUDCurrentRoad(@{@"currentRoadInfo":@{@"roadName":@"Quốc lộ 1"}},NO) isEqual:@"Quốc lộ 1"]);
        assert([GVMHUDCurrentRoad(@{@"currentStreetInfo":@{@"name":@"A", @"streetName":@"A"}},YES) isEqual:@"A"]);
        assert([GVMHUDCurrentRoad(@{@"currentRoadName":@"A", @"currentRoad":@{@"name":@"B"}},NO) isEqual:@""]);
        assert([GVMHUDCurrentRoad(@{@"currentRoad":@{@"name":@"A", @"roadName":@"B"}},NO) isEqual:@""]);
        assert([GVMHUDCurrentRoad(@{@"currentRoad":@{@"name":@"A", @"roadName":NSNull.null}},NO) isEqual:@""]);
        assert([GVMHUDCurrentRoad(@{@"currentRoad":@{@"nextStreetName":@"B"}},NO) isEqual:@""]);
        assert([GVMHUDCurrentRoad(@{@"currentStreet":@{@"streetName":@"X\nY"}},NO) isEqual:@""]);
        assert([GVMHUDCurrentRoad(@{@"currentRoadName":@{@"name":@"X"}},NO) isEqual:@""]);
        assert([GVMHUDCurrentRoad(@{@"currentRoadInfo":@"Not a road object"},NO) isEqual:@""]);
        assert(!GVMHUDCurrentRoad(@{@"road":@{@"name":@"Road"}, @"guide":wrapped, @"streetName":@"Next",
                                    @"currentLocation":@{@"name":@"Location"},@"nextRoad":wrapped},NO));
        assert([GVMHUDCurrentRoad(@{@"guide":wrapped},YES) isEqual:@""]);
        puts("current-road: scoped object / conflict / no navigation or location fallback PASS");
        NSMutableDictionary *nestedState=[NSMutableDictionary dictionary];
        NSDictionary *privatePatch=@{@"currentRoad":@{@"name":@"Private A", @"lat":@11.22, @"secret":@"X"},
                                     @"guide":@{@"streetName":@"Next"}, @"currentRoad.name":@"Fake"};
        NSString *shape=GVMRoadProbeLine(privatePatch,NO,nestedState,1000,1001);
        assert([shape isEqual:@"road-probe patch currentRoad=object currentRoad.name=first"]);
        assert([GVMRoadProbeLine(@{@"currentRoad":@{@"name":@"Private B"}},NO,nestedState,1000,1001.1)
            isEqual:@"road-probe patch currentRoad=object currentRoad.name=changed"]);
        assert([GVMRoadProbeLine(@{@"currentRoad":NSNull.null},NO,nestedState,1000,1001.2)
            isEqual:@"road-probe patch currentRoad=null"]);
        assert([GVMRoadProbeLine(privatePatch,NO,nestedState,1000,1001.3)
            isEqual:@"road-probe patch currentRoad=object currentRoad.name=first"]);
        assert([GVMRoadProbeLine(@{@"road":@{@"name":@"Candidate"}},YES,nestedState,1000,1004)
            isEqual:@"road-probe replace road=object road.name=first"]);
        assert(!GVMHUDCurrentRoad(@{@"road":@{@"name":@"Candidate"}},NO));
        assert(!GVMRoadProbeLine(privatePatch,NO,nestedState,1000,1180) && !nestedState.count);
        puts("road-probe: scoped child labels, privacy, clears, lifecycle PASS");
        // A current-position container may carry road metadata. Neither a
        // location name nor a generic address is a street. No raw location log.
        NSDictionary *place=@{@"currentPosition":@{@"roadName":@"Trần Phú",@"name":@"POI",@"lat":@0},
                               @"guide":@{@"streetName":@"Lê Lợi"}};
        NSString *roadAtPosition=GVMHUDCurrentRoad(place,NO);
        assert([roadAtPosition isEqual:@"Trần Phú"]);
        assert([GVMHUDCurrentRoad(@{@"currentLocation":@{@"currentStreetName":@"QL 14"}},NO) isEqual:@"QL 14"]);
        assert(!GVMHUDCurrentRoad(@{@"currentPosition":@{@"name":@"POI",@"latitude":@1}},NO));
        assert(!GVMHUDCurrentRoad(@{@"currentLocation":@{@"address":@"Not a street"}},NO));
        assert(!GVMHUDCurrentRoad(@{@"destination":@{@"roadName":@"Off route"}},NO));
        assert([GVMHUDCurrentRoad(@{@"currentRoadName":@"A",@"currentPosition":@{@"roadName":@"B"}},NO) isEqual:@""]);
        assert([GVMHUDCurrentRoad(@{@"currentPosition":@{@"streetName":NSNull.null}},NO) isEqual:@""]);
        NSString *locationShape=GVMRoadProbeLine(place,NO,[NSMutableDictionary dictionary],1000,1001);
        assert([locationShape isEqual:@"road-probe patch currentPosition.roadName=first"]);
        // Feed the real parser into the real planner, bypassing iOS IPC only.
        GVMHudSchedulerState plan={0};
        GVMHudSchedulerInput input={.currentRoad=roadAtPosition.UTF8String,.currentSpeedKmh=40};
        GVMHudSchedulerOutput frame=HUDPlan(&plan,input,1,0,NULL,0,1);
        assert(frame.icon==GVM_HUD_ICON_CURRENT_ROAD && frame.dist==0 && strlen(frame.text));
        assert(HUDPlan(&plan,input,1,0,NULL,0,15.99).icon==GVM_HUD_ICON_CURRENT_ROAD);
        assert(HUDPlan(&plan,input,1,0,NULL,0,16.01).icon==GVM_HUD_ICON_NONE);
        input.navRoad="Lê Lợi"; input.navIcon=2; input.navDist=1200;
        assert(HUDPlan(&plan,input,10,0,NULL,0,10).icon==2);
        frame=HUDPlan(&plan,input,16,0,NULL,0,16);
        assert(frame.icon==GVM_HUD_ICON_CURRENT_ROAD && frame.dist==0 && !strcmp(frame.text,"Trân Phú"));
        input.navDist=100;
        frame=HUDPlan(&plan,input,17,0,NULL,0,17);
        assert(frame.icon==2 && frame.dist==100 && !strcmp(frame.text,"Lê Lơi"));
        puts("current-road: position-only street fields, planner TTL, cruise and near turn PASS");
        NSMutableDictionary *state=[NSMutableDictionary dictionary];
        NSDictionary *sample=@{@"currentRoadName":@"Đường thử A", @"latitude":@12.345,
                               @"guide":@{@"streetName":@"Next"}, @"token":@"private"};
        NSString *line=GVMRoadProbeLine(sample,NO,state,1000,1001);
        assert([line isEqual:@"road-probe patch currentRoadName=first"]);
        assert([GVMRoadProbeLine(@{@"guide":sample,@"nextStreetName":@"X"},NO,state,1000,1004)
                isEqual:@"road-probe patch none"]);
        assert([GVMRoadProbeLine(sample,NO,state,1000,1007)
                isEqual:@"road-probe patch currentRoadName=same"]);
        assert([GVMRoadProbeLine(@{@"currentRoadName":@"Đường thử B"},NO,state,1000,1010)
                isEqual:@"road-probe patch currentRoadName=changed"]);
        puts("road-probe: allowlist, partial patches and transitions PASS");

        // An absent, expired or future gate cannot log; opening a fresh gate forgets previous values.
        assert(!GVMRoadProbeLine(sample,NO,state,0,1011) && !state.count);
        assert(!GVMRoadProbeLine(sample,NO,state,1012,1011));
        assert(!GVMRoadProbeLine(sample,NO,state,NAN,1011));
        assert(!GVMRoadProbeLine(sample,NO,state,1012,INFINITY));
        assert(!GVMRoadProbeLine(nil,NO,state,1012,1014));
        assert([GVMRoadProbeLine(sample,NO,state,1012,1191.9) isEqual:@"road-probe patch currentRoadName=first"]);
        assert(!GVMRoadProbeLine(sample,NO,state,1012,1192) && !state.count);
        assert(GVMRoadProbeLine(sample,NO,state,1200,1201));
        assert([GVMRoadProbeLine(sample,NO,state,1202,1203) isEqual:@"road-probe patch currentRoadName=first"]);
        assert([GVMRoadProbeLine(@{},YES,state,1202,1206) isEqual:@"road-probe replace none"]);
        assert([GVMRoadProbeLine(sample,NO,state,1202,1209) isEqual:@"road-probe patch currentRoadName=first"]);
        puts("road-probe: opt-in gate, expiry and replacement PASS");

        NSDictionary *types=@{@"currentRoadName":NSNull.null,@"currentStreetName":@"",@"street":@42,
                              @"roadName":[@"" stringByPaddingToLength:140 withString:@"Y" startingAtIndex:0],
                              @"currentRoad":@{@"name":@"Private",@"address":@"Hidden",@"lat":@10.12}};
        assert([GVMRoadProbeLine(types,NO,state,1202,1212) isEqual:
                @"road-probe patch currentRoadName=null currentStreetName=empty currentRoad=object currentRoad.name=first roadName=long street=other"]);
        assert([GVMRoadProbeLine(sample,NO,state,1202,1215) isEqual:@"road-probe patch currentRoadName=first"]);
        puts("road-probe: redaction and type guards PASS");

        // Repeated steady callbacks are cheap; actual changes must not be lost to debounce.
        assert(!GVMRoadProbeLine(sample,NO,state,1202,1215.1));
        assert([GVMRoadProbeLine(@{@"currentRoadName":@"B"},NO,state,1202,1215.2)
                isEqual:@"road-probe patch currentRoadName=changed"]);
        assert([GVMRoadProbeLine(@{@"currentRoadName":@"B"},NO,state,1202,1218.2)
                isEqual:@"road-probe patch currentRoadName=same"]);
        NSUInteger emitted=0;
        for (NSUInteger i=0;i<500;i++) {
            NSDictionary *noisy=@{@"currentRoadName":(i%2 ? @"A" : @"B")};
            if (GVMRoadProbeLine(noisy,NO,state,1300,1300+0.05*i)) emitted++;
        }
        assert(emitted==90);
        puts("road-probe: duplicate suppression and session limit PASS");

        // Use an actual marker in the test directory, not a simulated filesystem.
        NSString *directory=[NSProcessInfo.processInfo.environment objectForKey:@"TMPDIR"] ?: NSTemporaryDirectory();
        NSString *marker=[directory stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSFileManager *fm=NSFileManager.defaultManager;
        NSTimeInterval now=NSDate.date.timeIntervalSince1970;
        assert(!GVMRoadProbeGate(marker,now));
        assert(!GVMRoadProbeGate(directory,now));
        assert([fm createFileAtPath:marker contents:[NSData data] attributes:nil]);
        NSTimeInterval stamp=GVMRoadProbeGate(marker,NSDate.date.timeIntervalSince1970+1);
        assert(stamp>0 && GVMRoadProbeGate(marker,stamp+179)==stamp);
        assert(!GVMRoadProbeGate(marker,stamp-1));
        assert(!GVMRoadProbeGate(marker,stamp+180));
        assert([fm removeItemAtPath:marker error:NULL]);
        assert(!GVMRoadProbeGate(marker,stamp+1));
        puts("road-probe: real marker lifecycle PASS");

        // Full key/type schema probe (V2.1.3): captures arbitrary keys + transitions, never raw values.
        NSMutableDictionary *schemaState = [NSMutableDictionary dictionary];
        NSDictionary *overlayPayload = @{
            @"speed": @42,
            @"speedLimit": @60,
            @"isNight": @YES,
            @"curStreet": @"Trần Phú",
            @"lat": @13.9812,
            @"rawJson": @"{\"subStreet\":\"Lê Lợi\",\"code\":7}",
            @"iconB64": [@"" stringByPaddingToLength:80 withString:@"A" startingAtIndex:0],
            @"alerts": @[@{@"id": @1, @"label": @"Khu dân cư"}],
            @"nested": @{@"deep": @{@"a": @1, @"b": @"Hidden", @"deeper": @{@"x": @1, @"y": @2}}},
            @"Trần Phú": @"SecretAsKey",
            @"10.823,106.629": @123,
            @"8B31EDA8-C437-4258-9C1F-D14E68BD469D": @"UUIDKey",
            @42: @"NonStringKey"
        };
        NSString *s1 = GVMRoadProbeSchemaLine(@"overlay:patch", overlayPayload, schemaState, 2000, 2001);
        assert(s1 != nil);
        assert([s1 hasPrefix:@"road-schema overlay:patch {"]);
        assert([s1 containsString:@"speed=num"]);
        assert([s1 containsString:@"isNight=bool"]);
        assert([s1 containsString:@"curStreet=txt:first"]);
        assert([s1 containsString:@"lat=num"]);
        assert([s1 containsString:@"rawJson=json:{code=num,subStreet=txt:first}"]);
        assert([s1 containsString:@"iconB64=b64"]);
        assert([s1 containsString:@"alerts=arr[1]{id=num,label=txt:first}"]);
        assert([s1 containsString:@"nested={deep={a=num,b=txt:first,deeper=obj(2)}}"]);
        assert([s1 containsString:@"<key>=txt"]);
        assert([s1 containsString:@"<nonstr:1>"]);
        // Privacy invariant: zero raw values, coordinates, street names, or unsafe keys.
        for (NSString *forbidden in @[@"Trần", @"Phú", @"Lê", @"Lợi", @"13.98", @"10.823", @"106.629",
                                      @"Secret", @"Hidden", @"UUIDKey", @"8B31EDA8", @"NonStringKey", @"Khu"]) {
            assert(![s1 containsString:forbidden]);
        }
        // Steady duplicate is suppressed.
        assert(GVMRoadProbeSchemaLine(@"overlay:patch", overlayPayload, schemaState, 2000, 2002) == nil);
        // Street change emits :changed without leaking new street text.
        NSMutableDictionary *overlay2 = [overlayPayload mutableCopy];
        [overlay2 setObject:@"Phan Đình Phùng" forKey:@"curStreet"];
        NSString *s2 = GVMRoadProbeSchemaLine(@"overlay:patch", overlay2, schemaState, 2000, 2002.5);
        assert(s2 != nil && [s2 containsString:@"curStreet=txt:changed"] && ![s2 containsString:@"Phan"]);
        // Cooldown (>=2 emissions, <3s) suppresses rapid churn WITHOUT losing transition once cooldown expires.
        NSMutableDictionary *overlay3 = [overlay2 mutableCopy];
        [overlay3 setObject:@"Nguyễn Huệ" forKey:@"curStreet"];
        assert(GVMRoadProbeSchemaLine(@"overlay:patch", overlay3, schemaState, 2000, 2003.0) == nil);
        NSString *s3 = GVMRoadProbeSchemaLine(@"overlay:patch", overlay3, schemaState, 2000, 2006.0);
        assert(s3 != nil && [s3 containsString:@"curStreet=txt:changed"] && ![s3 containsString:@"Nguyễn"]);
        // Wide payload (30 keys) does not truncate alphabetically late roadName/streetName keys.
        NSMutableDictionary *wide = [NSMutableDictionary dictionary];
        for (NSUInteger i = 0; i < 28; i++) {
            [wide setObject:@(i) forKey:[NSString stringWithFormat:@"attr_%02lu_metric", (unsigned long)i]];
        }
        [wide setObject:@"Đường Võ Nguyên Giáp" forKey:@"roadName"];
        [wide setObject:@"Phạm Văn Đồng" forKey:@"streetName"];
        NSString *sw = GVMRoadProbeSchemaLine(@"overlay:wide", wide, schemaState, 2000, 2006.5);
        assert(sw != nil && [sw containsString:@"roadName=txt:first"] && [sw containsString:@"streetName=txt:first"]);
        assert(![sw containsString:@"Giáp"] && ![sw containsString:@"Đồng"]);
        // Location EventChannel scope is independent and never leaks lat/lon.
        NSString *locScope = GVMRoadProbeScopeEvent(@"vn.vietmap/location_engine_updates");
        assert([locScope isEqualToString:@"event:vn.vietmap/location_engine_updates"]);
        NSString *ev1 = GVMRoadProbeSchemaLine(locScope, @{@"latitude": @13.98, @"longitude": @108.00, @"road": @"QL 14", @"bearing": @90.5}, schemaState, 2000, 2007.0);
        assert([ev1 isEqualToString:@"road-schema event:vn.vietmap/location_engine_updates {bearing=num,latitude=num,longitude=num,road=txt:first}"]);
        // Per-scope cap (8) does not starve other scopes.
        for (NSUInteger i = 0; i < 12; i++) {
            GVMRoadProbeSchemaLine(locScope, @{@"road": [NSString stringWithFormat:@"Street %lu", (unsigned long)i]}, schemaState, 2000, 2010.0 + i * 4.0);
        }
        assert(GVMRoadProbeSchemaLine(locScope, @{@"road": @"Overflow"}, schemaState, 2000, 2120.0) == nil);
        NSString *otherScope = GVMRoadProbeScopeMethod(@"minvoke", @"vn.vietmap/nav", @"onRoadChanged");
        assert([otherScope isEqualToString:@"minvoke:vn.vietmap/nav/onRoadChanged"]);
        NSString *mv1 = GVMRoadProbeSchemaLine(otherScope, @{@"street": @"Hùng Vương"}, schemaState, 2000, 2121.0);
        assert([mv1 isEqualToString:@"road-schema minvoke:vn.vietmap/nav/onRoadChanged {street=txt:first}"]);
        // Gate expiry at 180s wipes all in-memory comparison values.
        assert(GVMRoadProbeSchemaLine(otherScope, @{@"street": @"New"}, schemaState, 2000, 2180.0) == nil && schemaState.count == 0);
        puts("road-schema: full key/type inspection, JSON, cooldown, per-scope cap, privacy, expiry PASS");

        // Channel inventory probe: sanitized, deduplicated, emitted once per change, wiped at 180s.
        NSMutableDictionary *chState = [NSMutableDictionary dictionary];
        NSString *mc1 = GVMRoadProbeChannelsLine(@"method", @[@"vml_main_channel", @"vietmap_car_method_channel",
            @"vn.vietmap/nav", @"https://bad.example/tok", @"8B31EDA8-C437-4258-9C1F-D14E68BD469D"], chState, 3000, 3001);
        assert([mc1 isEqualToString:@"road-channels method <ch>,vietmap_car_method_channel,vml_main_channel,vn.vietmap/nav"]);
        assert(GVMRoadProbeChannelsLine(@"method", @[@"vml_main_channel", @"vietmap_car_method_channel",
            @"vn.vietmap/nav", @"https://bad.example/tok", @"8B31EDA8-C437-4258-9C1F-D14E68BD469D"], chState, 3000, 3002) == nil);
        NSString *ec1 = GVMRoadProbeChannelsLine(@"event", @[@"vn.vietmap/location_engine_updates", @"vn.vietmap/location_engine_service_updates"], chState, 3000, 3003);
        assert([ec1 isEqualToString:@"road-channels event vn.vietmap/location_engine_service_updates,vn.vietmap/location_engine_updates"]);
        // Large channel list does not truncate alphabetically late vietmap/vml channels.
        NSMutableArray<NSString *> *manyCh = [NSMutableArray array];
        for (NSUInteger i = 0; i < 24; i++) {
            [manyCh addObject:[NSString stringWithFormat:@"plugins.flutter.io/plugin_channel_%02lu", (unsigned long)i]];
        }
        [manyCh addObject:@"vietmap_car_method_channel"];
        [manyCh addObject:@"vml_main_channel"];
        [manyCh addObject:@"vn.vietmap/location_engine_updates"];
        NSString *mcMany = GVMRoadProbeChannelsLine(@"method", manyCh, chState, 3000, 3004);
        assert(mcMany != nil && [mcMany containsString:@"vietmap_car_method_channel"] &&
               [mcMany containsString:@"vml_main_channel"] && [mcMany containsString:@"vn.vietmap/location_engine_updates"]);
        assert(GVMRoadProbeChannelsLine(@"event", @[@"vn.vietmap/location_engine_updates"], chState, 3000, 3180) == nil && chState.count == 0);
        assert(GVMRoadProbeShouldWrapExtraMethodChannel(@"vn.vietmap/navigation_channel"));
        assert(!GVMRoadProbeShouldWrapExtraMethodChannel(@"plugins.flutter.io/shared_preferences"));
        assert(GVMRoadProbeShouldObserveInvokeChannel(@"vn.vietmap/map_channel"));
        assert(!GVMRoadProbeShouldObserveInvokeChannel(@"plugins.flutter.io/firebase_analytics"));
        assert(GVMRoadProbeShouldObserveEventChannel(@"flutter.baseflow.com/geolocator_updates"));
        assert(!GVMRoadProbeShouldObserveEventChannel(@"plugins.flutter.io/connectivity_status"));
        puts("road-channels: inventory, sanitization, deduplication, expiry PASS");

        // V2.1.4: VietMap CarPlay updateMapOverlayData address-bar roadName parsing.
        NSDictionary *vmFullOverlay = @{
            @"addressExpanded": @NO,
            @"addressModelView": @{
                @"addressShowArrow": NSNull.null,
                @"roadColorHexCode": @"#FFFFFF",
                @"roadImageIconId": NSNull.null
            },
            @"laneInfo": @[],
            @"laneSpeedLimits": @[],
            @"roadAddress": @"Phường Mẫu A",
            @"roadName": @"  Đường Mẫu Một  ",
            @"speed": @32,
            @"speedLimit": @50,
            @"stickyAlerts": @[],
            @"upcomingAlerts": @[]
        };
        assert([GVMHUDCurrentRoad(vmFullOverlay, NO) isEqualToString:@"Đường Mẫu Một"]);
        NSDictionary *vmAddrOnly = @{
            @"addressExpanded": @NO,
            @"addressModelView": @{@"addressShowArrow": NSNull.null, @"roadColorHexCode": @"#FFFFFF"},
            @"roadAddress": @"Phường Mẫu B",
            @"roadName": @"Phố Mẫu Hai"
        };
        assert([GVMHUDCurrentRoad(vmAddrOnly, NO) isEqualToString:@"Phố Mẫu Hai"]);
        // Either roadAddress or addressModelView establishes address-bar context.
        assert([GVMHUDCurrentRoad(@{@"roadName": @"QL 99", @"roadAddress": @"Xã Mẫu C"}, NO) isEqualToString:@"QL 99"]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"Đường Kiểm Thử", @"addressModelView": @{@"addressShowArrow": @NO}}, NO) isEqualToString:@"Đường Kiểm Thử"]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"Đường Kiểm Thử", @"addressModelView": @{@"addressShowArrow": @"false"}}, NO) isEqualToString:@"Đường Kiểm Thử"]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"Đường Kiểm Thử", @"addressModelView": @{@"addressShowArrow": @"0"}}, NO) isEqualToString:@"Đường Kiểm Thử"]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"Đường Kiểm Thử", @"addressModelView": @{}}, NO) isEqualToString:@"Đường Kiểm Thử"]);
        // Explicit current* keys keep priority over overlay roadName.
        NSDictionary *explicitPriority = @{
            @"currentRoadName": @"Đường Ưu Tiên",
            @"roadName": @"Phố Mẫu Hai",
            @"roadAddress": @"Phường Mẫu D",
            @"addressModelView": @{@"addressShowArrow": NSNull.null}
        };
        assert([GVMHUDCurrentRoad(explicitPriority, NO) isEqualToString:@"Đường Ưu Tiên"]);
        assert([GVMHUDCurrentRoad(@{@"currentRoadName": NSNull.null, @"roadName": @"Phố Mẫu Hai", @"roadAddress": @"Phường Mẫu D"}, NO) isEqualToString:@""]);
        // Bare roadName without address-bar context (or invalid roadAddress) is never accepted.
        assert(GVMHUDCurrentRoad(@{@"roadName": @"Other"}, NO) == nil);
        assert(GVMHUDCurrentRoad(@{@"roadName": @"Other", @"roadAddress": @123}, NO) == nil);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"Other"}, YES) isEqualToString:@""]);
        // Directional maneuver arrow or malformed addressModelView revokes/blocks roadName.
        assert([GVMHUDCurrentRoad(@{@"roadName": @"Next Turn", @"roadAddress": @"P.1", @"addressModelView": @{@"addressShowArrow": @YES}}, NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"Next Turn", @"addressModelView": @{@"addressShowArrow": @1}}, NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"Next Turn", @"addressModelView": @{@"addressShowArrow": @"true"}}, NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"Next Turn", @"addressModelView": @{@"addressShowArrow": @"yes"}}, NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"Next Turn", @"addressModelView": @"malformed"}, NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"Next Turn", @"addressModelView": @{@"addressShowArrow": @{}}}, NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"addressModelView": @{@"addressShowArrow": @YES}}, NO) isEqualToString:@""]);
        // Minor non-road patches preserve existing street (return nil on replace=NO, empty on replace=YES).
        assert(GVMHUDCurrentRoad(@{@"overSpeed": @NO}, NO) == nil);
        assert(GVMHUDCurrentRoad(@{@"minSpeedLimit": NSNull.null}, NO) == nil);
        assert(GVMHUDCurrentRoad(@{@"speedLimitTimeDescription": NSNull.null}, NO) == nil);
        assert(GVMHUDCurrentRoad(@{@"speed": @35, @"speedLimit": @50}, NO) == nil);
        assert(GVMHUDCurrentRoad(@{@"roadAddress": @"Phường X", @"addressModelView": @{@"addressShowArrow": NSNull.null}}, NO) == nil);
        assert([GVMHUDCurrentRoad(@{@"overSpeed": @NO}, YES) isEqualToString:@""]);
        // Empty/null/invalid roadName inside address-bar context explicitly clears stale road.
        assert([GVMHUDCurrentRoad(@{@"roadName": NSNull.null, @"roadAddress": NSNull.null, @"addressModelView": NSNull.null}, NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"", @"roadAddress": @"Phường X"}, NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"   ", @"addressModelView": @{}}, NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"12345", @"roadAddress": @"Phường X"}, NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"A\nB", @"roadAddress": @"Phường X"}, NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @"https://x", @"roadAddress": @"Phường X"}, NO) isEqualToString:@""]);
        assert([GVMHUDCurrentRoad(@{@"roadName": @42, @"roadAddress": @"Phường X"}, NO) isEqualToString:@""]);
        // End-to-end VietMap overlay roadName -> GVMHudFitRoad -> HUDPlan (free-drive, alerts, Google turns, garbage).
        NSString *parsedVmRoad = GVMHUDCurrentRoad(vmFullOverlay, NO);
        char fittedVm[GVM_HUD_MAX_TEXT_BYTES] = {0};
        GVMHudFitRoad(parsedVmRoad.precomposedStringWithCanonicalMapping.UTF8String, fittedVm);
        assert(strlen(fittedVm) > 0);
        GVMHudSchedulerState vmPlan = {0};
        GVMHudSchedulerInput vmIn = {.currentRoad = fittedVm, .currentSpeedKmh = 32, .currentLimitKmh = 50};
        GVMHudSchedulerOutput vmFrame = HUDPlan(&vmPlan, vmIn, 100.0, 100.0, NULL, 0, 100.5);
        assert(vmFrame.icon == GVM_HUD_ICON_CURRENT_ROAD && vmFrame.dist == 0 && !strcmp(vmFrame.text, fittedVm));
        // Far camera alert (>200m) alternates with current road; close alert (<=200m) stays uninterrupted.
        HUDObservation camFar = {GVM_ALERT_TYPE_CAMERA_AI, 0, 350, 101.0};
        vmFrame = HUDPlan(&vmPlan, vmIn, 101.0, 101.0, &camFar, 1, 101.2);
        assert(vmFrame.icon == GVM_HUD_ICON_VIETMAP_ALERT && vmFrame.dist == 350);
        camFar.receivedAt = 104.0;
        vmFrame = HUDPlan(&vmPlan, vmIn, 104.0, 104.0, &camFar, 1, 104.0);
        assert(vmFrame.icon == GVM_HUD_ICON_CURRENT_ROAD && vmFrame.dist == 0 && !strcmp(vmFrame.text, fittedVm));
        HUDObservation camClose = {GVM_ALERT_TYPE_CAMERA_AI, 0, 150, 105.0};
        vmFrame = HUDPlan(&vmPlan, vmIn, 105.0, 105.0, &camClose, 1, 105.2);
        assert(vmFrame.icon == GVM_HUD_ICON_VIETMAP_ALERT && vmFrame.dist == 150);
        camClose.receivedAt = 108.5;
        vmFrame = HUDPlan(&vmPlan, vmIn, 108.5, 108.5, &camClose, 1, 108.5);
        assert(vmFrame.icon == GVM_HUD_ICON_VIETMAP_ALERT && vmFrame.dist == 150);
        // Google Maps maneuver inside lock overrides current road solidly.
        vmIn.navIcon = 2; vmIn.navDist = 120; vmIn.navRoad = "Lê Lợi";
        vmFrame = HUDPlan(&vmPlan, vmIn, 109.0, 109.0, NULL, 0, 109.2);
        assert(vmFrame.icon == 2 && vmFrame.dist == 120 && !strcmp(vmFrame.text, "Lê Lơi"));
        // Garbage roadName from overlay is filtered by GVMHudFitRoad and yields NONE.
        NSString *garbageRoad = GVMHUDCurrentRoad(@{@"roadName": @"Đường chưa đặt tên", @"roadAddress": @"Xã A"}, NO);
        assert([garbageRoad isEqualToString:@"Đường chưa đặt tên"]);
        char fittedGarbage[GVM_HUD_MAX_TEXT_BYTES] = {0};
        GVMHudFitRoad(garbageRoad.precomposedStringWithCanonicalMapping.UTF8String, fittedGarbage);
        assert(fittedGarbage[0] == '\0');
        GVMHudSchedulerState gPlan = {0};
        GVMHudSchedulerInput gIn = {.currentRoad = fittedGarbage, .currentSpeedKmh = 30};
        assert(HUDPlan(&gPlan, gIn, 200.0, 0, NULL, 0, 200.5).icon == GVM_HUD_ICON_NONE);
        puts("current-road V2.1.4: VietMap address-bar roadName, arrow guard, partial preservation, HUDPlan PASS");
    }
    return 0;
}
