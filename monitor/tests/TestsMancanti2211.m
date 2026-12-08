// Portato da core-tests/.../TestsMancanti2211.kt (cuore Android) — back-port 04/12/2026
// ANDROID (funzioni mancanti 22/11): test delle funzioni aggiunte dopo gli audit clinici (analisi-fisiologia/CORRETTI.md,
// BugFix.md «Funzioni mancanti 22/11»). Un blocco per funzione.
#import "Support.h"
#import "AlarmManager.h"
#import "WaveformEngine.h"
#import "APIController.h"
#import "SFSessionLog.h"
#import "SFFunzioni2211.h"

static NSString *Msgs2(SimulationState *s) { return [[AlarmManager evaluate:[s snapshot]].messages componentsJoinedByString:@","]; }
/** valuta gli allarmi a ogni mezzo secondo (come il monitor): i ritardi d'allarme partono dalla prima valutazione */
static void TickEval(SimulationState *s, double sec) { for (double x = 0.0; x < sec; x += 0.5) { gNow += 0.5; [s tickAtTime:gNow]; [AlarmManager evaluate:[s snapshot]]; } }
static SimulationState *Started(void) { SimulationState *s = NewState(); Cmd(s, @"start_scenario", nil, NULL); s.devicePowered = YES; return s; }
/** campioni di una curva del motore: [t0, t0+dur) a passo dt */
static NSMutableData *Samples(double t0, double dur, double dt, double (^f)(double)) {
    NSInteger n = (NSInteger)(dur / dt); NSMutableData *d = [NSMutableData dataWithLength:n * sizeof(double)]; double *a = d.mutableBytes;
    for (NSInteger i = 0; i < n; i++) a[i] = f(t0 + i * dt);
    return d;
}
#define NS(d) ((NSInteger)((d).length / sizeof(double)))
#define AS(d) ((double *)(d).mutableBytes)
static double MaxOf(const double *a, NSInteger n) { double m = -INFINITY; for (NSInteger i = 0; i < n; i++) m = MAX(m, a[i]); return n ? m : 0.0; }
static double MinOf(const double *a, NSInteger n) { double m = INFINITY; for (NSInteger i = 0; i < n; i++) m = MIN(m, a[i]); return n ? m : 0.0; }
static NSDictionary *FirstTag(NSArray<NSDictionary *> *en, NSString *tag, NSString *needle) { for (NSDictionary *x in en) if (EQ(x[@"tag"], tag) && (!needle || HASSTR(x[@"text"], needle))) return x; return nil; }

