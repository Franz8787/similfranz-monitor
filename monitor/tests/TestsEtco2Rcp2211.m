// Portato da core-tests/.../TestsEtco2Rcp2211.kt (cuore Android) — back-port 04/12/2026
// ANDROID (EtCO2 RCP 22/11): capnografia e pressione arteriosa cruenta durante l'arresto e la RCP, qualità della RCP
// dettagliata (frequenza numerica, profondità, rilascio, mani), affaticamento, cambio dell'operatore, adrenalina, pause, ROSC.
#import "Support.h"
#import "WaveformEngine.h"
#import "AlarmManager.h"
#import "SFSessionLog.h"

// ANDROID (EtCO2 visibile 24/11): questi test descrivono la modalità REALISTICA (solo ventilazioni vere), non più di serie
static SimulationState *NewStateR(void) { SimulationState *s = NewState(); Cmd(s, @"set_ventilation", @{@"etco2_cpr_display": @"realistic"}, NULL); return s; }
// arresto in FV con CO2 e ART collegate; RCP corretta avviata e lasciata andare `sec` secondi
static SimulationState *ArrestWithCpr(int sec) {
    SimulationState *s = NewStateR(); Sensor(s, @"etco2", YES); Sensor(s, @"art", YES);
    RhythmNow(s, @"vf", NULL); Tick(s, 30);
    Cmd(s, @"set_cpr", @YES, NULL); Tick(s, sec);
    return s;
}
static NSInteger Disp(SimulationState *s) { return INTV([s stateDictionary][@"etco2_displayed"]); }
// un'insufflazione e la sua lettura a fine espirazione
static NSInteger Breath(SimulationState *s) { Cmd(s, @"ventilate", nil, NULL); Tick(s, 3); return Disp(s); }
typedef struct { double min, max; int peaks; } Span;
// campiona una curva del motore sul tempo vero dello stato (gNow): minimo, massimo e numero di picchi sopra la soglia
static Span Sample(SimulationState *s, double sec, double thr, double (^f)(WaveformEngine *, double)) {
    WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:7]; [e updateWithSnapshot:[s snapshot]];
    Span r = {1e9, -1e9, 0}; BOOL up = NO;
    double t = gNow, end = gNow + sec;
    while (t < end) {
        double v = f(e, t); r.min = MIN(r.min, v); r.max = MAX(r.max, v);
        if (!up && v > thr) { r.peaks++; up = YES; } else if (up && v < thr * 0.7) up = NO;
        t += 0.004;
    }
    return r;
}
static double (^ART)(WaveformEngine *, double) = ^double(WaveformEngine *e, double t) { return [e artAt:t]; };
static double (^CO2)(WaveformEngine *, double) = ^double(WaveformEngine *e, double t) { return [e capnoAt:t]; };
static BOOL HasEvent(SimulationState *s, NSString *needle) {
    id ev = G([s stateDictionary][@"defib"], @"events");
    if ([ev isKindOfClass:[NSArray class]]) for (id it in ev) if (HASSTR(G(it, @"text"), needle)) return YES;
    return NO;
}
static NSInteger Co2(SimulationState *s) { return INTV([s stateDictionary][@"etco2_mmhg"]); }

