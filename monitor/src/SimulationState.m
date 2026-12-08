// Portato da core-state/.../SimulationState.kt (cuore Android) — back-port 04/12/2026
// Parte 2 di 2: la classe SimulationState (costanti, SLDefibInfo e SLSnapshot sono in SimulationStateSnapshot.m).
// Il Kotlin è un file solo; qui è diviso per dimensione (stesso ordine delle righe):
//   SimulationState.m           righe    1–1360  costanti, init, reset, tempo clinico, rampe, ritmo, EtCO2/ART in RCP,
//                                                 ventilazione, preludio, FV, morfologia, transizioni, catene
//   SimulationState+Defib.m     righe 1362–2627  defibrillatore, DAE, pacing, guasti, RCP, metriche
//   SimulationState+State.m     righe 2628–3087 + 3728–3989  export/restore, snapshot, tick, NIBP, stateDictionary
//   SimulationState+Commands.m  righe 3088–3727  applyCommand
// Le ivar condivise stanno in SimulationState+Private.h (nomi = campi Kotlin).
// SimulaFranz_Monitor — modello clinico SIMULATO (nessun dato reale).
// Thread-safe: tutti gli accessi sono serializzati con @synchronized(self).
#import "SimulationState+Private.h"
#import "SimulationState+Drugs.h"   // 05/12 farmaci
#import "SFRhythmOnset.h"
#import "SFEcgMorphology.h"
#import "SFFunzioni2211.h"
#import "SFMonitorNumerics.h"
#import "SFWallClock.h"
#import "SFLayoutCatalog.h"

NSString *const kSLCmdErrorName = @"SLCmdError";

void SLFail(NSString *msg) { @throw [NSException exceptionWithName:kSLCmdErrorName reason:msg userInfo:nil]; }

BOOL SLIsBool(id v) { return [v isKindOfClass:[NSNumber class]] && CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID(); }
BOOL SLIsTrue(id v) { return SLIsBool(v) && [v boolValue]; }
NSNumber *SLNum(id v) { return ([v isKindOfClass:[NSNumber class]] && !SLIsBool(v)) ? v : nil; }
BOOL SLEq(id v, NSString *s) { return [v isKindOfClass:[NSString class]] && [v isEqualToString:s]; }

NSDictionary *SLDefibDefaultConfig(void) {
    return @{ @"shocks_to_convert": @1, @"min_energy_j": @120, @"post_shock_rhythm": @"sinus",
              @"cv_shocks_to_convert": @1, @"cv_min_energy_j": @100, @"cv_post_rhythm": @"sinus",
              @"unsync_shock_vf": @YES, @"sync_stays_on": @NO,
              @"capture_threshold_ma": @70, @"capture_possible": @YES, @"mechanical_capture": @YES,
              @"aed_energy_j": @150, @"aed_cpr_s": @120, @"voice_prompts": @YES,
              @"outcome_mode": @"instructor",   // instructor (di serie) = dopo ogni shock decide l'istruttore; auto = regole qui sopra
              // ANDROID (funzioni 21/11): tutte facoltative, i valori di serie lasciano il comportamento di prima.
              @"aed_ped_energy_j": @50,         // energia del DAE con placche pediatriche o in modalità bambino
              @"device_realism": @NO,           // comportamenti fedeli dei dispositivi (SLLayoutTimingFor)
              @"auto_advance": @NO,             // avanzamenti automatici annullabili
              @"false_capture": @NO };          // pacing: spike visibili ma nessuna cattura anche sopra soglia
}

// ANDROID (analisi 21/11, 1.7): energia di serie della PRIMA scarica del DAE per layout (adulto).
NSInteger SLAedDefaultEnergy(NSString *layout) {
    return 150;
}
// ANDROID (difetti clinici 22/11, AE-06/AE-07): energia manuale di serie e limiti del dispositivo per layout
NSInteger SLManualDefaultEnergyFor(NSString *layout) {
    return SLManualDefaultEnergy;
}
NSInteger SLMaxEnergy(NSString *layout) {
    return 360;
}
void SLPacerRateRange(NSString *layout, NSInteger *lo, NSInteger *hi) {
    *lo = 30; *hi = 210;
}
NSInteger SLPacerMaxMa(NSString *layout) {
    return 200;
}

// Parametri modificabili con transizioni temporizzate e relativi range
NSDictionary<NSString *, NSArray<NSNumber *> *> *SLParamRanges(void) {
    static NSDictionary *d; static dispatch_once_t once;
    dispatch_once(&once, ^{ d = @{ @"heart_rate_bpm": @[@0, @300], @"spo2_percent": @[@0, @100], @"respiratory_rate_rpm": @[@0, @60],
                                   @"etco2_mmhg": @[@0, @150], @"systolic_mmhg": @[@0, @300], @"diastolic_mmhg": @[@0, @200],
                                   @"cvp_mmhg": @[@0, @40] }; });   // ANDROID (IN-13): PVC in rampa come gli altri parametri
    return d;
}
NSDictionary<NSString *, NSArray<NSNumber *> *> *SLOxiLimitRanges(void) {
    return @{ @"spo2_low": @[@20, @99], @"spo2_high": @[@21, @100], @"pr_low": @[@20, @240], @"pr_high": @[@25, @250] };
}
NSDictionary<NSString *, NSArray<NSNumber *> *> *SLLimitRanges(void) {
    return @{ @"hr_low": @[@15, @250], @"hr_high": @[@20, @300], @"spo2_low": @[@50, @99],
              @"rr_low": @[@1, @50], @"rr_high": @[@5, @60], @"etco2_low": @[@1, @90], @"etco2_high": @[@10, @150],
              @"sys_low": @[@30, @250], @"sys_high": @[@50, @300] };
}

NSString *SLRhythmName(NSString *r) {
    NSDictionary *n = @{ SLRhythmSinus: @"sinusale", SLRhythmSinusTachycardia: @"tachicardia sinusale",
                         SLRhythmSinusBradycardia: @"bradicardia sinusale", SLRhythmAtrialFibrillation: @"FA",
                         SLRhythmVentricularTachyPulse: @"TV con polso", SLRhythmVentricularTachy: @"TV senza polso",
                         SLRhythmVentricularFib: @"FV", SLRhythmAsystole: @"asistolia", SLRhythmPEA: @"PEA",
                         SLRhythmSVT: @"TPSV", SLRhythmAtrialFlutter: @"flutter atriale", SLRhythmTorsades: @"torsione di punta" };
    return r ? (n[r] ?: r) : @"";
}

// Validatori. Un booleano non è un numero (come in Kotlin).
NSInteger SLIntValue(id v, NSInteger min, NSInteger max, NSString *name) {
    if (![v isKindOfClass:[NSNumber class]] || SLIsBool(v)) SLFail([NSString stringWithFormat:@"%@: numeric value required", name]);
    double d = [v doubleValue];
    if (d != d || d < min || d > max)   // d != d -> NaN
        SLFail([NSString stringWithFormat:@"%@: value out of range [%ld..%ld]", name, (long)min, (long)max]);
    return SLLround(d);
}
BOOL SLBoolValue(id v, NSString *name) {
    if (!SLIsBool(v)) SLFail([NSString stringWithFormat:@"%@: boolean value required", name]);
    return [v boolValue];
}

NSString *SLNibpStatusName(SLNibpStatus s) {
    switch (s) {
        case SLNibpMeasuring: return @"measuring";
        case SLNibpComplete: return @"complete";
        case SLNibpError: return @"error";
        default: return @"idle";
    }
}

NSString *SLFormatHMS(int64_t ms) {
    static NSDateFormatter *f; static dispatch_once_t once;
    dispatch_once(&once, ^{ f = [NSDateFormatter new]; f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; f.dateFormat = @"HH:mm:ss"; });
    return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:ms / 1000.0]];
}

@implementation SLRamp
+ (instancetype)from:(NSInteger)from to:(NSInteger)to start:(double)start dur:(double)dur {
    SLRamp *r = [SLRamp new]; r->_from = from; r->_to = to; r->_start = start; r->_dur = dur; return r;
}
@end
@implementation SLScheduled
+ (instancetype)at:(double)at key:(NSString *)key to:(NSInteger)to dur:(double)dur {
    SLScheduled *s = [SLScheduled new]; s->_at = at; s->_key = [key copy]; s->_to = to; s->_dur = dur; return s;
}
@end

static NSString *sAppVersion = @"?";

@implementation SimulationState {
    BOOL _devicePoweredV;
    NSString *_powerByV;
    double _muteDurationV;
}
@synthesize clock = _clock;

+ (NSString *)appVersion { @synchronized([SimulationState class]) { return sAppVersion; } }
+ (void)setAppVersion:(NSString *)v { @synchronized([SimulationState class]) { sAppVersion = [v copy] ?: @"?"; } }

- (instancetype)init { return [self initWithDeviceId:nil]; }

- (instancetype)initWithDeviceId:(NSString *)deviceId {
    if (!(self = [super init])) return nil;
    _deviceId = [deviceId copy] ?: @"monitor-01";
    _powerByV = @"partecipanti";
    _muteDurationV = 20.0;
    _clock = ^NSTimeInterval { return [[NSProcessInfo processInfo] systemUptime]; };
    // valori iniziali dei campi (inizializzatori Kotlin), prima di resetValues
    rhythm = SLRhythmSinus; layout = @"generic_icu";
    sites = [NSMutableDictionary new]; limits = [NSMutableDictionary new]; ramps = [NSMutableDictionary new];
    breaths = [NSMutableArray new]; scheduled = [NSMutableArray new]; breathVals = [NSMutableArray new];
    oxiVolume = 70; oxiLimits = [[SimulationState defaultOximeterLimits] mutableCopy];
    vfAmp = SLVfCoarseMv; vfFreq = 1.15; vfManual = -1.0; vfShownAmp = SLVfCoarseMv; vfShownFreq = 1.15;
    ecgMorph = [SLEcgMorph NORMAL]; atrialHr = 80;
    mon = [SFMonitorNumerics new];
    alarmOn = [NSMutableDictionary new];
    co2Display = @"auto"; cprRateCpm = 110; tabletVolume = -1;
    dEvents = [NSMutableArray new]; dCfg = [NSMutableDictionary new];
    padsCable = YES;
    techAlarms = [NSMutableOrderedSet new]; everOn = [NSMutableOrderedSet new];
    artZeroed = YES; cvpZeroed = YES;
    cvpV = 6; cvpWaveK = @"normal"; temp2T = 372;
    ventModeK = @"spontaneous"; ventRateV = 12; ventTidalV = 450; ventArrestRate = 10; ppvSet = -1.0;
    alarmDelays = [SLDefaultAlarmDelays() mutableCopy];
    alarmGate = [SLAlarmGate new]; trend = [SFTrendStore new];
    techSince = [NSMutableDictionary new]; labs = [NSMutableDictionary new];
    stEvents = [NSMutableArray new];
    apCo2 = -1.0; mapS = -1.0; perfStep = -1;
    faults = [NSMutableOrderedSet new]; faultBeepOn = YES; battShocks = -1;
    cmShocks = [NSMutableArray new];
    trendNibpAt = -1;
    SFRandomSeedAuto(&random);

    [self resetValues];
    limits = [[SimulationState defaultAlarmLimits] mutableCopy];       // configurazione del monitor:
    autoPhysio = YES;
    alarmOn = [@{ @"hr": @YES, @"spo2": @YES, @"art": @YES, @"nibp": @YES, @"rr": @YES, @"etco2": @YES, @"temp": @YES } mutableCopy];
    dCfg = [SLDefibDefaultConfig() mutableCopy];
    spo2Delay = 0; crtOn = YES; layout = @"generic_icu";
    revision = 1;                                                      // NON si azzera con reset_scenario
    return self;
}

