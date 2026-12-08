// Portato da core-tests/.../TestsGuasti2211.kt (cuore Android) — back-port 04/12/2026
// ANDROID (guasti 22/11): test dei malfunzionamenti simulati del dispositivo (RICERCA_MALFUNZIONAMENTI_DAE.md, cap. 4;
// comandi set_device_fault, clear_device_faults, set_device_fault_beep; campi device_faults, device_readiness,
// battery_shocks_left, fault_beep_interval_s). Regola: di serie nessun guasto e comportamento identico a prima.
#import "Support.h"
#import "SFScenarioStore.h"
#import "SFSessionLog.h"

static BOOL F2(SimulationState *s, NSString *kind, BOOL on, NSString **err) { return Cmd(s, @"set_device_fault", @{@"kind": kind, @"on": @(on)}, err); }
// DAE generico acceso (come il tasto di accensione del layout): monitor acceso + modalità DAE
static BOOL PowerAed(SimulationState *s) { s.devicePowered = YES; return Cmd(s, @"defib_mode", @"aed", NULL); }
static void PowerOff(SimulationState *s) { Cmd(s, @"defib_mode", @"off", NULL); s.devicePowered = NO; }
static SLDefibInfo *D(SimulationState *s) { return [s snapshot].defib; }
static NSString *Voice(SimulationState *s) { return D(s).voicePrompt ?: @""; }
// analisi (8 s) + carica: arriva a «pronto»
static void ToReady(SimulationState *s) { Tick(s, 9); Tick(s, 6); }
static BOOL Shock(SimulationState *s) { return Cmd(s, @"defib_shock", nil, NULL); }
static id RT(id o) { return [NSJSONSerialization JSONObjectWithData:[NSJSONSerialization dataWithJSONObject:o options:0 error:NULL] options:0 error:NULL]; }

