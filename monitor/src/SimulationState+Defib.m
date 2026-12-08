// Portato da core-state/.../SimulationState.kt righe 1362–2627 (cuore Android) — back-port 04/12/2026
// Defibrillatore, DAE, pacing, malfunzionamenti, polso effettivo, perfusione, metriche RCP, avvio/fine scenario.
// Categoria di SimulationState: ivar in SimulationState+Private.h. Chiamare con @synchronized(self) già acquisito.
#import "SimulationState+Private.h"
#import "SimulationState+Drugs.h"   // 05/12 farmaci
#import "SFRhythmOnset.h"
#import "SFEcgMorphology.h"
#import "SFFunzioni2211.h"
#import "SFLayoutCatalog.h"

static inline BOOL rhythmHasPulse(NSString *r) { return [SimulationState rhythmHasPulse:r]; }

@implementation SimulationState (Defib)

#pragma mark - Defibrillatore (chiamare con @synchronized già acquisito)

- (NSInteger)cfg:(NSString *)k { return SLNum(dCfg[k]).integerValue; }
- (BOOL)cfgBool:(NSString *)k { return SLIsTrue(dCfg[k]); }

- (void)defibLog:(NSString *)text instructor:(BOOL)instructor {
    double now = self.clock();
    NSInteger el = dSession > 0 ? (NSInteger)MAX(0.0, now - dSession) : 0;
    dEvSeq++;
    [dEvents addObject:@{ @"time": SLFormatHMS([self wallNowMs]),   // ANDROID (ora 22/11)
                          @"elapsed": [NSString stringWithFormat:@"%02ld:%02ld", (long)(el / 60), (long)(el % 60)],
                          @"text": text, @"instructor": @(instructor), @"seq": @(dEvSeq) }];
    while (dEvents.count > 60) [dEvents removeObjectAtIndex:0];
}

- (void)defibNote:(NSString *)note { dNote = note; dNoteAt = [self simNow]; }

// Messaggio vocale del DAE: nuovo prompt (la UI lo pronuncia quando cambia promptSeq)
- (void)aedSay:(NSString *)text { dVoice = text; dPromptSeq++; }

- (void)aedPhase:(SLAedPhase)ph say:(NSString *)say {
    aedPhase = ph; aedPhaseStart = [self simNow]; aedMotion = NO;
    if (ph == SLAedCPR) cprFbAt = [self simNow];               // ANDROID (audit 25/11): il primo consiglio non copre «Iniziare la RCP»
    aedAwait = NO; aedMotionOverride = NO;                     // ANDROID (funzioni 21/11)
    if (say != nil) [self aedSay:say];
}

// ANDROID (funzioni 21/11): tempi del layout attivo (tabella unica SLLayoutTimingFor)
- (SLLayoutTiming *)timing { return SLLayoutTimingFor(layout); }
- (BOOL)realism { return [self cfgBool:@"device_realism"]; }
// il defibrillatore «vede» le piastre: applicate sul paziente E cavo collegato
- (BOOL)padsLive { return padsOn && padsCable; }
// elettrodi ECG che danno segnale (l'allarme tecnico simulato «elettrodi scollegati» li toglie)
- (BOOL)ecgEff { return ecgOn && ![techAlarms containsObject:@"ecg_leads_off"]; }
- (BOOL)pedEff { return padsPed || aedChild; }
- (NSInteger)aedEnergyEff { return [self pedEff] ? [self cfg:@"aed_ped_energy_j"] : [self cfg:@"aed_energy_j"]; }
// messaggio vocale quando mancano le piastre o il cavo
- (NSString *)padsMissingVoice {
    if (!padsOn) return [self pedEff] ? @"Applicare le piastre pediatriche sul torace nudo del paziente." : @"Applicare le piastre sul torace nudo del paziente.";
    return @"Collegare il cavo delle piastre.";
}
// inizio dell'analisi automatica. Con device_realism i dispositivi che non analizzano da soli chiedono «Premere ANALIZZA»
// ANDROID (guasti 22/11): prefix = frase dei malfunzionamenti detta all'accensione prima della voce normale
- (void)aedStartAnalysis:(NSString *)say { [self aedStartAnalysis:say prefix:nil]; }
- (void)aedStartAnalysis:(NSString *)say prefix:(NSString *)prefix {
    NSString *(^j)(NSString *) = ^NSString *(NSString *v) { return prefix ? [NSString stringWithFormat:@"%@ %@", prefix, v] : v; };
    if ([self svcFault]) { [self aedPhase:SLAedPads say:prefix]; return; }                 // unità guasta: niente analisi
    if ([self padsDamaged]) { [self aedPhase:SLAedAnalyzing say:j([self fVoice:@"pads_damaged"])]; faultSaidAt = [self simNow]; return; }
    if ([self realism] && [self timing].realAwaitAnalyze) {
        [self aedPhase:SLAedAnalyzing say:j(@"Premere ANALIZZA.")]; aedAwait = YES; aedAwaitSaidAt = [self simNow];
    } else { [self aedPhase:SLAedAnalyzing say:j(say)]; aedGraceUntil = [self simNow] + kAedStopGraceS; }
}

#pragma mark - ANDROID (guasti 22/11) — malfunzionamenti simulati del dispositivo
// Senza malfunzionamenti tutte queste funzioni rispondono «no» e il comportamento è identico a prima.

// attivo E sensato nel layout attivo
- (BOOL)fx:(NSString *)kind { return [faults containsObject:kind] && SLDeviceFaultApplies(layout, kind); }
- (BOOL)svcFault { return [self fx:@"service_required"]; }
- (BOOL)padsDamaged { return [self fx:@"pads_damaged"] && [self padsLive]; }
- (BOOL)dedicatedAed { return SFLayoutIsAed(layout); }   // ANDROID (DAE 22/11): tutti i layout di tipo «aed» del catalogo
- (NSString *)fVoice:(NSString *)key { return SLDeviceFaultVoice(layout, key); }
- (NSString *)fScreen:(NSString *)key { return SLDeviceFaultScreen(layout, key); }
- (void)updatePowerBlock { powerBlocked = [self fx:@"battery_dead"]; }
- (BOOL)deviceOn { return self.devicePowered || dMode != SLDefibOff; }
// batteria simulata con le scariche finite: la carica non riesce (l'ICU è in rete: la batteria non limita)
- (BOOL)battNoCharge { return ![layout isEqualToString:@"generic_icu"] && [self fx:@"battery_replace"] && battShocks <= 0; }

// elenco per lo stato: i tipi propri più cavo staccato e contatto scarso, nell'ordine dell'elenco
- (NSArray<NSString *> *)faultList {
    NSMutableSet *l = [NSMutableSet setWithArray:faults.array];
    if (!padsCable) [l addObject:@"pads_unplugged"];
    if (padsPoor) [l addObject:@"pads_poor_contact"];
    NSMutableArray *out = [NSMutableArray new];
    for (NSString *k in SLDeviceFaultKinds()) if ([l containsObject:k]) [out addObject:k];
    return out;
}

// spia di prontezza da spento: dark (batteria esaurita: nessuna spia), fault (guasto), attention, ready
- (NSString *)readiness {
    if ([self fx:@"battery_dead"]) return @"dark";
    if ([self svcFault]) return @"fault";
    for (NSString *k in @[@"battery_low", @"battery_replace", @"pads_expired", @"pads_damaged", @"maintenance", @"temperature", @"shock_button_stuck"])
        if ([self fx:k]) return @"attention";
    if (!padsCable) return @"attention";          // novità: il cavo staccato conta anche a dispositivo spento
    return @"ready";
}

// bip da spento ADESSO: intervallo in s (0 = nessuno) e doppio. ogni 30 s, come molti DAE; guasto grave doppio bip ogni 15 s.
- (NSInteger)faultBeepNowDouble:(BOOL *)dbl {
    *dbl = NO;
    if (!faultBeepOn || [self deviceOn] || [self fx:@"battery_dead"] || self.clock() < faultSelfTestUntil) return 0;
    BOOL svc = [self svcFault];
    BOOL aedLike = [layout isEqualToString:@"dae"] || [layout isEqualToString:@"extrah"] || [SFLayoutAedIds() containsObject:layout];
    if (aedLike) {
        if (svc) { *dbl = YES; return 15; }
        BOOL beeping = !padsCable;
        for (NSString *k in @[@"battery_low", @"battery_replace", @"pads_expired", @"pads_damaged", @"maintenance", @"shock_button_stuck"]) if ([self fx:k]) beeping = YES;
        if (beeping) return 30;
    }
    return 0;
}

// voce all'accensione dei DAE dedicati, nil se non c'è nulla da dire
- (NSString *)faultPowerOnVoice {
    if (![self dedicatedAed]) return nil;
    if ([self svcFault]) return [self fVoice:@"svc"];
    NSMutableArray *a = [NSMutableArray new];
    if ([self fx:@"battery_replace"]) [a addObject:[self fVoice:@"battery_replace"]]; else if ([self fx:@"battery_low"]) [a addObject:[self fVoice:@"battery_low"]];
    if ([self fx:@"pads_expired"]) [a addObject:[self fVoice:@"pads_expired"]];
    if ([self fx:@"maintenance"]) [a addObject:[self fVoice:@"maintenance"]];
    if ([self fx:@"shock_button_stuck"]) [a addObject:[self fVoice:@"shock_stuck"]];
    BOOL replaced = battReplacedSay; battReplacedSay = NO;
    (void)replaced;
    return a.count == 0 ? nil : [a componentsJoinedByString:@" "];
}

// scritta all'accensione dei DAE dedicati (5 s), la più importante
- (NSString *)faultPowerOnNote {
    if (![self dedicatedAed] || [self svcFault]) return nil;
    NSArray *order = @[@[@"battery_replace", @"battery_replace"], @[@"battery_low", @"battery_low"], @[@"pads_expired", @"pads_expired"],
                       @[@"maintenance", @"maintenance"], @[@"shock_button_stuck", @"shock_stuck"], @[@"memory_full", @"memory"]];
    for (NSArray *kv in order) if ([self fx:kv[0]]) return [self fScreen:kv[1]];
    return nil;
}

// spegnimento dovuto a un malfunzionamento (batteria esaurita, assistenza eseguita)
- (void)faultShutdown:(NSString *)why {
    [self defibDisarm:nil aedRecover:NO];
    if (pRun) { pRun = NO; pPaused = NO; }
    if (dMode != SLDefibOff) [self defibSetMode:SLDefibOff];
    self.devicePowered = NO;
    [self defibLog:why instructor:NO];
}

// set_pads_contact (A8, 21/11): piastre attaccate male (pelle bagnata, peli, piastra sollevata)
- (void)padsContactSet:(BOOL)poor {
    if (poor != padsPoor) {
        padsPoor = poor;
        [self defibLog:poor ? @"Contatto delle piastre scarso" : @"Contatto delle piastre ripristinato" instructor:YES];
        if (dMode == SLDefibAED && [self padsLive]) {
            if (poor) { padsPoorSaidAt = 0.0; if (aedPhase == SLAedAnalyzing) aedPhaseStart = [self simNow]; }
            else if (aedPhase == SLAedAnalyzing && !aedAwait && ![self padsDamaged]) { aedPhaseStart = [self simNow]; [self aedSay:@"Analisi del ritmo in corso. Non toccare il paziente."]; }
        }
    }
}

// set_device_fault {kind, on}
- (void)setDeviceFault:(NSString *)kind on:(BOOL)on {
    if ([kind isEqualToString:@"pads_unplugged"] || [kind isEqualToString:@"pads_poor_contact"]) {   // stati che esistevano già
        BOOL was = [kind isEqualToString:@"pads_unplugged"] ? !padsCable : padsPoor;
        if (was == on) return;
        if ([kind isEqualToString:@"pads_unplugged"]) [self defibCommand:@"set_pads_cable" value:on ? @"disconnected" : @"connected"]; else [self padsContactSet:on];
        [self defibLog:[NSString stringWithFormat:@"Malfunzionamento simulato: %@ %@", SLDeviceFaultName(kind),
                        on ? @"attivato" : [NSString stringWithFormat:@"risolto (%@)", SLDeviceFaultFix(kind)]] instructor:YES];
        return;
    }
    if (on == [faults containsObject:kind]) return;
    BOOL battery = [SLDeviceFaultBattery() containsObject:kind];
    if (on) {
        if (battery) {
            for (NSString *b in SLDeviceFaultBattery()) if (![b isEqualToString:kind] && [faults containsObject:b]) {
                [faults removeObject:b];
                [self defibLog:[NSString stringWithFormat:@"Malfunzionamento simulato: %@ tolto", SLDeviceFaultName(b)] instructor:YES];
            }
            battShocks = [kind isEqualToString:@"battery_low"] ? kBatteryLowShocks : [kind isEqualToString:@"battery_replace"] ? kBatteryReplaceShocks : -1;
            battOnS = 0.0; battLastAt = 0.0;
        }
        [faults addObject:kind];
        [self defibLog:[NSString stringWithFormat:@"Malfunzionamento simulato: %@ attivato", SLDeviceFaultName(kind)] instructor:YES];
        [self updatePowerBlock];
        // effetto immediato a dispositivo acceso
        if ([kind isEqualToString:@"battery_dead"] && [self fx:kind] && [self deviceOn]) [self faultShutdown:@"Dispositivo spento: batteria esaurita"];
        if ([kind isEqualToString:@"service_required"] && [self fx:kind]) {
            [self defibDisarm:nil aedRecover:NO];
            if (pRun) { pRun = NO; pPaused = NO; [self defibNote:[self fScreen:@"svc"]]; }
            if (dMode == SLDefibAED) { [self aedPhase:SLAedPads say:[self fVoice:@"svc"]]; faultSaidAt = [self simNow]; }
        }
        if ([kind isEqualToString:@"pads_damaged"] && dMode == SLDefibAED && [self padsLive] && aedPhase == SLAedAnalyzing) { aedPhaseStart = [self simNow]; faultSaidAt = 0.0; }
    } else {
        [faults removeObject:kind];
        [self defibLog:[NSString stringWithFormat:@"Malfunzionamento simulato: %@ risolto (%@)", SLDeviceFaultName(kind), SLDeviceFaultFix(kind)] instructor:YES];
        [self updatePowerBlock];
        if (battery) {
            battShocks = -1; battOnS = 0.0; battLastAt = 0.0;
            if (![self deviceOn]) { battReplacedSay = YES; faultSelfTestUntil = self.clock() + kFaultSelfTestS; }   // autotest all'inserimento
        }
        // assistenza eseguita a dispositivo acceso: si spegne e va riacceso (l'ICU resta in rete)
        if ([kind isEqualToString:@"service_required"] && ![layout isEqualToString:@"generic_icu"] && [self deviceOn]) [self faultShutdown:@"Dispositivo spento dopo l'assistenza: riaccendere"];
        if ([kind isEqualToString:@"pads_damaged"] && dMode == SLDefibAED && [self padsLive] && aedPhase == SLAedAnalyzing && !aedAwait && !padsPoor) {
            aedPhaseStart = [self simNow]; [self aedSay:@"Analisi del ritmo in corso. Non toccare il paziente."];
        }
    }
}

