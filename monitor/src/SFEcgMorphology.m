// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-state/src/main/kotlin/it/simulafranz/core/SFEcgMorphology.kt (cuore Android) — back-port 04/12/2026
#import "SFEcgMorphology.h"

#define SL_ONCE_ARRAY(name, ...) NSArray<NSString *> *name(void) { static NSArray *a; static dispatch_once_t o; dispatch_once(&o, ^{ a = __VA_ARGS__; }); return a; }
SL_ONCE_ARRAY(SLEcgStValues, @[@"none", @"stemi_inferior", @"stemi_inferoposterior", @"stemi_anterior", @"stemi_lateral", @"stemi_posterior",
    @"nstemi_depression", @"left_main", @"wellens", @"de_winter", @"pericarditis"])
SL_ONCE_ARRAY(SLEcgBbbValues, @[@"none", @"rbbb", @"lbbb", @"lafb", @"rbbb_lafb"])
SL_ONCE_ARRAY(SLEcgAvValues, @[@"none", @"first", @"mobitz1", @"mobitz2", @"2to1", @"high_grade", @"third"])
SL_ONCE_ARRAY(SLEcgExtraValues, @[@"hyperkalemia", @"hyperkalemia_severe", @"hypokalemia", @"long_qt", @"lvh", @"wpw", @"brugada", @"pe",
    @"hypothermia", @"low_voltage"])
SL_ONCE_ARRAY(SLEcgEscapeValues, @[@"ventricular", @"junctional"])

static NSDictionary *SLEcgStNames(void) { static NSDictionary *d; static dispatch_once_t o; dispatch_once(&o, ^{ d = @{
    @"stemi_inferior": @"STEMI inferiore", @"stemi_inferoposterior": @"STEMI infero-posteriore", @"stemi_anterior": @"STEMI anteriore",
    @"stemi_lateral": @"STEMI laterale", @"stemi_posterior": @"STEMI posteriore isolato", @"nstemi_depression": @"sottoslivellamento ST (NSTEMI / ischemia)",
    @"left_main": @"sottoslivellamento ST diffuso con sopraslivellamento in aVR (tronco comune / multivasale)",
    @"wellens": @"sindrome di Wellens (T negative profonde V2-V3)", @"de_winter": @"pattern di de Winter (equivalente di STEMI anteriore)",
    @"pericarditis": @"pericardite acuta"}; }); return d; }
static NSDictionary *SLEcgBbbNames(void) { static NSDictionary *d; static dispatch_once_t o; dispatch_once(&o, ^{ d = @{
    @"rbbb": @"blocco di branca destro", @"lbbb": @"blocco di branca sinistro",
    @"lafb": @"emiblocco anteriore sinistro", @"rbbb_lafb": @"blocco bifascicolare (BBD + EAS)"}; }); return d; }
static NSDictionary *SLEcgAvNames(void) { static NSDictionary *d; static dispatch_once_t o; dispatch_once(&o, ^{ d = @{
    @"first": @"BAV 1° grado", @"mobitz1": @"BAV 2° grado Mobitz I (Wenckebach)",
    @"mobitz2": @"BAV 2° grado Mobitz II", @"2to1": @"BAV 2° grado 2:1", @"high_grade": @"BAV avanzato (3:1)", @"third": @"BAV 3° grado (completo)"}; }); return d; }
static NSDictionary *SLEcgExtraNames(void) { static NSDictionary *d; static dispatch_once_t o; dispatch_once(&o, ^{ d = @{
    @"hyperkalemia": @"iperkaliemia", @"hyperkalemia_severe": @"iperkaliemia grave",
    @"hypokalemia": @"ipokaliemia", @"long_qt": @"QT lungo", @"lvh": @"ipertrofia ventricolare sinistra", @"wpw": @"preeccitazione (WPW)",
    @"brugada": @"pattern di Brugada tipo 1", @"pe": @"embolia polmonare (S1Q3T3, sovraccarico destro)", @"hypothermia": @"ipotermia (onde J di Osborn)",
    @"low_voltage": @"bassi voltaggi con alternanza elettrica (versamento pericardico)"}; }); return d; }

static BOOL SLIsNumberNotBool(id v) { return [v isKindOfClass:[NSNumber class]] && CFGetTypeID((__bridge CFTypeRef)v) != CFBooleanGetTypeID(); }
static BOOL SLIsBool(id v) { return [v isKindOfClass:[NSNumber class]] && CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID(); }

