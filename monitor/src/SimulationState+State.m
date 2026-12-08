// Portato da core-state/.../SimulationState.kt righe 2628–3087 e 3728–3989 (cuore Android) — back-port 04/12/2026
// Salvataggio/ripristino, istantanea, validateTransition, NIBP, tick e stateDictionary.
// Categoria di SimulationState: ivar in SimulationState+Private.h.
#import "SimulationState+Private.h"
#import "SimulationState+Drugs.h"   // 05/12 farmaci
#import "SFRhythmOnset.h"
#import "SFEcgMorphology.h"
#import "SFFunzioni2211.h"
#import "SFMonitorNumerics.h"
#import "SFWallClock.h"
#import "SFLayoutCatalog.h"


// lettori con controllo e ripiego (come in SimulationState+Defib.m)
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
    return MAX(1e-6, now + MAX(-86400.0, MIN(86400.0, v.doubleValue)));
}
static NSString *rS(NSDictionary *m, NSString *k) { id v = m[k]; return [v isKindOfClass:[NSString class]] ? v : nil; }

@implementation SimulationState (State)

- (NSDictionary *)exportState {
    @synchronized(self) {
        [self cprAccrue];
        double now = self.clock();
        id nul = [NSNull null];
        id (^rel)(double) = ^id(double t) { return t > 0 ? (id)@(t - now) : nul; };
        NSDictionary *sim = @{ @"running": @(running), @"paused_at": rel(pausedAt), @"scenario_time_s": @([self scenTimeNow]),
            @"device_powered": @(self.devicePowered), @"power_by": self.powerBy, @"revision": @(revision), @"ended": @(scenEnded),
            @"started": @(scenStarted) };                                // ANDROID (avvio scenario 22/11)
        NSDictionary *sensors = @{ @"ecg": @(ecgOn), @"spo2": @(spo2On), @"nibp": @(nibpOn), @"etco2": @(etco2On), @"art": @(artOn),
            @"temp": @(tempOn), @"pads": @(padsOn), @"pads_cable": @(padsCable), @"pads_poor": @(padsPoor), @"pads_ped": @(padsPed),
            @"aed_child": @(aedChild), @"oxi": @(oxiOn), @"oxi_power": @(oxiPower), @"sites": [sites copy],
            @"spo2_stage": @(spo2Stage), @"spo2_conn_at": rel(spo2ConnAt), @"oxi_conn_at": rel(oxiConnAt),
            @"spo2_delay": @(spo2Delay), @"vehicle": @(vehicle), @"tech_alarms": techAlarms.array, @"touch_until": rel(touchUntil),
            @"ever_on": everOn.array };
        NSDictionary *nibp = @{ @"status": @(nibpStatus), @"error": nibpError ?: nul, @"started_at": rel(nibpStartedAt),
            @"target": @(nibpTarget), @"end": @(nibpEnd), @"cuff_ok": @(nibpCuffOK), @"last_sys": @(nibpLastSys), @"last_dia": @(nibpLastDia),
            @"measured_at_ms": nibpMeasuredAt ? (id)@((long long)([nibpMeasuredAt timeIntervalSince1970] * 1000.0)) : nul,
            @"motion_hit": @(nibpMotionHit), @"interval": @(nibpInterval), @"next": rel(nibpNext) };
        NSDictionary *monitor = @{ @"limits": [limits copy], @"alarm_on": [alarmOn copy],
            @"volume": @(volume), @"qrs_beep": @(qrsBeep), @"muted": @(muted), @"muted_until": rel(mutedUntil),
            @"crt_on": @(crtOn), @"crt_seq": @(crtSeq), @"oxi_limits": [oxiLimits copy],
            @"oxi_volume": @(oxiVolume), @"oxi_muted_until": rel(oxiMutedUntil) };
        NSMutableArray *evs = [NSMutableArray new]; for (NSDictionary *e in dEvents) [evs addObject:[e copy]];
        NSDictionary *defib = @{ @"mode": @(dMode), @"energy": @(dEnergy), @"charged_energy": @(dChargedEnergy),
            @"charge": @(dCharge), @"charge_start": rel(dChargeStart), @"charge_dur": @(dChargeDur), @"ready_at": rel(dReadyAt),
            @"sync": @(dSync), @"sync_pending": @(dSyncPending), @"sync_since": rel(dSyncSince),
            @"aed_phase": @(aedPhase), @"aed_phase_start": rel(aedPhaseStart), @"aed_advised": @(aedAdvised), @"aed_motion": @(aedMotion),
            @"aed_await": @(aedAwait), @"aed_await_said_at": rel(aedAwaitSaidAt), @"aed_motion_since": rel(aedMotionSince),
            @"aed_motion_override": @(aedMotionOverride), @"aed_motion_said_at": rel(aedMotionSaidAt), @"pads_poor_said_at": rel(padsPoorSaidAt),
            @"cpr_fb_at": rel(cprFbAt), @"cpr_fb_bad": @(cprFbBad), @"note": dNote ?: nul, @"note_at": rel(dNoteAt), @"voice": dVoice ?: nul,
            @"prompt_seq": @(dPromptSeq), @"shocks": @(dShocks), @"last_energy": @(dLastEnergy),
            @"last_shock": rel(dLastShock), @"session": rel(dSession), @"last_sync": @(dLastSync),
            @"pace_rate": @(pRate), @"pace_out": @(pOut), @"pace_demand": @(pDemand), @"pace_run": @(pRun), @"pace_paused": @(pPaused),
            @"events": evs, @"ev_seq": @(dEvSeq),
            @"decision": @(dDecision), @"decision_from": dDecisionFrom ?: nul, @"decision_shock": @(dDecisionShock),
            @"decision_energy": @(dDecisionEnergy), @"decision_sync": @(dDecisionSync),
            @"config": [dCfg copy], @"seq_idx": @(seqIdx) };
        NSDictionary *chain = @{ @"active": @(chainActive), @"waiting": @(chainWaiting), @"name": chainName ?: nul,
            @"index": @(chainIndex), @"phase_start": rel(chainPhaseStart), @"steps": chainSteps ? [chainSteps copy] : nul };
        NSMutableArray *shs = [NSMutableArray new]; for (NSDictionary *e in cmShocks) [shs addObject:[e copy]];
        NSDictionary *metrics = @{ @"arrest": @(cmArrest), @"cpr": @(cmCpr), @"stopped_at": rel(cprStoppedAt),
            @"shock_at": rel(cmShockAt), @"shocks": shs, @"pending_n": cmPending[@"n"] ?: nul };
        return @{ @"format": @(kExportFormat), @"saved_at_ms": @((long long)([[NSDate date] timeIntervalSince1970] * 1000.0)), @"device_id": self.deviceId,
            @"layout": layout, @"patient": [self exportPatient:now], @"sim": sim, @"sensors": sensors, @"nibp": nibp,
            @"monitor": monitor, @"defib": defib, @"chain": chain, @"cpr_metrics": metrics,
            // ANDROID (guasti 22/11)
            @"device_faults": @{ @"kinds": faults.array, @"beep": @(faultBeepOn), @"batt_shocks": @(battShocks),
                                 @"batt_on_s": @(battOnS), @"batt_replaced_say": @(battReplacedSay) },
            // ANDROID (ora 22/11): scarto dell'ora del controller
            @"wall_clock": @{ @"synced": @(wallSynced), @"offset_ms": @(wallOffsetMs) } };
    }
}

