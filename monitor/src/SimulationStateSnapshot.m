// Portato da core-state/.../SimulationStateSnapshot.kt (cuore Android) — back-port 04/12/2026
// Parte 1 di 2: costanti, SLLayoutTiming, guasti, SLDefibInfo, SLSnapshot (la classe SimulationState è in SimulationState.m).
// SimulaFranz_Monitor — modello clinico SIMULATO (nessun dato reale).
#import "SimulationState+Private.h"
#import "SFRhythmOnset.h"
#import "SFFunzioni2211.h"
#import "SFLayoutCatalog.h"

// Ritmi supportati (valori stringa usati dall'API)
NSString *const SLRhythmSinus              = @"sinus";
NSString *const SLRhythmSinusTachycardia   = @"sinus_tachycardia";
NSString *const SLRhythmSinusBradycardia   = @"sinus_bradycardia";
NSString *const SLRhythmAtrialFibrillation = @"afib";
NSString *const SLRhythmVentricularTachy   = @"vt";                // TV senza polso
NSString *const SLRhythmVentricularTachyPulse = @"vt_pulse";       // TV con polso
NSString *const SLRhythmVentricularFib     = @"vf";
NSString *const SLRhythmAsystole           = @"asystole";
NSString *const SLRhythmPEA                = @"pea";
NSString *const SLRhythmSVT                = @"svt";               // 05/12: TPSV da rientro
NSString *const SLRhythmAtrialFlutter      = @"atrial_flutter";    // 05/12: flutter atriale tipico
NSString *const SLRhythmTorsades           = @"torsades";          // 05/12: torsione di punta (senza polso)

// Sensori collegabili al "paziente" (valori stringa usati dall'API)
NSString *const SLSensorECG   = @"ecg";
NSString *const SLSensorSpO2  = @"spo2";
NSString *const SLSensorOxi   = @"oxi";
NSString *const SLSensorNIBP  = @"nibp";
NSString *const SLSensorEtCO2 = @"etco2";
NSString *const SLSensorART   = @"art";
NSString *const SLSensorTemp  = @"temp";
NSString *const SLSensorPads  = @"pads";
NSString *const SLSensorCVP   = @"cvp";     // ANDROID (funzioni mancanti 22/11, IN-13)
NSString *const SLSensorTemp2 = @"temp2";   // ANDROID (funzioni mancanti 22/11, IN-13)

NSString *const SLTabletVolumeNotification = @"SLTabletVolumeNotification";

// ANDROID (funzioni 21/11): TEMPI DEL DAE PER LAYOUT, in un solo punto. I primi sei valgono sempre (sono i tempi di
// prima: 8 s di analisi, pronto annullato dopo 60 s, 30 s su alcuni DAE, ripetizioni dei messaggi 6/8/10 s).
// Gli ultimi tre valgono SOLO con la configurazione defib device_realism = true (comportamenti più realistici,
// RICERCA_SIMULATORI.md): alcuni dispositivi in DAE aspettano il tasto ANALIZZA («PUSH ANALYZE», ripetuto ogni 20 s) e il
// movimento ritarda l'analisi al massimo di 10 s. Per aggiungere un dispositivo basta una riga qui.
@implementation SLLayoutTiming
- (instancetype)initWithAnalysisS:(double)analysisS aedReadyTimeoutS:(double)aedReadyTimeoutS manualReadyTimeoutS:(double)manualReadyTimeoutS
                    motionRepeatS:(double)motionRepeatS padsPoorRepeatS:(double)padsPoorRepeatS cprFeedbackRepeatS:(double)cprFeedbackRepeatS
                 realAwaitAnalyze:(BOOL)realAwaitAnalyze realAnalyzeRepeatS:(double)realAnalyzeRepeatS realMotionMaxDelayS:(double)realMotionMaxDelayS {
    if ((self = [super init])) {
        _analysisS = analysisS; _aedReadyTimeoutS = aedReadyTimeoutS; _manualReadyTimeoutS = manualReadyTimeoutS;
        _motionRepeatS = motionRepeatS; _padsPoorRepeatS = padsPoorRepeatS; _cprFeedbackRepeatS = cprFeedbackRepeatS;
        _realAwaitAnalyze = realAwaitAnalyze; _realAnalyzeRepeatS = realAnalyzeRepeatS; _realMotionMaxDelayS = realMotionMaxDelayS;
    }
    return self;
}
@end

