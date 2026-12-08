// Portato da core-state/.../SimulationState.kt righe 3036–3725 (cuore Android) — back-port 04/12/2026
// Validazione e comandi API (applyCommand). Categoria di SimulationState: ivar in SimulationState+Private.h.
// Gli errori dei comandi (SLCmdError del Kotlin) sono NSException di nome kSLCmdErrorName, convertite qui in NSString.
#import "SimulationState+Private.h"
#import "SimulationState+Drugs.h"   // 05/12 farmaci
#import "SFRhythmOnset.h"
#import "SFEcgMorphology.h"
#import "SFFunzioni2211.h"
#import "SFWallClock.h"
#import "SFLayoutCatalog.h"

// Double.toString() del Kotlin (es. 0.0, 6.8, 1000.0) per i messaggi d'errore
static NSString *SLKDouble(double d) {
    if (d == floor(d) && fabs(d) < 1e7) return [NSString stringWithFormat:@"%.1f", d];
    return [NSString stringWithFormat:@"%@", @(d)];
}
static NSLocale *SLItaly(void) {
    static NSLocale *l; static dispatch_once_t once;
    dispatch_once(&once, ^{ l = [[NSLocale alloc] initWithLocaleIdentifier:@"it_IT"]; });
    return l;
}
// Ordine delle chiavi dei limiti (LinkedHashMap del Kotlin: base + IN-09)
static NSArray<NSString *> *SLLimitKeyOrder(void) {
    static NSArray *a; static dispatch_once_t once;
    dispatch_once(&once, ^{
        a = [@[@"hr_low", @"hr_high", @"spo2_low", @"rr_low", @"rr_high", @"etco2_low", @"etco2_high", @"sys_low", @"sys_high"]
             arrayByAddingObjectsFromArray:SLExtraLimitKeys()];
    });
    return a;
}

@implementation SimulationState (Commands)

#pragma mark - Validazione

- (void)spo2Connect:(BOOL)on {
    if (on && !spo2On) {                         // sonda appena messa: ricerca del polso, poi il valore
        spo2ConnAt = [self simNow]; spo2AcqLen = (double)spo2Delay;
        spo2Stage = spo2Delay > 0 ? 1 : 3;
    }
    spo2On = on;
}

// Collegamento/scollegamento di un sensore. Vale anche a dispositivo spento (nessun controllo dell'accensione, come il Kotlin).
- (void)setSensor:(NSString *)sensor connected:(BOOL)connected {
    BOOL on = connected;
    if (on) [everOn addObject:sensor];                         // ANDROID (IN-01): da ora il sensore è «in uso»
    if ([sensor isEqualToString:SLSensorECG]) ecgOn = on;
    else if ([sensor isEqualToString:SLSensorSpO2]) [self spo2Connect:on];
    else if ([sensor isEqualToString:SLSensorNIBP]) {
        if (on && !nibpOn && nibpStatus == SLNibpError && [nibpError isEqualToString:@"cuff"]) { nibpStatus = SLNibpIdle; nibpError = nil; }
        nibpOn = on;
        if (!on && nibpStatus == SLNibpMeasuring) {         // bracciale staccato durante la misura
            nibpStatus = SLNibpError; nibpError = @"cuff"; nibpLastSys = -1; nibpLastDia = -1; nibpMeasuredAt = nil;
        }
    }
    else if ([sensor isEqualToString:SLSensorEtCO2]) etco2On = on;
    else if ([sensor isEqualToString:SLSensorART]) { if (on && !artOn && artZeroReq) artZeroed = NO; artOn = on; }   // ANDROID (IN-03)
    else if ([sensor isEqualToString:SLSensorCVP]) { if (on && !cvpOn && artZeroReq) cvpZeroed = NO; cvpOn = on; }   // ANDROID (IN-13)
    else if ([sensor isEqualToString:SLSensorTemp2]) temp2On = on;
    else if ([sensor isEqualToString:SLSensorTemp]) tempOn = on;
    else if ([sensor isEqualToString:SLSensorPads]) {
        if (on != padsOn) {
            BOOL was = [self padsLive];
            padsOn = on;
            if (was != [self padsLive]) [self defibPadsChanged];
            else { [self defibLog:on ? @"Piastre applicate (cavo scollegato)" : @"Piastre staccate" instructor:NO]; if (!on) padsPoor = NO; }   // ANDROID (21/11)
        }
    }
    else if ([sensor isEqualToString:SLSensorOxi]) { if (on && !oxiOn) oxiConnAt = self.clock(); oxiOn = on; }
    else {
        SLFail([@"sensor: unsupported value; allowed: " stringByAppendingString:[[SimulationState supportedSensors] componentsJoinedByString:@", "]]);
    }
}

// Controlla il valore di un comando "transition" SENZA applicarlo. NO + messaggio se non valido.
- (BOOL)validateTransition:(NSDictionary *)value error:(NSString **)error {
    @synchronized(self) {
        @try { [self transition:value apply:NO]; }
        @catch (NSException *e) {
            if (![e.name isEqualToString:kSLCmdErrorName]) @throw;
            if (error) *error = e.reason;
            return NO;
        }
        return YES;
    }
}

#pragma mark - Comandi

