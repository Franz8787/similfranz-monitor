// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-state/src/main/kotlin/it/simulafranz/core/SFFunzioni2211.kt (cuore Android) — back-port 04/12/2026
#import "SFFunzioni2211.h"
#include <math.h>

static inline NSInteger SFRound(double d) { return (NSInteger)(d < 0 ? -floor(-d + 0.5) : floor(d + 0.5)); }   // = SLLround
// String.format(Locale.ITALY, "%.Nf")
static NSString *SFItaly(double v, int dec) {
    return [[NSString stringWithFormat:@"%.*f", dec, v] stringByReplacingOccurrencesOfString:@"." withString:@","];
}

/** Ritardi d'allarme di serie (secondi). hr/art/nibp 0: come i monitor ICU (la FC e la PA sono già medie); SpO2 qualche
 *  secondo (AACN 2018 suggerisce di valutare ~15 s), FR/EtCO2 qualche secondo, temperatura 10 s, apnea 20 s. */
NSDictionary<NSString *, NSNumber *> *SLDefaultAlarmDelays(void) {
    return @{@"hr": @0, @"spo2": @5, @"rr": @5, @"etco2": @5, @"art": @0, @"nibp": @0, @"temp": @10, @"apnea": @20};
}
NSArray<NSString *> *SLDefaultAlarmDelayKeys(void) { return @[@"hr", @"spo2", @"rr", @"etco2", @"art", @"nibp", @"temp", @"apnea"]; }

/** Limiti d'allarme NUOVI (IN-09). 0 = spento (di serie: nessun allarme nuovo, «non snaturare»). Temperature in decimi di °C. */
NSDictionary<NSString *, NSNumber *> *SLExtraLimitDefaults(void) {
    return @{@"art_sys_low": @90, @"art_sys_high": @180, @"nibp_sys_low": @90, @"nibp_sys_high": @180,
             @"art_map_low": @0, @"art_map_high": @0, @"nibp_map_low": @0, @"nibp_map_high": @0,
             @"spo2_high": @0, @"temp_low": @0, @"temp_high": @0};
}
NSArray<NSString *> *SLExtraLimitKeys(void) {
    return @[@"art_sys_low", @"art_sys_high", @"nibp_sys_low", @"nibp_sys_high", @"art_map_low", @"art_map_high", @"nibp_map_low",
             @"nibp_map_high", @"spo2_high", @"temp_low", @"temp_high"];
}
NSDictionary<NSString *, NSArray<NSNumber *> *> *SLExtraLimitRanges(void) {
    return @{@"art_sys_low": @[@30, @250], @"art_sys_high": @[@50, @300], @"nibp_sys_low": @[@30, @250], @"nibp_sys_high": @[@50, @300],
             @"art_map_low": @[@30, @150], @"art_map_high": @[@40, @200], @"nibp_map_low": @[@30, @150], @"nibp_map_high": @[@40, @200],
             @"spo2_high": @[@80, @100], @"temp_low": @[@300, @380], @"temp_high": @[@340, @420]};
}
NSSet<NSString *> *SLOffableLimits(void) {
    static NSSet *s; static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [NSSet setWithArray:@[@"art_map_low", @"art_map_high", @"nibp_map_low", @"nibp_map_high", @"spo2_high", @"temp_low", @"temp_high"]]; });
    return s;
}

/** Nome leggibile di un limite (registro, regia). */
NSString *SLLimitLabel(NSString *k) {
    static NSDictionary *d; static dispatch_once_t o;
    dispatch_once(&o, ^{ d = @{
        @"hr_low": @"FC bassa", @"hr_high": @"FC alta", @"spo2_low": @"SpO₂ bassa", @"spo2_high": @"SpO₂ alta",
        @"rr_low": @"FR bassa", @"rr_high": @"FR alta", @"etco2_low": @"EtCO₂ bassa", @"etco2_high": @"EtCO₂ alta",
        @"sys_low": @"PA sistolica bassa", @"sys_high": @"PA sistolica alta",
        @"art_sys_low": @"ART sistolica bassa", @"art_sys_high": @"ART sistolica alta", @"nibp_sys_low": @"NIBP sistolica bassa", @"nibp_sys_high": @"NIBP sistolica alta",
        @"art_map_low": @"ART PAM bassa", @"art_map_high": @"ART PAM alta", @"nibp_map_low": @"NIBP PAM bassa", @"nibp_map_high": @"NIBP PAM alta",
        @"temp_low": @"temperatura bassa", @"temp_high": @"temperatura alta"}; });
    return (k ? d[k] : nil) ?: k;
}
NSString *SLLimitValueText(NSString *k, NSInteger v) {
    if (v == 0 && [SLOffableLimits() containsObject:k]) return @"spento";
    if ([k hasPrefix:@"temp"]) return [NSString stringWithFormat:@"%@ °C", SFItaly(v / 10.0, 1)];
    return [NSString stringWithFormat:@"%ld", (long)v];
}