static SLLayoutTiming *SLTimingMake(double a, double b, double c, double d, double e, double f, BOOL g, double h, double i) {
    return [[SLLayoutTiming alloc] initWithAnalysisS:a aedReadyTimeoutS:b manualReadyTimeoutS:c motionRepeatS:d padsPoorRepeatS:e
                                  cprFeedbackRepeatS:f realAwaitAnalyze:g realAnalyzeRepeatS:h realMotionMaxDelayS:i];
}

SLLayoutTiming *SLLayoutTimingFor(NSString *layout) {
    // oggetti immutabili creati una volta (il DAE li chiede a ogni snapshot)
    static SLLayoutTiming *def;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        def = SLTimingMake(kAedAnalysisTime, kAedReadyTimeout, kManualReadyTimeout, 6.0, 8.0, 10.0, NO, 0.0, 0.0);
    });
    return def;
}

// ANDROID (funzioni 21/11): allarmi tecnici simulati (distrattori) e testo mostrato
NSArray<NSString *> *SLTechnicalAlarmKinds(void) {
    static NSArray *a; static dispatch_once_t once;
    dispatch_once(&once, ^{ a = @[@"ecg_leads_off", @"spo2_probe_off", @"nibp_cuff_error", @"low_battery", @"etco2_occlusion", @"nibp_timeout"]; });   // ANDROID (IN-18): + tempo di misura NIBP superato
    return a;
}
NSString *SLTechnicalAlarmText(NSString *kind) {
    static NSDictionary *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = @{ @"ecg_leads_off": @"ECG ELETTRODI SCOLLEGATI", @"spo2_probe_off": @"SpO2 SONDA SCOLLEGATA",
                                   @"nibp_cuff_error": @"NIBP ERRORE BRACCIALE", @"low_battery": @"BATTERIA SCARICA",
                                   @"etco2_occlusion": @"CO2 LINEA OCCLUSA", @"nibp_timeout": @"NIBP TEMPO DI MISURA SUPERATO" }; });
    return m[kind] ?: kind;
}

// MARK: ANDROID (guasti 22/11) — malfunzionamenti simulati del dispositivo (RICERCA_MALFUNZIONAMENTI_DAE.md, cap. 4)
// Di serie nessuno. pads_unplugged e pads_poor_contact non sono stati nuovi: sono il cavo (set_pads_cable) e il contatto
// (set_pads_contact) che esistevano già; compaiono nell'elenco device_faults per comodità del controller.
NSArray<NSString *> *SLDeviceFaultKinds(void) {
    static NSArray *a; static dispatch_once_t once;
    dispatch_once(&once, ^{ a = @[@"battery_low", @"battery_replace", @"battery_dead", @"pads_expired", @"pads_damaged",
                                  @"pads_unplugged", @"pads_poor_contact", @"maintenance", @"service_required", @"temperature",
                                  @"charge_fault", @"shock_button_stuck", @"memory_full"]; });
    return a;
}
NSArray<NSString *> *SLDeviceFaultBattery(void) {
    static NSArray *a; static dispatch_once_t once;
    dispatch_once(&once, ^{ a = @[@"battery_low", @"battery_replace", @"battery_dead"]; });
    return a;
}

/** Nome del malfunzionamento (registro della sessione e controller). */
NSString *SLDeviceFaultName(NSString *kind) {
    static NSDictionary *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = @{ @"battery_low": @"Batteria quasi scarica", @"battery_replace": @"Batteria da sostituire (critica)",
        @"battery_dead": @"Batteria esaurita o assente", @"pads_expired": @"Piastre scadute",
        @"pads_damaged": @"Piastre danneggiate / confezione aperta", @"pads_unplugged": @"Cavo delle piastre staccato dal dispositivo",
        @"pads_poor_contact": @"Contatto scarso / impedenza alta", @"maintenance": @"Autotest fallito (non critico)",
        @"service_required": @"Guasto: chiamare l'assistenza", @"temperature": @"Temperatura fuori intervallo",
        @"charge_fault": @"Errore di carica/scarica interno", @"shock_button_stuck": @"Tasto di scarica bloccato",
        @"memory_full": @"Memoria piena" }; });
    return m[kind] ?: kind;
}

