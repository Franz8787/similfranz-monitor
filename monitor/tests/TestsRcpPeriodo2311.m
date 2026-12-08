// Portato da core-tests/.../TestsRcpPeriodo2311.kt (cuore Android) — back-port 04/12/2026
// ANDROID (BugFix 23/11, RCP solo se avviata): dopo l'analisi il DAE entra nel suo periodo RCP (invito, metronomo, 2 min)
// ma la RCP è IN CORSO solo con cpr_active (comando set_cpr della regia/controller). Senza: nessun feedback, niente
// «RCP IN CORSO», nessuna compressione nelle metriche, nessuna onda da compressioni; dopo il periodo: nuova analisi.
#import "Support.h"
#import "WaveformEngine.h"

static double ArtSpan(SimulationState *s) {
    WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:3]; [e updateWithSnapshot:[s snapshot]];
    double mn = 1e9, mx = -1e9;
    for (double t = gNow; t < gNow + 4.0; t += 0.004) { double v = [e artAt:t]; mn = MIN(mn, v); mx = MAX(mx, v); }
    return mx - mn;
}

void testRcpPeriodo2311(void) {
    for (NSString *rhythm in @[@"vf", @"asystole"]) {
        SimulationState *s = NewState(); Sensor(s, @"art", YES); Sensor(s, @"etco2", YES);
        Cmd(s, @"defib_mode", @"aed", NULL); RhythmNow(s, rhythm, NULL); Sensor(s, @"pads", YES);
        Tick(s, 20);
        if ([s snapshot].defib.aedPhase == SLAedReady) { Cmd(s, @"defib_shock", nil, NULL); Tick(s, 6); }   // dopo la nota «Shock erogato» (5 s)
        SLDefibInfo *d = [s snapshot].defib;
        CHECK(d.aedPhase == SLAedCPR, @"%@: dopo l'analisi il DAE entra nel periodo RCP", rhythm);
        CHECK(![s snapshot].cprActive, @"%@: periodo RCP senza set_cpr: la RCP NON è in corso", rhythm);
        CHECK(EQ(d.message, @"INIZIARE LA RCP"), @"%@: a schermo l'invito a iniziare la RCP, non «RCP IN CORSO» (%@)", rhythm, d.message);
        CHECK(HASSTR(d.voicePrompt, @"RCP"), @"%@: la voce invita alla RCP (%@)", rhythm, d.voicePrompt);
        // qualità scelta in anticipo dall'istruttore: nessun consiglio finché le compressioni non partono
        Cmd(s, @"set_cpr_quality", @{@"depth": @"shallow"}, NULL); Tick(s, 15);
        d = [s snapshot].defib;
        CHECK(EQ(d.message, @"INIZIARE LA RCP") && !HASSTR(d.voicePrompt, @"più forte") && !HASSTR(d.voicePrompt, @"efficaci"),
              @"%@: senza compressioni nessun feedback di qualità (%@ / %@)", rhythm, d.message, d.voicePrompt);
        NSDictionary *cm = [s snapshot].cprMetrics;
        CHECK(LONGV(cm[@"cpr_s"]) == 0 && LONGV(cm[@"ccf_percent"]) == 0, @"%@: metriche: nessun secondo di compressioni (%@)", rhythm, cm);
        CHECK(ArtSpan(s) < 6.0, @"%@: ART senza onde da compressioni (escursione %.1f)", rhythm, ArtSpan(s));
        CHECK(G([s stateDictionary], @"etco2_displayed") == nil, @"%@: senza RCP né ventilazioni nessun numero EtCO2 (%@)", rhythm, [s stateDictionary][@"etco2_displayed"]);
        // caso opposto: la regia avvia la RCP durante il periodo → feedback presente
        Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 2);
        d = [s snapshot].defib;
        CHECK([s snapshot].cprActive && EQ(d.message, @"SPINGERE PIÙ FORTE"), @"%@: RCP avviata: consiglio «Spingere più forte» (%@)", rhythm, d.message);
        Cmd(s, @"set_cpr_quality", @{@"depth": @"ok"}, NULL); Tick(s, 2);
        CHECK(EQ([s snapshot].defib.message, @"RCP IN CORSO"), @"%@: RCP corretta: «RCP IN CORSO»", rhythm);
        CHECK(LONGV([s snapshot].cprMetrics[@"cpr_s"]) >= 3, @"%@: le compressioni vere entrano nelle metriche", rhythm);
        CHECK(ArtSpan(s) > 10.0, @"%@: con la RCP l'arteriosa mostra le compressioni (%.1f)", rhythm, ArtSpan(s));
        // la regia la interrompe: di nuovo solo l'invito
        Cmd(s, @"set_cpr", @NO, NULL); Tick(s, 1);
        CHECK(EQ([s snapshot].defib.message, @"INIZIARE LA RCP"), @"%@: RCP interrotta nel periodo: di nuovo «INIZIARE LA RCP»", rhythm);
        // uscita dal periodo RCP: nuova analisi dopo i 2 min, senza che la RCP risulti avviata
        BOOL analyzed = NO; int k = 0;
        while (k++ < 140 && !analyzed) { Tick(s, 1); analyzed = [s snapshot].defib.aedPhase == SLAedAnalyzing; }
        CHECK(analyzed, @"%@: dopo i 2 min del periodo RCP il DAE avvia da sé una nuova analisi", rhythm);
        CHECK(![s snapshot].cprActive, @"%@: dopo la nuova analisi la RCP resta ferma", rhythm);
    }
}