#pragma mark - Proprietà pubbliche

// Accensione: ANDROID (guasti 22/11): con la batteria simulata esaurita (battery_dead) il dispositivo non si accende
- (BOOL)devicePowered { @synchronized(self) { return _devicePoweredV; } }
- (void)setDevicePowered:(BOOL)v {
    @synchronized(self) {
        if (v && powerBlocked) return;
        if (!v) _powerByV = @"partecipanti";
        _devicePoweredV = v;
    }
}
- (NSString *)powerBy { @synchronized(self) { return _powerByV; } }
- (void)setPowerBy:(NSString *)powerBy { @synchronized(self) { _powerByV = [powerBy copy] ?: @"partecipanti"; } }
- (NSTimeInterval)muteDuration { @synchronized(self) { return _muteDurationV; } }
// ANDROID (21/11): mai 0 o NaN
- (void)setMuteDuration:(NSTimeInterval)v { @synchronized(self) { _muteDurationV = (isfinite(v) && v > 0) ? v : 20.0; } }

/** ANDROID (avvio scenario 22/11): lo scenario è stato avviato (NO = PRONTO) */
- (BOOL)isScenarioStarted { @synchronized(self) { return scenStarted; } }
- (NSInteger)scenarioStartSeq { @synchronized(self) { return scenStartSeq; } }
- (void)bumpScenarioStartSeq { scenStartSeq++; }
- (NSInteger)tabletVolumePercent { @synchronized(self) { return tabletVolume; } }

/** ANDROID (ora 22/11): ora sincronizzata (ms epoch) per tutti gli orari scritti: registro, eventi, NIBP, fine scenario */
- (int64_t)wallNowMs { return [SFWallClock systemMs] + (wallSynced ? wallOffsetMs : 0); }

#pragma mark - Companion (metodi di classe)

+ (NSArray<NSNumber *> *)nibpIntervals { return @[@0, @1, @2, @3, @5, @10, @15, @30, @60]; }   // minuti

// Layout con il nome mostrato nei menu (monitor e controller): i controller leggono questo elenco dallo stato.
// ANDROID (categorie dei layout 22/11): il catalogo (con categoria «Default» / «Personalizzati» e tipo) sta in
// SFLayoutCatalog; i layout personalizzati sono vuoti nella build pubblica (SF_PUBLIC).
+ (NSArray<NSDictionary<NSString *, NSString *> *> *)layoutCatalog { return SFLayoutCatalogAll(); }
+ (NSArray<NSString *> *)supportedLayouts {
    static NSArray *ids; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *a = [NSMutableArray new];
        for (NSDictionary *e in [SimulationState layoutCatalog]) [a addObject:e[@"id"]];
        ids = [a copy];
    });
    return ids;
}

// Energie selezionabili (bifasico; 300/360 J come i defibrillatori da emergenza)
+ (NSArray<NSNumber *> *)defibEnergies {
    // unione delle energie dei layout + scale di alcuni dispositivi (125, 175, 225, 250, 275, 325, 75)
    return @[@1, @2, @3, @4, @5, @6, @7, @8, @9, @10, @15, @20, @30, @50, @70, @75, @85, @100, @120, @125, @150, @170, @175,
             @200, @225, @250, @275, @300, @325, @360];
}

// Limiti predefiniti (adulto) + ANDROID (IN-09) limiti nuovi
+ (NSDictionary<NSString *, NSNumber *> *)defaultAlarmLimits {
    NSMutableDictionary *d = [@{ @"hr_low": @50, @"hr_high": @120, @"spo2_low": @90, @"rr_low": @8, @"rr_high": @30,
                                 @"etco2_low": @25, @"etco2_high": @50, @"sys_low": @90, @"sys_high": @180 } mutableCopy];
    [d addEntriesFromDictionary:SLExtraLimitDefaults()];
    return d;
}

+ (NSDictionary<NSString *, NSNumber *> *)defaultOximeterLimits {
    return @{ @"spo2_low": @85, @"spo2_high": @100, @"pr_low": @30, @"pr_high": @170 };   // limiti di serie tipici di un saturimetro palmare
}

+ (NSArray<NSString *> *)supportedRhythms {
    return @[SLRhythmSinus, SLRhythmSinusTachycardia, SLRhythmSinusBradycardia,
             SLRhythmAtrialFibrillation, SLRhythmVentricularTachyPulse, SLRhythmVentricularTachy, SLRhythmVentricularFib,
             SLRhythmAsystole, SLRhythmPEA,
             SLRhythmSVT, SLRhythmAtrialFlutter, SLRhythmTorsades];          // 05/12: in fondo (l'ordine di prima non cambia)
}

+ (NSArray<NSString *> *)supportedSensors {
    return @[SLSensorECG, SLSensorSpO2, SLSensorNIBP, SLSensorEtCO2, SLSensorART, SLSensorTemp, SLSensorPads, SLSensorOxi,
             SLSensorCVP, SLSensorTemp2];                                  // ANDROID (IN-13)
}

+ (BOOL)rhythmHasPulse:(NSString *)r {
    // VT trattata come senza polso (scenario ACLS); PEA = attività elettrica senza polso.
    return !([r isEqualToString:SLRhythmVentricularFib] || [r isEqualToString:SLRhythmVentricularTachy] ||
             [r isEqualToString:SLRhythmAsystole] || [r isEqualToString:SLRhythmPEA] ||
             [r isEqualToString:SLRhythmTorsades]);   // 05/12: torsione sostenuta = nessun polso valido
}
static inline BOOL rhythmHasPulse(NSString *r) { return [SimulationState rhythmHasPulse:r]; }

#pragma mark - Reset

- (void)resetValues {
    rhythm = SLRhythmSinus;
    hr = 82; spo2 = 98; rr = 16; etco2 = 35; sys = 120; dia = 80;
    spo2Valid = YES; muted = NO; running = YES; qrsBeep = YES; volume = 70;
    pausedAt = 0.0;                          // ANDROID (analisi 21/11, 1.1): il reset riparte sempre in corsa
    scenEnded = NO;                          // ANDROID (fine scenario 22/11)
    // ANDROID (avvio scenario 22/11): il reset riporta a PRONTO: timer a 00:00 e FERMO finché non arriva start_scenario
    scenStarted = NO;
    scenAccum = 0.0; scenSince = 0.0;        // il timer di scenario riparte da zero
    // Avvio (e reset): paziente appena arrivato, NESSUN sensore collegato; si collegano uno alla volta
    ecgOn = NO; spo2On = NO; nibpOn = NO; etco2On = NO; artOn = NO;
    sites = [NSMutableDictionary new];
    mutedUntil = 0.0;
    nibpStatus = SLNibpIdle; nibpError = nil; nibpStartedAt = 0.0;
    nibpLastSys = -1; nibpLastDia = -1; nibpMeasuredAt = nil;
    ramps = [NSMutableDictionary new];
    scheduled = [NSMutableArray new];
    baseline = nil; cpr = NO; apneaSince = 0.0; breaths = [NSMutableArray new]; breathVals = [NSMutableArray new];
    co2Flow = 0.0; co2Auto = 0.0; co2Manual = NO; co2LastAt = 0.0; cprWork = 0.0; epiAt = 0.0;   // ANDROID (EtCO2 RCP 22/11)
    [self drugsReset];   // 05/12 farmaci
    co2CprSeen = NO; co2AutoNext = 0.0; co2AutoSecond = NO; co2RunSince = 0.0;              // ANDROID (EtCO2 visibile 24/11)
    artBase = 0.0; cprRecoilQ = 0; cprHandsQ = 0; cprRateCpm = 110; cprRateShow = NO;                          // ANDROID (RCP dettagliata 22/11)
    chainActive = NO; chainSteps = nil; chainName = nil; chainIndex = 0;
    // ANDROID (transizioni ritmo 22/11) e (ampiezza FV 22/11)
    onset = nil; onsetDeferred = nil; onsetPre = nil; onsetBaselineSet = NO; onsetSeq = 0; onsetLast = nil; pendingVfAmp = nil;
    flutterCond = @"2:1"; [self adenosineReset];                                            // 05/12 aritmie nuove
    vfAmp = SLVfCoarseMv; vfFreq = 1.15; vfManual = -1.0; vfLastAt = 0.0; vfShownAmp = vfAmp; vfShownFreq = vfFreq;
    ecgMorph = [[SLEcgMorph alloc] initWithInterpretation:ecgMorph.interpretation]; atrialHr = 80; ecg12Last = nil; ecg12Count = 0;   // ANDROID (12 derivazioni 22/11)
    oxiOn = NO; oxiPower = NO; oxiConnAt = 0.0; oxiMutedUntil = 0.0;
    // oxiLimits e oxiVolume (70): impostati una sola volta alla creazione, non si azzerano con il reset
    tempOn = NO; padsOn = NO; spo2LowPerf = NO; motion = 0; motionUntil = 0.0; touchUntil = 0.0; nibpMotionHit = NO; spo2Stage = 3; spo2ConnAt = 0.0;
    tempT = 368; crtT = 20;
    dMode = SLDefibOff; dEnergy = SLManualDefaultEnergyFor(layout); dChargedEnergy = 0; dCharge = SLChargeNone;   // ANDROID (AE-07)
    // ANDROID (analisi 21/11, 1.7): il reset riporta l'energia del DAE al valore di serie del layout attivo
    // (dCfg è vuota solo durante la costruzione, quando vale già la configurazione di serie)
    if (dCfg.count > 0) { NSMutableDictionary *c = [dCfg mutableCopy]; c[@"aed_energy_j"] = @(SLAedDefaultEnergy(layout)); dCfg = c; }
    dSync = NO; dSyncPending = NO; aedPhase = SLAedPads; aedAdvised = NO; aedMotion = NO; padsPoor = NO; cprRateQ = 0; cprDepthQ = 0; cprFbAt = 0.0; cprFbBad = NO;
    dNote = nil; dVoice = nil; dPromptSeq = 0;
    dShocks = 0; dLastEnergy = 0; dLastShock = 0.0; dSession = 0.0; dLastSync = NO;
    pRate = 70; pOut = 0; pDemand = YES; pRun = NO; pPaused = NO;
    dEvents = [NSMutableArray new];
    dEpisode = nil; dEff = 0; cvEff = 0;
    dDecision = NO; dDecisionFrom = nil; dDecisionShock = 0; dDecisionEnergy = 0; dDecisionSync = NO;
    // ANDROID (funzioni 21/11)
    padsCable = YES; padsPed = NO; aedChild = NO;
    aedAwait = NO; aedAwaitSaidAt = 0.0; aedMotionSince = 0.0; aedMotionOverride = NO; aedGraceUntil = 0.0; noShockAt = 0.0; dDecisionAt = 0.0; cprWorkAt = 0.0; laterSay = nil; laterSayAt = 0.0; seqIdx = 0;
    vehicle = NO; techAlarms = [NSMutableOrderedSet new]; everOn = [NSMutableOrderedSet new];
    hemoPulse = nil; capPre = nil; capTarget = nil; spo2AcqLen = 0.0;     // ANDROID (EM-07, CC-05)
    mapS = -1.0; mapLowSince = 0.0; spo2Weak = NO; co2Excess = 0.0; apCo2 = -1.0;   // ANDROID (perfusione, AE-14, EM-02)
    // ANDROID (guasti 22/11): di serie nessun malfunzionamento
    faults = [NSMutableOrderedSet new]; faultBeepOn = YES; battShocks = -1; battOnS = 0.0; battLastAt = 0.0;
    battReplacedSay = NO; faultSelfTestUntil = 0.0; faultSaidAt = 0.0; powerBlocked = NO;
    cmLastAt = 0.0; cmArrest = 0.0; cmCpr = 0.0; cprStoppedAt = 0.0; cmShocks = [NSMutableArray new]; cmPending = nil; cmShockAt = 0.0;
    autoText = nil; autoUntil = 0.0; autoUndo = nil; autoUndoDecision = nil;
    // ANDROID (funzioni mancanti 22/11): paziente e distrattori nuovi di serie (impostazioni della regia — zero obbligatorio,
    // ritardi, tecnici risolvibili, limiti — restano)
    artDampK = 0; artLevel = 0; artOcclK = NO; artZeroed = YES; cvpZeroed = YES; artZeroUntil = 0.0; artZeroedMs = 0; artFlushC = 0.0;
    cvpOn = NO; cvpV = 6; cvpWaveK = @"normal"; temp2On = NO; temp2T = 372;
    ventModeK = @"spontaneous"; ventRateV = 12; ventTidalV = 450; ventDisc = NO; ventStart = 0.0; ventNext = 0.0; ventPreArrest = 0;
    airwayAdv = NO; ppvSet = -1.0;
    ecgElOff = nil; ecgNoiseK = 0; limbRev = NO;
    lastRespAt = 0.0; techSince = [NSMutableDictionary new]; labs = [NSMutableDictionary new]; aedNoCprSaidAt = 0.0; padsMarginal = NO;
    [alarmGate clear]; [trend clear];
}