/** Azione reale che risolve il malfunzionamento (pulsante del controller, registro). */
NSString *SLDeviceFaultFix(NSString *kind) {
    if ([kind isEqualToString:@"battery_low"] || [kind isEqualToString:@"battery_replace"] || [kind isEqualToString:@"battery_dead"]) return @"batteria sostituita";
    if ([kind isEqualToString:@"pads_expired"] || [kind isEqualToString:@"pads_damaged"]) return @"piastre sostituite";
    if ([kind isEqualToString:@"pads_unplugged"]) return @"cavo ricollegato";
    if ([kind isEqualToString:@"pads_poor_contact"]) return @"piastre riapplicate";
    if ([kind isEqualToString:@"temperature"]) return @"spostato in ambiente idoneo";
    if ([kind isEqualToString:@"memory_full"]) return @"dati scaricati";
    return @"sostituito / assistenza eseguita";
}

/** Il malfunzionamento ha senso nel layout? ICU = monitor da letto sempre in rete: solo batteria (come allarme), guasto e
 *  errore di carica del cassetto defibrillatore, oltre a cavo e contatto delle piastre. */
BOOL SLDeviceFaultApplies(NSString *layout, NSString *kind) {
    if ([layout isEqualToString:@"generic_icu"])
        return [@[@"battery_low", @"battery_replace", @"service_required", @"charge_fault", @"pads_unplugged", @"pads_poor_contact"] containsObject:kind];
    return !SFLayoutIsBedsideNoDefib(layout) && [SLDeviceFaultKinds() containsObject:kind];
}

/** Frasi dei malfunzionamenti nello stile del layout: voce (testo pronunciato dal DAE) e scritta a schermo.
 *  key: svc, battery_low, battery_replace, battery_replaced, no_shock_battery, no_shock_internal, pads_expired,
 *  pads_damaged, maintenance, shock_stuck, memory, unit_ok. */
NSString *SLDeviceFaultVoice(NSString *layout, NSString *key) {
    static NSDictionary *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = @{ @"svc": @"Unità guasta. Richiedere assistenza. Continuare la RCP.",
        @"battery_low": @"Batteria scarica.", @"battery_replace": @"Sostituire la batteria.", @"battery_replaced": @"Batteria sostituita.",
        @"no_shock_battery": @"Scarica non erogata. Sostituire la batteria. Continuare la RCP.",
        @"no_shock_internal": @"Scarica non erogata. Continuare la RCP.",
        @"pads_expired": @"Piastre scadute. Sostituire le piastre.", @"pads_damaged": @"Sostituire le piastre.",
        @"maintenance": @"Manutenzione necessaria. Continuare il soccorso.", @"shock_stuck": @"Rilasciare il pulsante di scarica." }; });
    return m[key] ?: @"";
}

NSString *SLDeviceFaultScreen(NSString *layout, NSString *key) {
    BOOL extrah = [layout isEqualToString:@"extrah"];
    if ([key isEqualToString:@"svc"]) {
        if (extrah) return @"GUASTO TERAPIA — ASSISTENZA";
        if ([layout isEqualToString:@"generic_icu"]) return @"DEFIBRILLATORE NON DISPONIBILE";
        return @"UNITÀ GUASTA — RICHIEDERE ASSISTENZA";
    }
    if ([key isEqualToString:@"battery_low"]) {
        return extrah ? @"BATTERIA BASSA" : @"BATTERIA SCARICA";
    }
    if ([key isEqualToString:@"battery_replace"]) {
        return extrah ? @"SOSTITUIRE BATTERIA" : @"SOSTITUIRE LA BATTERIA";
    }
    if ([key isEqualToString:@"battery_replaced"]) return @"BATTERIA SOSTITUITA";
    if ([key isEqualToString:@"no_shock_battery"]) {
        return @"SCARICA NON EROGATA — BATTERIA";
    }
    if ([key isEqualToString:@"no_shock_internal"]) {
        return @"SCARICA NON EROGATA";
    }
    if ([key isEqualToString:@"pads_expired"]) {
        return @"PIASTRE SCADUTE";
    }
    if ([key isEqualToString:@"pads_damaged"]) return @"SOSTITUIRE LE PIASTRE";
    if ([key isEqualToString:@"maintenance"]) return @"MANUTENZIONE NECESSARIA";
    if ([key isEqualToString:@"shock_stuck"]) return @"RILASCIARE IL PULSANTE DI SCARICA";
    if ([key isEqualToString:@"memory"]) return @"MEMORIA PIENA";
    if ([key isEqualToString:@"temperature"]) return @"TEMPERATURA FUORI INTERVALLO";
    return @"";
}

