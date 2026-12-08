// Portato da core-tests/.../TestsIntegrazione2111.kt (cuore Android) — back-port 04/12/2026
// ANDROID (funzioni 21/11): test dell'integrazione nel monitor delle nuove funzioni del cuore (NUOVE_FUNZIONI_CUORE.md):
// artefatto della falsa cattura e dell'ambulanza nel motore delle curve, comando end_scenario.
#import "Support.h"
#import "Tests.h"
#import "WaveformEngine.h"
#import "APIController.h"
#import "SFScenarioStore.h"
#import "SFSessionLog.h"

// ampiezza massima |ECG| fra t0 e t0 + secs (campioni ogni 5 ms, tempi crescenti come sul monitor)
static double Peak(WaveformEngine *e, double t0, double secs, SLLead lead) {
    double m = 0.0, t = t0;
    while (t < t0 + secs) { m = MAX(m, fabs([e ecgAt:t lead:lead])); t += 0.005; }
    return m;
}

void testIntegrazione2111(void) {
    // --- falsa cattura: spike e grosso artefatto dopo ogni spike, nessun QRS stimolato ---
    SimulationState *s = NewState(); Sensor(s, @"pads", YES); RhythmNow(s, @"asystole", NULL); Cmd(s, @"defib_mode", @"pacer", NULL);
    Cmd(s, @"defib_pacer", (@{@"rate": @70, @"output_ma": @100, @"demand": @NO, @"running": @YES}), NULL);
    WaveformEngine *eCap = [[WaveformEngine alloc] initWithSeed:7]; [eCap updateWithSnapshot:[s snapshot]];
    Cmd(s, @"set_defib_config", @{@"false_capture": @YES}, NULL);
    CHECK([s snapshot].defib.paceFalseCapture && ![s snapshot].defib.paceCapture, @"falsa cattura: snapshot");
    WaveformEngine *eFalse = [[WaveformEngine alloc] initWithSeed:7]; [eFalse updateWithSnapshot:[s snapshot]];
    double pk = Peak(eFalse, 10.0, 3.0, SLLeadII);
    CHECK(pk > 0.9, @"falsa cattura: grosso artefatto dopo lo spike (%.2f mV)", pk);
    CHECK(([eFalse markersFrom:10.0 to:13.0 sync:NO] & SLMarkerPace) != 0, @"falsa cattura: spike del pacemaker visibili");
    CHECK([eFalse lastBeatAtOrBefore:13.0] < 0, @"falsa cattura: nessun QRS catturato (nessun battito programmato)");
    Peak(eCap, 10.0, 3.0, SLLeadII);
    CHECK([eCap lastBeatAtOrBefore:13.0] > 0, @"cattura vera: QRS stimolati programmati (confronto)");
    CHECK([eFalse plethAt:13.5] == 0.0, @"falsa cattura: nessuna onda di polso");
    // il pacing senza cattura sotto soglia resta quello di prima (artefatto piccolo)
    Cmd(s, @"set_defib_config", @{@"false_capture": @NO}, NULL);
    Cmd(s, @"defib_pacer", @{@"output_ma": @30}, NULL);
    WaveformEngine *eLow = [[WaveformEngine alloc] initWithSeed:7]; [eLow updateWithSnapshot:[s snapshot]];
    CHECK(![s snapshot].defib.paceFalseCapture && Peak(eLow, 10.0, 3.0, SLLeadII) < pk * 0.5, @"sotto soglia: artefatto piccolo come prima");

    // --- ambulanza in movimento: artefatto da movimento sulle curve, anche senza polso ---
    s = NewState(); RhythmNow(s, @"vf", NULL);
    WaveformEngine *eStill = [[WaveformEngine alloc] initWithSeed:7]; [eStill updateWithSnapshot:[s snapshot]];
    Cmd(s, @"vehicle_motion", @YES, NULL);
    WaveformEngine *eMove = [[WaveformEngine alloc] initWithSeed:7]; [eMove updateWithSnapshot:[s snapshot]];
    double maxd = 0.0; for (int i = 0; i < 600; i++) { double t = 10 + i * 0.01; maxd = MAX(maxd, fabs([eMove ecgAt:t lead:SLLeadII] - [eStill ecgAt:t lead:SLLeadII])); }
    CHECK(maxd > 0.3, @"ambulanza: artefatto sull'ECG anche in FV (%.2f mV)", maxd);
    s = NewState();
    WaveformEngine *pStill = [[WaveformEngine alloc] initWithSeed:7]; [pStill updateWithSnapshot:[s snapshot]];
    Cmd(s, @"vehicle_motion", @"on", NULL);
    WaveformEngine *pMove = [[WaveformEngine alloc] initWithSeed:7]; [pMove updateWithSnapshot:[s snapshot]];
    maxd = 0.0; for (int i = 0; i < 600; i++) { double t = 10 + i * 0.01; maxd = MAX(maxd, fabs([pMove plethAt:t] - [pStill plethAt:t])); }
    CHECK(maxd > 0.1, @"ambulanza: artefatto sulla pletismografia (%.2f)", maxd);

    // --- end_scenario ---
    s = NewState(); Cmd(s, @"reset_clock", nil, NULL);
    CHECK(EQ([s stateDictionary][@"scenario_ended"], @NO), @"fine scenario: falso all'inizio");
    SFScenarioStore *sc = [[SFScenarioStore alloc] initWithPath:nil state:s];
    SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s]; [lg observe];
    APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}];
    api.clock = ^NSTimeInterval { return gNow; }; api.sessionLog = lg; api.scenarios = sc;
    [api handle:CReq(@"POST", @"/api/v1/control", @"{\"action\":\"take\"}", @"web-A", @"Web%20A", nil)];
    // 118: non portato (il Kotlin privato avvia te118-01-fv-dae; qui la variante @pubblico)
    CHECK([sc start:@"es-arresto-fv" phase:0 error:NULL] && BOOLV([sc runInfo][@"active"]), @"fine scenario: scenario avviato");
    RhythmNow(s, @"vf", NULL); Tick(s, 65);
    SLHTTPResponse *r = [api handle:CReq(@"POST", @"/api/v1/command", @"{\"command\":\"end_scenario\"}", @"web-A", @"Web%20A", nil)];
    [lg observe];
    NSDictionary *st = [s stateDictionary];
    CHECK(r.status == 200 && BOOLV(st[@"scenario_ended"]) && !BOOLV(st[@"simulation_running"]) && [s snapshot].scenarioEnded, @"fine scenario: in pausa e segnato");
    CHECK(!BOOLV([sc runInfo][@"active"]), @"fine scenario: lo scenario a fasi è chiuso");
    NSDictionary *last = nil;
    for (NSDictionary *e in [lg entriesSince:0]) if (HASSTR(e[@"text"], @"Fine scenario")) last = e;
    CHECK(last != nil && EQ(last[@"tag"], @"scenario_end") && HASSTR(last[@"text"], @"timer 01:05") && HASSTR(last[@"text"], @"ore "),
          @"fine scenario: voce nel registro con orario e timer (%@)", last[@"text"]);
    CHECK(!LogHas(lg, @"Scenario in pausa"), @"fine scenario: niente voce «in pausa» in più");
    NSInteger tScen = INTV(st[@"scenario_time_s"]), arrest = INTV(G(st[@"cpr_metrics"], @"arrest_s"));
    Tick(s, 30);
    st = [s stateDictionary];
    CHECK(INTV(st[@"scenario_time_s"]) == tScen && INTV(G(st[@"cpr_metrics"], @"arrest_s")) == arrest, @"fine scenario: timer e paziente fermi (pausa vera)");
    // salvataggio/ripristino: la fine resta
    SimulationState *s2 = NewStateRaw();
    [s2 restoreState:[NSJSONSerialization JSONObjectWithData:[NSJSONSerialization dataWithJSONObject:[s exportState] options:0 error:NULL] options:0 error:NULL] error:NULL];
    CHECK([s2 snapshot].scenarioEnded && ![s2 snapshot].simulationRunning, @"fine scenario: conservata dal ripristino");
    // si azzera con la ripresa, con un nuovo avvio, con il reset
    Cmd(s, @"set_simulation_running", @YES, NULL);
    CHECK(![s snapshot].scenarioEnded && [s snapshot].simulationRunning, @"fine scenario: la ripresa la toglie");
    Cmd(s, @"end_scenario", nil, NULL); Cmd(s, @"end_scenario", nil, NULL);
    CHECK([s snapshot].scenarioEnded && ![s snapshot].simulationRunning, @"fine scenario: ripetuto, nessun errore");
    [sc start:@"es-arresto-fv" phase:0 error:NULL];
    CHECK(![s snapshot].scenarioEnded, @"fine scenario: un nuovo avvio la toglie");
    Cmd(s, @"end_scenario", nil, NULL); Reset(s);
    CHECK(![s snapshot].scenarioEnded && [s snapshot].simulationRunning, @"fine scenario: il reset la toglie");
    // 118: non portato (scenari 118 di serie, @privato nel Kotlin)
}