#pragma mark - Tempo clinico

// ANDROID (analisi 21/11, 1.1): tempo clinico. In corsa è il clock; in pausa resta fermo all'inizio della pausa.
- (double)simNow { return (!running && pausedAt > 0) ? pausedAt : _clock(); }
// durata della pausa in corso (0 in corsa)
- (double)pauseLag { return (!running && pausedAt > 0) ? MAX(0.0, _clock() - pausedAt) : 0.0; }

// ANDROID (analisi 21/11, 1.1): ripresa dopo una pausa lunga `d` secondi: tutti i riferimenti temporali si spostano di d
- (void)shiftClinicalTimes:(double)d {
    if (d <= 0) return;
    for (NSString *k in ramps.allKeys) { SLRamp *r = ramps[k]; ramps[k] = [SLRamp from:r.from to:r.to start:r.start + d dur:r.dur]; }
    NSMutableArray *sc = [NSMutableArray arrayWithCapacity:scheduled.count];
    for (SLScheduled *s in scheduled) [sc addObject:[SLScheduled at:s.at + d key:s.key to:s.to dur:s.dur]];
    scheduled = sc;
    if (chainActive) chainPhaseStart += d;
    if (onset != nil) onsetStart += d;                   // ANDROID (transizioni ritmo 22/11): il preludio si ferma
    if (vfLastAt > 0) vfLastAt += d;                     // ANDROID (ampiezza FV 22/11)
    aedPhaseStart += d; dChargeStart += d; dReadyAt += d; dSyncSince += d;
    if (dNoteAt > 0) dNoteAt += d;
    if (aedMotionSaidAt > 0) aedMotionSaidAt += d;
    if (aedGraceUntil > 0) aedGraceUntil += d;
    if (dDecisionAt > 0) dDecisionAt += d;
    if (noShockAt > 0) noShockAt += d;
    if (laterSayAt > 0) laterSayAt += d;
    if (cprWorkAt > 0) cprWorkAt += d;
    if (padsPoorSaidAt > 0) padsPoorSaidAt += d;
    if (cprFbAt > 0) cprFbAt += d;
    if (nibpStatus == SLNibpMeasuring) nibpStartedAt += d;
    if (nibpNext > 0) nibpNext += d;
    if (apneaSince > 0) apneaSince += d;
    if (spo2ConnAt > 0) spo2ConnAt += d;
    if (motionUntil > 0) motionUntil += d;
    NSMutableArray *b = [NSMutableArray arrayWithCapacity:breaths.count];
    for (NSNumber *x in breaths) [b addObject:@(x.doubleValue + d)];
    breaths = b;
    if (co2LastAt > 0) co2LastAt += d;
    if (epiAt > 0) epiAt += d;                           // ANDROID (EtCO2 RCP 22/11)
    [self drugsShift:d];                                 // 05/12 farmaci
    // ANDROID (funzioni 21/11)
    if (aedAwaitSaidAt > 0) aedAwaitSaidAt += d;
    if (aedMotionSince > 0) aedMotionSince += d;
    if (cmLastAt > 0) cmLastAt += d;
    if (cprStoppedAt > 0) cprStoppedAt += d;
    if (cmShockAt > 0) cmShockAt += d;
}

#pragma mark - Parametri e rampe (chiamare con @synchronized già acquisito)

- (NSInteger)param:(NSString *)k {
    if ([k isEqualToString:@"heart_rate_bpm"]) return hr;
    if ([k isEqualToString:@"spo2_percent"]) return spo2;
    if ([k isEqualToString:@"respiratory_rate_rpm"]) return rr;
    if ([k isEqualToString:@"etco2_mmhg"]) return etco2;
    if ([k isEqualToString:@"systolic_mmhg"]) return sys;
    if ([k isEqualToString:@"diastolic_mmhg"]) return dia;
    if ([k isEqualToString:@"cvp_mmhg"]) return cvpV;                     // ANDROID (IN-13)
    return 0;
}

- (void)setParam:(NSString *)k value:(NSInteger)v {
    if ([k isEqualToString:@"heart_rate_bpm"]) hr = v;
    else if ([k isEqualToString:@"spo2_percent"]) spo2 = v;
    else if ([k isEqualToString:@"respiratory_rate_rpm"]) rr = v;
    else if ([k isEqualToString:@"etco2_mmhg"]) etco2 = v;
    else if ([k isEqualToString:@"systolic_mmhg"]) sys = v;
    else if ([k isEqualToString:@"diastolic_mmhg"]) dia = v;
    else if ([k isEqualToString:@"cvp_mmhg"]) cvpV = v;                   // ANDROID (IN-13)
}

- (void)rampParam:(NSString *)k to:(NSInteger)to duration:(double)dur {
    if (dur <= 0) { [ramps removeObjectForKey:k]; [self setParam:k value:to]; return; }
    // inizio della rampa: istante programmato (catene) oppure adesso
    double start = rampStartOverride > 0 ? rampStartOverride : [self simNow];
    ramps[k] = [SLRamp from:[self param:k] to:to start:start dur:dur];
}

static NSDictionary *SLVitals(NSInteger s, NSInteger r, NSInteger e, NSInteger sy, NSInteger di) {
    return @{ @"spo2_percent": @(s), @"respiratory_rate_rpm": @(r), @"etco2_mmhg": @(e), @"systolic_mmhg": @(sy), @"diastolic_mmhg": @(di) };
}

// Cambio ritmo con preset di FC e reazioni fisiologiche automatiche (arresto / ROSC)
- (void)applyRhythm:(NSString *)r {
    // ANDROID (ampiezza FV 22/11): la FV appena insorta è grossolana e rapida; il valore dell'istruttore vale finché non cambia il ritmo
    if (![r isEqualToString:rhythm]) {
        vfManual = -1.0;
        if ([r isEqualToString:SLRhythmVentricularFib]) { vfAmp = SLVfCoarseMv; vfFreq = 1.15; vfLastAt = [self simNow]; }
    }
    // ANDROID (difetti clinici 22/11, EM-07): stato EMODINAMICO già applicato
    BOOL wasPulse = hemoPulse ? hemoPulse.boolValue : rhythmHasPulse(rhythm);
    // ANDROID (difetti clinici 22/11, EF-03): PEA STRETTA quando nasce da un ritmo sinusale/FA rapido; LARGA e lenta negli altri casi
    if ([r isEqualToString:SLRhythmPEA] && ![rhythm isEqualToString:SLRhythmPEA])
        peaNarrow = ([SFRhythmOnset isSinusFamily:rhythm] && (hr >= 100 || [rhythm isEqualToString:SLRhythmSinusTachycardia]));
    rhythm = r;
    // ANDROID (12 derivazioni 22/11): con un blocco AV la FC tipica del ritmo sinusale è quella degli ATRI
    if ([SFRhythmOnset isSinusFamily:rhythm] && ([SFEcgMorphology avRatio:ecgMorph.avBlock] > 0 || [ecgMorph.avBlock isEqualToString:@"third"])) {
        NSInteger a = [self atrialRateNow];
        if ([rhythm isEqualToString:SLRhythmSinusTachycardia] && a <= 100) a = 130;
        if ([rhythm isEqualToString:SLRhythmSinusBradycardia] && a >= 60) a = 45;
        if ([rhythm isEqualToString:SLRhythmSinus] && (a < 60 || a > 100)) a = 80;
        double k = [SFEcgMorphology avRatio:ecgMorph.avBlock];
        if (k > 0) hr = MAX(15, SLLround(a / k)); else { atrialHr = a; if (hr < 15 || hr > 60) hr = [self escapeRate]; }
    } else {
        if ([rhythm isEqualToString:SLRhythmSinusTachycardia] && hr <= 100) hr = 130;
        if ([rhythm isEqualToString:SLRhythmSinusBradycardia] && hr >= 60) hr = 45;
        if ([rhythm isEqualToString:SLRhythmSinus] && (hr < 60 || hr > 100)) hr = 80;
    }
    if ([rhythm isEqualToString:SLRhythmVentricularTachy] && hr < 120) hr = 180;
    if ([rhythm isEqualToString:SLRhythmVentricularTachyPulse] && hr < 120) hr = 170;
    if ([rhythm isEqualToString:SLRhythmAtrialFibrillation] && hr < 60) hr = 110;
    if ([rhythm isEqualToString:SLRhythmPEA] && (hr < 20 || hr > 150)) hr = 60;
    // 05/12 aritmie nuove: TPSV 150-220 (di serie 180); flutter: FC = onde F (~300/min) / conduzione; torsione 200-250
    if ([rhythm isEqualToString:SLRhythmSVT] && (hr < 150 || hr > 230)) hr = 180;
    if ([rhythm isEqualToString:SLRhythmAtrialFlutter]) {       // variabile (k = 0): media dei rapporti 2:1-4:1 ≈ 2,9
        NSInteger k = [self flutterRatioNow]; double a = hr * (k > 0 ? k : 2.9);
        if (a < 240 || a > 340) hr = SLLround(300.0 / (k > 0 ? k : 2.9));
    }
    if ([rhythm isEqualToString:SLRhythmTorsades] && (hr < 180 || hr > 280)) hr = 220;
    BOOL nowPulse = [self effectivePulse]; hemoPulse = @(nowPulse);
    [self hemoTransition:wasPulse now:nowPulse];
}