void SLArtLineMathApplyC(NSInteger s, NSInteger d, NSInteger damping, BOOL occluded, double offset, NSInteger *outS, NSInteger *outD) {
    if (s < 0 || d < 0) { *outS = s; *outD = d; return; }
    double m = (s + 2.0 * d) / 3.0;
    double ss = (double)s, dd = (double)d;
    if (occluded) { ss = m + 1; dd = m - 1; }
    else if (damping == 1) { ss = m + 0.55 * (s - m); dd = m + 0.55 * (d - m); }
    else if (damping == 2) { double pp = (double)(s - d); ss = s + 0.22 * pp; dd = d - 0.06 * pp; }
    ss += offset; dd += offset;
    NSInteger si = MAX(0, SFRound(ss)), di = MAX(0, MIN(si - 1, SFRound(dd)));
    *outS = si; *outD = si == 0 ? 0 : di;
}

/** ANDROID (IN-13): valori di regia «da laboratorio/bilancio». Chiave -> (min, max, decimali, etichetta, unità). */
NSDictionary<NSString *, NSArray *> *SLLabFields(void) {
    static NSDictionary *d; static dispatch_once_t o;
    dispatch_once(&o, ^{ d = @{
        @"ph": @[@6.8, @7.8, @2, @"pH", @""], @"pao2_mmhg": @[@20.0, @600.0, @0, @"PaO₂", @"mmHg"], @"paco2_mmhg": @[@10.0, @150.0, @0, @"PaCO₂", @"mmHg"],
        @"hco3_mmol": @[@2.0, @50.0, @1, @"HCO₃⁻", @"mmol/l"], @"be_mmol": @[@-30.0, @30.0, @1, @"BE", @"mmol/l"],
        @"lactate_mmol": @[@0.2, @25.0, @1, @"lattati", @"mmol/l"], @"glucose_mgdl": @[@10.0, @900.0, @0, @"glicemia", @"mg/dl"],
        @"potassium_mmol": @[@1.0, @10.0, @1, @"K⁺", @"mmol/l"], @"hb_gdl": @[@2.0, @22.0, @1, @"Hb", @"g/dl"],
        @"urine_ml_h": @[@0.0, @1000.0, @0, @"diuresi", @"ml/h"], @"balance_ml": @[@-20000.0, @20000.0, @0, @"bilancio", @"ml"]}; });
    return d;
}
NSArray<NSString *> *SLLabFieldKeys(void) {
    return @[@"ph", @"pao2_mmhg", @"paco2_mmhg", @"hco3_mmol", @"be_mmol", @"lactate_mmol", @"glucose_mgdl", @"potassium_mmol", @"hb_gdl",
             @"urine_ml_h", @"balance_ml"];
}
NSString *SLLabText(NSString *k, double v) {
    NSArray *f = k ? SLLabFields()[k] : nil;
    if (!f) return [NSString stringWithFormat:@"%@ %@", k, @(v)];   // Kotlin "$k $v"
    int dec = [f[2] intValue];
    NSString *num = dec == 0 ? [NSString stringWithFormat:@"%lld", (long long)floor(v + 0.5)]   /* Math.round di Java */ : SFItaly(v, dec);
    NSString *u = f[4];
    return [NSString stringWithFormat:@"%@ %@%@", f[3], num, u.length ? [@" " stringByAppendingString:u] : @""];
}