@implementation SLEcgMorph
- (instancetype)initWithSt:(NSString *)st stMm:(double)stMm bbb:(NSString *)bbb avBlock:(NSString *)avBlock prMs:(NSInteger)prMs
                    escape:(NSString *)escape extras:(NSArray<NSString *> *)extras interpretation:(BOOL)interpretation {
    if ((self = [super init])) {
        _st = [st copy] ?: @"none"; _stMm = stMm; _bbb = [bbb copy] ?: @"none"; _avBlock = [avBlock copy] ?: @"none"; _prMs = prMs;
        _escape = [escape copy] ?: @"ventricular"; _extras = [extras copy] ?: @[]; _interpretation = interpretation;
    }
    return self;
}
- (instancetype)initWithInterpretation:(BOOL)interpretation {
    return [self initWithSt:@"none" stMm:0 bbb:@"none" avBlock:@"none" prMs:0 escape:@"ventricular" extras:@[] interpretation:interpretation];
}
- (instancetype)init { return [self initWithInterpretation:YES]; }
+ (SLEcgMorph *)NORMAL { static SLEcgMorph *n; static dispatch_once_t o; dispatch_once(&o, ^{ n = [[SLEcgMorph alloc] init]; }); return n; }
- (BOOL)isNormal { return [_st isEqualToString:@"none"] && [_bbb isEqualToString:@"none"] && [_avBlock isEqualToString:@"none"] && _extras.count == 0; }
- (BOOL)has:(NSString *)x { return [_extras containsObject:x]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqual:(id)o {
    if (![o isKindOfClass:[SLEcgMorph class]]) return NO;
    SLEcgMorph *m = o;
    return [_st isEqualToString:m.st] && _stMm == m.stMm && [_bbb isEqualToString:m.bbb] && [_avBlock isEqualToString:m.avBlock] &&
        _prMs == m.prMs && [_escape isEqualToString:m.escape] && [_extras isEqualToArray:m.extras] && _interpretation == m.interpretation;
}
- (NSUInteger)hash { return _st.hash ^ (_bbb.hash << 1) ^ (_avBlock.hash << 2) ^ (NSUInteger)_prMs ^ _extras.hash ^ (NSUInteger)(_stMm * 10) ^ (_interpretation ? 7 : 0); }
- (NSDictionary<NSString *, id> *)toMap {
    NSNull *nul = [NSNull null];
    return @{@"st": _st, @"st_mm": _stMm > 0 ? @(_stMm) : nul, @"bbb": _bbb, @"av_block": _avBlock,
             @"pr_ms": [_avBlock isEqualToString:@"first"] ? @((long)(_prMs > 0 ? _prMs : 280)) : nul,
             @"escape": [_avBlock isEqualToString:@"third"] ? _escape : nul,
             @"extra": _extras, @"interpretation": _interpretation ? @YES : @NO, @"label": [SFEcgMorphology describe:self]};
}
@end

@implementation SFEcgMorphology
+ (double)avRatio:(NSString *)av {
    if ([av isEqualToString:@"mobitz1"] || [av isEqualToString:@"mobitz2"]) return 4.0 / 3.0;   // cicli 3:2 / 4:3 / 5:4, in media 4:3
    if ([av isEqualToString:@"2to1"]) return 2.0;
    if ([av isEqualToString:@"high_grade"]) return 3.0;
    return 0.0;
}
+ (NSString *)avName:(NSString *)av { return (av ? SLEcgAvNames()[av] : nil) ?: @"conduzione AV normale"; }
+ (NSString *)stName:(NSString *)st { return st ? SLEcgStNames()[st] : nil; }
+ (NSString *)bbbName:(NSString *)b { return b ? SLEcgBbbNames()[b] : nil; }
+ (NSString *)extraName:(NSString *)x { return x ? SLEcgExtraNames()[x] : nil; }

// String.format(Locale.ITALY, "%.1f") -> virgola decimale
static NSString *SLItaly1(double v) { return [[NSString stringWithFormat:@"%.1f", v] stringByReplacingOccurrencesOfString:@"." withString:@","]; }

+ (NSString *)describe:(SLEcgMorph *)m {
    if (m.isNormal) return @"normale";
    NSMutableArray *p = [NSMutableArray array];
    NSString *s = SLEcgStNames()[m.st];
    if (s) [p addObject:m.stMm > 0 ? [NSString stringWithFormat:@"%@ (%@ mm)", s, SLItaly1(m.stMm)] : s];
    NSString *b = SLEcgBbbNames()[m.bbb]; if (b) [p addObject:b];
    NSString *a = SLEcgAvNames()[m.avBlock];
    if (a) {
        if ([m.avBlock isEqualToString:@"first"]) [p addObject:[NSString stringWithFormat:@"%@ (PR %ld ms)", a, (long)(m.prMs > 0 ? m.prMs : 280)]];
        else if ([m.avBlock isEqualToString:@"third"]) [p addObject:[a stringByAppendingString:[m.escape isEqualToString:@"junctional"] ? @", scappamento giunzionale" : @", scappamento ventricolare"]];
        else [p addObject:a];
    }
    for (NSString *x in m.extras) { NSString *n = SLEcgExtraNames()[x]; if (n) [p addObject:n]; }
    return [p componentsJoinedByString:@", "];
}

+ (SLEcgMorph *)parse:(id)value cur:(SLEcgMorph *)cur error:(NSString **)error {
#define SLFAIL(msg) do { if (error) *error = (msg); return nil; } while (0)
    if ([value isEqual:@"normal"] || [value isEqual:@"none"]) return [[SLEcgMorph alloc] initWithInterpretation:cur.interpretation];
    if (![value isKindOfClass:[NSDictionary class]]) SLFAIL(@"set_ecg_morphology: value must be an object or \"normal\"");
    NSDictionary *v = value;
    NSArray *known = @[@"st", @"st_mm", @"bbb", @"av_block", @"pr_ms", @"escape", @"extra", @"interpretation"];
    for (id k in v) if (![known containsObject:k]) SLFAIL(([NSString stringWithFormat:@"set_ecg_morphology: unknown field '%@'", k]));
    NSString *(^str)(NSString *, NSArray *, NSString *, NSString **) = ^NSString *(NSString *k, NSArray *allowed, NSString *def, NSString **err) {
        id x = v[k];
        if (!x) return def;
        if (x == [NSNull null]) x = @"none";
        if (![x isKindOfClass:[NSString class]] || ![allowed containsObject:x]) {
            *err = [NSString stringWithFormat:@"set_ecg_morphology: %@ must be one of %@", k, [allowed componentsJoinedByString:@", "]]; return nil;
        }
        return x;
    };
    NSString *e = nil;
    NSString *st = str(@"st", SLEcgStValues(), cur.st, &e); if (e) SLFAIL(e);
    NSString *bbb = str(@"bbb", SLEcgBbbValues(), cur.bbb, &e); if (e) SLFAIL(e);
    NSString *av = str(@"av_block", SLEcgAvValues(), cur.avBlock, &e); if (e) SLFAIL(e);
    NSString *esc = str(@"escape", SLEcgEscapeValues(), cur.escape, &e); if (e) SLFAIL(e);
    double stMm = ![st isEqualToString:cur.st] ? 0.0 : cur.stMm;
    if (v[@"st_mm"]) {
        id x = v[@"st_mm"];
        if (x == [NSNull null]) stMm = 0.0;
        else if (!SLIsNumberNotBool(x) || !([x doubleValue] >= 0.5 && [x doubleValue] <= 8.0)) SLFAIL(@"set_ecg_morphology: st_mm must be 0.5-8");
        else stMm = [x doubleValue];
    }
    NSInteger pr = ![av isEqualToString:@"first"] ? 0 : cur.prMs;
    if (v[@"pr_ms"]) {
        id x = v[@"pr_ms"];
        if (x == [NSNull null]) pr = 0;
        else if (!SLIsNumberNotBool(x) || !([x doubleValue] >= 210 && [x doubleValue] <= 400)) SLFAIL(@"set_ecg_morphology: pr_ms must be 210-400");
        else pr = (NSInteger)[x doubleValue];
    }
    NSArray *extras = cur.extras;
    if (v[@"extra"]) {
        id x = v[@"extra"];
        NSArray *l;
        if (x == [NSNull null] || [x isEqual:@"none"]) l = @[];
        else if ([x isKindOfClass:[NSString class]]) l = @[x];
        else if ([x isKindOfClass:[NSArray class]]) l = x;
        else SLFAIL(@"set_ecg_morphology: extra must be an array");
        NSMutableArray *out = [NSMutableArray array];
        for (id y in l) {
            if (![y isKindOfClass:[NSString class]] || ![SLEcgExtraValues() containsObject:y])
                SLFAIL(([@"set_ecg_morphology: extra values: " stringByAppendingString:[SLEcgExtraValues() componentsJoinedByString:@", "]]));
            if (![out containsObject:y]) [out addObject:y];
        }
        NSMutableArray *ord = [NSMutableArray array];          // ordine fisso (confronti stabili)
        for (NSString *z in SLEcgExtraValues()) if ([out containsObject:z]) [ord addObject:z];
        extras = ord;
    }
    BOOL interp = cur.interpretation;
    if (v[@"interpretation"]) {
        id x = v[@"interpretation"];
        if (!SLIsBool(x)) SLFAIL(@"set_ecg_morphology: interpretation must be true or false");
        interp = [x boolValue];
    }
    if ([extras containsObject:@"wpw"] && ![bbb isEqualToString:@"none"]) SLFAIL(@"set_ecg_morphology: wpw cannot be combined with a bundle branch block");
    if ([extras containsObject:@"wpw"] && ![av isEqualToString:@"none"]) SLFAIL(@"set_ecg_morphology: wpw cannot be combined with an AV block");
    if ([extras containsObject:@"hyperkalemia"] && [extras containsObject:@"hyperkalemia_severe"]) SLFAIL(@"set_ecg_morphology: choose hyperkalemia or hyperkalemia_severe");
    if ([extras containsObject:@"hypokalemia"] && ([extras containsObject:@"hyperkalemia"] || [extras containsObject:@"hyperkalemia_severe"]))
        SLFAIL(@"set_ecg_morphology: hypokalemia and hyperkalemia are mutually exclusive");
    if (error) *error = nil;
    return [[SLEcgMorph alloc] initWithSt:st stMm:stMm bbb:bbb avBlock:av prMs:pr escape:esc extras:extras interpretation:interp];
#undef SLFAIL
}
@end