static NSNumber *SLFirst(NSDictionary *a, NSDictionary *b, NSString *k) { NSNumber *v = a[k]; return v ?: b[k]; }

// ANDROID (difetti clinici 22/11, EM-07): reazioni di arresto / ROSC al cambio del polso EFFETTIVO
- (void)hemoTransition:(BOOL)wasPulse now:(BOOL)nowPulse {
    // ANDROID (ART RCP 22/11): inizio dell'arresto: la pressione parte da quella di adesso e crolla; fine: il modello si ferma
    if (wasPulse && !nowPulse) { artBase = dia > 0 ? (double)dia : kArtMsfp; co2LastAt = [self simNow]; epiAt = 0.0; }   // ANDROID (25/11): la stanchezza è di chi comprime
    else if (!wasPulse && nowPulse) co2LastAt = 0.0;
    if (!autoPhysio) return;
    // ANDROID (EM-07): ROSC senza valori pre-arresto (scenario partito in arresto): valori plausibili post-ROSC
    NSDictionary *b = baseline ?: ((!wasPulse && nowPulse) ? SLVitals(96, 14, 38, 100, 60) : nil);
    // ANDROID (CC-06): rosc_params (set_defib_config) = dove va il paziente al ROSC quando la causa è stata rimossa
    NSDictionary *rp = [self roscParamsCfg];
    if (wasPulse && !nowPulse) {
        // ARRESTO: desaturazione, apnea, crollo EtCO2 (senza RCP)
        if (baseline == nil) baseline = SLVitals(spo2, rr, etco2, sys, dia);
        [self rampParam:@"systolic_mmhg" to:45 duration:15.0];      // crollo della pressione del paziente
        [self rampParam:@"diastolic_mmhg" to:25 duration:15.0];
        if ([ventModeK isEqualToString:@"ventilator"] && !ventDisc) {
            // ANDROID (CC-04): il ventilatore continua a insufflare; in RCP 10/min (ERC, via aerea avanzata) se impostato
            ventPreArrest = ventRateV;
            if (ventArrestRate > 0 && ventRateV != ventArrestRate) {
                ventRateV = ventArrestRate;
                [self stEvent:@"action" text:[NSString stringWithFormat:@"Ventilatore a %ld/min per la RCP (era %ld/min)", (long)ventArrestRate, (long)ventPreArrest] tag:@"vent" by:@"cuore" extra:nil];
            }
            [self rampParam:@"respiratory_rate_rpm" to:ventRateV duration:0.0]; ventNext = [self simNow] + 60.0 / ventRateV;
        }
        else if (cpr) [self rampParam:@"respiratory_rate_rpm" to:10 duration:5.0]; else [self rampParam:@"respiratory_rate_rpm" to:0 duration:8.0];
        // ANDROID (EtCO2 RCP 22/11): l'EtCO2 in arresto la governa il modello (co2Advance)
        [ramps removeObjectForKey:@"etco2_mmhg"]; [self removeScheduled:@"etco2_mmhg"];
        co2Flow = 1.0; co2Auto = (double)etco2; co2Manual = NO;
        co2CprSeen = NO; co2AutoNext = 0.0; co2AutoSecond = NO; co2RunSince = 0.0;   // ANDROID (EtCO2 visibile 24/11)
        // ANDROID (difetti clinici 22/11, AE-14): arresto ASFITTICO (dopo più di 1 min di apnea con polso)
        BOOL asph = apCo2 > 0 && apneaSince > 0 && [self simNow] - apneaSince > 60;
        co2Excess = asph ? MAX(0.0, MAX(apCo2, (double)etco2) - 20.0) : 0.0;
        [self rampParam:@"spo2_percent" to:0 duration:40.0];
    } else if (!wasPulse && nowPulse && b != nil) {
        // ROSC: recupero graduale verso i valori pre-arresto
        if ([ventModeK isEqualToString:@"ventilator"] && ventPreArrest > 0) { ventRateV = ventPreArrest; ventPreArrest = 0; ventStart = _clock(); }   // ANDROID (CC-04)
        if ([ventModeK isEqualToString:@"ventilator"] && !ventDisc) [self rampParam:@"respiratory_rate_rpm" to:ventRateV duration:0.0];
        else { NSNumber *v = SLFirst(rp, b, @"respiratory_rate_rpm"); [self rampParam:@"respiratory_rate_rpm" to:v ? v.integerValue : 16 duration:15.0]; }   // ANDROID (21/11): ripiego, mai 0 per errore
        // EtCO2: picco da wash-out (CO2 accumulata) nei primi secondi, poi ritorno al valore pre-arresto
        NSNumber *bev = SLFirst(rp, b, @"etco2_mmhg"); NSInteger be = bev ? bev.integerValue : 35;
        co2LastAt = 0.0; co2Manual = NO;                         // ANDROID (EtCO2 RCP 22/11): fine del modello d'arresto
        // ANDROID (24/11, richiesta utente): salita brusca in pochi atti, poi smaltimento lento in ~2-3 min
        [self rampParam:@"etco2_mmhg" to:MIN(90, be + 15) duration:6.0];
        [scheduled addObject:[SLScheduled at:[self simNow] + 6 key:@"etco2_mmhg" to:be dur:150.0]];
        if (cpr) cprStoppedAt = [self simNow];                     // ANDROID (21/11): metriche RCP
        cpr = NO;                                                  // al ROSC le compressioni si fermano
        // ANDROID (difetti clinici 22/11, EM-05): al ROSC il saturimetro CERCA il segnale qualche secondo
        spo2 = MAX(spo2, 75); [self spo2Search:8.0];
        NSNumber *sv = SLFirst(rp, b, @"spo2_percent");
        [self rampParam:@"spo2_percent" to:sv ? sv.integerValue : 98 duration:45.0];
        // pressione: riparte bassa (ipotensione post-ROSC) e risale gradualmente in ~2 minuti
        NSNumber *bsv = SLFirst(rp, b, @"systolic_mmhg"), *bdv = SLFirst(rp, b, @"diastolic_mmhg");
        NSInteger bs = bsv ? bsv.integerValue : 0, bd = bdv ? bdv.integerValue : 0;
        if (bs > 0) {
            // ANDROID (perfusione 22/11): ipotensione post-ROSC ~metà dei valori di arrivo
            sys = MAX(55, bs / 2); dia = MAX(32, bd / 2); if (dia >= sys) dia = sys - 10;
            [self rampParam:@"systolic_mmhg" to:bs duration:120.0];
            [self rampParam:@"diastolic_mmhg" to:bd duration:120.0];
        }
        baseline = nil;
    }
}

- (void)removeScheduled:(NSString *)key {
    NSIndexSet *ix = [scheduled indexesOfObjectsPassingTest:^BOOL(SLScheduled *s, NSUInteger i, BOOL *stop) { return [s.key isEqualToString:key]; }];
    [scheduled removeObjectsAtIndexes:ix];
}

// Ventilazione alveolare: a parità di produzione di CO2, EtCO2 ~ inversamente proporzionale alla FR
- (void)coupleEtCO2FromRR:(NSInteger)oldRR to:(NSInteger)newRR duration:(double)duration {
    if (!autoPhysio || !rhythmHasPulse(rhythm) || oldRR <= 0 || newRR <= 0 || oldRR == newRR || etco2 <= 0) return;
    NSInteger target = SLLround(MAX(15.0, MIN(90.0, (double)etco2 * oldRR / newRR)));
    // ANDROID (difetti clinici 22/11, AE-13): il nuovo equilibrio arriva in minuti (Farhi & Rahn 1960)
    [self rampParam:@"etco2_mmhg" to:target duration:MAX(target < etco2 ? 180.0 : 300.0, duration)];
}

#pragma mark - ANDROID (EtCO2 RCP 22/11) — modello dell'EtCO2 durante l'arresto e la RCP
// (Fonti e regole: vedi il commento corrispondente in SimulationState.kt, «modello dell'EtCO2 durante l'arresto e la RCP» e
// «pressione arteriosa cruenta in arresto»: ERC 2021/2025, AHA 2020/2025, Paiva 2018, Sheak 2015, Pokorná 2010, Cantineau 1994,
// Callaham 1992, Aufderheide 2004, Meaney 2013, Sutton 2018, Zuercher 2010, Yannopoulos 2005, Gutiérrez 2021.)
- (BOOL)co2ModelOn { return autoPhysio && ![self effectivePulse]; }   // ANDROID (EM-07): polso effettivo (pacing)

// fattore di affaticamento 0..0,20: al massimo (-20%) dopo 2 min di compressioni dello stesso soccorritore
- (double)cprFatigueFrac { return MIN(0.20, 0.20 * cprWork / kCprFatigueFullS); }
// ANDROID (25/11, regola dell'utente): chi comprime e non viene cambiato peggiora da solo
- (NSInteger)dQ { return (cprDepthQ == 0 && cprWork >= kCprFatigueFullS) ? 1 : cprDepthQ; }
- (NSInteger)rQ { return (cprRecoilQ == 0 && cprWork >= 2 * kCprFatigueFullS) ? 1 : cprRecoilQ; }

// adrenalina 0..1: sale in 1 min, piena fino a 2 min, finita a 5 min
- (double)epiShape:(double)now {
    if (epiAt <= 0) return 0.0;
    double x = now - epiAt;
    return x < 0 ? 0.0 : x < 60 ? x / 60.0 : x < 120 ? 1.0 : x < 300 ? (300 - x) / 180.0 : 0.0;
}

