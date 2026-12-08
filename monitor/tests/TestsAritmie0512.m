// 05/12 — aritmie nuove (TPSV, flutter atriale, torsione di punta) ed «Effetto adenosina»: cuore, motore delle curve, numeri,
// allarmi, 12 derivazioni, registro, linea del tempo dell'effetto. Progetto: INVENTARIO_porting/ADENOSINA_TPSV_FLUTTER.md.
#import "Support.h"
#import "WaveformEngine.h"
#import "SFRhythmOnset.h"
#import "SFFunzioni2211.h"
#import "AlarmManager.h"
#import "SFEcg12.h"

// Simulazione «dal vivo»: cuore a passi di 0,1 s, motore delle curve sullo stesso orologio. Raccoglie gli istanti dei QRS
// disegnati, il massimo picco-picco dell'ECG II negli intervalli lunghi senza QRS, gli allarmi e la FC a schermo minima.
typedef struct { double qrs[600]; int nq; double minHr, maxPause, pmn, pmx; BOOL pausa, asistolia; } SLRun;
static SLRun gRun;
static void RunLive(SimulationState *s, WaveformEngine *e, double secs, void (^each)(double t)) {
    for (double x = 0; x < secs; x += 0.1) {
        double t0 = gNow; gNow += 0.1; [s tickAtTime:gNow];
        SLSnapshot *sn = [s snapshot]; [e updateWithSnapshot:sn];
        for (double t = t0; t < gNow; t += 0.004) { double v = [e ecgAt:t lead:SLLeadII];
            if (sn.qrsPauseS > 1.5) { gRun.pmn = MIN(gRun.pmn, v); gRun.pmx = MAX(gRun.pmx, v); } }   // ECG dentro la pausa
        double q = [e lastBeatAtOrBefore:gNow - 0.36];
        if (q > 0 && (gRun.nq == 0 || q > gRun.qrs[gRun.nq - 1] + 1e-6) && gRun.nq < 600) gRun.qrs[gRun.nq++] = q;
        if (sn.monHeartRate > 0) gRun.minHr = MIN(gRun.minHr, sn.monHeartRate);
        gRun.maxPause = MAX(gRun.maxPause, sn.qrsPauseS);
        SLAlarmResult *a = [AlarmManager evaluate:sn];
        if ([a.messages containsObject:@"PAUSA"]) gRun.pausa = YES;
        if ([a.messages containsObject:@"ASISTOLIA"]) gRun.asistolia = YES;
        if (each) each(gNow);
    }
}
static void RunReset(void) { memset(&gRun, 0, sizeof gRun); gRun.minHr = 999; gRun.pmn = 9; gRun.pmx = -9; }
static double MaxGap(double from, double to) {
    double g = 0; for (int i = 1; i < gRun.nq; i++) if (gRun.qrs[i] > from && gRun.qrs[i - 1] < to) g = MAX(g, gRun.qrs[i] - gRun.qrs[i - 1]);
    return g;
}
static double MeanRR(double from, double to) {
    double sum = 0; int n = 0; for (int i = 1; i < gRun.nq; i++) if (gRun.qrs[i - 1] >= from && gRun.qrs[i] <= to) { sum += gRun.qrs[i] - gRun.qrs[i - 1]; n++; }
    return n ? sum / n : -1;
}
static double SdRR(double from, double to) {
    double m = MeanRR(from, to), s2 = 0; int n = 0;
    for (int i = 1; i < gRun.nq; i++) if (gRun.qrs[i - 1] >= from && gRun.qrs[i] <= to) { double d = gRun.qrs[i] - gRun.qrs[i - 1] - m; s2 += d * d; n++; }
    return n > 1 ? sqrt(s2 / (n - 1)) : 0;
}
static BOOL EventHas(SimulationState *s, NSString *kind, NSString *needle) {
    for (SLStateEvent *ev in [s stateEventsSince:0]) if ([ev.kind isEqualToString:kind] && [ev.text containsString:needle]) return YES;
    return NO;
}
static id Adeno(SimulationState *s) { return G([s stateDictionary], @"adenosine"); }
// prepara uno stato col ritmo `r` già stabile e un motore che lo disegna da 6 s
static SimulationState *Live(NSString *r, WaveformEngine **eOut) {
    SimulationState *s = NewState(); Sensor(s, @"spo2", YES); Sensor(s, @"art", YES);
    RhythmNow(s, r, NULL);
    WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:7]; *eOut = e;
    RunReset(); RunLive(s, e, 6.0, nil);
    return s;
}