void testGuasti2211(void) {
    // --- di serie: nessun malfunzionamento, campi neutri, comportamento di prima ---
    SimulationState *s = NewState();
    NSDictionary *d = [s stateDictionary];
    CHECK(COUNT(d[@"device_faults"]) == 0 && EQ(d[@"device_readiness"], @"ready"), @"di serie: nessun malfunzionamento, spia pronta");
    CHECK(EQ(d[@"device_fault_beep"], @YES) && LONGV(d[@"fault_beep_interval_s"]) == 0 && ISNULL(d, @"battery_shocks_left"), @"di serie: bip sì ma nessun bip, nessuna batteria simulata");
    CHECK(COUNT(d[@"device_faults_supported"]) == (NSInteger)SLDeviceFaultKinds().count - 7, @"ICU: 6 tipi applicabili");
    Cmd(s, @"set_layout", @"dae", NULL);
    CHECK(COUNT([s stateDictionary][@"device_faults_supported"]) == 13, @"DAE: tutti i 13 tipi");
    CHECK(PowerAed(s) && D(s).aedPhase == SLAedPads && EQ(Voice(s), @"Applicare le piastre sul torace nudo del paziente."), @"di serie: accensione con la voce di prima");
    CHECK(EQ(D(s).message, @"APPLICARE LE PIASTRE"), @"di serie: messaggio di prima");
    RhythmNow(s, @"vf", NULL); Sensor(s, @"pads", YES); ToReady(s);
    CHECK(D(s).charge == SLChargeReady && Shock(s) && D(s).shockCount == 1, @"di serie: analisi, carica e scarica come prima");
    CHECK(EQ(Voice(s), @"Shock erogato. Iniziare subito la RCP."), @"di serie: voce dopo la scarica invariata");

    // --- errori ---
    s = NewState(); NSString *e = nil;
    CHECK(!F2(s, @"boh", YES, &e) && HASSTR(e, @"set_device_fault: kind must be one of"), @"kind sconosciuto rifiutato");
    CHECK(!Cmd(s, @"set_device_fault", @"battery_low", &e) && HASSTR(e, @"value must be"), @"valore non oggetto rifiutato");
    CHECK(!Cmd(s, @"set_device_fault", (@{@"kind": @"battery_low", @"on": @1}), &e), @"on non booleano rifiutato");
    CHECK(!Cmd(s, @"set_device_fault_beep", @"si", &e), @"set_device_fault_beep: booleano");

    // --- da spento: spia e bip per layout ---
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL);
    CHECK(F2(s, @"battery_low", YES, NULL), @"battery_low a dispositivo spento");
    CHECK(EQ([s snapshot].deviceFaults, @[@"battery_low"]) && EQ([s snapshot].deviceReadiness, @"attention"), @"battery_low: spia di attenzione");
    CHECK([s snapshot].faultBeepIntervalS == 30 && ![s snapshot].faultBeepDouble && [s snapshot].batteryShocksLeft == 6, @"battery_low: bip ogni 30 s, 6 scariche");
    Cmd(s, @"set_device_fault_beep", @NO, NULL);
    CHECK([s snapshot].faultBeepIntervalS == 0 && ![s snapshot].deviceFaultBeep, @"bip da spento disattivato");
    Cmd(s, @"set_device_fault_beep", @YES, NULL);
    NSArray *quiet = @[@"generic_icu"];
    for (NSString *L in quiet) {
        Cmd(s, @"set_layout", L, NULL);
        CHECK([s snapshot].faultBeepIntervalS == 0, @"%@: nessun bip da spento", L);
    }
    F2(s, @"maintenance", YES, NULL);
    NSArray *loud = @[@"dae", @"extrah"];
    for (NSString *L in loud) { Cmd(s, @"set_layout", L, NULL); CHECK([s snapshot].faultBeepIntervalS == 30, @"%@: bip ogni 30 s", L); }
    F2(s, @"service_required", YES, NULL);
    CHECK(EQ([s snapshot].deviceReadiness, @"fault") && [s snapshot].faultBeepIntervalS == 15 && [s snapshot].faultBeepDouble, @"guasto: spia rossa, doppio bip ogni 15 s");
    CHECK(EQ([s stateDictionary][@"device_faults"], (@[@"battery_low", @"maintenance", @"service_required"])), @"elenco nell'ordine dei tipi");
    // persistenza: cambio layout, accensione e spegnimento non li toccano; reset_scenario li azzera
    Cmd(s, @"set_layout", @"dae", NULL); s.devicePowered = YES; s.devicePowered = NO;
    CHECK([s snapshot].deviceFaults.count == 3, @"restano con il cambio di layout e l'accensione");
    s.devicePowered = YES;
    CHECK([s snapshot].faultBeepIntervalS == 0, @"acceso: niente bip da spento");
    s.devicePowered = NO;
    Cmd(s, @"reset_scenario", nil, NULL);
    CHECK([s snapshot].deviceFaults.count == 0 && EQ([s snapshot].deviceReadiness, @"ready") && [s snapshot].faultBeepIntervalS == 0 && [s snapshot].batteryShocksLeft == -1, @"reset_scenario: nessun malfunzionamento");

    // temperatura: solo spia, nessun bip; charge_fault / memory_full: spia pronta
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL);
    F2(s, @"temperature", YES, NULL);
    CHECK(EQ([s snapshot].deviceReadiness, @"attention") && [s snapshot].faultBeepIntervalS == 0, @"temperatura: spia senza bip");
    F2(s, @"temperature", NO, NULL); F2(s, @"charge_fault", YES, NULL); F2(s, @"memory_full", YES, NULL);
    CHECK(EQ([s snapshot].deviceReadiness, @"ready") && [s snapshot].faultBeepIntervalS == 0, @"charge_fault e memory_full: spia pronta");
    // cavo staccato a dispositivo spento: attenzione e bip (novità)
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL);
    CHECK(F2(s, @"pads_unplugged", YES, NULL) && EQ(G([s stateDictionary][@"defib"], @"pads_cable"), @"disconnected"), @"pads_unplugged = set_pads_cable disconnected");
    CHECK(EQ([s snapshot].deviceReadiness, @"attention") && [s snapshot].faultBeepIntervalS == 30 && EQ([s snapshot].deviceFaults, @[@"pads_unplugged"]), @"cavo staccato da spento: spia e bip");
    CHECK(F2(s, @"pads_poor_contact", YES, NULL) && EQ(G([s stateDictionary][@"defib"], @"pads_poor_contact"), @YES), @"pads_poor_contact = set_pads_contact poor");
    Cmd(s, @"clear_device_faults", nil, NULL);
    CHECK([s snapshot].deviceFaults.count == 0 && EQ(G([s stateDictionary][@"defib"], @"pads_cable"), @"connected") && EQ(G([s stateDictionary][@"defib"], @"pads_poor_contact"), @NO), @"clear_device_faults: anche cavo e contatto");

    // esclusività della batteria
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL);
    F2(s, @"battery_low", YES, NULL); F2(s, @"battery_replace", YES, NULL);
    CHECK(EQ([s snapshot].deviceFaults, @[@"battery_replace"]) && [s snapshot].batteryShocksLeft == 2, @"battery_replace toglie battery_low (2 scariche)");
    F2(s, @"battery_dead", YES, NULL);
    CHECK(EQ([s snapshot].deviceFaults, @[@"battery_dead"]) && EQ([s snapshot].deviceReadiness, @"dark") && [s snapshot].faultBeepIntervalS == 0 && [s snapshot].batteryShocksLeft == -1, @"battery_dead: niente spia, niente bip");

    // --- battery_dead: non si accende ---
    CHECK(!PowerAed(s) && !s.devicePowered && D(s).mode == SLDefibOff, @"battery_dead: il tasto non accende");
    CHECK(!Cmd(s, @"set_device_power", @YES, &e) && HASSTR(e, @"battery depleted"), @"battery_dead: set_device_power rifiutato");
    F2(s, @"battery_dead", NO, NULL);
    CHECK([s snapshot].deviceSelfTest && [s snapshot].faultBeepIntervalS == 0, @"batteria sostituita da spento: autotest breve");
    gNow += 3.5;
    CHECK(![s snapshot].deviceSelfTest && EQ([s snapshot].deviceReadiness, @"ready"), @"dopo l'autotest: pronto");
    CHECK(PowerAed(s) && D(s).mode == SLDefibAED, @"batteria sostituita: si accende");
    CHECK(EQ(Voice(s), @"Applicare le piastre sul torace nudo del paziente."), @"DAE generico: nessuna voce in più dopo la sostituzione");
    // impostata da acceso: si spegne
    F2(s, @"battery_dead", YES, NULL);
    CHECK(!s.devicePowered && D(s).mode == SLDefibOff, @"battery_dead da acceso: si spegne");
    // ICU in rete: la batteria esaurita non vale
    s = NewState(); F2(s, @"battery_dead", YES, NULL);
    s.devicePowered = YES;
    CHECK(s.devicePowered && EQ([s snapshot].deviceReadiness, @"ready"), @"ICU: battery_dead non applicabile");
    Cmd(s, @"set_layout", @"extrah", NULL);
    CHECK(!s.devicePowered, @"passando a un layout a batteria con battery_dead il dispositivo si spegne");

    // --- battery_low: voce all'accensione, 6 scariche, poi battery_replace (2), poi la carica non riesce ---
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL); F2(s, @"battery_low", YES, NULL);
    RhythmNow(s, @"vf", NULL);
    CHECK(PowerAed(s) && EQ(Voice(s), @"Batteria scarica. Applicare le piastre sul torace nudo del paziente."), @"battery_low: «Batteria scarica.» all'accensione");
    CHECK(EQ(D(s).message, @"BATTERIA SCARICA"), @"battery_low: scritta per 5 s all'accensione");
    Tick(s, 6);
    CHECK(EQ(D(s).message, @"APPLICARE LE PIASTRE"), @"battery_low: poi il messaggio normale");
    Sensor(s, @"pads", YES);
    for (int i = 1; i <= 6; i++) { ToReady(s); Shock(s); Tick(s, 1); Cmd(s, @"defib_analyze", nil, NULL); }
    CHECK(D(s).shockCount == 6, @"battery_low: 6 scariche erogate (%ld)", (long)D(s).shockCount);
    CHECK(EQ([s snapshot].deviceFaults, @[@"battery_replace"]) && [s snapshot].batteryShocksLeft == 2, @"dopo 6 scariche passa a battery_replace con 2 scariche");
    BOOL pass = NO; for (id it in G([s stateDictionary][@"defib"], @"events")) if (HASSTR(G(it, @"text"), @"la batteria passa")) pass = YES;
    CHECK(pass, @"registro: passaggio della batteria");
    for (int i = 1; i <= 2; i++) { ToReady(s); Shock(s); Tick(s, 1); Cmd(s, @"defib_analyze", nil, NULL); }
    CHECK(D(s).shockCount == 8 && [s snapshot].batteryShocksLeft == 0, @"battery_replace: altre 2 scariche");
    Tick(s, 9);
    CHECK(D(s).aedPhase == SLAedCPR && D(s).charge == SLChargeNone && EQ(D(s).message, @"SCARICA NON EROGATA — BATTERIA"), @"batteria finita: la carica non riesce");
    CHECK(EQ(Voice(s), @"Scarica non erogata. Sostituire la batteria. Continuare la RCP."), @"batteria finita: voce, continuare la RCP");
    Cmd(s, @"defib_mode", @"manual", NULL);
    CHECK(!Cmd(s, @"defib_charge", nil, &e) && HASSTR(e, @"battery too low"), @"manuale: carica rifiutata con la batteria finita");
    F2(s, @"battery_replace", NO, NULL);
    CHECK([s snapshot].batteryShocksLeft == -1 && Cmd(s, @"defib_charge", nil, NULL), @"batteria sostituita: si carica di nuovo");

    // battery_replace: dopo 3 min acceso si spegne e la batteria è esaurita (tempo clinico: la pausa non conta)
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL); F2(s, @"battery_replace", YES, NULL);
    CHECK(PowerAed(s) && [Voice(s) hasPrefix:@"Sostituire la batteria."], @"battery_replace: «Sostituire la batteria.»");
    Tick(s, 100);
    Cmd(s, @"set_simulation_running", @NO, NULL); gNow += 300; [s tickAtTime:gNow]; Cmd(s, @"set_simulation_running", @YES, NULL);
    CHECK(s.devicePowered, @"battery_replace: in pausa il tempo non conta");
    Tick(s, 85);
    CHECK(!s.devicePowered && D(s).mode == SLDefibOff && EQ([s snapshot].deviceFaults, @[@"battery_dead"]), @"battery_replace: dopo 3 min si spegne (batteria esaurita)");


    // --- service_required: niente analisi né carica, RCP continua; risolto da acceso -> spegnimento ---
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL); F2(s, @"service_required", YES, NULL); RhythmNow(s, @"vf", NULL); Sensor(s, @"pads", YES);
    CHECK(PowerAed(s) && EQ(Voice(s), @"Unità guasta. Richiedere assistenza. Continuare la RCP."), @"guasto: voce all'accensione");
    CHECK(EQ(D(s).message, @"UNITÀ GUASTA — RICHIEDERE ASSISTENZA") && D(s).aedPhase == SLAedPads, @"guasto: scritta, niente analisi");
    Tick(s, 20);
    CHECK(D(s).aedPhase == SLAedPads && D(s).charge == SLChargeNone, @"guasto: dopo 20 s ancora niente analisi né carica");
    NSUInteger seq = D(s).promptSeq; Tick(s, 12);
    CHECK(D(s).promptSeq > seq && [Voice(s) hasPrefix:@"Unità guasta"], @"guasto: la voce si ripete");
    CHECK(!Cmd(s, @"defib_analyze", nil, &e) && HASSTR(e, @"device fault"), @"guasto: ANALIZZA rifiutato");
    Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 2);
    CHECK([s snapshot].cprActive, @"guasto: la RCP resta");
    F2(s, @"service_required", NO, NULL);
    CHECK(!s.devicePowered && D(s).mode == SLDefibOff, @"assistenza eseguita da acceso: si spegne");
    CHECK(PowerAed(s) && D(s).aedPhase == SLAedAnalyzing, @"riacceso: analizza");
    // impostato durante la carica (manuale): carica tolta; il pacing non parte
    s = NewState(); Cmd(s, @"set_layout", @"extrah", NULL); s.devicePowered = YES; Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"manual", NULL); Cmd(s, @"defib_charge", nil, NULL);
    F2(s, @"service_required", YES, NULL); Tick(s, 1);
    CHECK(D(s).charge == SLChargeNone && EQ(D(s).message, @"GUASTO TERAPIA — ASSISTENZA"), @"extraH: guasto durante la carica, carica tolta");
    CHECK(!Cmd(s, @"defib_charge", nil, &e) && HASSTR(e, @"device fault"), @"guasto: carica rifiutata");
    Cmd(s, @"defib_mode", @"pacer", NULL);
    CHECK(!Cmd(s, @"defib_pacer", (@{@"running": @YES, @"output_ma": @80}), &e) && HASSTR(e, @"device fault"), @"guasto: pacing rifiutato");
    // ICU: guasto nel cassetto, nessuno spegnimento alla risoluzione
    s = NewState(); s.devicePowered = YES; Sensor(s, @"pads", YES); F2(s, @"service_required", YES, NULL); Cmd(s, @"defib_mode", @"manual", NULL);
    CHECK(!Cmd(s, @"defib_charge", nil, NULL) && EQ(D(s).message, @"DEFIBRILLATORE NON DISPONIBILE"), @"ICU: cassetto «Defibrillatore non disponibile»");
    F2(s, @"service_required", NO, NULL);
    CHECK(s.devicePowered && D(s).mode == SLDefibManual && Cmd(s, @"defib_charge", nil, NULL), @"ICU: risolto, nessuno spegnimento");

    // --- pads_damaged: niente analisi finché «Piastre sostituite» ---
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL); F2(s, @"pads_damaged", YES, NULL); RhythmNow(s, @"vf", NULL);
    PowerAed(s);
    CHECK(EQ(Voice(s), @"Applicare le piastre sul torace nudo del paziente."), @"piastre danneggiate: all'accensione nulla (si dice quando si applicano)");
    Sensor(s, @"pads", YES);
    CHECK(D(s).aedPhase == SLAedAnalyzing && EQ(Voice(s), @"Sostituire le piastre.") && EQ(D(s).message, @"SOSTITUIRE LE PIASTRE"), @"piastre danneggiate: «Sostituire le piastre.»");
    Tick(s, 20);
    CHECK(D(s).aedPhase == SLAedAnalyzing && D(s).charge == SLChargeNone, @"piastre danneggiate: niente analisi");
    F2(s, @"pads_damaged", NO, NULL);
    CHECK(EQ(Voice(s), @"Analisi del ritmo in corso. Non toccare il paziente."), @"piastre sostituite: riparte l'analisi");
    ToReady(s);
    CHECK(D(s).charge == SLChargeReady, @"piastre sostituite: analisi e carica normali");

    // --- pads_expired: funziona, avviso una volta ---
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL); F2(s, @"pads_expired", YES, NULL); RhythmNow(s, @"vf", NULL); Sensor(s, @"pads", YES);
    CHECK(PowerAed(s) && EQ(Voice(s), @"Piastre scadute. Sostituire le piastre. Analisi del ritmo in corso. Non toccare il paziente."), @"piastre scadute: %@", Voice(s));
    ToReady(s);
    CHECK(D(s).charge == SLChargeReady && Shock(s), @"piastre scadute: si usa comunque");

    // --- maintenance, shock_button_stuck, charge_fault, memory_full ---
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL); F2(s, @"maintenance", YES, NULL);
    CHECK(PowerAed(s) && [Voice(s) hasPrefix:@"Manutenzione necessaria. Continuare il soccorso."], @"manutenzione: voce all'accensione");
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL); F2(s, @"shock_button_stuck", YES, NULL); RhythmNow(s, @"vf", NULL); Sensor(s, @"pads", YES);
    CHECK(PowerAed(s) && [Voice(s) hasPrefix:@"Rilasciare il pulsante di scarica."], @"tasto bloccato: voce all'accensione");
    ToReady(s);
    CHECK(!Cmd(s, @"defib_shock", nil, &e) && HASSTR(e, @"shock button stuck") && D(s).shockCount == 0 && D(s).charge == SLChargeReady, @"tasto bloccato: SHOCK non scarica");
    CHECK(EQ(Voice(s), @"Rilasciare il pulsante di scarica."), @"tasto bloccato: voce");
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL); F2(s, @"charge_fault", YES, NULL); RhythmNow(s, @"vf", NULL); Sensor(s, @"pads", YES);
    CHECK(PowerAed(s) && EQ(Voice(s), @"Analisi del ritmo in corso. Non toccare il paziente."), @"errore di carica: nessuna voce all'accensione");
    Tick(s, 9);
    CHECK(D(s).aedPhase == SLAedCharging, @"errore di carica: analizza e carica");
    Tick(s, 6);
    CHECK(D(s).aedPhase == SLAedCPR && D(s).charge == SLChargeNone && EQ(Voice(s), @"Scarica non erogata. Continuare la RCP."), @"errore di carica: «Scarica non erogata.»");
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL); F2(s, @"memory_full", YES, NULL);
    CHECK(PowerAed(s) && EQ(D(s).message, @"MEMORIA PIENA"), @"memoria piena: scritta all'accensione");

    // --- registro della sessione ---
    s = NewState(); SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s]; Cmd(s, @"start_scenario", nil, NULL); [lg observe];
    F2(s, @"battery_low", YES, NULL); [lg observe]; F2(s, @"battery_low", NO, NULL); [lg observe];
    NSString *txt = [lg plainText];
    CHECK(HASSTR(txt, @"Malfunzionamento simulato: Batteria quasi scarica attivato"), @"registro: attivato");
    CHECK(HASSTR(txt, @"Malfunzionamento simulato: Batteria quasi scarica risolto (batteria sostituita)"), @"registro: risolto con l'azione");

    // --- salvataggio e ripresa ---
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL); F2(s, @"battery_low", YES, NULL); F2(s, @"pads_expired", YES, NULL); Cmd(s, @"set_device_fault_beep", @NO, NULL);
    PowerAed(s); RhythmNow(s, @"vf", NULL); Sensor(s, @"pads", YES); ToReady(s); Shock(s);
    NSDictionary *ex = RT([s exportState]);
    SimulationState *r = NewStateRaw();
    CHECK([r restoreState:ex error:&e], @"ripresa riuscita (%@)", e);
    CHECK(EQ([r snapshot].deviceFaults, (@[@"battery_low", @"pads_expired"])) && [r snapshot].batteryShocksLeft == 5 && ![r snapshot].deviceFaultBeep, @"ripresa: malfunzionamenti, scariche residue e bip ripristinati");
    // battery_dead ripristinato: il dispositivo resta spento
    s = NewState(); Cmd(s, @"set_layout", @"dae", NULL); F2(s, @"battery_dead", YES, NULL);
    r = NewStateRaw();
    CHECK([r restoreState:RT([s exportState]) error:NULL] && !r.devicePowered && !Cmd(r, @"set_device_power", @YES, NULL), @"ripresa: batteria esaurita, non si accende");

    // --- scenario a fasi che dichiara i malfunzionamenti ---
    s = NewState();
    SFScenarioStore *sc = [[SFScenarioStore alloc] initWithPath:nil state:s];
    NSString *ae = nil;
    NSDictionary *add = [sc save:@{@"name": @"Controllo DAE", @"phases": @[@{@"name": @"DAE in bacheca", @"device_faults": @[@"battery_low", @"pads_expired"]}]} error:&ae];
    CHECK(ae == nil && add != nil, @"scenario con device_faults: %@", ae);
    NSString *be = nil;
    [sc save:@{@"name": @"x", @"phases": @[@{@"rhythm": @"vf", @"device_faults": @[@"boh"]}]} error:&be];
    CHECK(HASSTR(be, @"device_faults"), @"scenario: device_faults non valido rifiutato");
    NSString *sid = STR(add[@"id"]);
    CHECK([sc start:sid phase:0 error:NULL] && EQ([s snapshot].deviceFaults, (@[@"battery_low", @"pads_expired"])), @"scenario: malfunzionamenti attivati dalla fase");
}
