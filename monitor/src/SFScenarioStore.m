// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/SFScenarioStore.kt (cuore Android) — back-port 04/12/2026
// Senza gli scenari 118 dell'Android (merge118/SFScenari118): sull'iPad solo gli esempi di serie.
#import "SFScenarioStore.h"
#import "SimulationState.h"
#import "SFFunzioni2211.h"
#import "SFEcgMorphology.h"

static const NSUInteger kMaxScenarios = 40, kMaxPhases = 24;

@implementation SFScenarioStore {
    NSString *_path;
    SimulationState *_state;
    NSMutableArray<NSDictionary *> *_list;
    NSString *_runId; NSInteger _phase; NSTimeInterval _phaseAt;
}

- (instancetype)initWithPath:(NSString *)path state:(SimulationState *)state {
    if ((self = [super init])) {
        _path = [path copy]; _state = state; _phase = -1;
        NSData *d = path ? [NSData dataWithContentsOfFile:path] : nil;
        id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
        _list = [NSMutableArray array];
        if ([j isKindOfClass:[NSArray class]]) {
            for (id s in j) { NSDictionary *n = [self normalize:s error:NULL]; if (n) [_list addObject:n]; }
        } else {
            for (NSDictionary *s in [SFScenarioStore exampleScenarios]) { NSDictionary *n = [self normalize:s error:NULL]; if (n) [_list addObject:n]; }
        }
    }
    return self;
}