// battery_replace: dopo 3 min acceso (tempo clinico) il dispositivo si spegne e la batteria è esaurita
- (BOOL)faultTickAt:(double)now {
    if (![layout isEqualToString:@"generic_icu"] && [self fx:@"battery_replace"] && [self deviceOn]) {
        if (battLastAt > 0) { double dt = now - battLastAt; if (dt > 0 && dt < 5) battOnS += dt; }
        battLastAt = now;
        if (battOnS >= kBatteryReplaceShutdownS) {
            [faults removeObject:@"battery_replace"]; [faults addObject:@"battery_dead"]; battShocks = -1; battOnS = 0.0; battLastAt = 0.0;
            [self defibLog:@"Malfunzionamento simulato: la batteria si è esaurita (Batteria esaurita o assente)" instructor:YES];
            [self updatePowerBlock];
            [self faultShutdown:@"Dispositivo spento: batteria esaurita"];
            return YES;
        }
    } else battLastAt = 0.0;
    return NO;
}

// aedRecover: in modalità DAE, dopo il disarmo il DAE non resta su «Premere SHOCK».
- (void)defibDisarm:(NSString *)why { [self defibDisarm:why aedRecover:YES]; }
- (void)defibDisarm:(NSString *)why aedRecover:(BOOL)aedRecover {
    if (dCharge == SLChargeNone && !dSyncPending) return;
    dCharge = SLChargeNone; dSyncPending = NO; dChargedEnergy = 0;
    if (why != nil) { [self defibNote:why]; [self defibLog:why instructor:NO]; }
    // ANDROID (analisi 21/11, 1.3): qualunque disarmo in DAE durante la carica o con lo shock pronto: shock non erogato, RCP
    if (aedRecover && dMode == SLDefibAED && (aedPhase == SLAedCharging || aedPhase == SLAedReady))
        [self aedPhase:SLAedCPR say:@"Shock non erogato. Iniziare la RCP."];
}

// ANDROID (analisi 21/11, 1.4): ritmo che il DAE considera defibrillabile (FV riconoscibile, TV senza polso, TV rapida >= 150)
- (BOOL)aedShockable {
    return ([rhythm isEqualToString:SLRhythmVentricularFib] && [self vfDetectable]) || [rhythm isEqualToString:SLRhythmVentricularTachy] ||
           ([rhythm isEqualToString:SLRhythmVentricularTachyPulse] && hr >= 150) || [rhythm isEqualToString:SLRhythmTorsades];   // 05/12
}

// ANDROID (analisi 21/11, 1.4): in DAE, durante la carica o con lo shock pronto, il ritmo non è più defibrillabile: annulla e RCP.
- (BOOL)aedCancelIfRhythmChanged {
    if (dMode != SLDefibAED || !(aedPhase == SLAedCharging || aedPhase == SLAedReady) || [self aedShockable]) return NO;
    [self defibDisarm:nil aedRecover:NO];
    [self defibNote:@"RITMO CAMBIATO — SHOCK ANNULLATO"];   // a schermo per 5 s, poi «RCP IN CORSO»
    [self defibLog:@"DAE: ritmo cambiato, scarica annullata" instructor:NO];
    [self aedPhase:SLAedCPR say:@"Ritmo cambiato. Shock annullato. Iniziare la RCP."];
    return YES;
}

- (void)defibStartChargeEnergy:(NSInteger)j {
    dCharge = SLChargeCharging; dChargeStart = [self simNow]; dChargeDur = SLChargeTime(j); dChargedEnergy = j;
    dSyncPending = NO; dNote = nil;
}

// Pacing: attivo, cattura elettrica e meccanica (derivati dallo stato corrente)
- (BOOL)altPacingRuleA {
    return NO;
}
- (NSInteger)paceEffRate { return pPaused ? MAX(1, pRate / 4) : pRate; }   // PAUSE: 25% della frequenza
// il demand usa gli elettrodi ECG; senza elettrodi passa a stimolazione fissa (ANDROID AE-02: anche extraH e ICU)
- (BOOL)demandFallbackRule { return [self altPacingRuleA] || [layout isEqualToString:@"extrah"] || [layout isEqualToString:@"generic_icu"]; }
- (BOOL)paceDemandEff { return pDemand && !([self demandFallbackRule] && ![self ecgEff]); }

- (SLPacing)pacingActive {
    BOOL on = dMode == SLDefibPacer && pRun && [self padsLive];
    NSInteger rate = [self paceEffRate];
    BOOL organized = !([rhythm isEqualToString:SLRhythmVentricularFib] || [rhythm isEqualToString:SLRhythmAsystole]);
    BOOL inhibited = on && [self paceDemandEff] && organized && hr >= rate;   // demand: ritmo proprio sufficiente
    BOOL act = on && !inhibited;
    BOOL ventricular = [rhythm isEqualToString:SLRhythmVentricularFib] || [rhythm isEqualToString:SLRhythmVentricularTachy] ||
                       [rhythm isEqualToString:SLRhythmVentricularTachyPulse] || [rhythm isEqualToString:SLRhythmTorsades];
    // ANDROID (AE-01): con il contatto delle piastre scarso la corrente non arriva al cuore: spike ma nessuna cattura
    BOOL capRaw = act && !padsPoor && [self cfgBool:@"capture_possible"] && pOut >= [self cfg:@"capture_threshold_ma"] && pOut > 0 &&
                  !ventricular && (!organized || rate > hr);
    // ANDROID (funzioni 21/11): false_capture = spike visibili ma nessuna cattura, nemmeno sopra soglia
    BOOL fake = capRaw && [self cfgBool:@"false_capture"];
    BOOL cap = capRaw && !fake;
    // ANDROID (AE-03): soglia MECCANICA facoltativa (mechanical_threshold_ma)
    NSInteger mth = dCfg[@"mechanical_threshold_ma"] ? [self cfg:@"mechanical_threshold_ma"] : 0;
    SLPacing p = { act, cap, cap && [self cfgBool:@"mechanical_capture"] && pOut >= mth, fake };
    return p;
}

// ANDROID (difetti clinici 22/11, EM-05): ricerca del segnale SpO2 (stato 1 «RICERCA POLSO» -> 2 -> 3 valore)
- (void)spo2Search:(double)sec {
    if (!spo2On) return;
    spo2ConnAt = [self simNow]; spo2AcqLen = MAX((double)spo2Delay, sec); spo2Stage = 1;
}

// ANDROID (CC-05/CC-06): parametri facoltativi in set_defib_config (oggetto parametro -> valore)
- (NSDictionary<NSString *, NSNumber *> *)cfgParams:(NSString *)k {
    id v = dCfg[k];
    if (![v isKindOfClass:[NSDictionary class]]) return @{};
    NSMutableDictionary *out = [NSMutableDictionary new];
    for (NSString *kk in v) out[kk] = @([v[kk] integerValue]);
    return out;
}
- (NSDictionary<NSString *, NSNumber *> *)roscParamsCfg { return [self cfgParams:@"rosc_params"]; }

// ANDROID (difetti clinici 22/11, EM-07 / CC-05): sorveglia il polso effettivo a ogni tick.
- (void)hemoCheck {
    BOOL ep = [self effectivePulse];
    NSNumber *was = hemoPulse;
    if (was == nil) { hemoPulse = @(ep); }
    else if (ep != was.boolValue) { hemoPulse = @(ep); [self hemoTransition:was.boolValue now:ep]; revision++; }
    if (!autoPhysio) { capPre = nil; capTarget = nil; return; }
    SLPacing p = [self pacingActive];
    BOOL capBrady = p.capture && p.mechanical && rhythmHasPulse(rhythm);
    if (capBrady && capPre == nil) {
        NSInteger rate = [self paceEffRate];
        NSDictionary *cp = [self cfgParams:@"capture_params"];
        NSMutableDictionary *t = [NSMutableDictionary new];
        if (cp.count) [t addEntriesFromDictionary:cp];
        else if (sys < 100 && hr > 0 && rate > hr) {
            double f = sqrt(MIN(1.6, (double)rate / hr));       // gittata ~ FC (con riempimento che cala): radice
            t[@"systolic_mmhg"] = @(MIN(125, SLLround(sys * f))); t[@"diastolic_mmhg"] = @(MIN(80, SLLround(dia * f)));
        }
        capPre = @{ @"systolic_mmhg": @(sys), @"diastolic_mmhg": @(dia), @"spo2_percent": @(spo2) };
        capTarget = t;
        for (NSString *k in t) [self rampParam:k to:[t[k] integerValue] duration:15.0];
        if (t.count) revision++;
    } else if (!capBrady && capPre != nil) {
        NSDictionary *pre = capPre; NSDictionary *t = capTarget ?: @{};
        // si torna indietro solo per i parametri che sono ancora quelli portati dalla cattura
        if (rhythmHasPulse(rhythm)) for (NSString *k in t) {
            NSInteger v = [t[k] integerValue];
            SLRamp *r = ramps[k];
            if ((r == nil && [self param:k] == v) || (r != nil && r.to == v)) { NSNumber *pv = pre[k]; if (pv) [self rampParam:k to:pv.integerValue duration:10.0]; }
        }
        capPre = nil; capTarget = nil; revision++;
    }
}

// ANDROID (difetti clinici 22/11, EM-02 / AE-10): apnea con polso: la CO2 si accumula (+10 mmHg il primo minuto, poi +3/min, max 110)
- (BOOL)apneaCo2On { return autoPhysio && !cpr && rr < 1 && [self effectivePulse] && etco2 > 0; }
- (double)apneaCo2Now:(double)now {
    if (apCo2 < 0) { apCo2 = MAX((double)etco2, 30.0); apCo2At = now; apVentAt = now; }
    double dt = now - apCo2At;
    if (dt > 0) {
        double since = now - apVentAt;
        // ventilato negli ultimi 10 s: la CO2 prodotta se ne va con le insufflazioni (nessun accumulo)
        apCo2 = MIN(110.0, apCo2 + dt * (since < 10 ? 0.0 : since < 70 ? 10.0 / 60 : 3.0 / 60));
        apCo2At = now;
    }
    return apCo2;
}

// ANDROID (perfusione 22/11): la perfusione del dito segue la PAM con ~6 s di ritardo; sotto 45 mmHg per più di 8 s il
// saturimetro perde il segnale (fisiologia automatica), lo ritrova sopra 48 mmHg
- (double)mapNow { return ([self drugSys] + 2.0 * [self drugDia]) / 3.0; }   // 05/12 farmaci: PA effettiva
- (void)perfAdvance:(double)now {
    double m = [self mapNow];
    BOOL ep = [self effectivePulse];
    if (!ep) { mapS = -1.0; mapLowSince = 0.0; if (spo2Weak) { spo2Weak = NO; revision++; } return; }   // arresto
    if (mapS < 0 || now < mapSAt || now - mapSAt > 30) { mapS = m; mapSAt = now; }
    else { mapS += (m - mapS) * (1.0 - exp(-(now - mapSAt) / 6.0)); mapSAt = now; }
    BOOL crit = autoPhysio && ep && mapS < 45;
    if (crit) { if (mapLowSince <= 0) mapLowSince = now; } else if (mapS >= 48 || !ep || !autoPhysio) mapLowSince = 0.0;
    BOOL weak = mapLowSince > 0 && now - mapLowSince >= 8;
    if (weak != spo2Weak) { spo2Weak = weak; revision++; }
    // la perfusione che cambia (a passi del 5%) è un cambio di revisione
    NSInteger step = (NSInteger)llround(floor([self perfFraction:mapS] * 20 + 0.5));
    if (step != perfStep) { perfStep = step; revision++; }
}
- (double)perfFraction:(double)map {
    static const double pts[] = { 40.0, 0.10, 45.0, 0.18, 55.0, 0.35, 65.0, 0.60, 75.0, 1.0 };
    if (map <= pts[0]) return pts[1];
    for (int i = 0; i < 4; i++) { double a = pts[2 * i], b = pts[2 * i + 2]; if (map <= b) return pts[2 * i + 1] + (pts[2 * i + 3] - pts[2 * i + 1]) * (map - a) / (b - a); }
    return 1.0;
}

