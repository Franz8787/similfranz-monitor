// Portato da core-tests/src/main/kotlin/it/simulafranz/coretests/TestsApi.kt (cuore Android) — back-port 04/12/2026
// testAPI, testControl, testSessionLog, testScenarios. Sostituiscono le funzioni omonime del vecchio tests/run-tests.m.
#import "Support.h"
#import "APIController.h"
#import "SFControl.h"
#import "SFSessionLog.h"
#import "SFScenarioStore.h"

void testAPI(void) {
    SimulationState *s = NewState();
    APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; }
                                                   staticFiles:@{@"index.html": [@"<html>" dataUsingEncoding:NSUTF8StringEncoding]}];
    api.clock = ^NSTimeInterval { return gNow; };
    SLHTTPResponse *r = [api handle:Req(@"GET", @"/api/v1/health", nil, nil)];
    CHECK(r.status == 200 && BOOLV(J(r)[@"ok"]) && !HAS(J(r), @"pin"), @"health senza auth e senza segreti");
    CHECK([api handle:Req(@"GET", @"/", nil, nil)].status == 200, @"controller statico servito");
    CHECK([api handle:Req(@"GET", @"/../etc/passwd", nil, nil)].status == 404, @"path non in whitelist -> 404");
    CHECK([api handle:Req(@"GET", @"/api/v1/state", nil, nil)].status == 401, @"state senza token -> 401");
    r = [api handle:Req(@"GET", @"/api/v1/state", @"482913", nil)];
    CHECK(r.status == 200 && INTV(G(J(r)[@"state"], @"heart_rate_bpm")) == 82 && HAS(J(r)[@"state"], @"sensors") && HAS(J(r)[@"state"], @"alarm_limits"),
          @"state con token, sensori e limiti");
    r = [api handle:Req(@"POST", @"/api/v1/command", @"482913", @"{\"device_id\":\"monitor-01\",\"command\":\"set_heart_rate\",\"value\":120}")];
    CHECK(r.status == 200 && INTV(G(J(r)[@"state"], @"heart_rate_bpm")) == 120 && HAS(J(r), @"revision"), @"comando FC 80->120");
    r = [api handle:Req(@"POST", @"/api/v1/command", @"482913", @"{\"command\":\"set_sensor\",\"value\":{\"sensor\":\"art\",\"connected\":true}}")];
    CHECK(r.status == 200 && BOOLV(G(G(J(r)[@"state"], @"sensors"), @"art")), @"set_sensor via API");
    r = [api handle:Req(@"POST", @"/api/v1/command", @"482913", @"{not json")];
    CHECK(r.status == 400 && !BOOLV(J(r)[@"ok"]), @"JSON malformato -> 400");
    r = [api handle:Req(@"POST", @"/api/v1/command", @"482913", @"{\"command\":\"set_spo2\",\"value\":140}")];
    CHECK(r.status == 400 && HASSTR(J(r)[@"error"], @"range"), @"valore fuori range -> 400 leggibile");
    CHECK([api handle:Req(@"GET", @"/api/v1/command", @"482913", nil)].status == 405, @"metodo errato -> 405");
    CHECK([api handle:Req(@"POST", @"/api/v1/nibp/start", @"482913", @"{}")].status == 200, @"nibp/start");
    CHECK([api handle:Req(@"POST", @"/api/v1/nibp/start", @"482913", @"{}")].status == 409, @"nibp già in corso -> 409");
    for (int i = 0; i < 5; i++) [api handle:Req(@"GET", @"/api/v1/state", @"000000", nil)];
    CHECK([api handle:Req(@"GET", @"/api/v1/state", @"482913", nil)].status == 429, @"blocco dopo 5 tentativi errati");
    gNow += 31;
    CHECK([api handle:Req(@"GET", @"/api/v1/state", @"482913", nil)].status == 200, @"sblocco dopo 30 s");
}