void testAritmie0512(void) {
    NSString *err = nil;
    for (NSString *r in @[@"svt", @"atrial_flutter", @"torsades"])
        CHECK([[SimulationState supportedRhythms] containsObject:r], @"ritmo %@ supportato", r);

    // --- TPSV: regolare, stretta, 180/min di serie, polso presente, numeri dagli R-R ---
    WaveformEngine *e;
    SimulationState *s = Live(@"svt", &e);
    CHECK([s snapshot].heartRate == 180 && [s snapshot].pulsePresent, @"TPSV: 180/min di serie, con polso (%ld)", (long)[s snapshot].heartRate);
    RunReset(); RunLive(s, e, 10.0, nil);
    double rr = MeanRR(gNow - 9.5, gNow);
    CHECK(fabs(rr - 60.0 / 180) < 0.01 && SdRR(gNow - 9.5, gNow) < 0.006, @"TPSV: RR %.3f s regolare (ds %.4f)", rr, SdRR(gNow - 9.5, gNow));
    CHECK(labs([s snapshot].monHeartRate - 180) <= 3, @"TPSV: FC a schermo %ld", (long)[s snapshot].monHeartRate);
    SLEcg12Capture *c = [e capture12];
    CHECK(HASSTR(c.reading.lines.firstObject, @"complessi stretti"), @"TPSV: interpretazione 12D (%@)", c.reading.lines.firstObject);
    // --- flutter 2:1: 150/min, R-R costanti multipli del ciclo F, onde F visibili, conduzione 4:1 ---
    s = Live(@"atrial_flutter", &e);
    CHECK([s snapshot].heartRate == 150 && EQ(G([s stateDictionary], @"flutter_conduction"), @"2:1"), @"flutter: 2:1 a 150/min di serie");
    RunReset(); RunLive(s, e, 8.0, nil);
    rr = MeanRR(gNow - 7.5, gNow);
    CHECK(fabs(rr - 0.4) < 0.01 && SdRR(gNow - 7.5, gNow) < 0.01, @"flutter 2:1: RR %.3f s costante", rr);
    c = [e capture12];
    CHECK(HASSTR(c.reading.lines.firstObject, @"Flutter atriale"), @"flutter: interpretazione 12D (%@)", c.reading.lines.firstObject);
    CHECK(Cmd(s, @"set_flutter_conduction", @"4:1", &err) && [s snapshot].heartRate == 75, @"flutter 4:1: FC 75 (%@ %ld)", err, (long)[s snapshot].heartRate);
    RunReset(); RunLive(s, e, 10.0, nil);
    rr = MeanRR(gNow - 7.0, gNow);
    CHECK(fabs(rr - 0.8) < 0.02, @"flutter 4:1: RR %.3f s", rr);
    {   // onde F fra due QRS (II): dente di sega con ~0,2 mV picco-picco, ritmiche a 300/min
        double q = [e lastBeatAtOrBefore:gNow - 1.0], mn = 9, mx = -9;
        for (double t = q + 0.30; t < q + 0.75; t += 0.004) { double v = [e ecgAt:t lead:SLLeadII]; mn = MIN(mn, v); mx = MAX(mx, v); }
        CHECK(mx - mn > 0.15 && mx - mn < 0.45, @"flutter: onde F fra i QRS %.2f mV picco-picco", mx - mn);
    }
    CHECK(!Cmd(s, @"set_flutter_conduction", @"5:1", NULL), @"flutter: conduzione non valida rifiutata");
    CHECK(Cmd(s, @"set_flutter_conduction", @"variable", NULL), @"flutter: conduzione variabile");
    RunReset(); RunLive(s, e, 12.0, nil);
    CHECK(SdRR(gNow - 10, gNow) > 0.08, @"flutter variabile: RR irregolari (ds %.3f)", SdRR(gNow - 10, gNow));

    // --- torsione: senza polso, allarme TV, defibrillabile, QRS che cambiano polarità ---
    s = Live(@"torsades", &e);
    CHECK(![s snapshot].pulsePresent && [s snapshot].heartRate == 220, @"torsione: senza polso, 220/min");
    CHECK([[AlarmManager evaluate:[s snapshot]].messages containsObject:@"TACHICARDIA VENTRICOLARE"], @"torsione: allarme TV");
    {
        int pos = 0, neg = 0;
        for (int i = 0; i < 40; i++) { double p = [SFRhythmOnset torsadesPol:i]; if (p > 0.2) pos++; if (p < -0.2) neg++; }
        CHECK(pos > 10 && neg > 10, @"torsione: l'asse ruota (%d positivi, %d negativi)", pos, neg);
    }
    // fine della torsione verso sinusale (contratto per il magnesio): preludio «torsades_end», poi polso
    CHECK([s terminateTorsadesTo:@"sinus"] && EQ([s snapshot].rhythmOnset.variant, @"torsades_end"), @"torsione: terminateTorsadesTo -> preludio torsades_end");
    RunLive(s, e, 4.0, nil);
    CHECK(EQ([s snapshot].rhythm, @"sinus") && [s snapshot].pulsePresent, @"torsione: finita, sinusale con polso");
    CHECK(![s terminateTorsadesTo:@"sinus"], @"terminateTorsadesTo: NO se il ritmo non è la torsione");
    // insorgenza da sinusale: corto-lungo-corto
    Cmd(s, @"set_rhythm", @"torsades", NULL);
    CHECK(EQ([s snapshot].rhythmOnset.variant, @"short_long_short"), @"torsione: insorgenza corto-lungo-corto (%@)", [s snapshot].rhythmOnset.variant);
    // insorgenza della TPSV: extrasistole atriale, poi di colpo; fine con pausa
    s = NewState(); Cmd(s, @"set_rhythm", @"svt", NULL);
    SLOnsetPlan *p = [s snapshot].rhythmOnset;
    CHECK(p && [p.variant hasPrefix:@"pac"] && p.duration < 6, @"TPSV: insorgenza con extrasistole atriale (%@ %.1f s)", p.variant, p.duration);
    Tick(s, 7); CHECK(EQ([s snapshot].rhythm, @"svt"), @"TPSV arrivata");
    Cmd(s, @"set_rhythm", @"sinus", NULL);
    CHECK(EQ([s snapshot].rhythmOnset.variant, @"termination"), @"TPSV -> sinusale: pausa di fine");

    // --- ADENOSINA 12 mg su TPSV, converte: tempo di circolo, pausa, sinusale lento che accelera ---
    s = Live(@"svt", &e);
    double t0 = gNow;
    CHECK(!Cmd(s, @"drug_adenosine", @{@"dose_mg": @9}, NULL), @"adenosina: dose diversa da 6/12 rifiutata");
    CHECK(Cmd(s, @"drug_adenosine", @{@"dose_mg": @12, @"outcome": @"convert"}, &err), @"adenosina 12 mg accettata (%@)", err);
    id a = Adeno(s);
    CHECK(EQ(G(a, @"phase"), @"circulating") && IN(DBLV(G(a, @"effect_in_s")), 10, 18) && LEN(G(a, @"cue")) > 20, @"adenosina: in circolo, effetto tra %@ s, cue", G(a, @"effect_in_s"));
    CHECK(EventHas(s, @"drug", @"Adenosina 12 mg"), @"adenosina: voce «drug» nel registro");
    __block double tEff = -1, tSinus = -1; __block NSInteger hrSinus = -1;
    SimulationState *sv = s;
    RunReset(); RunLive(s, e, 45.0, ^(double t) {
        if (tEff < 0 && EQ(G(Adeno(sv), @"phase"), @"effect")) tEff = t;
        if (tSinus < 0 && EQ([sv snapshot].rhythm, @"sinus")) { tSinus = t; hrSinus = [sv snapshot].heartRate; }
    });
    CHECK(IN(tEff - t0, 10, 19), @"adenosina: effetto dopo %.1f s dal bolo (atteso 10-20)", tEff - t0);
    double gap = MaxGap(tEff, tEff + 12);
    CHECK(IN(gap, 3.5, 8.5), @"adenosina 12 mg: pausa ventricolare %.1f s (atteso 4-7 + i cicli lenti)", gap);
    CHECK(tSinus > tEff && tSinus - t0 < 35, @"adenosina: sinusale dopo %.1f s dal bolo (entro ~30 s)", tSinus - t0);
    CHECK(gRun.asistolia || gRun.pausa, @"adenosina: allarme di pausa/asistolia durante il blocco (pausa max %.1f s)", gRun.maxPause);
    CHECK(gRun.minHr < 100, @"adenosina: la FC a schermo scende durante la pausa (minimo %.0f)", gRun.minHr);
    CHECK(EventHas(s, @"patient", @"Adenosina: La TPSV si interrompe"), @"adenosina: effetto nel registro");
    CHECK(IN(hrSinus, 40, 60) && [s snapshot].heartRate > hrSinus, @"adenosina: sinusale lento (%ld/min) che accelera (%ld/min)", (long)hrSinus, (long)[s snapshot].heartRate);
    CHECK(gRun.pmx - gRun.pmn > 0.05, @"adenosina: onde P sinusali non condotte nella pausa (%.2f mV)", gRun.pmx - gRun.pmn);
    CHECK(EQ(G(Adeno(s), @"outcome_resolved"), @"convert") && EQ(G(Adeno(s), @"phase"), @"done"), @"adenosina: esito convert, fase done");
    Tick(s, 65); CHECK(Adeno(s) == nil, @"adenosina: lo stato si chiude dopo ~60 s");

    // --- 6 mg, recidiva: la TPSV riparte ---
    s = Live(@"svt", &e);
    Cmd(s, @"drug_adenosine", @{@"dose_mg": @6, @"outcome": @"recur"}, NULL);
    RunReset(); RunLive(s, e, 40.0, nil);
    CHECK(EQ([s snapshot].rhythm, @"svt") && EQ([s snapshot].rhythmOnset, nil) && EQ(G(Adeno(s), @"outcome_resolved"), @"recur"), @"adenosina 6 mg recidiva: di nuovo TPSV");
    CHECK(IN(MaxGap(gNow - 30, gNow), 2.5, 6.5), @"adenosina 6 mg: pausa %.1f s", MaxGap(gNow - 30, gNow));
    // esito automatico: deterministico a parità di comandi e con un esito noto
    s = Live(@"svt", &e); Cmd(s, @"drug_adenosine", @{@"dose_mg": @12}, NULL); Tick(s, 20);
    CHECK(HASOBJ(@[@"convert", @"recur", @"slow_only"], G(Adeno(s), @"outcome_resolved")), @"adenosina auto: esito %@", G(Adeno(s), @"outcome_resolved"));

    // --- flutter: blocco con le sole onde F, poi di nuovo 2:1 (non converte) ---
    s = Live(@"atrial_flutter", &e);
    Cmd(s, @"drug_adenosine", @{@"dose_mg": @12, @"outcome": @"convert"}, NULL);
    RunReset(); RunLive(s, e, 40.0, nil);
    CHECK(EQ([s snapshot].rhythm, @"atrial_flutter") && EQ(G(Adeno(s), @"outcome_resolved"), @"slow_only"), @"adenosina sul flutter: resta flutter (solo rallentamento)");
    gap = MaxGap(gNow - 35, gNow);
    CHECK(IN(gap, 3.0, 8.0), @"adenosina sul flutter: pausa ventricolare %.1f s", gap);
    CHECK(gRun.pmx - gRun.pmn > 0.15 && gRun.pmx - gRun.pmn < 0.5, @"flutter: onde F nella pausa (%.2f mV picco-picco)", gRun.pmx - gRun.pmn);
    CHECK(fabs(MeanRR(gNow - 5, gNow) - 0.4) < 0.02, @"flutter dopo l'adenosina: di nuovo 2:1 (RR %.3f)", MeanRR(gNow - 5, gNow));

    // --- tachicardia sinusale: rallentamento con onde P non condotte; TV: nessun effetto ---
    s = Live(@"sinus_tachycardia", &e);
    Cmd(s, @"drug_adenosine", @{@"dose_mg": @6}, NULL);
    p = nil; for (int i = 0; i < 60 && !p; i++) { Tick(s, 0.5); p = [s snapshot].rhythmOnset; }
    BOOL ponly = NO; for (NSInteger i = 0; p && i < p.beatCount; i++) if (p.beats[i].kind == SLBeatPOnly) ponly = YES;
    CHECK(p && EQ(p.variant, @"adenosine_sinus") && ponly, @"adenosina su tachicardia sinusale: onde P non condotte (%@)", p.variant);
    s = Live(@"vt_pulse", &e);
    Cmd(s, @"drug_adenosine", @{@"dose_mg": @12, @"outcome": @"convert"}, NULL); Tick(s, 22);
    CHECK([s snapshot].rhythmOnset == nil && EQ(G(Adeno(s), @"outcome_resolved"), @"no_effect") && EQ([s snapshot].rhythm, @"vt_pulse"), @"adenosina su TV: nessun effetto");
    // un comando di ritmo durante l'effetto lo interrompe
    s = Live(@"svt", &e); Cmd(s, @"drug_adenosine", @{@"dose_mg": @12, @"outcome": @"convert"}, NULL); Tick(s, 19);
    CHECK([[s snapshot].rhythmOnset.variant hasPrefix:@"adenosine"], @"adenosina: piano in corso");
    RhythmNow(s, @"vf", NULL);
    CHECK([s snapshot].rhythmOnset == nil && EQ([s snapshot].rhythm, @"vf"), @"adenosina: interrotta da un cambio di ritmo");
}