// lato del corpo di una posizione: "upper_arm_r" / "finger_r3" / "radial_l" -> "r" / "l"; nil se centrale
NSString *SLSiteSide(id site) {
    if (![site isKindOfClass:[NSString class]]) return nil;
    for (NSString *tok in [(NSString *)site componentsSeparatedByString:@"_"]) {
        if (tok.length >= 1 && ([tok hasPrefix:@"r"] || [tok hasPrefix:@"l"]) &&
            (tok.length == 1 || [[tok substringFromIndex:1] rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location == NSNotFound))
            return [tok substringToIndex:1];
    }
    return nil;
}

// posizione di serie quando una regia collega il sensore senza dire dove (uguale in tutte le regie)
NSString *SLDefaultSite(NSString *sensor) {
    return @{ @"spo2": @"finger_l2", @"nibp": @"upper_arm_r", @"art": @"radial_l", @"oxi": @"finger_r2" }[sensor];
}

// la linea arteriosa è a valle di un bracciale sul braccio dello stesso lato (radiale, ulnare, brachiale)
BOOL SLArmArterySite(id site) {
    return [site isKindOfClass:[NSString class]] && ([site hasPrefix:@"radial"] || [site hasPrefix:@"ulnar"] || [site hasPrefix:@"brachial"]);
}

#pragma mark - SLDefibInfo

@implementation SLDefibInfo
- (instancetype)init {
    if ((self = [super init])) { _message = @""; _padsCable = YES; _events = @[]; }
    return self;
}
@end

#pragma mark - SLSnapshot

@implementation SLSnapshot

- (instancetype)init {
    if ((self = [super init])) {
        _rhythm = @""; _layout = @"generic_icu"; _defib = [SLDefibInfo new];
        _perfusionFraction = 1.0; _perfusionIndex = 4.0; _cprRateQuality = @"ok"; _cprDepthQuality = @"ok";
        _cprCompressionRate = 110.0; _cprRecoilQuality = @"ok"; _cprHandsQuality = @"ok"; _artCprBaseTau = 1.0;
        _vfAmplitudeMv = 1.0; _vfFrequencyScale = 1.0; _vfAmplitudeMode = @"auto";
        _monArtSystolic = -1; _monArtDiastolic = -1; _deviceReadiness = @"ready"; _deviceFaultBeep = YES; _batteryShocksLeft = -1;
        _cvp = 6; _cvpWave = @"normal"; _temperature2Tenths = 372; _monCvp = -1;
        _ventMode = @"spontaneous"; _ventRate = 12; _ventTidal = 450; _ppvAuto = YES; _tabletVolume = -1;
    }
    return self;
}

- (NSInteger)limit:(NSString *)key { return [self.alarmLimits[key] integerValue]; }
- (NSInteger)alarmDelay:(NSString *)k { return [self.alarmDelays[k] integerValue]; }
/** il malfunzionamento è attivo e ha senso nel layout attivo */
- (BOOL)fault:(NSString *)kind { return [self.deviceFaults containsObject:kind] && SLDeviceFaultApplies(self.layout, kind); }

- (BOOL)artFlushing { return _artFlushAt > 0 && _clockNow - _artFlushAt < 3.0; }

// PR periferica (FA rapida: deficit di polso)
- (NSInteger)pulseRate {
    if (_defib.paceMechanical) return _defib.paceRate;   // pacing con cattura meccanica
    // FA rapida: alcuni battiti non generano un polso periferico valido (deficit di polso)
    if ([_rhythm isEqualToString:SLRhythmAtrialFibrillation] && _heartRate > 100)
        return SLLround(_heartRate * (1.0 - MIN(0.25, (_heartRate - 100) / 400.0)));
    if (_qrsRateOverride > 0) return _qrsRateOverride;   // 05/12: effetto dell'adenosina (pause senza QRS)
    return _heartRate;
}

- (BOOL)alarmOn:(NSString *)param { NSNumber *n = self.alarmEnabled[param]; return n ? n.boolValue : YES; }

// derivati
// Polso: dal ritmo; durante il pacing con cattura decide la cattura meccanica (QRS stimolati che generano pressione o no)
- (BOOL)pulsePresent { return _defib.paceCapture ? _defib.paceMechanical : [SimulationState rhythmHasPulse:_rhythm]; }
// ritmo con complessi QRS
- (BOOL)ecgOrganized { return !([_rhythm isEqualToString:SLRhythmVentricularFib] || [_rhythm isEqualToString:SLRhythmAsystole]); }
// sonda + segnale + polso
- (BOOL)spo2Displayable { return _spo2Connected && _spo2SignalValid && self.pulsePresent && !_spo2Acquiring && !_spo2WeakSignal; }
// ANDROID (perfusione 22/11): PAM < ~55
- (BOOL)lowPerfusion { return self.spo2Displayable && (_perfusionFraction < 0.36 || _spo2LowPerfusionFlag || _patientMotion == 2); }
// FC da ECG, -1 = "---"
- (NSInteger)displayedHeartRate {
    if (!_ecgConnected) return -1;                       // elettrodi staccati
    if (_defib.paceCapture) return _defib.paceRate;      // il monitor conta i battiti stimolati
    if ([_rhythm isEqualToString:SLRhythmVentricularFib]) return -1;
    if ([_rhythm isEqualToString:SLRhythmAsystole]) return 0;
    return _heartRate;
}
// ANDROID (numerici realistici 22/11): FC A SCHERMO (stesse regole di displayedHeartRate, numero misurato dagli R-R)
- (NSInteger)monDisplayedHeartRate {
    NSInteger d = self.displayedHeartRate;
    return (d <= 0 || _defib.paceCapture) ? d : (_monHeartRate > 0 ? _monHeartRate : -1);   // -1: «---» finché non conta i battiti
}
// ANDROID (ampiezza FV 22/11): classe dell'ampiezza della FV (nil se il ritmo non è FV)
- (NSString *)vfAmplitudeClass {
    return [_rhythm isEqualToString:SLRhythmVentricularFib] ? SLVfAmplitudeClass(_vfAmplitudeMv) : nil;
}
// ultima NIBP, -1 se assente
- (NSInteger)meanArterialPressure {
    if (_nibpLastSystolic < 0 || _nibpLastDiastolic < 0) return -1;
    return (_nibpLastSystolic + 2 * _nibpLastDiastolic) / 3;
}
// ANDROID (funzioni mancanti 22/11, IN-03): numeri ART senza gli effetti della linea (cuore, regia)
- (NSInteger)artRawSystolic {
    if (!_artConnected) return -1;
    if (_artCuffOccluded) return 26;                     // bracciale chiuso a monte: curva piatta, nessuna pulsatilità
    // ANDROID (ART RCP 22/11): in arresto i numeri seguono la curva
    if (self.pulsePresent) return _systolic;
    return _artCprAmp > 0 ? SLLround(_artCprBase + _artCprAmp) : SLLround(_artCprBase) + 1;
}
- (NSInteger)artRawDiastolic {
    if (!_artConnected) return -1;
    if (_artCuffOccluded) return 24;
    if (self.pulsePresent) return _diastolic;
    return MAX(0, _artCprAmp > 0 ? SLLround(_artCprBase) : SLLround(_artCprBase) - 1);
}
/** ANDROID (IN-03): niente numeri ART (azzeramento in corso o linea da azzerare) */
- (BOOL)artNoNumbers { return _artConnected && (_artZeroing || _artNeedsZero); }
// ANDROID (funzioni mancanti 22/11, IN-03/OP-04): i numeri come li misura il trasduttore (smorzamento, livello, occlusione)
- (NSInteger)artDisplayedSystolic {
    if (!_artConnected) return -1;
    if (self.artNoNumbers) return -1;
    if (_artCuffOccluded || (_artDamping == 0 && !_artOccluded && _artOffset == 0.0)) return self.artRawSystolic;
    NSInteger s = 0, d = 0;
    SLArtLineMathApplyC(self.artRawSystolic, self.artRawDiastolic, _artDamping, _artOccluded, _artOffset, &s, &d);
    return s;
}
- (NSInteger)artDisplayedDiastolic {
    if (!_artConnected) return -1;
    if (self.artNoNumbers) return -1;
    if (_artCuffOccluded || (_artDamping == 0 && !_artOccluded && _artOffset == 0.0)) return self.artRawDiastolic;
    NSInteger s = 0, d = 0;
    SLArtLineMathApplyC(self.artRawSystolic, self.artRawDiastolic, _artDamping, _artOccluded, _artOffset, &s, &d);
    return d;
}
/** ANDROID (IN-09): PAM a schermo della linea arteriosa (-1 = «---») */
- (NSInteger)artDisplayedMap {
    NSInteger s = _monArtSystolic >= 0 ? _monArtSystolic : self.artDisplayedSystolic;
    NSInteger d = _monArtDiastolic >= 0 ? _monArtDiastolic : self.artDisplayedDiastolic;
    return (s < 0 || d < 0 || self.artNoNumbers) ? -1 : SLLround((s + 2.0 * d) / 3.0);
}
/** ANDROID (OP-05): PPV a schermo (%), solo col ventilatore e la linea arteriosa (-1 = non mostrata) */
- (NSInteger)ppvShown {
    return ([_ventMode isEqualToString:@"ventilator"] && !_ventDisconnected && _artConnected && self.pulsePresent && !self.artNoNumbers && !_artOccluded)
        ? SLLround(_ppv * 100) : -1;
}

// Profilo del bracciale al tempo t: fase, pressione (mmHg), indice del gradino di sgonfiaggio.
- (SLNibpPhase)nibpPhaseAt:(NSTimeInterval)t pressure:(double *)pressure step:(NSInteger *)step {
    double p = 0; NSInteger k = -1;
    SLNibpPhase ph = [self nibpPhaseAt:t p:&p k:&k];
    if (pressure) *pressure = p;
    if (step) *step = k;
    return ph;
}
- (SLNibpPhase)nibpPhaseAt:(NSTimeInterval)t p:(double *)pressure k:(NSInteger *)step {
    *pressure = 0; *step = -1;
    if (_nibpStatus != SLNibpMeasuring) return SLNibpPhaseNone;
    double el = t - _nibpStartedAt;
    if (el < 0) el = 0;
    if (!_nibpCuffOK) {                                     // bracciale staccato: la pompa gira a vuoto
        *pressure = MIN(4.0, el * 2.0);
        return el < kNibpLeakTime ? SLNibpPhaseInflating : SLNibpPhaseDone;
    }
    double inflate = 2.0 + _nibpTarget / 40.0;
    if (el < inflate) {
        *pressure = _nibpTarget * pow(el / inflate, 0.85);
        return SLNibpPhaseInflating;
    }
    el -= inflate;
    NSInteger steps = (NSInteger)ceil((_nibpTarget - _nibpEnd) / kNibpStep);
    if (el < steps * kNibpStepTime) {
        NSInteger k = (NSInteger)floor(el / kNibpStepTime);
        double within = el - k * kNibpStepTime;
        double hi = _nibpTarget - k * kNibpStep;
        double lo = MAX(_nibpEnd, hi - kNibpStep);
        *pressure = within < 0.18 ? hi - (hi - lo) * (within / 0.18) : lo;   // la valvola scarica in ~180 ms
        *step = k;
        return SLNibpPhaseDeflating;
    }
    el -= steps * kNibpStepTime;
    if (el < kNibpDumpTime) {
        *pressure = _nibpEnd * exp(-el * 3.0);
        return SLNibpPhaseDumping;
    }
    return SLNibpPhaseDone;
}
@end

double SLNibpTotalDuration(SLSnapshot *s) {
    if (!s.nibpCuffOK) return kNibpLeakTime;
    double inflate = 2.0 + s.nibpTarget / 40.0;
    double steps = ceil((s.nibpTarget - s.nibpEnd) / kNibpStep);
    return inflate + steps * kNibpStepTime + kNibpDumpTime;
}