- (BOOL)effectivePulse {
    SLPacing p = [self pacingActive];
    return p.capture ? p.mechanical : rhythmHasPulse(rhythm);
}

- (void)defibConvertTo:(id)r {
    if (![r isKindOfClass:[NSString class]] || ![[SimulationState supportedRhythms] containsObject:r]) return;
    [self defibLog:[NSString stringWithFormat:@"Ritmo dopo lo shock: %@", SLRhythmName(r)] instructor:YES];
    [self cancelOnset];                                          // ANDROID (transizioni ritmo 22/11): la scarica decide
    NSString *from = rhythm;
    NSInteger sysBefore = sys, diaBefore = dia;
    // ANDROID (difetti clinici 22/11, EF-04): scarica efficace da un ritmo senza polso: breve pausa elettrica e primi complessi
    // lenti (preludio «rosc»); dopo la cardioversione di FA/TV la pausa di recupero del seno. post_shock_onset "immediate" = subito.
    BOOL prelude = !SLEq(dCfg[@"post_shock_onset"], @"immediate") && ![r isEqualToString:from] && rhythmHasPulse(r) &&
                   (!rhythmHasPulse(from) || [from isEqualToString:SLRhythmAtrialFibrillation] || [from isEqualToString:SLRhythmVentricularTachyPulse] ||
                    [from isEqualToString:SLRhythmSVT] || [from isEqualToString:SLRhythmAtrialFlutter]);   // 05/12
    if (!(prelude && [self startOnset:r deferred:nil])) [self applyRhythm:r];
    dEpisode = r; dEff = 0; cvEff = 0;
    // ANDROID (difetti clinici 22/11, CC-05): cardioversione efficace di una tachiaritmia con polso: la PA migliora
    if (([from isEqualToString:SLRhythmAtrialFibrillation] || [from isEqualToString:SLRhythmVentricularTachyPulse] ||
         [from isEqualToString:SLRhythmSVT] || [from isEqualToString:SLRhythmAtrialFlutter]) && rhythmHasPulse(rhythm) && autoPhysio) {
        NSDictionary *cp = [self cfgParams:@"cv_post_params"];
        if (cp.count) { for (NSString *k in cp) [self rampParam:k to:[cp[k] integerValue] duration:30.0]; }
        else if (sysBefore < 100) {
            [self rampParam:@"systolic_mmhg" to:MIN(120, sysBefore + 20) duration:30.0];
            [self rampParam:@"diastolic_mmhg" to:MIN(75, MAX(diaBefore + 10, 40)) duration:30.0];
        }
    }
}

// Erogazione dello shock con l'esito configurato dall'istruttore
- (void)defibDeliverSynced:(BOOL)synced {
    NSInteger j = dChargedEnergy;
    double now = self.clock();
    dShocks++; dLastShock = now; dLastEnergy = j; dLastSync = synced;
    dCharge = SLChargeNone; dSyncPending = NO; dChargedEnergy = 0;
    // ANDROID (fix analisi 22/11, terzo giro): una domanda sull'esito rimasta aperta si chiude con la scarica nuova
    if (dDecision) {
        [self defibLog:[NSString stringWithFormat:@"Domanda sull'esito della scarica %ld chiusa senza risposta: nuova scarica", (long)dDecisionShock] instructor:YES];
        dDecision = NO; dDecisionFrom = nil; dDecisionShock = 0; dDecisionEnergy = 0; dDecisionSync = NO;
    }
    NSString *what = [NSString stringWithFormat:@"Shock %ld: %ld J%@%@", (long)dShocks, (long)j, synced ? @" SYNC" : @"", dMode == SLDefibAED ? @" (DAE)" : @""];
    // ANDROID (25/11, richiesta dell'utente): attesa prima di SHOCK e contatto col paziente al momento della scarica
    double nowS = [self simNow]; noShockAt = 0.0;
    long long waited = (dReadyAt > 0 && nowS >= dReadyAt) ? (long long)SLLround(nowS - dReadyAt) : -1;
    BOOL touching = touchUntil > self.clock(); BOOL compressing = cpr;
    [self defibNote:[NSString stringWithFormat:@"SHOCK EROGATO  %ld J%@", (long)j, synced ? @" (SYNC)" : @""]];
    [self defibLog:[what stringByAppendingString:(padsMarginal ? [NSString stringWithFormat:@" — impedenza alta (~%d Ω): energia erogata, controllare le piastre", 150 + SFRandomNextInt(&random, 30)] : @"")] instructor:NO];   // ANDROID (AE-08)
    [self defibLog:[NSString stringWithFormat:@"Ritmo al momento dello shock: %@", SLRhythmName(rhythm)] instructor:YES];
    if (waited >= 0) [self defibLog:(dMode == SLDefibAED ? [NSString stringWithFormat:@"Scarica %ld: SHOCK premuto %lld s dopo l'invito del DAE", (long)dShocks, waited]
                                                         : [NSString stringWithFormat:@"Scarica %ld: SHOCK premuto %lld s dopo la carica completata", (long)dShocks, waited]) instructor:YES];
    if (touching || compressing) [self defibLog:[NSString stringWithFormat:@"ATTENZIONE: scarica %ld erogata con un operatore a contatto con il paziente%@", (long)dShocks,
                                                 compressing ? @" (compressioni in corso)" : @" (paziente toccato)"] instructor:NO];
    [self cprMetricsShock:j synced:synced];                 // ANDROID (funzioni 21/11): pause attorno alla scarica
    // ANDROID (funzioni 21/11): auto_advance -> si conserva il paziente di prima dell'esito per poterlo annullare
    BOOL autoOn = [self cfgBool:@"auto_advance"];
    NSDictionary *undo = autoOn ? [self exportPatient:self.clock()] : nil;
    NSString *rhythmBefore = rhythm;
    NSString *autoTxt = nil;
    NSDictionary *undoDecision = nil;

    // ANDROID (BugFix #18): scarica NON sincronizzata su un ritmo con polso = R su T -> FV, SEMPRE (salvo unsync_shock_vf = false)
    BOOL perfusing = [rhythm isEqualToString:SLRhythmSinus] || [rhythm isEqualToString:SLRhythmSinusTachycardia] || [rhythm isEqualToString:SLRhythmSinusBradycardia] ||
                     [rhythm isEqualToString:SLRhythmAtrialFibrillation] || [rhythm isEqualToString:SLRhythmVentricularTachyPulse] ||
                     [rhythm isEqualToString:SLRhythmSVT] || [rhythm isEqualToString:SLRhythmAtrialFlutter];   // 05/12
    // ANDROID (analisi 21/11, 1.5): la regola vale per le scariche MANUALI non sincronizzate
    BOOL aedShock = dMode == SLDefibAED;
    if (!synced && perfusing && [self cfgBool:@"unsync_shock_vf"] && !aedShock) {
        [self defibLog:@"Shock NON sincronizzato su ritmo con polso: R su T" instructor:YES];
        [self defibConvertTo:SLRhythmVentricularFib];
    } else if (SLEq(dCfg[@"outcome_mode"], @"instructor")) {
        BOOL cvR = [rhythm isEqualToString:SLRhythmAtrialFibrillation] || [rhythm isEqualToString:SLRhythmVentricularTachyPulse] ||
                   [rhythm isEqualToString:SLRhythmSVT] || [rhythm isEqualToString:SLRhythmAtrialFlutter];   // 05/12
        if (autoOn && synced && !aedShock && cvR && j >= [self cfg:@"cv_min_energy_j"]) {
            // ANDROID (funzioni 21/11): avanzamento automatico: cardioversione sincronizzata efficace -> cv_post_rhythm, annullabile 5 s
            undoDecision = @{ @"from": rhythm, @"shock": @(dShocks), @"energy_j": @(j), @"sync": @(synced) };
            [self defibLog:@"Avanzamento automatico: cardioversione efficace" instructor:YES];
            [self defibConvertTo:dCfg[@"cv_post_rhythm"]];
            autoTxt = [NSString stringWithFormat:@"Cardioversione efficace: %@", SLRhythmName(rhythm)];
        } else {
            // il ritmo resta quello pre-shock finché l'istruttore non sceglie l'esito (defib_outcome)
            dDecision = YES; dDecisionFrom = rhythm; dDecisionShock = dShocks; dDecisionEnergy = j; dDecisionSync = synced; dDecisionAt = [self simNow];
            [self defibLog:@"In attesa della decisione dell'istruttore" instructor:YES];
        }
    } else {
        if (![dEpisode isEqualToString:rhythm]) { dEpisode = rhythm; dEff = 0; cvEff = 0; }
        NSString *r = rhythm;
        BOOL defibRhythm = [r isEqualToString:SLRhythmVentricularFib] || [r isEqualToString:SLRhythmVentricularTachy] ||
                           (aedShock && [r isEqualToString:SLRhythmVentricularTachyPulse]) || [r isEqualToString:SLRhythmTorsades];   // ANDROID (1.5); 05/12
        BOOL cvRhythm = !defibRhythm && ([r isEqualToString:SLRhythmAtrialFibrillation] || [r isEqualToString:SLRhythmVentricularTachyPulse] ||
                                         [r isEqualToString:SLRhythmSVT] || [r isEqualToString:SLRhythmAtrialFlutter]);   // 05/12
        BOOL sinusLike = [r isEqualToString:SLRhythmSinus] || [r isEqualToString:SLRhythmSinusTachycardia] || [r isEqualToString:SLRhythmSinusBradycardia];
        BOOL rOnT = [self cfgBool:@"unsync_shock_vf"];
        NSArray *seq = [dCfg[@"outcome_sequence"] isKindOfClass:[NSArray class]] ? dCfg[@"outcome_sequence"] : nil;
        if (defibRhythm && seq.count > 0) {
            // ANDROID (funzioni 21/11): regia DAE: esito di ogni scarica efficace dalla sequenza (oltre la fine vale l'ultima voce)
            if (j >= [self cfg:@"min_energy_j"]) {
                id e = seq[MIN(seqIdx, (NSInteger)seq.count - 1)];
                seqIdx++;
                NSString *es = [e description];
                [self defibLog:[NSString stringWithFormat:@"Sequenza degli esiti %ld/%ld: %@", (long)MIN(seqIdx, (NSInteger)seq.count), (long)seq.count,
                                SLEq(e, @"stay") ? @"resta" : SLEq(e, @"convert") ? @"converte" : SLRhythmName(es)] instructor:YES];
                if (SLEq(e, @"convert")) [self defibConvertTo:dCfg[@"post_shock_rhythm"]];
                else if (!SLEq(e, @"stay")) [self defibConvertTo:e];
            } else [self defibLog:[NSString stringWithFormat:@"Nessuna conversione (energia sotto la soglia di %ld J)", (long)[self cfg:@"min_energy_j"]] instructor:YES];
        } else if (defibRhythm) {
            if (j >= [self cfg:@"min_energy_j"]) dEff++;
            NSInteger n = [self cfg:@"shocks_to_convert"];
            if (n > 0 && dEff >= n) [self defibConvertTo:dCfg[@"post_shock_rhythm"]];
            else [self defibLog:[NSString stringWithFormat:@"Nessuna conversione (shock efficaci %ld/%ld)", (long)dEff, (long)n] instructor:YES];
        } else if (cvRhythm) {
            if (!synced && rOnT && [r isEqualToString:SLRhythmAtrialFibrillation]) {
                [self defibLog:@"Shock NON sincronizzato su ritmo con polso: R su T" instructor:YES];
                [self defibConvertTo:SLRhythmVentricularFib];
            } else {
                if (j >= [self cfg:@"cv_min_energy_j"]) cvEff++;
                NSInteger n = [self cfg:@"cv_shocks_to_convert"];
                if (n > 0 && cvEff >= n) [self defibConvertTo:dCfg[@"cv_post_rhythm"]];
                else [self defibLog:[NSString stringWithFormat:@"Cardioversione senza effetto (%ld/%ld)", (long)cvEff, (long)n] instructor:YES];
            }
        } else if (sinusLike && !synced && rOnT && !aedShock) {
            [self defibLog:@"Shock NON sincronizzato su ritmo con polso: R su T" instructor:YES];
            [self defibConvertTo:SLRhythmVentricularFib];
        }
    }
    if (autoOn && autoTxt == nil && ![rhythm isEqualToString:rhythmBefore]) autoTxt = [NSString stringWithFormat:@"Dopo la scarica: %@", SLRhythmName(rhythm)];
    if (autoTxt != nil && undo != nil) [self autoActionSet:autoTxt undo:undo decision:undoDecision];
    if (synced && ![self cfgBool:@"sync_stays_on"]) dSync = NO;   // dopo lo shock torna asincrono (configurabile)
    // ANDROID (guasti 22/11): batteria simulata: una scarica in meno; finite quelle di battery_low passa a battery_replace
    NSString *battWarn = @"";
    if (![layout isEqualToString:@"generic_icu"] && ([self fx:@"battery_low"] || [self fx:@"battery_replace"]) && battShocks > 0) {
        battShocks--;
        if ([self fx:@"battery_low"] && battShocks <= 0) {
            [faults removeObject:@"battery_low"]; [faults addObject:@"battery_replace"]; battShocks = kBatteryReplaceShocks; battOnS = 0.0; battLastAt = 0.0;
            [self defibLog:[NSString stringWithFormat:@"Malfunzionamento simulato: la batteria passa a «%@»", SLDeviceFaultName(@"battery_replace")] instructor:YES];
            battWarn = [@" " stringByAppendingString:[self fVoice:@"battery_replace"]];
        }
    }
    if (dMode == SLDefibAED) {
        [self aedPhase:SLAedCPR say:@"Shock erogato. Iniziare subito la RCP."];   // ANDROID (audit 25/11): l'avviso batteria si dice dopo
        if (battWarn.length) { laterSay = [battWarn stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]; laterSayAt = [self simNow] + 4.0; }
    }
    [self cprMetricsCheck];
}

