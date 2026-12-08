// Portato da core-tests/.../TestsAvvio2211.kt (cuore Android) — back-port 04/12/2026
// ANDROID (avvio scenario 22/11): macchina a stati dello scenario. PRONTO (monitor vivo, timer fermo a 00:00, registro fermo)
// → start_scenario → in corso ⇄ in pausa → end_scenario (terminato) → reset_scenario → PRONTO.
#import "Support.h"
#import "Tests.h"
#import "APIController.h"
#import "SFScenarioStore.h"
#import "SFSessionLog.h"

static id Phase(SimulationState *s) { return [s stateDictionary][@"scenario_phase"]; }
static id RT(id o) { return [NSJSONSerialization JSONObjectWithData:[NSJSONSerialization dataWithJSONObject:o options:0 error:NULL] options:NSJSONReadingMutableContainers error:NULL]; }
static BOOL Near(double a, double b) { return fabs(a - b) < 0.01; }

void testAvvio2211(void) {
    // --- PRONTO: stato iniziale ---
    SimulationState *s = NewState();
    NSDictionary *d = [s stateDictionary];
    CHECK(EQ(d[@"scenario_phase"], @"ready") && EQ(d[@"scenario_started"], @NO), @"pronto: stato iniziale (scenario_phase ready, scenario_started falso)");
    CHECK(EQ(d[@"simulation_running"], @YES) && ![s snapshot].scenarioEnded, @"pronto: il monitor è vivo (simulation_running vero, nessuna copertura)");
    Tick(s, 30);
    CHECK([s snapshot].scenarioTime == 0.0 && LONGV([s stateDictionary][@"scenario_time_s"]) == 0, @"pronto: il timer resta a 00:00");
    // il paziente si prepara e il dispositivo funziona
    CHECK(Cmd(s, @"set_heart_rate", @120, NULL) && RhythmNow(s, @"vf", NULL), @"pronto: si prepara il paziente");
    s.devicePowered = YES;
    CHECK(Cmd(s, @"defib_mode", @"manual", NULL) && Sensor(s, @"pads", YES) && Cmd(s, @"defib_charge", nil, NULL), @"pronto: il defibrillatore funziona (carica)");
    Tick(s, 8);
    CHECK(Cmd(s, @"defib_shock", nil, NULL) && [s snapshot].defib.shockCount == 1, @"pronto: la scarica si eroga (prova del dispositivo)");
    // reset_clock in PRONTO: niente
    CHECK(Cmd(s, @"reset_clock", nil, NULL), @"pronto: reset_clock accettato");
    Tick(s, 5);
    CHECK([s snapshot].scenarioTime == 0.0 && EQ(Phase(s), @"ready"), @"pronto: reset_clock non fa partire il timer");

    // --- start_scenario ---
    NSInteger seq0 = s.scenarioStartSeq;
    CHECK(Cmd(s, @"start_scenario", nil, NULL), @"start_scenario accettato");
    d = [s stateDictionary];
    CHECK(EQ(d[@"scenario_phase"], @"running") && EQ(d[@"scenario_started"], @YES) && s.scenarioStartSeq == seq0 + 1, @"avvio: in corso, scenario_started vero");
    CHECK(INTV(G(d[@"cpr_metrics"], @"arrest_s")) == 0, @"avvio: le metriche RCP partono da zero (le prove in PRONTO non contano)");
    Tick(s, 12);
    CHECK(Near([s snapshot].scenarioTime, 12.0), @"avvio: il timer corre da 00:00");
    CHECK(Cmd(s, @"start_scenario", nil, NULL) && s.scenarioStartSeq == seq0 + 1 && Near([s snapshot].scenarioTime, 12.0), @"avvio ripetuto: niente (il timer non si azzera)");

    // --- pausa / ripresa ---
    Cmd(s, @"set_simulation_running", @NO, NULL);
    CHECK(EQ(Phase(s), @"paused") && ![s snapshot].simulationRunning, @"pausa: scenario_phase paused");
    Tick(s, 20);
    CHECK(Near([s snapshot].scenarioTime, 12.0), @"pausa: timer fermo");
    Cmd(s, @"set_simulation_running", @YES, NULL);
    Tick(s, 3);
    CHECK(EQ(Phase(s), @"running") && Near([s snapshot].scenarioTime, 15.0), @"ripresa: il timer riprende da dove era");
    // start_scenario in pausa = riprendi (stesso timer)
    Cmd(s, @"set_simulation_running", @NO, NULL); Tick(s, 5);
    CHECK(Cmd(s, @"start_scenario", nil, NULL) && EQ(Phase(s), @"running") && s.scenarioStartSeq == seq0 + 1, @"start_scenario in pausa: riprende");
    // reset_clock in corso: come prima
    Cmd(s, @"reset_clock", nil, NULL); Tick(s, 2);
    CHECK(Near([s snapshot].scenarioTime, 2.0), @"in corso: reset_clock azzera il timer come prima");

    // --- fine e azzeramento ---
    Cmd(s, @"end_scenario", nil, NULL);
    d = [s stateDictionary];
    CHECK(EQ(d[@"scenario_phase"], @"ended") && EQ(d[@"scenario_ended"], @YES) && EQ(d[@"simulation_running"], @NO), @"fine: scenario_phase ended");
    Cmd(s, @"reset_scenario", nil, NULL);
    d = [s stateDictionary];
    CHECK(EQ(d[@"scenario_phase"], @"ready") && EQ(d[@"scenario_started"], @NO) && EQ(d[@"simulation_running"], @YES) && LONGV(d[@"scenario_time_s"]) == 0, @"reset_scenario: di nuovo PRONTO a 00:00");
    Tick(s, 10);
    CHECK([s snapshot].scenarioTime == 0.0, @"reset_scenario: timer fermo");

    // --- client vecchio: set_simulation_running true in PRONTO = start_scenario ---
    NSInteger seq1 = s.scenarioStartSeq;
    CHECK(Cmd(s, @"set_simulation_running", @YES, NULL) && EQ(Phase(s), @"running") && s.scenarioStartSeq == seq1 + 1, @"client vecchio: «riprendi» in PRONTO avvia lo scenario");
    Tick(s, 4);
    CHECK(Near([s snapshot].scenarioTime, 4.0), @"client vecchio: il timer corre");
    // pausa in PRONTO (client vecchio, tasto PAUSA del monitor): pausa vera, il timer resta a 00:00, «riprendi» avvia
    Cmd(s, @"reset_scenario", nil, NULL); Cmd(s, @"set_simulation_running", @NO, NULL); Tick(s, 6);
    CHECK(![s snapshot].simulationRunning && EQ(Phase(s), @"ready") && [s snapshot].scenarioTime == 0.0, @"pausa in PRONTO: resta PRONTO, timer a 00:00");
    Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 2);
    CHECK(EQ(Phase(s), @"running") && Near([s snapshot].scenarioTime, 2.0), @"pausa in PRONTO poi riprendi: avviato");
    // start_scenario dopo la fine (senza azzerare): nuovo avvio da 00:00
    Cmd(s, @"end_scenario", nil, NULL); NSInteger seq2 = s.scenarioStartSeq;
    CHECK(Cmd(s, @"start_scenario", nil, NULL) && EQ(Phase(s), @"running") && [s snapshot].scenarioTime == 0.0 && s.scenarioStartSeq == seq2 + 1, @"start_scenario dopo la fine: nuovo avvio da 00:00");

    // --- ripresa dopo una chiusura forzata: stesso stato ---
    for (NSString *ph in @[@"ready", @"running", @"paused", @"ended"]) {
        s = NewState();
        if (![ph isEqualToString:@"ready"]) { Cmd(s, @"start_scenario", nil, NULL); Tick(s, 7); }
        if ([ph isEqualToString:@"paused"]) Cmd(s, @"set_simulation_running", @NO, NULL);
        if ([ph isEqualToString:@"ended"]) Cmd(s, @"end_scenario", nil, NULL);
        NSDictionary *ex = RT([s exportState]);
        SimulationState *r = NewStateRaw();
        CHECK([r restoreState:ex error:NULL] && EQ(Phase(r), ph), @"ripresa: %@ ripristinato (%@)", ph, Phase(r));
        Tick(r, 3);
        double t = [r snapshot].scenarioTime;
        double want = [ph isEqualToString:@"ready"] ? 0.0 : [ph isEqualToString:@"running"] ? 10.0 : 7.0;
        CHECK(Near(t, want), @"ripresa: %@, timer %g invece di %g", ph, t, want);
    }
    // salvataggio della versione di prima (senza "started"): avviato
    s = NewState(); Cmd(s, @"start_scenario", nil, NULL); Tick(s, 5);
    NSMutableDictionary *ex0 = RT([s exportState]);
    [ex0[@"sim"] removeObjectForKey:@"started"];
    SimulationState *r0 = NewStateRaw();
    CHECK([r0 restoreState:ex0 error:NULL] && EQ(Phase(r0), @"running"), @"ripresa: salvataggio di prima senza «started» = avviato");

    // --- registro: PRONTO fermo, avvio = sessione nuova con «Scenario avviato» ---
    s = NewState();
    SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s]; [lg observe];
    Cmd(s, @"start_scenario", nil, NULL); [lg noteCommand:@{@"command": @"start_scenario"} by:@"istr"]; [lg observe];
    [lg add:@"note" text:@"prima simulazione" tag:nil by:nil];
    NSInteger sA = [lg currentSession];
    Cmd(s, @"end_scenario", nil, NULL); [lg noteCommand:@{@"command": @"end_scenario"} by:@"istr"];
    // fine → (debriefing) → reset_scenario: sessione nuova e vuota, registro fermo
    Cmd(s, @"reset_scenario", nil, NULL); [lg noteCommand:@{@"command": @"reset_scenario"} by:@"istr"]; [lg observe];
    NSInteger sB = [lg currentSession];
    s.devicePowered = YES; Sensor(s, @"spo2", YES); [lg observe]; [lg noteCommand:@{@"command": @"set_spo2", @"value": @90} by:@"istr"];
    CHECK(sB == sA + 1 && [lg entriesSince:0 session:sB].count == 0, @"registro: dopo l'azzeramento (PRONTO) nessuna voce");
    // avvio rilevato dal giro di observe (es. set_simulation_running true da un client vecchio)
    Cmd(s, @"set_simulation_running", @YES, NULL); [lg observe];
    NSArray<NSDictionary *> *e = [lg entriesSince:0 session:sB];
    CHECK([lg currentSession] == sB && e.count == 1 && HASSTR(e[0][@"text"], @"Scenario avviato · ore "), @"registro: avvio visto da observe, una sola voce (%@)", [e valueForKey:@"text"]);
    [lg observe]; [lg noteCommand:@{@"command": @"set_simulation_running", @"value": @YES} by:@"istr"];
    CHECK([lg entriesSince:0 session:sB].count == 1, @"registro: l'avvio non si ripete e i cambi fatti in PRONTO non diventano voci");
    Sensor(s, @"ecg", YES); [lg observe];
    CHECK(LogHas(lg, @"Elettrodi ECG: applicata"), @"registro: avviato, le azioni si registrano");
    // avvio con una sessione corrente non vuota (fine senza azzerare, poi Avvia): sessione nuova
    Cmd(s, @"end_scenario", nil, NULL); [lg noteCommand:@{@"command": @"end_scenario"} by:@"istr"];
    Cmd(s, @"start_scenario", nil, NULL); [lg noteCommand:@{@"command": @"start_scenario"} by:@"istr"];
    CHECK([lg currentSession] == sB + 1 && [lg entriesSince:0 session:sB + 1].count == 1, @"registro: avvio dopo una fine non azzerata = sessione nuova");
    // ripresa dopo una chiusura forzata in corso: nessuna sessione nuova, nessuna voce di avvio
    NSDictionary *ex1 = RT([s exportState]);
    SimulationState *s2 = NewStateRaw(); SFSessionLog *lg2 = [[SFSessionLog alloc] initWithPath:nil state:s2]; [lg2 observe];
    [s2 restoreState:ex1 error:NULL]; [lg2 observe]; [lg2 observe];
    BOOL start2 = NO; for (NSDictionary *x in [lg2 entriesSince:0]) if (EQ(x[@"tag"], @"scenario_start")) start2 = YES;
    CHECK(!start2 && [lg2 add:@"note" text:@"dopo la ripresa" tag:nil by:nil] != nil, @"registro: ripresa in corso, niente «Scenario avviato» e si scrive");

    // --- scenario a fasi da PRONTO: start_scenario implicito, una sola voce di avvio con il nome ---
    s = NewState();
    APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}];
    api.clock = ^NSTimeInterval { return gNow; };
    SFSessionLog *lg3 = [[SFSessionLog alloc] initWithPath:nil state:s]; api.sessionLog = lg3; api.scenarios = [[SFScenarioStore alloc] initWithPath:nil state:s];
    [lg3 observe];
    [api handle:CReq(@"POST", @"/api/v1/control", @"{\"action\":\"take\"}", @"web-A", @"Web%20A", nil)];
    SLHTTPResponse *r = [api handle:CReq(@"POST", @"/api/v1/scenarios", @"{\"action\":\"start\",\"id\":\"es-arresto-fv\"}", @"web-A", nil, nil)];
    [lg3 observe];
    e = [lg3 entriesSince:0 session:[lg3 currentSession]];
    CHECK(r.status == 200 && EQ(Phase(s), @"running"), @"scenario a fasi da PRONTO: avvia anche lo scenario");
    NSInteger nStart = 0; for (NSDictionary *x in e) if (EQ(x[@"tag"], @"scenario_start")) nStart++;
    CHECK(nStart == 1 && HASSTR(e.firstObject[@"text"], @"Scenario «") && HASSTR([[lg3 sessions] lastObject][@"title"], @"Dolore toracico"),
          @"scenario a fasi da PRONTO: una sola voce di avvio, sessione con il nome (%@)", [e valueForKey:@"text"]);
    // API: start_scenario e i campi di stato
    s = NewState();
    APIController *api2 = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}]; api2.clock = ^NSTimeInterval { return gNow; };
    [api2 handle:CReq(@"POST", @"/api/v1/control", @"{\"action\":\"take\"}", @"web-A", @"Web%20A", nil)];
    id st = J([api2 handle:CReq(@"GET", @"/api/v1/state", nil, @"web-A", nil, nil)])[@"state"];
    CHECK(EQ(G(st, @"scenario_phase"), @"ready") && EQ(G(st, @"scenario_started"), @NO), @"API: /api/v1/state con scenario_phase e scenario_started");
    SLHTTPResponse *rs = [api2 handle:CReq(@"POST", @"/api/v1/command", @"{\"command\":\"start_scenario\"}", @"web-A", nil, nil)];
    CHECK(rs.status == 200 && EQ(G(J(rs)[@"state"], @"scenario_phase"), @"running"), @"API: start_scenario");
}
