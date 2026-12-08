// 05/12/2026 — «Tempi critici» IRC 2025 nel debriefing (SFSessionLog criticalTimesForEntries / summary.critical).
// Soglie: INVENTARIO_porting/TEMPI_CRITICI_IRC2025.md. «Immediato / il prima possibile» = da discutere, mai una soglia inventata.
#import "Support.h"
#import "Tests.h"
#import "SFSessionLog.h"

static NSDictionary *Row(NSDictionary *ep, NSString *ident) { for (NSDictionary *r in G(ep, @"rows")) if (EQ(r[@"id"], ident)) return r; return nil; }
static NSMutableDictionary *E(NSInteger t, NSString *k, NSString *text, NSString *tag) {
    NSMutableDictionary *d = [@{@"t": @(t), @"k": k, @"text": text} mutableCopy]; if (tag) d[@"tag"] = tag; return d;
}

void testTempiCritici0512(void) {
    // 1) episodio in FV con tutto: riconoscimento, aiuto prima dell'arresto, RCP, tre scariche, farmaci, intubazione, ROSC e dopo
    {
        NSMutableArray *e = [NSMutableArray array];
        NSMutableDictionary *st = E(0, @"phase", @"Scenario avviato", @"scenario_start"); st[@"rhythm"] = @"sinus"; st[@"pulse"] = @YES; [e addObject:st];
        [e addObject:E(50, @"action", @"Chiamato aiuto / attivato il team", @"help")];
        NSMutableDictionary *r = E(100, @"patient", @"Ritmo: fibrillazione ventricolare", nil); r[@"rhythm"] = @"vf"; [e addObject:r];
        NSMutableDictionary *ar = E(100, @"patient", @"Paziente senza polso: arresto cardiaco", @"arrest"); ar[@"rhythm"] = @"vf"; [e addObject:ar];
        [e addObject:E(106, @"action", @"Riconosciuto l'arresto cardiaco", @"ac")];
        NSMutableDictionary *c1 = E(110, @"action", @"RCP in corso: inizio delle compressioni", @"cpr_start"); c1[@"cpm"] = @110; [e addObject:c1];
        [e addObject:E(112, @"electric", @"Piastre applicate", nil)];
        // ciclo 1: 110 → 230 (2:00), pausa 6 s, scarica 1
        [e addObject:E(230, @"action", @"RCP: compressioni interrotte", @"cpr_stop")];
        NSMutableDictionary *s1 = E(234, @"electric", @"Shock 1: 150 J", @"shock"); s1[@"n"] = @1; [e addObject:s1];
        [e addObject:E(234, @"electric", @"Scarica 1: SHOCK premuto 2 s dopo la carica completata", nil)];
        [e addObject:E(236, @"action", @"RCP in corso: inizio delle compressioni", @"cpr_start")];
        [e addObject:E(236, @"electric", @"Scarica 1: pausa pre 4 s, post 2 s", nil)];
        [e addObject:E(300, @"electric", @"RCP: frequenza veloce (140/min), profondità corretta, rilascio completo, mani corrette", nil)];
        [e addObject:E(356, @"action", @"RCP: compressioni interrotte", @"cpr_stop")];
        NSMutableDictionary *s2 = E(358, @"electric", @"Shock 2: 200 J", @"shock"); s2[@"n"] = @2; [e addObject:s2];
        [e addObject:E(358, @"electric", @"Scarica 2: SHOCK premuto 7 s dopo la carica completata", nil)];
        [e addObject:E(365, @"action", @"RCP in corso: inizio delle compressioni", @"cpr_start")];
        [e addObject:E(365, @"electric", @"Scarica 2: pausa pre 2 s, post 7 s", nil)];
        [e addObject:E(400, @"drug", @"Adrenalina 1 mg", nil)];                       // prima della 3ª scarica: fuori obiettivo
        [e addObject:E(420, @"action", @"Intubazione", nil)];
        [e addObject:E(485, @"action", @"RCP: compressioni interrotte", @"cpr_stop")];
        NSMutableDictionary *s3 = E(487, @"electric", @"Shock 3: 200 J", @"shock"); s3[@"n"] = @3; [e addObject:s3];
        [e addObject:E(489, @"action", @"RCP in corso: inizio delle compressioni", @"cpr_start")];
        [e addObject:E(489, @"electric", @"Scarica 3: pausa pre 2 s, post 2 s", nil)];
        [e addObject:E(500, @"drug", @"Amiodarone 300 mg", nil)];
        [e addObject:E(640, @"drug", @"Adrenalina 1 mg", nil)];                       // 4:00 dopo la prima
        [e addObject:E(700, @"action", @"RCP: compressioni interrotte", @"cpr_stop")];
        NSMutableDictionary *ro = E(705, @"patient", @"Il paziente ha di nuovo il polso (ROSC)", @"rosc");
        ro[@"spo2_percent"] = @100; ro[@"systolic_mmhg"] = @90; ro[@"diastolic_mmhg"] = @50; ro[@"etco2_mmhg"] = @40; ro[@"temperature_c"] = @36.4; [e addObject:ro];
        [e addObject:E(760, @"patient", @"Parametri: SpO₂ 96 (subito)", nil)];
        [e addObject:E(800, @"electric", @"12 derivazioni acquisito (FC 90) — ritmo: sinusale; ECG: normale", nil)];
        NSDictionary *c = [SFSessionLog criticalTimesForEntries:e now:900 live:nil];
        NSDictionary *ep = AT(c[@"episodes"], 0);
        CHECK(COUNT(c[@"episodes"]) == 1 && INTV(ep[@"arrest_at_s"]) == 100 && INTV(ep[@"end_at_s"]) == 705 && BOOLV(ep[@"rosc"]) && BOOLV(ep[@"shockable"]) && EQ(ep[@"rhythm"], @"fibrillazione ventricolare"),
              @"tempi critici: un episodio FV 100→705 (%@)", ep);
        CHECK(EQ(G(Row(ep, @"recognition"), @"value"), @"00:06") && EQ(G(Row(ep, @"recognition"), @"status"), @"discuss"), @"tempi critici: riconoscimento 6 s, da discutere (%@)", Row(ep, @"recognition"));
        CHECK(EQ(G(Row(ep, @"help"), @"status"), @"ok") && EQ(G(Row(ep, @"help"), @"value"), @"prima"), @"tempi critici: aiuto chiamato prima dell'arresto");
        CHECK(INTV(G(Row(ep, @"no_flow"), @"value_s")) == 10 && EQ(G(Row(ep, @"no_flow"), @"status"), @"discuss"), @"tempi critici: no-flow 10 s da discutere");
        // compressioni 110-230 (120) + 236-356 (120) + 365-485 (120) + 489-700 (211) = 571 su 605 s di arresto
        CHECK(INTV(G(Row(ep, @"ccf"), @"value_s")) == 94 && EQ(G(Row(ep, @"ccf"), @"status"), @"ok"), @"tempi critici: CCF 94 %% (%@)", Row(ep, @"ccf"));
        CHECK(EQ(G(Row(ep, @"rate"), @"status"), @"out") && EQ(G(Row(ep, @"rate"), @"value"), @"110–140/min"), @"tempi critici: frequenza fuori 100–120 per un tratto (%@)", Row(ep, @"rate"));
        CHECK(INTV(G(Row(ep, @"pauses"), @"value_s")) == 9 && EQ(G(Row(ep, @"pauses"), @"status"), @"ok"), @"tempi critici: pause max 9 s (%@)", Row(ep, @"pauses"));
        CHECK(EQ(G(Row(ep, @"cycles"), @"status"), @"out"), @"tempi critici: l'ultimo ciclo di 3:31 è fuori dai 2 min (%@)", Row(ep, @"cycles"));
        CHECK(EQ(G(Row(ep, @"pads"), @"value"), @"00:12") && EQ(G(Row(ep, @"pads"), @"status"), @"discuss"), @"tempi critici: piastre a 12 s");
        CHECK(INTV(G(Row(ep, @"first_shock"), @"value_s")) == 134 && EQ(G(Row(ep, @"first_shock"), @"status"), @"ok"), @"tempi critici: prima scarica 2:14 < 3 min");
        CHECK(INTV(G(Row(ep, @"charge_shock"), @"value_s")) == 7 && EQ(G(Row(ep, @"charge_shock"), @"status"), @"discuss"), @"tempi critici: carica → scarica max 7 s, da discutere");
        CHECK(EQ(G(Row(ep, @"pre_shock"), @"status"), @"ok") && INTV(G(Row(ep, @"pre_shock"), @"value_s")) == 4, @"tempi critici: pausa pre max 4 s ok");
        CHECK(EQ(G(Row(ep, @"post_shock"), @"status"), @"out") && INTV(G(Row(ep, @"post_shock"), @"value_s")) == 7, @"tempi critici: pausa post 7 s fuori (< 5 s)");
        CHECK(EQ(G(Row(ep, @"adrenaline"), @"status"), @"out"), @"tempi critici: adrenalina prima della 3ª scarica su FV = fuori obiettivo (%@)", Row(ep, @"adrenaline"));
        CHECK(EQ(G(Row(ep, @"adrenaline_repeat"), @"status"), @"ok") && EQ(G(Row(ep, @"adrenaline_repeat"), @"value"), @"04:00"), @"tempi critici: ripetizione dopo 4 min ok");
        CHECK(EQ(G(Row(ep, @"amiodarone_300"), @"status"), @"ok") && Row(ep, @"amiodarone_150") == nil, @"tempi critici: amiodarone 300 dopo la 3ª ok; riga 150 assente con 3 scariche");
        CHECK(EQ(G(Row(ep, @"airway"), @"value"), @"05:20") && EQ(G(Row(ep, @"intubation_pause"), @"value"), @"0 s"), @"tempi critici: via aerea a 5:20, intubazione senza pausa (%@)", Row(ep, @"intubation_pause"));
        CHECK(EQ(G(Row(ep, @"rosc"), @"value"), @"10:05") && EQ(G(Row(ep, @"rosc"), @"status"), @"info"), @"tempi critici: ROSC a 10:05");
        CHECK(EQ(G(Row(ep, @"ecg12"), @"status"), @"verify") && INTV(G(Row(ep, @"ecg12"), @"value_s")) == 95, @"tempi critici: 12 derivazioni 95 s dopo il ROSC, da verificare");
        CHECK(EQ(G(Row(ep, @"spo2"), @"value"), @"96 %") && EQ(G(Row(ep, @"spo2"), @"status"), @"ok"), @"tempi critici: SpO₂ dopo ROSC = ultimo valore 96 %% (%@)", Row(ep, @"spo2"));
        CHECK(EQ(G(Row(ep, @"bp"), @"status"), @"discuss") && EQ(G(Row(ep, @"bp"), @"value"), @"90/50 (PAM 63)"), @"tempi critici: PA 90/50 PAM 63 = fra 60 e 65, da discutere (%@)", Row(ep, @"bp"));
        CHECK(EQ(G(Row(ep, @"etco2"), @"status"), @"discuss") && EQ(G(Row(ep, @"temp"), @"value"), @"36,4 °C") && EQ(G(Row(ep, @"temp"), @"status"), @"ok"), @"tempi critici: EtCO₂ da discutere, temperatura ok");
        // dal vivo: i parametri attuali vincono (ultimo episodio)
        NSDictionary *c2 = [SFSessionLog criticalTimesForEntries:e now:900 live:@{@"spo2_percent": @100, @"systolic_mmhg": @120, @"diastolic_mmhg": @70}];
        NSDictionary *ep2 = AT(c2[@"episodes"], 0);
        CHECK(EQ(G(Row(ep2, @"spo2"), @"status"), @"out") && EQ(G(Row(ep2, @"bp"), @"status"), @"ok"), @"tempi critici: valori dal vivo (SpO₂ 100 fuori, PA 120/70 ok)");
    }
    // 2) asistolia all'avvio (scenario che parte in arresto), niente RCP segnata, adrenalina = il prima possibile
    {
        NSMutableArray *e = [NSMutableArray array];
        NSMutableDictionary *st = E(0, @"phase", @"Scenario avviato", @"scenario_start"); st[@"rhythm"] = @"asystole"; st[@"pulse"] = @NO; [e addObject:st];
        [e addObject:E(30, @"action", @"Iniziate le compressioni", @"cpr_start")];          // dal menu rapido: vale per il no-flow, non per la CCF
        [e addObject:E(90, @"drug", @"Adrenalina 1 mg", nil)];
        NSDictionary *ep = AT([SFSessionLog criticalTimesForEntries:e now:400 live:nil][@"episodes"], 0);
        CHECK(INTV(ep[@"arrest_at_s"]) == 0 && !BOOLV(ep[@"rosc"]) && !BOOLV(ep[@"shockable"]) && INTV(ep[@"end_at_s"]) == 400, @"tempi critici: arresto dall'avvio fino ad ora (%@)", ep);
        CHECK(EQ(G(Row(ep, @"recognition"), @"value"), @"00:30") && HASSTR(G(Row(ep, @"recognition"), @"note"), @"prime compressioni"), @"tempi critici: riconoscimento non segnato = prime compressioni");
        CHECK(EQ(G(Row(ep, @"ccf"), @"status"), @"none") && EQ(G(Row(ep, @"help"), @"status"), @"none"), @"tempi critici: CCF e aiuto non rilevati");
        CHECK(EQ(G(Row(ep, @"first_shock"), @"status"), @"none") && Row(ep, @"pre_shock") == nil, @"tempi critici: ritmo non defibrillabile, niente righe delle pause di scarica");
        CHECK(EQ(G(Row(ep, @"adrenaline"), @"status"), @"discuss") && EQ(G(Row(ep, @"adrenaline"), @"value"), @"01:30"), @"tempi critici: adrenalina su asistolia = da discutere");
        CHECK(EQ(G(Row(ep, @"adrenaline_repeat"), @"status"), @"discuss"), @"tempi critici: una sola dose con arresto lungo = da discutere");
        CHECK(EQ(G(Row(ep, @"rosc"), @"value"), @"nessun ROSC") && Row(ep, @"spo2") == nil, @"tempi critici: senza ROSC niente righe del dopo");
        CHECK(COUNT([SFSessionLog criticalTimesForEntries:@[] now:0 live:nil][@"episodes"]) == 0, @"tempi critici: registro vuoto = nessun episodio");
    }
    // 3) dal simulatore vero: arresto in FV, pausa dello scenario (non conta), RCP, scarica, ROSC; due episodi nella stessa sessione
    {
        SimulationState *s = NewState(); SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s];
        Cmd(s, @"start_scenario", nil, NULL); s.devicePowered = YES; [lg observe];
        Tick(s, 20); RhythmNow(s, @"vf", NULL); [lg observe];
        Tick(s, 5); Cmd(s, @"set_simulation_running", @NO, NULL); [lg observe];
        gNow += 120; [s tickAtTime:gNow];                              // 2 minuti di pausa: non sono tempo clinico
        Cmd(s, @"set_simulation_running", @YES, NULL); [lg observe];
        Tick(s, 5); Cmd(s, @"set_cpr", @YES, NULL); [lg observe];
        Cmd(s, @"defib_mode", @"manual", NULL); Sensor(s, @"pads", YES); Cmd(s, @"defib_energy", @200, NULL); [lg observe];
        Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); [lg observe];
        Cmd(s, @"set_cpr", @NO, NULL); [lg observe]; Tick(s, 2);
        Cmd(s, @"defib_shock", nil, NULL); [lg observe]; Tick(s, 2);
        Cmd(s, @"set_cpr", @YES, NULL); [lg observe]; Tick(s, 20);
        RhythmNow(s, @"sinus", NULL); [lg observe]; Tick(s, 2); [lg observe];
        NSDictionary *c = [lg summary][@"critical"];
        NSDictionary *ep = AT(c[@"episodes"], 0);
        CHECK(COUNT(c[@"episodes"]) == 1 && BOOLV(ep[@"rosc"]) && EQ(ep[@"rhythm"], @"fibrillazione ventricolare"), @"tempi critici (simulatore): un episodio FV con ROSC (%@)", c);
        NSInteger nf = INTV(G(Row(ep, @"no_flow"), @"value_s"));
        CHECK(IN(nf, 9, 11), @"tempi critici (simulatore): no-flow senza la pausa di 2 min (%ld s)", (long)nf);
        CHECK(EQ(G(Row(ep, @"first_shock"), @"status"), @"ok") && INTV(G(Row(ep, @"first_shock"), @"value_s")) < 60, @"tempi critici (simulatore): prima scarica (%@)", Row(ep, @"first_shock"));
        CHECK(!EQ(G(Row(ep, @"pre_shock"), @"status"), @"none") && !EQ(G(Row(ep, @"charge_shock"), @"status"), @"none"), @"tempi critici (simulatore): pausa pre e carica → scarica dai testi del defibrillatore (%@ / %@)", Row(ep, @"pre_shock"), Row(ep, @"charge_shock"));
        CHECK(!EQ(G(Row(ep, @"ccf"), @"status"), @"none") && !EQ(G(Row(ep, @"spo2"), @"status"), @"none"), @"tempi critici (simulatore): CCF e SpO₂ dopo il ROSC presenti (%@)", ep[@"rows"]);
        RhythmNow(s, @"asystole", NULL); [lg observe]; Tick(s, 10); [lg observe];
        c = [lg summary][@"critical"];
        CHECK(COUNT(c[@"episodes"]) == 2 && !BOOLV(G(AT(c[@"episodes"], 1), @"rosc")) && EQ(G(AT(c[@"episodes"], 1), @"rhythm"), @"asistolia"), @"tempi critici (simulatore): secondo episodio in asistolia (%@)", c[@"episodes"]);
    }
    // 4) scenario avviato già in arresto: l'episodio parte dall'avvio
    {
        SimulationState *s = NewState(); SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s];
        RhythmNow(s, @"vf", NULL); [lg observe];
        Cmd(s, @"start_scenario", nil, NULL); s.devicePowered = YES; [lg observe]; Tick(s, 30); [lg observe];
        NSDictionary *ep = AT([lg summary][@"critical"][@"episodes"], 0);
        CHECK(ep && INTV(ep[@"arrest_at_s"]) == 0 && BOOLV(ep[@"shockable"]) && EQ(G(Row(ep, @"first_shock"), @"status"), @"discuss"), @"tempi critici: scenario che parte in FV = episodio dall'avvio (%@)", ep);
    }
}