- (void)persist {
    if (!_path) return;
    NSData *d = [NSJSONSerialization dataWithJSONObject:_list options:0 error:NULL];
    [[NSFileManager defaultManager] createDirectoryAtPath:[_path stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL];
    [d writeToFile:_path atomically:YES];
}

static NSString *Text(id v, NSUInteger max) {
    if (![v isKindOfClass:[NSString class]]) return @"";
    NSString *s = [v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return s.length > max ? [s substringToIndex:max] : s;
}

// Controlla e ripulisce uno scenario. I parametri delle fasi sono validati dal modello (stessi limiti di "transition").
- (NSDictionary *)normalize:(id)in error:(NSString **)error {
#define FAIL(...) do { if (error) *error = [NSString stringWithFormat:__VA_ARGS__]; return nil; } while (0)
    if (![in isKindOfClass:[NSDictionary class]]) FAIL(@"scenario must be an object");
    NSString *name = Text(in[@"name"], 60);
    if (!name.length) FAIL(@"scenario: name is required");
    NSArray *phases = in[@"phases"];
    if (![phases isKindOfClass:[NSArray class]] || phases.count < 1 || phases.count > kMaxPhases) FAIL(@"scenario: phases must be 1..%lu", (unsigned long)kMaxPhases);
    NSMutableArray *out = [NSMutableArray array];
    NSUInteger i = 0;
    for (id p in phases) {
        i++;
        if (![p isKindOfClass:[NSDictionary class]]) FAIL(@"phase %lu is not an object", (unsigned long)i);
        NSMutableDictionary *q = [NSMutableDictionary dictionary];
        NSString *pn = Text(p[@"name"], 40);
        q[@"name"] = pn.length ? pn : [NSString stringWithFormat:@"Fase %lu", (unsigned long)i];
        q[@"note"] = Text(p[@"note"], 200);
        NSDictionary *params = [p[@"params"] isKindOfClass:[NSDictionary class]] ? p[@"params"] : @{};
        NSString *rhythm = [p[@"rhythm"] isKindOfClass:[NSString class]] && [p[@"rhythm"] length] ? p[@"rhythm"] : nil;
        NSInteger dur = [p[@"duration_s"] respondsToSelector:@selector(integerValue)] ? [p[@"duration_s"] integerValue] : 0;
        if (dur < 0 || dur > 3600) FAIL(@"phase %lu: duration_s out of range [0..3600]", (unsigned long)i);
        q[@"duration_s"] = @(dur);
        BOOL hasExtra = NO;
        if ([p[@"temperature_c"] isKindOfClass:[NSNumber class]]) {
            double t = [p[@"temperature_c"] doubleValue];
            if (t < 25 || t > 45) FAIL(@"phase %lu: temperature_c out of range [25..45]", (unsigned long)i);
            q[@"temperature_c"] = @(round(t * 10) / 10); hasExtra = YES;
        }
        if ([p[@"crt_s"] isKindOfClass:[NSNumber class]]) {
            double c = [p[@"crt_s"] doubleValue];
            if (c < 0.5 || c > 10) FAIL(@"phase %lu: crt_s out of range [0.5..10]", (unsigned long)i);
            q[@"crt_s"] = @(round(c * 2) / 2); hasExtra = YES;
        }
        // ANDROID (guasti 22/11): facoltativo, malfunzionamenti simulati del dispositivo all'inizio della fase
        id df = p[@"device_faults"];
        if (df) {
            NSArray *kinds = SLDeviceFaultKinds(); BOOL bad = ![df isKindOfClass:[NSArray class]] || [df count] > kinds.count;
            if (!bad) for (id k in df) if (![k isKindOfClass:[NSString class]] || ![kinds containsObject:k]) bad = YES;
            if (bad) FAIL(@"phase %lu: device_faults must be a list of %@", (unsigned long)i, [kinds componentsJoinedByString:@", "]);
            NSMutableArray *u = [NSMutableArray array]; for (id k in df) if (![u containsObject:k]) [u addObject:k];
            q[@"device_faults"] = u; hasExtra = YES;
        }
        // ANDROID (funzioni mancanti 22/11): facoltativi, ventilazione (CC-04/AE-12), T2, linea arteriosa, esami (oggetti
        // degli stessi comandi set_ventilation / set_temperature2 / set_art_line / set_labs: controllati su uno stato di prova)
        if ([p[@"temperature2_c"] isKindOfClass:[NSNumber class]]) {
            double t = [p[@"temperature2_c"] doubleValue];
            if (t < 25 || t > 45) FAIL(@"phase %lu: temperature2_c out of range [25..45]", (unsigned long)i);
            q[@"temperature2_c"] = @(round(t * 10) / 10); hasExtra = YES;
        }
        for (NSArray *kc in @[@[@"ventilation", @"set_ventilation"], @[@"art_line", @"set_art_line"], @[@"labs", @"set_labs"]]) {
            id v = p[kc[0]];
            if (!v || v == [NSNull null]) continue;
            if (![v isKindOfClass:[NSDictionary class]]) FAIL(@"phase %lu: %@ must be an object", (unsigned long)i, kc[0]);
            NSString *err = nil;
            if (![[[SimulationState alloc] initWithDeviceId:@"probe"] applyCommand:@{@"command": kc[1], @"value": v} error:&err])
                FAIL(@"phase %lu: %@: %@", (unsigned long)i, kc[0], err ?: @"invalid value");
            q[kc[0]] = [v copy]; hasExtra = YES;
        }
        // ANDROID (regia morfologie ECG 22/11): facoltativa, la morfologia dell'ECG della fase (stesso valore di
        // set_ecg_morphology: oggetto parziale o "normal"); controllata su un ECG normale, applicata dentro la transizione
        id em = p[@"ecg_morphology"];
        if (em && em != [NSNull null]) {
            NSString *err = nil;
            SLEcgMorph *mm = [SFEcgMorphology parse:em cur:[SLEcgMorph NORMAL] error:&err];
            if (err || !mm) FAIL(@"phase %lu: %@", (unsigned long)i, [(err ?: @"bad ecg_morphology") stringByReplacingOccurrencesOfString:@"set_ecg_morphology" withString:@"ecg_morphology"]);
            q[@"ecg_morphology"] = [em isKindOfClass:[NSString class]] ? @"normal" : [em copy];
            hasExtra = YES;
        }
        if (params.count || rhythm) {
            NSMutableDictionary *t = [@{@"params": params, @"duration_s": @(dur)} mutableCopy];
            if (rhythm) t[@"rhythm"] = rhythm;
            NSString *e = nil;
            if (![_state validateTransition:t error:&e]) FAIL(@"phase %lu: %@", (unsigned long)i, e ?: @"invalid parameters");
            NSNumber *s = params[@"systolic_mmhg"], *d = params[@"diastolic_mmhg"];
            if (s && d && [d respondsToSelector:@selector(integerValue)] && [s respondsToSelector:@selector(integerValue)] && d.integerValue >= s.integerValue) FAIL(@"phase %lu: diastolic must be lower than systolic", (unsigned long)i);
            NSMutableDictionary *pp = [NSMutableDictionary dictionary];
            for (NSString *k in params) pp[k] = @((long long)([params[k] respondsToSelector:@selector(integerValue)] ? [params[k] integerValue] : 0));
            q[@"params"] = pp;
            if (rhythm) q[@"rhythm"] = rhythm;
        } else {
            if (!hasExtra) FAIL(@"phase %lu is empty: set a rhythm or at least one parameter", (unsigned long)i);
            q[@"params"] = @{};
        }
        [out addObject:q];
    }
    NSString *sid = Text(in[@"id"], 40);
    if (!sid.length) sid = [NSString stringWithFormat:@"sc-%08x%04x", (unsigned)[NSDate date].timeIntervalSince1970, arc4random_uniform(0xffff)];
    return @{@"id": sid, @"name": name, @"notes": Text(in[@"notes"], 600), @"phases": out};
#undef FAIL
}

- (NSArray<NSDictionary *> *)scenarios { @synchronized (self) { return [_list copy]; } }

- (NSInteger)indexOf:(NSString *)sid {
    for (NSUInteger i = 0; i < _list.count; i++) if ([_list[i][@"id"] isEqual:sid]) return (NSInteger)i;
    return -1;
}

- (NSDictionary *)save:(NSDictionary *)scenario error:(NSString **)error {
    @synchronized (self) {
        NSDictionary *n = [self normalize:scenario error:error];
        if (!n) return nil;
        NSInteger i = [self indexOf:n[@"id"]];
        if (i >= 0) {
            _list[i] = n;
            // scenario in corso modificato: si resta sulla stessa fase se esiste ancora
            if ([_runId isEqual:n[@"id"]] && _phase >= (NSInteger)[n[@"phases"] count]) _phase = (NSInteger)[n[@"phases"] count] - 1;
        } else {
            if (_list.count >= kMaxScenarios) { if (error) *error = [NSString stringWithFormat:@"too many scenarios (max %lu): delete one first", (unsigned long)kMaxScenarios]; return nil; }
            [_list addObject:n];
        }
        [self persist];
        return n;
    }
}

- (BOOL)deleteId:(NSString *)sid error:(NSString **)error {
    @synchronized (self) {
        NSInteger i = [self indexOf:sid];
        if (i < 0) { if (error) *error = @"scenario not found"; return NO; }
        [_list removeObjectAtIndex:i];
        if ([_runId isEqual:sid]) { _runId = nil; _phase = -1; }
        [self persist];
        return YES;
    }
}

// chiamare con @synchronized già acquisito
// ANDROID (transizioni ritmo 22/11): immediate = la fase da cui parte lo scenario (il paziente è già così: niente preludio);
// le fasi successive cambiano ritmo con il preludio fisiologico (onset auto)
- (BOOL)applyPhase:(NSInteger)idx of:(NSDictionary *)sc error:(NSString **)error { return [self applyPhase:idx of:sc immediate:NO error:error]; }
- (BOOL)applyPhase:(NSInteger)idx of:(NSDictionary *)sc immediate:(BOOL)immediate error:(NSString **)error {
    __block NSString *err = nil;
    // ANDROID (funzioni mancanti 22/11): nel registro i comandi della fase risultano fatti da «scenario»
    NSNumber *ok = [SLCommandSource with:@"scenario" f:^id{ return @([self applyPhase0:idx of:sc immediate:immediate error:&err]); }];
    if (!ok.boolValue && error) *error = err;
    return ok.boolValue;
}
- (BOOL)applyPhase0:(NSInteger)idx of:(NSDictionary *)sc immediate:(BOOL)immediate error:(NSString **)error {
    NSArray *phases = sc[@"phases"];
    if (idx < 0 || idx >= (NSInteger)phases.count) { if (error) *error = @"phase out of range"; return NO; }
    NSDictionary *p = phases[idx];
    NSDictionary *params = [p[@"params"] isKindOfClass:[NSDictionary class]] ? p[@"params"] : @{};
    if (params.count || p[@"rhythm"] || p[@"ecg_morphology"]) {
        NSMutableDictionary *t = [@{@"params": params, @"duration_s": p[@"duration_s"] ?: @0} mutableCopy];
        if (p[@"rhythm"]) t[@"rhythm"] = p[@"rhythm"];
        if (p[@"ecg_morphology"]) t[@"ecg_morphology"] = p[@"ecg_morphology"];      // ANDROID (regia morfologie ECG 22/11)
        if (immediate) t[@"onset"] = @"immediate";
        if (![_state applyCommand:@{@"command": @"transition", @"value": t} error:error]) return NO;
    }
    if (p[@"temperature_c"]) [_state applyCommand:@{@"command": @"set_temperature", @"value": p[@"temperature_c"]} error:NULL];
    if (p[@"crt_s"]) [_state applyCommand:@{@"command": @"set_crt", @"value": p[@"crt_s"]} error:NULL];
    // ANDROID (funzioni mancanti 22/11)
    if (p[@"temperature2_c"]) [_state applyCommand:@{@"command": @"set_temperature2", @"value": p[@"temperature2_c"]} error:NULL];
    for (NSArray *kc in @[@[@"ventilation", @"set_ventilation"], @[@"art_line", @"set_art_line"], @[@"labs", @"set_labs"]])
        if (p[kc[0]]) [_state applyCommand:@{@"command": kc[1], @"value": p[kc[0]]} error:NULL];
    // ANDROID (guasti 22/11): la fase dichiara i malfunzionamenti: si parte da «dispositivo a posto» e si attivano quelli elencati
    if ([p[@"device_faults"] isKindOfClass:[NSArray class]]) {
        [_state applyCommand:@{@"command": @"clear_device_faults"} error:NULL];
        for (id k in p[@"device_faults"]) [_state applyCommand:@{@"command": @"set_device_fault", @"value": @{@"kind": k, @"on": @YES}} error:NULL];
    }
    _runId = [sc[@"id"] copy]; _phase = idx; _phaseAt = _state.clock();
    return YES;
}

- (BOOL)start:(NSString *)sid phase:(NSInteger)phase error:(NSString **)error {
    @synchronized (self) {
        NSInteger i = [self indexOf:sid];
        if (i < 0) { if (error) *error = @"scenario not found"; return NO; }
        // ANDROID (difetti clinici 22/11, CC-01): uno scenario parte da un ECG normale (la morfologia di uno scenario o di uno
        // stato di prima non resta); la fase la imposta se ne ha una
        [_state applyCommand:@{@"command": @"set_ecg_morphology", @"value": @"normal"} error:NULL];
        if (![self applyPhase:phase of:_list[i] immediate:YES error:error]) return NO;
        // ANDROID (avvio scenario 22/11): da PRONTO (o da terminato) avviare uno scenario a fasi = start_scenario (orologio da
        // 00:00, registro, simulazione in corso); con lo scenario già avviato l'orologio riparte da zero come prima
        SLSnapshot *sn = _state.snapshot;
        if (!sn.scenarioStarted || sn.scenarioEnded) [_state applyCommand:@{@"command": @"start_scenario"} error:NULL];
        else [_state applyCommand:@{@"command": @"reset_clock"} error:NULL];      // l'orologio di scenario riparte con lo scenario
        return YES;
    }
}

- (BOOL)gotoPhase:(NSInteger)phase error:(NSString **)error {
    @synchronized (self) {
        NSInteger i = _runId ? [self indexOf:_runId] : -1;
        if (i < 0) { if (error) *error = @"no scenario is running"; return NO; }
        return [self applyPhase:phase of:_list[i] error:error];
    }
}

- (BOOL)next:(NSString **)error {
    @synchronized (self) {
        NSInteger i = _runId ? [self indexOf:_runId] : -1;
        if (i < 0) { if (error) *error = @"no scenario is running"; return NO; }
        if (_phase + 1 >= (NSInteger)[_list[i][@"phases"] count]) { if (error) *error = @"already at the last phase"; return NO; }
        return [self applyPhase:_phase + 1 of:_list[i] error:error];
    }
}

- (void)stop { @synchronized (self) { _runId = nil; _phase = -1; } }

- (NSDictionary *)exportRun {
    @synchronized (self) {
        if (!_runId) return @{@"active": @NO};
        return @{@"active": @YES, @"id": _runId, @"phase": @((long long)_phase), @"phase_elapsed_s": @(MAX(0.0, _state.clock() - _phaseAt))};
    }
}
- (BOOL)restoreRun:(NSDictionary *)run error:(NSString **)error {
    @synchronized (self) {
        id act = [run isKindOfClass:[NSDictionary class]] ? run[@"active"] : nil;
        BOOL on = [act isKindOfClass:[NSNumber class]] && CFGetTypeID((__bridge CFTypeRef)act) == CFBooleanGetTypeID() && [act boolValue];   // come run["active"] != true
        if (!on) { _runId = nil; _phase = -1; return YES; }
        NSInteger i = [self indexOf:run[@"id"]];
        if (i < 0) { _runId = nil; _phase = -1; if (error) *error = @"scenario not found"; return NO; }
        NSInteger n = (NSInteger)[_list[i][@"phases"] count];
        NSInteger ph = [run[@"phase"] isKindOfClass:[NSNumber class]] ? [run[@"phase"] integerValue] : 0;
        double el = [run[@"phase_elapsed_s"] isKindOfClass:[NSNumber class]] ? [run[@"phase_elapsed_s"] doubleValue] : 0;
        if (!isfinite(el) || el < 0) el = 0;
        _runId = [_list[i][@"id"] copy]; _phase = MAX(0, MIN(n - 1, ph)); _phaseAt = _state.clock() - MIN(el, 86400.0);
        return YES;
    }
}

- (NSDictionary *)runInfo {
    @synchronized (self) {
        NSInteger i = _runId ? [self indexOf:_runId] : -1;
        if (i < 0) return @{@"active": @NO};
        NSDictionary *sc = _list[i]; NSArray *ph = sc[@"phases"];
        NSDictionary *p = ph[MIN(_phase, (NSInteger)ph.count - 1)];
        NSMutableDictionary *d = [@{@"active": @YES, @"id": sc[@"id"], @"name": sc[@"name"], @"phase": @((long long)_phase), @"phases": @((long long)ph.count),
                                    @"phase_name": p[@"name"], @"phase_note": p[@"note"] ?: @"",
                                    @"phase_time_s": @((long long)MAX(0.0, _state.clock() - _phaseAt))} mutableCopy];
        if (_phase + 1 < (NSInteger)ph.count) d[@"next_name"] = ph[_phase + 1][@"name"];
        return d;
    }
}

+ (NSArray<NSDictionary *> *)exampleScenarios {
#define P(hr, s, d, sp, rr, et) @{@"heart_rate_bpm": @(hr), @"systolic_mmhg": @(s), @"diastolic_mmhg": @(d), @"spo2_percent": @(sp), @"respiratory_rate_rpm": @(rr), @"etco2_mmhg": @(et)}
    return @[
      @{@"id": @"es-arresto-fv", @"name": @"Esempio · Dolore toracico, arresto in FV, ROSC",
        @"notes": @"Uomo, 58 anni, dolore toracico da 40 minuti. Obiettivi: riconoscere il peggioramento, defibrillazione precoce, gestione post-ROSC.",
        @"phases": @[
          @{@"name": @"Arrivo: dolore toracico", @"note": @"Monitoraggio, ECG, accesso venoso. Avanzare quando la squadra ha completato la valutazione.", @"duration_s": @0, @"rhythm": @"sinus", @"params": P(96, 150, 92, 96, 20, 36), @"crt_s": @2,
            @"ecg_morphology": @{@"st": @"nstemi_depression"}},   // ANDROID (difetti clinici 22/11, CC-01)
          @{@"name": @"Peggiora: ipoteso e tachicardico", @"note": @"Avanzare se non riconoscono il peggioramento o dopo la rivalutazione.", @"duration_s": @60, @"rhythm": @"sinus_tachycardia", @"params": P(122, 92, 58, 93, 24, 30), @"crt_s": @3},
          @{@"name": @"Arresto: fibrillazione ventricolare", @"note": @"RCP e defibrillazione. L'esito delle scariche si decide dal pannello Defibrillatore.", @"duration_s": @0, @"rhythm": @"vf", @"params": @{}},
          @{@"name": @"ROSC", @"note": @"Dopo la scarica efficace: valutazione ABCDE, ECG a 12 derivazioni.", @"duration_s": @30, @"rhythm": @"sinus_tachycardia", @"params": P(108, 98, 62, 94, 12, 42), @"crt_s": @3},
        ]},
      @{@"id": @"es-shock-settico", @"name": @"Esempio · Shock settico che risponde ai liquidi",
        @"notes": @"Donna, 72 anni, febbre e confusione. Obiettivi: riconoscere la sepsi, liquidi, rivalutazione.",
        @"phases": @[
          @{@"name": @"Arrivo: febbre e tachicardia", @"note": @"", @"duration_s": @0, @"rhythm": @"sinus_tachycardia", @"params": P(112, 105, 60, 94, 24, 32), @"temperature_c": @38.9, @"crt_s": @3},
          @{@"name": @"Shock", @"note": @"Avanzare qui se i liquidi tardano.", @"duration_s": @120, @"rhythm": @"sinus_tachycardia", @"params": P(134, 78, 42, 90, 30, 26), @"temperature_c": @39.2, @"crt_s": @5},
          @{@"name": @"Dopo il carico di liquidi", @"note": @"Avanzare quando il bolo è stato somministrato.", @"duration_s": @90, @"rhythm": @"sinus_tachycardia", @"params": P(110, 98, 58, 95, 22, 32), @"crt_s": @3},
        ]},
      @{@"id": @"es-insuff-resp", @"name": @"Esempio · Insufficienza respiratoria acuta",
        @"notes": @"Uomo, 66 anni, BPCO riacutizzata. Obiettivi: ossigeno controllato, ventilazione, rivalutazione.",
        @"phases": @[
          @{@"name": @"Arrivo: dispnea", @"note": @"", @"duration_s": @0, @"rhythm": @"sinus_tachycardia", @"params": P(108, 145, 88, 88, 28, 50)},
          @{@"name": @"Si esaurisce", @"note": @"Avanzare se non viene supportata la ventilazione.", @"duration_s": @120, @"rhythm": @"sinus_tachycardia", @"params": P(124, 150, 90, 80, 34, 62)},
          @{@"name": @"Bradipnea e sopore", @"note": @"", @"duration_s": @60, @"rhythm": @"sinus", @"params": P(88, 110, 70, 74, 8, 78)},
          @{@"name": @"Migliora con il supporto", @"note": @"Avanzare quando ventilano in modo efficace.", @"duration_s": @90, @"rhythm": @"sinus", @"params": P(96, 128, 78, 94, 18, 46)},
        ]},
    ];
#undef P
}
@end