void testControl(void) {
    SimulationState *s = NewState();
    APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}];
    api.clock = ^NSTimeInterval { return gNow; };
    __block int changes = 0; api.control.onChange = ^{ changes++; };
    NSString *hr = @"{\"command\":\"set_heart_rate\",\"value\":90}";
    SLHTTPResponse *r = [api handle:Req(@"GET", @"/api/v1/health", nil, nil)];
    CHECK(!BOOLV(J(r)[@"controller_active"]) && HASOBJ(J(r)[@"transports"], @"direct"), @"controllo: all'inizio nessun controller");
    CHECK([api.control owner] == nil, @"controllo: owner nil");
    // A (web) apre la pagina: legge e basta, non prende il comando
    r = [api handle:CReq(@"GET", @"/api/v1/state", nil, @"web-A", @"Web%20%C2%B7%20Mac", nil)];
    CHECK(r.status == 200 && !BOOLV(G(J(r)[@"controller"], @"active")) && changes == 0, @"controllo: leggere non prende il comando");
    // il primo comando prende il comando
    CHECK([api handle:CReq(@"POST", @"/api/v1/command", hr, @"web-A", @"Web%20%C2%B7%20Mac", nil)].status == 200, @"controllo: il primo comando passa");
    r = [api handle:CReq(@"GET", @"/api/v1/state", nil, @"web-A", nil, nil)];
    NSDictionary *c = J(r)[@"controller"];
    CHECK(BOOLV(c[@"mine"]) && EQ(c[@"name"], @"Web · Mac") && EQ(c[@"transport"], @"wifi") && EQ(c[@"kind"], @"web")
          && BOOLV(c[@"protected"]), @"controllo: chi comanda è il controller attivo (nome decodificato, canale wifi, protetto)");
    CHECK(changes == 1 && HASSTR(api.control.lastEvent, @"Comanda «Web · Mac»"), @"controllo: notifica e testo per il registro");
    // B (iPad in collegamento diretto) legge ma non comanda finché A è attivo
    r = [api handle:CReq(@"GET", @"/api/v1/state", nil, @"ipad-B", @"iPad di Franz", @"peer:iPad di Franz")];
    c = J(r)[@"controller"];
    CHECK(r.status == 200 && !BOOLV(c[@"mine"]) && BOOLV(c[@"active"]) && EQ(c[@"name"], @"Web · Mac"), @"controllo: il secondo legge lo stato e vede chi comanda");
    for (int i = 0; i < 6; i++) { gNow += 5; [api handle:CReq(@"GET", @"/api/v1/state", nil, @"web-A", nil, nil)]; }   // A legge di continuo (come le app)
    r = [api handle:CReq(@"POST", @"/api/v1/command", @"{\"command\":\"set_heart_rate\",\"value\":50}", @"ipad-B", nil, @"peer:iPad di Franz")];
    CHECK(r.status == 423 && EQ(J(r)[@"error"], @"controller_busy") && HASSTR(J(r)[@"message"], @"Web · Mac")
          && [s snapshot].heartRate == 90, @"controllo: chi ha comandato da 30 s è protetto (423), stato invariato");
    CHECK([api handle:CReq(@"POST", @"/api/v1/nibp/start", @"{}", @"ipad-B", nil, @"peer:x")].status == 423, @"controllo: anche nibp/start rifiutato");
    // A resta collegato (legge) ma non comanda da più di un minuto: il primo comando di B passa da solo
    for (int i = 0; i < 7; i++) { gNow += 5; [api handle:CReq(@"GET", @"/api/v1/state", nil, @"web-A", nil, nil)]; }
    r = [api handle:CReq(@"GET", @"/api/v1/state", nil, @"ipad-B", nil, @"peer:iPad di Franz")];
    CHECK(!BOOLV(G(J(r)[@"controller"], @"protected")) && INTV(G(J(r)[@"controller"], @"action_idle_s")) >= 60, @"controllo: chi è fermo da un minuto non è più protetto");
    r = [api handle:CReq(@"POST", @"/api/v1/command", @"{\"command\":\"set_heart_rate\",\"value\":50}", @"ipad-B", @"iPad di Franz", @"peer:iPad di Franz")];
    CHECK(r.status == 200 && [s snapshot].heartRate == 50 && HASSTR(api.control.lastEvent, @"era fermo"), @"controllo: il comando passa da solo da chi è fermo (e il registro lo dice)");
    r = [api handle:CReq(@"GET", @"/api/v1/state", nil, @"web-A", nil, nil)];
    CHECK(!BOOLV(G(J(r)[@"controller"], @"mine")) && EQ(G(J(r)[@"controller"], @"lost_to"), @"iPad di Franz"), @"controllo: chi perde il comando sa a chi è passato");
    // A riprende il controllo in modo esplicito
    r = [api handle:CReq(@"POST", @"/api/v1/control", @"{\"action\":\"take\"}", @"web-A", @"Web%20%C2%B7%20Mac", nil)];
    CHECK(r.status == 200 && BOOLV(G(J(r)[@"controller"], @"mine")) && !HAS(J(r)[@"controller"], @"lost_to")
          && HASSTR(api.control.lastEvent, @"ha preso il controllo"), @"controllo: «Prendi il controllo» funziona sempre");
    // B prende il controllo (canale diretto)
    r = [api handle:CReq(@"POST", @"/api/v1/control", @"{\"action\":\"take\"}", @"ipad-B", @"iPad di Franz", @"peer:iPad di Franz")];
    c = J(r)[@"controller"];
    CHECK(r.status == 200 && BOOLV(c[@"mine"]) && EQ(c[@"transport"], @"direct") && EQ(c[@"kind"], @"ipad"), @"controllo: presa di controllo (canale diretto)");
    CHECK([api handle:CReq(@"POST", @"/api/v1/command", hr, @"web-A", nil, nil)].status == 423, @"controllo: il precedente non comanda più");
    r = [api handle:CReq(@"GET", @"/api/v1/control", nil, @"web-A", nil, nil)];
    CHECK(r.status == 200 && !BOOLV(G(J(r)[@"controller"], @"mine")) && EQ(G(J(r)[@"controller"], @"name"), @"iPad di Franz"), @"controllo: GET control dice chi comanda");
    CHECK([api handle:CReq(@"POST", @"/api/v1/control", @"{\"action\":\"boh\"}", @"web-A", nil, nil)].status == 400, @"controllo: azione sconosciuta -> 400");
    CHECK([api handle:Req(@"GET", @"/api/v1/control", nil, nil)].status == 401, @"controllo: senza PIN -> 401");
    // rilascio di chi non comanda: nessun effetto; rilascio del controller attivo: posto libero
    [api handle:CReq(@"POST", @"/api/v1/control", @"{\"action\":\"release\"}", @"web-A", nil, nil)];
    CHECK([api.control owner] != nil, @"controllo: il rilascio di chi non comanda non cambia nulla");
    r = [api handle:CReq(@"POST", @"/api/v1/control", @"{\"action\":\"release\"}", @"ipad-B", nil, @"peer:iPad di Franz")];
    CHECK(r.status == 200 && !BOOLV(G(J(r)[@"controller"], @"active")) && [api.control owner] == nil, @"controllo: rilascio");
    // chi comanda sparisce (app chiusa, fuori portata): dopo 10 s senza farsi sentire il posto torna libero
    [api handle:CReq(@"POST", @"/api/v1/command", hr, @"web-A", nil, nil)];
    gNow += 6; CHECK([api handle:CReq(@"POST", @"/api/v1/command", hr, @"ipad-B", nil, nil)].status == 423, @"controllo: 6 s di silenzio non bastano");
    gNow += 6; CHECK([api handle:CReq(@"POST", @"/api/v1/command", hr, @"ipad-B", nil, nil)].status == 200, @"controllo: dopo 12 s il posto è libero e lo prende chi comanda");
    [api handle:CReq(@"POST", @"/api/v1/control", @"{\"action\":\"release\"}", @"ipad-B", nil, nil)];
    // il saturimetro (seguace) non occupa il posto e non viene bloccato
    SLHTTPRequest *ox = Req(@"GET", @"/api/v1/state", @"482913", nil);
    HDR(ox, @"x-simulafranz-device", @"oximeter");
    r = [api handle:ox];
    CHECK(r.status == 200 && [api.control owner] == nil && !BOOLV(G(J(r)[@"controller"], @"active")), @"controllo: il saturimetro non diventa controller");
    [api handle:CReq(@"GET", @"/api/v1/state", nil, @"web-A", nil, nil)];
    ox = Req(@"POST", @"/api/v1/command", @"482913", @"{\"command\":\"set_oximeter\",\"value\":{\"power\":true}}");
    HDR(ox, @"x-simulafranz-device", @"oximeter");
    CHECK([api handle:ox].status != 423, @"controllo: i comandi del saturimetro non sono bloccati dal controller attivo");
    // vecchi client senza identità: vale l'indirizzo
    [api handle:CReq(@"POST", @"/api/v1/control", @"{\"action\":\"release\"}", @"web-A", nil, nil)];
    CHECK([api handle:Req(@"POST", @"/api/v1/command", @"482913", hr)].status == 200, @"controllo: client senza identità accettato (indirizzo)");
    SLHTTPRequest *other = Req(@"POST", @"/api/v1/command", @"482913", hr); other.remoteAddress = @"192.168.4.77";
    CHECK([api handle:other].status == 423, @"controllo: altro indirizzo senza identità rifiutato");
    // identità "sporca": caratteri non ammessi tolti, lunghezza limitata
    [api.control releaseClient:nil];
    [api handle:CReq(@"POST", @"/api/v1/command", hr, @"a b<c>\"", @"%0Anome%7F", nil)];
    r = [api handle:CReq(@"GET", @"/api/v1/state", nil, @"a b<c>\"", @"%0Anome%7F", nil)];
    CHECK(BOOLV(G(J(r)[@"controller"], @"mine")) && EQ(G(J(r)[@"controller"], @"name"), @"nome"), @"controllo: identità ripulita");
}