@implementation SLAlarmGate { NSMutableDictionary<NSString *, NSNumber *> *_since; }
- (instancetype)init { if ((self = [super init])) _since = [NSMutableDictionary dictionary]; return self; }
- (BOOL)held:(NSString *)key cond:(BOOL)cond now:(double)now delay:(NSInteger)delay {
    @synchronized(self) {
        if (!cond) { [_since removeObjectForKey:key]; return NO; }
        if (delay <= 0) { if (!_since[key]) _since[key] = @(now); return YES; }
        NSNumber *t = _since[key];
        if (!t) { t = @(now); _since[key] = t; }
        double t0 = t.doubleValue;
        if (now < t0) { _since[key] = @(now); return NO; }
        return now - t0 >= delay;
    }
}
- (void)clear { @synchronized(self) { [_since removeAllObjects]; } }
@end

@implementation SFTrendStore { NSMutableArray *_rows; double _lastT; NSInteger _maxRows; }
- (instancetype)init {
    if ((self = [super init])) { _rows = [NSMutableArray array]; _lastT = -1e9; _intervalS = 5.0; _maxRows = 4 * 3600 / 5; }   // 4 ore
    return self;
}
- (void)clear { @synchronized(self) { [_rows removeAllObjects]; _lastT = -1e9; } }
- (BOOL)due:(double)t { @synchronized(self) { return t - _lastT >= _intervalS || t < _lastT; } }
- (void)add:(double)t row:(NSDictionary<NSString *, id> *)row {
    @synchronized(self) {
        if (t < _lastT) [_rows removeAllObjects];          // orologio di scenario azzerato: si riparte
        _lastT = t;
        [_rows addObject:[row copy]];
        if ((NSInteger)_rows.count > _maxRows) [_rows removeObjectsInRange:NSMakeRange(0, _rows.count - _maxRows)];
    }
}
- (NSArray<NSDictionary<NSString *, id> *> *)since:(double)since step:(NSInteger)step {
    @synchronized(self) {
        NSMutableArray *out = [NSMutableArray array];
        double next = -1e9;
        for (NSDictionary *r in _rows) {
            id tv = r[@"t"];
            if (![tv isKindOfClass:[NSNumber class]]) continue;
            double t = [tv doubleValue];
            if (t < since) continue;
            if (step > _intervalS && t < next) continue;
            [out addObject:r]; if (step > _intervalS) next = floor(t / step) * step + step;
        }
        return out;
    }
}
- (NSInteger)size { @synchronized(self) { return (NSInteger)_rows.count; } }
@end

@implementation SLArtLineMath
+ (NSArray<NSNumber *> *)apply:(NSInteger)s d:(NSInteger)d damping:(NSInteger)damping occluded:(BOOL)occluded offset:(double)offset {
    NSInteger a, b; SLArtLineMathApplyC(s, d, damping, occluded, offset, &a, &b);
    return @[@((long)a), @((long)b)];
}
+ (double)levelOffset:(NSInteger)levelCm { return -0.74 * levelCm; }
+ (NSString *)dampingName:(NSInteger)k { return k == 1 ? @"over" : (k == 2 ? @"under" : @"optimal"); }
+ (NSInteger)dampingIndex:(id)n {
    if ([n isEqual:@"over"] || [n isEqual:@"overdamped"]) return 1;
    if ([n isEqual:@"under"] || [n isEqual:@"underdamped"]) return 2;
    if ([n isEqual:@"optimal"]) return 0;
    return -1;
}
@end

@implementation SLStateEvent
- (instancetype)initWithSeq:(NSInteger)seq kind:(NSString *)kind text:(NSString *)text tag:(NSString *)tag by:(NSString *)by
                      extra:(NSDictionary<NSString *, id> *)extra {
    if ((self = [super init])) { _seq = seq; _kind = [kind copy]; _text = [text copy]; _tag = [tag copy]; _by = [by copy]; _extra = [extra copy]; }
    return self;
}
@end

static NSString *const kSLCommandSourceKey = @"it.simulafranz.SLCommandSource";
@implementation SLCommandSource
+ (NSString *)current { return [NSThread currentThread].threadDictionary[kSLCommandSourceKey]; }
+ (id)with:(NSString *)by f:(id (^)(void))f {
    NSMutableDictionary *td = [NSThread currentThread].threadDictionary;
    NSString *old = td[kSLCommandSourceKey];
    if (by) td[kSLCommandSourceKey] = by; else [td removeObjectForKey:kSLCommandSourceKey];
    @try { return f(); }
    @finally { if (old) td[kSLCommandSourceKey] = old; else [td removeObjectForKey:kSLCommandSourceKey]; }
}
@end
