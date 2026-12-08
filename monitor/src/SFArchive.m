// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/SFArchive.kt (cuore Android) — back-port 04/12/2026
#import "SFArchive.h"

@implementation SFArchiveSave
- (instancetype)initWithId:(NSString *)id_ error:(NSString *)error {
    if ((self = [super init])) { _id_ = [id_ copy]; _error = [error copy]; }
    return self;
}
@end

static BOOL SFIsBool(id v) { return [v isKindOfClass:[NSNumber class]] && CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID(); }
static int64_t SFLongValue(id v) {
    if (SFIsBool(v)) return [v boolValue] ? 1 : 0;
    if ([v isKindOfClass:[NSNumber class]]) return [v longLongValue];
    if ([v isKindOfClass:[NSString class]]) {
        NSScanner *sc = [NSScanner scannerWithString:[v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]];
        double d; if ([sc scanDouble:&d] && sc.isAtEnd) return (int64_t)d;
        return 0;
    }
    return 0;
}
static NSString *SFStr(id v) { return [v isKindOfClass:[NSString class]] ? v : @""; }

@implementation SFArchive {
    NSMutableDictionary<NSString *, NSDictionary *> *_index;     // id -> riassunto (nil = non ancora letto)
    NSMutableDictionary<NSString *, NSDictionary *> *_memory;    // senza cartella: record completi in memoria
}

- (instancetype)initWithDir:(NSString *)dir {
    if ((self = [super init])) {
        _folder = dir ? [dir stringByAppendingPathComponent:@"archivio"] : nil;
        _memory = [NSMutableDictionary dictionary];
        _max = kArchiveMax;
    }
    return self;
}
- (instancetype)init { return [self initWithDir:nil]; }

+ (BOOL)validId:(id)i {
    if (![i isKindOfClass:[NSString class]]) return NO;
    NSString *s = i;
    if (s.length < 1 || s.length > 64) return NO;
    for (NSUInteger k = 0; k < s.length; k++) {
        unichar c = [s characterAtIndex:k];
        if (!((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '-')) return NO;
    }
    return YES;
}

+ (NSDictionary<NSString *, id> *)summaryOf:(NSDictionary<NSString *, id> *)r {
    id team = r[@"team"];
    return @{@"id": r[@"id"] ?: [NSNull null], @"title": SFStr(r[@"title"]), @"date_text": SFStr(r[@"date_text"]),
             @"saved_w": @(SFLongValue(r[@"saved_w"])), @"duration_s": @(SFLongValue(r[@"duration_s"])),
             @"team_n": @((long long)([team isKindOfClass:[NSArray class]] ? [team count] : 0)),
             @"source": SFStr(r[@"source"]), @"saved_by": SFStr(r[@"saved_by"])};
}

- (NSString *)fileFor:(NSString *)i { return _folder ? [_folder stringByAppendingPathComponent:[i stringByAppendingString:@".json"]] : nil; }

- (NSDictionary *)readFile:(NSString *)path {
    NSData *d = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL];
    if (!d) return nil;
    id o = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
    return [o isKindOfClass:[NSDictionary class]] ? o : nil;
}

// carica l'elenco dai file (una volta sola). Da chiamare col lucchetto.
- (NSMutableDictionary *)loadIndex {
    if (_index) return _index;
    NSMutableDictionary *idx = [NSMutableDictionary dictionary];
    NSArray *fs = _folder ? [[NSFileManager defaultManager] contentsOfDirectoryAtPath:_folder error:NULL] : nil;
    for (NSString *n in fs) {
        if (![n hasSuffix:@".json"]) continue;
        NSString *i = [n substringToIndex:n.length - 5];
        if (![SFArchive validId:i]) continue;
        NSDictionary *r = [self readFile:[_folder stringByAppendingPathComponent:n]];
        if (!r) continue;
        NSMutableDictionary *rr = [r mutableCopy]; rr[@"id"] = i;
        idx[i] = [SFArchive summaryOf:rr];
    }
    _index = idx;
    return idx;
}

- (NSArray<NSDictionary<NSString *, id> *> *)items {
    @synchronized(self) {
        return [[self loadIndex].allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            int64_t wa = SFLongValue(a[@"saved_w"]), wb = SFLongValue(b[@"saved_w"]);
            if (wa != wb) return wa > wb ? NSOrderedAscending : NSOrderedDescending;     // i più recenti prima
            return [SFStr(b[@"id"]) compare:SFStr(a[@"id"])];                              // poi id decrescente
        }];
    }
}

- (NSInteger)count { @synchronized(self) { return (NSInteger)[self loadIndex].count; } }

- (NSDictionary<NSString *, id> *)item:(NSString *)i {
    if (![SFArchive validId:i]) return nil;
    @synchronized(self) {
        if (![self loadIndex][i]) return nil;
        if (!_folder) return _memory[i];
        return [self readFile:[self fileFor:i]];
    }
}

- (SFArchiveSave *)save:(NSDictionary<NSString *, id> *)record {
    if (![record isKindOfClass:[NSDictionary class]] || ![NSJSONSerialization isValidJSONObject:record])
        return [[SFArchiveSave alloc] initWithId:nil error:@"body must be a valid JSON object"];
    id i = record[@"id"];
    if (![SFArchive validId:i]) return [[SFArchiveSave alloc] initWithId:nil error:@"archive: id must be 1-64 characters [0-9a-zA-Z-]"];
    NSData *data = [NSJSONSerialization dataWithJSONObject:record options:0 error:NULL];
    if (!data) return [[SFArchiveSave alloc] initWithId:nil error:@"body must be a valid JSON object"];
    if ((NSInteger)data.length > kArchiveMaxBytes) return [[SFArchiveSave alloc] initWithId:nil error:@"payload too large"];
    @synchronized(self) {
        NSMutableDictionary *idx = [self loadIndex];
        if (!_folder) _memory[i] = [record copy];
        else {
            [[NSFileManager defaultManager] createDirectoryAtPath:_folder withIntermediateDirectories:YES attributes:nil error:NULL];
            // stessa cartella: file temporaneo e rinomina atomica
            if (![data writeToFile:[self fileFor:i] atomically:YES]) return [[SFArchiveSave alloc] initWithId:nil error:@"archive: write failed"];
        }
        [idx removeObjectForKey:i];
        idx[i] = [SFArchive summaryOf:record];
        // tetto: si tolgono le più vecchie (escluso il record appena salvato)
        while ((NSInteger)idx.count > _max) {
            NSDictionary *oldest = nil;
            for (NSDictionary *it in idx.allValues) {
                if ([it[@"id"] isEqual:i]) continue;
                if (!oldest) { oldest = it; continue; }
                int64_t a = SFLongValue(it[@"saved_w"]), b = SFLongValue(oldest[@"saved_w"]);
                if (a < b || (a == b && [SFStr(it[@"id"]) compare:SFStr(oldest[@"id"])] == NSOrderedAscending)) oldest = it;
            }
            if (!oldest) break;
            [self removeLocked:SFStr(oldest[@"id"])];
        }
        return [[SFArchiveSave alloc] initWithId:i error:nil];
    }
}

- (BOOL)removeLocked:(NSString *)i {
    BOOL had = [self loadIndex][i] != nil;
    [[self loadIndex] removeObjectForKey:i];
    [_memory removeObjectForKey:i];
    NSString *f = [self fileFor:i];
    if (f) [[NSFileManager defaultManager] removeItemAtPath:f error:NULL];
    return had;
}

- (BOOL)delete:(NSString *)i {
    if (![SFArchive validId:i]) return NO;
    @synchronized(self) { return [self removeLocked:i]; }
}
@end