#pragma mark - ANDROID (funzioni 21/11) — avvio dello scenario, metriche RCP per il debriefing

// ANDROID (avvio scenario 22/11): avvio dello scenario (start_scenario). Da PRONTO o da terminato: orologio da 00:00
// e simulazione in corso (se era in pausa riprende, spostando i tempi clinici); da pausa: riprende e basta; in corso: niente.
- (void)startScenario {
    if (scenStarted && running && !scenEnded) return;
    BOOL fresh = !scenStarted || scenEnded;
    if (!running) { if (pausedAt > 0) [self shiftClinicalTimes:self.clock() - pausedAt]; pausedAt = 0.0; running = YES; }
    if (fresh) {
        scenAccum = 0.0;
        [trend clear]; [alarmGate clear];                             // ANDROID (IN-14): il trend conta dall'avvio
        // le metriche RCP del debriefing contano da qui (le prove fatte in PRONTO non entrano)
        cmArrest = 0.0; cmCpr = 0.0; cmShocks = [NSMutableArray new]; cmPending = nil; cmLastAt = [self simNow];
    }
    scenSince = self.clock();
    scenStarted = YES; scenEnded = NO;
    if (fresh) [self bumpScenarioStartSeq];
}

- (double)scenTimeNow { return scenAccum + ((running && scenSince > 0) ? MAX(0.0, self.clock() - scenSince) : 0.0); }

// accumula il tempo trascorso dall'ultima chiamata: in arresto e con compressioni in arresto. Va chiamata PRIMA di ogni cambiamento.
- (void)cprAccrue {
    double now = [self simNow];
    if (cmLastAt > 0) {
        double dt = now - cmLastAt;
        if (dt > 0 && dt < 21600 && ![self effectivePulse]) { cmArrest += dt; if (cpr) cmCpr += dt; }
    }
    cmLastAt = now;
}

- (void)cprMetricsShock:(NSInteger)j synced:(BOOL)synced {
    double now = [self simNow];
    if (cmPending) [self cprMetricsFinish:cmPending post:nil];      // nuova scarica prima della ripresa: pausa post non misurabile
    BOOL arrest = ![self effectivePulse];
    NSMutableDictionary *rec = [@{ @"n": @(dShocks), @"t": @((long long)floor([self scenTimeNow])), @"energy_j": @(j),
                                   @"pre_s": [NSNull null], @"post_s": [NSNull null], @"sync": @(synced), @"pulse": @((BOOL)!arrest) } mutableCopy];
    if (arrest) {
        if (cpr) { rec[@"pre_s"] = @0; rec[@"post_s"] = @0; }            // scarica a compressioni in corso
        else if (cprStoppedAt > 0) rec[@"pre_s"] = @(SLLround(MAX(0.0, now - cprStoppedAt)));
    }
    [cmShocks addObject:rec];
    while (cmShocks.count > 40) [cmShocks removeObjectAtIndex:0];
    cmShockAt = now;
    if (arrest && !cpr) cmPending = rec; else [self cprMetricsFinish:rec post:SLNum(rec[@"post_s"])];
}

- (void)cprMetricsFinish:(NSMutableDictionary *)rec post:(NSNumber *)post {
    rec[@"post_s"] = post ?: (id)[NSNull null];
    if (cmPending == rec) cmPending = nil;
    NSString *(^f)(id) = ^NSString *(id v) { NSNumber *n = SLNum(v); return n ? [NSString stringWithFormat:@"%lld s", n.longLongValue] : @"—"; };
    NSString *txt = SLIsTrue(rec[@"pulse"])
        ? [NSString stringWithFormat:@"Scarica %@: su ritmo con polso%@", rec[@"n"], SLIsTrue(rec[@"sync"]) ? @" (SYNC)" : @" (senza SYNC)"]
        : [NSString stringWithFormat:@"Scarica %@: pausa pre %@, post %@", rec[@"n"], f(rec[@"pre_s"]), f(post)];
    [self defibLog:txt instructor:YES];
}

// compressioni riprese dopo una scarica -> pausa post; polso tornato senza ripresa -> pausa post non misurabile
- (void)cprMetricsCheck {
    NSMutableDictionary *p = cmPending; if (!p) return;
    if (cpr) [self cprMetricsFinish:p post:@(SLLround(MAX(0.0, [self simNow] - cmShockAt)))];
    else if ([self effectivePulse]) [self cprMetricsFinish:p post:nil];
}

- (NSDictionary *)cprMetricsMap {
    double arrest = cmArrest, comp = cmCpr;
    double now = [self simNow];
    if (cmLastAt > 0 && now > cmLastAt && ![self effectivePulse]) { arrest += now - cmLastAt; if (cpr) comp += now - cmLastAt; }
    NSDictionary *last = cmShocks.lastObject;
    NSMutableArray *shocks = [NSMutableArray arrayWithCapacity:cmShocks.count];
    for (NSDictionary *s in cmShocks) [shocks addObject:[s copy]];
    return @{ @"ccf_percent": arrest >= 1 ? (id)@(SLLround(100.0 * comp / arrest)) : [NSNull null],
              @"arrest_s": @((long long)floor(arrest)), @"cpr_s": @((long long)floor(comp)),
              @"last_pre_shock_s": last ? last[@"pre_s"] : [NSNull null], @"last_post_shock_s": last ? last[@"post_s"] : [NSNull null],
              @"shocks": shocks };
}

#pragma mark - ANDROID (funzioni 21/11) — avanzamento automatico annullabile

- (void)autoActionSet:(NSString *)text undo:(NSDictionary *)undo decision:(NSDictionary *)decision {
    autoSeq++; autoText = text; autoUntil = self.clock() + kAutoActionWindow; autoUndo = undo; autoUndoDecision = decision;
    [self defibLog:[NSString stringWithFormat:@"Automatico: %@ (annullabile per %d s)", text, (int)kAutoActionWindow] instructor:YES];
}

- (BOOL)autoActionActive { return autoText != nil && self.clock() < autoUntil; }

// GENERIC ICU: il cassetto vede solo le piastre. Altri: anche gli elettrodi ECG del dispositivo (sync in II)
- (BOOL)defibEcgAvailable { return [self padsLive] || (![layout isEqualToString:@"generic_icu"] && [self ecgEff]); }
- (BOOL)altPacingRuleB {
    return NO;
}

- (void)defibSetMode:(SLDefibMode)m {
    if (m == dMode) return;
    [self defibDisarm:nil aedRecover:NO];
    if (dMode == SLDefibPacer && pRun) { pRun = NO; [self defibLog:@"Pacing interrotto (cambio modalità)" instructor:NO]; }
    SLDefibMode old = dMode;
    dMode = m; dNote = nil;
    if (old == SLDefibOff && m != SLDefibOff && dSession == 0.0) dSession = self.clock();
    NSArray *names = @[@"spento", @"DAE", @"manuale", @"pacer"];
    [self defibLog:[NSString stringWithFormat:@"Modalità: %@", names[m]] instructor:NO];
    if (m == SLDefibAED) {
        dSync = NO;
        // ANDROID (guasti 22/11): all'accensione dei DAE dedicati la voce dice prima i malfunzionamenti
        NSString *note = old == SLDefibOff ? [self faultPowerOnNote] : nil;
        NSString *intro = old == SLDefibOff ? [self faultPowerOnVoice] : nil;
        if ([self svcFault]) { [self aedPhase:SLAedPads say:intro ?: [self fVoice:@"svc"]]; faultSaidAt = [self simNow]; }
        else if ([self padsLive]) [self aedStartAnalysis:@"Analisi del ritmo in corso. Non toccare il paziente." prefix:intro];
        else [self aedPhase:SLAedPads say:intro ? [NSString stringWithFormat:@"%@ %@", intro, [self padsMissingVoice]] : [self padsMissingVoice]];
        if (note != nil) [self defibNote:note];
    }
    if (m == SLDefibOff) { dSync = NO; dVoice = nil; }
}

// ANDROID (funzioni 21/11): chiamata quando cambia padsLive() (piastre sul paziente o, con cable = YES, il cavo)
- (void)defibPadsChanged { [self defibPadsChanged:NO]; }
- (void)defibPadsChanged:(BOOL)cable {
    if ([self padsLive]) {
        [self defibLog:cable ? @"Cavo delle piastre collegato" : @"Piastre applicate" instructor:NO];
        if (dMode == SLDefibAED && aedPhase == SLAedPads) [self aedStartAnalysis:@"Analisi del ritmo in corso. Non toccare il paziente."];
    } else {
        [self defibLog:cable ? @"Cavo delle piastre scollegato" : @"Piastre staccate" instructor:NO];
        if (!cable) padsPoor = NO;                       // ANDROID (A8): riapplicate, le piastre fanno di nuovo buon contatto
        [self defibDisarm:nil aedRecover:NO];
        if (pRun) { pRun = NO; [self defibNote:cable ? @"CAVO SCOLLEGATO: PACING INTERROTTO" : @"PIASTRE STACCATE: PACING INTERROTTO"]; }
        if (dMode == SLDefibAED) [self aedPhase:SLAedPads say:cable ? @"Collegare il cavo delle piastre." : @"Controllare le piastre."];
    }
}

/** ANDROID (21/11): consiglio sulla RCP @[testo a schermo, voce] o nil se le compressioni sono buone; prima la profondità.
 *  Con placche pediatriche o in modalità bambino nessun consiglio correttivo. */
- (NSArray<NSString *> *)cprFeedback {
    if ([self pedEff]) return nil;
    if ([self dQ] == 1) return @[@"SPINGERE PIÙ FORTE", @"Spingere più forte."];
    if ([self dQ] == 2) return @[@"SPINGERE MENO A FONDO", @"Spingere meno a fondo."];
    if (cprRateQ == 1) return @[@"SPINGERE PIÙ VELOCEMENTE", @"Spingere più velocemente."];
    if (cprRateQ == 2) return @[@"SPINGERE PIÙ LENTAMENTE", @"Spingere più lentamente."];
    return nil;
}