void testMancanti2211(void) {
    // ---- IN-14: trend dei parametri a schermo, ogni 5 s di scenario ----
    {
        SimulationState *s = Started(); Sensor(s, @"art", YES);
        Tick(s, 60);
        NSArray<NSDictionary *> *rows = [s trendSince:0.0 step:0];
        CHECK(IN((NSInteger)rows.count, 11, 13), @"IN-14: 60 s = ~12 righe di trend (%lu)", (unsigned long)rows.count);
        NSDictionary *last = rows.lastObject;
        CHECK(IN(INTV(last[@"hr"]), 78, 86) && IN(INTV(last[@"spo2"]), 96, 100) && IN(INTV(last[@"art_s"]), 110, 130) && IN(INTV(last[@"art_m"]), 85, 100),
              @"IN-14: riga con FC/SpO2/ART a schermo (%@)", last);
        CHECK(HAS(last, @"etco2") && G(last, @"etco2") == nil && G(last, @"cvp") == nil, @"IN-14: sensori non collegati = null");
        CHECK(IN((NSInteger)[s trendSince:0.0 step:30].count, 2, 3), @"IN-14: passo 30 s = una riga ogni 30 s");
        RunNibp(s); Tick(s, 6);
        CHECK(G([s trendSince:0.0 step:0].lastObject, @"nibp_s") != nil, @"IN-14: NIBP nel trend dopo la misura");
        Cmd(s, @"reset_scenario", nil, NULL); Tick(s, 10);
        CHECK([s trendSince:0.0 step:0].count == 0, @"IN-14: in PRONTO dopo il reset il trend è vuoto");
        APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}]; api.clock = ^NSTimeInterval { return gNow; };
        SLHTTPRequest *q = CReq(@"GET", @"/api/v1/trend", nil, @"web-A", @"Web%20A", nil); q.query = @"since=0&step=60"; SLHTTPResponse *r = [api handle:q];
        CHECK(r.status == 200 && [J(r)[@"samples"] isKindOfClass:[NSArray class]] && INTV(J(r)[@"interval_s"]) == 5, @"IN-14: GET /api/v1/trend");
    }
    // ---- IN-03/OP-04: linea arteriosa (smorzamento, livello, zero, lavaggio, occlusione) ----
    {
        SimulationState *s = Started(); Sensor(s, @"art", YES); Tick(s, 10);
        SLSnapshot *sn = [s snapshot];
        CHECK(sn.artDisplayedSystolic == 120 && sn.artDisplayedDiastolic == 80, @"IN-03: linea ottimale = numeri di prima");
        Cmd(s, @"set_art_line", @{@"damping": @"under"}, NULL); sn = [s snapshot];
        CHECK(sn.artDisplayedSystolic >= 128 && sn.artDisplayedDiastolic <= 79, @"IN-03: sottosmorzata: S sovrastimata (%ld/%ld)", (long)sn.artDisplayedSystolic, (long)sn.artDisplayedDiastolic);
        Cmd(s, @"set_art_line", @{@"damping": @"over"}, NULL); sn = [s snapshot];
        NSInteger mOver = (sn.artDisplayedSystolic + 2 * sn.artDisplayedDiastolic) / 3;
        CHECK(sn.artDisplayedSystolic <= 112 && sn.artDisplayedDiastolic >= 84 && IN(mOver, 91, 95), @"IN-03: sovrasmorzata: S bassa, D alta, PAM invariata (%ld/%ld)", (long)sn.artDisplayedSystolic, (long)sn.artDisplayedDiastolic);
        Cmd(s, @"set_art_line", (@{@"damping": @"optimal", @"level_cm": @10}), NULL); sn = [s snapshot];
        CHECK(sn.artDisplayedSystolic == 113 && sn.artDisplayedDiastolic == 73, @"IN-03: trasduttore 10 cm sopra = −7 mmHg (%ld/%ld)", (long)sn.artDisplayedSystolic, (long)sn.artDisplayedDiastolic);
        Cmd(s, @"set_art_line", (@{@"level_cm": @0, @"zero_required": @YES}), NULL);
        CHECK([s snapshot].artDisplayedSystolic == 120, @"IN-03: zero obbligatorio non tocca la linea già in uso");
        Sensor(s, @"art", NO); Sensor(s, @"art", YES); sn = [s snapshot];
        CHECK(sn.artNeedsZero && sn.artDisplayedSystolic < 0 && HASSTR(Msgs2(s), @"ART: AZZERARE") && !HASSTR(Msgs2(s), @"ART SIST"),
              @"IN-03: ricollegata con zero obbligatorio: «---» e «ART: AZZERARE» (%@)", Msgs2(s));
        Cmd(s, @"art_zero", nil, NULL); sn = [s snapshot];
        CHECK(sn.artZeroing && HASSTR(Msgs2(s), @"ART AZZERAMENTO IN CORSO"), @"IN-03: Zero: 3 s di azzeramento");
        WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:7]; [e updateWithSnapshot:sn];
        CHECK(fabs([e artAt:gNow + 1.0]) < 1.0, @"IN-03: durante lo zero la curva è a 0 mmHg");
        Tick(s, 4); sn = [s snapshot];
        CHECK(!sn.artZeroing && !sn.artNeedsZero && sn.artDisplayedSystolic == 120 && sn.artZeroedAtMs > 0, @"IN-03: dopo lo zero i numeri tornano");
        // lavaggio rapido: onda quadra (300) e oscillazioni secondo lo smorzamento
        int (^flushOsc)(NSString *) = ^int(NSString *damp) {
            Cmd(s, @"set_art_line", @{@"damping": damp}, NULL); Tick(s, 2);
            WaveformEngine *eng = [[WaveformEngine alloc] initWithSeed:3]; [eng updateWithSnapshot:[s snapshot]];
            Samples(gNow - 2.0, 2.0, 0.004, ^double(double t) { return [eng artAt:t]; });
            Cmd(s, @"art_flush", nil, NULL); [eng updateWithSnapshot:[s snapshot]];
            NSMutableData *ad = Samples(gNow, 1.7, 0.002, ^double(double t) { return [eng artAt:t]; }); double *a = AS(ad);
            double top = MaxOf(a, MIN(500, NS(ad)));
            CHECK(top > 250, @"IN-03: lavaggio (%@): onda quadra verso 300 mmHg (%.1f)", damp, top);
            // estremi locali nei 0,35 s dopo il rilascio (1,2 s)
            int n = 0; for (int i = 601; i < 775; i++) if ((a[i] - a[i - 1]) * (a[i + 1] - a[i]) < 0) n++;
            return n;
        };
        int oOpt = flushOsc(@"optimal"), oUnder = flushOsc(@"under"), oOver = flushOsc(@"over");
        CHECK(oUnder > oOpt && oOpt >= 1 && oOver <= 1, @"IN-03/OP-04: oscillazioni dopo il lavaggio: sotto %d > ottimale %d, sovra %d", oUnder, oOpt, oOver);
        Cmd(s, @"set_art_line", (@{@"damping": @"optimal", @"occluded": @YES}), NULL); Tick(s, 4); sn = [s snapshot];
        CHECK(sn.artDisplayedSystolic - sn.artDisplayedDiastolic <= 3 && HASSTR(Msgs2(s), @"ART: VERIFICARE LINEA"), @"IN-03: linea occlusa: non pulsatile (%ld/%ld)", (long)sn.artDisplayedSystolic, (long)sn.artDisplayedDiastolic);
    }
    // ---- IN-13: PVC (curva a/c/v, valore, rampa, zero) e temperatura centrale ----
    {
        SimulationState *s = Started(); Sensor(s, @"cvp", YES); Sensor(s, @"temp2", YES);
        Cmd(s, @"set_cvp", @12, NULL); Cmd(s, @"set_temperature2", @38.4, NULL); Tick(s, 60);
        SLSnapshot *sn = [s snapshot];
        CHECK(sn.monCvp == 12 && sn.monTemperature2Tenths == 384, @"IN-13: PVC %ld, T2 %ld", (long)sn.monCvp, (long)sn.monTemperature2Tenths);
        WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:5]; [e updateWithSnapshot:sn];
        NSMutableData *ad = Samples(gNow, 8.0, 0.01, ^double(double t) { return [e cvpAt:t]; }); double *a = AS(ad); NSInteger n = NS(ad);
        double mean = 0; for (NSInteger i = 0; i < n; i++) mean += a[i]; mean /= n;
        double span = MaxOf(a, n) - MinOf(a, n);
        CHECK(fabs(mean - 12) < 1.5 && IN(span, 2.0, 9.0), @"IN-13: curva PVC media %.1f, escursione %.1f", mean, span);
        Cmd(s, @"transition", (@{@"params": @{@"cvp_mmhg": @3}, @"duration_s": @20}), NULL); Tick(s, 40);
        CHECK(IN([s snapshot].monCvp, 2, 4), @"IN-13: PVC in rampa (ipovolemia)");
        Cmd(s, @"set_cvp", (@{@"mmhg": @18, @"waveform": @"tamponade"}), NULL);
        CHECK(EQ([s stateDictionary][@"cvp_waveform"], @"tamponade"), @"IN-13: forma della PVC (tamponamento)");
        CHECK(!Cmd(s, @"set_cvp", @60, NULL), @"IN-13: PVC fuori intervallo rifiutata");
    }
    // ---- IN-08: ritardi d'allarme (apnea 20 s, SpO2 5 s) ----
    {
        SimulationState *s = Started(); Sensor(s, @"etco2", YES); TickEval(s, 10);
        Cmd(s, @"set_resp_rate", @0, NULL); TickEval(s, 10);
        CHECK(!HASSTR(Msgs2(s), @"APNEA"), @"IN-08: apnea da 10 s: ancora nessun allarme (%@)", Msgs2(s));
        TickEval(s, 12);
        CHECK(HASSTR(Msgs2(s), @"APNEA"), @"IN-08: apnea da 22 s: APNEA");
        Cmd(s, @"set_alarm_delays", (@{@"apnea": @0, @"spo2": @0}), NULL); Cmd(s, @"set_resp_rate", @16, NULL); TickEval(s, 10);
        Cmd(s, @"set_resp_rate", @0, NULL); TickEval(s, 1.0);
        CHECK(HASSTR(Msgs2(s), @"APNEA"), @"IN-08: ritardo 0 = subito");
        CHECK(!Cmd(s, @"set_alarm_delays", @{@"xx": @3}, NULL), @"IN-08: parametro sconosciuto rifiutato");
    }
    // ---- IN-09: limiti ART e NIBP separati, PAM, SpO2 alta, temperatura ----
    {
        SimulationState *s = Started(); Sensor(s, @"art", YES); Sensor(s, @"temp", YES);
        Cmd(s, @"set_bp", (@{@"systolic": @95, @"diastolic": @50}), NULL); Tick(s, 10); RunNibp(s); TickEval(s, 3);
        CHECK(!HASSTR(Msgs2(s), @"SIST") && !HASSTR(Msgs2(s), @"PAM"), @"IN-09: 95/50 con i limiti di serie: nessun allarme (%@)", Msgs2(s));
        Cmd(s, @"set_alarm_limits", (@{@"art_map_low": @70, @"nibp_sys_low": @100}), NULL); TickEval(s, 2);
        NSString *m = Msgs2(s);
        CHECK(HASSTR(m, @"ART PAM < 70") && HASSTR(m, @"NIBP SIST < 100") && !HASSTR(m, @"ART SIST"), @"IN-09: PAM ART e NIBP separata (%@)", m);
        Cmd(s, @"set_alarm_limits", @{@"sys_low": @80}, NULL);
        NSDictionary *lim = [s snapshot].alarmLimits;
        CHECK(INTV(lim[@"art_sys_low"]) == 80 && INTV(lim[@"nibp_sys_low"]) == 80, @"IN-09: il limite «sys» di prima vale per entrambe");
        Cmd(s, @"set_spo2", @100, NULL); Cmd(s, @"set_alarm_limits", (@{@"spo2_high": @98, @"temp_high": @375}), NULL); Cmd(s, @"set_temperature", @38.6, NULL); TickEval(s, 60);
        CHECK(HASSTR(Msgs2(s), @"SpO2 > 98") && HASSTR(Msgs2(s), @"T1 > 37,5"), @"IN-09: SpO2 alta e temperatura (%@)", Msgs2(s));
        CHECK(!Cmd(s, @"set_alarm_limits", @{@"art_map_low": @20}, NULL) && Cmd(s, @"set_alarm_limits", @{@"art_map_low": @0}, NULL), @"IN-09: PAM 20 rifiutata, 0 = spento");
        Cmd(s, @"reset_alarm_limits", nil, NULL);
        CHECK(INTV([s snapshot].alarmLimits[@"spo2_high"]) == 0, @"IN-09: di serie spenti");
    }
    // ---- IN-05/IN-06: allarmi nel registro (inizio, silenzio con tempo di risposta, fine), limiti e allarmi spenti ----
    {
        SimulationState *s = NewStateRaw(); BaseSensors(s); s.devicePowered = YES;
        SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s];
        Cmd(s, @"start_scenario", nil, NULL); [lg observe]; Tick(s, 5); [lg observe];
        RhythmNow(s, @"vf", NULL); for (int i = 0; i < 9; i++) { Tick(s, 1); [lg observe]; }
        [SLCommandSource with:@"Regia web" f:^id { Cmd(s, @"mute_alarms", @120, NULL); return nil; }]; [lg observe];
        RhythmNow(s, @"sinus", NULL); for (int i = 0; i < 12; i++) { Tick(s, 1); [lg observe]; }
        Cmd(s, @"set_alarm_limits", @{@"spo2_low": @85}, NULL); Cmd(s, @"set_alarm_enabled", (@{@"param": @"rr", @"enabled": @NO}), NULL); [lg observe];
        NSArray<NSDictionary *> *en = [lg entriesSince:0];
        NSDictionary *on = FirstTag(en, @"alarm_on", @"FIBRILLAZIONE"), *mu = FirstTag(en, @"alarm_mute", nil), *off = FirstTag(en, @"alarm_off", @"FIBRILLAZIONE");
        CHECK(on != nil && EQ(on[@"k"], @"alarm") && INTV(on[@"lvl"]) == 3, @"IN-06: «Allarme ALTO: FV» nel registro (%@)", [en valueForKey:@"text"]);
        CHECK(mu != nil && IN(INTV(mu[@"resp_s"]), 8, 11) && EQ(mu[@"by"], @"Regia web"), @"IN-06: silenziato con il tempo di risposta e chi (%@)", mu);
        CHECK(off != nil && IN(INTV(off[@"mute_s"]), 8, 11) && HASSTR(off[@"text"], @"silenziato dopo"), @"IN-06: FV cessata con durata e silenzio (%@)", off);
        NSDictionary *lim = FirstTag(en, @"alarm_limit", nil);
        CHECK(lim != nil && EQ(lim[@"by"], @"partecipanti") && HASSTR(lim[@"text"], @"SpO₂ bassa 90 → 85"), @"IN-06: limite cambiato dai partecipanti (%@)", lim);
        CHECK(FirstTag(en, @"alarm_disabled", @"FR spento") != nil, @"IN-06: allarme spento nel registro");
        id al = [lg summary][@"alarms"];
        CHECK(INTV(G(al, @"high")) >= 1 && IN(INTV(G(al, @"mean_silence_s")), 8, 11) && INTV(G(al, @"limits_changed")) == 1 && INTV(G(al, @"alarms_disabled")) == 1 && COUNT(G(al, @"items")) >= 1,
              @"IN-06: riepilogo degli allarmi per il debriefing (%@)", al);
    }
    // ---- CC-04/AE-12/OP-05: paziente ventilato ----
    {
        SimulationState *s = Started(); Sensor(s, @"etco2", YES); Sensor(s, @"art", YES); Tick(s, 10);
        Cmd(s, @"set_ventilation", (@{@"mode": @"ventilator", @"rate_rpm": @14, @"tidal_ml": @500}), NULL); TickEval(s, 10);
        SLSnapshot *sn = [s snapshot];
        CHECK(sn.respRate == 14 && !sn.ventilationManual && EQ(sn.ventMode, @"ventilator"), @"CC-04: ventilatore 14/min");
        // PPV: normovolemia piccola, ipovolemia grande (anche misurata sulla curva)
        double (^ppvCurve)(void) = ^double {
            WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:11]; [e updateWithSnapshot:[s snapshot]];
            NSMutableData *ad = Samples(gNow, 15.0, 0.01, ^double(double t) { return [e artAt:t]; }); double *a = AS(ad); NSInteger n = NS(ad);
            // pressione differenziale battito per battito: massimo e minimo in finestre di un battito
            NSInteger per = (NSInteger)(60.0 / MAX(1, [s snapshot].heartRate) / 0.01);
            double mx = -INFINITY, mn = INFINITY; int cnt = 0;
            for (NSInteger i = 0; i + per <= n; i += per) { double pp = MaxOf(a + i, per) - MinOf(a + i, per); mx = MAX(mx, pp); mn = MIN(mn, pp); cnt++; }
            if (!cnt) { mx = 0; mn = 0; }
            return 200.0 * (mx - mn) / (mx + mn);
        };
        double ppvN = ppvCurve();
        Cmd(s, @"transition", (@{@"params": @{@"heart_rate_bpm": @130, @"systolic_mmhg": @80, @"diastolic_mmhg": @45}, @"duration_s": @0}), NULL); Tick(s, 20);
        sn = [s snapshot];
        double ppvH = ppvCurve();
        CHECK(sn.ppvShown >= 15 && ppvH > ppvN + 5 && ppvN < 12, @"OP-05: PPV %ld%% in ipovolemia; curva %.0f%% → %.0f%%", (long)sn.ppvShown, ppvN, ppvH);
        Cmd(s, @"transition", (@{@"params": @{@"heart_rate_bpm": @82, @"systolic_mmhg": @120, @"diastolic_mmhg": @80}, @"duration_s": @0}), NULL); Tick(s, 10);
        // arresto: il ventilatore continua (10/min), niente APNEA, capnogramma atto per atto
        RhythmNow(s, @"vf", NULL); Cmd(s, @"set_cpr", @YES, NULL); TickEval(s, 30); sn = [s snapshot];
        CHECK(sn.ventRate == 10 && sn.breathTimes.count >= 4 && !HASSTR(Msgs2(s), @"APNEA") && IN(sn.respRate, 4, 12),
              @"CC-04: in arresto 10/min automatici (%ld, %lu atti, FR %ld, %@)", (long)sn.ventRate, (unsigned long)sn.breathTimes.count, (long)sn.respRate, Msgs2(s));
        Cmd(s, @"set_cpr", @NO, NULL); TickEval(s, 10);
        CHECK([s snapshot].respRateSet >= 10 && !HASSTR(Msgs2(s), @"APNEA"), @"CC-04: pausa delle compressioni: il ventilatore continua");
        RhythmNow(s, @"sinus", NULL); Tick(s, 20); sn = [s snapshot];
        CHECK(sn.ventRate == 14 && sn.respRate == 14, @"CC-04: al ROSC torna la frequenza di prima (%ld)", (long)sn.ventRate);
        Cmd(s, @"set_ventilation", @{@"disconnected": @YES}, NULL); TickEval(s, 25);
        CHECK(HASSTR(Msgs2(s), @"APNEA"), @"CC-04: ventilatore scollegato = APNEA (dopo il ritardo)");
        Cmd(s, @"set_ventilation", (@{@"disconnected": @NO, @"rate_rpm": @20}), NULL); TickEval(s, 10);
        CHECK(!HASSTR(Msgs2(s), @"APNEA") && [s snapshot].respRate == 20, @"CC-04: ricollegato");
        CHECK(HAS([s stateDictionary][@"transitions"], @"etco2_mmhg"), @"CC-04: più ventilazione = EtCO2 che scende in minuti");
        // pallone: Ventila sempre attivo; con via aerea avanzata in RCP 10/min da soli
        SimulationState *b = Started(); Sensor(b, @"etco2", YES);
        Cmd(b, @"set_ventilation", @{@"mode": @"bag"}, NULL); CHECK(Cmd(b, @"ventilate", nil, NULL) && [b snapshot].ventilationManual, @"AE-12: pallone: Ventila con FR > 0");
        Cmd(b, @"set_ventilation", @{@"advanced_airway": @YES}, NULL); RhythmNow(b, @"vf", NULL); Cmd(b, @"set_cpr", @YES, NULL); Tick(b, 30);
        CHECK(IN((NSInteger)[b snapshot].breathTimes.count, 4, 6), @"AE-12: via aerea avanzata in RCP: 10/min (%lu in 30 s)", (unsigned long)[b snapshot].breathTimes.count);
        CHECK(!Cmd(b, @"set_ventilation", @{@"mode": @"jet"}, NULL), @"set_ventilation: modo sconosciuto rifiutato");
    }
    // ---- IN-10: elettrodo singolo, disturbo, inversione dei cavi ----
    {
        SimulationState *s = Started(); Tick(s, 5);
        Cmd(s, @"set_ecg_electrode", @"ra", NULL);
        CHECK(HASSTR(Msgs2(s), @"ECG RA SCOLLEGATO") && [s snapshot].monDisplayedHeartRate > 0, @"IN-10: RA staccato: tecnico, la FC resta");
        WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:2]; [e updateWithSnapshot:[s snapshot]];
        NSMutableData *iid = Samples(gNow, 3.0, 0.004, ^double(double t) { return [e ecgAt:t lead:SLLeadII]; });
        BOOL flat = YES; for (NSInteger i = 0; i < NS(iid); i++) if (AS(iid)[i] != 0.0) flat = NO;
        CHECK(flat, @"IN-10: RA staccato: II piatta");
        Cmd(s, @"set_ecg_electrode", @"none", NULL); Cmd(s, @"set_ecg_noise", @2, NULL);
        CHECK(HASSTR(Msgs2(s), @"ECG DISTURBO"), @"IN-10: disturbo");
        Cmd(s, @"set_ecg_noise", @0, NULL); Cmd(s, @"set_limb_reversal", @YES, NULL);
        WaveformEngine *e1 = [[WaveformEngine alloc] initWithSeed:2]; [e1 updateWithSnapshot:[s snapshot]]; WaveformEngine *e0 = [[WaveformEngine alloc] initWithSeed:2];
        Cmd(s, @"set_limb_reversal", @NO, NULL); [e0 updateWithSnapshot:[s snapshot]];
        NSMutableData *a1 = Samples(gNow, 3.0, 0.004, ^double(double t) { return [e1 ecgAt:t lead:SLLeadII]; }), *a0 = Samples(gNow, 3.0, 0.004, ^double(double t) { return [e0 ecgAt:t lead:SLLeadII]; });
        CHECK(MaxOf(AS(a1), NS(a1)) < MaxOf(AS(a0), NS(a0)) - 0.1, @"IN-10: inversione braccia: II diventa III (R più bassa)");
    }
    // ---- IN-12: risolvere il tecnico col gesto ----
    {
        SimulationState *s = Started(); SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s]; [lg observe];
        Cmd(s, @"set_technical_alarm", (@{@"kind": @"spo2_probe_off", @"on": @YES}), NULL); Tick(s, 40);
        CHECK(!Cmd(s, @"resolve_technical", @{@"kind": @"spo2_probe_off"}, NULL), @"IN-12: non abilitato: il gesto non risolve");
        Cmd(s, @"set_tech_resolvable", @YES, NULL);
        CHECK(Cmd(s, @"resolve_technical", @{@"kind": @"spo2_probe_off"}, NULL) && [s snapshot].technicalAlarms.count == 0, @"IN-12: abilitato: risolto");
        [lg observe];
        NSDictionary *v = FirstTag([lg entriesSince:0], @"tech_resolved", nil);
        CHECK(v != nil && HASSTR(v[@"text"], @"Sonda SpO₂ ricollegata dopo 0:40") && EQ(v[@"by"], @"partecipanti"), @"IN-12: nel registro con il tempo (%@)", v);
    }
    // ---- IN-13: esami/bilancio della regia nel registro ----
    {
        SimulationState *s = Started(); SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s]; [lg observe];
        [SLCommandSource with:@"Regia" f:^id { Cmd(s, @"set_labs", (@{@"ph": @7.21, @"lactate_mmol": @4.5, @"urine_ml_h": @15}), NULL); return nil; }]; [lg observe];
        NSDictionary *v = FirstTag([lg entriesSince:0], @"labs", nil);
        CHECK(v != nil && HASSTR(v[@"text"], @"pH 7,21") && HASSTR(v[@"text"], @"lattati 4,5 mmol/l") && HASSTR(v[@"text"], @"diuresi 15 ml/h"), @"IN-13: esami (%@)", v);
        CHECK(!Cmd(s, @"set_labs", @{@"ph": @9.0}, NULL), @"IN-13: pH fuori intervallo rifiutato");
    }
    // ---- IN-19: NIBP automatica, prima misura subito ----
    {
        SimulationState *s = Started(); Cmd(s, @"set_nibp_interval", @5, NULL);
        CHECK([s snapshot].nibpStatus == SLNibpMeasuring, @"IN-19: automatica: prima misura subito");
    }
    // ---- IN-18: testi tecnici ----
    {
        SimulationState *s = Started(); Cmd(s, @"set_technical_alarm", (@{@"kind": @"nibp_timeout", @"on": @YES}), NULL); RunNibp(s);
        CHECK(HASSTR(Msgs2(s), @"NIBP TEMPO DI MISURA SUPERATO"), @"IN-18: NIBP tempo di misura superato");
    }
    // ---- AE-08: impedenza «marginale»: scarica erogata, impedenza alta nel registro ----
    {
        SimulationState *s = Started(); RhythmNow(s, @"vf", NULL); Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"manual", NULL); Cmd(s, @"set_pads_contact", @"marginal", NULL);
        Cmd(s, @"defib_energy", @200, NULL); Cmd(s, @"defib_charge", nil, NULL); Tick(s, 8); Cmd(s, @"defib_shock", nil, NULL);
        BOOL imp = NO; for (id it in G([s stateDictionary][@"defib"], @"events")) if (HASSTR(G(it, @"text"), @"impedenza alta")) imp = YES;
        CHECK([s snapshot].defib.shockCount == 1 && imp, @"AE-08: scarica erogata con impedenza alta nel registro");
    }
    // ---- AE-15: cattura elettrica senza meccanica su un ritmo con polso = PEA (arresto), meccanica = di nuovo polso ----
    {
        SimulationState *s = Started(); Sensor(s, @"art", YES); Sensor(s, @"etco2", YES);
        Cmd(s, @"set_rhythm", @"sinus_bradycardia", NULL); Cmd(s, @"set_heart_rate", @34, NULL); Tick(s, 10);
        Cmd(s, @"set_defib_config", @{@"mechanical_capture": @NO}, NULL);
        Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"pacer", NULL); Cmd(s, @"defib_pacer", (@{@"rate": @70, @"output_ma": @90, @"demand": @NO, @"running": @YES}), NULL);
        Tick(s, 40); SLSnapshot *sn = [s snapshot];
        CHECK(sn.defib.paceCapture && !sn.pulsePresent && sn.systolic <= 55, @"AE-15: cattura senza meccanica: arresto (PA %ld)", (long)sn.systolic);
        Cmd(s, @"set_defib_config", @{@"mechanical_capture": @YES}, NULL); Tick(s, 120); sn = [s snapshot];
        CHECK(sn.pulsePresent && sn.systolic >= 70, @"AE-15: cattura meccanica: di nuovo polso (PA %ld)", (long)sn.systolic);
    }
}