// ventilazioni nell'ultimo minuto (insufflazioni segnalate con «Ventila»)
- (NSInteger)ventPerMin:(double)now { NSInteger n = 0; for (NSNumber *b in breaths) if (now - b.doubleValue < 59.5) n++; return n; }   // ANDROID (24/11)

// ANDROID (RCP dettagliata 22/11): efficacia in funzione della frequenza (continua): piena tra 100 e 120/min
- (double)rateFactorLo:(double)lo hi:(double)hi min:(double)min {
    double r = (double)cprRateCpm;
    double f = r < 100 ? 1.0 - lo * (100 - r) : r > 120 ? 1.0 - hi * (r - 120) : 1.0;
    return MAX(min, f);
}

// pressioni prodotte dalle compressioni (mmHg): picco e diastolica di rilasciamento a regime
- (double)artCprPeak:(double)now {
    NSInteger q = [self dQ];
    double qd = q == 1 ? 0.56 : q == 2 ? 1.15 : 1.0;
    double qr = [self rateFactorLo:0.004 hi:0.0075 min:0.55];
    double qh = cprHandsQ == 1 ? 0.78 : 1.0;
    double qc = [self rQ] == 1 ? 0.88 : 1.0;
    NSInteger nv = [self ventPerMin:now]; double qv = nv > 10 ? MAX(0.82, 1.0 - 0.012 * (nv - 10)) : 1.0;
    return 80.0 * qd * qr * qh * qc * qv * (1.0 - [self cprFatigueFrac]) * (1.0 + 0.12 * [self epiShape:now]);
}
- (double)artCprRelax:(double)now {
    NSInteger q = [self dQ];
    double qd = q == 1 ? 0.60 : q == 2 ? 1.04 : 1.0;
    double qr = [self rateFactorLo:0.0187 hi:0.005 min:0.40];
    double qh = cprHandsQ == 1 ? 0.82 : 1.0;
    NSInteger nv = [self ventPerMin:now]; double qv = nv > 10 ? MAX(0.85, 1.0 - 0.01 * (nv - 10)) : 1.0;
    double r = 28.0 * qd * qr * qh * qv * (1.0 - [self cprFatigueFrac]) * (1.0 + 0.35 * [self epiShape:now]);
    if ([self rQ] == 1) r += 4.0;                 // appoggio: pressione intratoracica residua
    return MAX(kArtMsfp + 2, r);
}
- (double)artBaseTarget:(double)now { return cpr ? [self artCprRelax:now] : kArtMsfp; }
- (double)artBaseTau { return cpr ? 4.0 : 2.5; }

// EtCO2 a flusso pieno secondo la qualità della RCP (mmHg)
- (double)co2AutoTarget:(double)now {
    NSInteger q = [self dQ];
    double qd = q == 1 ? 0.55 : q == 2 ? 0.92 : 1.0;
    double qr = [self rateFactorLo:0.0233 hi:0.009 min:0.30];
    double qh = cprHandsQ == 1 ? 0.75 : 1.0;
    double qc = [self rQ] == 1 ? 0.85 : 1.0;
    double epi = 0.15 * [self epiShape:now];
    return MAX(3.0, 19.0 * qd * qr * qh * qc * (1.0 - [self cprFatigueFrac] - epi));
}

// CO2 alveolare di adesso (mmHg) nel modello: quello che una ventilazione porterebbe al sensore
- (double)co2Level:(double)now {
    if (!co2Manual) return (co2Auto + co2Excess) * co2Flow;                          // ANDROID (AE-14): + CO2 accumulata
    if ([co2Display isEqualToString:@"always"]) return (double)etco2;               // ANDROID (EtCO2 visibile 24/11): forzato e fisso
    return [self co2ManualTarget:now] * co2Flow;
}

// ANDROID (EtCO2 visibile 24/11, scelta dell'utente): il valore forzato è quello «con il massaggio in corso»
- (double)co2ManualTarget:(double)now {
    double q = [self co2AutoTarget:now] / 19.0;
    double warm = (cpr && co2RunSince > 0) ? MIN(1.0, (now - co2RunSince) / 60.0) : 0.0;
    BOOL good = [self dQ] == 0 && cprHandsQ == 0 && [self rQ] == 0 && rateCategory(cprRateCpm) == 0;
    return (double)etco2 * q * (1.0 + (good ? 0.15 : 0.0) * warm);
}

// Integra il modello d'arresto fino a `now` (soluzione esatta del primo ordine).
// ANDROID (25/11): la stanchezza conta OGNI secondo di compressioni, con o senza polso
- (void)fatigueAdvance:(double)now {
    double dt = cprWorkAt > 0 ? now - cprWorkAt : 0.0;
    cprWorkAt = now;
    if (!cpr || dt <= 0) return;
    double w0 = cprWork; cprWork += dt;
    if (w0 < kCprFatigueFullS && cprWork >= kCprFatigueFullS)
        [self defibLog:@"RCP: nessun cambio dell'operatore da 2 minuti, compressioni superficiali per stanchezza" instructor:NO];
    if (w0 < 2 * kCprFatigueFullS && cprWork >= 2 * kCprFatigueFullS)
        [self defibLog:@"RCP: nessun cambio dell'operatore da 4 minuti, anche il rilascio è incompleto" instructor:NO];
}
- (void)co2Advance:(double)now {
    [self fatigueAdvance:now];
    if ([self effectivePulse]) { co2LastAt = 0.0; return; }   // ANDROID (EM-07)
    if (co2LastAt <= 0) {                                   // modello avviato a metà (ripristino, autoPhysio riattivata)
        co2LastAt = now; co2Flow = cpr ? 1.0 : 0.0; co2Auto = [self co2AutoTarget:now]; artBase = [self artBaseTarget:now];
    }
    double dt = now - co2LastAt;
    if (dt > 0) {
        co2LastAt = now;
        if (cpr) { co2CprSeen = YES; if (co2RunSince <= 0) co2RunSince = now; } else co2RunSince = 0.0;   // ANDROID (EtCO2 visibile 24/11)
        if (epiAt > 0 && now - epiAt >= 300) epiAt = 0.0;
        double bt = [self artBaseTarget:now];
        artBase = bt + (artBase - bt) * exp(-dt / [self artBaseTau]);
        if (autoPhysio) {
            // flusso: le compressioni lo portano su in ~20 s (tau 8 s); nella PAUSA cala a ogni insufflazione (vedi insufflate)
            if (cpr) co2Flow = 1.0 + (co2Flow - 1.0) * exp(-dt / 8.0);
            double at = [self co2AutoTarget:now];                         // cambio di qualità: si vede in ~20-30 s
            co2Auto = at + (co2Auto - at) * exp(-dt / 10.0);
            if (co2Excess > 0) co2Excess *= exp(-dt / (cpr ? 70.0 : 600.0));   // ANDROID (AE-14): lavaggio in 2-3 min di RCP
        }
    }
    if ([self co2ModelOn] && !co2Manual) {
        NSInteger v = MAX(kEtCO2Min, MIN(kEtCO2Max, SLLround((co2Auto + co2Excess) * co2Flow)));
        if (v != etco2) { etco2 = v; revision++; }
    }
}

/** ANDROID (EtCO2 visibile 24/11): espirazioni che il monitor genera da solo in arresto (vedi co2Display). */
- (void)co2AutoBreaths:(double)now autoRate:(NSInteger)autoRate {
    if ([co2Display isEqualToString:@"realistic"] || autoRate > 0 || [self effectivePulse]) { co2AutoNext = 0.0; co2AutoSecond = NO; return; }
    if (cpr) co2CprSeen = YES;
    BOOL continuous = [co2Display isEqualToString:@"always"] || ([co2Display isEqualToString:@"auto"] && airwayAdv);
    if (!co2CprSeen && ![co2Display isEqualToString:@"always"]) { co2AutoNext = 0.0; return; }   // prima della RCP nessuno ventila ancora
    if (!continuous && !cpr) { co2AutoNext = 0.0; co2AutoSecond = NO; return; }   // 30:2: in pausa niente insufflazioni
    double cycle = 30.0 * 60.0 / MAX(40, cprRateCpm) + 4.0;                    // 30 compressioni + le 2 insufflazioni
    if (co2AutoNext <= 0 || co2AutoNext < now - 15) { co2AutoNext = now + (continuous ? 1.0 : cycle - 4.0); co2AutoSecond = NO; }
    int guard = 0;
    while (now >= co2AutoNext && guard++ < 20) {
        double t = co2AutoNext;
        double last = breaths.count ? breaths.lastObject.doubleValue : 0;
        BOOL recent = breaths.count > 0 && t - last < 4.0 && t - last > -0.5;
        if (!recent || co2AutoSecond) { [self insufflate:t]; revision++; }
        if (continuous) co2AutoNext = t + 6.0;
        else if (!co2AutoSecond) { co2AutoSecond = YES; co2AutoNext = t + 2.5; }
        else { co2AutoSecond = NO; co2AutoNext = t - 2.5 + cycle; }
    }
}

/** il monitor riferisce il volume di sistema che ha letto dal tablet (in percento) */
- (void)reportTabletVolume:(NSInteger)percent {
    @synchronized(self) { NSInteger v = MAX(0, MIN(100, percent)); if (v != tabletVolume) { tabletVolume = v; revision++; } }
}
/** ANDROID (EtCO2 RCP 22/11): cambio dell'operatore alle compressioni: finisce l'affaticamento */
- (void)noteCprRescuerSwap { @synchronized(self) { [self co2Advance:[self simNow]]; cprWork = 0.0; revision++; } }
/** ANDROID (EtCO2 RCP 22/11): adrenalina registrata: in arresto EtCO2 un po' più bassa e diastolica ART più alta */
- (void)noteEpinephrine {
    @synchronized(self) { if (!rhythmHasPulse(rhythm)) { [self co2Advance:[self simNow]]; epiAt = [self simNow]; revision++; } }
}

// Apnea con polso: dopo ~20 s la SpO2 scende progressivamente (~0,35 %/s); alla ripresa del respiro risale
- (void)apneaPhysiologyAt:(double)now {
    BOOL pulse = [self effectivePulse];   // ANDROID (EM-07)
    if (autoPhysio && pulse && rr == 0 && !ramps[@"respiratory_rate_rpm"]) {
        if (apneaSince == 0.0) { apneaSince = now; spo2PreApnea = spo2; }
        // ANDROID (difetti clinici 22/11, AE-11): rampa dell'istruttore = nuovo punto di partenza; ventilazione efficace: non scende
        if (ramps[@"spo2_percent"] || [self ventPerMin:now] >= 6) { apneaSince = now; spo2PreApnea = spo2; }
        double el = now - apneaSince;
        if (el > 20 && !ramps[@"spo2_percent"]) {
            NSInteger v = MAX(40, spo2PreApnea - (NSInteger)floor((el - 20) * 0.35));
            if (v < spo2) { spo2 = v; revision++; }
        }
    } else if (apneaSince > 0) {
        if (pulse && rr > 0 && autoPhysio && spo2 < spo2PreApnea) [self rampParam:@"spo2_percent" to:spo2PreApnea duration:40.0];
        apneaSince = 0.0;
    }
}