- (void)defibTickAt:(double)now {
    BOOL changed = NO;
    if ([self aedCancelIfRhythmChanged]) changed = YES;   // ANDROID (analisi 21/11, 1.4)
    if (dCharge == SLChargeCharging && now - dChargeStart >= dChargeDur && [self fx:@"charge_fault"]) {
        // ANDROID (guasti 22/11): errore interno di carica: la carica non va a buon fine, «Scarica non erogata»
        dCharge = SLChargeNone; dChargedEnergy = 0; dSyncPending = NO; changed = YES;
        [self defibNote:[self fScreen:@"no_shock_internal"]]; [self defibLog:@"Scarica non erogata: errore interno (malfunzionamento simulato)" instructor:NO];
        if (dMode == SLDefibAED) [self aedPhase:SLAedCPR say:[self fVoice:@"no_shock_internal"]];
    }
    if (dCharge == SLChargeCharging && now - dChargeStart >= dChargeDur) {
        dCharge = SLChargeReady; dReadyAt = now; changed = YES;
        if (dMode == SLDefibAED) [self aedPhase:SLAedReady say:@"Allontanarsi dal paziente. Premere ora il pulsante di scarica."];
    }
    // ANDROID (guasti 22/11): unità guasta: niente terapia (carica tolta, pacing fermo); in DAE resta ferma e lo ripete
    if ([self svcFault]) {
        if (dCharge != SLChargeNone || dSyncPending) { [self defibDisarm:[self fScreen:@"svc"] aedRecover:NO]; changed = YES; }
        if (pRun) { pRun = NO; pPaused = NO; [self defibNote:[self fScreen:@"svc"]]; changed = YES; }
        if (dMode == SLDefibAED) {
            if (aedPhase != SLAedPads) { aedPhase = SLAedPads; aedAwait = NO; aedMotion = NO; changed = YES; }
            aedPhaseStart = now;
            if (now - faultSaidAt >= kFaultVoiceRepeatS) { [self aedSay:[self fVoice:@"svc"]]; faultSaidAt = now; changed = YES; }
        }
    }
    SLLayoutTiming *tm = [self timing];               // ANDROID (funzioni 21/11): tempi del layout (tabella unica)
    if (dCharge == SLChargeReady) {
        double limit = dMode == SLDefibAED ? tm.aedReadyTimeoutS : tm.manualReadyTimeoutS;
        if (now - dReadyAt >= limit) {
            [self defibDisarm:@"SCARICA INTERNA: shock non erogato" aedRecover:NO];
            if (dMode == SLDefibAED) [self aedPhase:SLAedCPR say:@"Shock non erogato. Iniziare la RCP."];
            changed = YES;
        }
    }
    BOOL moving = motion != 0 || touchUntil > now || vehicle;   // ANDROID (21/11): anche l'ambulanza in movimento
    // ANDROID (21/11, device_realism): alcuni dispositivi sentono il movimento solo durante l'analisi: la carica non si annulla
    BOOL motionStopsCharge = !([self realism] && tm.realMotionMaxDelayS > 0);
    if (dMode == SLDefibAED && aedPhase == SLAedCharging && (cpr || (moving && motionStopsCharge))) {
        // ANDROID (21/11, regola dell'utente): durante l'ANALISI e la CARICA, compressioni, tocco o movimento interrompono
        [self defibDisarm:nil aedRecover:NO];
        [self defibLog:cpr ? @"DAE: carica annullata (movimento: RCP ripresa)" : @"DAE: carica annullata (movimento del paziente)" instructor:NO];
        [self aedPhase:SLAedAnalyzing say:cpr ? @"Movimento rilevato. Sospendere la RCP." : @"Movimento rilevato. Fermare il movimento."];
        aedMotion = YES; aedMotionSaidAt = now; aedMotionSince = now; changed = YES;
    }
    if (dMode == SLDefibAED) {
        double el = now - aedPhaseStart;
        // ANDROID (25/11): senza placche il DAE ripete l'invito ad applicarle ogni 15 s
        if (aedPhase == SLAedPads && ![self padsLive] && ![self svcFault] && now - aedPhaseStart >= kPadsRepeatS) {
            [self aedSay:[self padsMissingVoice]]; aedPhaseStart = now; changed = YES;
        }
        if (aedPhase == SLAedAnalyzing && [self svcFault]) {
            // (non succede: con il guasto il DAE resta in SLAedPads)
        } else if (aedPhase == SLAedAnalyzing) {
            if ([self padsDamaged]) {
                if (now - faultSaidAt >= tm.padsPoorRepeatS) { [self aedSay:[self fVoice:@"pads_damaged"]]; faultSaidAt = now; changed = YES; }
                aedPhaseStart = now;
            } else if ([self padsLive] && padsPoor) {          // ANDROID (A8): contatto scarso
                if (now - padsPoorSaidAt >= tm.padsPoorRepeatS) { [self aedSay:@"Controllare le piastre."]; padsPoorSaidAt = now; changed = YES; }
                aedPhaseStart = now;
            } else if (aedAwait) {                             // ANDROID (21/11, device_realism): aspetta il tasto ANALIZZA
                if (tm.realAnalyzeRepeatS > 0 && now - aedAwaitSaidAt >= tm.realAnalyzeRepeatS) {
                    [self aedSay:@"Premere ANALIZZA."]; aedAwaitSaidAt = now; changed = YES;
                }
                aedPhaseStart = now;
            } else if (now < aedGraceUntil && (cpr || moving)) {
                aedPhaseStart = now;                           // ANDROID (25/11): si sta ancora dicendo di sospendere la RCP
            } else if (cpr) {                                  // compressioni durante l'analisi: artefatto da movimento
                if (!aedMotion) { [self aedSay:@"Movimento rilevato. Sospendere la RCP."]; aedMotion = YES; aedMotionSaidAt = now; aedMotionSince = now; changed = YES; }
                aedPhaseStart = now;
            } else if (moving && !aedMotionOverride) {        // paziente che si muove / viene toccato / mezzo in moto
                if (!aedMotion) { [self defibLog:@"DAE: analisi interrotta (movimento)" instructor:NO]; aedMotionSince = now; }
                if ([self realism] && tm.realMotionMaxDelayS > 0 && aedMotion && now - aedMotionSince >= tm.realMotionMaxDelayS) {
                    // ANDROID (21/11, device_realism): il movimento ritarda l'analisi al massimo di 10 s, poi procede
                    aedMotionOverride = YES; aedMotion = NO; aedPhaseStart = now;
                    [self defibLog:@"DAE: analisi eseguita nonostante il movimento (ritardo massimo)" instructor:NO];
                    [self aedSay:@"Analisi del ritmo in corso. Non toccare il paziente."]; changed = YES;
                } else {
                    if (!aedMotion || now - aedMotionSaidAt >= tm.motionRepeatS) {
                        [self aedSay:@"Movimento rilevato. Fermare il movimento."]; aedMotionSaidAt = now; changed = YES;
                    }
                    aedMotion = YES; aedPhaseStart = now;   // l'analisi riparte da capo quando il paziente è fermo
                }
            } else if (aedMotion) {
                aedMotion = NO; aedPhaseStart = now;
                [self aedSay:@"Analisi del ritmo in corso. Non toccare il paziente."]; changed = YES;
            } else if (el >= tm.analysisS) {
                BOOL shockable = [self aedShockable];   // il DAE non sente il polso (TV >= 150 consigliata)
                aedAdvised = shockable;
                [self defibLog:shockable ? @"DAE: shock consigliato" : @"DAE: shock non consigliato" instructor:NO];
                if (shockable && [self battNoCharge]) {
                    // ANDROID (guasti 22/11): batteria simulata finita: la carica non riesce, si continua la RCP
                    [self defibNote:[self fScreen:@"no_shock_battery"]]; [self defibLog:@"Scarica non erogata: batteria (malfunzionamento simulato)" instructor:NO];
                    [self aedPhase:SLAedCPR say:[self fVoice:@"no_shock_battery"]];
                } else if (shockable) {
                    [self aedPhase:SLAedCharging say:@"Shock consigliato. Carica in corso. Allontanarsi dal paziente."];
                    [self defibStartChargeEnergy:[self aedEnergyEff]];      // ANDROID (21/11): pediatrica con placche ped./bambino
                } else {
                    [self aedPhase:SLAedCPR say:@"Shock non consigliato. Iniziare subito la RCP."];
                    noShockAt = cpr ? 0.0 : now;
                }
                changed = YES;
            }
        } else if (aedPhase == SLAedCPR && cpr && el < [self cfg:@"aed_cpr_s"]) {
            // ANDROID (21/11): feedback sulla RCP: un consiglio ogni 10 s finché serve, «Compressioni efficaci» una volta
            NSArray *fb = [self cprFeedback];
            if (fb != nil && now - cprFbAt >= tm.cprFeedbackRepeatS) { [self aedSay:fb[1]]; cprFbAt = now; cprFbBad = YES; changed = YES; }
            else if (fb == nil && cprFbBad) { [self aedSay:@"Compressioni efficaci."]; cprFbBad = NO; cprFbAt = now; changed = YES; }
        } else if (aedPhase == SLAedCPR && el >= [self cfg:@"aed_cpr_s"]) {
            [self aedStartAnalysis:@"Sospendere la RCP. Analisi del ritmo in corso. Non toccare il paziente."];
            changed = YES;
        }
    }
    if (dNote != nil && now - dNoteAt > 5) { dNote = nil; changed = YES; }
    if (laterSay != nil && now >= laterSayAt) { if (dMode == SLDefibAED) [self aedSay:laterSay]; laterSay = nil; changed = YES; }
    if (dDecision && dDecisionAt > 0 && now - dDecisionAt >= kDecisionTimeoutS) {   // ANDROID (25/11): nessuna scelta in 10 s
        [self defibLog:[NSString stringWithFormat:@"Esito: nessuna scelta in 10 s, resta in %@", SLRhythmName(rhythm)] instructor:YES];
        dDecision = NO; dDecisionFrom = nil; changed = YES;
    }
    if ([self d3LeadsOffCheck]) changed = YES;
    if (autoText != nil && self.clock() >= autoUntil) { autoText = nil; autoUndo = nil; autoUndoDecision = nil; changed = YES; }
    if (changed) revision++;
}

// elettrodi ECG staccati durante il pacing demand -> pacing arrestato (vale anche in pausa)
- (BOOL)d3LeadsOffCheck {
    BOOL rule = [self altPacingRuleB];
    if (rule && dMode == SLDefibPacer && pRun && pDemand && ![self ecgEff]) {
        pRun = NO; pPaused = NO;
        [self defibNote:@"PACING ARRESTATO: DERIVAZIONI ECG SCOLLEGATE"];
        [self defibLog:@"Pacing arrestato: derivazioni ECG scollegate" instructor:NO];
        return YES;
    }
    return NO;
}

// Defibrillatore: shock sincronizzato in attesa -> la UI segnala ogni onda R rilevata dall'ECG
- (void)defibRWaveAt:(NSTimeInterval)t {
    @synchronized(self) {
        if (dSyncPending && dCharge == SLChargeReady && t >= dSyncSince) { [self cprAccrue]; [self defibDeliverSynced:YES]; revision++; }
    }
}

// Testo del display per la modalità corrente
- (NSString *)defibMessageAt:(double)now {
    if (dNote) return dNote;
    if (dMode != SLDefibOff && [self svcFault]) return [self fScreen:@"svc"];    // ANDROID (guasti 22/11): unità guasta
    switch (dMode) {
        case SLDefibOff: return @"Defibrillatore spento: scegliere DAE, MANUALE o PACER";
        case SLDefibAED:
            switch (aedPhase) {
                case SLAedPads: return (padsOn && !padsCable) ? @"COLLEGARE IL CAVO DELLE PIASTRE" : [self pedEff] ? @"APPLICARE LE PIASTRE PEDIATRICHE" : @"APPLICARE LE PIASTRE";
                case SLAedAnalyzing:
                    if ([self padsDamaged]) return [self fScreen:@"pads_damaged"];
                    if ([self padsLive] && padsPoor) return @"CONTROLLARE LE PIASTRE";
                    if (aedAwait) return @"PREMERE ANALIZZA";
                    if (aedMotion) return cpr ? @"MOVIMENTO RILEVATO — SOSPENDERE LA RCP" : @"MOVIMENTO RILEVATO — FERMARE IL MOVIMENTO";
                    return @"ANALISI IN CORSO — NON TOCCARE IL PAZIENTE";
                case SLAedCharging: return @"SHOCK CONSIGLIATO — CARICA IN CORSO";
                case SLAedReady: return @"ALLONTANARSI — PREMERE SHOCK";
                // ANDROID (BugFix 23/11, RCP solo se avviata): «RCP IN CORSO» (e i consigli) solo con le compressioni avviate
                case SLAedCPR: return cpr ? ([self cprFeedback].firstObject ?: @"RCP IN CORSO") : @"INIZIARE LA RCP";
            }
            return @"";
        case SLDefibManual:
            if (!padsOn) return @"COLLEGARE LE PIASTRE";
            if (!padsCable) return @"COLLEGARE IL CAVO DELLE PIASTRE";                         // ANDROID (21/11)
            // ANDROID (A8; 21/11: da carico il messaggio resta visibile, in alternanza ogni 2 s con quello della carica)
            if (padsPoor && (dCharge == SLChargeNone || ((long long)floor(now / 2.0)) % 2LL == 0LL)) return @"CONTATTO PIASTRE SCARSO — CONTROLLARE LE PIASTRE";
            if (dSyncPending) return @"SYNC: SHOCK IN ATTESA DELL'ONDA R…";
            if (dCharge == SLChargeCharging) return [NSString stringWithFormat:@"CARICA IN CORSO  %ld J", (long)dChargedEnergy];
            if (dCharge == SLChargeReady) return [NSString stringWithFormat:@"%ld J PRONTI — PREMERE SHOCK", (long)dChargedEnergy];
            return [NSString stringWithFormat:@"MANUALE%@ — ENERGIA %ld J", dSync ? @" SYNC" : @"", (long)dEnergy];
        case SLDefibPacer: {
            if (!padsOn) return @"COLLEGARE LE PIASTRE";
            if (!padsCable) return @"COLLEGARE IL CAVO DELLE PIASTRE";                         // ANDROID (21/11)
            if (!pRun) return @"PACER PRONTO — premere AVVIA PACING";
            BOOL act = [self pacingActive].active;
            // ANDROID (AE-05): in PAUSA il messaggio della pausa
            if (pPaused) return [NSString stringWithFormat:@"PAUSA: STIMOLAZIONE AL 25%% (%ld ppm)", (long)[self paceEffRate]];
            if (padsPoor) return @"CONTATTO PIASTRE SCARSO — CONTROLLARE LE PIASTRE";     // ANDROID (AE-01): nessuna cattura
            if (!act) return [NSString stringWithFormat:@"DEMAND INIBITO: FC propria %ld ≥ %ld ppm — alzare la frequenza o passare a FISSO", (long)hr, (long)pRate];
            if (pDemand && ![self paceDemandEff]) return @"ELETTRODI ECG SCOLLEGATI — STIMOLAZIONE NON-DEMAND";
            return [NSString stringWithFormat:@"PACING %@ IN CORSO  %ld ppm · %ld mA%@", pDemand ? @"DEMAND" : @"FISSO", (long)pRate, (long)pOut, pOut == 0 ? @" — AUMENTARE LA CORRENTE" : @""];
        }
    }
    return @"";
}

