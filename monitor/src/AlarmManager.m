// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/AlarmManager.kt (cuore Android) — back-port 04/12/2026
#import "AlarmManager.h"
#import "SimulationState.h"
#import "SFFunzioni2211.h"
#import "SFLayoutCatalog.h"

@implementation SLAlarmResult
- (instancetype)initWithLevel:(SLAlarmLevel)level messages:(NSArray<NSString *> *)messages violated:(NSSet<NSString *> *)violated
                     severity:(NSDictionary<NSString *, NSNumber *> *)severity levels:(NSDictionary<NSString *, NSNumber *> *)levels {
    if ((self = [super init])) {
        _level = level; _messages = [messages copy] ?: @[]; _violated = [violated copy] ?: [NSSet set];
        _severity = [severity copy] ?: @{}; _levels = [levels copy] ?: @{};
    }
    return self;
}
@end

// ANDROID (22/11): dal catalogo, così vale anche per i monitor-defibrillatori nuovi: tutti i layout di tipo «defib», più il alcuni dispositivi
BOOL SLPadsEcgLayout(NSString *layout) {
    if ([layout isEqualToString:@"extrah"]) return YES;
    if (!layout) return NO;
    for (NSDictionary *it in SFLayoutCatalogAll()) if ([it[@"id"] isEqual:layout] && [it[@"kind"] isEqual:@"defib"]) return YES;
    return NO;
}

NSSet<NSString *> *SLPauseBreakingAlarms(void) {
    static NSSet *s; static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [NSSet setWithArray:@[@"FIBRILLAZIONE VENTRICOLARE", @"TACHICARDIA VENTRICOLARE", @"ASISTOLIA", @"APNEA"]]; });
    return s;
}

@implementation SLAlarmPauseGuard { BOOL _wasMuted; NSMutableSet<NSString *> *_known; int _modeSeen; }
- (instancetype)init { if ((self = [super init])) { _known = [NSMutableSet set]; _breakMode = 1; _modeSeen = 1; } return self; }
- (BOOL)update:(BOOL)muted result:(SLAlarmResult *)r { return [self update:muted r:r]; }
- (BOOL)update:(BOOL)muted r:(SLAlarmResult *)r {
    NSMutableSet *cur = [NSMutableSet set];
    for (NSString *m in r.messages) {
        NSInteger lv = [r.levels[m] integerValue];
        BOOL brk = _breakMode == 1 ? [SLPauseBreakingAlarms() containsObject:m]
                 : _breakMode == 2 ? lv >= SLAlarmHigh
                 : _breakMode == 3 ? lv >= SLAlarmMedium : NO;
        if (brk) [cur addObject:m];
    }
    if (!muted) { _wasMuted = NO; [_known removeAllObjects]; _modeSeen = _breakMode; return NO; }
    if (!_wasMuted || _modeSeen != _breakMode) { _wasMuted = YES; _modeSeen = _breakMode; [_known removeAllObjects]; [_known unionSet:cur]; return NO; }
    [_known intersectSet:cur];
    for (NSString *m in cur) if (![_known containsObject:m]) { _wasMuted = NO; [_known removeAllObjects]; return YES; }
    return NO;
}
@end

// String.format(Locale.ITALY, "%.1f")
static NSString *SLIt1(double v) { return [[NSString stringWithFormat:@"%.1f", v] stringByReplacingOccurrencesOfString:@"." withString:@","]; }

@implementation AlarmManager

/** FC contata dalle piastre (stesse regole di displayedHeartRate, che vale per gli elettrodi). */
static NSInteger padsHeartRate(SLSnapshot *s) {
    if (s.defib.paceCapture) return s.defib.paceRate;
    if ([s.rhythm isEqualToString:SLRhythmVentricularFib]) return -1;
    if ([s.rhythm isEqualToString:SLRhythmAsystole]) return 0;
    return s.monHeartRate > 0 ? s.monHeartRate : -1;
}