// ANDROID (funzioni mancanti 22/11): una insufflazione (Ventila dei partecipanti o atto automatico del ventilatore/pallone)
- (void)insufflate:(double)now {
    if (breaths.count == 0 || now - breaths.lastObject.doubleValue > 0.8) {    // due tocchi ravvicinati = uno
        // ANDROID (EtCO2 RCP 22/11): ogni insufflazione porta al sensore la CO2 alveolare di quel momento
        double v = (double)etco2;
        if ([self apneaCo2On]) {                                         // ANDROID (EM-02)
            v = [self apneaCo2Now:now];
            apCo2 = 40.0 + (apCo2 - 40.0) * exp(-1.0 / 25.0); apVentAt = now;
        }
        if ([self co2ModelOn]) {
            [self co2Advance:now];
            v = [self co2Level:now];
            if (!(co2Manual && [co2Display isEqualToString:@"always"])) {   // ANDROID (EtCO2 visibile 24/11): forzato e fisso = esatto
                NSInteger n = 1; for (NSNumber *b in breaths) if (now - b.doubleValue < 59.5) n++;
                if (n > 10) v *= MAX(0.45, pow(10.0 / n, 0.6));              // iperventilazione: meno CO2 per atto
                if (breaths.count && now - breaths.lastObject.doubleValue < 6) v *= 0.92;   // 2a insufflazione del 30:2: un po' meno
            }
        }
        [breaths addObject:@(now)]; [breathVals addObject:@(MAX(0, MIN(kEtCO2Max, SLLround(v))))];
        if ([self co2ModelOn] && !cpr) co2Flow *= 0.89;                     // ANDROID (24/11): pausa, ogni atto lava l'11 %
    }
}

#pragma mark - ANDROID (funzioni mancanti 22/11) — linea arteriosa, PVC, ventilazione, eventi per il registro, trend

/** il ventilatore insuffla da solo (non scollegato) */
- (BOOL)ventAuto { return [ventModeK isEqualToString:@"ventilator"] && !ventDisc; }
/** OP-05: ampiezza della variazione respiratoria della pressione col ventilatore (0..0,3) */
- (double)ppvNow {
    if (ppvSet >= 0) return ppvSet / 100.0;
    if (![self effectivePulse] || sys <= 0) return 0.05;
    double si = (double)hr / MAX(40, sys);
    return 0.05 + 0.15 * MAX(0.0, MIN(1.0, (si - 0.8) / 0.6));
}
- (void)stEvent:(NSString *)kind text:(NSString *)text tag:(NSString *)tag {
    [self stEvent:kind text:text tag:tag by:([SLCommandSource current] ?: @"partecipanti") extra:nil];
}
- (void)stEvent:(NSString *)kind text:(NSString *)text tag:(NSString *)tag by:(NSString *)by extra:(NSDictionary *)extra {
    [stEvents addObject:[[SLStateEvent alloc] initWithSeq:++stEvSeq kind:kind text:text tag:tag by:by extra:extra]];
    while (stEvents.count > 300) [stEvents removeObjectAtIndex:0];
}
/** voci per il registro prodotte dal cuore dopo il numero seq (SFSessionLog) */
- (NSArray<SLStateEvent *> *)stateEventsSince:(NSInteger)seq {
    @synchronized(self) {
        NSMutableArray *a = [NSMutableArray new];
        for (SLStateEvent *e in stEvents) if (e.seq > seq) [a addObject:e];
        return a;
    }
}
- (NSInteger)stateEventSeq { @synchronized(self) { return stEvSeq; } }
/** IN-14: righe del trend (t = secondi di scenario) da since, una ogni step secondi */
- (NSArray<NSDictionary *> *)trendSince:(double)since step:(NSInteger)step { return [trend since:since step:step]; }
- (double)trendIntervalS { return trend.intervalS; }

- (double)ventMinuteAlv:(NSInteger)rate tidal:(NSInteger)tidal { return rate * MAX(50.0, tidal - 150.0); }
- (void)ventCoupleEtco2:(double)oldVA new:(double)newVA {
    if (!autoPhysio || ![self effectivePulse] || oldVA <= 0 || newVA <= 0 || fabs(oldVA - newVA) < 1 || etco2 <= 0) return;
    NSInteger target = SLLround(MAX(15.0, MIN(90.0, (double)etco2 * oldVA / newVA)));
    [self rampParam:@"etco2_mmhg" to:target duration:target < etco2 ? 180.0 : 300.0];   // AE-13: minuti, come la FR
}
- (void)setCvpWave:(id)v {
    if (!([v isKindOfClass:[NSString class]] && [@[@"normal", @"large_v", @"tamponade"] containsObject:v])) SLFail(@"cvp waveform: normal, large_v or tamponade");
    cvpWaveK = v;
}
- (NSString *)techName:(NSString *)kind {
    static NSDictionary *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = @{ @"ecg_leads_off": @"Elettrodi ECG ricollegati", @"spo2_probe_off": @"Sonda SpO₂ ricollegata",
        @"spo2_signal": @"Sonda SpO₂ riposizionata", @"nibp_cuff_error": @"Bracciale NIBP controllato e riposizionato",
        @"nibp_timeout": @"Bracciale NIBP controllato", @"etco2_occlusion": @"Linea della CO₂ sostituita",
        @"ecg_electrode": @"Elettrodo ECG riattaccato", @"ecg_noise": @"Elettrodi ECG sostituiti (cute preparata)",
        @"art_line": @"Linea arteriosa controllata (lavata, rubinetti aperti)", @"low_battery": @"Batteria sostituita" }; });
    return m[kind] ?: kind;
}
/** IN-14: una riga del trend con i numeri come li mostra il monitor (NSNull = «---» o sensore non collegato) */
- (void)trendSample {
    if (!scenStarted || !running) return;
    double t = [self scenTimeNow];
    if (![trend due:t]) return;
    SLSnapshot *s = [self snapshot];
    id (^n)(NSInteger) = ^id(NSInteger v) { return v >= 0 ? (id)@(v) : (id)[NSNull null]; };
    id nul = [NSNull null];
    NSMutableDictionary *row = [@{ @"t": @((long long)floor(t)), @"w": @([self wallNowMs] / 1000), @"rhythm": s.rhythm,
        @"hr": (s.ecgConnected || s.padsConnected) ? n(s.monDisplayedHeartRate >= 0 ? s.monDisplayedHeartRate : -1) : nul,
        @"spo2": s.spo2Displayable ? (id)@(s.monSpo2) : nul, @"pr": s.spo2Displayable ? (id)@(s.monPulseRate) : nul,
        @"rr": (s.etco2Connected || s.ecgConnected) ? (id)@(s.monRespRate) : nul,
        @"etco2": (s.etco2Connected && s.respRate > 0) ? (id)@(s.monEtco2) : nul,
        @"art_s": (s.artConnected && s.monArtSystolic >= 0 && !s.artNoNumbers) ? (id)@(s.monArtSystolic) : nul,
        @"art_d": (s.artConnected && s.monArtDiastolic >= 0 && !s.artNoNumbers) ? (id)@(s.monArtDiastolic) : nul,
        @"art_m": s.artConnected ? n(s.artDisplayedMap) : nul,
        @"temp": s.tempConnected ? (id)@(s.monTemperatureTenths / 10.0) : nul,
        @"temp2": s.temp2Connected ? (id)@(s.monTemperature2Tenths / 10.0) : nul,
        @"cvp": n(s.monCvp), @"ppv": n(s.ppvShown) } mutableCopy];
    int64_t nAt = nibpMeasuredAt ? (int64_t)([nibpMeasuredAt timeIntervalSince1970] * 1000.0) : -1;
    if (nibpLastSys >= 0 && nibpLastDia >= 0) {
        row[@"nibp_s"] = @(nibpLastSys); row[@"nibp_d"] = @(nibpLastDia); row[@"nibp_m"] = @(SLLround((nibpLastSys + 2.0 * nibpLastDia) / 3.0));
        row[@"nibp_new"] = @((BOOL)(nAt != trendNibpAt));
    }
    trendNibpAt = nAt;
    [trend add:t row:row];
}
/** a ogni tick: azzeramento che finisce, ultimo respiro (apnea), insufflazioni automatiche, DAE senza RCP, trend */
- (void)tickFunzioni:(double)now {
    double ck = _clock();
    if (artZeroUntil > 0 && ck >= artZeroUntil) {
        artZeroUntil = 0.0;
        if (artOn) artZeroed = YES;
        if (cvpOn) cvpZeroed = YES;
        artZeroedMs = [self wallNowMs];
        [self stEvent:@"monitor" text:[NSString stringWithFormat:@"Pressioni invasive azzerate (ore %@)", SLFormatHMS(artZeroedMs)] tag:@"art_zero" by:zeroBy extra:nil];
        revision++;
    }
    BOOL manual = cpr || rr < 1 || [self co2ModelOn] || [ventModeK isEqualToString:@"bag"];
    if (!manual) lastRespAt = now;
    else if (breaths.count) lastRespAt = MAX(lastRespAt, breaths.lastObject.doubleValue);
    // CC-04: il ventilatore continua a insufflare (arresto, RCP); AE-12: pallone su via aerea avanzata in RCP 10/min
    NSInteger autoRate = ([self ventAuto] && manual) ? ventRateV : ([ventModeK isEqualToString:@"bag"] && airwayAdv && cpr) ? 10 : 0;
    if (autoRate > 0) {
        if (ventNext <= 0 || ventNext < now - 10) ventNext = now;
        int g = 0;
        while (now >= ventNext && g++ < 20) { [self insufflate:ventNext]; ventNext += 60.0 / autoRate; revision++; }
    } else ventNext = 0.0;
    [self co2AutoBreaths:now autoRate:autoRate];                     // ANDROID (EtCO2 visibile 24/11)
    if ([self ventAuto] && [self effectivePulse] && rr >= 1 && !ramps[@"respiratory_rate_rpm"]) ventRateV = rr;   // la FR impostata = il ventilatore
    [self trendSample];
}

// FC 0 in un ritmo organizzato = asistolia (non una linea piatta artificiale)
- (void)asystoleIfZeroRate {
    BOOL organized = !([rhythm isEqualToString:SLRhythmVentricularFib] || [rhythm isEqualToString:SLRhythmAsystole]);
    if (hr == 0 && organized) [self applyRhythm:SLRhythmAsystole];
}