- (SLDefibInfo *)defibInfoAt:(double)now {
    SLDefibInfo *d = [SLDefibInfo new];
    d.mode = dMode; d.padsConnected = [self padsLive];   // ANDROID (21/11): piastre applicate E cavo collegato
    d.padsCable = padsCable; d.padsApplied = padsOn; d.padsPediatric = padsPed; d.aedChildMode = aedChild;
    d.aedEffectiveEnergy = [self aedEnergyEff]; d.aedAwaitingAnalyze = dMode == SLDefibAED && aedPhase == SLAedAnalyzing && aedAwait;
    d.syncMarkers = dMode == SLDefibManual && dSync && [self defibEcgAvailable] && ![rhythm isEqualToString:SLRhythmVentricularFib] && ![rhythm isEqualToString:SLRhythmAsystole];
    d.energy = dMode == SLDefibAED ? [self cfg:@"aed_energy_j"] : dEnergy;
    d.charge = dCharge; d.chargedEnergy = dChargedEnergy;
    d.chargeProgress = dCharge == SLChargeCharging ? MIN(1.0, (now - dChargeStart) / MAX(0.1, dChargeDur)) : (dCharge == SLChargeReady ? 1.0 : 0.0);
    d.sync = dSync; d.syncPending = dSyncPending; d.syncPendingSince = dSyncSince + [self pauseLag];   // ANDROID (1.1)
    d.aedPhase = aedPhase; d.aedShockAdvised = aedAdvised;
    double len = aedPhase == SLAedCPR ? (double)[self cfg:@"aed_cpr_s"] : ((aedPhase == SLAedAnalyzing && !aedAwait) ? [self timing].analysisS : 0.0);
    d.aedRemaining = len > 0 ? (NSInteger)ceil(MAX(0.0, aedPhaseStart + len - now)) : 0;
    d.message = [self defibMessageAt:now];
    d.voicePrompt = dVoice; d.promptSeq = dPromptSeq;
    d.chargeRefusedSeq = dChargeRefused;
    d.shockCount = dShocks; d.lastShockAt = dLastShock; d.lastShockEnergy = dLastEnergy; d.lastShockSynced = dLastSync;
    d.sessionStart = dSession;
    d.paceRate = [self paceEffRate]; d.paceSetRate = pRate; d.pacePaused = pPaused;
    d.paceOutput = pOut; d.paceDemand = pDemand; d.paceRunning = pRun;
    d.paceLeadsOff = dMode == SLDefibPacer && pRun && pDemand && [self demandFallbackRule] && ![self ecgEff];
    SLPacing p = [self pacingActive];
    d.paceActive = p.active; d.paceCapture = p.capture; d.paceMechanical = p.mechanical; d.paceFalseCapture = p.falseCapture;
    d.voiceEnabled = [self cfgBool:@"voice_prompts"];
    d.events = [dEvents copy];
    return d;
}

static NSString *SLPadsHint(BOOL padsOn) { return padsOn ? @"COLLEGARE IL CAVO DELLE PIASTRE" : @"COLLEGARE LE PIASTRE"; }

// Comandi del defibrillatore. Ritorna YES se il comando è suo (handled); SLFail se invalido.
- (BOOL)defibCommand:(NSString *)name value:(id)value {
    if (value == [NSNull null]) value = nil;
    if ([name isEqualToString:@"defib_mode"]) {
        NSArray *modes = @[@"off", @"aed", @"manual", @"pacer"];
        if (![value isKindOfClass:[NSString class]] || ![modes containsObject:value]) SLFail(@"defib_mode: allowed off, aed, manual, pacer");
        // ANDROID (guasti 22/11): batteria simulata esaurita: il dispositivo non si accende
        if (!SLEq(value, @"off") && powerBlocked && dMode == SLDefibOff) SLFail(@"defib_mode: battery depleted (simulated fault)");
        [self defibSetMode:(SLDefibMode)[modes indexOfObject:value]];
    } else if ([name isEqualToString:@"defib_energy"]) {
        NSInteger v = SLIntValue(value, 1, 360, @"energy_j");
        if (![[SimulationState defibEnergies] containsObject:@(v)]) SLFail(@"energy_j: not a selectable energy");
        if (v > SLMaxEnergy(layout)) SLFail([NSString stringWithFormat:@"energy_j: above the maximum of this device (%ld J)", (long)SLMaxEnergy(layout)]);   // ANDROID (AE-06)
        if (dMode == SLDefibAED) SLFail(@"defib_energy: not available in AED mode");
        if (v != dEnergy) {
            dEnergy = v;
            if (dCharge != SLChargeNone) [self defibDisarm:@"ENERGIA CAMBIATA: CARICA ANNULLATA"];
        }
    } else if ([name isEqualToString:@"defib_charge"]) {
        if (dMode != SLDefibManual) SLFail(@"defib_charge: manual mode only");
        if (![self padsLive]) { dChargeRefused++; [self defibNote:SLPadsHint(padsOn)]; SLFail(@"defib_charge: pads not connected"); }
        if (dCharge != SLChargeNone) return YES;          // già in carica o carico: nessuna nuova carica
        // ANDROID (guasti 22/11): unità guasta / batteria simulata finita: la carica non parte
        if ([self svcFault]) { [self defibNote:[self fScreen:@"svc"]]; [self defibLog:@"Carica non eseguita: dispositivo guasto (malfunzionamento simulato)" instructor:NO]; SLFail(@"defib_charge: device fault (simulated)"); }
        if ([self battNoCharge]) { [self defibNote:[self fScreen:@"no_shock_battery"]]; [self defibLog:@"Scarica non erogata: batteria (malfunzionamento simulato)" instructor:NO]; SLFail(@"defib_charge: battery too low (simulated fault)"); }
        [self defibStartChargeEnergy:dEnergy];
        [self defibLog:[NSString stringWithFormat:@"Carica %ld J%@", (long)dEnergy, dSync ? @" (SYNC)" : @""] instructor:NO];
    } else if ([name isEqualToString:@"defib_disarm"]) {
        [self defibDisarm:@"CARICA ANNULLATA"];
    } else if ([name isEqualToString:@"defib_shock_release"]) {
        // ANDROID (difetti clinici 22/11, AE-09): in SYNC lo SHOCK va TENUTO premuto fino all'onda R
        if (dSyncPending) {
            dSyncPending = NO;
            [self defibNote:@"SYNC: TASTO RILASCIATO PRIMA DELL'ONDA R — SHOCK NON EROGATO"];
            [self defibLog:@"SYNC: SHOCK rilasciato prima dell'onda R, scarica non erogata" instructor:NO];
        }
    } else if ([name isEqualToString:@"defib_shock"]) {
        if (dCharge != SLChargeReady) SLFail(@"defib_shock: not charged");
        if (![self padsLive]) { [self defibDisarm:SLPadsHint(padsOn)]; SLFail(@"defib_shock: pads not connected"); }
        // ANDROID (analisi 21/11, 1.4): il DAE ricontrolla il ritmo prima di erogare
        if ([self aedCancelIfRhythmChanged]) { revision++; SLFail(@"defib_shock: rhythm changed, shock cancelled"); }
        // ANDROID (analisi 21/11, 1.11 / guasti 22/11): impedenza alta, tasto bloccato, piastre danneggiate: la scarica non parte
        if ([self fx:@"shock_button_stuck"]) {
            [self defibNote:[self fScreen:@"shock_stuck"]]; [self defibLog:@"Tasto di scarica bloccato: scarica non erogata (malfunzionamento simulato)" instructor:NO];
            if (dMode == SLDefibAED) [self aedSay:[self fVoice:@"shock_stuck"]];
            revision++; SLFail(@"defib_shock: shock button stuck (simulated fault)");
        }
        if ([self padsDamaged]) {
            [self defibNote:@"PIASTRE DANNEGGIATE — SHOCK NON EROGATO"]; [self defibLog:@"Piastre danneggiate: shock non erogato (malfunzionamento simulato)" instructor:NO];
            if (dMode == SLDefibAED) [self aedSay:[self fVoice:@"pads_damaged"]];
            revision++; SLFail(@"defib_shock: pads damaged (simulated fault), shock not delivered");
        }
        if (padsPoor) {
            [self defibNote:@"IMPEDENZA ALTA — SHOCK NON EROGATO. CONTROLLARE LE PIASTRE"];
            [self defibLog:@"Impedenza alta: shock non erogato" instructor:NO];
            if (dMode == SLDefibAED) [self aedSay:@"Impedenza alta. Scarica non erogata. Controllare le piastre."];
            revision++; SLFail(@"defib_shock: high impedance (poor pads contact), shock not delivered");
        }
        if (dMode == SLDefibManual && dSync) {
            if (![self defibEcgAvailable]) { [self defibNote:@"SYNC: NESSUN ECG DALLE PIASTRE"]; SLFail(@"defib_shock: sync needs pads ECG"); }
            dSyncPending = YES; dSyncSince = [self simNow];     // si eroga alla prossima onda R (defibRWaveAt)
        } else {
            [self defibDeliverSynced:NO];
        }
    } else if ([name isEqualToString:@"defib_sync"]) {
        BOOL b = SLBoolValue(value, @"sync");
        if (dMode != SLDefibManual) SLFail(@"defib_sync: manual mode only");
        if (b != dSync) { dSync = b; dSyncPending = NO; [self defibLog:b ? @"SYNC attivato" : @"SYNC disattivato" instructor:NO]; }
    } else if ([name isEqualToString:@"defib_analyze"]) {
        if (dMode != SLDefibAED) SLFail(@"defib_analyze: AED mode only");
        if (aedPhase == SLAedCharging || aedPhase == SLAedReady) return YES;
        if ([self svcFault]) { [self aedSay:[self fVoice:@"svc"]]; SLFail(@"defib_analyze: device fault (simulated)"); }   // ANDROID (guasti 22/11)
        if (![self padsLive]) [self aedPhase:SLAedPads say:[self padsMissingVoice]];
        else if ([self padsDamaged]) { [self aedPhase:SLAedAnalyzing say:[self fVoice:@"pads_damaged"]]; faultSaidAt = [self simNow]; }
        else {   // ANDROID (audit 25/11): anche da ANALIZZA prima l'invito, poi il controllo del movimento
            [self aedPhase:SLAedAnalyzing say:cpr ? @"Sospendere la RCP. Analisi del ritmo in corso. Non toccare il paziente." : @"Analisi del ritmo in corso. Non toccare il paziente."];
            aedGraceUntil = [self simNow] + kAedStopGraceS;
        }
    } else if ([name isEqualToString:@"defib_aed_cpr"]) {
        // DAE: "Pausa per RCP": toglie la carica e passa alla RCP
        if (dMode != SLDefibAED) SLFail(@"defib_aed_cpr: AED mode only");
        [self defibDisarm:nil aedRecover:NO];
        [self aedPhase:SLAedCPR say:@"Pausa. Se necessario, iniziare la RCP."];
    } else if ([name isEqualToString:@"defib_pacer"]) {
        // {"rate":70,"output_ma":60,"demand":true,"running":true} (anche parziale)
        if (![value isKindOfClass:[NSDictionary class]] || [value count] == 0) SLFail(@"defib_pacer: value must be an object");
        NSDictionary *v = value;
        NSInteger rate = pRate, outv = pOut;
        BOOL demand = pDemand, run = pRun, paused = pPaused;
        if (v[@"rate"]) rate = SLIntValue(v[@"rate"], 30, 210, @"rate");
        if (v[@"output_ma"]) outv = SLIntValue(v[@"output_ma"], 0, 200, @"output_ma");
        NSInteger lo, hi; SLPacerRateRange(layout, &lo, &hi);
        rate = MAX(lo, MIN(hi, rate));   // ANDROID (AE-06)
        outv = MIN(SLPacerMaxMa(layout), outv);
        if (v[@"demand"]) demand = SLBoolValue(v[@"demand"], @"demand");
        if (v[@"running"]) run = SLBoolValue(v[@"running"], @"running");
        if (v[@"paused"]) paused = SLBoolValue(v[@"paused"], @"paused");
        if (run && dMode != SLDefibPacer) SLFail(@"defib_pacer: pacer mode only");
        if (run && ![self padsLive]) { [self defibNote:SLPadsHint(padsOn)]; SLFail(@"defib_pacer: pads not connected"); }
        if (run && [self svcFault]) { [self defibNote:[self fScreen:@"svc"]]; SLFail(@"defib_pacer: device fault (simulated)"); }   // ANDROID (guasti 22/11)
        // in demand il pacing non parte senza gli elettrodi ECG (regola di alcuni dispositivi)
        if (run && !pRun && [self altPacingRuleB] && demand && ![self ecgEff]) {
            [self defibNote:@"DERIVAZIONI ECG SCOLLEGATE: PACING NON AVVIATO"]; SLFail(@"defib_pacer: demand pacing needs ECG leads");
        }
        if (run != pRun) [self defibLog:run ? [NSString stringWithFormat:@"Pacing avviato %ld ppm %ld mA %@", (long)rate, (long)outv, demand ? @"demand" : @"fisso"] : @"Pacing fermato" instructor:NO];
        else if (run && (rate != pRate || outv != pOut)) [self defibLog:[NSString stringWithFormat:@"Pacing %ld ppm %ld mA", (long)rate, (long)outv] instructor:NO];
        pRate = rate; pOut = outv; pDemand = demand; pRun = run; pPaused = run && paused;
    } else if ([name isEqualToString:@"set_pads_type"]) {
        // ANDROID (funzioni 21/11): "adult" (di serie) | "pediatric": placche pediatriche -> il DAE usa aed_ped_energy_j
        if (!SLEq(value, @"adult") && !SLEq(value, @"pediatric")) SLFail(@"set_pads_type: adult or pediatric");
        BOOL ped = SLEq(value, @"pediatric");
        if (ped != padsPed) {
            padsPed = ped;
            if (dCharge != SLChargeNone && dMode == SLDefibAED) [self defibDisarm:@"PIASTRE CAMBIATE: CARICA ANNULLATA"];
            [self defibLog:ped ? [NSString stringWithFormat:@"Placche pediatriche (DAE %ld J)", (long)[self cfg:@"aed_ped_energy_j"]] : @"Placche per adulti" instructor:NO];
        }
    } else if ([name isEqualToString:@"set_aed_child_mode"]) {
        // ANDROID (funzioni 21/11): modalità bambino del DAE (tasto pediatrico): energia pediatrica, niente consigli RCP
        BOOL b = SLBoolValue(value, @"aed_child_mode");
        if (b != aedChild) {
            aedChild = b;
            if (dCharge != SLChargeNone && dMode == SLDefibAED) [self defibDisarm:@"MODALITÀ CAMBIATA: CARICA ANNULLATA"];
            [self defibLog:b ? @"DAE: modalità bambino" : @"DAE: modalità adulto" instructor:NO];
        }
    } else if ([name isEqualToString:@"set_pads_cable"]) {
        // ANDROID (funzioni 21/11): "connected" (di serie) | "disconnected": cavo delle piastre staccato dal dispositivo.
        // Vale anche a dispositivo spento (nessun controllo dell'accensione, come il Kotlin).
        if (!SLEq(value, @"connected") && !SLEq(value, @"disconnected")) SLFail(@"set_pads_cable: connected or disconnected");
        BOOL on = SLEq(value, @"connected");
        if (on != padsCable) {
            BOOL was = [self padsLive];
            padsCable = on;
            if (was != [self padsLive]) [self defibPadsChanged:YES];
            else [self defibLog:on ? @"Cavo delle piastre collegato" : @"Cavo delle piastre scollegato" instructor:NO];
        }
    } else if ([name isEqualToString:@"defib_event"]) {
        // tasto EVENT: segna un evento nel registro (testo opzionale)
        NSString *t = ([value isKindOfClass:[NSString class]] && [value length] > 0) ? [value substringToIndex:MIN([value length], (NSUInteger)60)] : @"Evento marcato";
        if (dSession == 0.0) dSession = self.clock();
        [self defibLog:t instructor:NO];
        [self drugFromDeviceEvent:t];   // 05/12 farmaci: evento farmaco del dispositivo = somministrazione (doppioni contati una volta)
    } else if ([name isEqualToString:@"defib_outcome"]) {
        // esito dell'ultimo shock: "stay" (resta nel ritmo pre-shock) oppure un ritmo
        if (![value isKindOfClass:[NSString class]] || !(SLEq(value, @"stay") || [[SimulationState supportedRhythms] containsObject:value]))
            SLFail(@"defib_outcome: value must be \"stay\" or a rhythm");
        // ANDROID (fix analisi 22/11, BUG-09): un esito vale solo per una scarica in attesa di decisione
        if (!dDecision) SLFail(@"defib_outcome: no shock awaiting a decision");
        // ANDROID (fix analisi 22/11, terzo giro): con "shock" l'esito vale solo per quella scarica
        id sh = cmdOutcomeShock;
        if (sh != nil && sh != [NSNull null]) {
            NSNumber *nn = SLNum(sh); if (!nn) SLFail(@"defib_outcome: shock must be a number");
            double n = nn.doubleValue;
            if (n != (double)dDecisionShock) {
                NSString *ns = n == floor(n) ? [NSString stringWithFormat:@"%lld", (long long)n] : [NSString stringWithFormat:@"%@", @(n)];
                SLFail([NSString stringWithFormat:@"defib_outcome: shock %@ is not the one awaiting a decision (%ld)", ns, (long)dDecisionShock]);
            }
        }
        if (SLEq(value, @"stay")) [self defibLog:[NSString stringWithFormat:@"Esito: resta in %@", SLRhythmName(rhythm)] instructor:YES];
        else [self defibConvertTo:value];
        dDecision = NO; dDecisionFrom = nil;
    } else if ([name isEqualToString:@"set_defib_config"]) {
        if (![value isKindOfClass:[NSDictionary class]] || [value count] == 0) SLFail(@"set_defib_config: value must be an object");
        NSDictionary *vd = value;
        NSDictionary *ints = @{ @"shocks_to_convert": @[@0, @10], @"min_energy_j": @[@0, @360], @"cv_shocks_to_convert": @[@0, @10],
                                @"cv_min_energy_j": @[@0, @360], @"capture_threshold_ma": @[@0, @200], @"aed_energy_j": @[@50, @360],
                                @"aed_cpr_s": @[@30, @300], @"aed_ped_energy_j": @[@1, @200],
                                @"mechanical_threshold_ma": @[@0, @200] };   // ANDROID (AE-03)
        NSArray *bools = @[@"unsync_shock_vf", @"sync_stays_on", @"capture_possible", @"mechanical_capture", @"voice_prompts",
                           @"device_realism", @"auto_advance", @"false_capture"];   // ANDROID (funzioni 21/11)
        NSArray *rhythms = @[@"post_shock_rhythm", @"cv_post_rhythm"];
        if (vd[@"outcome_mode"]) {
            id om = vd[@"outcome_mode"];
            if (!(SLEq(om, @"instructor") || SLEq(om, @"auto"))) SLFail(@"outcome_mode: allowed instructor, auto");
        }
        NSMutableDictionary *next = [dCfg mutableCopy];
        BOOL seqReset = NO;
        for (id kk in vd) {
            NSString *k = [kk description];
            id x = vd[kk]; if (x == [NSNull null]) x = nil;
            NSArray *ir = ints[k];
            if (ir) { next[k] = @(SLIntValue(x, [ir[0] integerValue], [ir[1] integerValue], k)); }
            else if ([bools containsObject:k]) { next[k] = @(SLBoolValue(x, k)); }
            else if ([rhythms containsObject:k]) {
                if (![x isKindOfClass:[NSString class]] || ![[SimulationState supportedRhythms] containsObject:x]) SLFail([NSString stringWithFormat:@"%@: unsupported rhythm", k]);
                next[k] = x;
            } else if ([k isEqualToString:@"outcome_mode"]) { next[k] = x; }
            else if ([k isEqualToString:@"post_shock_onset"]) {
                // ANDROID (EF-04): "auto" (di serie) = pausa e complessi lenti dopo la scarica efficace; "immediate" = come prima
                if (!(SLEq(x, @"auto") || SLEq(x, @"immediate"))) SLFail(@"post_shock_onset: allowed auto, immediate");
                next[k] = x;
            } else if ([k isEqualToString:@"rosc_params"] || [k isEqualToString:@"capture_params"] || [k isEqualToString:@"cv_post_params"]) {
                // ANDROID (CC-05/CC-06): {parametro: valore}; null o {} = di serie
                if (x == nil || ([x isKindOfClass:[NSDictionary class]] && [x count] == 0)) [next removeObjectForKey:k];
                else {
                    if (![x isKindOfClass:[NSDictionary class]]) SLFail([NSString stringWithFormat:@"%@: object expected", k]);
                    NSArray *ok = @[@"systolic_mmhg", @"diastolic_mmhg", @"spo2_percent", @"etco2_mmhg", @"respiratory_rate_rpm"];
                    NSDictionary *ranges = SLParamRanges(); NSMutableDictionary *m = [NSMutableDictionary new];
                    for (id pk in x) {
                        NSString *ks = [pk description];
                        if (![ok containsObject:ks]) SLFail([NSString stringWithFormat:@"%@: unsupported parameter '%@'", k, ks]);
                        NSArray *r = ranges[ks];
                        m[ks] = @(SLIntValue(x[pk], [r[0] integerValue], [r[1] integerValue], ks));
                    }
                    long long md = m[@"diastolic_mmhg"] ? [m[@"diastolic_mmhg"] longLongValue] : 0;
                    long long ms = m[@"systolic_mmhg"] ? [m[@"systolic_mmhg"] longLongValue] : LLONG_MAX;
                    if (md >= ms) SLFail([NSString stringWithFormat:@"%@: diastolic must be lower than systolic", k]);
                    next[k] = m;
                }
            }
            else if ([k isEqualToString:@"sync_off_after_shock"]) {
                // ANDROID (funzioni 21/11): nome «positivo» di sync_stays_on (stesso interruttore, valore opposto)
                next[@"sync_stays_on"] = @((BOOL)!SLBoolValue(x, k));
            } else if ([k isEqualToString:@"outcome_sequence"]) {
                // ANDROID (funzioni 21/11): lista per scarica "convert" | "stay" | ritmo; null o [] = si torna a shocks_to_convert
                if (x == nil || ([x isKindOfClass:[NSArray class]] && [x count] == 0)) [next removeObjectForKey:k];
                else {
                    if (![x isKindOfClass:[NSArray class]] || [x count] > 20) SLFail(@"outcome_sequence: array of 1..20 items");
                    for (id e in x) if (!(SLEq(e, @"convert") || SLEq(e, @"stay") || ([e isKindOfClass:[NSString class]] && [[SimulationState supportedRhythms] containsObject:e])))
                        SLFail(@"outcome_sequence: items must be \"convert\", \"stay\" or a rhythm");
                    next[k] = [x copy];
                }
                seqReset = YES;
            }
            else { SLFail([NSString stringWithFormat:@"set_defib_config: unknown key '%@'", k]); }
        }
        dCfg = next;
        if (seqReset) seqIdx = 0;
    } else {
        return NO;
    }
    return YES;
}

