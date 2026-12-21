#pragma once
#import <Foundation/Foundation.h>
#include <math.h>
#import "hud-current-road.h"

static inline NSTimeInterval GVMRoadProbeGate(NSString *path, NSTimeInterval now) {
    NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
    if (![[attrs fileType] isEqual:NSFileTypeRegular]) return 0;
    NSTimeInterval stamp=[attrs fileModificationDate].timeIntervalSince1970;
    return stamp>0 && now>=stamp && now-stamp<180 ? stamp : 0;
}

// Keys passed here are compile-time labels, never payload key enumeration.
static inline BOOL GVMRoadProbeField(NSString *key, id value, BOOL clearMissing,
                                      NSMutableDictionary *state, NSMutableArray *fields) {
    NSString *previous=[state objectForKey:key];
    if (!value) {
        if (clearMissing && previous) [state removeObjectForKey:key];
        return clearMissing && previous!=nil;
    }
    BOOL transition=NO;
    NSString *kind=nil;
    if ([value isKindOfClass:NSString.class] && [value length]>0 && [value length]<=128) {
        kind=!previous ? @"first" : [previous isEqualToString:value] ? @"same" : @"changed";
        transition=![kind isEqual:@"same"];
        if (transition) [state setObject:[NSString stringWithString:value] forKey:key];
    } else {
        transition=previous!=nil;
        [state removeObjectForKey:key];
        kind=value==NSNull.null ? @"null" : [value isKindOfClass:NSDictionary.class] ? @"object" :
             [value isKindOfClass:NSString.class] ? ([value length] ? @"long" : @"empty") : @"other";
    }
    [fields addObject:[NSString stringWithFormat:@"%@=%@",key,kind]];
    return transition;
}

// Diagnostics only. This observer never sends; current-road selection is separate.
// Only constant labels/states can enter the output. Last values stay in memory.
static inline NSString *GVMRoadProbeLine(NSDictionary *patch, BOOL replace,
                                         NSMutableDictionary *state,
                                         NSTimeInterval gate, NSTimeInterval now) {
    if (!isfinite(gate) || !isfinite(now) || gate<=0 || now<gate || now-gate>=180) {
        [state removeAllObjects];
        return nil;
    }
    if (![patch isKindOfClass:NSDictionary.class]) return nil;
    if ([[state objectForKey:@"gate"] doubleValue]!=gate) {
        [state removeAllObjects];
        [state setObject:@(gate) forKey:@"gate"];
    }
    NSUInteger emitted=[[state objectForKey:@"emitted"] unsignedIntegerValue];
    if (emitted>=90) return nil;
    BOOL transition=NO;
    NSMutableArray *fields=[NSMutableArray array];
    // Generic names are evidence about shape only, not a display source.
    NSArray *keys=[GVMHUDRoadKeys() arrayByAddingObjectsFromArray:
        @[@"roadName",@"streetName",@"road",@"street",@"roadInfo",@"streetInfo",@"road_name",@"street_name"]];
    for (NSString *key in keys) {
        id value=[patch objectForKey:key];
        transition |= GVMRoadProbeField(key,value,replace,state,fields);
        if (!value && !replace) continue;
        // An object update replaces its prior member values. A literal dotted key
        // in the input is never treated as a nested attribute.
        NSDictionary *obj=[value isKindOfClass:NSDictionary.class] ? value : nil;
        for (NSString *member in GVMHUDRoadMemberKeys()) {
            NSString *path=[NSString stringWithFormat:@"%@.%@",key,member];
            transition |= GVMRoadProbeField(path,[obj objectForKey:member],YES,state,fields);
        }
    }
    for (NSString *key in GVMHUDPositionKeys()) {
        id value=[patch objectForKey:key];
        if (!value && !replace) continue;
        NSDictionary *pos=[value isKindOfClass:NSDictionary.class] ? value : nil;
        for (NSString *member in GVMHUDPositionStreetKeys()) {
            NSString *path=[NSString stringWithFormat:@"%@.%@",key,member];
            transition |= GVMRoadProbeField(path,[pos objectForKey:member],replace || !pos,state,fields);
        }
    }
    NSString *line=[NSString stringWithFormat:@"road-probe %@ %@",replace ? @"replace" : @"patch",
                    fields.count ? [fields componentsJoinedByString:@" "] : @"none"];
    if (!transition && emitted && now-[[state objectForKey:@"sent"] doubleValue]<2) return nil;
    [state setObject:@(now) forKey:@"sent"];
    [state setObject:@(emitted+1) forKey:@"emitted"];
    return line;
}