#pragma mark - ANDROID (transizioni ritmo 22/11) — PRELUDIO del cambio di ritmo
// Regole: vedi SimulationState.kt («PRELUDIO»): "onset" "auto" (di serie) = preludio, "immediate" = di colpo; il ritmo resta
// quello di partenza finché quello nuovo non arriva; un nuovo comando di ritmo lo interrompe; in pausa si ferma; tra ritmi
// sinusali con set_rhythm la FC va al valore tipico con una rampa di 12 s.
- (BOOL)onsetModeOf:(id)v what:(NSString *)what {   // YES = auto
    if (v == nil || v == [NSNull null]) return YES;
    if (SLEq(v, @"auto")) return YES;
    if (SLEq(v, @"immediate")) return NO;
    SLFail([NSString stringWithFormat:@"%@: onset must be \"auto\" or \"immediate\"", what]);
}

// Avvia il preludio verso `to` (deferred = transizione da applicare all'arrivo). NO = nessuna insorgenza tipica.
- (BOOL)startOnset:(NSString *)to deferred:(NSDictionary *)deferred {
    onsetSeq++;
    double vfA = [rhythm isEqualToString:SLRhythmVentricularFib] ? [self vfAmpNow:[self simNow]] : vfAmp;
    SLOnsetPlan *p = [SFRhythmOnset build:onsetSeq from:rhythm to:to hr:hr sys:sys dia:dia vfAmp:vfA auto:autoPhysio
                                  avBlock:([self avBlockActive] ? ecgMorph.avBlock : @"none") atrial:[self atrialRateNow]];   // ANDROID (12 derivazioni 22/11)
    if (p == nil) return NO;
    onset = p; onsetStart = [self simNow]; onsetActIdx = 0; onsetPhaseIdx = 0; onsetDeferred = deferred;
    onsetPre = @{ @"heart_rate_bpm": @(hr), @"systolic_mmhg": @(sys), @"diastolic_mmhg": @(dia) };
    onsetBaselineSet = NO;
    // verso un arresto: i valori pre-arresto (per il ROSC) sono quelli di PRIMA del preludio
    if (autoPhysio && rhythmHasPulse(rhythm) && !rhythmHasPulse(to) && baseline == nil) {
        baseline = SLVitals(spo2, rr, etco2, sys, dia);
        onsetBaselineSet = YES;
    }
    [self onsetAdvance:onsetStart];
    return YES;
}

// Interrompe il preludio in corso (nuovo comando di ritmo, scarica, ripristino): i parametri mossi tornano indietro
- (void)cancelOnset {
    SLOnsetPlan *p = onset; if (!p) return;
    onset = nil; onsetDeferred = nil; pendingVfAmp = nil;
    NSDictionary *pre = onsetPre;
    if (pre) {
        NSMutableOrderedSet *keys = [NSMutableOrderedSet new];
        for (NSInteger i = 0; i < onsetActIdx && i < (NSInteger)p.actions.count; i++) [keys addObject:p.actions[i].key];
        for (NSString *key in keys) {
            NSNumber *v = pre[key]; if (!v) continue;
            if (v.integerValue != [self param:key]) [self rampParam:key to:v.integerValue duration:8.0]; else [ramps removeObjectForKey:key];
        }
    }
    if (onsetBaselineSet && rhythmHasPulse(rhythm)) baseline = nil;
    onsetPre = nil; onsetBaselineSet = NO;
    revision++;
}

// Avanza il preludio fino a `now` (azioni sui parametri all'inizio di ogni fase, arrivo del ritmo)
- (void)onsetAdvance:(double)now {
    SLOnsetPlan *p = onset; if (!p) return;
    double off = now - onsetStart;
    while (onsetActIdx < (NSInteger)p.actions.count && p.actions[onsetActIdx].at <= off) {
        SLOnsetAction *a = p.actions[onsetActIdx];
        rampStartOverride = onsetStart + a.at;
        [self rampParam:a.key to:a.to duration:a.dur];
        rampStartOverride = 0.0;
        onsetActIdx++;
        if (ramps.count) [self advanceRampsAt:now];
        revision++;
    }
    NSInteger k = [p phaseIndexAt:off];
    if (k != onsetPhaseIdx) { onsetPhaseIdx = k; revision++; }
    if (off >= p.duration) [self finishOnset:p];
}

// Il ritmo nuovo arriva: si applica (reazioni di arresto/ROSC) con l'eventuale transizione rimandata
- (void)finishOnset:(SLOnsetPlan *)p {
    if (ramps.count) [self advanceRampsAt:onsetStart + p.duration];
    for (SLOnsetAction *a in p.actions) { SLRamp *r = ramps[a.key]; if (r && r.start + r.dur <= onsetStart + p.duration + 0.01) [ramps removeObjectForKey:a.key]; }
    onset = nil; onsetPre = nil;
    NSDictionary *d = onsetDeferred; onsetDeferred = nil;
    onsetLast = @{ @"id": @(p.id_), @"from": p.from, @"to": p.to, @"text": p.text, @"variant": p.variant };
    SLRamp *hrRamp0 = ramps[@"heart_rate_bpm"];
    if (d) [self transition:d apply:YES onsetOk:NO]; else [self applyRhythm:p.to];
    if (pendingVfAmp && [rhythm isEqualToString:SLRhythmVentricularFib]) vfManual = pendingVfAmp.doubleValue;
    pendingVfAmp = nil;
    // ROSC: i primi complessi sono lenti e accelerano verso la FC del ritmo nuovo
    if (p.roscHrStart > 0 && [rhythm isEqualToString:p.to] && rhythmHasPulse(rhythm)) {
        SLRamp *r = ramps[@"heart_rate_bpm"];
        BOOL fresh = r != nil && r != hrRamp0;
        NSInteger target = fresh ? r.to : hr;
        double dur = fresh ? MAX(12.0, r.start + r.dur - [self simNow]) : 15.0;
        if (target > p.roscHrStart) { hr = p.roscHrStart; rampStartOverride = 0.0; [ramps removeObjectForKey:@"heart_rate_bpm"]; [self rampParam:@"heart_rate_bpm" to:target duration:dur]; }
    }
    onsetBaselineSet = NO;
    revision++;
}

// Comando di ritmo (set_rhythm): con "auto" preludio o rampa di FC fra ritmi sinusali; con "immediate" come prima
- (void)setRhythmCommand:(NSString *)to auto:(BOOL)autoOnset {
    [self cancelOnset];
    if (autoOnset && ![to isEqualToString:rhythm]) {
        if ([SFRhythmOnset isSinusFamily:rhythm] && [SFRhythmOnset isSinusFamily:to]) {
            NSInteger hr0 = hr;
            [self applyRhythm:to];
            if (hr != hr0 && hr0 > 0) { NSInteger t = hr; hr = hr0; [self rampParam:@"heart_rate_bpm" to:t duration:12.0]; }
            return;
        }
        if ([self startOnset:to deferred:nil]) return;
    }
    [self applyRhythm:to];
}

#pragma mark - ANDROID (ampiezza FV 22/11) — evoluzione dell'ampiezza e della frequenza della FV
- (void)vfAdvance:(double)now {
    if (![rhythm isEqualToString:SLRhythmVentricularFib]) { vfLastAt = 0.0; return; }
    if (vfLastAt <= 0) vfLastAt = now;
    double dt = now - vfLastAt;
    if (dt <= 0) return;
    vfLastAt = now;
    if (vfManual > 0) return;
    // obiettivo e costante di tempo: senza RCP si affina (min); RCP buona: si mantiene/migliora; RCP scadente: cala piano
    BOOL good = cpr && [self dQ] != 1 && cprRateQ == 0 && cprHandsQ == 0;
    double at, atau, ft, ftau;
    if (good) { at = 0.85; atau = 120.0; ft = 1.05; ftau = 120.0; }
    else if (cpr) { at = 0.05; atau = 900.0; ft = 0.9; ftau = 600.0; }
    else { at = 0.03; atau = 480.0; ft = 0.7; ftau = 480.0; }
    vfAmp = at + (vfAmp - at) * exp(-dt / atau);
    vfFreq = ft + (vfFreq - ft) * exp(-dt / ftau);
}
// ampiezza adesso (mV): istruttore > preludio > modello (con l'effetto dell'adrenalina)
- (double)vfAmpNow:(double)now {
    if (vfManual > 0) return vfManual;
    SLOnsetPlan *p = onset;
    if (p && p.vfAmpFrom > 0) return [p vfAmpAt:now - onsetStart];
    return MAX(SLVfMinMv * 0.6, MIN(SLVfMaxMv, vfAmp * (1.0 + 0.35 * [self epiShape:now])));
}
- (double)vfFreqNow:(double)now {
    SLOnsetPlan *p = onset;
    if (p && p.vfAmpFrom > 0) return vfFreq * [p vfFreqAt:now - onsetStart];
    return vfFreq * (1.0 + 0.08 * [self epiShape:now]);
}
// valori per il motore: si pubblicano (revision) quando cambiano di almeno il 2% (1% la frequenza)
- (void)vfPublish:(double)now {
    if (![rhythm isEqualToString:SLRhythmVentricularFib]) return;
    double a = [self vfAmpNow:now], f = [self vfFreqNow:now];
    if (fabs(a - vfShownAmp) > 0.02 * vfShownAmp || fabs(f - vfShownFreq) > 0.01 * vfShownFreq) { vfShownAmp = a; vfShownFreq = f; revision++; }
}
// il DAE riconosce la FV solo sopra la soglia di ampiezza
- (BOOL)vfDetectable { return ![rhythm isEqualToString:SLRhythmVentricularFib] || [self vfAmpNow:[self simNow]] >= SLAedVfMinMv; }
- (double)parseVfAmplitude:(id)v {   // -1 = auto
    if (SLEq(v, @"auto")) return -1.0;
    if (SLEq(v, @"coarse")) return SLVfCoarseMv;
    if (SLEq(v, @"fine")) return SLVfFineMv;
    NSNumber *n = SLNum(v);
    if (n) { double x = n.doubleValue; if (x >= SLVfMinMv && x <= SLVfMaxMv) return round(x * 100) / 100.0; }
    SLFail(@"vf_amplitude: \"coarse\", \"fine\", \"auto\" or mV 0.05-1.5");
}