- (NSDictionary *)defibDictionary:(SLDefibInfo *)d {
    NSArray *modes = @[@"off", @"aed", @"manual", @"pacer"];
    NSArray *phases = @[@"pads", @"analyzing", @"charging", @"ready", @"cpr"];
    NSArray *charges = @[@"none", @"charging", @"ready"];
    NSMutableDictionary *config = [dCfg mutableCopy]; config[@"sync_off_after_shock"] = @((BOOL)![self cfgBool:@"sync_stays_on"]);
    id nul = [NSNull null];
    return @{
        @"mode": modes[d.mode], @"pads_connected": @(d.padsConnected), @"pads_poor_contact": @(padsPoor), @"energy_j": @(d.energy),
        @"charge": charges[d.charge], @"charge_progress": @(floor(d.chargeProgress * 100 + 0.5) / 100.0),
        @"charged_energy_j": @(d.chargedEnergy), @"sync": @(d.sync), @"sync_pending": @(d.syncPending),
        // ANDROID (funzioni 21/11)
        @"pads_cable": d.padsCable ? @"connected" : @"disconnected", @"pads_applied": @(d.padsApplied),
        @"pads_type": d.padsPediatric ? @"pediatric" : @"adult", @"aed_child_mode": @(d.aedChildMode),
        @"aed_effective_energy_j": @(d.aedEffectiveEnergy), @"aed_awaiting_analyze": @(d.aedAwaitingAnalyze),
        @"sync_markers": @(d.syncMarkers), @"outcome_sequence_index": @(seqIdx),
        @"aed_phase": phases[d.aedPhase], @"aed_remaining_s": @(d.aedRemaining), @"aed_shock_advised": @(d.aedShockAdvised),
        @"message": d.message ?: @"", @"shock_count": @(d.shockCount), @"last_shock_energy_j": @(d.lastShockEnergy),
        @"pacer": @{ @"rate_ppm": @(d.paceRate), @"output_ma": @(d.paceOutput), @"demand": @(d.paceDemand),
                     @"running": @(d.paceRunning), @"paused": @(d.pacePaused), @"active": @(d.paceActive), @"capture": @(d.paceCapture),
                     @"mechanical_capture": @(d.paceMechanical), @"false_capture": @(d.paceFalseCapture) },
        @"outcome_pending": @(dDecision), @"outcome_shock": @(dDecisionShock),
        @"outcome_remaining_s": @((dDecision && dDecisionAt > 0) ? MAX(0LL, (long long)ceil(kDecisionTimeoutS - ([self simNow] - dDecisionAt))) : 0LL),
        @"outcome_from": dDecisionFrom ?: nul, @"outcome_sync": @(dDecisionSync), @"outcome_energy_j": @(dDecisionEnergy),
        @"config": config, @"energies": [SimulationState defibEnergies], @"events": d.events ?: @[] };
}

#pragma mark - ANDROID (funzioni 21/11) — salvataggio e ripristino dello stato (ripartenza dopo un crash o un riavvio)
// exportState ritorna un dizionario JSON-serializzabile con TUTTO lo stato clinico; gli istanti si salvano RELATIVI al
// momento del salvataggio. restoreState controlla ogni valore e lo riporta nei limiti (ripiego se manca o non è valido).

