// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-state/src/main/kotlin/it/simulafranz/core/SFLayoutCatalog.kt (cuore Android) — back-port 04/12/2026
#import "SFLayoutCatalog.h"

NSString *const SFLayoutCategoryDefault = @"default";
NSString *const SFLayoutCategoryCustom = @"custom";
NSString *const SFLayoutKindIcu = @"icu";
NSString *const SFLayoutKindWard = @"ward";
NSString *const SFLayoutKindDefib = @"defib";
NSString *const SFLayoutKindAed = @"aed";
NSString *const SFLayoutCustomEmptyText = @"Nessun layout personalizzato: vedi la guida per crearne uno";

NSArray<NSArray<NSString *> *> *SFLayoutCategories(void) {
    static NSArray *a; static dispatch_once_t once;
    dispatch_once(&once, ^{ a = @[@[SFLayoutCategoryDefault, @"Default"], @[SFLayoutCategoryCustom, @"Personalizzati"]]; });
    return a;
}
static NSArray<NSString *> *SFLayoutKindOrder(void) {
    static NSArray *a; static dispatch_once_t once;
    dispatch_once(&once, ^{ a = @[SFLayoutKindIcu, SFLayoutKindWard, SFLayoutKindDefib, SFLayoutKindAed]; });
    return a;
}

NSDictionary<NSString *, NSString *> *SFLayoutEntry(NSString *layoutId, NSString *name, NSString *category, NSString *kind) {
    return @{@"id": layoutId, @"name": name, @"category": category, @"kind": kind};
}

/** I layout originali di similFranz (versione pubblica compresa). */
static NSArray *SFDefaultLayouts(void) {
    return @[SFLayoutEntry(@"generic_icu", @"ICU", SFLayoutCategoryDefault, SFLayoutKindIcu),
             SFLayoutEntry(@"extrah", @"extraH", SFLayoutCategoryDefault, SFLayoutKindDefib),
             SFLayoutEntry(@"dae", @"DAE", SFLayoutCategoryDefault, SFLayoutKindAed)];
}

static NSUInteger SFLayoutRank(NSDictionary *m) {
    NSUInteger i = [SFLayoutKindOrder() indexOfObject:m[@"kind"] ?: @""];
    return i == NSNotFound ? SFLayoutKindOrder().count : i;
}
// ordinamento STABILE per tipo (come sortedBy del Kotlin)
static NSArray *SFLayoutSortStable(NSArray *a) {
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:a.count];
    for (NSUInteger r = 0; r <= SFLayoutKindOrder().count; r++)
        for (NSDictionary *m in a) if (SFLayoutRank(m) == r) [out addObject:m];
    return out;
}

NSArray<NSDictionary<NSString *, NSString *> *> *SFLayoutCatalogAll(void) {
    NSArray *def = SFDefaultLayouts();
    NSMutableSet *ids = [NSMutableSet set];
    for (NSDictionary *m in def) if (m[@"id"]) [ids addObject:m[@"id"]];
    NSMutableArray *cus = [NSMutableArray array];
    for (NSDictionary *it in [SFCustomLayoutCatalog entries]) {
        NSString *i = it[@"id"];
        if (!i || [ids containsObject:i]) continue;                         // un id già usato non si duplica
        [ids addObject:i];
        if ([it[@"category"] isEqual:SFLayoutCategoryCustom]) [cus addObject:it];
        else { NSMutableDictionary *c = [it mutableCopy]; c[@"category"] = SFLayoutCategoryCustom; [cus addObject:c]; }
    }
    return [SFLayoutSortStable(def) arrayByAddingObjectsFromArray:SFLayoutSortStable(cus)];
}

NSSet<NSString *> *SFLayoutAedIds(void) {
    static NSSet *s; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableSet *m = [NSMutableSet set];
        for (NSDictionary *e in SFLayoutCatalogAll()) if ([e[@"kind"] isEqual:SFLayoutKindAed] && e[@"id"]) [m addObject:e[@"id"]];
        s = m;
    });
    return s;
}
BOOL SFLayoutIsAed(NSString *layoutId) { return layoutId != nil && [SFLayoutAedIds() containsObject:layoutId]; }
NSString *SFLayoutCprFeedback(NSString *layoutId) {
    static NSDictionary *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = @{@"dae": @"DAE (frequenza e profondità)"}; });
    return layoutId ? m[layoutId] : nil;
}

BOOL SFLayoutIsBedsideNoDefib(NSString *layoutId) {
    if (layoutId == nil || [layoutId isEqualToString:@"generic_icu"]) return NO;
    for (NSDictionary *it in SFLayoutCatalogAll())
        if ([it[@"id"] isEqual:layoutId] && [it[@"category"] isEqual:@"custom"] && ([it[@"kind"] isEqual:@"icu"] || [it[@"kind"] isEqual:@"ward"])) return YES;
    return NO;
}

@implementation SFCustomLayoutCatalog
+ (NSArray<NSDictionary<NSString *, NSString *> *> *)entries {
    // Catalogo dei layout PERSONALIZZATI: nella build pubblica è vuoto (categoria «Personalizzati» senza voci).
    return @[];
}
@end