#pragma mark - ANDROID (12 derivazioni 22/11) — morfologia dell'ECG e blocchi AV
// La morfologia è del PAZIENTE (substrato), separata dal ritmo; i blocchi AV li genera il motore. La FC è sempre quella
// VENTRICOLARE. (Vedi SimulationState.kt e ECG_12D.md.)
- (NSInteger)escapeRate { return [ecgMorph.escape isEqualToString:@"junctional"] ? 45 : 35; }
- (NSInteger)atrialRateNow {
    double k = [SFEcgMorphology avRatio:ecgMorph.avBlock];
    if (k > 0) return MIN(200, SLLround(hr * k));
    if ([ecgMorph.avBlock isEqualToString:@"third"]) return atrialHr;
    return hr;
}
- (BOOL)avBlockActive {
    NSString *av = ecgMorph.avBlock;
    if ([av isEqualToString:@"none"]) return NO;
    if ([SFRhythmOnset isSinusFamily:rhythm]) return YES;
    if ([rhythm isEqualToString:SLRhythmAtrialFibrillation]) return [av isEqualToString:@"third"];
    if ([rhythm isEqualToString:SLRhythmAsystole]) return [@[@"mobitz2", @"2to1", @"high_grade", @"third"] containsObject:av];
    return NO;
}
// Nuova morfologia: con un cambio del blocco AV la FC ventricolare diventa coerente subito
- (void)applyEcgMorph:(SLEcgMorph *)m log:(BOOL)log {
    SLEcgMorph *old = ecgMorph;
    if ([old isEqual:m]) return;
    if (![old.avBlock isEqualToString:m.avBlock] || ([m.avBlock isEqualToString:@"third"] && ![old.escape isEqualToString:m.escape])) {
        BOOL sinusLike = [SFRhythmOnset isSinusFamily:rhythm] || ([rhythm isEqualToString:SLRhythmAtrialFibrillation] &&
                         ([m.avBlock isEqualToString:@"third"] || [old.avBlock isEqualToString:@"third"]));
        NSInteger atrial0 = [self atrialRateNow];                  // frequenza degli atri adesso (con il blocco di prima)
        ecgMorph = m;
        if (sinusLike) {
            [ramps removeObjectForKey:@"heart_rate_bpm"];
            double k = [SFEcgMorphology avRatio:m.avBlock];
            if (k > 0) hr = MAX(15, SLLround(atrial0 / k));
            else if ([m.avBlock isEqualToString:@"third"]) { if (![old.avBlock isEqualToString:@"third"]) atrialHr = MAX(40, MIN(150, atrial0)); hr = [self escapeRate]; }
            else hr = atrial0;                     // blocco tolto (o 1° grado): i ventricoli seguono di nuovo gli atri
        } else if ([m.avBlock isEqualToString:@"third"] && ![old.avBlock isEqualToString:@"third"]) atrialHr = 80;
    }
    ecgMorph = m;
    if (log) [self defibLog:[@"ECG: " stringByAppendingString:[SFEcgMorphology describe:m]] instructor:YES];
    revision++;
}

#pragma mark - Transizioni e catene

// Valida una transizione {params:{...}, duration_s, rhythm?}; se apply, la esegue (SLFail con il messaggio se non è valida)
- (void)transition:(id)value apply:(BOOL)apply { [self transition:value apply:apply onsetOk:YES]; }
- (void)transition:(id)value apply:(BOOL)apply onsetOk:(BOOL)onsetOk {
    if (![value isKindOfClass:[NSDictionary class]]) SLFail(@"transition: value must be an object");
    NSDictionary *vd = value;
    id params = vd[@"params"] ? vd[@"params"] : @{};
    if (![params isKindOfClass:[NSDictionary class]]) SLFail(@"transition: params must be an object");
    NSInteger dur = 0;
    if (vd[@"duration_s"]) dur = SLIntValue(vd[@"duration_s"], 0, 3600, @"duration_s");
    id rh = vd[@"rhythm"]; if (rh == [NSNull null]) rh = nil;
    if (rh != nil && (![rh isKindOfClass:[NSString class]] || ![[SimulationState supportedRhythms] containsObject:rh]))
        SLFail(@"transition: unsupported rhythm");
    // ANDROID (12 derivazioni 22/11): "ecg_morphology" facoltativo (stesso valore di set_ecg_morphology), vale all'arrivo
    SLEcgMorph *morph = nil;
    if (vd[@"ecg_morphology"]) {
        NSString *err = nil;
        id mv = vd[@"ecg_morphology"]; if (mv == [NSNull null]) mv = nil;
        SLEcgMorph *mm = [SFEcgMorphology parse:mv cur:ecgMorph error:&err];
        if (err) SLFail([err stringByReplacingOccurrencesOfString:@"set_ecg_morphology" withString:@"transition: ecg_morphology"]);
        morph = mm;
    }
    if ([params count] == 0 && rh == nil && morph == nil) SLFail(@"transition: nothing to change");
    NSDictionary *ranges = SLParamRanges();
    NSMutableDictionary<NSString *, NSNumber *> *targets = [NSMutableDictionary new];
    NSMutableArray<NSString *> *order = [NSMutableArray new];   // ordine dei parametri (LinkedHashMap del Kotlin)
    for (id kk in params) {
        NSString *k = [kk description];
        NSArray *r = ranges[k];
        if (!r) SLFail([NSString stringWithFormat:@"transition: unknown parameter '%@'", k]);
        targets[k] = @(SLIntValue(params[kk], [r[0] integerValue], [r[1] integerValue], k));
        [order addObject:k];
    }
    NSInteger s = targets[@"systolic_mmhg"] ? targets[@"systolic_mmhg"].integerValue : sys;
    NSInteger d = targets[@"diastolic_mmhg"] ? targets[@"diastolic_mmhg"].integerValue : dia;
    // ANDROID (audit 26/11, BUG-A6): anche nel salvataggio degli scenari (apply = NO) se la fase ha ENTRAMBI i valori
    BOOL pair = targets[@"systolic_mmhg"] && targets[@"diastolic_mmhg"];
    if ((apply || pair) && d >= s && s > 0) SLFail(@"transition: diastolic must be lower than systolic");
    BOOL autoOnset = [self onsetModeOf:vd[@"onset"] what:@"transition"];   // ANDROID (transizioni ritmo 22/11)
    if (!apply) return;
    // ANDROID (transizioni ritmo 22/11): con un ritmo nuovo il preludio parte subito e la transizione intera si applica all'arrivo
    if ([rh isKindOfClass:[NSString class]] && onsetOk) {
        [self cancelOnset];
        BOOL sinusRamp = [SFRhythmOnset isSinusFamily:rhythm] && [SFRhythmOnset isSinusFamily:rh];
        if (autoOnset && ![rh isEqualToString:rhythm] && !sinusRamp && [self startOnset:rh deferred:[vd copy]]) return;
    }
    BOOL pulseBefore = hemoPulse ? hemoPulse.boolValue : rhythmHasPulse(rhythm);   // ANDROID (EtCO2 RCP 22/11; EM-07)
    if (morph) [self applyEcgMorph:morph log:YES];        // ANDROID (12 derivazioni 22/11): prima del ritmo
    if ([rh isKindOfClass:[NSString class]]) {
        // tra ritmi sinusali la frequenza cambia gradualmente nel tempo scelto
        NSArray *gradual = @[SLRhythmSinus, SLRhythmSinusTachycardia, SLRhythmSinusBradycardia];
        BOOL wasGradual = [gradual containsObject:rhythm];
        BOOL ramp = dur > 0 && !targets[@"heart_rate_bpm"] && [gradual containsObject:rhythm] && [gradual containsObject:rh];
        NSInteger hr0 = hr;
        [self applyRhythm:rh];
        if (ramp && hr != hr0) { NSInteger to = hr; hr = hr0; targets[@"heart_rate_bpm"] = @(to); [order addObject:@"heart_rate_bpm"]; }
        // ritmo sinusale -> sinusale con una FC di arrivo e una durata: la rampa parte dalla FC di adesso
        else if (dur > 0 && targets[@"heart_rate_bpm"] && [gradual containsObject:rh] && wasGradual && hr0 > 0) hr = hr0;
    }
    NSInteger oldRR = rr;
    // ANDROID (EtCO2 RCP 22/11): EtCO2 scelta durante l'arresto = valore dell'istruttore; nella fase che avvia l'arresto si ignora
    if (targets[@"etco2_mmhg"] && [self co2ModelOn]) {
        if (pulseBefore) [targets removeObjectForKey:@"etco2_mmhg"];
        else { [self co2Advance:[self simNow]]; co2Manual = YES; }
    }
    // ANDROID (difetti clinici 22/11, EM-06): fase di ROSC con un'EtCO2: il valore della fase vale, con il picco da wash-out
    if (autoPhysio && !pulseBefore && [self effectivePulse]) {
        NSNumber *te = targets[@"etco2_mmhg"]; [targets removeObjectForKey:@"etco2_mmhg"];
        if (te) {
            [self removeScheduled:@"etco2_mmhg"];
            [self rampParam:@"etco2_mmhg" to:MIN(90, MAX(te.integerValue, etco2) + 12) duration:6.0];
            [scheduled addObject:[SLScheduled at:[self simNow] + 6 key:@"etco2_mmhg" to:te.integerValue dur:MAX(30.0, (double)dur)]];
        }
    }
    for (NSString *k in order) { NSNumber *t = targets[k]; if (t) [self rampParam:k to:t.integerValue duration:(double)dur]; }
    NSNumber *trr = targets[@"respiratory_rate_rpm"];
    if (trr && !targets[@"etco2_mmhg"]) [self coupleEtCO2FromRR:oldRR to:trr.integerValue duration:(double)dur];
}

- (void)advanceRampsAt:(double)now {
    BOOL changed = NO;
    for (NSString *k in ramps.allKeys) {
        SLRamp *r = ramps[k]; if (!r) continue;
        double x = r.dur > 0 ? (now - r.start) / r.dur : 1.0;
        x = MAX(0.0, MIN(1.0, x));
        double from = (double)r.from, to = (double)r.to;
        NSInteger v = SLLround(from + (to - from) * x);
        if (v != [self param:k]) { [self setParam:k value:v]; changed = YES; }
        if (x >= 1) [ramps removeObjectForKey:k];
    }
    if (dia >= sys && sys > 0) { dia = MAX(0, sys - 1); changed = YES; }
    if (changed) { [self asystoleIfZeroRate]; revision++; }
}

- (void)advanceChainAt:(double)now {
    int guard = 0;
    while (chainActive && guard < 64) {
        NSArray *steps = chainSteps;
        if (steps == nil || chainIndex >= (NSInteger)steps.count) { chainActive = NO; revision++; return; }
        NSDictionary *st = steps[chainIndex];
        double wait = SLNum(st[@"wait_s"]).doubleValue;
        double dur = SLNum(st[@"duration_s"]).doubleValue;
        if (chainWaiting) {
            if (now - chainPhaseStart < wait) return;
            chainPhaseStart = chainPhaseStart + wait;
            rampStartOverride = chainPhaseStart;
            @try { [self transition:st apply:YES]; }
            @catch (NSException *e) { if (![e.name isEqualToString:kSLCmdErrorName]) { rampStartOverride = 0.0; @throw; } /* come error:NULL */ }
            rampStartOverride = 0.0;
            chainWaiting = NO; revision++;
        } else {
            if (now - chainPhaseStart < dur) return;
            chainIndex++; chainWaiting = YES; chainPhaseStart = chainPhaseStart + dur; revision++;
        }
        guard++;
    }
}

@end