- (NSDictionary *)exportPatient:(double)now {
    id nul = [NSNull null];
    id (^rel)(double) = ^id(double t) { return t > 0 ? (id)@(t - now) : nul; };
    NSMutableArray *rampsA = [NSMutableArray new];
    for (NSString *k in ramps) { SLRamp *r = ramps[k]; [rampsA addObject:@{ @"key": k, @"from": @(r.from), @"to": @(r.to), @"start": @(r.start - now), @"dur": @(r.dur) }]; }
    NSMutableArray *schedA = [NSMutableArray new];
    for (SLScheduled *s in scheduled) [schedA addObject:@{ @"at": @(s.at - now), @"key": s.key, @"to": @(s.to), @"dur": @(s.dur) }];
    NSMutableArray *br = [NSMutableArray new]; for (NSNumber *b in breaths) [br addObject:@(b.doubleValue - now)];
    return @{
        @"rhythm": rhythm, @"hr": @(hr), @"spo2": @(spo2), @"rr": @(rr), @"etco2": @(etco2),
        @"sys": @(sys), @"dia": @(dia), @"spo2_valid": @(spo2Valid), @"auto_physio": @(autoPhysio),
        @"baseline": baseline ?: nul,
        @"ramps": rampsA, @"scheduled": schedA,
        @"cpr": @(cpr), @"cpr_rate_q": @(cprRateQ), @"cpr_depth_q": @(cprDepthQ),
        @"breaths": br, @"apnea_since": rel(apneaSince), @"spo2_pre_apnea": @(spo2PreApnea),
        // ANDROID (EtCO2 RCP 22/11)
        @"breath_co2": [breathVals copy], @"co2_flow": @(co2Flow), @"co2_auto": @(co2Auto), @"co2_manual": @(co2Manual),
        @"co2_display": co2Display, @"co2_cpr_seen": @(co2CprSeen),   // ANDROID (EtCO2 visibile 24/11)
        @"co2_last": rel(co2LastAt), @"cpr_work": @(cprWork), @"epi_at": rel(epiAt),
        @"art_base": @(artBase), @"cpr_recoil_q": @(cprRecoilQ), @"cpr_hands_q": @(cprHandsQ),   // ANDROID (RCP dettagliata 22/11)
        @"cpr_rate_cpm": @(cprRateCpm), @"cpr_rate_show": @(cprRateShow),
        @"temp_t": @(tempT), @"crt_t": @(crtT), @"motion": @(motion), @"motion_until": rel(motionUntil),
        @"spo2_low_perf": @(spo2LowPerf), @"episode": dEpisode ?: nul, @"eff": @(dEff), @"cv_eff": @(cvEff),
        // ANDROID (transizioni ritmo 22/11): preludio in corso -> al ripristino il ritmo nuovo arriva subito
        @"onset_to": onset ? onset.to : nul, @"onset_deferred": onsetDeferred ?: nul,
        // ANDROID (ampiezza FV 22/11)
        @"vf_amp": @(vfAmp), @"vf_freq": @(vfFreq), @"vf_manual": @(vfManual), @"vf_last": rel(vfLastAt), @"onset_last": onsetLast ?: nul, @"onset_seq": @(onsetSeq),
        @"ecg_morph": [ecgMorph toMap], @"atrial_hr": @(atrialHr) };   // ANDROID (12 derivazioni 22/11)
}

// lettori con controllo e ripiego
static NSInteger rI(NSDictionary *m, NSString *k, NSInteger def, NSInteger lo, NSInteger hi) {
    NSNumber *v = SLNum(m[k]); if (!v) return def;
    double d = v.doubleValue; if (!isfinite(d)) return def;
    return SLLround(MAX((double)lo, MIN((double)hi, d)));
}
static double rD(NSDictionary *m, NSString *k, double def, double lo, double hi) {
    NSNumber *v = SLNum(m[k]); if (!v) return def;
    double d = v.doubleValue; if (!isfinite(d)) return def;
    return MAX(lo, MIN(hi, d));
}
static BOOL rB(NSDictionary *m, NSString *k, BOOL def) { id v = m[k]; return SLIsBool(v) ? [v boolValue] : def; }
static double rAbs(NSDictionary *m, NSString *k, double now) {
    NSNumber *v = SLNum(m[k]); if (!v || !isfinite(v.doubleValue)) return 0.0;
    return MAX(1e-6, now + MAX(-86400.0, MIN(86400.0, v.doubleValue)));   // 0 = "mai" resta riservato
}
static NSString *rS(NSDictionary *m, NSString *k) { id v = m[k]; return [v isKindOfClass:[NSString class]] ? v : nil; }
static NSString *SLTake(NSString *s, NSUInteger n) { return s.length > n ? [s substringToIndex:n] : s; }

- (void)restorePatient:(NSDictionary *)m now:(double)now {
    NSString *r = rS(m, @"rhythm");
    if (r && [[SimulationState supportedRhythms] containsObject:r]) rhythm = r;
    hr = rI(m, @"hr", hr, kHRMin, kHRMax); spo2 = rI(m, @"spo2", spo2, kSpO2Min, kSpO2Max);
    rr = rI(m, @"rr", rr, kRRMin, kRRMax); etco2 = rI(m, @"etco2", etco2, kEtCO2Min, kEtCO2Max);
    sys = rI(m, @"sys", sys, kSysMin, kSysMax); dia = rI(m, @"dia", dia, kDiaMin, kDiaMax);
    if (dia >= sys && sys > 0) dia = MAX(0, sys - 1);
    spo2Valid = rB(m, @"spo2_valid", spo2Valid); autoPhysio = rB(m, @"auto_physio", autoPhysio);
    NSDictionary *ranges = SLParamRanges();
    id bl = m[@"baseline"];
    if ([bl isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *b = [NSMutableDictionary new];
        NSDictionary *defs = @{ @"spo2_percent": @98, @"respiratory_rate_rpm": @16, @"etco2_mmhg": @35, @"systolic_mmhg": @120, @"diastolic_mmhg": @80 };
        for (NSString *k in defs) { NSArray *rg = ranges[k]; b[k] = @(rI(bl, k, [defs[k] integerValue], [rg[0] integerValue], [rg[1] integerValue])); }
        baseline = b;
    } else baseline = nil;
    NSMutableDictionary *rp = [NSMutableDictionary new];
    id rl = m[@"ramps"];
    if ([rl isKindOfClass:[NSArray class]]) for (id x in rl) {
        if (![x isKindOfClass:[NSDictionary class]]) continue;
        NSString *k = rS(x, @"key"); if (!k) continue;
        NSArray *rg = ranges[k]; if (!rg) continue;
        double dur = rD(x, @"dur", 0.0, 0.0, 7200.0);
        if (dur <= 0) continue;
        NSInteger lo = [rg[0] integerValue], hi = [rg[1] integerValue];
        rp[k] = [SLRamp from:rI(x, @"from", [self param:k], lo, hi) to:rI(x, @"to", [self param:k], lo, hi) start:now + rD(x, @"start", 0.0, -86400.0, 86400.0) dur:dur];
    }
    ramps = rp;
    NSMutableArray *sc = [NSMutableArray new];
    id sl = m[@"scheduled"];
    if ([sl isKindOfClass:[NSArray class]]) for (id x in sl) {
        if (![x isKindOfClass:[NSDictionary class]]) continue;
        NSString *k = rS(x, @"key"); if (!k) continue;
        NSArray *rg = ranges[k]; if (!rg) continue;
        [sc addObject:[SLScheduled at:now + rD(x, @"at", 0.0, -86400.0, 86400.0) key:k to:rI(x, @"to", [self param:k], [rg[0] integerValue], [rg[1] integerValue]) dur:rD(x, @"dur", 0.0, 0.0, 7200.0)]];
    }
    scheduled = sc;
    cpr = rB(m, @"cpr", cpr); cprRateQ = rI(m, @"cpr_rate_q", 0, 0, 2); cprDepthQ = rI(m, @"cpr_depth_q", 0, 0, 2);
    NSMutableArray *bs = [NSMutableArray new];
    id bl2 = m[@"breaths"];
    if ([bl2 isKindOfClass:[NSArray class]]) for (id x in bl2) { NSNumber *n = SLNum(x); if (n && isfinite(n.doubleValue)) [bs addObject:@(now + MAX(-120.0, MIN(0.0, n.doubleValue)))]; }
    breaths = bs;
    apneaSince = rAbs(m, @"apnea_since", now); spo2PreApnea = rI(m, @"spo2_pre_apnea", spo2, kSpO2Min, kSpO2Max);
    // ANDROID (EtCO2 RCP 22/11): modello EtCO2 in RCP (file vecchi: il modello riparte da capo al primo tick)
    id bvl = m[@"breath_co2"];
    NSMutableArray *bv = nil;
    if ([bvl isKindOfClass:[NSArray class]]) {
        bv = [NSMutableArray new];
        for (id x in bvl) { NSNumber *n = SLNum(x); double d = (n && isfinite(n.doubleValue)) ? n.doubleValue : (double)etco2; [bv addObject:@(MAX(0, MIN(kEtCO2Max, SLLround(d))))]; }
    }
    if (bv && bv.count == breaths.count) breathVals = bv;
    else { breathVals = [NSMutableArray new]; for (NSUInteger i = 0; i < breaths.count; i++) [breathVals addObject:@(etco2)]; }
    co2Flow = rD(m, @"co2_flow", 0.0, 0.0, 1.0); co2Auto = rD(m, @"co2_auto", 0.0, 0.0, (double)kEtCO2Max);
    co2Manual = rB(m, @"co2_manual", NO); co2LastAt = rAbs(m, @"co2_last", now);
    NSString *cd = rS(m, @"co2_display");
    co2Display = (cd && [@[@"auto", @"30_2", @"always", @"realistic"] containsObject:cd]) ? cd : @"auto";   // ANDROID (EtCO2 visibile 24/11)
    co2CprSeen = rB(m, @"co2_cpr_seen", NO); co2AutoNext = 0.0; co2AutoSecond = NO; co2RunSince = 0.0;
    cprWork = rD(m, @"cpr_work", 0.0, 0.0, 86400.0); epiAt = rAbs(m, @"epi_at", now);
    artBase = rD(m, @"art_base", 0.0, 0.0, 300.0); cprRecoilQ = rI(m, @"cpr_recoil_q", 0, 0, 1); cprHandsQ = rI(m, @"cpr_hands_q", 0, 0, 1);
    static const NSInteger rateDefs[] = { 110, 85, 140 };
    cprRateCpm = rI(m, @"cpr_rate_cpm", rateDefs[cprRateQ], 40, 200); cprRateQ = rateCategory(cprRateCpm); cprRateShow = rB(m, @"cpr_rate_show", NO);
    tempT = rI(m, @"temp_t", tempT, 250, 450); crtT = rI(m, @"crt_t", crtT, 5, 100);
    motion = rI(m, @"motion", 0, 0, 2); motionUntil = rAbs(m, @"motion_until", now);
    spo2LowPerf = rB(m, @"spo2_low_perf", spo2LowPerf);
    NSString *ep = rS(m, @"episode");
    dEpisode = (ep && [[SimulationState supportedRhythms] containsObject:ep]) ? ep : nil;
    dEff = rI(m, @"eff", 0, 0, 100); cvEff = rI(m, @"cv_eff", 0, 0, 100);
    // ANDROID (ampiezza FV 22/11)
    vfAmp = rD(m, @"vf_amp", SLVfCoarseMv, SLVfMinMv * 0.6, SLVfMaxMv); vfFreq = rD(m, @"vf_freq", 1.0, 0.5, 1.5);
    vfManual = rD(m, @"vf_manual", -1.0, -1.0, SLVfMaxMv); if (vfManual < SLVfMinMv) vfManual = -1.0;
    vfLastAt = rAbs(m, @"vf_last", now);
    id ol = m[@"onset_last"];
    if ([ol isKindOfClass:[NSDictionary class]]) {
        id nul = [NSNull null];
        NSString *t = rS(ol, @"text"), *va = rS(ol, @"variant");
        onsetLast = @{ @"id": @(SLNum(ol[@"id"]).longLongValue), @"from": rS(ol, @"from") ?: nul, @"to": rS(ol, @"to") ?: nul,
                       @"text": t ? SLTake(t, 200) : nul, @"variant": va ? SLTake(va, 40) : nul };
    } else onsetLast = nil;
    onsetSeq = rI(m, @"onset_seq", 0, 0, 1000000);
    // ANDROID (12 derivazioni 22/11)
    id em = m[@"ecg_morph"];
    if ([em isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *mm = [NSMutableDictionary new];
        for (NSString *k in @[@"st", @"st_mm", @"bbb", @"av_block", @"pr_ms", @"escape", @"extra", @"interpretation"]) { id v = em[k]; if (v && v != [NSNull null]) mm[k] = v; }
        NSString *err = nil;
        SLEcgMorph *pm = [SFEcgMorphology parse:mm cur:[SLEcgMorph NORMAL] error:&err];
        if (pm && !err) ecgMorph = pm;
    }
    atrialHr = rI(m, @"atrial_hr", 80, 40, 150);
    // ANDROID (transizioni ritmo 22/11): un preludio interrotto dal salvataggio: il ritmo nuovo arriva subito
    onset = nil; onsetDeferred = nil; onsetPre = nil;
    NSString *ot = rS(m, @"onset_to");
    if (ot && [[SimulationState supportedRhythms] containsObject:ot] && ![ot isEqualToString:rhythm]) {
        id od = m[@"onset_deferred"];
        @try { if ([od isKindOfClass:[NSDictionary class]]) [self transition:od apply:YES onsetOk:NO]; else [self applyRhythm:ot]; }
        @catch (NSException *e) { if (![e.name isEqualToString:kSLCmdErrorName]) @throw; [self applyRhythm:ot]; }
    }
}

@end
