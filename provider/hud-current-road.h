#pragma once
#import <Foundation/Foundation.h>

// Explicit, bounded paths in the original VietMap car overlay only. No
// recursive search: bare roadName without VietMap's address-bar context
// (roadAddress / addressModelView) may describe an upcoming maneuver.
static inline NSArray *GVMHUDRoadKeys(void) {
    return @[@"currentRoadName",@"currentStreetName",@"currentRoad",@"currentStreet",
             @"current_road_name",@"current_street_name",@"current_road",@"current_street",
             @"currentRoadInfo",@"currentStreetInfo"];
}
static inline NSArray *GVMHUDRoadMemberKeys(void) {
    return @[@"name",@"roadName",@"streetName",@"road_name",@"street_name"];
}
static inline NSArray *GVMHUDPositionKeys(void) {
    return @[@"currentPosition",@"currentLocation"];
}
static inline NSArray *GVMHUDPositionStreetKeys(void) {
    return @[@"roadName",@"streetName",@"road_name",@"street_name",@"currentRoadName",@"currentStreetName"];
}
static inline NSString *GVMHUDRoadText(id raw) {
    if (![raw isKindOfClass:NSString.class] || ![raw length] || [raw length]>160 ||
        [raw rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound) return @"";
    NSString *name=[[raw precomposedStringWithCanonicalMapping]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!name.length || [name containsString:@"://"] || [name hasPrefix:@"{"] || [name hasPrefix:@"["] ||
        [name rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location==NSNotFound) return @"";
    return name;
}

// Guard VietMap's address-bar widget metadata: if addressModelView is malformed
// or turns on addressShowArrow (directional maneuver arrow), refuse to treat
// roadName as the passive current street.
static inline BOOL GVMHUDAddressModelViewBlocksRoad(id addrView) {
    if (!addrView || addrView==NSNull.null) return NO;
    if (![addrView isKindOfClass:NSDictionary.class]) return YES;
    id arrow=[(NSDictionary *)addrView objectForKey:@"addressShowArrow"];
    if (!arrow || arrow==NSNull.null) return NO;
    if ([arrow isKindOfClass:NSNumber.class]) return [(NSNumber *)arrow boolValue];
    if ([arrow isKindOfClass:NSString.class]) {
        NSString *trimmed=[[(NSString *)arrow stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
        if (!trimmed.length || [trimmed isEqualToString:@"0"] ||
            [trimmed isEqualToString:@"false"] || [trimmed isEqualToString:@"no"]) return NO;
        return YES;
    }
    return YES;
}

// nil means a partial patch unrelated to the current street. Empty revokes
// stale data on clears, conflicting aliases, malformed objects or replacement.
static inline NSString *GVMHUDCurrentRoad(NSDictionary *patch, BOOL replace) {
    if (![patch isKindOfClass:NSDictionary.class]) return nil;
    NSString *result=nil;
    for (NSString *key in GVMHUDRoadKeys()) {
        id raw=[patch objectForKey:key];
        if (!raw) continue;
        NSString *name=nil;
        if ([raw isKindOfClass:NSDictionary.class]) {
            if ([key hasSuffix:@"Name"] || [key hasSuffix:@"_name"]) return @"";
            for (NSString *member in GVMHUDRoadMemberKeys()) {
                id nested=[raw objectForKey:member];
                if (!nested) continue;
                NSString *candidate=GVMHUDRoadText(nested);
                if (!candidate.length || (name && ![candidate isEqualToString:name])) return @"";
                name=candidate;
            }
        } else {
            if ([key hasSuffix:@"Info"]) return @"";
            name=GVMHUDRoadText(raw);
        }
        if (!name.length || (result && ![name isEqualToString:result])) return @"";
        result=name;
    }
    // No generic name, address, landmarks or coordinates from a location object.
    for (NSString *key in GVMHUDPositionKeys()) {
        id pos=[patch objectForKey:key];
        if (pos==NSNull.null) return @"";
        if (![pos isKindOfClass:NSDictionary.class]) continue;
        for (NSString *member in GVMHUDPositionStreetKeys()) {
            id raw=[pos objectForKey:member];
            if (!raw) continue;
            NSString *name=GVMHUDRoadText(raw);
            if (!name.length || (result && ![name isEqualToString:result])) return @"";
            result=name;
        }
    }
    // VietMap CarPlay updateMapOverlayData carries the live street in roadName
    // alongside its address-bar context (roadAddress / addressModelView).
    // Explicit current* / currentPosition keys always take priority above.
    if (!result) {
        id addrView=[patch objectForKey:@"addressModelView"];
        if (GVMHUDAddressModelViewBlocksRoad(addrView)) return @"";
        id roadAddress=[patch objectForKey:@"roadAddress"];
        BOOL hasAddressContext=(addrView!=nil || roadAddress==NSNull.null ||
                                [roadAddress isKindOfClass:NSString.class]);
        id overlayRoad=[patch objectForKey:@"roadName"];
        if (hasAddressContext && overlayRoad!=nil) return GVMHUDRoadText(overlayRoad);
    }
    return result ?: (replace ? @"" : nil);
}