BOOL LogHas(SFSessionLog *l, NSString *needle) { for (NSDictionary *d in [l entriesSince:0]) if (HASSTR(d[@"text"], needle)) return YES; return NO; }

void testSessionLog(void) {
    SimulationState *s = NewStateRaw();
    NSString *path = TempDir(@"sf-test-registro.json");      // come il vecchio run-tests.m: un file
    SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:path state:s];
    [lg observe];
    CHECK([lg entriesSince:0].count == 0, @"registro: vuoto all'inizio");
    // ANDROID (avvio scenario 22/11): in PRONTO il registro non scrive; start_scenario lo fa partire
    s.devicePowered = YES; [lg observe]; [lg noteCommand:@{@"command": @"set_spo2", @"value": @90} by:@"istr"];
    CHECK([lg entriesSince:0].count == 0 && [lg add:@"note" text:@"nota in PRONTO" tag:nil by:@"istr"] == nil, @"registro: in PRONTO non scrive (voci automatiche, comandi, note)");
    s.devicePowered = NO; [lg observe];
    Cmd(s, @"start_scenario", nil, NULL); [lg noteCommand:@{@"command": @"start_scenario"} by:@"istr"];
    CHECK([lg entriesSince:0].count == 1 && HASSTR(G(AT([lg entriesSince:0], 0), @"text"), @"Scenario avviato · ore ") && EQ(G(AT([lg entriesSince:0], 0), @"tag"), @"scenario_start"),
          @"registro: start_scenario = «Scenario avviato · ore …»");
    // partecipanti: accendono, applicano le sonde, misurano la pressione
    s.devicePowered = YES; Sensor(s, @"ecg", YES); Sensor(s, @"nibp", YES); [lg observe];
    CHECK(LogHas(lg, @"Monitor acceso") && LogHas(lg, @"Elettrodi ECG: applicata") && LogHas(lg, @"Bracciale NIBP: applicata"), @"registro: accensione e sonde");
    [s startNibpMeasurementError:NULL]; [lg observe]; gNow += 60; [s tickAtTime:gNow]; [lg observe];
    CHECK(LogHas(lg, @"Misura NIBP avviata") && LogHas(lg, @"NIBP misurata: "), @"registro: misura NIBP con il valore");
    // istruttore: comandi tradotti in voci leggibili, con il nome del controller
    [lg noteCommand:SCJ(@"{\"command\":\"transition\",\"value\":{\"params\":{\"heart_rate_bpm\":130,\"spo2_percent\":88},\"duration_s\":30}}") by:@"similFranz Controller 1"];
    NSDictionary *last = [lg entriesSince:0].lastObject;
    CHECK(EQ(last[@"text"], @"Parametri: FC 130, SpO₂ 88 (in 30 s)") && EQ(last[@"by"], @"similFranz Controller 1") && EQ(last[@"k"], @"patient"),
          @"registro: comando dell'istruttore (%@)", last[@"text"]);
    [lg noteCommand:SCJ(@"{\"command\":\"set_sensor\",\"value\":{\"sensor\":\"ecg\",\"connected\":true}}") by:@"x"];
    CHECK([STR(G([lg entriesSince:0].lastObject, @"text")) hasPrefix:@"Parametri"], @"registro: i comandi già registrati dall'osservazione non si duplicano");
    // arresto, osservazioni dell'istruttore, RCP, scarica, ROSC -> riepilogo con i tempi dall'arresto
    gNow += 100; RhythmNow(s, @"vf", NULL); [lg observe];
    CHECK(LogHas(lg, @"Ritmo: fibrillazione ventricolare") && LogHas(lg, @"arresto cardiaco"), @"registro: arresto");
    NSInteger t0 = (NSInteger)[s snapshot].scenarioTime;
    gNow += 12; [lg add:@"action" text:@"Riconosciuto l'arresto" tag:@"ac" by:@"istr"];
    gNow += 8; Cmd(s, @"set_cpr", @YES, NULL); [lg observe];
    gNow += 5; [lg add:@"drug" text:@"Adrenalina 1 mg" tag:nil by:@"istr"];
    Cmd(s, @"defib_mode", @"manual", NULL); Sensor(s, @"pads", YES); Cmd(s, @"defib_energy", @200, NULL); [lg observe];
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); [lg observe];
    Cmd(s, @"defib_shock", nil, NULL); [lg observe];
    NSDictionary *sm = [lg summary];
    CHECK(INTV(sm[@"arrest_at_s"]) == t0 && INTV(sm[@"to_recognition_s"]) == 12 && INTV(sm[@"to_cpr_s"]) == 20,
          @"registro: tempi dall'arresto (riconoscimento %@, RCP %@)", sm[@"to_recognition_s"], sm[@"to_cpr_s"]);
    CHECK(COUNT(sm[@"shocks"]) == 1 && INTV(G(AT(sm[@"shocks"], 0), @"energy_j")) == 200 && INTV(sm[@"to_first_shock_s"]) >= 30, @"registro: scarica con energia e tempo (%@)", sm[@"shocks"]);
    CHECK(COUNT(sm[@"drugs"]) == 1 && EQ(G(AT(sm[@"drugs"], 0), @"text"), @"Adrenalina 1 mg"), @"registro: farmaci nel riepilogo");
    CHECK(LogHas(lg, @"manuale") && LogHas(lg, @"Piastre applicate"), @"registro: eventi del defibrillatore fatti dai partecipanti");
    int shockEntries = 0; for (NSDictionary *d in [lg entriesSince:0]) if (EQ(d[@"tag"], @"shock")) shockEntries++;
    CHECK(shockEntries == 1, @"registro: una sola voce per la scarica (%d)", shockEntries);
    Cmd(s, @"set_simulation_running", @NO, NULL); [lg observe]; Cmd(s, @"set_simulation_running", @YES, NULL); [lg observe];
    [lg noteCommand:@{@"command": @"reset_clock"} by:@"istr"];
    CHECK(LogHas(lg, @"Scenario in pausa") && LogHas(lg, @"Scenario ripreso") && LogHas(lg, @"Timer di scenario azzerato"), @"registro: azioni sul timer");
    [lg add:@"plus" text:@"Ottima comunicazione a circuito chiuso" tag:nil by:@"istr"]; [lg add:@"minus" text:@"Ritardo nel cambio alle compressioni" tag:nil by:@"istr"];
    CHECK(INTV([lg summary][@"plus"]) == 1 && INTV([lg summary][@"minus"]) == 1, @"registro: punti di forza e da discutere");
    CHECK([lg add:@"boh" text:@"x" tag:nil by:nil] != nil && EQ(G([lg entriesSince:0].lastObject, @"k"), @"note") && [lg add:@"note" text:@"   " tag:nil by:nil] == nil,
          @"registro: categoria sconosciuta = nota, testo vuoto rifiutato");
    CHECK(HASSTR([lg plainText], @"FARMACO") && HASSTR([lg plainText], @"Adrenalina 1 mg"), @"registro: esportazione in testo");
    NSInteger n = [lg nextIndex];
    CHECK([lg entriesSince:n - 2].count == 2, @"registro: lettura incrementale");
    // persistenza
    [lg observe]; [lg flush]; gNow += 10;
    SFSessionLog *lg2 = [[SFSessionLog alloc] initWithPath:path state:s];
    CHECK((NSInteger)[lg2 entriesSince:0].count >= n - 1 || [lg2 entriesSince:0].count > 10, @"registro: riletto dal file dopo il riavvio (%ld voci)", (long)[lg2 entriesSince:0].count);
    // API
    APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}];
    api.clock = ^NSTimeInterval { return gNow; }; api.sessionLog = lg;
    [api handle:CReq(@"POST", @"/api/v1/control", @"{\"action\":\"take\"}", @"web-A", @"Web%20A", nil)];     // A comanda
    SLHTTPResponse *r = [api handle:CReq(@"GET", @"/api/v1/log", nil, @"web-A", @"Web%20A", nil)];
    CHECK(r.status == 200 && COUNT(J(r)[@"log"]) > 10 && HAS(J(r)[@"summary"], @"shocks") && INTV(J(r)[@"next"]) == [lg nextIndex], @"registro API: lettura con riepilogo");
    SLHTTPRequest *q = CReq(@"GET", @"/api/v1/log", nil, @"web-A", nil, nil); q.query = F(@"since=%ld", (long)[lg nextIndex] - 1);
    CHECK(COUNT(J([api handle:q])[@"log"]) == 1, @"registro API: since");
    q = CReq(@"GET", @"/api/v1/log", nil, @"web-A", nil, nil); q.query = @"format=text";
    CHECK(HASSTR([[NSString alloc] initWithData:[api handle:q].body encoding:NSUTF8StringEncoding], @"registro della sessione"), @"registro API: testo");
    // un secondo istruttore (che non comanda) può annotare ma non svuotare
    r = [api handle:CReq(@"POST", @"/api/v1/log", @"{\"action\":\"add\",\"kind\":\"note\",\"text\":\"Nota del secondo istruttore\"}", @"web-B", @"Secondo", nil)];
    CHECK(r.status == 200 && EQ(G([lg entriesSince:0].lastObject, @"by"), @"Secondo"), @"registro API: annota anche chi non comanda");
    CHECK([api handle:CReq(@"POST", @"/api/v1/log", @"{\"action\":\"clear\"}", @"web-B", nil, nil)].status == 423, @"registro API: svuota solo chi comanda");
    CHECK([api handle:CReq(@"POST", @"/api/v1/log", @"{\"action\":\"add\",\"text\":\"\"}", @"web-A", nil, nil)].status == 400, @"registro API: testo obbligatorio");
    [api handle:CReq(@"POST", @"/api/v1/command", @"{\"command\":\"set_spo2\",\"value\":91}", @"web-A", @"Web%20A", nil)];
    CHECK(EQ(G([lg entriesSince:0].lastObject, @"text"), @"Parametri: SpO₂ 91"), @"registro API: i comandi finiscono nel registro");
    // sessioni: l'azzeramento dello scenario e l'avvio di uno scenario aprono una sessione nuova
    NSInteger s1 = [lg currentSession]; NSUInteger n1 = [lg entriesSince:0 session:s1].count;
    [api handle:CReq(@"POST", @"/api/v1/command", @"{\"command\":\"reset_scenario\"}", @"web-A", nil, nil)];
    CHECK([lg currentSession] == s1 + 1 && [lg entriesSince:0 session:s1].count == n1, @"sessioni: l'azzeramento apre una sessione nuova, la precedente resta intatta");
    [lg observe]; [lg observe];
    CHECK([lg entriesSince:0 session:s1 + 1].count == 0, @"sessioni: l'azzeramento non lascia voci false (ritmo/ROSC) nella sessione nuova (%ld)", (long)[lg entriesSince:0 session:s1 + 1].count);
    [api handle:CReq(@"POST", @"/api/v1/log", @"{\"action\":\"new_session\",\"title\":\"Prova a mano\"}", @"web-A", nil, nil)];
    CHECK([lg currentSession] == s1 + 1 && EQ(G([lg sessions].lastObject, @"title"), @"Prova a mano"), @"sessioni: una sessione ancora vuota viene riusata (cambia solo il titolo)");
    // ANDROID (avvio scenario 22/11): dopo l'azzeramento si è in PRONTO: la nota entra solo dopo start_scenario
    CHECK([lg add:@"note" text:@"nota prima dell'avvio" tag:nil by:nil] == nil, @"sessioni: dopo l'azzeramento (PRONTO) il registro è fermo");
    [api handle:CReq(@"POST", @"/api/v1/command", @"{\"command\":\"start_scenario\"}", @"web-A", nil, nil)];
    CHECK([lg currentSession] == s1 + 1 && EQ(G([lg sessions].lastObject, @"title"), @"Prova a mano") && [lg entriesSince:0 session:s1 + 1].count == 1,
          @"sessioni: start_scenario su una sessione vuota la tiene (con il titolo)");
    [lg add:@"note" text:@"prima nota della sessione nuova" tag:nil by:nil];
    r = [api handle:CReq(@"GET", @"/api/v1/log", nil, @"web-A", nil, nil)];
    CHECK(COUNT(J(r)[@"log"]) == 2 && INTV(J(r)[@"session"]) == s1 + 1 && COUNT(J(r)[@"sessions"]) == 2 && COUNT(G(J(r)[@"summary"], @"shocks")) == 0,
          @"sessioni API: per default la sessione corrente, con il suo riepilogo");
    q = CReq(@"GET", @"/api/v1/log", nil, @"web-A", nil, nil); q.query = F(@"session=%ld", (long)s1);
    CHECK(COUNT(J([api handle:q])[@"log"]) == (NSInteger)n1 && COUNT(G(J([api handle:q])[@"summary"], @"shocks")) == 1, @"sessioni API: una sessione precedente con il suo riepilogo");
    api.scenarios = [[SFScenarioStore alloc] initWithPath:nil state:s];
    [api handle:CReq(@"POST", @"/api/v1/scenarios", @"{\"action\":\"start\",\"id\":\"es-arresto-fv\"}", @"web-A", nil, nil)];
    CHECK([lg currentSession] == s1 + 2 && HASSTR(G([lg sessions].lastObject, @"title"), @"Dolore toracico") && [lg entriesSince:0 session:s1 + 2].count >= 1,
          @"sessioni: ogni scenario avviato è una sessione con il suo nome");
    CHECK(INTV(J([api handle:CReq(@"GET", @"/api/v1/state", nil, @"web-A", nil, nil)])[@"log_session"]) == s1 + 2, @"sessioni API: log_session nello stato");
    r = [api handle:CReq(@"POST", @"/api/v1/log", @"{\"action\":\"clear\"}", @"web-A", nil, nil)];
    CHECK(r.status == 200 && COUNT(J(r)[@"log"]) == 0 && COUNT(J(r)[@"sessions"]) == 1, @"registro API: svuotato, resta una sessione nuova e vuota");
    CHECK(INTV(J([api handle:CReq(@"GET", @"/api/v1/state", nil, @"web-A", nil, nil)])[@"log_next"]) == [lg nextIndex], @"registro API: log_next nello stato");
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}

