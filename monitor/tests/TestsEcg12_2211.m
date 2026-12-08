// Portato da core-tests/.../TestsEcg12_2211.kt (cuore Android) — back-port 04/12/2026
// ANDROID (12 derivazioni 22/11): morfologia dell'ECG (ST, blocchi di branca, BAV, elettroliti...), blocchi AV come disturbi
// di conduzione, modello a 12 derivazioni (proiezioni di Einthoven/Goldberger), carta 12D (cattura coerente col tracciato).
#import "Support.h"
#import "WaveformEngine.h"
#import "SFEcg12.h"
#import "SFEcgMorphology.h"
#import "SFRhythmOnset.h"
#import "SFScenarioStore.h"

static BOOL MorphCmd(SimulationState *s, id v, NSString **err) { return Cmd(s, @"set_ecg_morphology", v, err); }
static SLEcgModel *Model(NSDictionary *m) { return [SFEcg12 model:[SFEcgMorphology parse:m cur:[SLEcgMorph NORMAL] error:NULL]]; }
static double L(SLEcgModel *md, NSInteger l, double tau, double rr) { return [md lead:l tau:tau rr:rr hasP:YES pr:-1]; }
static SLEcgMeasures *Ms(SLEcgModel *md, double rr) { return [md measures:rr hasP:YES pr:-1]; }
// ST (mV) misurato come fa un cardiologo: 60 ms dopo il punto J rispetto alla linea isoelettrica (prima della P)
static double StAt(SLEcgModel *md, NSInteger l) { return L(md, l, md.jPt * md.qrsK + 0.06, 0.75) - L(md, l, -0.45, 0.75); }
static double Gs(double x, double mu, double s) { double z = (x - mu) / s; return exp(-0.5 * z * z); }
// complesso del monitor PRIMA del lavoro (ecgNarrow di WaveformEngine), per il confronto di retrocompatibilità
static double Legacy(double tau, double rr, BOOL v5) {
    double qt = 0.40 * sqrt(MIN(MAX(rr, 0.25), 2.0)), pT = -0.16 * MIN(1.0, sqrt(rr));
    return !v5 ? 0.12 * Gs(tau, pT, 0.025) - 0.10 * Gs(tau, -0.028, 0.008) + Gs(tau, 0.0, 0.010) - 0.25 * Gs(tau, 0.026, 0.009) + 0.28 * Gs(tau, qt * 0.62, qt * 0.11)
               : 0.09 * Gs(tau, pT, 0.024) - 0.08 * Gs(tau, -0.024, 0.007) + 1.45 * Gs(tau, 0.002, 0.0105) - 0.18 * Gs(tau, 0.028, 0.008) + 0.40 * Gs(tau, qt * 0.63, qt * 0.12);
}
// motore che ha disegnato `sec` secondi del tracciato (II e V5) aggiornandosi dallo stato
static WaveformEngine *Run(SimulationState *s, double sec, int seed) {
    WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:seed]; [e updateWithSnapshot:[s snapshot]];
    double t = gNow, end = gNow + sec; int k = 0;
    while (t < end) { [e ecgAt:t lead:SLLeadII]; [e ecgAt:t lead:SLLeadV]; [e plethAt:t]; t += 0.004; k++; if (k % 125 == 0) { gNow = t; [s tickAtTime:gNow]; [e updateWithSnapshot:[s snapshot]]; } }
    gNow = end;
    return e;
}
static NSArray<NSString *> *Events(SimulationState *s) {
    NSMutableArray *o = [NSMutableArray array]; id ev = G([s stateDictionary][@"defib"], @"events");
    if ([ev isKindOfClass:[NSArray class]]) for (id it in ev) [o addObject:STR(G(it, @"text")) ?: @""];
    return o;
}
static BOOL AnyPrefix(NSArray<NSString *> *a, NSString *p, NSString *also) { for (NSString *x in a) if ([x hasPrefix:p] && (!also || HASSTR(x, also))) return YES; return NO; }
static BOOL AnyHas(NSArray<NSString *> *a, NSString *n) { for (NSString *x in a) if (HASSTR(x, n)) return YES; return NO; }