void testEtco2Rcp2211(void) {
    // --- arresto senza RCP: EtCO2 e ART crollano, niente onde ---
    SimulationState *s = NewStateR(); Sensor(s, @"etco2", YES); Sensor(s, @"art", YES);
    RhythmNow(s, @"vf", NULL); Tick(s, 20);
    NSDictionary *d = [s stateDictionary];
    // 24/11 (Gutiérrez 2021): senza ventilazioni la CO2 resta negli alveoli, ma nessuno espira: nessun numero
    CHECK(ISNULL(d, @"etco2_displayed") && EQ(d[@"etco2_cpr_mode"], @"auto"), @"arresto senza RCP: nessuna espirazione, nessun numero (%@), modello attivo", d[@"etco2_displayed"]);
    Span a = Sample(s, 3.0, 1e9, ART);
    CHECK(a.max - a.min < 5 && a.max < 19, @"arresto senza RCP: ART quasi piatta ~15, solo il tremolio della FV (%.1f-%.1f)", a.min, a.max);
    CHECK(IN([s snapshot].artDisplayedSystolic, 14, 18), @"arresto senza RCP: numeri ART ~15");
    CHECK(EQ(d[@"cpr_rate_quality"], @"ok") && EQ(d[@"cpr_depth_quality"], @"ok") && EQ(d[@"cpr_recoil_quality"], @"ok") && EQ(d[@"cpr_hands_quality"], @"ok") &&
          INTV(d[@"cpr_rate_cpm"]) == 110 && DBLV(d[@"cpr_fatigue"]) == 0.0, @"di serie la RCP è fatta bene (tutto ok, 110/min, nessun affaticamento)");

    // --- RCP corretta: EtCO2 15-20, numero solo con le ventilazioni, oscillazioni da compressione ---
    s = ArrestWithCpr(40);
    d = [s stateDictionary];
    CHECK(IN(INTV(d[@"etco2_mmhg"]), 15, 20), @"RCP corretta: EtCO2 del modello 15-20 (%ld)", (long)INTV(d[@"etco2_mmhg"]));
    CHECK(ISNULL(d, @"etco2_displayed") && [s snapshot].respRate == 0, @"RCP senza ventilazioni: nessun numero (APNEA)");
    CHECK(HASSTR([[AlarmManager evaluate:[s snapshot]].messages componentsJoinedByString:@","], @"APNEA"), @"RCP senza ventilazioni: allarme APNEA");
    Span c = Sample(s, 6.0, 1.0, CO2);
    CHECK(c.max > 1.5 && c.max < 6, @"RCP senza ventilazioni: solo piccole oscillazioni (max %.1f mmHg)", c.max);
    CHECK(IN(c.peaks, 10, 12), @"oscillazioni alla frequenza delle compressioni: 110/min = 11 in 6 s (%d)", c.peaks);
    NSInteger good = Breath(s);
    CHECK(IN(good, 15, 20), @"RCP corretta: EtCO2 a monitor alla ventilazione 15-20 (%ld)", (long)good);
    // onda alla ventilazione con il picco giusto
    Cmd(s, @"ventilate", nil, NULL); double b0 = gNow;
    {
        WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:2]; [e updateWithSnapshot:[s snapshot]];
        double pk = 0.0; for (double t = b0 + 1.4; t < b0 + 2.7; t += 0.01) pk = MAX(pk, [e capnoAt:t]);
        double bc = [[s snapshot].breathCo2.lastObject doubleValue];
        CHECK(fabs(pk - bc) < 3.5 && pk > 12, @"onda alla ventilazione: plateau %.1f ~ picco dell'atto %.0f", pk, bc);
    }
    // 30:2: seconda insufflazione ravvicinata un po' più bassa
    gNow += 1.5; Cmd(s, @"ventilate", nil, NULL);
    NSArray<NSNumber *> *bc = [s snapshot].breathCo2;
    CHECK(bc.count >= 2 && bc[bc.count - 1].doubleValue <= bc[bc.count - 2].doubleValue, @"30:2: la seconda insufflazione non supera la prima");
    // ART: un'onda per compressione, ~80/28
    a = Sample(s, 6.0, 50.0, ART);
    CHECK(IN(a.peaks, 10, 12) && IN(a.max, 70.0, 92.0) && IN(a.min, 24.0, 32.0), @"RCP corretta: ART %d onde in 6 s, %.0f/%.0f", a.peaks, a.max, a.min);
    SLSnapshot *sn = [s snapshot];
    CHECK(IN(sn.artDisplayedSystolic, 70, 92) && IN(sn.artDisplayedDiastolic, 24, 32) && fabs(sn.artDisplayedSystolic - a.max) < 6,
          @"RCP corretta: numeri ART coerenti con la curva (%ld/%ld)", (long)sn.artDisplayedSystolic, (long)sn.artDisplayedDiastolic);

    // --- superficiale ---
    Cmd(s, @"cpr_rescuer_change", nil, NULL); Cmd(s, @"set_cpr_quality", @{@"depth": @"shallow"}, NULL); Tick(s, 60);
    NSInteger shallow = Breath(s);
    CHECK(IN(shallow, 7, 12), @"RCP superficiale: EtCO2 8-12 (%ld)", (long)shallow);
    a = Sample(s, 4.0, 30.0, ART);
    CHECK(IN(a.max, 36.0, 52.0) && a.min < 20, @"RCP superficiale: ART ~45/<20 (%.0f/%.0f)", a.max, a.min);
    CHECK([s snapshot].co2CompressionAmp < 2.0, @"superficiale: oscillazioni del capnogramma più piccole");

    // --- frequenza numerica: lenta 85, veloce 140, continua ---
    Cmd(s, @"cpr_rescuer_change", nil, NULL); Cmd(s, @"set_cpr_quality", (@{@"depth": @"ok", @"rate_cpm": @85}), NULL); Tick(s, 60);
    d = [s stateDictionary];
    CHECK(EQ(d[@"cpr_rate_quality"], @"slow") && INTV(d[@"cpr_rate_cpm"]) == 85, @"rate_cpm 85 -> categoria lenta");
    NSInteger slow = Breath(s);
    CHECK(IN(slow, 9, 14), @"RCP lenta 85/min: EtCO2 ~12 (%ld)", (long)slow);
    a = Sample(s, 6.0, 50.0, ART);
    CHECK(IN(a.peaks, 8, 9) && a.min < 23, @"RCP lenta: onde rade (%d in 6 s, 85/min) e diastolica più bassa (%.0f)", a.peaks, a.min);
    Cmd(s, @"cpr_rescuer_change", nil, NULL); Cmd(s, @"set_cpr_quality", @{@"rate": @"fast"}, NULL); Tick(s, 60);
    CHECK(INTV([s stateDictionary][@"cpr_rate_cpm"]) == 140 && EQ([s stateDictionary][@"cpr_rate_quality"], @"fast"), @"categoria vecchia «fast» -> 140/min");
    NSInteger fast = Breath(s);
    a = Sample(s, 6.0, 45.0, ART);
    CHECK(IN(fast, 12, 17) && IN(a.peaks, 13, 15) && a.max < 75, @"RCP veloce 140/min: EtCO2 %ld, %d onde in 6 s, picchi %.0f", (long)fast, a.peaks, a.max);
    Cmd(s, @"cpr_rescuer_change", nil, NULL); Cmd(s, @"set_cpr_quality", @{@"rate_cpm": @112}, NULL); Tick(s, 60);
    CHECK(EQ([s stateDictionary][@"cpr_rate_quality"], @"ok"), @"rate_cpm 112 -> corretta");
    CHECK(!Cmd(s, @"set_cpr_quality", @{@"rate_cpm": @250}, NULL) && !Cmd(s, @"set_cpr_quality", @{@"recoil": @"boh"}, NULL) && !Cmd(s, @"set_cpr_quality", @{@"hands": @3}, NULL),
          @"valori fuori range rifiutati");
    // continuità: 100..120 uguale, poi calo graduale
    {
        NSInteger v[4]; int rates[4] = {100, 120, 125, 135};
        for (int i = 0; i < 4; i++) { SimulationState *x = ArrestWithCpr(5); Cmd(x, @"set_cpr_quality", @{@"rate_cpm": @(rates[i])}, NULL); Tick(x, 80); v[i] = Co2(x); }
        CHECK(labs((long)(v[0] - v[1])) <= 1 && v[2] <= v[1] && v[3] < v[1], @"efficacia continua con la frequenza: 100 %ld, 120 %ld, 125 %ld, 135 %ld", (long)v[0], (long)v[1], (long)v[2], (long)v[3]);
    }

    // --- rilascio incompleto e mani ---
    s = ArrestWithCpr(30); Cmd(s, @"cpr_rescuer_change", nil, NULL);
    Span ref = Sample(s, 3.0, 50.0, ART);
    Cmd(s, @"cpr_rescuer_change", nil, NULL); Cmd(s, @"set_cpr_quality", @{@"recoil": @"incomplete"}, NULL); Cmd(s, @"cpr_rescuer_change", nil, NULL); Tick(s, 40); Cmd(s, @"cpr_rescuer_change", nil, NULL);
    d = [s stateDictionary];
    a = Sample(s, 3.0, 50.0, ART);
    CHECK(EQ(d[@"cpr_recoil_quality"], @"incomplete") && a.min > ref.min + 2 && a.max < ref.max - 4,
          @"rilascio incompleto: diastolica più alta (%.0f > %.0f), picchi più bassi (%.0f < %.0f)", a.min, ref.min, a.max, ref.max);
    CHECK(IN(INTV(d[@"etco2_mmhg"]), 13, 17), @"rilascio incompleto: EtCO2 più bassa di qualche mmHg (%ld)", (long)INTV(d[@"etco2_mmhg"]));
    Cmd(s, @"cpr_rescuer_change", nil, NULL); Cmd(s, @"set_cpr_quality", (@{@"recoil": @"ok", @"hands": @"wrong"}), NULL); Tick(s, 40); Cmd(s, @"cpr_rescuer_change", nil, NULL);
    a = Sample(s, 3.0, 40.0, ART);
    CHECK(EQ([s stateDictionary][@"cpr_hands_quality"], @"wrong") && IN(Co2(s), 11, 16) && a.max < ref.max - 10,
          @"mani sbagliate: EtCO2 %ld, picchi ART %.0f", (long)Co2(s), a.max);
    CHECK(HasEvent(s, @"rilascio incompleto") && HasEvent(s, @"mani in posizione sbagliata"), @"qualità RCP nel registro");

    // --- affaticamento e cambio dell'operatore ---
    s = ArrestWithCpr(20);
    NSInteger fresh = Co2(s);
    Tick(s, 130);
    d = [s stateDictionary];
    CHECK(DBLV(d[@"cpr_fatigue"]) >= 0.9 && INTV(d[@"etco2_mmhg"]) <= fresh - 2, @"affaticamento dopo 2,5 min: %.2f, EtCO2 %ld -> %ld", DBLV(d[@"cpr_fatigue"]), (long)fresh, (long)INTV(d[@"etco2_mmhg"]));
    NSInteger tiredDia = [s snapshot].artDisplayedDiastolic;
    CHECK(tiredDia < 25, @"affaticamento: diastolica ART sotto 25 (%ld)", (long)tiredDia);
    CHECK(Cmd(s, @"cpr_rescuer_change", nil, NULL) && DBLV([s stateDictionary][@"cpr_fatigue"]) == 0.0 && HasEvent(s, @"cambio dell'operatore"), @"cpr_rescuer_change: affaticamento azzerato, nel registro");
    Tick(s, 40);
    CHECK(Co2(s) >= fresh - 1 && [s snapshot].artDisplayedDiastolic > tiredDia + 2, @"dopo il cambio EtCO2 e diastolica risalgono");
    // la voce del registro «Cambio dell'operatore alle compressioni» fa lo stesso
    Tick(s, 130); SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s];
    [lg add:@"action" text:@"Cambio dell'operatore alle compressioni" tag:nil by:@"istr"];
    CHECK(DBLV([s stateDictionary][@"cpr_fatigue"]) == 0.0, @"voce di registro «Cambio dell'operatore»: affaticamento azzerato");

    // --- adrenalina: EtCO2 giù di poco, diastolica su ---
    s = ArrestWithCpr(60); Cmd(s, @"cpr_rescuer_change", nil, NULL); Tick(s, 1);
    NSInteger e0 = Co2(s), d0 = [s snapshot].artDisplayedDiastolic;
    [[[SFSessionLog alloc] initWithPath:nil state:s] add:@"drug" text:@"Adrenalina 1 mg" tag:nil by:@"istr"];
    Tick(s, 90); Cmd(s, @"cpr_rescuer_change", nil, NULL); Tick(s, 1);
    CHECK(Co2(s) <= e0 - 2 && [s snapshot].artDisplayedDiastolic >= d0 + 5,
          @"adrenalina: EtCO2 %ld -> %ld (giù), diastolica %ld -> %ld (su)", (long)e0, (long)Co2(s), (long)d0, (long)[s snapshot].artDisplayedDiastolic);
    for (int i = 0; i < 5; i++) { Tick(s, 60); Cmd(s, @"cpr_rescuer_change", nil, NULL); }
    CHECK(labs((long)(Co2(s) - e0)) <= 1, @"adrenalina: effetto finito dopo 5 min");

    // --- pausa delle compressioni: crollo in pochi secondi, nessuna onda; ripresa ---
    s = ArrestWithCpr(40); Breath(s);
    Cmd(s, @"set_cpr", @NO, NULL); Tick(s, 1);
    CHECK([s snapshot].ventilationManual && Cmd(s, @"ventilate", nil, NULL), @"pausa: il paziente senza polso non respira da solo (ventilazione manuale anche mentre la FR scende)");
    Tick(s, 5);
    a = Sample(s, 2.0, 1e9, ART);
    CHECK(a.max - a.min < 5 && a.max < 22, @"pausa: ART senza onde, crollata (%.0f-%.0f)", a.min, a.max);
    // 24/11 (Gutiérrez et al., PLoS ONE 2021): in pausa senza ROSC l'EtCO2 cala ~11 % a ogni ventilazione, non crolla di colpo
    CHECK([s snapshot].co2CompressionAmp == 0.0, @"pausa: nessuna oscillazione da compressione");
    NSInteger p1 = Breath(s); Tick(s, 3); NSInteger p2 = Breath(s); Tick(s, 3); NSInteger p3 = Breath(s);
    CHECK(IN(p1, 10, 20) && p3 < p1 && p3 >= p1 * 0.6, @"pausa: ogni ventilazione abbassa l'EtCO2 di ~11 %% (%ld -> %ld -> %ld)", (long)p1, (long)p2, (long)p3);
    Tick(s, 14);
    Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 2);
    CHECK(Co2(s) < 17, @"ripresa: l'EtCO2 non torna di colpo");
    Tick(s, 30);
    CHECK(IN(Breath(s), 14, 20) && [s snapshot].artDisplayedDiastolic >= 24, @"ripresa: dopo ~30 s EtCO2 e diastolica di nuovo buone");

    // --- iperventilazione: EtCO2 per atto e ART più basse ---
    s = ArrestWithCpr(60); Cmd(s, @"cpr_rescuer_change", nil, NULL);
    NSInteger normal = Breath(s), diaN = [s snapshot].artDisplayedDiastolic;
    for (int i = 0; i < 30; i++) { Cmd(s, @"ventilate", nil, NULL); Tick(s, 2); }
    Cmd(s, @"cpr_rescuer_change", nil, NULL); Tick(s, 15); Cmd(s, @"cpr_rescuer_change", nil, NULL);
    NSInteger hyper = Breath(s);
    CHECK(hyper <= normal * 0.75 && [s snapshot].artDisplayedDiastolic < diaN, @"iperventilazione 30/min: EtCO2 %ld -> %ld, diastolica %ld -> %ld", (long)normal, (long)hyper, (long)diaN, (long)[s snapshot].artDisplayedDiastolic);

    // --- ROSC: aumento brusco e sostenuto, onde proprie del ritmo ---
    s = ArrestWithCpr(60); NSInteger pre = Breath(s);
    RhythmNow(s, @"sinus", NULL); Tick(s, 6);
    CHECK([s snapshot].etco2 >= pre + 10 && G([s stateDictionary], @"etco2_cpr_mode") == nil, @"ROSC: EtCO2 %ld -> %ld (>= +10)", (long)pre, (long)[s snapshot].etco2);
    a = Sample(s, 4.0, 1e9, ART);
    CHECK(a.max - a.min > 15 && [s snapshot].artDisplayedSystolic == [s snapshot].systolic, @"ROSC: onde arteriose pulsatili e numeri del paziente");

    // --- valore forzato dall'istruttore: priorità sul modello ---
    s = ArrestWithCpr(40);
    Cmd(s, @"set_etco2", @38, NULL); Tick(s, 20);
    CHECK(EQ([s stateDictionary][@"etco2_cpr_mode"], @"instructor") && Co2(s) == 38 && IN(Breath(s), 36, 44), @"istruttore: valore forzato (38) durante le compressioni (24/11: + fino al 15 %% col massaggio buono e continuo)");
    Cmd(s, @"set_cpr", @NO, NULL); Tick(s, 8);
    { NSInteger b1 = Breath(s); Tick(s, 3); NSInteger b2 = Breath(s);
      CHECK(b2 < b1 && Co2(s) == 38, @"istruttore: in pausa cala a ogni ventilazione (%ld -> %ld), il valore impostato resta", (long)b1, (long)b2); }
    Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 40);
    CHECK(Breath(s) >= 34, @"istruttore: alla ripresa torna il suo valore");
    Cmd(s, @"cpr_rescuer_change", nil, NULL); Cmd(s, @"set_cpr_quality", @{@"depth": @"ok"}, NULL); Tick(s, 60);
    CHECK(EQ([s stateDictionary][@"etco2_cpr_mode"], @"auto") && IN(Co2(s), 13, 20), @"toccando la qualità RCP si torna al modello");
    // la fase di scenario che AVVIA l'arresto con etco2 0 non blocca il modello
    s = NewStateR(); Sensor(s, @"etco2", YES);
    Cmd(s, @"transition", (@{@"rhythm": @"pea", @"params": @{@"etco2_mmhg": @0}, @"duration_s": @10}), NULL);
    Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 40);
    CHECK(EQ([s stateDictionary][@"etco2_cpr_mode"], @"auto") && Co2(s) >= 14, @"fase che avvia l'arresto: decide il modello");
    // senza fisiologia automatica: come prima, vale il valore impostato
    s = NewStateR(); Sensor(s, @"etco2", YES); Cmd(s, @"set_auto_physiology", @NO, NULL); RhythmNow(s, @"vf", NULL); Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 30);
    CHECK(G([s stateDictionary], @"etco2_cpr_mode") == nil && Co2(s) == 35, @"senza fisiologia automatica l'EtCO2 resta quella impostata");

    // --- linea CO2 / trasduttore staccati: niente ---
    s = ArrestWithCpr(30); Sensor(s, @"etco2", NO); Sensor(s, @"art", NO); Cmd(s, @"ventilate", nil, NULL);
    c = Sample(s, 3.0, 1e9, CO2);
    CHECK(c.max == 0.0 && [s snapshot].artDisplayedSystolic == -1, @"sonde staccate: capnogramma piatto, ART «--»");

    // --- reset e ripristino ---
    s = ArrestWithCpr(30); Cmd(s, @"set_cpr_quality", (@{@"rate_cpm": @95, @"recoil": @"incomplete", @"hands": @"wrong", @"depth": @"shallow"}), NULL); Breath(s);
    NSDictionary *back = [NSJSONSerialization JSONObjectWithData:[NSJSONSerialization dataWithJSONObject:[s exportState] options:0 error:NULL] options:0 error:NULL];
    SimulationState *s2 = NewStateRaw(); CHECK([s2 restoreState:back error:NULL], @"ripristino: riuscito");
    NSMutableArray *diff = [NSMutableArray array];
    for (NSString *k in @[@"cpr_rate_cpm", @"cpr_rate_quality", @"cpr_recoil_quality", @"cpr_hands_quality", @"cpr_fatigue", @"etco2_mmhg", @"etco2_displayed", @"etco2_cpr_mode", @"art_displayed_diastolic_mmhg"])
        if (!EQ([s stateDictionary][k], [s2 stateDictionary][k])) [diff addObject:k];
    CHECK(diff.count == 0, @"ripristino: qualità RCP e modello identici %@", diff);
    Reset(s); d = [s stateDictionary];
    CHECK(EQ(d[@"cpr_recoil_quality"], @"ok") && EQ(d[@"cpr_hands_quality"], @"ok") && INTV(d[@"cpr_rate_cpm"]) == 110 && EQ(d[@"cpr_depth_quality"], @"ok") && DBLV(d[@"cpr_fatigue"]) == 0.0,
          @"reset_scenario: RCP di nuovo «fatta bene»");
}