void testScenarios(void) {
    SimulationState *s = NewState();
    NSString *path = TempDir(@"sf-test-scenari.json");       // come il vecchio run-tests.m: un file
    SFScenarioStore *st = [[SFScenarioStore alloc] initWithPath:path state:s];
    NSInteger N0 = 3;   // 118: non portato (sul Kotlin privato: 3 + SFScenari118.scenarios().size)
    CHECK((NSInteger)[st scenarios].count == N0 && !BOOLV([st runInfo][@"active"]), @"scenari: tre esempi all'inizio, nessuno in corso");
    NSString *err = nil;
    CHECK([st save:SCJ(@"{\"name\":\"\",\"phases\":[{\"rhythm\":\"sinus\"}]}") error:&err] == nil && err != nil, @"scenari: nome obbligatorio");
    CHECK([st save:SCJ(@"{\"name\":\"x\",\"phases\":[]}") error:&err] == nil, @"scenari: almeno una fase");
    CHECK([st save:SCJ(@"{\"name\":\"x\",\"phases\":[{\"name\":\"vuota\"}]}") error:&err] == nil && HASSTR(err, @"empty"), @"scenari: fase vuota rifiutata");
    CHECK([st save:SCJ(@"{\"name\":\"x\",\"phases\":[{\"params\":{\"spo2_percent\":140}}]}") error:&err] == nil && HASSTR(err, @"phase 1"), @"scenari: valore fuori range con numero di fase");
    CHECK([st save:SCJ(@"{\"name\":\"x\",\"phases\":[{\"rhythm\":\"boh\"}]}") error:&err] == nil, @"scenari: ritmo sconosciuto rifiutato");
    CHECK([st save:SCJ(@"{\"name\":\"x\",\"phases\":[{\"params\":{\"systolic_mmhg\":80,\"diastolic_mmhg\":90}}]}") error:&err] == nil, @"scenari: diastolica >= sistolica rifiutata");
    NSDictionary *sc = [st save:SCJ(@"{\"name\":\"  Prova  \",\"notes\":\"note\",\"phases\":["
        "{\"name\":\"A\",\"rhythm\":\"sinus\",\"duration_s\":0,\"params\":{\"heart_rate_bpm\":100,\"spo2_percent\":95},\"temperature_c\":38.44,\"crt_s\":3},"
        "{\"rhythm\":\"vf\"},"
        "{\"name\":\"C\",\"note\":\"dopo la scarica\",\"rhythm\":\"sinus\",\"duration_s\":20,\"params\":{\"heart_rate_bpm\":60}}]}") error:&err];
    CHECK(sc != nil && EQ(sc[@"name"], @"Prova") && LEN(sc[@"id"]) > 0 && EQ(G(AT(sc[@"phases"], 1), @"name"), @"Fase 2")
          && fabs(DBLV(G(AT(sc[@"phases"], 0), @"temperature_c")) - 38.4) < 1e-6, @"scenari: salvataggio normalizzato (%@)", err);
    CHECK((NSInteger)[st scenarios].count == N0 + 1, @"scenari: aggiunto all'elenco");
    NSString *sid = STR(sc[@"id"]);
    CHECK(![st next:&err], @"scenari: fase successiva senza scenario in corso -> errore");
    CHECK(![st start:@"non-esiste" phase:0 error:&err], @"scenari: avvio di uno scenario inesistente");
    CHECK([st start:sid phase:0 error:&err] && [s snapshot].heartRate == 100 && [s snapshot].spo2 == 95 && [s snapshot].temperatureTenths == 384,
          @"scenari: avvio = fase 1 applicata subito");
    CHECK(INTV([s stateDictionary][@"scenario_time_s"]) == 0, @"scenari: l'avvio azzera l'orologio di scenario");
    NSDictionary *r = [st runInfo];
    CHECK(BOOLV(r[@"active"]) && INTV(r[@"phase"]) == 0 && INTV(r[@"phases"]) == 3 && EQ(r[@"phase_name"], @"A") && EQ(r[@"next_name"], @"Fase 2"), @"scenari: stato della conduzione");
    gNow += 40; CHECK(INTV([s stateDictionary][@"scenario_time_s"]) == 40, @"orologio: 40 s dopo l'avvio");
    Cmd(s, @"reset_clock", nil, NULL);
    CHECK(INTV([s stateDictionary][@"scenario_time_s"]) == 0 && [s snapshot].heartRate == 100, @"orologio: azzerato a mano, i parametri restano");
    gNow += 5; CHECK(INTV([s stateDictionary][@"scenario_time_s"]) == 5, @"orologio: riparte da zero");
    gNow -= 45;
    // la fase NON avanza da sola; l'istruttore può ritoccare a mano
    gNow += 300; [s tickAtTime:gNow];
    CHECK(INTV([st runInfo][@"phase"]) == 0 && INTV([st runInfo][@"phase_time_s"]) >= 300, @"scenari: dopo 5 minuti è ancora nella fase 1 (decide l'istruttore)");
    Cmd(s, @"set_heart_rate", @140, NULL);
    CHECK([s snapshot].heartRate == 140 && INTV([st runInfo][@"phase"]) == 0, @"scenari: modifica a mano durante la fase");
    // ANDROID (transizioni ritmo 22/11): la fase successiva cambia ritmo con il preludio (la FV arriva in pochi secondi)
    CHECK([st next:&err] && EQ(G(G([s stateDictionary], @"rhythm_onset"), @"to"), @"vf") && INTV([st runInfo][@"phase"]) == 1 && INTV([st runInfo][@"phase_time_s"]) == 0,
          @"scenari: fase successiva (FV): preludio");
    Tick(s, 7.0);
    CHECK(EQ([s snapshot].rhythm, @"vf"), @"scenari: fase successiva (FV)");
    CHECK([st next:&err] && EQ(G(G([s stateDictionary], @"rhythm_onset"), @"to"), @"sinus") && !HAS([st runInfo], @"next_name"), @"scenari: ultima fase (ROSC con il preludio)");
    Tick(s, 28);
    CHECK(EQ([s snapshot].rhythm, @"sinus"), @"scenari: ultima fase: sinusale");
    CHECK([s snapshot].heartRate == 60, @"scenari: la fase con transizione arriva al valore nel tempo scelto (FC %ld)", (long)[s snapshot].heartRate);
    CHECK(![st next:&err] && HASSTR(err, @"last"), @"scenari: oltre l'ultima fase -> errore");
    CHECK([st gotoPhase:0 error:&err] && [s snapshot].heartRate == 100, @"scenari: salto a una fase qualsiasi");
    CHECK(![st gotoPhase:9 error:&err], @"scenari: fase inesistente");
    // sinusale -> tachicardia con FC di arrivo e durata: la FC parte da dov'è (niente salto al valore tipico del nuovo ritmo)
    RhythmNow(s, @"sinus", NULL); Cmd(s, @"set_heart_rate", @96, NULL);
    Cmd(s, @"transition", SCJ(@"{\"rhythm\":\"sinus_tachycardia\",\"duration_s\":60,\"params\":{\"heart_rate_bpm\":122}}"), NULL);
    CHECK([s snapshot].heartRate == 96, @"scenari: cambio di ritmo con FC di arrivo, la rampa parte dalla FC attuale (FC %ld)", (long)[s snapshot].heartRate);
    Tick(s, 30); CHECK([s snapshot].heartRate > 100 && [s snapshot].heartRate < 118, @"scenari: a metà rampa FC intermedia (%ld)", (long)[s snapshot].heartRate);
    Tick(s, 35); CHECK([s snapshot].heartRate == 122, @"scenari: fine rampa FC 122");
    // persistenza
    SFScenarioStore *st2 = [[SFScenarioStore alloc] initWithPath:path state:s];
    CHECK((NSInteger)[st2 scenarios].count == N0 + 1 && EQ(G(AT([st2 scenarios], N0), @"name"), @"Prova"), @"scenari: riletti dal file (%lu, %@)", (unsigned long)[st2 scenarios].count, [[st2 scenarios] valueForKey:@"name"]);
    // modifica per id, eliminazione dello scenario in corso
    NSMutableDictionary *mod = [sc mutableCopy] ?: [NSMutableDictionary dictionary]; mod[@"name"] = @"Prova 2";
    CHECK([st save:mod error:&err] != nil && (NSInteger)[st scenarios].count == N0 + 1 && EQ(G(AT([st scenarios], N0), @"name"), @"Prova 2"), @"scenari: modifica per id");
    CHECK([st deleteId:sid error:&err] && (NSInteger)[st scenarios].count == N0 && !BOOLV([st runInfo][@"active"]), @"scenari: eliminare lo scenario in corso lo chiude");
    CHECK(![st deleteId:sid error:&err], @"scenari: eliminazione di uno inesistente");
    // API
    APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}];
    api.clock = ^NSTimeInterval { return gNow; };
    api.scenarios = st;
    SLHTTPResponse *resp = [api handle:CReq(@"GET", @"/api/v1/scenarios", nil, @"web-A", nil, nil)];
    CHECK(resp.status == 200 && COUNT(J(resp)[@"scenarios"]) == N0 && !BOOLV(G(J(resp)[@"scenario"], @"active")), @"scenari API: elenco");
    CHECK([api handle:Req(@"GET", @"/api/v1/scenarios", nil, nil)].status == 401, @"scenari API: serve il PIN");
    resp = [api handle:CReq(@"POST", @"/api/v1/scenarios", @"{\"action\":\"start\",\"id\":\"es-arresto-fv\"}", @"web-A", nil, nil)];
    CHECK(resp.status == 200 && INTV(G(J(resp)[@"scenario"], @"phase")) == 0 && INTV(G(J(resp)[@"state"], @"heart_rate_bpm")) == 96, @"scenari API: avvio");
    resp = [api handle:CReq(@"GET", @"/api/v1/state", nil, @"web-A", nil, nil)];
    CHECK(BOOLV(G(J(resp)[@"scenario"], @"active")) && INTV(G(J(resp)[@"scenario"], @"phases")) == 4, @"scenari API: la conduzione è nello stato");
    CHECK([api handle:CReq(@"POST", @"/api/v1/scenarios", @"{\"action\":\"next\"}", @"altro", nil, nil)].status == 423, @"scenari API: chi non comanda non avanza le fasi");
    resp = [api handle:CReq(@"POST", @"/api/v1/scenarios", @"{\"action\":\"goto\",\"phase\":2}", @"web-A", nil, nil)];
    CHECK(resp.status == 200 && EQ(G(G(J(resp)[@"state"], @"rhythm_onset"), @"to"), @"vf"), @"scenari API: salto alla fase 3 (FV, con il preludio)");
    resp = [api handle:CReq(@"POST", @"/api/v1/scenarios", @"{\"action\":\"save\",\"scenario\":{\"name\":\"Da API\",\"phases\":[{\"rhythm\":\"afib\",\"params\":{\"heart_rate_bpm\":140}}]}}", @"web-A", nil, nil)];
    CHECK(resp.status == 200 && COUNT(J(resp)[@"scenarios"]) == N0 + 1 && LEN(G(J(resp)[@"saved"], @"id")) > 0, @"scenari API: salvataggio");
    resp = [api handle:CReq(@"POST", @"/api/v1/scenarios", @"{\"action\":\"save\",\"scenario\":{\"name\":\"\",\"phases\":[]}}", @"web-A", nil, nil)];
    CHECK(resp.status == 400 && LEN(J(resp)[@"error"]) > 0, @"scenari API: errore leggibile");
    CHECK([api handle:CReq(@"POST", @"/api/v1/scenarios", @"{\"action\":\"boh\"}", @"web-A", nil, nil)].status == 400, @"scenari API: azione sconosciuta");
    [api handle:CReq(@"POST", @"/api/v1/command", @"{\"command\":\"reset_scenario\"}", @"web-A", nil, nil)];
    CHECK(!BOOLV([st runInfo][@"active"]), @"scenari API: il reset chiude lo scenario a fasi");
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}
