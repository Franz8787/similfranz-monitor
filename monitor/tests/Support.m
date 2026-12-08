// Portato da core-tests/src/main/kotlin/it/simulafranz/coretests/Support.kt (cuore Android) — back-port 04/12/2026
#import "Support.h"

int gPass = 0, gFail = 0;
const char *gTest = "";
NSTimeInterval gNow = 1000;

void SFCheckFail(const char *file, int line, NSString *msg) {
    gFail++;
    const char *f = strrchr(file, '/');
    fprintf(stdout, "FAIL %s (%s:%d): %s\n", gTest, f ? f + 1 : file, line, msg.UTF8String ?: "");
}

void BaseSensors(SimulationState *s) {
    for (NSString *k in @[@"ecg", @"spo2", @"nibp"]) Cmd(s, @"set_sensor", @{@"sensor": k, @"connected": @YES}, NULL);
}
SimulationState *NewStateRaw(void) {
    SimulationState *s = [[SimulationState alloc] initWithDeviceId:@"monitor-01"];
    s.clock = ^NSTimeInterval { return gNow; };
    return s;
}
SimulationState *NewState(void) { SimulationState *s = NewStateRaw(); BaseSensors(s); return s; }
void Reset(SimulationState *s) { [s resetScenario]; BaseSensors(s); }
BOOL Apply(SimulationState *s, NSDictionary *d, NSString **err) {
    NSString *e = nil;
    BOOL ok = [s applyCommand:d error:&e];
    if (!ok && err) *err = e;          // come Ok(e, err) del Kotlin: resta l'ultimo errore ricevuto
    return ok;
}
BOOL Cmd(SimulationState *s, NSString *c, id v, NSString **err) {
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObject:c forKey:@"command"];
    if (v) d[@"value"] = v;
    return Apply(s, d, err);
}
BOOL Sensor(SimulationState *s, NSString *name, BOOL on) {
    return Cmd(s, @"set_sensor", @{@"sensor": name, @"connected": @(on)}, NULL);
}
void RunNibp(SimulationState *s) {
    [s startNibpMeasurementError:NULL];
    gNow += 60; [s tickAtTime:gNow];
}
void Tick(SimulationState *s, double sec) { double x = 0; while (x < sec) { gNow += 0.5; [s tickAtTime:gNow]; x += 0.5; } }
BOOL RhythmNow(SimulationState *s, id r, NSString **err) {
    return Apply(s, @{@"command": @"set_rhythm", @"value": r ?: [NSNull null], @"onset": @"immediate"}, err);
}

BOOL PS(SimulationState *s, double sec) { Tick(s, sec); return YES; }