@protocol GVMRoadProbeDataCarrier <NSObject>
- (NSData *)data;
@end

static inline BOOL GVMRoadProbeIsBool(id value) {
    if (![value isKindOfClass:NSNumber.class]) return NO;
    Class boolClass = [@YES class];
    if (boolClass != [@1 class] && [value isKindOfClass:boolClass]) return YES;
    const char *t = [(NSNumber *)value objCType];
    return t && (t[0] == 'B' || (t[0] == 'c' && (value == (id)@YES || value == (id)@NO)));
}

static inline BOOL GVMRoadProbeIsData(id value) {
    if ([value isKindOfClass:NSData.class]) return YES;
    if (![value isKindOfClass:NSString.class] && [value respondsToSelector:@selector(data)]) {
        id data = [(id<GVMRoadProbeDataCarrier>)value data];
        if ([data isKindOfClass:NSData.class]) return YES;
    }
    return NO;
}

static inline BOOL GVMRoadProbeLooksHexOrUUID(NSString *s) {
    NSUInteger len = [s length];
    if (len < 16) return NO;
    NSUInteger hexCount = 0;
    for (NSUInteger i = 0; i < len; i++) {
        unichar c = [s characterAtIndex:i];
        BOOL isHex = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
        if (isHex) { hexCount++; continue; }
        if (c == '-') continue;
        return NO;
    }
    return hexCount >= 16;
}

// Strict ASCII identifier sanitizer so dynamic values (streets, coords, UUIDs) used as keys never leak.
static inline NSString *GVMRoadProbeSanitizeKey(id raw) {
    if (![raw isKindOfClass:NSString.class]) return @"<key>";
    NSString *s = (NSString *)raw;
    NSUInteger len = [s length];
    if (len == 0 || len > 48 || GVMRoadProbeLooksHexOrUUID(s)) return @"<key>";
    unichar c0 = [s characterAtIndex:0];
    BOOL ok0 = (c0 >= 'A' && c0 <= 'Z') || (c0 >= 'a' && c0 <= 'z') || c0 == '_';
    if (!ok0) return @"<key>";
    for (NSUInteger i = 1; i < len; i++) {
        unichar c = [s characterAtIndex:i];
        BOOL ok = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
                  (c >= '0' && c <= '9') || c == '_' || c == '-';
        if (!ok) return @"<key>";
    }
    return s;
}

static inline NSString *GVMRoadProbeSanitizeChannel(id raw) {
    if (![raw isKindOfClass:NSString.class]) return @"<ch>";
    NSString *s = (NSString *)raw;
    NSUInteger len = [s length];
    if (len == 0 || len > 72 || GVMRoadProbeLooksHexOrUUID(s) ||
        [s containsString:@"://"] || [s containsString:@".."]) return @"<ch>";
    unichar c0 = [s characterAtIndex:0];
    BOOL ok0 = (c0 >= 'A' && c0 <= 'Z') || (c0 >= 'a' && c0 <= 'z') ||
               (c0 >= '0' && c0 <= '9') || c0 == '_';
    if (!ok0) return @"<ch>";
    for (NSUInteger i = 1; i < len; i++) {
        unichar c = [s characterAtIndex:i];
        BOOL ok = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
                  (c >= '0' && c <= '9') || c == '_' || c == '-' ||
                  c == '.' || c == '/' || c == ':';
        if (!ok) return @"<ch>";
    }
    return s;
}