+ (SLAlarmResult *)evaluate:(SLSnapshot *)s {
    NSMutableArray<NSString *> *high = [NSMutableArray array], *med = [NSMutableArray array], *tech = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSNumber *> *sev = [NSMutableDictionary dictionary];   // parametro -> gravità massima
    void (^MARK)(NSString *, SLAlarmLevel) = ^(NSString *k, SLAlarmLevel lvl) { if ([sev[k] integerValue] < lvl) sev[k] = @(lvl); };
    // ANDROID (funzioni mancanti 22/11, IN-08): ritardo d'allarme per parametro (la condizione deve durare N s)
    SLAlarmGate *gate = s.alarmGate; double now = s.alarmNow;
    BOOL (^H)(NSString *, BOOL, NSString *) = ^BOOL(NSString *key, BOOL cond, NSString *param) {
        return gate ? [gate held:key cond:cond now:now delay:[s alarmDelay:param]] : cond;
    };
    // limite nuovo con ripiego sul vecchio (stati salvati prima dei limiti separati)
    NSInteger (^LIM)(NSString *, NSString *) = ^NSInteger(NSString *k, NSString *old) { NSNumber *v = s.alarmLimits[k]; return v ? v.integerValue : [s limit:old]; };
#define FMT(...) [NSString stringWithFormat:__VA_ARGS__]
    if (s.simulationRunning) {
        // --- ECG: il monitor "vede" il ritmo con gli elettrodi collegati oppure, nei monitor-defibrillatori, dalle
        // piastre (ANDROID, difetti clinici 22/11, IN-11: con le sole piastre contano la FC e allarmano FV/TV/asistolia
        // dalla derivazione PIASTRE; «elettrodi staccati» solo se gli elettrodi erano in uso)
        BOOL padsSrc = !s.ecgConnected && s.padsConnected && SLPadsEcgLayout(s.layout);
        if (!s.ecgConnected && !padsSrc) {
            if (s.ecgLeadsOffAlarm) [tech addObject:@"ECG ELETTRODI SCOLLEGATI"];   // IN-01: mai collegati = ECG spento, nessun allarme
        } else {
            // ANDROID (IN-10/IN-18): un solo elettrodo staccato, tracciato disturbato
            if (s.ecgElectrodeOff && s.ecgConnected) [tech addObject:FMT(@"ECG %@ SCOLLEGATO", [s.ecgElectrodeOff uppercaseString])];
            if (s.ecgConnected && s.ecgNoise > 0) [tech addObject:@"ECG DISTURBO/RUMORE"];
            NSString *r = s.rhythm;
            BOOL rVT = [r isEqualToString:SLRhythmVentricularTachy] || [r isEqualToString:SLRhythmVentricularTachyPulse] ||
                       [r isEqualToString:SLRhythmTorsades];                    // 05/12: torsione = TV polimorfa
            if ([r isEqualToString:SLRhythmVentricularFib]) { [high addObject:@"FIBRILLAZIONE VENTRICOLARE"]; MARK(@"hr", SLAlarmHigh); }
            else if (rVT) { [high addObject:@"TACHICARDIA VENTRICOLARE"]; MARK(@"hr", SLAlarmHigh); }
            else if ([r isEqualToString:SLRhythmAsystole] && !s.defib.paceCapture) { [high addObject:@"ASISTOLIA"]; MARK(@"hr", SLAlarmHigh); }
            // 05/12: pausa dei QRS (effetto dell'adenosina): ASISTOLIA dopo 4 s senza QRS (soglia di serie dei monitor
            // multiparametrici, es. alcuni dispositivi «Asystole Thresh.» 4,0 s), PAUSA (media priorità) da 3 s (approssimazione)
            else if (s.qrsPauseS >= 4.0 && !s.defib.paceCapture) { [high addObject:@"ASISTOLIA"]; MARK(@"hr", SLAlarmHigh); }
            else if (s.qrsPauseS >= 3.0 && !s.defib.paceCapture) { [med addObject:@"PAUSA"]; MARK(@"hr", SLAlarmMedium); }
            NSInteger hr = padsSrc ? padsHeartRate(s) : s.monDisplayedHeartRate;   // ANDROID (numerici realistici 22/11): il numero a schermo
            // regola dei layout personalizzati
            BOOL pacedAlt = NO;
            if ([s alarmOn:@"hr"] && hr > 0 && !pacedAlt && !rVT) {
                NSInteger lo = [s limit:@"hr_low"], hi = [s limit:@"hr_high"];
                if (H(@"hr_low", hr < lo, @"hr")) { BOOL crit = hr < lo - 10; [(crit ? high : med) addObject:FMT(@"FC < %ld", (long)lo)]; MARK(@"hr", crit ? SLAlarmHigh : SLAlarmMedium); }
                if (H(@"hr_high", hr > hi, @"hr")) { BOOL crit = hr > hi + 30; [(crit ? high : med) addObject:FMT(@"FC > %ld", (long)hi)]; MARK(@"hr", crit ? SLAlarmHigh : SLAlarmMedium); }
            }
        }
        // --- SpO2 ---
        if (!s.spo2Connected) { if (s.spo2ProbeOffAlarm) [tech addObject:@"SpO2 SONDA SCOLLEGATA"]; }   // IN-01: mai collegata = spenta
        else if (s.spo2CuffOccluded) [tech addObject:@"SpO2: NIBP STESSO BRACCIO"];
        else if (!s.spo2SignalValid) [tech addObject:@"SpO2 SEGNALE SCARSO"];
        else if (s.spo2WeakSignal && s.pulsePresent) [tech addObject:@"SpO2 SEGNALE DEBOLE"];   // ANDROID (perfusione 22/11): PAM critica
        // IN-07: il movimento marcato dà un artefatto (segnale instabile), non una «bassa perfusione»
        else if (s.patientMotion == 2 && s.spo2Displayable && s.systolic >= 70 && !s.spo2LowPerfusionFlag) [tech addObject:@"SpO2 ARTEFATTO DA MOVIMENTO"];
        else if (s.lowPerfusion) [tech addObject:@"SpO2 BASSA PERFUSIONE"];
        else if (s.spo2Acquiring && s.pulsePresent) [tech addObject:@"SpO2 RICERCA POLSO"];   // ANDROID (IN-18)
        if (!s.spo2Connected || !s.spo2SignalValid) {}
        else if (![s alarmOn:@"spo2"]) {}
        else if (!s.pulsePresent) { [med addObject:@"SpO2 NESSUN POLSO"]; MARK(@"spo2", SLAlarmMedium); }
        else if (s.spo2Acquiring || s.spo2WeakSignal) {}   // ANDROID (EM-05, perfusione): «---»: nessun numero, nessun allarme di limite
        else {
            NSInteger lo = [s limit:@"spo2_low"];
            NSInteger sp = s.monSpo2;                       // ANDROID (numerici realistici 22/11): il numero a schermo
            if (H(@"spo2_low", sp < lo, @"spo2")) { BOOL crit = sp < lo - 5; [(crit ? high : med) addObject:FMT(@"SpO2 < %ld", (long)lo)]; MARK(@"spo2", crit ? SLAlarmHigh : SLAlarmMedium); }
            NSInteger sh = [s limit:@"spo2_high"];          // ANDROID (IN-09): iperossia (post-ROSC), spento di serie
            if (H(@"spo2_high", sh > 0 && sp > sh, @"spo2")) { [med addObject:FMT(@"SpO2 > %ld", (long)sh)]; MARK(@"spo2", SLAlarmMedium); }
        }
        // --- Respiro: FR dalla capnografia oppure dall'impedenza toracica degli elettrodi ECG ---
        if (s.etco2Connected || s.ecgConnected) {
            NSInteger rlo = [s limit:@"rr_low"], rhi = [s limit:@"rr_high"];
            if (![s alarmOn:@"rr"]) {}
            // ANDROID (IN-08/EM-18): APNEA dopo il ritardo d'apnea (di serie 20 s senza respiri né insufflazioni)
            else if (s.respRate == 0) { if (s.apneaSeconds >= [s alarmDelay:@"apnea"]) { [high addObject:@"APNEA"]; MARK(@"rr", SLAlarmHigh); } }
            else if (H(@"rr_low", s.monRespRate >= 1 && s.monRespRate < rlo, @"rr")) { [med addObject:FMT(@"FR < %ld", (long)rlo)]; MARK(@"rr", SLAlarmMedium); }
            else if (H(@"rr_high", s.monRespRate > rhi, @"rr")) { [med addObject:FMT(@"FR > %ld", (long)rhi)]; MARK(@"rr", SLAlarmMedium); }
            if (s.etco2Connected && s.respRate > 0 && [s alarmOn:@"etco2"]) {          // EtCO2 solo con il sensore CO2
                NSInteger elo = [s limit:@"etco2_low"], ehi = [s limit:@"etco2_high"];
                if (H(@"etco2_low", s.monEtco2 < elo, @"etco2")) { [med addObject:FMT(@"EtCO2 < %ld", (long)elo)]; MARK(@"etco2", SLAlarmMedium); }
                else if (H(@"etco2_high", s.monEtco2 > ehi, @"etco2")) { [med addObject:FMT(@"EtCO2 > %ld", (long)ehi)]; MARK(@"etco2", SLAlarmMedium); }
            }
        }
        // --- Pressione: ART in continuo, NIBP all'ultima misura ---
        // ANDROID (IN-09): limiti ART e NIBP separati (di serie uguali ai «sys» di prima), PAM (spenta di serie)
        NSInteger plo = LIM(@"art_sys_low", @"sys_low"), phi = LIM(@"art_sys_high", @"sys_high");
        NSInteger nlo = LIM(@"nibp_sys_low", @"sys_low"), nhi = LIM(@"nibp_sys_high", @"sys_high");
        // ANDROID (IN-18): la linea a valle del bracciale non è smorzata ma NON PULSATILE
        if (s.artCuffOccluded) [tech addObject:@"ART NON PULSATILE: NIBP STESSO BRACCIO"];
        // IN-02: linea arteriosa che era in uso e ora è staccata (trasduttore scollegato): allarme TECNICO a bassa priorità
        else if (s.artLineOffAlarm) [tech addObject:@"ART TRASDUTTORE SCOLLEGATO"];
        // ANDROID (IN-03): azzeramento, linea da azzerare, linea occlusa
        else if (s.artConnected && s.artZeroing) [tech addObject:@"ART AZZERAMENTO IN CORSO"];
        else if (s.artConnected && s.artNeedsZero) [tech addObject:@"ART: AZZERARE"];
        else if (s.artConnected && s.artOccluded) [tech addObject:@"ART: VERIFICARE LINEA"];
        else if (s.artConnected && [s alarmOn:@"art"] && !s.artFlushing) {
            NSInteger sys = s.monArtSystolic >= 0 ? s.monArtSystolic : s.artDisplayedSystolic;   // ANDROID (numerici realistici 22/11)
            if (H(@"art_low", sys < plo, @"art")) { BOOL crit = sys < plo - 20; [(crit ? high : med) addObject:FMT(@"ART SIST < %ld", (long)plo)]; MARK(@"art", crit ? SLAlarmHigh : SLAlarmMedium); }
            else if (H(@"art_high", sys > phi, @"art")) { [med addObject:FMT(@"ART SIST > %ld", (long)phi)]; MARK(@"art", SLAlarmMedium); }
            NSInteger m = s.artDisplayedMap, mlo = [s limit:@"art_map_low"], mhi = [s limit:@"art_map_high"];
            if (H(@"art_map_low", m >= 0 && mlo > 0 && m < mlo, @"art")) { BOOL crit = m < mlo - 15; [(crit ? high : med) addObject:FMT(@"ART PAM < %ld", (long)mlo)]; MARK(@"art", crit ? SLAlarmHigh : SLAlarmMedium); }
            else if (H(@"art_map_high", m >= 0 && mhi > 0 && m > mhi, @"art")) { [med addObject:FMT(@"ART PAM > %ld", (long)mhi)]; MARK(@"art", SLAlarmMedium); }
        }
        if (s.nibpLastSystolic >= 0 && [s alarmOn:@"nibp"]) {
            if (s.nibpLastSystolic < nlo) { [med addObject:FMT(@"NIBP SIST < %ld", (long)nlo)]; MARK(@"nibp", SLAlarmMedium); }
            else if (s.nibpLastSystolic > nhi) { [med addObject:FMT(@"NIBP SIST > %ld", (long)nhi)]; MARK(@"nibp", SLAlarmMedium); }
            NSInteger m = s.meanArterialPressure, mlo = [s limit:@"nibp_map_low"], mhi = [s limit:@"nibp_map_high"];
            if (m >= 0 && mlo > 0 && m < mlo) { [med addObject:FMT(@"NIBP PAM < %ld", (long)mlo)]; MARK(@"nibp", SLAlarmMedium); }
            else if (m >= 0 && mhi > 0 && m > mhi) { [med addObject:FMT(@"NIBP PAM > %ld", (long)mhi)]; MARK(@"nibp", SLAlarmMedium); }
        }
        // ANDROID (IN-13): PVC (solo allarmi tecnici)
        if (s.cvpConnected && s.artZeroing) {}
        else if (s.cvpConnected && s.cvpNeedsZero) [tech addObject:@"PVC: AZZERARE"];
        else if (s.cvpLineOffAlarm) [tech addObject:@"PVC TRASDUTTORE SCOLLEGATO"];
        // ANDROID (IN-09): temperatura (T1 e T2), limiti spenti di serie
        NSInteger tlo = [s limit:@"temp_low"], thi = [s limit:@"temp_high"];
        if ([s alarmOn:@"temp"] && (tlo > 0 || thi > 0)) {
            NSString *labs[2] = {@"T1", @"T2"}; BOOL ons[2] = {s.tempConnected, s.temp2Connected};
            NSInteger vs[2] = {s.monTemperatureTenths, s.monTemperature2Tenths};
            for (int i = 0; i < 2; i++) {
                if (!ons[i]) continue;
                NSString *lab = labs[i]; NSInteger v = vs[i];
                if (H([lab stringByAppendingString:@"_low"], tlo > 0 && v < tlo, @"temp")) { [med addObject:FMT(@"%@ < %@", lab, SLIt1(tlo / 10.0))]; MARK(@"temp", SLAlarmMedium); }
                else if (H([lab stringByAppendingString:@"_high"], thi > 0 && v > thi, @"temp")) { [med addObject:FMT(@"%@ > %@", lab, SLIt1(thi / 10.0))]; MARK(@"temp", SLAlarmMedium); }
            }
        }
        if (s.nibpStatus == SLNibpError) {
            NSString *e = s.nibpError;
            [tech addObject:[e isEqualToString:@"cuff"] ? @"NIBP BRACCIALE NON COLLEGATO"
                          : ([e isEqualToString:@"timeout"] ? @"NIBP TEMPO DI MISURA SUPERATO"      // ANDROID (IN-18)
                          : ([e isEqualToString:@"motion"] ? @"NIBP ARTEFATTO DA MOVIMENTO" : @"NIBP NESSUN POLSO RILEVATO"))];
        }
    }
#undef FMT
    NSMutableArray *all = [NSMutableArray arrayWithArray:high];
    [all addObjectsFromArray:med]; [all addObjectsFromArray:tech];
    NSMutableDictionary *levels = [NSMutableDictionary dictionary];
    for (NSString *m in tech) levels[m] = @(SLAlarmTechnical);
    for (NSString *m in med) levels[m] = @(SLAlarmMedium);
    for (NSString *m in high) levels[m] = @(SLAlarmHigh);
    SLAlarmLevel level = high.count ? SLAlarmHigh : (med.count ? SLAlarmMedium : (tech.count ? SLAlarmTechnical : SLAlarmNone));
    return [[SLAlarmResult alloc] initWithLevel:level messages:all violated:[NSSet setWithArray:sev.allKeys] severity:sev levels:levels];
}
@end