id G(id d, NSString *key) {
    if (![d isKindOfClass:[NSDictionary class]]) return nil;
    id v = [d objectForKey:key];
    return v == [NSNull null] ? nil : v;
}
id AT(id a, NSInteger i) {
    if (![a isKindOfClass:[NSArray class]] || i < 0 || i >= (NSInteger)[a count]) return nil;
    id v = [a objectAtIndex:(NSUInteger)i];
    return v == [NSNull null] ? nil : v;
}
BOOL HAS(id d, NSString *key) { return [d isKindOfClass:[NSDictionary class]] && [d objectForKey:key] != nil; }
BOOL ISNULL(id d, NSString *key) { return [d isKindOfClass:[NSDictionary class]] && [d objectForKey:key] == [NSNull null]; }
BOOL BOOLV(id v) { return [v isKindOfClass:[NSNumber class]] ? [v doubleValue] != 0 : NO; }
NSInteger INTV(id v) {
    if ([v isKindOfClass:[NSNumber class]]) return (NSInteger)[v longLongValue];
    if ([v isKindOfClass:[NSString class]]) {
        NSString *t = [v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSScanner *sc = [NSScanner scannerWithString:t]; double d = 0;
        return ([sc scanDouble:&d] && sc.isAtEnd) ? (NSInteger)d : 0;
    }
    return 0;
}
long long LONGV(id v) { return [v isKindOfClass:[NSNumber class]] ? [v longLongValue] : 0; }
double DBLV(id v) {
    if ([v isKindOfClass:[NSNumber class]]) return [v doubleValue];
    if ([v isKindOfClass:[NSString class]]) {
        NSString *t = [v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSScanner *sc = [NSScanner scannerWithString:t]; double d = 0;
        return ([sc scanDouble:&d] && sc.isAtEnd) ? d : 0;
    }
    return 0;
}
NSInteger COUNT(id v) {
    if ([v isKindOfClass:[NSDictionary class]] || [v isKindOfClass:[NSArray class]] || [v isKindOfClass:[NSSet class]]) return (NSInteger)[v count];
    return 0;
}
NSInteger LEN(id v) { return [v isKindOfClass:[NSString class]] ? (NSInteger)[v length] : 0; }
NSString *STR(id v) { return [v isKindOfClass:[NSString class]] ? v : nil; }
BOOL HASSTR(id v, NSString *needle) { return [v isKindOfClass:[NSString class]] && needle && [v rangeOfString:needle].location != NSNotFound; }
BOOL HASOBJ(id v, id o) {
    if (!o) return NO;
    if ([v isKindOfClass:[NSArray class]] || [v isKindOfClass:[NSSet class]]) return [v containsObject:o];
    return NO;
}
NSString *JOIN(id list, NSString *sep) {
    if (![list isKindOfClass:[NSArray class]]) return @"";
    NSMutableArray *a = [NSMutableArray array];
    for (id x in list) [a addObject:[x description]];
    return [a componentsJoinedByString:sep];
}

BOOL EQ(id a, id b) { if (!a || a == [NSNull null]) return !b || b == [NSNull null]; return [a isEqual:b]; }

SLHTTPRequest *Req(NSString *m, NSString *p, NSString *token, NSString *body) {
    SLHTTPRequest *r = [SLHTTPRequest new];
    r.method = m; r.path = p; r.query = @""; r.remoteAddress = @"192.168.4.9";
    NSRange q = [p rangeOfString:@"?"];
    if (q.location != NSNotFound) { r.path = [p substringToIndex:q.location]; r.query = [p substringFromIndex:q.location + 1]; }
    NSMutableDictionary *h = [NSMutableDictionary dictionary];
    if (token) h[@"x-simulafranz-token"] = token;
    if (body) { h[@"content-type"] = @"application/json"; r.body = [body dataUsingEncoding:NSUTF8StringEncoding]; }
    else r.body = [NSData data];
    r.headers = h;
    return r;
}
NSDictionary *J(SLHTTPResponse *r) {
    id o = r.body.length ? [NSJSONSerialization JSONObjectWithData:r.body options:0 error:NULL] : nil;
    return [o isKindOfClass:[NSDictionary class]] ? o : nil;
}
SLHTTPRequest *CReq(NSString *m, NSString *p, NSString *body, NSString *cid, NSString *name, NSString *remote) {
    SLHTTPRequest *r = Req(m, p, @"482913", body);
    NSMutableDictionary *h = [r.headers mutableCopy];
    if (cid) h[@"x-simulafranz-client"] = cid;
    if (name) h[@"x-simulafranz-client-name"] = name;
    r.headers = h; if (remote) r.remoteAddress = remote;
    return r;
}
void HDR(SLHTTPRequest *r, NSString *k, NSString *v) {
    NSMutableDictionary *h = [r.headers mutableCopy] ?: [NSMutableDictionary dictionary];
    if (v) h[k] = v; else [h removeObjectForKey:k];
    r.headers = h;
}
NSDictionary *SCJ(NSString *json) {
    id o = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    return [o isKindOfClass:[NSDictionary class]] ? o : nil;
}
NSString *JSONSTR(id obj) {
    if (![NSJSONSerialization isValidJSONObject:obj]) return @"null";
    return [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:obj options:0 error:NULL] encoding:NSUTF8StringEncoding];
}
NSString *TempDir(NSString *name) {
    NSString *d = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    [[NSFileManager defaultManager] removeItemAtPath:d error:NULL];
    return d;
}

void RunTest(const char *name, void (*fn)(void)) {
    gTest = name;
    @try { @autoreleasepool { fn(); } }
    @catch (NSException *e) {
        gFail++;
        fprintf(stdout, "FAIL %s: eccezione non prevista, i controlli successivi di questa funzione NON sono stati eseguiti: %s: %s\n",
                name, e.name.UTF8String, (e.reason ?: @"").UTF8String);
        NSArray *st = e.callStackSymbols;
        for (NSUInteger i = 0; i < st.count && i < 8; i++) fprintf(stdout, "    %s\n", [st[i] UTF8String]);
    }
}