static inline NSString *GVMRoadProbeSanitizeMethod(id raw) {
    if (![raw isKindOfClass:NSString.class]) return @"<m>";
    NSString *s = (NSString *)raw;
    NSUInteger len = [s length];
    if (len == 0 || len > 64 || GVMRoadProbeLooksHexOrUUID(s)) return @"<m>";
    unichar c0 = [s characterAtIndex:0];
    BOOL ok0 = (c0 >= 'A' && c0 <= 'Z') || (c0 >= 'a' && c0 <= 'z') || c0 == '_';
    if (!ok0) return @"<m>";
    for (NSUInteger i = 1; i < len; i++) {
        unichar c = [s characterAtIndex:i];
        BOOL ok = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
                  (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.';
        if (!ok) return @"<m>";
    }
    return s;
}

static inline BOOL GVMRoadProbeChannelMatchesNavOrLocation(NSString *name) {
    if (![name isKindOfClass:NSString.class] || ![name length]) return NO;
    NSString *lower = [name lowercaseString];
    return [lower containsString:@"vietmap"] || [lower containsString:@"vml"] ||
           [lower containsString:@"car"] || [lower containsString:@"nav"] ||
           [lower containsString:@"map"] || [lower containsString:@"road"] ||
           [lower containsString:@"location"] || [lower containsString:@"route"] ||
           [lower containsString:@"hud"] || [lower containsString:@"gps"] ||
           [lower containsString:@"geo"] || [lower containsString:@"street"] ||
           [lower containsString:@"overlay"];
}

static inline BOOL GVMRoadProbeShouldWrapExtraMethodChannel(NSString *name) {
    return GVMRoadProbeChannelMatchesNavOrLocation(name);
}

static inline BOOL GVMRoadProbeShouldObserveInvokeChannel(NSString *name) {
    return GVMRoadProbeChannelMatchesNavOrLocation(name);
}

static inline BOOL GVMRoadProbeShouldObserveEventChannel(NSString *name) {
    return GVMRoadProbeChannelMatchesNavOrLocation(name);
}

static inline NSString *GVMRoadProbeScopeEvent(id channel) {
    return [NSString stringWithFormat:@"event:%@", GVMRoadProbeSanitizeChannel(channel)];
}

static inline NSString *GVMRoadProbeScopeMethod(NSString *direction, id channel, id method) {
    NSString *dir = [direction isEqualToString:@"minvoke"] ? @"minvoke" : @"mcall";
    return [NSString stringWithFormat:@"%@:%@/%@", dir,
            GVMRoadProbeSanitizeChannel(channel), GVMRoadProbeSanitizeMethod(method)];
}

static inline BOOL GVMRoadProbeIsBase64(NSString *s) {
    NSUInteger len = [s length];
    if (len < 64) return NO;
    for (NSUInteger i = 0; i < len; i++) {
        unichar c = [s characterAtIndex:i];
        BOOL ok = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
                  (c >= '0' && c <= '9') || c == '+' || c == '/' || c == '=';
        if (!ok) return NO;
    }
    return YES;
}

// Describes ONLY sanitized keys, value types, and string transition states (first/same/changed).
// No raw string, street name, coordinate, numeric value, or byte payload ever enters the output.
static inline NSString *GVMRoadProbeDescribeValue(id value, NSString *path, NSUInteger depth,
                                                  NSMutableDictionary *memVals, BOOL *changedOut) {
    if (!value || value == NSNull.null) {
        if (path && [memVals objectForKey:path]) {
            [memVals removeObjectForKey:path];
            if (changedOut) *changedOut = YES;
        }
        return @"null";
    }
    if (GVMRoadProbeIsBool(value)) {
        if (path && [memVals objectForKey:path]) {
            [memVals removeObjectForKey:path];
            if (changedOut) *changedOut = YES;
        }
        return @"bool";
    }
    if ([value isKindOfClass:NSNumber.class]) {
        if (path && [memVals objectForKey:path]) {
            [memVals removeObjectForKey:path];
            if (changedOut) *changedOut = YES;
        }
        return @"num";
    }
    if (GVMRoadProbeIsData(value)) {
        if (path && [memVals objectForKey:path]) {
            [memVals removeObjectForKey:path];
            if (changedOut) *changedOut = YES;
        }
        return @"data";
    }
    if ([value isKindOfClass:NSString.class]) {
        NSString *s = (NSString *)value;
        NSUInteger len = [s length];
        if (len == 0) {
            if (path && [memVals objectForKey:path]) {
                [memVals removeObjectForKey:path];
                if (changedOut) *changedOut = YES;
            }
            return @"empty";
        }
        if (depth < 3 && len >= 2 && len <= 65536 && ([s hasPrefix:@"{"] || [s hasPrefix:@"["])) {
            NSData *raw = [s dataUsingEncoding:NSUTF8StringEncoding];
            id parsed = raw ? [NSJSONSerialization JSONObjectWithData:raw options:0 error:NULL] : nil;
            if ([parsed isKindOfClass:NSDictionary.class] || [parsed isKindOfClass:NSArray.class]) {
                NSString *inner = GVMRoadProbeDescribeValue(parsed, path, depth + 1, memVals, changedOut);
                return [@"json:" stringByAppendingString:inner];
            }
        }
        if (GVMRoadProbeIsBase64(s)) {
            if (path && [memVals objectForKey:path]) {
                [memVals removeObjectForKey:path];
                if (changedOut) *changedOut = YES;
            }
            return @"b64";
        }
        if (len > 256) {
            if (path && [memVals objectForKey:path]) {
                [memVals removeObjectForKey:path];
                if (changedOut) *changedOut = YES;
            }
            return @"str:long";
        }
        BOOL hasLetter = ([s rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location != NSNotFound);
        NSString *tag = hasLetter ? @"txt" : @"str";
        if (!path || ![path length]) return tag;
        NSString *prev = [memVals objectForKey:path];
        if (!prev) {
            if ([memVals count] < 256) [memVals setObject:[NSString stringWithString:s] forKey:path];
            if (changedOut) *changedOut = YES;
            return [tag stringByAppendingString:@":first"];
        }
        if ([prev isEqualToString:s]) return [tag stringByAppendingString:@":same"];
        [memVals setObject:[NSString stringWithString:s] forKey:path];
        if (changedOut) *changedOut = YES;
        return [tag stringByAppendingString:@":changed"];
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSDictionary *dict = (NSDictionary *)value;
        NSUInteger totalKeys = [dict count];
        if (depth >= 3) {
            return [NSString stringWithFormat:@"obj(%lu)", (unsigned long)MIN((NSUInteger)99, totalKeys)];
        }
        NSMutableArray<NSString *> *strKeys = [NSMutableArray array];
        NSUInteger nonStrCount = 0;
        for (id k in dict) {
            if ([k isKindOfClass:NSString.class]) [strKeys addObject:(NSString *)k];
            else nonStrCount++;
        }
        [strKeys sortUsingSelector:@selector(compare:)];
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        NSUInteger shown = 0;
        for (NSString *k in strKeys) {
            if (shown >= 36) break;
            NSString *sk = GVMRoadProbeSanitizeKey(k);
            NSString *subPath = (path && ![sk isEqualToString:@"<key>"]) ?
                [NSString stringWithFormat:@"%@.%@", path, sk] : nil;
            NSString *vd = GVMRoadProbeDescribeValue([dict objectForKey:k], subPath, depth + 1, memVals, changedOut);
            [parts addObject:[NSString stringWithFormat:@"%@=%@", sk, vd]];
            shown++;
        }
        if (nonStrCount > 0) {
            [parts addObject:[NSString stringWithFormat:@"<nonstr:%lu>", (unsigned long)MIN((NSUInteger)99, nonStrCount)]];
        }
        if ([strKeys count] > shown) {
            [parts addObject:[NSString stringWithFormat:@"+%lu", (unsigned long)([strKeys count] - shown)]];
        }
        return [NSString stringWithFormat:@"{%@}", [parts componentsJoinedByString:@","]];
    }
    if ([value isKindOfClass:NSArray.class]) {
        NSArray *arr = (NSArray *)value;
        NSUInteger count = [arr count];
        if (count == 0) return @"arr[0]";
        if (depth >= 3) {
            return [NSString stringWithFormat:@"arr[%lu]", (unsigned long)MIN((NSUInteger)99, count)];
        }
        NSString *subPath = path ? [path stringByAppendingString:@"[0]"] : nil;
        NSString *firstDesc = GVMRoadProbeDescribeValue([arr objectAtIndex:0], subPath, depth + 1, memVals, changedOut);
        return [NSString stringWithFormat:@"arr[%lu]%@", (unsigned long)MIN((NSUInteger)99, count), firstDesc];
    }
    return @"other";
}

static inline NSString *GVMRoadProbeShapeSignature(NSString *desc) {
    NSString *sig = [desc stringByReplacingOccurrencesOfString:@":first" withString:@":v"];
    sig = [sig stringByReplacingOccurrencesOfString:@":same" withString:@":v"];
    sig = [sig stringByReplacingOccurrencesOfString:@":changed" withString:@":v"];
    return sig;
}

static inline NSString *GVMRoadProbeSchemaLine(NSString *scope, id payload,
                                               NSMutableDictionary *state,
                                               NSTimeInterval gate, NSTimeInterval now) {
    if (!isfinite(gate) || !isfinite(now) || gate <= 0 || now < gate || now - gate >= 180) {
        [state removeAllObjects];
        return nil;
    }
    if (![scope isKindOfClass:NSString.class] || ![scope length] || [scope length] > 160 ||
        [scope rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound ||
        [scope rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
    if ([[state objectForKey:@"gate"] doubleValue] != gate) {
        [state removeAllObjects];
        [state setObject:@(gate) forKey:@"gate"];
    }
    NSUInteger emitted = [[state objectForKey:@"emitted"] unsignedIntegerValue];
    if (emitted >= 80) return nil;
    NSMutableDictionary *scopes = [state objectForKey:@"scopes"];
    if (!scopes) {
        scopes = [NSMutableDictionary dictionary];
        [state setObject:scopes forKey:@"scopes"];
    }
    NSMutableDictionary *sc = [scopes objectForKey:scope];
    if (!sc) {
        if ([scopes count] >= 48) return nil;
        sc = [NSMutableDictionary dictionary];
        [sc setObject:[NSMutableDictionary dictionary] forKey:@"vals"];
        [scopes setObject:sc forKey:scope];
    }
    NSUInteger scCount = [[sc objectForKey:@"count"] unsignedIntegerValue];
    if (scCount >= 8) return nil;
    NSMutableDictionary *memVals = [sc objectForKey:@"vals"];
    NSString *prevShape = [sc objectForKey:@"shape"];
    BOOL first = (prevShape == nil);
    BOOL inCooldown = (!first && scCount >= 2 && now - [[sc objectForKey:@"sent"] doubleValue] < 3.0);
    NSMutableDictionary *workVals = inCooldown ? [memVals mutableCopy] : memVals;
    BOOL changed = NO;
    NSString *desc = GVMRoadProbeDescribeValue(payload, @"$", 0, workVals, &changed);
    NSString *shape = GVMRoadProbeShapeSignature(desc);
    BOOL shapeChanged = (!first && ![prevShape isEqualToString:shape]);
    if (!first && !shapeChanged && !changed) return nil;
    if (inCooldown && !shapeChanged) return nil;
    if (workVals != memVals) [sc setObject:workVals forKey:@"vals"];
    [sc setObject:shape forKey:@"shape"];
    [sc setObject:@(scCount + 1) forKey:@"count"];
    [sc setObject:@(now) forKey:@"sent"];
    [state setObject:@(emitted + 1) forKey:@"emitted"];
    NSString *body = ([desc length] > 1024) ? [[desc substringToIndex:1024] stringByAppendingString:@"..."] : desc;
    return [NSString stringWithFormat:@"road-schema %@ %@", scope, body];
}

static inline NSString *GVMRoadProbeChannelsLine(NSString *kind, NSArray<NSString *> *channels,
                                                 NSMutableDictionary *state,
                                                 NSTimeInterval gate, NSTimeInterval now) {
    if (!isfinite(gate) || !isfinite(now) || gate <= 0 || now < gate || now - gate >= 180) {
        [state removeAllObjects];
        return nil;
    }
    if (![kind isEqualToString:@"method"] && ![kind isEqualToString:@"event"]) return nil;
    if ([[state objectForKey:@"gate"] doubleValue] != gate) {
        [state removeAllObjects];
        [state setObject:@(gate) forKey:@"gate"];
    }
    NSMutableSet<NSString *> *clean = [NSMutableSet set];
    for (id ch in channels) {
        if ([clean count] >= 48) break;
        [clean addObject:GVMRoadProbeSanitizeChannel(ch)];
    }
    NSArray<NSString *> *sorted = [[clean allObjects] sortedArrayUsingSelector:@selector(compare:)];
    NSString *joined = [sorted count] ? [sorted componentsJoinedByString:@","] : @"none";
    if ([joined length] > 1800) joined = [[joined substringToIndex:1800] stringByAppendingString:@",..."];
    NSString *prev = [state objectForKey:kind];
    if (prev && [prev isEqualToString:joined]) return nil;
    [state setObject:joined forKey:kind];
    return [NSString stringWithFormat:@"road-channels %@ %@", kind, joined];
}