void testEcg12_2211(void) {
    // --- retrocompatibilità: senza morfologia II e V5 sono identici al monitor di prima ---
    {
        SLEcgModel *md = [SFEcg12 model:[SLEcgMorph NORMAL]];
        double maxd = 0.0;
        for (NSNumber *rrn in @[@0.4, @0.75, @1.0, @1.5]) { double rr = rrn.doubleValue;
            for (double tau = -0.5; tau < 0.9; tau += 0.002) maxd = MAX(maxd, MAX(fabs(L(md, SL12II, tau, rr) - Legacy(tau, rr, NO)), fabs(L(md, SL12V5, tau, rr) - Legacy(tau, rr, YES)))); }
        CHECK(maxd < 1e-9, @"morfologia normale: II e V5 uguali al tracciato di prima (scarto max %.2e mV)", maxd);
        SLEcgMeasures *m = Ms(md, 0.75);
        CHECK(IN(m.prMs.integerValue, 120, 200) && IN(m.qrsMs, 80, 100) && IN(m.qtcMs, 360, 440) && IN(m.axisQrs, 30, 75),
              @"misure normali: PR %@ QRS %ld QTc %ld asse %ld", m.prMs, (long)m.qrsMs, (long)m.qtcMs, (long)m.axisQrs);
    }

    // --- comando e stato ---
    SimulationState *s = NewState();
    CHECK(EQ(G([s stateDictionary][@"ecg_morphology"], @"st"), @"none") && EQ([s stateDictionary][@"av_block_active"], @NO), @"di serie: morfologia normale, nessun blocco");
    NSString *err = nil;
    CHECK(!MorphCmd(s, @{@"st": @"stemi_marte"}, &err) && HASSTR(err, @"st must be one of"), @"st sconosciuto rifiutato");
    CHECK(!MorphCmd(s, @{@"colore": @"rosso"}, &err) && HASSTR(err, @"unknown field"), @"campo sconosciuto rifiutato");
    CHECK(!MorphCmd(s, (@{@"bbb": @"lbbb", @"extra": @[@"wpw"]}), &err) && HASSTR(err, @"wpw"), @"WPW con blocco di branca rifiutato");
    CHECK(!MorphCmd(s, (@{@"av_block": @"first", @"extra": @[@"wpw"]}), &err) && HASSTR(err, @"wpw"), @"WPW con BAV rifiutato");
    CHECK(!MorphCmd(s, (@{@"extra": @[@"hyperkalemia", @"hypokalemia"]}), &err) && HASSTR(err, @"mutually exclusive"), @"iper- e ipokaliemia insieme rifiutate");
    CHECK(!MorphCmd(s, (@{@"st": @"stemi_anterior", @"st_mm": @20}), &err) && HASSTR(err, @"st_mm"), @"st_mm fuori intervallo");
    CHECK(!MorphCmd(s, (@{@"av_block": @"first", @"pr_ms": @150}), &err) && HASSTR(err, @"pr_ms"), @"pr_ms fuori intervallo");
    CHECK(!MorphCmd(s, @5, &err), @"valore non oggetto rifiutato");
    CHECK(MorphCmd(s, (@{@"st": @"stemi_inferior", @"bbb": @"rbbb", @"extra": @[@"lvh"]}), NULL), @"combinazione STEMI + BBD + IVS accettata");
    id em = [s stateDictionary][@"ecg_morphology"];
    CHECK(EQ(G(em, @"st"), @"stemi_inferior") && EQ(G(em, @"bbb"), @"rbbb") && HASOBJ(G(em, @"extra"), @"lvh") && HASSTR(G(em, @"label"), @"STEMI inferiore"), @"stato ecg_morphology con etichetta");
    CHECK(AnyPrefix(Events(s), @"ECG: STEMI inferiore", nil), @"registro: «ECG: …» per il debriefing");
    CHECK(MorphCmd(s, @{@"bbb": @"none"}, NULL) && EQ(G([s stateDictionary][@"ecg_morphology"], @"st"), @"stemi_inferior"), @"aggiornamento parziale: gli altri campi restano");
    CHECK(MorphCmd(s, @"normal", NULL) && [s snapshot].ecgMorph.isNormal, @"\"normal\" azzera tutto");
    MorphCmd(s, (@{@"st": @"pericarditis", @"interpretation": @NO}), NULL);
    CHECK(![s snapshot].ecgMorph.interpretation, @"interpretazione disattivabile");
    // la morfologia resta col cambio di ritmo (substrato) e si azzera col reset
    MorphCmd(s, (@{@"st": @"stemi_anterior", @"interpretation": @YES}), NULL);
    RhythmNow(s, @"vf", NULL); RhythmNow(s, @"sinus", NULL);
    CHECK(EQ([s snapshot].ecgMorph.st, @"stemi_anterior"), @"lo STEMI resta dopo FV e ROSC");
    NSDictionary *ex = [s exportState]; SimulationState *s2 = NewState(); [s2 restoreState:ex error:NULL];
    CHECK(EQ([s2 snapshot].ecgMorph.st, @"stemi_anterior"), @"morfologia salvata e ripristinata (ripartenza)");
    Reset(s);
    CHECK([s snapshot].ecgMorph.isNormal, @"reset_scenario: morfologia normale");
    // transizione / fase di scenario con la morfologia
    CHECK(Cmd(s, @"transition", @{@"ecg_morphology": @{@"st": @"stemi_lateral"}}, NULL) && EQ([s snapshot].ecgMorph.st, @"stemi_lateral"), @"transition con ecg_morphology");
    CHECK(![s validateTransition:@{@"ecg_morphology": @{@"st": @"nulla"}} error:&err], @"validateTransition rifiuta una morfologia sbagliata");
    Cmd(s, @"transition", (@{@"rhythm": @"afib", @"ecg_morphology": @"normal"}), NULL);
    CHECK([s snapshot].rhythmOnset != nil && EQ([s snapshot].ecgMorph.st, @"stemi_lateral"), @"con un preludio la morfologia arriva insieme al ritmo");
    Tick(s, 8.0);
    CHECK(EQ([s snapshot].rhythm, @"afib") && [s snapshot].ecgMorph.isNormal, @"…e arriva all'arrivo del ritmo");

    // --- ST per territorio (con speculari) ---
    {
        SLEcgModel *inf = Model(@{@"st": @"stemi_inferior"});
        CHECK(StAt(inf, SL12III) > 0.2 && StAt(inf, SL12II) > 0.15 && StAt(inf, SL12aVF) > 0.15 && StAt(inf, SL12III) > StAt(inf, SL12II), @"STEMI inferiore: ST su in II, III, aVF (III > II)");
        CHECK(StAt(inf, SL12aVL) < -0.1 && StAt(inf, SL12I) < 0, @"STEMI inferiore: speculare in aVL e I");
        SLEcgModel *ant = Model(@{@"st": @"stemi_anterior"});
        CHECK(StAt(ant, SL12V2) > 0.25 && StAt(ant, SL12V3) > 0.25 && StAt(ant, SL12aVL) > 0.05 && StAt(ant, SL12III) < -0.08, @"STEMI anteriore: V2-V3 su, aVL su, III giù");
        SLEcgModel *lat = Model(@{@"st": @"stemi_lateral"});
        CHECK(StAt(lat, SL12I) > 0.1 && StAt(lat, SL12aVL) > 0.1 && StAt(lat, SL12V6) > 0.15 && StAt(lat, SL12III) < -0.08, @"STEMI laterale: I, aVL, V6 su; III giù");
        SLEcgModel *post = Model(@{@"st": @"stemi_posterior"});
        double mx = -9, mn = 9; for (double tq = -0.05; tq < 0.05; tq += 0.002) { double x = L(post, SL12V1, tq, 0.75); mx = MAX(mx, x); mn = MIN(mn, x); }
        CHECK(StAt(post, SL12V2) < -0.15 && mx > -mn, @"STEMI posteriore: ST giù in V1-V3 con R alta in V1");
        SLEcgModel *ns = Model(@{@"st": @"nstemi_depression"});
        CHECK(StAt(ns, SL12V5) < -0.1 && StAt(ns, SL12aVR) > 0.05, @"NSTEMI: ST giù in V5, su in aVR");
        SLEcgModel *lm = Model(@{@"st": @"left_main"});
        CHECK(StAt(lm, SL12aVR) > 0.15 && StAt(lm, SL12aVR) > StAt(lm, SL12V1), @"tronco comune: aVR su più di V1");
        SLEcgModel *per = Model(@{@"st": @"pericarditis"});
        double prII = L(per, SL12II, -0.065, 0.75) - L(per, SL12II, -0.45, 0.75);
        CHECK(StAt(per, SL12II) > 0.08 && StAt(per, SL12V5) > 0.08 && StAt(per, SL12aVR) < -0.05 && prII < -0.03, @"pericardite: ST diffuso su, aVR giù, PR sottoslivellato");
        SLEcgModel *big = Model(@{@"st": @"stemi_inferior", @"st_mm": @6});
        CHECK(StAt(big, SL12III) > 1.6 * StAt(inf, SL12III), @"st_mm cambia l'entità del sopraslivellamento");
        // Einthoven / Goldberger in tutte le morfologie: III = II − I, aVR + aVL + aVF = 0
        int bad = 0;
        for (NSString *st in SLEcgStValues()) for (NSString *b in SLEcgBbbValues()) {
            SLEcgModel *md = Model(@{@"st": st, @"bbb": b});
            for (double tau = -0.4; tau < 0.7; tau += 0.01) { double i = L(md, SL12I, tau, 0.8), ii = L(md, SL12II, tau, 0.8);
                if (fabs(L(md, SL12III, tau, 0.8) - (ii - i)) > 1e-9 || fabs(L(md, SL12aVR, tau, 0.8) + L(md, SL12aVL, tau, 0.8) + L(md, SL12aVF, tau, 0.8)) > 1e-9) bad++; }
        }
        CHECK(bad == 0, @"leggi di Einthoven e Goldberger rispettate in tutte le combinazioni ST × branca (%d scarti)", bad);
    }

    // --- blocchi di branca, emiblocco, WPW, elettroliti, QT ---
    {
        SLEcgModel *r = Model(@{@"bbb": @"rbbb"}), *l = Model(@{@"bbb": @"lbbb"});
        CHECK(Ms(r, 0.75).qrsMs >= 120 && Ms(l, 0.75).qrsMs >= 130, @"BBD e BBS: QRS largo (≥ 120 / ≥ 130 ms)");
        CHECK(L(r, SL12V1, 0.062, 0.75) > 0.4 && L(r, SL12V6, 0.062, 0.75) < -0.1 && L(r, SL12V1, 0.30, 0.75) < 0, @"BBD: R' in V1, S larga in V6, T negativa in V1");
        CHECK(L(l, SL12V1, 0.02, 0.75) < -1.0 && L(l, SL12V6, -0.026, 0.75) > 0 && StAt(l, SL12V2) > 0.1 && StAt(l, SL12V6) < -0.05,
              @"BBS: QS profonda in V1, niente q in V6, ST-T discordanti");
        SLEcgMeasures *laf = Ms(Model(@{@"bbb": @"lafb"}), 0.75);
        CHECK(IN(laf.axisQrs, -75, -31), @"emiblocco anteriore sinistro: asse %ld (< −30)", (long)laf.axisQrs);
        SLEcgMeasures *w = Ms(Model(@{@"extra": @[@"wpw"]}), 0.75);
        CHECK(w.prMs.integerValue < 125 && w.qrsMs > 110, @"WPW: PR corto %@, QRS largo %ld", w.prMs, (long)w.qrsMs);
        SLEcgModel *hk = Model(@{@"extra": @[@"hyperkalemia"]}), *n0 = [SFEcg12 model:[SLEcgMorph NORMAL]];
        CHECK(L(hk, SL12V3, 0.62 * 0.4 * sqrt(0.75) * 0.93, 0.75) > 1.8 * L(n0, SL12V3, 0.62 * 0.4 * sqrt(0.75), 0.75), @"iperkaliemia: T alte e appuntite");
        CHECK(Ms(Model(@{@"extra": @[@"hyperkalemia_severe"]}), 0.75).qrsMs > 160, @"iperkaliemia grave: QRS molto largo");
        SLEcgMeasures *lq = Ms(Model(@{@"extra": @[@"long_qt"]}), 1.0);
        CHECK(lq.qtcMs >= 480, @"QT lungo: QTc %ld", (long)lq.qtcMs);
        SLEcgMeasures *b1 = Ms(Model(@{@"av_block": @"first"}), 0.75);
        CHECK(IN(b1.prMs.integerValue, 260, 300), @"BAV 1°: PR %@", b1.prMs);
    }

    // --- blocchi AV: FC ventricolare coerente, frequenza atriale, polso solo sui QRS ---
    s = NewState(); Cmd(s, @"set_heart_rate", @80, NULL);
    MorphCmd(s, @{@"av_block": @"mobitz1"}, NULL);
    NSDictionary *d = [s stateDictionary];
    CHECK(INTV(d[@"heart_rate_bpm"]) == 60 && INTV(d[@"atrial_rate_bpm"]) == 80 && EQ(d[@"av_block_active"], @YES), @"Mobitz I: atri 80, FC ventricolare 60 (4:3 in media)");
    MorphCmd(s, @{@"av_block": @"2to1"}, NULL);
    d = [s stateDictionary];
    CHECK(INTV(d[@"heart_rate_bpm"]) == 40 && INTV(d[@"atrial_rate_bpm"]) == 80, @"BAV 2:1: FC 40 con atri a 80");
    MorphCmd(s, @{@"av_block": @"third"}, NULL);
    d = [s stateDictionary];
    CHECK(INTV(d[@"heart_rate_bpm"]) == 35 && INTV(d[@"atrial_rate_bpm"]) == 80, @"BAV 3°: scappamento ventricolare 35, atri 80");
    MorphCmd(s, @{@"escape": @"junctional"}, NULL);
    CHECK([s snapshot].heartRate == 45, @"BAV 3° con scappamento giunzionale: 45");
    RhythmNow(s, @"sinus_tachycardia", NULL);
    CHECK([s snapshot].heartRate == 45 && [s snapshot].atrialRate == 130, @"tachicardia sinusale con BAV 3°: atri 130, ventricoli fermi allo scappamento");
    RhythmNow(s, @"sinus", NULL);
    MorphCmd(s, @{@"av_block": @"none"}, NULL);
    CHECK([s snapshot].heartRate == 80 && ![s snapshot].avBlockActive, @"blocco tolto: i ventricoli tornano alla frequenza degli atri");
    // FA: solo il BAV 3° ha senso
    RhythmNow(s, @"afib", NULL); MorphCmd(s, @{@"av_block": @"mobitz1"}, NULL);
    CHECK(![s snapshot].avBlockActive, @"FA + Mobitz I: blocco non applicato (stato av_block_active false)");
    MorphCmd(s, @"normal", NULL);

    // motore: battiti, P non condotte, FC dalla carta, polso
    NSArray *avs = @[@"first", @"mobitz1", @"mobitz2", @"2to1", @"third"]; int hrT[5] = {80, 60, 60, 40, 35};
    for (int i = 0; i < 5; i++) {
        NSString *av = avs[i]; int hrTarget = hrT[i];
        SimulationState *st = NewState(); Cmd(st, @"set_heart_rate", @80, NULL); MorphCmd(st, @{@"av_block": av}, NULL);
        WaveformEngine *e = Run(st, 14.0, 21);
        SLEcg12Capture *c = [e capture12];
        CHECK(labs((long)(c.hr - hrTarget)) <= MAX(4, hrTarget / 8), @"%@: FC sulla carta %ld ≈ %d (FC ventricolare dello stato %ld)", av, (long)c.hr, hrTarget, (long)[st snapshot].heartRate);
        CHECK(AnyHas(c.reading.lines, @"Blocco AV"), @"%@: interpretazione con il blocco AV (%@)", av, c.reading.lines);
        // polso: niente polso «fantasma» dalle onde P (ogni battito perfuso è un QRS)
        BOOL okP = YES;
        for (double t = gNow - 10.0; t < gNow - 0.5; t += 0.05) { double pb = [e lastPerfusedBeatAtOrBefore:t], lb = [e lastBeatAtOrBefore:t]; if (pb > 0 && fabs(lb - pb) > 1e-9 && lb < pb) okP = NO; }
        CHECK(okP, @"%@: il polso segue solo i QRS", av);
    }
    {   // BAV 1°: PR lungo sulla carta
        SimulationState *st = NewState(); MorphCmd(st, (@{@"av_block": @"first", @"pr_ms": @320}), NULL);
        SLEcg12Capture *c = [Run(st, 12.0, 21) capture12];
        CHECK(IN(c.measures.prMs.integerValue, 300, 340), @"BAV 1° con pr_ms 320: PR sulla carta %@", c.measures.prMs);
    }
    // asistolia da BAV avanzato: le P restano
    {
        SimulationState *st = NewState(); MorphCmd(st, @{@"av_block": @"third"}, NULL);
        Cmd(st, @"set_rhythm", @"asystole", NULL);
        CHECK(EQ([st snapshot].rhythmOnset.variant, @"escape_failure"), @"BAV 3° -> asistolia: lo scappamento cede (variante escape_failure)");
        Tick(st, 20.0);
        CHECK(EQ([st snapshot].rhythm, @"asystole") && [st snapshot].avBlockActive && G([st stateDictionary], @"atrial_rate_bpm") != nil, @"asistolia ventricolare con onde P (blocco ancora attivo)");
        SLEcg12Capture *c = [Run(st, 12.0, 21) capture12];
        CHECK(c.hr == 0 && HASSTR(c.reading.lines.firstObject, @"solo onde P"), @"carta: asistolia ventricolare (solo onde P)");
        SimulationState *s3 = NewState(); Cmd(s3, @"set_heart_rate", @80, NULL); MorphCmd(s3, @{@"av_block": @"2to1"}, NULL);
        Cmd(s3, @"set_rhythm", @"asystole", NULL);
        CHECK(EQ([s3 snapshot].rhythmOnset.variant, @"av_block"), @"BAV 2:1 -> asistolia: sempre per blocco AV");
    }

    // --- tracciato del monitor: la morfologia si vede in II ---
    {
        SimulationState *st = NewState(); MorphCmd(st, (@{@"st": @"stemi_inferior", @"st_mm": @4}), NULL);
        WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:9]; [e updateWithSnapshot:[st snapshot]];
        WaveformEngine *e0 = [[WaveformEngine alloc] initWithSeed:9]; SimulationState *s0 = NewState(); [e0 updateWithSnapshot:[s0 snapshot]];
        double maxDiff = 0.0;
        for (double t = gNow; t < gNow + 5; t += 0.004) maxDiff = MAX(maxDiff, [e ecgAt:t lead:SLLeadII] - [e0 ecgAt:t lead:SLLeadII]);
        CHECK(maxDiff > 0.2, @"STEMI inferiore visibile sul tracciato II del monitor (+%.2f mV)", maxDiff);
    }

    // --- carta 12D: coerenza con il tracciato ---
    {
        SimulationState *st = NewState(); Cmd(st, @"set_heart_rate", @120, NULL); MorphCmd(st, @{@"st": @"stemi_anterior"}, NULL);
        WaveformEngine *e = Run(st, 12.0, 21);
        NSDate *t0 = [NSDate date]; SLEcg12Capture *c = [e capture12]; double ms = -[t0 timeIntervalSinceNow] * 1000.0;
        CHECK(c.leads.count == 12 && c.sampleCount == 2500 && c.fs == 250, @"carta: 12 derivazioni × 10 s a 250 Hz");
        CHECK(labs((long)(c.hr - 120)) <= 4, @"carta: FC %ld ≈ 120", (long)c.hr);
        CHECK(EQ(c.reading.headline, @"*** STEMI ACUTO ***"), @"interpretazione: *** STEMI ACUTO ***");
        CHECK(ms < 1500, @"cattura in %.0f ms", ms);
        // la striscia II della carta è il tracciato II del monitor (stessi battiti)
        double maxd = 0.0;
        WaveformEngine *e2 = [[WaveformEngine alloc] initWithSeed:21]; SimulationState *st2 = NewState(); Cmd(st2, @"set_heart_rate", @120, NULL); MorphCmd(st2, @{@"st": @"stemi_anterior"}, NULL);
        gNow -= 12.0; [e2 updateWithSnapshot:[st2 snapshot]];
        double t = gNow; int k = 0; NSMutableData *valsD = [NSMutableData data];
        while (t < gNow + 12.0) { double v = [e2 ecgAt:t lead:SLLeadII]; [e2 ecgAt:t lead:SLLeadV]; [e2 plethAt:t]; [valsD appendBytes:&v length:sizeof v]; t += 0.004; k++; if (k % 125 == 0) { [st2 tickAtTime:t]; [e2 updateWithSnapshot:[st2 snapshot]]; } }
        const double *vals = valsD.bytes; NSInteger nv = (NSInteger)(valsD.length / sizeof(double));
        const float *cII = [c lead:SL12II];
        for (NSInteger i = 0; i < 2400; i++) maxd = MAX(maxd, fabs(cII[i] - vals[nv - 2501 + i]));
        CHECK(maxd < 0.02, @"striscia II della carta = tracciato II del monitor (scarto %.3f mV)", maxd);
    }
    {
        SimulationState *st = NewState(); RhythmNow(st, @"vf", NULL);
        SLEcg12Capture *c = [Run(st, 12.0, 21) capture12];
        CHECK(c.hr == -1 && c.measures == nil && EQ(c.reading.lines.firstObject, @"Fibrillazione ventricolare"), @"carta in FV: FC ---, nessuna misura");
        SimulationState *off = NewStateRaw(); SLEcg12Capture *c2 = [Run(off, 3.0, 21) capture12];
        BOOL zero = YES; const float *z = [c2 lead:SL12II]; for (NSInteger i = 0; i < c2.sampleCount; i++) if (z[i] != 0.0f) zero = NO;
        CHECK(!c2.electrodes && zero, @"elettrodi staccati: carta vuota");
    }
    {   // interpretazione realistica: il posteriore isolato NON è segnalato come STEMI (come molti algoritmi)
        SimulationState *st = NewState(); MorphCmd(st, @{@"st": @"stemi_posterior"}, NULL);
        SLEcg12Capture *c = [Run(st, 11.0, 21) capture12];
        CHECK(c.reading.headline == nil && AnyHas(c.reading.lines, @"V1-V3"), @"posteriore isolato: nessun *** STEMI ***, sottoslivellamento V1-V3");
        SimulationState *sx = NewState(); MorphCmd(sx, (@{@"st": @"stemi_inferior", @"interpretation": @NO}), NULL);
        SLEcg12Capture *c2 = [Run(sx, 11.0, 21) capture12];
        CHECK(c2.reading.headline == nil && EQ(c2.reading.lines, @[@"Interpretazione automatica non attiva"]), @"interpretazione disattivata");
    }

    // --- registro: 12 derivazioni acquisito ---
    {
        NSString *lay = @"extrah";
        SimulationState *st = NewState(); Cmd(st, @"start_scenario", nil, NULL); MorphCmd(st, @{@"st": @"stemi_inferior"}, NULL);
        CHECK(Cmd(st, @"ecg12_acquired", (@{@"layout": lay, @"interpretation": @"*** STEMI ACUTO ***"}), NULL), @"ecg12_acquired accettato");
        CHECK(AnyPrefix(Events(st), @"12 derivazioni acquisito", @"STEMI inferiore"), @"registro: «12 derivazioni acquisito» con il quadro");
        id l = [st stateDictionary][@"ecg12_last"];
        CHECK(INTV(G(l, @"seq")) == 1 && EQ(G(l, @"layout"), lay) && HASSTR(G(l, @"interpretation"), @"STEMI"), @"stato ecg12_last");
    }

    // --- ANDROID (regia morfologie ECG 22/11): morfologia come campo della fase di uno scenario ---
    {
        SimulationState *st = NewState(); SFScenarioStore *sc = [[SFScenarioStore alloc] initWithPath:nil state:st];
        NSString *oe = nil;
        NSDictionary *ok = [sc save:@{@"name": @"ECG", @"phases": @[
            @{@"name": @"Inferiore", @"rhythm": @"sinus", @"params": @{@"heart_rate_bpm": @70}, @"ecg_morphology": @{@"st": @"stemi_inferior", @"st_mm": @3, @"av_block": @"first", @"pr_ms": @300}},
            @{@"name": @"Solo ECG", @"ecg_morphology": @{@"av_block": @"third", @"escape": @"junctional"}},
            @{@"name": @"Normale", @"ecg_morphology": @"normal"}]} error:&oe];
        CHECK(oe == nil && ok != nil, @"fase con ecg_morphology salvata (%@)", oe);
        NSArray *ph = ok[@"phases"];
        CHECK([G(AT(ph, 0), @"ecg_morphology") isKindOfClass:[NSDictionary class]] && EQ(G(AT(ph, 2), @"ecg_morphology"), @"normal"), @"ecg_morphology conservata nella fase (oggetto / \"normal\")");
        NSString *be = nil;
        [sc save:@{@"name": @"X", @"phases": @[@{@"ecg_morphology": @{@"bbb": @"lbbb", @"extra": @[@"wpw"]}}]} error:&be];
        CHECK(HASSTR(be, @"phase 1") && HASSTR(be, @"wpw"), @"fase con combinazione non ammessa rifiutata (%@)", be);
        NSString *be2 = nil;
        [sc save:@{@"name": @"X", @"phases": @[@{@"ecg_morphology": @{@"st": @"marte"}}]} error:&be2];
        CHECK(HASSTR(be2, @"ecg_morphology"), @"fase con valore sconosciuto rifiutata");
        NSString *sid = STR(ok[@"id"]);
        SLEcgMorph *(^M)(void) = ^SLEcgMorph *{ return [st snapshot].ecgMorph; };
        CHECK([sc start:sid phase:0 error:NULL] && EQ(M().st, @"stemi_inferior") && EQ(M().avBlock, @"first") && M().prMs == 300, @"fase 1: morfologia applicata");
        CHECK([sc next:NULL] && EQ(M().avBlock, @"third") && EQ(M().escape, @"junctional") && EQ(M().st, @"stemi_inferior"), @"fase con la sola morfologia: parziale, il resto resta");
        CHECK([sc next:NULL] && M().isNormal, @"fase \"normal\": ECG normale");
        // transizione di «Prepara» con la sola morfologia (regia): accettata, applicata subito
        CHECK(Cmd(st, @"transition", (@{@"params": @{}, @"duration_s": @30, @"ecg_morphology": @{@"bbb": @"lbbb"}}), NULL) && EQ(M().bbb, @"lbbb"), @"transition con la sola ecg_morphology");
    }
}
