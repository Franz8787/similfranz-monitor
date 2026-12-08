// Portato da core-tests/.../TestsRcpDae2511.kt (cuore Android) — back-port 04/12/2026
// similFranz Monitor — test del 25/11: stanchezza di chi comprime allineata ai 2 minuti del DAE (anche con il polso),
// peggioramento automatico senza cambio, «Movimento rilevato» solo dopo l'invito a sospendere la RCP, esito della scarica
// che si chiude da solo dopo 10 s, tempi nel registro e scarica con un operatore a contatto. In TUTTI i layout disponibili.
#import "Support.h"

static BOOL Ev(SimulationState *s, NSString *needle) {
    id ev = G([s stateDictionary][@"defib"], @"events");
    if (![ev isKindOfClass:[NSArray class]]) return NO;
    for (id it in ev) if (HASSTR(G(it, @"text"), needle)) return YES;
    return NO;
}

void testRcpDae2511(void) {
    // ---- stanchezza: piena a 2 min di compressioni, superficiale da sola, a 4 min anche il rilascio; il cambio la azzera
    {
        SimulationState *s = NewState(); RhythmNow(s, @"vf", NULL); Tick(s, 5);
        Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 60);
        NSDictionary *d = [s stateDictionary];
        CHECK(DBLV(d[@"cpr_fatigue"]) >= 0.45 && DBLV(d[@"cpr_fatigue"]) <= 0.55 && EQ(d[@"cpr_depth_quality"], @"ok"), @"stanchezza a 1 min: %.2f", DBLV(d[@"cpr_fatigue"]));
        Tick(s, 61); d = [s stateDictionary];
        CHECK(DBLV(d[@"cpr_fatigue"]) == 1.0 && EQ(d[@"cpr_depth_quality"], @"shallow") && EQ(d[@"cpr_recoil_quality"], @"ok"), @"a 2 min: stanchezza %.2f, profondità %@", DBLV(d[@"cpr_fatigue"]), d[@"cpr_depth_quality"]);
        CHECK(Ev(s, @"compressioni superficiali per stanchezza"), @"registro: superficiali per stanchezza");
        Tick(s, 120); d = [s stateDictionary];
        CHECK(EQ(d[@"cpr_depth_quality"], @"shallow") && EQ(d[@"cpr_recoil_quality"], @"incomplete"), @"a 4 min senza cambio: anche il rilascio incompleto");
        Cmd(s, @"cpr_rescuer_change", nil, NULL); d = [s stateDictionary];
        CHECK(DBLV(d[@"cpr_fatigue"]) == 0.0 && EQ(d[@"cpr_depth_quality"], @"ok") && EQ(d[@"cpr_recoil_quality"], @"ok"), @"cambio dell'operatore: tutto torna come impostato");
    }
    // ---- con un ritmo con polso (RCP dopo la scarica) la stanchezza sale lo stesso; il passaggio ad arresto non la azzera
    {
        SimulationState *s = NewState(); RhythmNow(s, @"sinus", NULL); Tick(s, 3);
        Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 60);
        double f = DBLV([s stateDictionary][@"cpr_fatigue"]);
        CHECK(f >= 0.45 && f <= 0.55, @"RCP su sinusale: stanchezza %.2f dopo 1 min", f);
        RhythmNow(s, @"vf", NULL); Tick(s, 1);
        CHECK(DBLV([s stateDictionary][@"cpr_fatigue"]) >= 0.45, @"il passaggio ad arresto non azzera la stanchezza");
    }
    // ---- DAE in ogni layout
    int n = 0;
    for (NSString *lay in [SimulationState supportedLayouts]) {
        SimulationState *s = NewState();
        if (!Cmd(s, @"set_layout", lay, NULL)) continue;
        n++;
        Cmd(s, @"defib_mode", @"aed", NULL); RhythmNow(s, @"vf", NULL); Sensor(s, @"pads", YES);
        Tick(s, 20);
        SLDefibInfo *d = [s snapshot].defib;
        if (d.aedPhase != SLAedReady) { CHECK(NO, @"%@: DAE non carico dopo 20 s (fase %ld)", lay, (long)d.aedPhase); continue; }
        Tick(s, 3);
        Cmd(s, @"patient_touch", @5, NULL); Cmd(s, @"defib_shock", nil, NULL);
        d = [s snapshot].defib;
        CHECK(d.shockCount == 1, @"%@: scarica", lay);
        CHECK(Ev(s, @"SHOCK premuto"), @"%@: tempo dall'invito alla scarica nel registro", lay);
        CHECK(Ev(s, @"operatore a contatto"), @"%@: scarica con paziente toccato nel registro", lay);
        CHECK(EQ(G([s stateDictionary][@"defib"], @"outcome_pending"), @YES), @"%@: domanda sull'esito aperta", lay);
        Tick(s, 10.5);
        CHECK(EQ(G([s stateDictionary][@"defib"], @"outcome_pending"), @NO) && EQ([s snapshot].rhythm, @"vf") && Ev(s, @"nessuna scelta in 10 s"), @"%@: esito chiuso da solo dopo 10 s, resta FV", lay);
        // ciclo di RCP: 2 min pieni, poi analisi; prima l'invito, il «Movimento rilevato» solo dopo
        Cmd(s, @"set_cpr", @YES, NULL);
        Tick(s, 120 - 11.0 - 0.5);
        CHECK([s snapshot].defib.aedPhase == SLAedCPR, @"%@: ancora RCP poco prima dei 2 min", lay);
        Tick(s, 1.5);
        d = [s snapshot].defib;
        CHECK(d.aedPhase == SLAedAnalyzing && !HASSTR(d.voicePrompt, @"Movimento"), @"%@: a 2 min analisi con l'invito (voce: %@)", lay, d.voicePrompt);
        Tick(s, 4);
        CHECK(!HASSTR([s snapshot].defib.voicePrompt, @"Movimento"), @"%@: niente «Movimento rilevato» mentre si dice di sospendere", lay);
        Tick(s, 3);
        CHECK(HASSTR([s snapshot].defib.voicePrompt, @"Movimento rilevato"), @"%@: RCP che continua dopo l'invito = movimento rilevato (%@)", lay, [s snapshot].defib.voicePrompt);
        Cmd(s, @"set_cpr", @NO, NULL); RhythmNow(s, @"asystole", NULL); Tick(s, 14);
        CHECK([s snapshot].defib.aedPhase == SLAedCPR, @"%@: asistolia: shock non consigliato", lay);
        Tick(s, 4); Cmd(s, @"set_cpr", @YES, NULL);
        CHECK(Ev(s, @"Shock non consigliato: RCP ripresa dopo"), @"%@: ripresa della RCP dopo il non consigliato nel registro", lay);
    }
    CHECK(n >= 1, @"layout provati: %d", n);
    printf("  (DAE 25/11 provato in %d layout)\n", n);
}