- (BOOL)restoreState:(NSDictionary *)state error:(NSString **)error {
    NSNumber *fmt = SLNum(state[@"format"]);
    if (!fmt || fmt.longLongValue != kExportFormat) { if (error) *error = @"restore: unsupported format"; return NO; }
    NSDictionary *p = [state[@"patient"] isKindOfClass:[NSDictionary class]] ? state[@"patient"] : nil;
    if (!p) { if (error) *error = @"restore: patient missing"; return NO; }
    @synchronized(self) {
        double now = self.clock();
        [self resetValues];
        NSDictionary *(^M)(NSString *) = ^NSDictionary *(NSString *k) { id v = state[k]; return [v isKindOfClass:[NSDictionary class]] ? v : @{}; };
        NSString *lay = rS(state, @"layout");
        if (lay && [[SimulationState supportedLayouts] containsObject:lay]) layout = lay;
        // configurazione del defibrillatore: chiave per chiave con la stessa validazione di set_defib_config
        NSDictionary *df = M(@"defib");
        if ([df[@"config"] isKindOfClass:[NSDictionary class]]) {
            NSDictionary *cfgIn = df[@"config"];
            for (id k in cfgIn) {
                if ([k isKindOfClass:[NSString class]] && ![k isEqualToString:@"sync_off_after_shock"]) {
                    @try { [self defibCommand:@"set_defib_config" value:@{ k: cfgIn[k] }]; }
                    @catch (NSException *e) { if (![e.name isEqualToString:kSLCmdErrorName]) @throw; /* valore non valido: resta quello di serie */ }
                }
            }
        }
        [self restorePatient:p now:now];
        // ANDROID (guasti 22/11): malfunzionamenti PRIMA dell'accensione (la batteria esaurita la impedisce)
        NSDictionary *fz = M(@"device_faults");
        id kinds = fz[@"kinds"];
        if ([kinds isKindOfClass:[NSArray class]]) for (id k in kinds)
            if ([k isKindOfClass:[NSString class]] && [SLDeviceFaultKinds() containsObject:k] && ![k isEqualToString:@"pads_unplugged"] && ![k isEqualToString:@"pads_poor_contact"]) [faults addObject:k];
        NSMutableArray *bk = [NSMutableArray new];
        for (NSString *b in SLDeviceFaultBattery()) if ([faults containsObject:b]) [bk addObject:b];
        for (NSUInteger i = 1; i < bk.count; i++) [faults removeObject:bk[i]];   // esclusivi: resta il primo
        faultBeepOn = rB(fz, @"beep", YES); battShocks = rI(fz, @"batt_shocks", -1, -1, 100);
        if (![faults containsObject:@"battery_low"] && ![faults containsObject:@"battery_replace"]) battShocks = -1;
        battOnS = rD(fz, @"batt_on_s", 0.0, 0.0, kBatteryReplaceShutdownS); battReplacedSay = rB(fz, @"batt_replaced_say", NO);
        [self updatePowerBlock];
        // ANDROID (ora 22/11): ora sincronizzata con il controller (se c'era)
        NSDictionary *wc = M(@"wall_clock");
        NSNumber *wOff = SLNum(wc[@"offset_ms"]);
        if (rB(wc, @"synced", NO) && wOff && isfinite(wOff.doubleValue) && fabs(wOff.doubleValue) < 4.0e12) {
            wallOffsetMs = (int64_t)llround(wOff.doubleValue); wallSynced = YES; [SFWallClock apply:wallOffsetMs isSynced:YES];
        }
        // simulazione
        NSDictionary *sm = M(@"sim");
        running = rB(sm, @"running", YES);
        if (!running) { double pa = rAbs(sm, @"paused_at", now); pausedAt = pa > 0 ? pa : now; } else pausedAt = 0.0;
        scenEnded = !running && rB(sm, @"ended", NO);               // ANDROID (fine scenario 22/11)
        // ANDROID (avvio scenario 22/11): un salvataggio senza "started" (versione di prima) era sempre avviato
        scenStarted = rB(sm, @"started", YES) || scenEnded;
        scenAccum = scenStarted ? rD(sm, @"scenario_time_s", 0.0, 0.0, 864000.0) : 0.0;
        scenSince = (running && scenStarted) ? now : 0.0;
        self.devicePowered = rB(sm, @"device_powered", NO);
        NSString *pb = rS(sm, @"power_by");
        self.powerBy = ([pb isEqualToString:@"istruttore"] || [pb isEqualToString:@"partecipanti"]) ? pb : @"partecipanti";
        // sensori
        NSDictionary *se = M(@"sensors");
        ecgOn = rB(se, @"ecg", NO); spo2On = rB(se, @"spo2", NO); nibpOn = rB(se, @"nibp", NO); etco2On = rB(se, @"etco2", NO);
        artOn = rB(se, @"art", NO); tempOn = rB(se, @"temp", NO); padsOn = rB(se, @"pads", NO); padsCable = rB(se, @"pads_cable", YES);
        padsPoor = rB(se, @"pads_poor", NO); padsPed = rB(se, @"pads_ped", NO); aedChild = rB(se, @"aed_child", NO);
        oxiOn = rB(se, @"oxi", NO); oxiPower = rB(se, @"oxi_power", NO);
        NSCharacterSet *bad = [[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789_"] invertedSet];
        sites = [NSMutableDictionary new];
        if ([se[@"sites"] isKindOfClass:[NSDictionary class]]) {
            NSDictionary *si = se[@"sites"];
            for (id k in si) { id v = si[k];
                if ([k isKindOfClass:[NSString class]] && [[SimulationState supportedSensors] containsObject:k] && [v isKindOfClass:[NSString class]] &&
                    [v length] > 0 && [v length] <= 24 && [v rangeOfCharacterFromSet:bad].location == NSNotFound) sites[k] = v; }
        }
        spo2Stage = rI(se, @"spo2_stage", 3, 1, 3); spo2ConnAt = rAbs(se, @"spo2_conn_at", now); oxiConnAt = rAbs(se, @"oxi_conn_at", now);
        spo2Delay = rI(se, @"spo2_delay", spo2Delay, 0, 120); vehicle = rB(se, @"vehicle", NO); spo2AcqLen = (double)spo2Delay;
        hemoPulse = nil;                                     // ANDROID (EM-07): si riallinea al primo tick, senza reazioni
        techAlarms = [NSMutableOrderedSet new];
        if ([se[@"tech_alarms"] isKindOfClass:[NSArray class]]) for (id x in se[@"tech_alarms"]) if ([x isKindOfClass:[NSString class]] && [SLTechnicalAlarmKinds() containsObject:x]) [techAlarms addObject:x];
        touchUntil = rAbs(se, @"touch_until", now);
        everOn = [NSMutableOrderedSet new];                  // ANDROID (IN-01)
        if ([se[@"ever_on"] isKindOfClass:[NSArray class]]) for (id x in se[@"ever_on"]) if ([x isKindOfClass:[NSString class]]) [everOn addObject:x];
        if (ecgOn) [everOn addObject:SLSensorECG]; if (spo2On) [everOn addObject:SLSensorSpO2]; if (artOn) [everOn addObject:SLSensorART];
        // NIBP
        NSDictionary *nb = M(@"nibp");
        nibpStatus = (SLNibpStatus)rI(nb, @"status", SLNibpIdle, SLNibpIdle, SLNibpError);
        NSString *ne = rS(nb, @"error");
        nibpError = ([ne isEqualToString:@"cuff"] || [ne isEqualToString:@"no_pulse"] || [ne isEqualToString:@"motion"]) ? ne : nil;
        if (nibpStatus == SLNibpError && nibpError == nil) nibpError = @"cuff";
        nibpStartedAt = rAbs(nb, @"started_at", now);
        if (nibpStatus == SLNibpMeasuring && nibpStartedAt <= 0) nibpStartedAt = now;
        nibpTarget = rD(nb, @"target", 140.0, 20.0, 400.0); nibpEnd = rD(nb, @"end", 20.0, 0.0, 400.0); nibpCuffOK = rB(nb, @"cuff_ok", nibpOn);
        nibpLastSys = rI(nb, @"last_sys", -1, -1, kSysMax); nibpLastDia = rI(nb, @"last_dia", -1, -1, kDiaMax);
        NSNumber *ma = SLNum(nb[@"measured_at_ms"]);
        nibpMeasuredAt = ma ? [NSDate dateWithTimeIntervalSince1970:ma.longLongValue / 1000.0] : nil;
        nibpMotionHit = rB(nb, @"motion_hit", NO);
        nibpInterval = rI(nb, @"interval", 0, 0, 60); if (![[SimulationState nibpIntervals] containsObject:@(nibpInterval)]) nibpInterval = 0;
        if (nibpInterval > 0) { double nx = rAbs(nb, @"next", now); nibpNext = nx > 0 ? nx : now + nibpInterval * 60.0; } else nibpNext = 0.0;
        // monitor
        NSDictionary *mo = M(@"monitor");
        if ([mo[@"limits"] isKindOfClass:[NSDictionary class]]) {
            NSDictionary *lm = mo[@"limits"];
            NSMutableDictionary *next = [[SimulationState defaultAlarmLimits] mutableCopy];
            NSDictionary *lr = SLLimitRanges();
            for (NSString *k in lr) { NSArray *rg = lr[k]; NSNumber *d = next[k] ?: rg[0]; next[k] = @(rI(lm, k, d.integerValue, [rg[0] integerValue], [rg[1] integerValue])); }
            NSDictionary *xr = SLExtraLimitRanges();
            for (NSString *k in xr) {   // ANDROID (IN-09)
                NSNumber *xn = SLNum(lm[k]); if (!xn) continue;
                NSInteger x = xn.integerValue; NSArray *rg = xr[k];
                if ((x == 0 && [SLOffableLimits() containsObject:k]) || (x >= [rg[0] integerValue] && x <= [rg[1] integerValue])) next[k] = @(x);
            }
            BOOL good = YES;
            for (NSString *pfx in @[@"hr", @"rr", @"etco2", @"sys"])
                if ([next[[pfx stringByAppendingString:@"_low"]] integerValue] >= [next[[pfx stringByAppendingString:@"_high"]] integerValue]) good = NO;
            limits = good ? next : [[SimulationState defaultAlarmLimits] mutableCopy];
        }
        if ([mo[@"alarm_on"] isKindOfClass:[NSDictionary class]]) {
            NSDictionary *ao = mo[@"alarm_on"];
            for (id k in ao) if ([k isKindOfClass:[NSString class]] && alarmOn[k] && SLIsBool(ao[k])) alarmOn[k] = @([ao[k] boolValue]);
        }
        volume = rI(mo, @"volume", volume, 0, 100); qrsBeep = rB(mo, @"qrs_beep", qrsBeep);
        muted = rB(mo, @"muted", NO); mutedUntil = muted ? rAbs(mo, @"muted_until", now) : 0.0;
        crtOn = rB(mo, @"crt_on", crtOn); crtSeq = rI(mo, @"crt_seq", crtSeq, 0, NSIntegerMax);
        if ([mo[@"oxi_limits"] isKindOfClass:[NSDictionary class]]) {
            NSDictionary *lm = mo[@"oxi_limits"];
            NSMutableDictionary *next = [[SimulationState defaultOximeterLimits] mutableCopy];
            NSDictionary *orr = SLOxiLimitRanges();
            for (NSString *k in orr) { NSArray *rg = orr[k]; NSNumber *d = next[k] ?: rg[0]; next[k] = @(rI(lm, k, d.integerValue, [rg[0] integerValue], [rg[1] integerValue])); }
            oxiLimits = ([next[@"spo2_low"] integerValue] < [next[@"spo2_high"] integerValue] && [next[@"pr_low"] integerValue] < [next[@"pr_high"] integerValue])
                ? next : [[SimulationState defaultOximeterLimits] mutableCopy];
        }
        oxiVolume = rI(mo, @"oxi_volume", oxiVolume, 0, 100); oxiMutedUntil = rAbs(mo, @"oxi_muted_until", now);
        // defibrillatore
        dMode = (SLDefibMode)rI(df, @"mode", SLDefibOff, SLDefibOff, SLDefibPacer);
        dEnergy = rI(df, @"energy", SLManualDefaultEnergy, 1, 360); if (![[SimulationState defibEnergies] containsObject:@(dEnergy)]) dEnergy = SLManualDefaultEnergy;
        dCharge = (SLDefibCharge)rI(df, @"charge", SLChargeNone, SLChargeNone, SLChargeReady);
        dChargedEnergy = dCharge == SLChargeNone ? 0 : rI(df, @"charged_energy", dEnergy, 1, 360);
        dChargeStart = rAbs(df, @"charge_start", now); dChargeDur = rD(df, @"charge_dur", 1.0, 0.1, 30.0); dReadyAt = rAbs(df, @"ready_at", now);
        if (dCharge == SLChargeReady && dReadyAt <= 0) dReadyAt = now;
        dSync = rB(df, @"sync", NO); dSyncPending = rB(df, @"sync_pending", NO) && dCharge == SLChargeReady; dSyncSince = rAbs(df, @"sync_since", now);
        aedPhase = (SLAedPhase)rI(df, @"aed_phase", SLAedPads, SLAedPads, SLAedCPR);
        { double a = rAbs(df, @"aed_phase_start", now); aedPhaseStart = a > 0 ? a : now; }
        aedAdvised = rB(df, @"aed_advised", NO); aedMotion = rB(df, @"aed_motion", NO);
        aedAwait = rB(df, @"aed_await", NO); aedAwaitSaidAt = rAbs(df, @"aed_await_said_at", now); aedMotionSince = rAbs(df, @"aed_motion_since", now);
        aedMotionOverride = rB(df, @"aed_motion_override", NO); aedMotionSaidAt = rAbs(df, @"aed_motion_said_at", now);
        padsPoorSaidAt = rAbs(df, @"pads_poor_said_at", now); cprFbAt = rAbs(df, @"cpr_fb_at", now); cprFbBad = rB(df, @"cpr_fb_bad", NO);
        dNote = rS(df, @"note"); dNoteAt = rAbs(df, @"note_at", now); dVoice = rS(df, @"voice");
        dPromptSeq = rI(df, @"prompt_seq", 0, 0, NSIntegerMax); dShocks = rI(df, @"shocks", 0, 0, 10000);
        dLastEnergy = rI(df, @"last_energy", 0, 0, 360); dLastShock = rAbs(df, @"last_shock", now); dSession = rAbs(df, @"session", now);
        dLastSync = rB(df, @"last_sync", NO);
        pRate = rI(df, @"pace_rate", 70, 30, 210); pOut = rI(df, @"pace_out", 0, 0, 200); pDemand = rB(df, @"pace_demand", YES);
        pRun = rB(df, @"pace_run", NO) && dMode == SLDefibPacer; pPaused = rB(df, @"pace_paused", NO) && pRun;
        dEvents = [NSMutableArray new];
        NSInteger maxSeq = 0;
        if ([df[@"events"] isKindOfClass:[NSArray class]]) {
            NSArray *el = df[@"events"];
            NSUInteger from = el.count > 60 ? el.count - 60 : 0;
            for (NSUInteger i = from; i < el.count; i++) {
                NSDictionary *m = [el[i] isKindOfClass:[NSDictionary class]] ? el[i] : nil; if (!m) continue;
                NSString *t = rS(m, @"text"); if (!t) continue;
                NSInteger sq = (NSInteger)SLNum(m[@"seq"]).longLongValue;
                [dEvents addObject:@{ @"time": rS(m, @"time") ?: @"", @"elapsed": rS(m, @"elapsed") ?: @"", @"text": t,
                                      @"instructor": @(SLIsTrue(m[@"instructor"])), @"seq": @(sq) }];
                maxSeq = MAX(maxSeq, sq);
            }
        }
        dEvSeq = MAX(rI(df, @"ev_seq", 0, 0, NSIntegerMax), maxSeq);
        dDecision = rB(df, @"decision", NO);
        NSString *dfm = rS(df, @"decision_from");
        dDecisionFrom = (dfm && [[SimulationState supportedRhythms] containsObject:dfm]) ? dfm : nil;
        dDecisionAt = dDecision ? [self simNow] : 0.0;
        dDecisionShock = rI(df, @"decision_shock", 0, 0, 10000); dDecisionEnergy = rI(df, @"decision_energy", 0, 0, 360); dDecisionSync = rB(df, @"decision_sync", NO);
        seqIdx = rI(df, @"seq_idx", 0, 0, 1000);
        // catena (transizioni programmate): ogni passo ricontrollato come in run_chain
        NSDictionary *ch = M(@"chain");
        NSArray *steps = [ch[@"steps"] isKindOfClass:[NSArray class]] ? ch[@"steps"] : nil;
        BOOL stepsOk = steps != nil && steps.count > 0 && steps.count <= 40;
        if (stepsOk) for (id st in steps) {
            if (![st isKindOfClass:[NSDictionary class]]) { stepsOk = NO; break; }
            @try { [self transition:st apply:NO]; }
            @catch (NSException *e) { if (![e.name isEqualToString:kSLCmdErrorName]) @throw; stepsOk = NO; break; }
        }
        if (stepsOk && rB(ch, @"active", NO)) {
            chainSteps = [steps copy]; NSString *cn = rS(ch, @"name"); chainName = cn ? (cn.length > 60 ? [cn substringToIndex:60] : cn) : @"catena";
            chainIndex = rI(ch, @"index", 0, 0, steps.count); chainWaiting = rB(ch, @"waiting", YES);
            double ps = rAbs(ch, @"phase_start", now); chainPhaseStart = ps > 0 ? ps : now; chainActive = YES;
        }
        // metriche RCP
        NSDictionary *cm = M(@"cpr_metrics");
        cmArrest = rD(cm, @"arrest", 0.0, 0.0, 864000.0); cmCpr = MIN(cmArrest, rD(cm, @"cpr", 0.0, 0.0, 864000.0));
        cprStoppedAt = rAbs(cm, @"stopped_at", now); cmShockAt = rAbs(cm, @"shock_at", now); cmLastAt = running ? now : pausedAt;
        if ([cm[@"shocks"] isKindOfClass:[NSArray class]]) {
            NSArray *sl = cm[@"shocks"];
            NSUInteger from = sl.count > 40 ? sl.count - 40 : 0;
            for (NSUInteger i = from; i < sl.count; i++) {
                NSDictionary *m = [sl[i] isKindOfClass:[NSDictionary class]] ? sl[i] : nil; if (!m) continue;
                NSNumber *pre = SLNum(m[@"pre_s"]), *post = SLNum(m[@"post_s"]);
                NSMutableDictionary *rec = [@{ @"n": @(SLNum(m[@"n"]).longLongValue), @"t": @(SLNum(m[@"t"]).longLongValue),
                    @"energy_j": @(SLNum(m[@"energy_j"]).longLongValue), @"pre_s": pre ? (id)@(pre.longLongValue) : [NSNull null],
                    @"post_s": post ? (id)@(post.longLongValue) : [NSNull null], @"sync": @(SLIsTrue(m[@"sync"])), @"pulse": @(SLIsTrue(m[@"pulse"])) } mutableCopy];
                [cmShocks addObject:rec];
            }
        }
        NSNumber *pn = SLNum(cm[@"pending_n"]);
        cmPending = nil;
        if (pn) for (NSMutableDictionary *r in [cmShocks reverseObjectEnumerator]) if ([r[@"n"] longLongValue] == pn.longLongValue) { cmPending = r; break; }
        // coerenza finale
        if (![self padsLive] && (dCharge != SLChargeNone || pRun)) { dCharge = SLChargeNone; dChargedEnergy = 0; dSyncPending = NO; pRun = NO; pPaused = NO; }
        if (dMode != SLDefibAED) aedAwait = NO;
        revision = MAX(revision, (NSUInteger)rI(sm, @"revision", 0, 0, NSIntegerMax - 10)) + 1;
        [self defibLog:@"Stato ripristinato dopo il riavvio" instructor:YES];
    }
    return YES;
}

// Il saturimetro (client HTTP) ha appena interrogato lo stato: "online" per qualche secondo
- (void)noteOximeterSeen { @synchronized(self) { oxiSeenAt = self.clock(); } }

- (void)resetScenario {
    @synchronized(self) { [self resetValues]; self.devicePowered = NO; revision++; }
}

static NSString *const kCprRateQ[] = { @"ok", @"slow", @"fast" };
static NSString *const kCprDepthQ[] = { @"ok", @"shallow", @"deep" };
static NSString *const kCprRecoilQ[] = { @"ok", @"incomplete" };
static NSString *const kCprHandsQ[] = { @"ok", @"wrong" };

- (SLSnapshot *)snapshot {
    SLSnapshot *s = [SLSnapshot new];
    @synchronized(self) {
        // ANDROID (transizioni ritmo 22/11): il preludio arriva anche senza tick
        if (onset != nil && running) [self onsetAdvance:[self simNow]];
        s.revision = revision; s.rhythm = rhythm;
        s.heartRate = hr; s.spo2 = spo2; s.respRate = rr; s.etco2 = etco2;
        s.systolic = sys; s.diastolic = dia;
        s.spo2SignalSetting = spo2Valid;
        // posizioni effettive: quelle indicate dalle regie, altrimenti quelle di serie per i sensori collegati
        NSMutableDictionary *st = [sites mutableCopy];
        NSArray *onK = @[SLSensorSpO2, SLSensorNIBP, SLSensorART, SLSensorOxi];
        BOOL onV[] = { spo2On, nibpOn, artOn, oxiOn };
        for (NSUInteger i = 0; i < 4; i++) if (onV[i] && !st[onK[i]]) { NSString *d = SLDefaultSite(onK[i]); if (d) st[onK[i]] = d; }
        s.sensorSites = st;
        // bracciale in misura sullo stesso braccio della sonda: il dito non è perfuso, niente pletismo
        NSString *cuffSide = SLSiteSide(st[SLSensorNIBP]);
        NSString *spo2Side = SLSiteSide(st[SLSensorSpO2]);
        BOOL cuffUpperArm = [st[SLSensorNIBP] hasPrefix:@"upper_arm"];
        s.spo2CuffOccluded = spo2On && nibpOn && nibpStatus == SLNibpMeasuring && cuffSide && spo2Side &&
                             cuffUpperArm && [st[SLSensorSpO2] hasPrefix:@"finger"] && [cuffSide isEqualToString:spo2Side];
        s.spo2SignalValid = spo2Valid && !s.spo2CuffOccluded;
        NSString *artSide = SLSiteSide(st[SLSensorART]);
        s.artCuffOccluded = artOn && nibpOn && nibpStatus == SLNibpMeasuring && cuffSide && artSide &&
                            cuffUpperArm && SLArmArterySite(st[SLSensorART]) && [cuffSide isEqualToString:artSide];
        // ANDROID (funzioni 21/11): con un allarme tecnico simulato il monitor si comporta come se il segnale mancasse
        s.ecgConnected = [self ecgEff]; s.spo2Connected = spo2On && ![techAlarms containsObject:@"spo2_probe_off"]; s.nibpConnected = nibpOn;
        s.etco2Connected = etco2On && ![techAlarms containsObject:@"etco2_occlusion"]; s.artConnected = artOn;
        s.tempConnected = tempOn; s.padsConnected = [self padsLive]; s.peaNarrow = [rhythm isEqualToString:SLRhythmPEA] && peaNarrow;   // ANDROID (EF-03)
        {   // ANDROID (perfusione 22/11)
            double pf = [self perfFraction:(mapS >= 0 ? mapS : [self mapNow])];
            s.perfusionFraction = spo2LowPerf ? MIN(pf, 0.35) : pf;
            s.perfusionIndex = floor((0.2 + 3.8 * s.perfusionFraction) * 10 + 0.5) / 10.0;
            s.spo2WeakSignal = spo2On && spo2Weak;
        }
        // ANDROID (IN-01/IN-02): «sensore staccato» solo se era in uso o se il distrattore lo simula
        s.ecgLeadsOffAlarm = !s.ecgConnected && ([everOn containsObject:SLSensorECG] || [techAlarms containsObject:@"ecg_leads_off"]);
        s.spo2ProbeOffAlarm = !s.spo2Connected && ([everOn containsObject:SLSensorSpO2] || [techAlarms containsObject:@"spo2_probe_off"]);
        // ANDROID (30/11, scelta dell'utente): la linea arteriosa staccata dalla regia NON dà «ART TRASDUTTORE SCOLLEGATO»
        s.artLineOffAlarm = NO;
        double ck0 = self.clock();
        s.oxiConnected = oxiOn; s.oxiPower = oxiPower; s.oxiVolume = oxiVolume; s.oxiLimits = [oxiLimits copy];
        s.oxiSensorSince = oxiOn ? MAX(0.0, ck0 - oxiConnAt) : -1.0;
        s.oxiOnline = oxiSeenAt > 0 && ck0 - oxiSeenAt < 6;
        s.oxiMutedRemaining = (NSInteger)ceil(MAX(0.0, oxiMutedUntil - ck0));
        NSString *oxiSide = SLSiteSide(st[SLSensorOxi]);
        s.oxiCuffOccluded = oxiOn && nibpOn && nibpStatus == SLNibpMeasuring && cuffSide && oxiSide &&
                            cuffUpperArm && [st[SLSensorOxi] hasPrefix:@"finger"] && [cuffSide isEqualToString:oxiSide];
        s.spo2DelaySec = spo2Delay; s.spo2LowPerfusionFlag = spo2LowPerf;
        s.operatorTouch = touchUntil > ck0;
        s.patientMotion = MAX(motion, vehicle ? 1 : 0); s.patientMotionSet = motion; s.vehicleMotion = vehicle;   // ANDROID (21/11)
        s.patientMotionRemaining = (motion != 0 && motionUntil > 0) ? (NSInteger)ceil(MAX(0.0, motionUntil - [self simNow])) : 0;
        s.spo2Searching = spo2On && spo2Stage == 1; s.spo2Acquiring = spo2On && spo2Stage < 3;
        s.temperatureTenths = tempT; s.crtTenths = crtT; s.crtEnabled = crtOn; s.crtAssessSeq = crtSeq; s.layout = layout;
        s.devicePowered = self.devicePowered;
        s.defib = [self defibInfoAt:[self simNow]];
        s.nibpStatus = nibpStatus; s.nibpError = nibpError; s.nibpStartedAt = nibpStartedAt + [self pauseLag];   // ANDROID (1.1)
        s.nibpTarget = nibpTarget; s.nibpEnd = nibpEnd; s.nibpCuffOK = nibpCuffOK;
        s.nibpLastSystolic = nibpLastSys; s.nibpLastDiastolic = nibpLastDia; s.nibpMeasuredAt = nibpMeasuredAt;
        s.alarmsMuted = muted;
        s.alarmsMutedRemaining = muted ? (NSInteger)ceil(MAX(0.0, mutedUntil - ck0)) : 0; s.qrsBeepEnabled = qrsBeep; s.volume = volume;
        s.tabletVolume = tabletVolume; s.tabletVolumeSeq = tabletVolumeSeq;
        s.simulationRunning = running;
        s.scenarioEnded = scenEnded;
        s.scenarioStarted = scenStarted;
        s.scenarioTime = scenAccum + ((running && scenSince > 0) ? self.clock() - scenSince : 0.0);
        s.alarmLimits = [limits copy];
        s.autoPhysiology = autoPhysio;
        s.cprActive = cpr;
        s.cprRateQuality = kCprRateQ[cprRateQ]; s.cprDepthQuality = kCprDepthQ[[self dQ]];
        s.respRateSet = (double)rr; s.etco2Set = etco2;
        // ANDROID (EtCO2 RCP 22/11 / AE-12): in arresto o con il pallone il capnogramma mostra solo le insufflazioni
        BOOL manual = cpr || rr < 1 || [self co2ModelOn] || [ventModeK isEqualToString:@"bag"];
        s.ventilationManual = manual;
        if (manual) {
            double now = [self simNow];
            while (breaths.count && now - breaths.firstObject.doubleValue > 60) { [breaths removeObjectAtIndex:0]; if (breathVals.count) [breathVals removeObjectAtIndex:0]; }
            double lag = [self pauseLag];
            if (lag > 0) { NSMutableArray *bt = [NSMutableArray arrayWithCapacity:breaths.count]; for (NSNumber *b in breaths) [bt addObject:@(b.doubleValue + lag)]; s.breathTimes = bt; }
            else s.breathTimes = [breaths copy];
            BOOL recent = breaths.count && now - breaths.lastObject.doubleValue <= 30;   // dopo 30 s senza ventilare: EtCO2 "---"
            s.respRate = recent ? MAX(1, (NSInteger)breaths.count) : 0;
            if (([self co2ModelOn] || [self apneaCo2On] || (etco2 < 1 && !cpr)) && breathVals.count == breaths.count) {   // ANDROID (EM-02, AE-10)
                NSMutableArray *bc = [NSMutableArray arrayWithCapacity:breathVals.count]; for (NSNumber *v in breathVals) [bc addObject:@(v.doubleValue)];
                s.breathCo2 = bc;
                NSInteger k = (NSInteger)breaths.count - 1;
                while (k > 0 && now - breaths[k].doubleValue < 2.7) k--;
                if (k >= 0) s.etco2 = breathVals[k].integerValue;
            } else if (etco2 < 1 && recent) s.etco2 = cpr ? 15 : 35;
            if (!recent && [self co2ModelOn]) s.etco2 = 0;
        } else s.breathTimes = @[];
        s.cprCompressionRate = (double)cprRateCpm; s.cprRateDisplay = cprRateShow;
        s.etco2CprMode = [self co2ModelOn] ? (co2Manual ? @"instructor" : @"auto") : nil;
        s.cprRecoilQuality = kCprRecoilQ[[self rQ]]; s.cprHandsQuality = kCprHandsQ[cprHandsQ];
        s.cprFatigue = [self cprFatigueFrac] / 0.20;
        if (![self effectivePulse]) {   // ANDROID (EM-07)
            double nowA = [self simNow];
            double bt = [self artBaseTarget:nowA], tau = [self artBaseTau];
            double base = co2LastAt > 0 ? bt + (artBase - bt) * exp(-MAX(0.0, nowA - co2LastAt) / tau) : bt;
            s.artCprBase = base; s.artCprBaseTarget = bt; s.artCprBaseTau = tau;
            s.artCprBaseAt = nowA + [self pauseLag];
            s.artCprAmp = cpr ? MAX(8.0, [self artCprPeak:nowA] - [self artCprRelax:nowA]) : 0.0;
            s.artCprPaused = !running && pausedAt > 0;
        }
        if (cpr) {
            double lvl = [self co2ModelOn] ? [self co2Level:[self simNow]] : (double)etco2;
            NSInteger dq = [self dQ];
            double kd = dq == 1 ? 0.6 : dq == 2 ? 1.15 : 1.0;
            s.co2CompressionAmp = MAX(0.6, MIN(4.0, 0.18 * lvl)) * kd;
        }
        s.alarmEnabled = [alarmOn copy];
        s.nibpIntervalMin = nibpInterval; s.nibpNextAt = nibpNext > 0 ? nibpNext + [self pauseLag] : nibpNext;   // ANDROID (1.1)
        double now = [self simNow];
        NSMutableDictionary *tr = [NSMutableDictionary new];
        for (NSString *k in ramps) {
            SLRamp *r = ramps[k];
            double rem = r.start + r.dur - now;
            tr[k] = @{ @"to": @(r.to), @"remaining_s": @((long long)ceil(MAX(0.0, rem))),
                       @"remaining_exact_s": @(floor(MAX(0.0, rem) * 100 + 0.5) / 100.0) };   // ANDROID (26/11)
        }
        s.transitions = tr;
        NSArray *steps = chainSteps;
        if (chainActive && steps && chainIndex < (NSInteger)steps.count) {
            NSDictionary *sp = steps[chainIndex];
            NSNumber *ln = SLNum(chainWaiting ? sp[@"wait_s"] : sp[@"duration_s"]);
            double len = ln ? ln.doubleValue : 0.0;
            NSString *lbl = [sp[@"label"] isKindOfClass:[NSString class]] ? sp[@"label"] : @"";
            s.chain = @{ @"active": @YES, @"name": chainName ?: @"", @"step": @(chainIndex + 1), @"steps": @(steps.count),
                         @"label": lbl, @"phase": chainWaiting ? @"waiting" : @"running",
                         @"remaining_s": @((long long)ceil(MAX(0.0, chainPhaseStart + len - now))) };
        } else {
            s.chain = @{ @"active": @NO };
        }
        // ANDROID (funzioni 21/11)
        s.cprMetrics = [self cprMetricsMap];
        s.autoAction = [self autoActionActive] ? @{ @"seq": @(autoSeq), @"text": autoText ?: @"",
            @"until": @((long long)floor([self scenTimeNow] + (autoUntil - self.clock()))),
            @"remaining_s": @((long long)ceil(MAX(0.0, autoUntil - self.clock()))) } : nil;
        s.technicalAlarms = techAlarms.array;
        // ANDROID (guasti 22/11)
        s.deviceFaults = [self faultList]; s.deviceReadiness = [self readiness]; s.deviceSelfTest = self.clock() < faultSelfTestUntil;
        s.deviceFaultBeep = faultBeepOn;
        s.wallClockSynced = wallSynced;
        BOOL dbl = NO; s.faultBeepIntervalS = [self faultBeepNowDouble:&dbl]; s.faultBeepDouble = dbl;
        s.batteryShocksLeft = ([self fx:@"battery_low"] || [self fx:@"battery_replace"]) ? MAX(0, battShocks) : -1;
        // ANDROID (transizioni ritmo 22/11): preludio in corso (il motore lo disegna; fermo in pausa)
        SLOnsetPlan *op = onset;
        s.rhythmOnset = op;
        if (op) { s.rhythmOnsetStartAt = onsetStart + [self pauseLag]; s.rhythmOnsetOffset = MAX(0.0, now - onsetStart); }
        // ANDROID (12 derivazioni 22/11)
        s.ecgMorph = ecgMorph; s.avBlockActive = [self avBlockActive]; s.atrialRate = [self atrialRateNow];
        // 05/12 aritmie nuove: conduzione del flutter; effetto dell'adenosina (FC dei QRS del piano e pausa per gli allarmi)
        s.flutterConduction = flutterCond;
        { double pz = 0.0; s.qrsRateOverride = [self adenosineQrsRate:now pause:&pz]; s.qrsPauseS = pz; s.adenosine = [self adenosineState:now]; }
        // ANDROID (ampiezza FV 22/11)
        BOOL isVf = [rhythm isEqualToString:SLRhythmVentricularFib];
        s.vfAmplitudeMv = isVf ? [self vfAmpNow:now] : vfAmp;
        s.vfFrequencyScale = isVf ? [self vfFreqNow:now] : vfFreq;
        s.vfAmplitudeMode = vfManual > 0 ? @"instructor" : @"auto";
        // ANDROID (funzioni mancanti 22/11)
        double ck = self.clock();
        s.clockNow = ck; s.alarmNow = now; s.alarmGate = alarmGate; s.alarmDelays = [alarmDelays copy];
        s.artDamping = artDampK; s.artOccluded = artOcclK && artOn; s.artLevelCm = artLevel; s.artZeroRequired = artZeroReq;
        s.artOffset = [SLArtLineMath levelOffset:artLevel];
        s.artZeroing = artZeroUntil > ck; s.artZeroingUntil = artZeroUntil;
        s.artNeedsZero = artOn && !artZeroed && !s.artZeroing;
        s.artFlushAt = artFlushC; s.artZeroedAtMs = artZeroedMs;
        s.cvpConnected = cvpOn; s.cvp = cvpV; s.cvpWave = cvpWaveK; s.cvpNeedsZero = cvpOn && !cvpZeroed && !s.artZeroing;
        s.cvpLineOffAlarm = !cvpOn && [everOn containsObject:SLSensorCVP];
        s.temp2Connected = temp2On; s.temperature2Tenths = temp2T;
        s.ventMode = ventModeK; s.ventRate = ventRateV; s.ventTidal = ventTidalV; s.ventDisconnected = ventDisc;
        s.ventStartAt = ventStart + [self pauseLag]; s.advancedAirway = airwayAdv;
        s.ppvAuto = ppvSet < 0; s.ppv = [self ppvNow];
        s.ecgElectrodeOff = ecgOn ? ecgElOff : nil; s.ecgNoise = ecgOn ? ecgNoiseK : 0; s.limbReversal = ecgOn && limbRev;
        s.techResolvable = techResolv; s.spo2SignalPoorSet = !spo2Valid;
        s.apneaSeconds = s.respRate > 0 ? 0.0 : (lastRespAt > 0 ? MAX(0.0, now - lastRespAt) : 1e6);
        [self drugsApply:s];   // 05/12 farmaci: scostamenti sui valori veri, prima della media del monitor
        // ANDROID (numerici realistici 22/11): i numeri a schermo, misurati dai valori veri come un monitor
        NSInteger qrsRate = s.defib.paceCapture ? s.defib.paceRate : (s.ecgOrganized ? (s.qrsRateOverride > 0 ? s.qrsRateOverride : s.heartRate) : 0);
        [mon update:now s:s hrTrue:qrsRate irregular:[rhythm isEqualToString:SLRhythmAtrialFibrillation] ||
            ([rhythm isEqualToString:SLRhythmAtrialFlutter] && [flutterCond isEqualToString:@"variable"]) ||
            (s.avBlockActive && ([ecgMorph.avBlock isEqualToString:@"mobitz1"] || [ecgMorph.avBlock isEqualToString:@"mobitz2"]))];
        s.monHeartRate = mon.hr; s.monPulseRate = mon.pr; s.monSpo2 = mon.spo2; s.monEtco2 = mon.etco2; s.monRespRate = mon.rr;
        s.monArtSystolic = mon.artS; s.monArtDiastolic = mon.artD; s.monTemperatureTenths = mon.tempT;
        s.monCvp = mon.cvp; s.monTemperature2Tenths = mon.temp2T;          // ANDROID (IN-13)
    }
    return s;
}

#pragma mark - NIBP e tick

// Avvia un ciclo NIBP simulato (solo software). NO + errore se già in corso.
- (BOOL)startNibpMeasurementError:(NSString **)error {
    @synchronized(self) {
        if (nibpStatus == SLNibpMeasuring) { if (error) *error = @"NIBP measurement already in progress"; return NO; }
        nibpStatus = SLNibpMeasuring;
        nibpError = nil; nibpMotionHit = (motion == 2);
        nibpStartedAt = [self simNow];
        nibpCuffOK = nibpOn;
        // gonfia ~30 mmHg sopra la sistolica (minimo 140); se non trova oscillazioni scende fino a 20
        nibpTarget = MAX(140.0, [self drugSys] + 30.0);
        BOOL pulse = [self effectivePulse] && sys > 0;
        nibpEnd = pulse ? MAX(20.0, [self drugDia] - 12.0) : 20.0;
        revision++;
    }
    return YES;
}

// Da chiamare periodicamente: completa la misura NIBP e fa scadere il silenziamento.
- (void)tickAtTime:(NSTimeInterval)now {
    @synchronized(self) {
        if (!running && pausedAt > 0) { [self pausedTickAt:now]; return; }   // ANDROID (1.1): in pausa il paziente è fermo
        [self cprAccrue];
        [self defibTickAt:now];
        if ([self faultTickAt:now]) revision++;
        [self hemoCheck];
        if ([self apneaCo2On]) [self apneaCo2Now:now]; else apCo2 = -1.0;
        [self perfAdvance:now];
        if (spo2On && spo2Stage < 3) {          // acquisizione SpO2: ricerca -> onda -> valore
            NSInteger st = (now - spo2ConnAt >= spo2AcqLen) ? 3 : ((now - spo2ConnAt >= spo2AcqLen / 2.0) ? 2 : 1);
            if (st != spo2Stage) { spo2Stage = st; revision++; }
        }
        [self advanceChainAt:now];
        [self drugsTickAt:now];   // 05/12 farmaci: conversioni del ritmo, ri-sedazione
        [self onsetAdvance:now];
        [self adenosineTick:now];                // 05/12: effetto dell'adenosina (dopo il tempo di circolo)
        [self vfAdvance:now];
        [self vfPublish:now];
        [self apneaPhysiologyAt:now];
        [self tickFunzioni:now];
        // NIBP automatica: quando scade l'intervallo parte una misura (se non ce n'è già una)
        if (nibpInterval > 0 && nibpNext > 0 && now >= nibpNext) {
            if (nibpStatus != SLNibpMeasuring) {
                nibpStatus = SLNibpMeasuring; nibpError = nil; nibpMotionHit = (motion == 2); nibpStartedAt = now; nibpCuffOK = nibpOn;
                nibpTarget = MAX(140.0, [self drugSys] + 30.0);
                BOOL pulse = [self effectivePulse] && sys > 0;
                nibpEnd = pulse ? MAX(20.0, [self drugDia] - 12.0) : 20.0;
            }
            nibpNext = now + nibpInterval * 60.0;
            revision++;
        }
        if (ramps.count) [self advanceRampsAt:now];
        for (SLScheduled *sc in [scheduled copy]) {
            if (now >= sc.at) {
                rampStartOverride = sc.at;                             // la rampa parte all'istante programmato
                [self rampParam:sc.key to:sc.to duration:sc.dur];
                rampStartOverride = 0.0;
                [scheduled removeObjectIdenticalTo:sc];
                [self advanceRampsAt:now];
            }
        }
        [self co2Advance:now];
        [self fatigueAdvance:now];
        if (motion != 0 && motionUntil > 0 && now >= motionUntil) { motion = 0; motionUntil = 0.0; revision++; }
        if (motion != 0 && ![self effectivePulse]) { motion = 0; motionUntil = 0.0; revision++; }
        if (touchUntil > 0 && now >= touchUntil) { touchUntil = 0.0; revision++; }
        if (nibpStatus == SLNibpMeasuring && motion == 2) nibpMotionHit = YES;
        if (nibpStatus == SLNibpMeasuring) {
            SLSnapshot *s = [SLSnapshot new];
            s.nibpStatus = nibpStatus; s.nibpStartedAt = nibpStartedAt;
            s.nibpTarget = nibpTarget; s.nibpEnd = nibpEnd; s.nibpCuffOK = nibpCuffOK;
            if (now - nibpStartedAt >= SLNibpTotalDuration(s)) {
                if (!nibpCuffOK) {
                    nibpStatus = SLNibpError; nibpError = @"cuff"; nibpLastSys = -1; nibpLastDia = -1; nibpMeasuredAt = nil;
                } else if ([techAlarms containsObject:@"nibp_cuff_error"]) {
                    nibpStatus = SLNibpError; nibpError = @"cuff";
                } else if ([techAlarms containsObject:@"nibp_timeout"]) {
                    nibpStatus = SLNibpError; nibpError = @"timeout";        // ANDROID (IN-18)
                } else if (nibpMotionHit) {
                    nibpStatus = SLNibpError; nibpError = @"motion";
                } else if ([self effectivePulse] && sys > 0) {
                    // l'oscillometria non coincide mai esattamente con la PA invasiva: scarto di pochi mmHg
                    NSInteger js = SFRandomNextInt(&random, 9) - 4;
                    NSInteger jd = SFRandomNextInt(&random, 7) - 3;
                    nibpLastSys = MAX(0, [self drugSys] + js); nibpLastDia = MAX(0, MIN(nibpLastSys - 5, [self drugDia] + jd));   // 05/12 farmaci: PA effettiva
                    nibpStatus = SLNibpComplete;
                    nibpMeasuredAt = [NSDate dateWithTimeIntervalSince1970:[self wallNowMs] / 1000.0];   // ANDROID (ora 22/11)
                } else {
                    nibpStatus = SLNibpError; nibpError = @"no_pulse";
                }
                revision++;
            }
        }
        if (muted && mutedUntil > 0 && now >= mutedUntil) { muted = NO; mutedUntil = 0.0; revision++; }
        if (cmPending != nil) { [self cprMetricsCheck]; if (cmPending == nil) revision++; }
    }
}

// ANDROID (1.1): tick durante la pausa: avanza solo ciò che non è tempo clinico
- (void)pausedTickAt:(double)now {
    if (motion != 0 && ![self effectivePulse]) { motion = 0; motionUntil = 0.0; revision++; }
    if (touchUntil > 0 && now >= touchUntil) { touchUntil = 0.0; revision++; }
    if ([self d3LeadsOffCheck]) revision++;
    if (muted && mutedUntil > 0 && now >= mutedUntil) { muted = NO; mutedUntil = 0.0; revision++; }
    if (autoText != nil && self.clock() >= autoUntil) { autoText = nil; autoUndo = nil; autoUndoDecision = nil; revision++; }
}

#pragma mark - stateDictionary

static inline id SLOrNull(id v) { return v ?: [NSNull null]; }
static inline double SLRound2(double x) { return floor(x * 100 + 0.5) / 100.0; }
static inline double SLRound1(double x) { return floor(x * 10 + 0.5) / 10.0; }

// Rappresentazione JSON-serializzabile per /api/v1/state (TUTTE le chiavi del Kotlin; null -> NSNull)
- (NSDictionary *)stateDictionary {
    SLSnapshot *s = [self snapshot];
    NSDictionary *defib, *sensors, *onsetLastV, *ecg12LastV, *labsV;
    NSInteger arrestRate; NSString *co2Disp, *padsContact; NSString *powerByV;
    NSDictionary *drugsV; NSInteger setV[4];   // 05/12 farmaci
    @synchronized(self) {
        defib = [self defibDictionary:s.defib];
        // ANDROID (funzioni 21/11): i sensori come sono davvero collegati
        sensors = @{ SLSensorECG: @(ecgOn), SLSensorSpO2: @(spo2On), SLSensorNIBP: @(nibpOn), SLSensorEtCO2: @(etco2On),
                     SLSensorART: @(artOn), SLSensorTemp: @(tempOn), SLSensorPads: @(padsOn), SLSensorOxi: @(oxiOn),
                     SLSensorCVP: @(cvpOn), SLSensorTemp2: @(temp2On) };
        onsetLastV = onsetLast; ecg12LastV = ecg12Last; labsV = [labs copy];
        arrestRate = ventArrestRate; co2Disp = co2Display;
        padsContact = padsPoor ? @"poor" : padsMarginal ? @"marginal" : @"good";
        powerByV = self.powerBy;
        drugsV = [self drugsStateDict]; setV[0] = hr; setV[1] = spo2; setV[2] = sys; setV[3] = dia;
    }
    double ck = self.clock();
    NSMutableArray *tech = [NSMutableArray new];
    for (NSString *k in s.technicalAlarms) [tech addObject:@{ @"kind": k, @"text": SLTechnicalAlarmText(k) }];
    NSMutableArray *faultsSup = [NSMutableArray new];
    for (NSString *k in SLDeviceFaultKinds()) if (SLDeviceFaultApplies(s.layout, k)) [faultsSup addObject:k];
    id onsetV = [NSNull null];
    SLOnsetPlan *p = s.rhythmOnset;
    if (p) {
        SLOnsetPhase *ph = [p phaseAt:s.rhythmOnsetOffset];
        onsetV = @{ @"to": SLOrNull(p.to), @"from": SLOrNull(p.from), @"variant": SLOrNull(p.variant), @"text": SLOrNull(p.text),
                    @"phase": SLOrNull(ph.name), @"phase_label": SLOrNull(ph.label), @"elapsed_s": @(SLRound1(s.rhythmOnsetOffset)),
                    @"remaining_s": @(SLRound1(MAX(0.0, p.duration - s.rhythmOnsetOffset))), @"duration_s": @(SLRound1(p.duration)) };
    }
    BOOL isVf = [s.rhythm isEqualToString:SLRhythmVentricularFib];
    id nul = [NSNull null];
    NSDictionary *numerics = @{
        @"heart_rate_bpm": s.monDisplayedHeartRate >= 0 ? (id)@(s.monDisplayedHeartRate) : nul,
        @"pulse_rate_bpm": s.spo2Displayable ? (id)@(s.monPulseRate) : nul,
        @"spo2_percent": s.spo2Displayable ? (id)@(s.monSpo2) : nul,
        @"etco2_mmhg": (s.etco2Connected && s.respRate > 0) ? (id)@(s.monEtco2) : nul,
        @"respiratory_rate_rpm": (s.etco2Connected || s.ecgConnected) ? (id)@(s.monRespRate) : nul,
        @"art_systolic_mmhg": (s.monArtSystolic >= 0 && s.artConnected) ? (id)@(s.monArtSystolic) : nul,
        @"art_diastolic_mmhg": (s.monArtDiastolic >= 0 && s.artConnected) ? (id)@(s.monArtDiastolic) : nul,
        @"temperature_c": s.tempConnected ? (id)@(s.monTemperatureTenths / 10.0) : nul,
        // ANDROID (funzioni mancanti 22/11)
        @"art_map_mmhg": (s.artConnected && s.artDisplayedMap >= 0) ? (id)@(s.artDisplayedMap) : nul,
        @"cvp_mmhg": s.monCvp >= 0 ? (id)@(s.monCvp) : nul,
        @"temperature2_c": s.temp2Connected ? (id)@(s.monTemperature2Tenths / 10.0) : nul,
        @"ppv_percent": s.ppvShown >= 0 ? (id)@(s.ppvShown) : nul };
    NSDictionary *artLine = @{ @"damping": [SLArtLineMath dampingName:s.artDamping], @"level_cm": @(s.artLevelCm),
        @"offset_mmhg": @(SLRound1(s.artOffset)), @"occluded": @(s.artOccluded), @"zero_required": @(s.artZeroRequired),
        @"needs_zero": @(s.artNeedsZero), @"cvp_needs_zero": @(s.cvpNeedsZero), @"zeroing": @(s.artZeroing),
        @"zeroing_remaining_s": s.artZeroing ? (id)@((long long)ceil(s.artZeroingUntil - s.clockNow)) : nul,
        @"zeroed_at": s.artZeroedAtMs > 0 ? (id)SLFormatHMS(s.artZeroedAtMs) : nul,
        @"flushing": @(s.artFlushing) };
    NSDictionary *vent = @{ @"mode": SLOrNull(s.ventMode), @"rate_rpm": @(s.ventRate), @"tidal_ml": @(s.ventTidal),
        @"disconnected": @(s.ventDisconnected), @"advanced_airway": @(s.advancedAirway), @"arrest_rate_rpm": @(arrestRate),
        @"etco2_cpr_display": SLOrNull(co2Disp),
        @"ppv_percent": @((long long)llround(s.ppv * 100)), @"ppv_mode": s.ppvAuto ? @"auto" : @"instructor" };
    NSDictionary *oxi = @{ @"power": @(s.oxiPower), @"online": @(s.oxiOnline), @"sensor_connected": @(s.oxiConnected),
        @"sensor_since_s": s.oxiConnected ? (id)@(floor(s.oxiSensorSince)) : nul, @"site": SLOrNull(s.sensorSites[SLSensorOxi]),
        @"cuff_occluded": @(s.oxiCuffOccluded), @"alarm_limits": s.oxiLimits ?: @{}, @"volume": @(s.oxiVolume),
        @"muted_remaining_s": @(s.oxiMutedRemaining) };
    NSString *phase = s.scenarioEnded ? @"ended" : !s.scenarioStarted ? @"ready" : !s.simulationRunning ? @"paused" : @"running";
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithCapacity:140];
    [d addEntriesFromDictionary:@{
        @"device_id": self.deviceId,
        @"device_type": @"multiparameter",
        @"product": @"SimulaFranz_Monitor",
        @"version": SLOrNull([SimulationState appVersion]),
        @"revision": @(s.revision),
        @"monitor_on": @(s.devicePowered),
        @"monitor_on_by": SLOrNull(powerByV),
        @"rhythm": s.rhythm,
        @"heart_rate_bpm": @(s.heartRate),
        @"displayed_heart_rate_bpm": s.displayedHeartRate >= 0 ? (id)@(s.displayedHeartRate) : nul,
        @"pulse_present": @(s.pulsePresent),
        @"spo2_percent": @(s.spo2),
        @"spo2_signal_valid": @(s.spo2SignalSetting),
        @"spo2_cuff_occluded": @(s.spo2CuffOccluded), @"art_cuff_occluded": @(s.artCuffOccluded),
        @"sensor_sites": s.sensorSites ?: @{},
        @"probe_connected": sensors[SLSensorSpO2],
        @"spo2_displayed": s.spo2Displayable ? (id)@(s.spo2) : nul,
        @"spo2_low_perfusion": @(s.lowPerfusion),
        @"perfusion_index": @(s.perfusionIndex), @"spo2_weak_signal": @(s.spo2WeakSignal),
        @"respiratory_rate_rpm": @(SLLround(s.respRateSet)), @"respiratory_rate_measured": @(s.respRate),
        @"etco2_mmhg": @(s.etco2Set),
        @"etco2_displayed": (s.etco2Connected && s.respRate > 0) ? (id)@(s.etco2) : nul,
        @"systolic_mmhg": @(s.systolic),
        @"diastolic_mmhg": @(s.diastolic),
        @"nibp_systolic_mmhg": @(s.systolic),
        @"nibp_diastolic_mmhg": @(s.diastolic),
        @"art_displayed_systolic_mmhg": s.artDisplayedSystolic >= 0 ? (id)@(s.artDisplayedSystolic) : nul,
        @"art_displayed_diastolic_mmhg": s.artDisplayedDiastolic >= 0 ? (id)@(s.artDisplayedDiastolic) : nul,
        @"nibp_status": SLNibpStatusName(s.nibpStatus),
        @"nibp_error": SLOrNull(s.nibpError),
        @"nibp_last_systolic_mmhg": s.nibpLastSystolic >= 0 ? (id)@(s.nibpLastSystolic) : nul,
        @"nibp_last_diastolic_mmhg": s.nibpLastDiastolic >= 0 ? (id)@(s.nibpLastDiastolic) : nul,
        @"sensors": sensors,
        @"alarms_muted": @(s.alarmsMuted),
        @"alarms_muted_remaining_s": @(s.alarmsMutedRemaining),
        @"qrs_beep_enabled": @(s.qrsBeepEnabled),
        @"volume_percent": @(s.volume),
        @"tablet_volume_percent": @(s.tabletVolume),      // -1 finché il monitor non l'ha letto
        @"simulation_running": @(s.simulationRunning),
        @"scenario_time_s": @((long long)floor(s.scenarioTime)),
        @"supported_rhythms": [SimulationState supportedRhythms],
        @"supported_sensors": [SimulationState supportedSensors],
        @"alarm_limits": s.alarmLimits ?: @{},
        @"auto_physiology": @(s.autoPhysiology),
        @"cpr_active": @(s.cprActive), @"cpr_rate_quality": s.cprRateQuality, @"cpr_depth_quality": s.cprDepthQuality,
        @"ventilation_manual": @(s.ventilationManual), @"breaths_last_min": @(s.breathTimes.count),
        @"etco2_cpr_mode": SLOrNull(s.etco2CprMode),
        @"cpr_recoil_quality": s.cprRecoilQuality, @"cpr_hands_quality": s.cprHandsQuality, @"cpr_rate_cpm": @((long long)s.cprCompressionRate),
        @"cpr_rate_display": @(s.cprRateDisplay), @"cpr_feedback": SLOrNull(SFLayoutCprFeedback(s.layout)),   // 05/12 metronomo del docente
        @"cpr_fatigue": @(SLRound2(s.cprFatigue)),
        @"pulse_rate_bpm": @(s.pulseRate),
        @"alarm_enabled": s.alarmEnabled ?: @{},
        @"nibp_interval_min": @(s.nibpIntervalMin),
        @"nibp_next_in_s": s.nibpIntervalMin > 0 ? (id)@((long long)ceil(MAX(0.0, s.nibpNextAt - ck))) : nul,
        @"transitions": s.transitions ?: @{},
        @"chain": s.chain ?: @{ @"active": @NO },
        @"spo2_delay_s": @(s.spo2DelaySec),
        @"spo2_acquiring": @(s.spo2Acquiring),
        @"spo2_low_perfusion_flag": @(s.spo2LowPerfusionFlag),
        @"patient_motion": @[@"off", @"light", @"strong"][MAX(0, MIN(2, s.patientMotionSet))],
        @"patient_motion_remaining_s": @(s.patientMotionRemaining), @"operator_touch": @(s.operatorTouch),
        @"temperature_c": @(s.temperatureTenths / 10.0),
        @"temperature_displayed": s.tempConnected ? (id)@(s.temperatureTenths / 10.0) : nul,
        @"crt_s": @(s.crtTenths / 10.0),
        @"crt_enabled": @(s.crtEnabled), @"crt_assess_seq": @(s.crtAssessSeq),
        @"layout": s.layout,
        @"layouts": [SimulationState layoutCatalog],
        @"oximeter": oxi,
        @"defib": defib,
    }];
    [d addEntriesFromDictionary:@{
        // ANDROID (funzioni 21/11)
        @"cpr_metrics": SLOrNull(s.cprMetrics),
        @"auto_action": SLOrNull(s.autoAction),
        @"technical_alarms": tech,
        @"vehicle_motion": @(s.vehicleMotion),
        @"scenario_ended": @(s.scenarioEnded),
        @"scenario_started": @(s.scenarioStarted),
        @"scenario_phase": phase,
        // ANDROID (guasti 22/11)
        @"device_faults": s.deviceFaults ?: @[],
        @"device_readiness": SLOrNull(s.deviceReadiness),
        @"device_self_test": @(s.deviceSelfTest),
        @"device_fault_beep": @(s.deviceFaultBeep),
        @"fault_beep_interval_s": @(s.faultBeepIntervalS),
        @"fault_beep_double": @(s.faultBeepDouble),
        @"battery_shocks_left": s.batteryShocksLeft >= 0 ? (id)@(s.batteryShocksLeft) : nul,
        @"device_faults_supported": faultsSup,
        @"wall_clock_synced": @(s.wallClockSynced),
        // ANDROID (transizioni ritmo 22/11)
        @"rhythm_onset": onsetV,
        @"rhythm_onset_last": SLOrNull(onsetLastV),
        // 05/12 aritmie nuove
        @"flutter_conduction": SLOrNull(s.flutterConduction),
        @"adenosine": SLOrNull(s.adenosine),
        // ANDROID (12 derivazioni 22/11)
        @"ecg_morphology": [s.ecgMorph toMap],
        @"av_block_active": @(s.avBlockActive),
        @"atrial_rate_bpm": (s.avBlockActive || [s.ecgMorph.avBlock isEqualToString:@"first"]) ? (id)@(s.atrialRate) : nul,
        @"ecg12_last": SLOrNull(ecg12LastV),
        // ANDROID (ampiezza FV 22/11)
        @"vf_amplitude_mv": isVf ? (id)@(SLRound2(s.vfAmplitudeMv)) : nul,
        @"vf_amplitude_class": SLOrNull(s.vfAmplitudeClass),
        @"vf_amplitude_mode": isVf ? (id)SLOrNull(s.vfAmplitudeMode) : nul,
        // ANDROID (numerici realistici 22/11)
        @"monitor_numerics": numerics,
        // ANDROID (funzioni mancanti 22/11)
        @"art_line": artLine,
        @"cvp_mmhg": @(s.cvp), @"cvp_waveform": SLOrNull(s.cvpWave),
        @"temperature2_c": @(s.temperature2Tenths / 10.0),
        @"ventilation": vent,
        @"alarm_delays": s.alarmDelays ?: @{},
        @"ecg_electrode_off": SLOrNull(s.ecgElectrodeOff), @"ecg_noise": @(s.ecgNoise), @"limb_reversal": @(s.limbReversal),
        @"tech_resolvable": @(s.techResolvable),
        @"pads_contact": padsContact,   // ANDROID (AE-08)
        @"labs": labsV ?: @{},
        @"trend_interval_s": @((long long)[self trendIntervalS]),
    }];
    if (drugsV) {   // 05/12 farmaci: qui i valori IMPOSTATI dall'istruttore (curve e numeri a schermo mostrano gli effettivi)
        d[@"drugs"] = drugsV;
        d[@"heart_rate_bpm"] = @(setV[0]); d[@"spo2_percent"] = @(setV[1]); d[@"systolic_mmhg"] = @(setV[2]); d[@"diastolic_mmhg"] = @(setV[3]);
    }
    return d;
}

@end