// Applica un comando API. YES se applicato; altrimenti NO e un messaggio leggibile (inglese tecnico, stabile per i client).
- (BOOL)applyCommand:(NSDictionary *)command error:(NSString **)error {
    if (![command isKindOfClass:[NSDictionary class]]) { if (error) *error = @"body must be a JSON object"; return NO; }
    NSDictionary *cmd = command;
    id dev = cmd[@"device_id"];
    if (dev != nil && (![dev isKindOfClass:[NSString class]] || ![dev isEqualToString:self.deviceId])) {
        if (error) *error = @"device_id does not match this monitor"; return NO;
    }
    NSString *name = [cmd[@"command"] isKindOfClass:[NSString class]] ? cmd[@"command"] : nil;
    if (!name) { if (error) *error = @"missing 'command'"; return NO; }
    id value = cmd[@"value"];
    BOOL hasValue = value != nil;                  // un "value": null del JSON è NSNull (presente)
    if (value == [NSNull null]) value = nil;
    NSInteger tabletPosted = -1;

    @synchronized(self) {
        @try {
            [self cprAccrue];                                          // ANDROID (funzioni 21/11): metriche RCP fino a questo istante
            if (onset != nil && running) [self onsetAdvance:[self simNow]];   // ANDROID (transizioni ritmo 22/11)
            cmdOutcomeShock = cmd[@"shock"];                           // ANDROID (terzo giro): numero della scarica per defib_outcome
            if ([self defibCommand:name value:value]) { [self cprMetricsCheck]; revision++; return YES; }
            if ([self drugCommand:name cmd:cmd]) { revision++; return YES; }   // 05/12 farmaci: give_drug / stop_drug
            if ([name isEqualToString:@"set_heart_rate"]) {
                NSInteger v = SLIntValue(value, kHRMin, kHRMax, @"heart_rate_bpm");
                hr = v; [ramps removeObjectForKey:@"heart_rate_bpm"];
                [self asystoleIfZeroRate];
            } else if ([name isEqualToString:@"set_rhythm"]) {
                if (![value isKindOfClass:[NSString class]] || ![[SimulationState supportedRhythms] containsObject:value])
                    SLFail([@"rhythm: unsupported value; allowed: " stringByAppendingString:[[SimulationState supportedRhythms] componentsJoinedByString:@", "]]);
                // ANDROID (transizioni ritmo 22/11): "onset": "auto" (di serie, preludio) | "immediate"
                BOOL autoOn = [self onsetModeOf:cmd[@"onset"] what:@"set_rhythm"];
                // ANDROID (ampiezza FV 22/11): "vf_amplitude" facoltativo con la FV
                NSNumber *vfA = cmd[@"vf_amplitude"] != nil ? @([self parseVfAmplitude:cmd[@"vf_amplitude"]]) : nil;
                [self setRhythmCommand:value auto:autoOn];
                if (vfA && [value isEqualToString:SLRhythmVentricularFib]) {
                    if ([rhythm isEqualToString:SLRhythmVentricularFib]) { [self vfAdvance:[self simNow]]; vfManual = vfA.doubleValue; }
                    else pendingVfAmp = vfA;
                }
            } else if ([name isEqualToString:@"set_flutter_conduction"]) {   // 05/12: "2:1" | "3:1" | "4:1" | "variable"
                if (!(SLEq(value, @"2:1") || SLEq(value, @"3:1") || SLEq(value, @"4:1") || SLEq(value, @"variable")))
                    SLFail(@"flutter_conduction: \"2:1\", \"3:1\", \"4:1\" or \"variable\"");
                NSInteger k0 = [self flutterRatioNow];
                flutterCond = [value copy];
                // nel flutter la FC ventricolare segue la conduzione (le onde F restano quelle di adesso)
                if ([rhythm isEqualToString:SLRhythmAtrialFlutter]) {
                    double a = hr * (k0 > 0 ? k0 : 2.9); NSInteger k = [self flutterRatioNow];
                    hr = MAX(40, SLLround(a / (k > 0 ? k : 2.9))); [ramps removeObjectForKey:@"heart_rate_bpm"];
                }
            } else if ([name isEqualToString:@"drug_adenosine"]) {          // 05/12: {"dose_mg": 6|12, "outcome": ...}
                [self adenosineCommand:value];
            } else if ([name isEqualToString:@"set_spo2"]) {
                NSInteger v = SLIntValue(value, kSpO2Min, kSpO2Max, @"spo2_percent");
                spo2 = v; [ramps removeObjectForKey:@"spo2_percent"];
                if (apneaSince > 0) { spo2PreApnea = v; apneaSince = [self simNow] - 20; }   // in apnea: riparte da qui
            } else if ([name isEqualToString:@"set_spo2_delay"]) {
                spo2Delay = SLIntValue(value, 0, 120, @"spo2_delay_s");
            } else if ([name isEqualToString:@"patient_touch"]) {
                // PUSH: un operatore tocca / scuote il paziente per N secondi (1-10, predefinito 3)
                double dur = 3.0;
                if (value != nil) {
                    NSNumber *n = SLNum(value);
                    if (!n || !(n.doubleValue >= 1 && n.doubleValue <= 10)) SLFail(@"patient_touch: seconds 1-10");
                    dur = n.doubleValue;
                }
                touchUntil = MAX(touchUntil, self.clock() + dur);
                [self defibLog:@"Operatore tocca il paziente" instructor:YES];
            } else if ([name isEqualToString:@"set_cpr_quality"]) {
                // ANDROID (21/11): {"rate": "ok"|"slow"|"fast", "depth": "ok"|"shallow"|"deep"} (anche uno solo dei due)
                if (![value isKindOfClass:[NSDictionary class]]) SLFail(@"set_cpr_quality: {rate, depth}");
                NSDictionary *mp = value;
                [self co2Advance:[self simNow]]; co2Manual = NO;
                id cpmV = mp[@"rate_cpm"]; if (cpmV == [NSNull null]) cpmV = nil;
                id rv = mp[@"rate"] == [NSNull null] ? nil : mp[@"rate"];
                if (cpmV != nil) { cprRateCpm = SLIntValue(cpmV, 40, 200, @"rate_cpm"); cprRateQ = rateCategory(cprRateCpm); }
                else if (rv != nil) {
                    NSUInteger i = [@[@"ok", @"slow", @"fast"] indexOfObject:rv];
                    if (i == NSNotFound) SLFail(@"cpr rate: ok, slow or fast");
                    cprRateQ = i; cprRateCpm = [@[@110, @85, @140][i] integerValue];
                }
                id dv = mp[@"depth"] == [NSNull null] ? nil : mp[@"depth"];
                if (dv != nil) { NSUInteger i = [@[@"ok", @"shallow", @"deep"] indexOfObject:dv]; if (i == NSNotFound) SLFail(@"cpr depth: ok, shallow or deep"); cprDepthQ = i; }
                id rc = mp[@"recoil"] == [NSNull null] ? nil : mp[@"recoil"];
                if (rc != nil) { NSUInteger i = [@[@"ok", @"incomplete"] indexOfObject:rc]; if (i == NSNotFound) SLFail(@"cpr recoil: ok or incomplete"); cprRecoilQ = i; }
                id hv = mp[@"hands"] == [NSNull null] ? nil : mp[@"hands"];
                if (hv != nil) { NSUInteger i = [@[@"ok", @"wrong"] indexOfObject:hv]; if (i == NSNotFound) SLFail(@"cpr hands: ok or wrong"); cprHandsQ = i; }
                // 05/12 metronomo del docente: rate_display = indicatore RCP generico sul monitor (solo layout senza feedback)
                id rdv = mp[@"rate_display"]; if (rdv != nil && rdv != [NSNull null]) cprRateShow = SLBoolValue(rdv, @"rate_display");
                cprFbAt = 0.0;
                [self defibLog:[NSString stringWithFormat:@"RCP: frequenza %@ (%ld/min), profondità %@, rilascio %@, mani %@",
                                @[@"corretta", @"lenta", @"veloce"][cprRateQ], (long)cprRateCpm,
                                @[@"corretta", @"superficiale", @"eccessiva"][cprDepthQ], @[@"completo", @"incompleto"][cprRecoilQ],
                                @[@"corrette", @"in posizione sbagliata"][cprHandsQ]] instructor:YES];
            } else if ([name isEqualToString:@"cpr_rescuer_change"]) {
                [self co2Advance:[self simNow]]; cprWork = 0.0;
                [self defibLog:@"RCP: cambio dell'operatore alle compressioni" instructor:YES];
            } else if ([name isEqualToString:@"set_pads_contact"]) {
                // ANDROID (A8 / AE-08): "good" | "poor" | "marginal". Vale anche a dispositivo spento.
                if (!SLEq(value, @"good") && !SLEq(value, @"poor") && !SLEq(value, @"marginal")) SLFail(@"set_pads_contact: good, marginal or poor");
                BOOL marg = SLEq(value, @"marginal");
                if (marg != padsMarginal) [self defibLog:marg ? @"Contatto delle piastre non ottimale (impedenza alta)" : @"Impedenza delle piastre normale" instructor:YES];
                padsMarginal = marg;
                [self padsContactSet:SLEq(value, @"poor")];
            } else if ([name isEqualToString:@"set_patient_motion"]) {
                // "off" | "light" | "strong"  oppure  {"level": ..., "duration_s": 0-120}
                id lv = value;
                double dur = 0.0;
                if ([value isKindOfClass:[NSDictionary class]]) {
                    lv = value[@"level"];
                    if (value[@"duration_s"] != nil) {
                        NSNumber *d = SLNum(value[@"duration_s"]);
                        if (!d || !(d.doubleValue >= 0 && d.doubleValue <= 120)) SLFail(@"duration_s must be 0-120");
                        dur = d.doubleValue;
                    }
                }
                NSUInteger li0 = [lv isKindOfClass:[NSString class]] ? [@[@"off", @"light", @"strong"] indexOfObject:lv] : NSNotFound;
                if (li0 == NSNotFound) SLFail(@"patient motion must be off, light or strong");
                NSInteger li = (NSInteger)li0;
                if (li > 0 && ![self effectivePulse]) SLFail(@"patient motion requires a rhythm with pulse (use patient_touch)");
                motion = li;
                motionUntil = (motion != 0 && dur > 0) ? [self simNow] + dur : 0.0;
                if (motion == 2 && nibpStatus == SLNibpMeasuring) nibpMotionHit = YES;
                if (motion != 0) [self defibLog:motion == 2 ? @"Movimenti marcati del paziente" : @"Movimenti lievi del paziente" instructor:YES];
            } else if ([name isEqualToString:@"vehicle_motion"]) {
                BOOL b = SLEq(value, @"on") ? YES : SLEq(value, @"off") ? NO : SLBoolValue(value, @"vehicle_motion");
                if (b != vehicle) { vehicle = b; [self defibLog:b ? @"Ambulanza in movimento" : @"Ambulanza ferma" instructor:YES]; }
            } else if ([name isEqualToString:@"set_device_fault"]) {
                // ANDROID (guasti 22/11): {"kind", "on"}: valido anche a dispositivo spento
                if (![value isKindOfClass:[NSDictionary class]]) SLFail(@"set_device_fault: value must be {\"kind\":name,\"on\":bool}");
                id kind = value[@"kind"];
                if (![kind isKindOfClass:[NSString class]] || ![SLDeviceFaultKinds() containsObject:kind])
                    SLFail([@"set_device_fault: kind must be one of " stringByAppendingString:[SLDeviceFaultKinds() componentsJoinedByString:@", "]]);
                [self setDeviceFault:kind on:SLBoolValue(value[@"on"], @"on")];
            } else if ([name isEqualToString:@"clear_device_faults"]) {
                for (NSString *k in [self faultList]) [self setDeviceFault:k on:NO];
            } else if ([name isEqualToString:@"set_wall_clock"]) {
                // ANDROID (ora 22/11): ora di sistema del controller in ms epoch
                NSNumber *msN = SLNum(value);
                double ms = msN ? msN.doubleValue : NAN;
                if (!msN || !isfinite(ms) || ms < kWallClockMin || ms > kWallClockMax)
                    SLFail(@"set_wall_clock: value must be epoch milliseconds (number, years 2000-2100)");
                wallOffsetMs = (int64_t)llround(ms) - [SFWallClock systemMs]; wallSynced = YES;
                [SFWallClock apply:wallOffsetMs isSynced:YES];
            } else if ([name isEqualToString:@"set_device_fault_beep"]) {
                BOOL b = SLBoolValue(value, @"device_fault_beep");
                if (b != faultBeepOn) { faultBeepOn = b; [self defibLog:b ? @"Bip da spento dei malfunzionamenti: sì" : @"Bip da spento dei malfunzionamenti: no" instructor:YES]; }
            } else if ([name isEqualToString:@"set_technical_alarm"]) {
                if (![value isKindOfClass:[NSDictionary class]]) SLFail(@"set_technical_alarm: value must be {\"kind\":name,\"on\":bool}");
                id kind = value[@"kind"];
                if (![kind isKindOfClass:[NSString class]] || ![SLTechnicalAlarmKinds() containsObject:kind])
                    SLFail([@"set_technical_alarm: kind must be one of " stringByAppendingString:[SLTechnicalAlarmKinds() componentsJoinedByString:@", "]]);
                BOOL on = SLBoolValue(value[@"on"], @"on");
                if (on != [techAlarms containsObject:kind]) {
                    if (on) [techAlarms addObject:kind]; else [techAlarms removeObject:kind];
                    if (on) techSince[kind] = @([self simNow]); else [techSince removeObjectForKey:kind];   // ANDROID (IN-12)
                    if ([kind isEqualToString:@"nibp_cuff_error"]) {
                        if (on && nibpStatus != SLNibpMeasuring && nibpOn) { nibpStatus = SLNibpError; nibpError = @"cuff"; }
                        else if (!on && nibpStatus == SLNibpError && [nibpError isEqualToString:@"cuff"] && nibpOn) { nibpStatus = SLNibpIdle; nibpError = nil; }
                    }
                    [self defibLog:[NSString stringWithFormat:@"Allarme tecnico simulato: %@ %@", SLTechnicalAlarmText(kind), on ? @"attivato" : @"tolto"] instructor:YES];
                }
            } else if ([name isEqualToString:@"undo_auto_action"]) {
                NSDictionary *u = autoUndo;
                if (u == nil || ![self autoActionActive]) SLFail(@"undo_auto_action: nothing to undo");
                [self restorePatient:u now:self.clock()];
                NSDictionary *it = autoUndoDecision;
                if (it) {
                    dDecision = YES; dDecisionFrom = [it[@"from"] isKindOfClass:[NSString class]] ? it[@"from"] : nil;
                    NSNumber *sh = SLNum(it[@"shock"]); dDecisionShock = sh ? sh.integerValue : dShocks; dDecisionAt = [self simNow];
                    dDecisionEnergy = SLNum(it[@"energy_j"]).integerValue; dDecisionSync = SLIsTrue(it[@"sync"]);
                }
                [self defibLog:[NSString stringWithFormat:@"Annullato dall'istruttore: %@", autoText ?: @""] instructor:YES];
                autoText = nil; autoUndo = nil; autoUndoDecision = nil;
            } else if ([name isEqualToString:@"set_spo2_low_perfusion"]) {
                spo2LowPerf = SLBoolValue(value, @"spo2_low_perfusion");
            } else if ([name isEqualToString:@"set_device_power"]) {
                BOOL b = SLBoolValue(value, @"device_power");
                if (b && powerBlocked) SLFail(@"set_device_power: battery depleted (simulated fault)");   // ANDROID (guasti 22/11)
                self.devicePowered = b;
                if (b) self.powerBy = @"istruttore";
            } else if ([name isEqualToString:@"set_temperature"]) {
                NSNumber *n = SLNum(value);
                if (!n || isnan(n.doubleValue) || n.doubleValue < 25.0 || n.doubleValue > 45.0) SLFail(@"temperature_c: value out of range [25..45]");
                tempT = SLLround(n.doubleValue * 10.0);
            } else if ([name isEqualToString:@"set_crt"]) {
                NSNumber *n = SLNum(value);
                if (!n || isnan(n.doubleValue) || n.doubleValue < 0.5 || n.doubleValue > 10.0) SLFail(@"crt_s: value out of range [0.5..10]");
                crtT = SLLround(n.doubleValue * 10.0);
            } else if ([name isEqualToString:@"assess_crt"]) {
                crtSeq++; crtOn = YES;
            } else if ([name isEqualToString:@"set_crt_enabled"]) {
                crtOn = SLBoolValue(value, @"crt_enabled");
            } else if ([name isEqualToString:@"set_layout"]) {
                if (![value isKindOfClass:[NSString class]] || ![[SimulationState supportedLayouts] containsObject:value])
                    SLFail([@"layout: allowed " stringByAppendingString:[[SimulationState supportedLayouts] componentsJoinedByString:@", "]]);
                if (![value isEqualToString:layout]) {
                    cprRateShow = NO;                                       // 05/12: la scelta dell'indicatore RCP vale per il layout
                    // ANDROID (1.6 + regola utente 1b): passando a un layout DAE il dispositivo è spento
                    if (SFLayoutIsAed(value)) { [self defibSetMode:SLDefibOff]; self.devicePowered = NO; }
                    // ANDROID (1.7): le energie non passano da un layout all'altro
                    NSMutableDictionary *c = [dCfg mutableCopy]; c[@"aed_energy_j"] = @(SLAedDefaultEnergy(value)); dCfg = c;
                    dEnergy = SLManualDefaultEnergyFor(value);
                    // ANDROID (AE-07): un altro dispositivo ha il suo contatore delle scariche
                    if (dShocks > 0) [self defibLog:[NSString stringWithFormat:@"Cambio dispositivo: contatore delle scariche azzerato (scariche finora: %ld)", (long)dShocks] instructor:YES];
                    dShocks = 0; dDecision = NO; dDecisionFrom = nil; dDecisionShock = 0;
                }
                layout = value;
                [self updatePowerBlock];
                if (powerBlocked && [self deviceOn]) [self faultShutdown:@"Dispositivo spento: batteria esaurita"];
            } else if ([name isEqualToString:@"set_spo2_signal_valid"]) {
                spo2Valid = SLBoolValue(value, @"spo2_signal_valid");
            } else if ([name isEqualToString:@"set_sensor"]) {
                // {"command":"set_sensor","value":{"sensor":"ecg","connected":false}} — vale anche a dispositivo spento
                if (![value isKindOfClass:[NSDictionary class]] || ![value[@"sensor"] isKindOfClass:[NSString class]])
                    SLFail(@"set_sensor: value must be {\"sensor\":name,\"connected\":bool}");
                NSString *sensor = value[@"sensor"];
                BOOL b = SLBoolValue(value[@"connected"], @"connected");
                id site = value[@"site"]; if (site == [NSNull null]) site = nil;
                if (site != nil) {
                    NSCharacterSet *bad = [[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789_"] invertedSet];
                    if (![site isKindOfClass:[NSString class]] || [site length] == 0 || [site length] > 24 || [site rangeOfCharacterFromSet:bad].location != NSNotFound)
                        SLFail(@"site: lowercase letters, digits and _ (max 24)");
                }
                [self setSensor:sensor connected:b];
                if (!b) [sites removeObjectForKey:sensor];
                else if ([site isKindOfClass:[NSString class]]) sites[sensor] = site;
            } else if ([name isEqualToString:@"set_probe_connected"]) {          // compatibilità v0.1 (SpO2)
                [self spo2Connect:SLBoolValue(value, @"probe_connected")];
            } else if ([name isEqualToString:@"set_resp_rate"]) {
                NSInteger v = SLIntValue(value, kRRMin, kRRMax, @"respiratory_rate_rpm");
                NSInteger oldRR = rr;
                rr = v; [ramps removeObjectForKey:@"respiratory_rate_rpm"];
                [self coupleEtCO2FromRR:oldRR to:v duration:45.0];
            } else if ([name isEqualToString:@"set_etco2"]) {
                NSInteger v = SLIntValue(value, kEtCO2Min, kEtCO2Max, @"etco2_mmhg");
                if ([self co2ModelOn]) { [self co2Advance:[self simNow]]; co2Manual = YES; }
                etco2 = v; [ramps removeObjectForKey:@"etco2_mmhg"];
            } else if ([name isEqualToString:@"set_bp"] || [name isEqualToString:@"set_nibp"]) {
                if (![value isKindOfClass:[NSDictionary class]]) SLFail(@"set_bp: value must be {\"systolic\":n,\"diastolic\":n}");
                NSInteger s = SLIntValue(value[@"systolic"], kSysMin, kSysMax, @"systolic_mmhg");
                NSInteger d = SLIntValue(value[@"diastolic"], kDiaMin, kDiaMax, @"diastolic_mmhg");
                if (d >= s && s > 0) SLFail(@"set_bp: diastolic must be lower than systolic");
                sys = s; dia = d;
                [ramps removeObjectForKey:@"systolic_mmhg"]; [ramps removeObjectForKey:@"diastolic_mmhg"];
                if (baseline) {   // durante l'arresto: la nuova PA diventa l'obiettivo del ROSC
                    NSMutableDictionary *nb = [baseline mutableCopy]; nb[@"systolic_mmhg"] = @(s); nb[@"diastolic_mmhg"] = @(d); baseline = nb;
                }
            } else if ([name isEqualToString:@"mute_alarms"]) {
                // true/false oppure un numero di secondi 1..900
                BOOL b = YES; NSInteger secs = 0;
                if (SLNum(value)) secs = SLIntValue(value, 1, 900, @"alarms_muted_s");
                else if (hasValue) b = SLBoolValue(value, @"alarms_muted");
                NSString *srcM = [SLCommandSource current];
                if (b) [self stEvent:@"monitor" text:[@"Allarmi silenziati" stringByAppendingString:secs > 0 ? [NSString stringWithFormat:@" per %ld s", (long)secs] : @""] tag:@"alarm_mute"];
                else if (muted) [self stEvent:@"monitor" text:[srcM isEqualToString:@"cuore"] ? @"Pausa audio interrotta da un nuovo allarme letale" : @"Allarmi riattivati" tag:@"alarm_unmute"];
                muted = b;
                mutedUntil = b ? self.clock() + (secs > 0 ? (double)secs : self.muteDuration) : 0.0;
            } else if ([name isEqualToString:@"alarms_ack"]) {
                [self stEvent:@"monitor" text:@"Allarmi riconosciuti (ripristino)" tag:@"alarm_ack"];
            } else if ([name isEqualToString:@"set_oximeter"]) {
                if (![value isKindOfClass:[NSDictionary class]]) SLFail(@"value: object expected");
                NSDictionary *v = value;
                if (v[@"power"]) { BOOL b = SLBoolValue(v[@"power"], @"power"); oxiPower = b; if (!b) oxiMutedUntil = 0.0; }
                if (v[@"volume"]) oxiVolume = SLIntValue(v[@"volume"], 0, 100, @"volume");
                if (v[@"mute_s"]) { NSInteger x = SLIntValue(v[@"mute_s"], 0, 900, @"mute_s"); oxiMutedUntil = x != 0 ? self.clock() + x : 0.0; }
                if (v[@"alarm_limits"]) {
                    id lim = v[@"alarm_limits"];
                    if (![lim isKindOfClass:[NSDictionary class]]) SLFail(@"alarm_limits: object expected");
                    NSMutableDictionary *next = [oxiLimits mutableCopy];
                    NSDictionary *rg = SLOxiLimitRanges();
                    for (id kk in lim) {
                        NSString *k = [kk description];
                        NSArray *r = rg[k]; if (!r) SLFail([NSString stringWithFormat:@"alarm_limits.%@: unknown limit", k]);
                        next[k] = @(SLIntValue(lim[kk], [r[0] integerValue], [r[1] integerValue], k));
                    }
                    if ([next[@"spo2_low"] integerValue] >= [next[@"spo2_high"] integerValue] || [next[@"pr_low"] integerValue] >= [next[@"pr_high"] integerValue])
                        SLFail(@"alarm_limits: low limit must be below high limit");
                    oxiLimits = next;
                }
            } else if ([name isEqualToString:@"set_qrs_beep"]) {
                qrsBeep = SLBoolValue(value, @"qrs_beep_enabled");
            } else if ([name isEqualToString:@"set_tablet_volume"]) {
                // volume di sistema del tablet monitor, in percento: lo applica la UI (SLTabletVolumeNotification)
                tabletVolume = SLIntValue(value, 0, 100, @"tablet_volume_percent"); tabletVolumeSeq++;
                tabletPosted = tabletVolume;
            } else if ([name isEqualToString:@"set_volume"]) {
                volume = SLIntValue(value, 0, 100, @"volume_percent");
            } else if ([name isEqualToString:@"set_alarm_limits"]) {
                if (![value isKindOfClass:[NSDictionary class]] || [value count] == 0) SLFail(@"set_alarm_limits: value must be an object like {\"hr_low\":50}");
                NSDictionary *v = value;
                NSMutableDictionary *next = [limits mutableCopy];
                NSDictionary *ranges = SLLimitRanges(), *extra = SLExtraLimitRanges();   // ANDROID (IN-09)
                for (id kk in v) {
                    NSString *k = [kk description]; id x = v[kk];
                    NSArray *r = ranges[k] ?: extra[k];
                    if (!r) SLFail([NSString stringWithFormat:@"set_alarm_limits: unknown limit '%@'", k]);
                    NSNumber *xn = SLNum(x);
                    NSInteger val = ([SLOffableLimits() containsObject:k] && xn && xn.doubleValue == 0.0) ? 0 : SLIntValue(x, [r[0] integerValue], [r[1] integerValue], k);
                    next[k] = @(val);
                }
                // i limiti «sys» di prima valgono per ART e NIBP insieme (client vecchi), se non arrivano quelli separati
                for (NSString *side in @[@"low", @"high"]) if (v[[@"sys_" stringByAppendingString:side]]) {
                    NSString *sk = [@"sys_" stringByAppendingString:side];
                    if (!v[[@"art_sys_" stringByAppendingString:side]]) next[[@"art_sys_" stringByAppendingString:side]] = next[sk];
                    if (!v[[@"nibp_sys_" stringByAppendingString:side]]) next[[@"nibp_sys_" stringByAppendingString:side]] = next[sk];
                }
                for (NSString *pfx in @[@"hr", @"rr", @"etco2", @"sys", @"art_sys", @"nibp_sys"]) {
                    NSString *lo = [pfx stringByAppendingString:@"_low"], *hi = [pfx stringByAppendingString:@"_high"];
                    if ([next[lo] integerValue] >= [next[hi] integerValue]) SLFail([NSString stringWithFormat:@"set_alarm_limits: %@ must be lower than %@", lo, hi]);
                }
                for (NSString *pfx in @[@"art_map", @"nibp_map", @"temp"]) {
                    NSInteger lo = [next[[pfx stringByAppendingString:@"_low"]] integerValue], hi = [next[[pfx stringByAppendingString:@"_high"]] integerValue];
                    if (lo > 0 && hi > 0 && lo >= hi) SLFail([NSString stringWithFormat:@"set_alarm_limits: %@_low must be lower than %@_high", pfx, pfx]);
                }
                NSInteger sh = [next[@"spo2_high"] integerValue];
                if (sh > 0 && sh <= [next[@"spo2_low"] integerValue]) SLFail(@"set_alarm_limits: spo2_high must be higher than spo2_low");
                NSMutableArray *ch = [NSMutableArray new];
                NSMutableArray *sysCh = [NSMutableArray new];
                for (NSString *s in @[@"low", @"high"]) if (v[[@"sys_" stringByAppendingString:s]]) [sysCh addObject:s];
                for (NSString *k in SLLimitKeyOrder()) {
                    NSNumber *vn = next[k], *o = limits[k];
                    if (!o || !vn || [o isEqualToNumber:vn]) continue;
                    BOOL skip = NO;
                    for (NSString *s in sysCh) if ([k isEqualToString:[@"art_sys_" stringByAppendingString:s]] || [k isEqualToString:[@"nibp_sys_" stringByAppendingString:s]]) skip = YES;
                    NSString *suf = [[k componentsSeparatedByString:@"_"] lastObject];
                    if (skip && [next[[@"sys_" stringByAppendingString:suf]] isEqualToNumber:vn]) continue;
                    [ch addObject:[NSString stringWithFormat:@"%@ %@ → %@", SLLimitLabel(k), SLLimitValueText(k, o.integerValue), SLLimitValueText(k, vn.integerValue)]];
                }
                limits = next;
                if (ch.count) [self stEvent:@"monitor" text:[@"Limiti d'allarme: " stringByAppendingString:[ch componentsJoinedByString:@", "]] tag:@"alarm_limit"];
            } else if ([name isEqualToString:@"reset_alarm_limits"]) {
                if (![limits isEqualToDictionary:[SimulationState defaultAlarmLimits]]) [self stEvent:@"monitor" text:@"Limiti d'allarme riportati ai valori di serie" tag:@"alarm_limit"];
                limits = [[SimulationState defaultAlarmLimits] mutableCopy];
            } else if ([name isEqualToString:@"set_ecg_morphology"]) {
                // ANDROID (12 derivazioni 22/11)
                NSString *err = nil;
                SLEcgMorph *m = [SFEcgMorphology parse:value cur:ecgMorph error:&err];
                if (err) SLFail(err);
                [self applyEcgMorph:m log:YES];
            } else if ([name isEqualToString:@"ecg12_acquired"]) {
                NSDictionary *mp = [value isKindOfClass:[NSDictionary class]] ? value : nil;
                ecg12Count++;
                NSInteger hrShown = ![self ecgEff] ? -1 : [rhythm isEqualToString:SLRhythmVentricularFib] ? -1 : [rhythm isEqualToString:SLRhythmAsystole] ? 0 : hr;
                NSString *interp = [mp[@"interpretation"] isKindOfClass:[NSString class]] ? mp[@"interpretation"] : nil;
                if (interp.length > 160) interp = [interp substringToIndex:160];
                NSString *ml = [mp[@"layout"] isKindOfClass:[NSString class]] ? mp[@"layout"] : nil;
                if (ml.length > 40) ml = [ml substringToIndex:40];
                id nul = [NSNull null];
                ecg12Last = @{ @"seq": @(ecg12Count), @"scenario_time_s": @((long long)floor([self scenTimeNow])),
                               @"rhythm": rhythm, @"heart_rate_bpm": hrShown >= 0 ? (id)@(hrShown) : nul, @"ecg_morphology": [SFEcgMorphology describe:ecgMorph],
                               @"layout": ml ?: layout, @"interpretation": interp ?: nul, @"electrodes": @([self ecgEff]) };
                NSString *fc = ![self ecgEff] ? @"elettrodi non collegati" : hrShown < 0 ? @"FC ---" : [NSString stringWithFormat:@"FC %ld", (long)hrShown];
                [self defibLog:[NSString stringWithFormat:@"12 derivazioni acquisito (%@) — ritmo: %@; ECG: %@%@", fc, SLRhythmName(rhythm), [SFEcgMorphology describe:ecgMorph],
                                (interp.length > 0) ? [@"; referto stampato: " stringByAppendingString:interp] : @""] instructor:NO];
            } else if ([name isEqualToString:@"set_vf_amplitude"]) {
                double a = [self parseVfAmplitude:value];
                if ([rhythm isEqualToString:SLRhythmVentricularFib]) {
                    [self vfAdvance:[self simNow]];
                    if (onset && onset.vfAmpFrom > 0) [self cancelOnset];        // FV -> asistolia interrotta: resta la FV
                    if (a < 0 && vfManual > 0) vfAmp = vfManual;
                    vfManual = a;
                } else if ([onset.to isEqualToString:SLRhythmVentricularFib]) pendingVfAmp = @(a);
                else SLFail(@"set_vf_amplitude: the rhythm is not VF");
                NSDictionary *cls = @{ @"coarse": @"grossolana", @"medium": @"media", @"fine": @"fine" };
                [self defibLog:a < 0 ? @"Ampiezza della FV: automatica"
                               : [[NSString alloc] initWithFormat:@"Ampiezza della FV: %.2f mV (%@)" locale:SLItaly(), a, cls[SLVfAmplitudeClass(a)] ?: @"null"] instructor:YES];
            } else if ([name isEqualToString:@"set_art_line"]) {
                if (![value isKindOfClass:[NSDictionary class]]) SLFail(@"set_art_line: value must be an object");
                NSDictionary *mp = value;
                NSMutableArray *parts = [NSMutableArray new];
                NSInteger dk = artDampK, lv = artLevel; BOOL oc = artOcclK, zr = artZeroReq;
                if (mp[@"damping"]) { dk = [SLArtLineMath dampingIndex:mp[@"damping"]]; if (dk < 0) SLFail(@"set_art_line: damping must be optimal, over or under"); }
                if (mp[@"level_cm"]) lv = SLIntValue(mp[@"level_cm"], -40, 40, @"level_cm");
                if (mp[@"occluded"]) oc = SLBoolValue(mp[@"occluded"], @"occluded");
                if (mp[@"zero_required"]) zr = SLBoolValue(mp[@"zero_required"], @"zero_required");
                if (dk != artDampK) [parts addObject:@[@"smorzamento ottimale", @"sovrasmorzata (bolla, coagulo)", @"sottosmorzata (tubi lunghi/rigidi)"][dk]];
                if (lv != artLevel) [parts addObject:lv == 0 ? @"trasduttore all'asse flebostatico"
                    : [[NSString alloc] initWithFormat:@"trasduttore %ld cm %@ l'asse flebostatico (%+.0f mmHg)" locale:SLItaly(), (long)(lv < 0 ? -lv : lv), lv > 0 ? @"sopra" : @"sotto", [SLArtLineMath levelOffset:lv]]];
                if (oc != artOcclK) [parts addObject:oc ? @"linea occlusa (non pulsatile)" : @"linea di nuovo pervia"];
                if (zr != artZeroReq) [parts addObject:zr ? @"zero obbligatorio dopo il collegamento" : @"zero non obbligatorio"];
                if ((dk == 0 && artDampK != 0) || (!oc && artOcclK)) [techSince removeObjectForKey:@"art_line"];
                if ((dk != 0 && artDampK == 0) || (oc && !artOcclK)) techSince[@"art_line"] = @([self simNow]);
                artDampK = dk; artLevel = lv; artOcclK = oc;
                if (zr != artZeroReq) { artZeroReq = zr; if (!zr) { artZeroed = YES; cvpZeroed = YES; } }
                if (parts.count) [self stEvent:@"monitor" text:[@"Linea arteriosa: " stringByAppendingString:[parts componentsJoinedByString:@", "]] tag:@"art_line"];
            } else if ([name isEqualToString:@"art_zero"]) {
                if (!artOn && !cvpOn) SLFail(@"art_zero: no invasive pressure line connected");
                if (artZeroUntil <= self.clock()) {
                    artZeroUntil = self.clock() + 3.0; zeroBy = [SLCommandSource current] ?: @"partecipanti";
                    NSMutableArray *ls = [NSMutableArray new]; if (artOn) [ls addObject:@"ART"]; if (cvpOn) [ls addObject:@"PVC"];
                    [self stEvent:@"monitor" text:[NSString stringWithFormat:@"Azzeramento %@ avviato", [ls componentsJoinedByString:@" e "]] tag:@"art_zero_start"];
                }
            } else if ([name isEqualToString:@"art_flush"]) {
                if (!artOn) SLFail(@"art_flush: arterial line not connected");
                artFlushC = self.clock();
                NSString *res = artOcclK ? @"la curva non torna pulsatile: linea occlusa"
                    : @[@"1-2 oscillazioni: smorzamento ottimale", @"nessuna oscillazione, ritorno lento: sovrasmorzata", @"molte oscillazioni: sottosmorzata"][artDampK];
                [self stEvent:@"action" text:[@"Prova di lavaggio rapido della linea arteriosa (onda quadra): " stringByAppendingString:res] tag:@"art_flush"];
            } else if ([name isEqualToString:@"set_cvp"]) {
                if ([value isKindOfClass:[NSDictionary class]]) {
                    if (value[@"mmhg"]) { cvpV = SLIntValue(value[@"mmhg"], 0, 40, @"cvp_mmhg"); [ramps removeObjectForKey:@"cvp_mmhg"]; }
                    if (value[@"waveform"]) [self setCvpWave:value[@"waveform"] == [NSNull null] ? nil : value[@"waveform"]];
                } else { cvpV = SLIntValue(value, 0, 40, @"cvp_mmhg"); [ramps removeObjectForKey:@"cvp_mmhg"]; }
            } else if ([name isEqualToString:@"set_cvp_waveform"]) {
                [self setCvpWave:value];
            } else if ([name isEqualToString:@"set_temperature2"]) {
                NSNumber *n = SLNum(value);
                if (!n || isnan(n.doubleValue) || n.doubleValue < 25.0 || n.doubleValue > 45.0) SLFail(@"temperature2_c: value out of range [25..45]");
                temp2T = SLLround(n.doubleValue * 10.0);
            } else if ([name isEqualToString:@"set_ventilation"]) {
                if (![value isKindOfClass:[NSDictionary class]]) SLFail(@"set_ventilation: value must be an object");
                NSDictionary *mp = value;
                NSString *mode = ventModeK; NSInteger rate = ventRateV, tid = ventTidalV; BOOL disc = ventDisc;
                if (mp[@"mode"]) { id m = mp[@"mode"]; if (![m isKindOfClass:[NSString class]] || ![@[@"spontaneous", @"ventilator", @"bag"] containsObject:m]) SLFail(@"set_ventilation: mode must be spontaneous, ventilator or bag"); mode = m; }
                if (mp[@"rate_rpm"]) rate = SLIntValue(mp[@"rate_rpm"], 4, 40, @"rate_rpm");
                if (mp[@"tidal_ml"]) tid = SLIntValue(mp[@"tidal_ml"], 200, 1000, @"tidal_ml");
                if (mp[@"disconnected"]) disc = SLBoolValue(mp[@"disconnected"], @"disconnected");
                if (mp[@"advanced_airway"]) airwayAdv = SLBoolValue(mp[@"advanced_airway"], @"advanced_airway");
                if (mp[@"arrest_rate_rpm"]) { NSInteger a = SLIntValue(mp[@"arrest_rate_rpm"], 0, 30, @"arrest_rate_rpm"); if (a >= 1 && a <= 5) SLFail(@"arrest_rate_rpm: 0 or 6-30"); ventArrestRate = a; }
                if (mp[@"etco2_cpr_display"]) {   // ANDROID (EtCO2 visibile 24/11)
                    id d = mp[@"etco2_cpr_display"];
                    if (![d isKindOfClass:[NSString class]] || ![@[@"auto", @"30_2", @"always", @"realistic"] containsObject:d]) SLFail(@"set_ventilation: etco2_cpr_display must be auto, 30_2, always or realistic");
                    if (![d isEqualToString:co2Display]) {
                        co2Display = d; co2AutoNext = 0.0; co2AutoSecond = NO;
                        NSString *t = [d isEqualToString:@"auto"] ? @"ventilazioni automatiche (30:2 con maschera, 10/min con via aerea avanzata)"
                                    : [d isEqualToString:@"30_2"] ? @"ventilazioni automatiche 30:2" : [d isEqualToString:@"always"] ? @"sempre visibile" : @"ventilazioni a mano («Ventila»)";
                        [self stEvent:@"action" text:[@"EtCO₂ in arresto: " stringByAppendingString:t] tag:@"vent" by:@"cuore" extra:nil];
                    }
                }
                if (![mode isEqualToString:@"ventilator"]) disc = NO;
                BOOL pulse = [self effectivePulse];
                double oldVA = [self ventAuto] ? [self ventMinuteAlv:ventRateV tidal:ventTidalV] : [self ventMinuteAlv:MAX(1, rr) tidal:450];
                NSString *was = ventModeK; BOOL wasDisc = ventDisc; NSInteger wasRate = ventRateV, wasTid = ventTidalV;
                ventModeK = mode; ventRateV = rate; ventTidalV = tid; ventDisc = disc;
                if ([mode isEqualToString:@"ventilator"]) {
                    if (![was isEqualToString:@"ventilator"] || (wasDisc && !disc)) ventStart = self.clock();
                    if (disc) { [ramps removeObjectForKey:@"respiratory_rate_rpm"]; rr = 0; }
                    else {
                        if (!pulse && autoPhysio && ventArrestRate > 0 && !mp[@"rate_rpm"]) { if (ventPreArrest == 0) ventPreArrest = ventRateV; ventRateV = ventArrestRate; }
                        [ramps removeObjectForKey:@"respiratory_rate_rpm"]; rr = ventRateV;
                        if (pulse) [self ventCoupleEtco2:oldVA new:[self ventMinuteAlv:ventRateV tidal:ventTidalV]];
                    }
                } else if ([was isEqualToString:@"ventilator"] && [mode isEqualToString:@"spontaneous"] && rr < 1 && pulse) rr = 0;
                NSString *txt = nil;
                if ([mode isEqualToString:@"ventilator"] && disc) txt = @"Ventilatore SCOLLEGATO dal paziente";
                else if ([mode isEqualToString:@"ventilator"] && (![was isEqualToString:mode] || wasDisc)) txt = [NSString stringWithFormat:@"Paziente in ventilazione meccanica: %ld/min, %ld ml", (long)ventRateV, (long)ventTidalV];
                else if ([mode isEqualToString:@"ventilator"] && (wasRate != ventRateV || wasTid != ventTidalV)) txt = [NSString stringWithFormat:@"Ventilatore: %ld/min, %ld ml", (long)ventRateV, (long)ventTidalV];
                else if ([mode isEqualToString:@"bag"] && ![was isEqualToString:mode]) txt = [@"Ventilazione con pallone" stringByAppendingString:airwayAdv ? @" su via aerea avanzata" : @""];
                else if ([mode isEqualToString:@"spontaneous"] && ![was isEqualToString:mode]) txt = @"Respiro spontaneo (ventilazione assistita sospesa)";
                if (txt) [self stEvent:@"action" text:txt tag:@"vent"];
            } else if ([name isEqualToString:@"set_ppv"]) {
                ppvSet = (SLEq(value, @"auto") || value == nil) ? -1.0 : (double)SLIntValue(value, 0, 30, @"ppv_percent");
            } else if ([name isEqualToString:@"set_alarm_delays"]) {
                if (![value isKindOfClass:[NSDictionary class]]) SLFail(@"set_alarm_delays: value must be an object");
                NSMutableDictionary *next = [alarmDelays mutableCopy];
                for (id kk in value) { NSString *k = [kk description]; if (!SLDefaultAlarmDelays()[k]) SLFail([NSString stringWithFormat:@"set_alarm_delays: unknown parameter '%@'", k]); next[k] = @(SLIntValue(value[kk], 0, 60, k)); }
                NSMutableArray *ch = [NSMutableArray new];
                for (NSString *k in SLDefaultAlarmDelayKeys()) if (next[k] && ![alarmDelays[k] isEqual:next[k]]) [ch addObject:[NSString stringWithFormat:@"%@ %@ s", k, next[k]]];
                alarmDelays = next;
                if (ch.count) [self stEvent:@"monitor" text:[@"Ritardi d'allarme: " stringByAppendingString:[ch componentsJoinedByString:@", "]] tag:@"alarm_delay"];
            } else if ([name isEqualToString:@"set_ecg_electrode"]) {
                NSString *v = (value == nil || SLEq(value, @"none")) ? nil : ([value isKindOfClass:[NSString class]] ? value : nil);
                if (v && ![@[@"ra", @"la", @"ll", @"v"] containsObject:v]) SLFail(@"set_ecg_electrode: ra, la, ll, v or none");
                if (!(v == ecgElOff || [v isEqualToString:ecgElOff])) { if (v) techSince[@"ecg_electrode"] = @([self simNow]); else [techSince removeObjectForKey:@"ecg_electrode"]; }
                ecgElOff = v;
            } else if ([name isEqualToString:@"set_ecg_noise"]) {
                NSInteger v = SLIsBool(value) ? ([value boolValue] ? 1 : 0) : SLIntValue(value, 0, 2, @"ecg_noise");
                if ((v > 0) != (ecgNoiseK > 0)) { if (v > 0) techSince[@"ecg_noise"] = @([self simNow]); else [techSince removeObjectForKey:@"ecg_noise"]; }
                ecgNoiseK = v;
            } else if ([name isEqualToString:@"set_limb_reversal"]) {
                limbRev = SLBoolValue(value, @"limb_reversal");
            } else if ([name isEqualToString:@"set_tech_resolvable"]) {
                techResolv = SLBoolValue(value, @"tech_resolvable");
            } else if ([name isEqualToString:@"resolve_technical"]) {
                // ANDROID (IN-12): il distrattore si spegne solo se la regia lo ha reso risolvibile (dalla regia sempre)
                NSDictionary *mp = [value isKindOfClass:[NSDictionary class]] ? value : nil;
                id kv = (mp && mp[@"kind"] && mp[@"kind"] != [NSNull null]) ? mp[@"kind"] : value;
                if (![kv isKindOfClass:[NSString class]]) SLFail(@"resolve_technical: kind required");
                NSString *kind = kv;
                NSString *src = [SLCommandSource current];
                if (src == nil && !techResolv) SLFail(@"resolve_technical: not enabled for this scenario");
                BOOL done = YES;
                if ([kind isEqualToString:@"spo2_signal"]) { if (spo2Valid) done = NO; spo2Valid = YES; }
                else if ([kind isEqualToString:@"ecg_electrode"]) { if (ecgElOff == nil) done = NO; ecgElOff = nil; }
                else if ([kind isEqualToString:@"ecg_noise"]) { if (ecgNoiseK == 0) done = NO; ecgNoiseK = 0; }
                else if ([kind isEqualToString:@"art_line"]) { if (artDampK == 0 && !artOcclK) done = NO; artDampK = 0; artOcclK = NO; }
                else {
                    if (![SLTechnicalAlarmKinds() containsObject:kind]) SLFail([NSString stringWithFormat:@"resolve_technical: unknown kind '%@'", kind]);
                    if (![techAlarms containsObject:kind]) done = NO; else [techAlarms removeObject:kind];
                    if ([kind isEqualToString:@"nibp_cuff_error"] && nibpStatus == SLNibpError && nibpOn) { nibpStatus = SLNibpIdle; nibpError = nil; }
                }
                if (done) {
                    NSNumber *t0 = techSince[kind]; [techSince removeObjectForKey:kind];
                    NSInteger dt = t0 ? MAX(0, SLLround([self simNow] - t0.doubleValue)) : -1;
                    NSString *tx = [[self techName:kind] stringByAppendingString:dt >= 0 ? [NSString stringWithFormat:@" dopo %ld:%02ld", (long)(dt / 60), (long)(dt % 60)] : @""];
                    [self stEvent:@"action" text:tx tag:@"tech_resolved" by:([SLCommandSource current] ?: @"partecipanti")
                            extra:@{ @"kind": kind, @"after_s": dt >= 0 ? (id)@(dt) : [NSNull null] }];
                }
            } else if ([name isEqualToString:@"set_labs"]) {
                if (![value isKindOfClass:[NSDictionary class]]) SLFail(@"set_labs: value must be an object");
                NSMutableDictionary *next = [labs mutableCopy]; NSMutableArray *txt = [NSMutableArray new];
                NSDictionary *fields = SLLabFields();
                for (id kk in value) {
                    NSString *k = [kk description]; NSArray *f = fields[k];
                    if (!f) SLFail([NSString stringWithFormat:@"set_labs: unknown field '%@'", k]);
                    id x = value[kk];
                    if (x == [NSNull null]) { [next removeObjectForKey:k]; continue; }
                    NSNumber *n = SLNum(x); double lo = [f[0] doubleValue], hi = [f[1] doubleValue];
                    if (!n || isnan(n.doubleValue) || n.doubleValue < lo || n.doubleValue > hi)
                        SLFail([NSString stringWithFormat:@"set_labs: %@ out of range [%@..%@]", k, SLKDouble(lo), SLKDouble(hi)]);
                    next[k] = @(n.doubleValue); [txt addObject:SLLabText(k, n.doubleValue)];
                }
                labs = next;
                if (txt.count) [self stEvent:@"patient" text:[@"Esami/bilancio: " stringByAppendingString:[txt componentsJoinedByString:@", "]] tag:@"labs"];
            } else if ([name isEqualToString:@"transition"]) {
                [self transition:value apply:YES];
            } else if ([name isEqualToString:@"cancel_transitions"]) {
                if ([value isKindOfClass:[NSArray class]]) { for (id k in value) if ([k isKindOfClass:[NSString class]]) [ramps removeObjectForKey:k]; }
                else if (hasValue) SLFail(@"cancel_transitions: value must be an array of parameter names");
                else [ramps removeAllObjects];
            } else if ([name isEqualToString:@"run_chain"]) {
                id steps = [value isKindOfClass:[NSDictionary class]] ? value[@"steps"] : nil;
                if (![steps isKindOfClass:[NSArray class]] || [steps count] == 0 || [steps count] > 40) SLFail(@"run_chain: value.steps must be an array of 1..40 steps");
                NSArray *sa = steps;
                for (NSUInteger i = 0; i < sa.count; i++) {
                    id st = sa[i];
                    if (![st isKindOfClass:[NSDictionary class]]) SLFail([NSString stringWithFormat:@"run_chain: step %lu is not an object", (unsigned long)(i + 1)]);
                    if (st[@"wait_s"]) SLIntValue(st[@"wait_s"] == [NSNull null] ? nil : st[@"wait_s"], 0, 3600, @"wait_s");
                    @try { [self transition:st apply:NO]; }
                    @catch (NSException *e2) {
                        if (![e2.name isEqualToString:kSLCmdErrorName]) @throw;
                        SLFail([NSString stringWithFormat:@"run_chain: step %lu: %@", (unsigned long)(i + 1), e2.reason]);
                    }
                }
                chainSteps = [sa copy];
                id nm = value[@"name"];
                chainName = [nm isKindOfClass:[NSString class]] ? [nm substringToIndex:MIN([nm length], (NSUInteger)60)] : @"catena";
                chainIndex = 0; chainWaiting = YES; chainPhaseStart = [self simNow]; chainActive = YES;
                [self advanceChainAt:chainPhaseStart];
            } else if ([name isEqualToString:@"stop_chain"]) {
                chainActive = NO; [ramps removeAllObjects];
            } else if ([name isEqualToString:@"set_auto_physiology"]) {
                BOOL b = SLBoolValue(value, @"auto_physiology");
                autoPhysio = b; if (!b) baseline = nil;
                co2LastAt = 0.0; co2Manual = NO;
            } else if ([name isEqualToString:@"set_alarm_enabled"]) {
                id pk = [value isKindOfClass:[NSDictionary class]] ? value[@"param"] : nil;
                if (![pk isKindOfClass:[NSString class]] || !alarmOn[pk]) SLFail(@"set_alarm_enabled: param must be one of hr, spo2, art, nibp, rr, etco2, temp");
                BOOL b = SLBoolValue(value[@"enabled"], @"enabled");
                NSString *nm = @{ @"hr": @"FC", @"spo2": @"SpO₂", @"art": @"ART", @"nibp": @"NIBP", @"rr": @"FR", @"etco2": @"EtCO₂", @"temp": @"temperatura" }[pk] ?: pk;
                if ([alarmOn[pk] boolValue] != b) [self stEvent:@"monitor" text:[NSString stringWithFormat:b ? @"Allarme %@ riattivato" : @"Allarme %@ spento", nm] tag:b ? @"alarm_enabled" : @"alarm_disabled"];
                alarmOn[pk] = @(b);
            } else if ([name isEqualToString:@"ventilate"]) {
                if (!(cpr || rr < 1 || [self co2ModelOn] || [ventModeK isEqualToString:@"bag"])) SLFail(@"ventilate: the patient is breathing on his own (only during CPR or apnoea)");
                [self insufflate:[self simNow]];
            } else if ([name isEqualToString:@"set_cpr"]) {
                BOOL b = SLBoolValue(value, @"cpr_active");
                if (b != cpr) {
                    if (!b) cprStoppedAt = [self simNow];
                    if (b && noShockAt > 0) {                          // ANDROID (25/11)
                        [self defibLog:[NSString stringWithFormat:@"Shock non consigliato: RCP ripresa dopo %ld s", (long)SLLround(MAX(0.0, [self simNow] - noShockAt))] instructor:YES];
                        noShockAt = 0.0;
                    }
                    [self co2Advance:[self simNow]];
                    cpr = b;
                    if (autoPhysio && ![self effectivePulse] && ![self ventAuto]) {
                        if (b) [self rampParam:@"respiratory_rate_rpm" to:10 duration:5.0]; else [self rampParam:@"respiratory_rate_rpm" to:0 duration:5.0];
                    }
                }
            } else if ([name isEqualToString:@"set_nibp_interval"]) {
                NSInteger v = SLIntValue(value, 0, 60, @"nibp_interval_min");
                if (![[SimulationState nibpIntervals] containsObject:@(v)]) SLFail(@"nibp_interval_min: allowed 0,1,2,3,5,10,15,30,60");
                NSInteger wasInt = nibpInterval;
                nibpInterval = v; nibpNext = v > 0 ? [self simNow] + v * 60.0 : 0.0;
                if (v > 0 && wasInt == 0 && nibpOn && nibpStatus != SLNibpMeasuring) {   // ANDROID (IN-19)
                    nibpStatus = SLNibpMeasuring; nibpError = nil; nibpMotionHit = (motion == 2); nibpStartedAt = [self simNow]; nibpCuffOK = nibpOn;
                    nibpTarget = MAX(140.0, sys + 30.0);
                    nibpEnd = ([self effectivePulse] && sys > 0) ? MAX(20.0, dia - 12.0) : 20.0;
                }
            } else if ([name isEqualToString:@"set_simulation_running"]) {
                BOOL b = SLBoolValue(value, @"simulation_running");
                if (b && !scenStarted) [self startScenario];
                else if (b != running) {
                    if (b) { scenSince = scenStarted ? self.clock() : 0.0; }
                    else if (scenSince > 0) { scenAccum += self.clock() - scenSince; scenSince = 0.0; }
                    if (!b) pausedAt = self.clock();
                    else { if (pausedAt > 0) [self shiftClinicalTimes:self.clock() - pausedAt]; pausedAt = 0.0; }
                }
                running = b;
                if (b) scenEnded = NO;
            } else if ([name isEqualToString:@"end_scenario"]) {
                if (running) {
                    if (scenSince > 0) { scenAccum += self.clock() - scenSince; scenSince = 0.0; }
                    pausedAt = self.clock();
                    running = NO;
                }
                scenEnded = YES;
            } else if ([name isEqualToString:@"start_scenario"]) {
                cprRateShow = NO;                                           // 05/12: l'indicatore RCP generico vale per uno scenario
                [self startScenario];
            } else if ([name isEqualToString:@"reset_clock"]) {
                scenAccum = 0.0; scenSince = (running && scenStarted) ? self.clock() : 0.0;
                scenEnded = NO;
            } else if ([name isEqualToString:@"reset_scenario"]) {
                [self resetValues];
                self.devicePowered = NO;   // il reset spegne sempre il monitor (torna lo standby)
            } else {
                SLFail([NSString stringWithFormat:@"unknown command '%@'", name]);
            }
            [self cprMetricsCheck];
            revision++;
        }
        @catch (NSException *e) {
            if (![e.name isEqualToString:kSLCmdErrorName]) @throw;
            if (error) *error = e.reason;
            return NO;
        }
    }
    // fuori dal lock: la UI applica il volume di sistema del tablet
    if (tabletPosted >= 0) {
        NSInteger pct = tabletPosted;
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:SLTabletVolumeNotification object:self userInfo:@{ @"percent": @(pct) }];
        });
    }
    return YES;
}

//@@CONTINUA@@
@end
