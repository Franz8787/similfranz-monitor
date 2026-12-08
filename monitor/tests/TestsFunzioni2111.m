// Portato da core-tests/src/main/kotlin/it/simulafranz/coretests/TestsFunzioni2111.kt (cuore Android) — back-port 04/12/2026
// ANDROID (funzioni 21/11): test delle nuove funzioni del cuore (NUOVE_FUNZIONI_CUORE.md):
// metriche RCP, tempi per layout e device_realism, regia DAE, avanzamenti automatici, cardioversione e pacing,
// allarmi tecnici e ambulanza in movimento, salvataggio e ripristino dello stato.
#import "Support.h"
#import "AlarmManager.h"
#import "SFScenarioStore.h"

static NSArray<NSString *> *Events(SimulationState *s) {
    NSMutableArray *o = [NSMutableArray array];
    id ev = G([s stateDictionary][@"defib"], @"events");
    if ([ev isKindOfClass:[NSArray class]]) for (id it in ev) [o addObject:STR(G(it, @"text")) ?: @""];
    return o;
}
static BOOL HasEvent(SimulationState *s, NSString *needle) { for (NSString *t in Events(s)) if ([t rangeOfString:needle].location != NSNotFound) return YES; return NO; }
static id JSONRoundTrip(id o) {
    NSData *d = [NSJSONSerialization dataWithJSONObject:o options:0 error:NULL];
    return d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
}
// differenze fra due stati (revision esclusa; eventi del defibrillatore: b inizia con quelli di a)
static NSArray<NSString *> *Cmp(NSDictionary *a, NSDictionary *b) {
    NSMutableArray *diff = [NSMutableArray array];
    for (NSString *k in a) if (![k isEqualToString:@"revision"] && ![k isEqualToString:@"defib"] && !EQ(a[k], b[k])) [diff addObject:F(@"%@: %@ != %@", k, a[k], b[k])];
    NSDictionary *da = a[@"defib"], *db = b[@"defib"];
    for (NSString *k in da) if (![k isEqualToString:@"events"] && !EQ(da[k], db[k])) [diff addObject:F(@"defib.%@: %@ != %@", k, da[k], db[k])];
    NSArray *ea = da[@"events"], *eb = db[@"events"];
    BOOL same = eb.count >= ea.count;
    for (NSUInteger i = 0; same && i < ea.count; i++) if (!EQ(G(ea[i], @"text"), G(eb[i], @"text"))) same = NO;
    if (!same) [diff addObject:@"defib.events"];
    return diff;
}

void testFunzioni2111(void) {
    NSString *err = nil;

    // --- 1. METRICHE RCP ---
    SimulationState *s = NewState();
    Cmd(s, @"start_scenario", nil, NULL);             // ANDROID (avvio scenario 22/11): metriche di uno scenario avviato
    id cm = [s stateDictionary][@"cpr_metrics"];
    CHECK(ISNULL(cm, @"ccf_percent") && COUNT(G(cm, @"shocks")) == 0 && ISNULL(cm, @"last_pre_shock_s"), @"metriche: vuote all'inizio");
    Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"manual", NULL); Cmd(s, @"defib_energy", @200, NULL);
    RhythmNow(s, @"vf", NULL); Cmd(s, @"set_cpr", @YES, NULL);
    Tick(s, 30);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5);                       // carica durante le compressioni
    Cmd(s, @"set_cpr", @NO, NULL); Tick(s, 3);
    CHECK(Cmd(s, @"defib_shock", nil, &err), @"metriche: scarica erogata");
    cm = [s stateDictionary][@"cpr_metrics"];
    CHECK(INTV(G(cm, @"last_pre_shock_s")) == 3 && ISNULL(cm, @"last_post_shock_s"), @"metriche: pausa pre 3 s, post in attesa (%@)", cm);
    Tick(s, 2); Cmd(s, @"set_cpr", @YES, NULL);
    cm = [s stateDictionary][@"cpr_metrics"];
    id sh0 = AT(G(cm, @"shocks"), 0);
    CHECK(INTV(G(cm, @"last_post_shock_s")) == 2 && INTV(G(sh0, @"n")) == 1 && INTV(G(sh0, @"energy_j")) == 200 && INTV(G(sh0, @"pre_s")) == 3 && INTV(G(sh0, @"post_s")) == 2,
          @"metriche: scarica 1 pre 3 post 2 (%@)", sh0);
    CHECK(HasEvent(s, @"Scarica 1: pausa pre 3 s, post 2 s"), @"metriche: riga nel registro del defibrillatore");
    Tick(s, 10);
    cm = [s stateDictionary][@"cpr_metrics"];
    CHECK(INTV(G(cm, @"ccf_percent")) == 90 && INTV(G(cm, @"arrest_s")) == 50, @"metriche: frazione di compressione 45/50 s = 90 %% (%@)", cm);
    // scarica a compressioni in corso: pause 0
    Cmd(s, @"defib_outcome", @"stay", NULL); Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Cmd(s, @"defib_shock", nil, NULL);
    cm = [s stateDictionary][@"cpr_metrics"];
    CHECK(INTV(G(cm, @"last_pre_shock_s")) == 0 && INTV(G(cm, @"last_post_shock_s")) == 0 && HasEvent(s, @"Scarica 2: pausa pre 0 s, post 0 s"), @"metriche: scarica senza fermare le compressioni");
    // in pausa il tempo non conta
    Cmd(s, @"set_simulation_running", @NO, NULL); Tick(s, 60); Cmd(s, @"set_simulation_running", @YES, NULL);
    CHECK(INTV(G([s stateDictionary][@"cpr_metrics"], @"arrest_s")) == INTV(G(cm, @"arrest_s")), @"metriche: la pausa non conta nel tempo in arresto");
    // scarica su ritmo con polso (cardioversione)
    Cmd(s, @"defib_outcome", @"afib", NULL); PS(s, 7.0); Cmd(s, @"defib_energy", @100, NULL); Cmd(s, @"defib_sync", @YES, NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Cmd(s, @"defib_shock", nil, NULL); [s defibRWaveAt:gNow + 0.2];
    CHECK(HasEvent(s, @"Scarica 3: su ritmo con polso (SYNC)"), @"metriche: cardioversione registrata senza pause");
    Reset(s);
    CHECK(COUNT(G([s stateDictionary][@"cpr_metrics"], @"shocks")) == 0 && ISNULL([s stateDictionary][@"cpr_metrics"], @"ccf_percent"), @"metriche: azzerate dal reset");

    // --- 2. TEMPI PER LAYOUT e device_realism ---
    CHECK(SLLayoutTimingFor(@"dae").analysisS == 8.0, @"tempi: tabella per layout");
    CHECK(EQ(G(G([s stateDictionary][@"defib"], @"config"), @"device_realism"), @NO), @"device_realism: spento di serie");
    id dd = nil;

    // --- 3. REGIA DAE ---
    s = NewState(); Cmd(s, @"set_defib_config", @{@"outcome_mode": @"auto"}, NULL);
    CHECK(!Cmd(s, @"set_defib_config", @{@"outcome_sequence": @[@"boh"]}, &err) && !Cmd(s, @"set_defib_config", @{@"outcome_sequence": @"stay"}, &err),
          @"sequenza: valori non validi rifiutati");
    CHECK(Cmd(s, @"set_defib_config", (@{@"outcome_sequence": @[@"stay", @"convert"]}), &err), @"sequenza: [stay, convert]");
    Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"manual", NULL); Cmd(s, @"defib_energy", @200, NULL); RhythmNow(s, @"vf", NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); Cmd(s, @"defib_shock", nil, NULL);
    CHECK(EQ([s snapshot].rhythm, @"vf") && INTV(G([s stateDictionary][@"defib"], @"outcome_sequence_index")) == 1, @"sequenza: 1a scarica resta FV");
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); Cmd(s, @"defib_shock", nil, NULL);
    PS(s, 7.0); CHECK(EQ([s snapshot].rhythm, @"sinus"), @"sequenza: 2a scarica converte");
    Cmd(s, @"set_defib_config", @{@"outcome_sequence": @[@"asystole"]}, NULL);
    RhythmNow(s, @"vf", NULL); Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); Cmd(s, @"defib_shock", nil, NULL);
    CHECK(EQ([s snapshot].rhythm, @"asystole"), @"sequenza: un ritmo come esito");
    Cmd(s, @"set_defib_config", @{@"outcome_sequence": @[]}, NULL);
    CHECK(!HAS(G([s stateDictionary][@"defib"], @"config"), @"outcome_sequence"), @"sequenza: lista vuota -> si torna a shocks_to_convert");
    RhythmNow(s, @"vf", NULL); Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); Cmd(s, @"defib_shock", nil, NULL);
    PS(s, 7.0); CHECK(EQ([s snapshot].rhythm, @"sinus"), @"senza sequenza: shocks_to_convert (1) come prima");
    // placche pediatriche
    s = NewState();
    CHECK(!Cmd(s, @"set_pads_type", @"boh", &err), @"placche: valore non valido rifiutato");
    Cmd(s, @"set_pads_type", @"pediatric", NULL); RhythmNow(s, @"vf", NULL); Cmd(s, @"defib_mode", @"aed", NULL);
    dd = [s stateDictionary][@"defib"];
    CHECK(EQ(G(dd, @"pads_type"), @"pediatric") && INTV(G(dd, @"aed_effective_energy_j")) == 50 && EQ(G(dd, @"message"), @"APPLICARE LE PIASTRE PEDIATRICHE") &&
          HASSTR([s snapshot].defib.voicePrompt, @"pediatriche"), @"placche pediatriche: energia 50 J e messaggi coerenti");
    Sensor(s, @"pads", YES); Tick(s, 9);
    CHECK([s snapshot].defib.chargedEnergy == 50, @"placche pediatriche: il DAE carica 50 J (%ld)", (long)[s snapshot].defib.chargedEnergy);
    Tick(s, 5); Cmd(s, @"defib_shock", nil, NULL); Cmd(s, @"set_cpr", @YES, NULL); Cmd(s, @"set_cpr_quality", @{@"depth": @"shallow"}, NULL); Tick(s, 12);
    CHECK(EQ([s snapshot].defib.message, @"RCP IN CORSO"), @"placche pediatriche: nessun consiglio correttivo sulla RCP");
    s = NewState(); Cmd(s, @"set_aed_child_mode", @YES, NULL);
    CHECK(BOOLV(G([s stateDictionary][@"defib"], @"aed_child_mode")) && INTV(G([s stateDictionary][@"defib"], @"aed_effective_energy_j")) == 50, @"modalità bambino: energia pediatrica");
    Cmd(s, @"set_defib_config", @{@"aed_ped_energy_j": @70}, NULL);
    CHECK(INTV(G([s stateDictionary][@"defib"], @"aed_effective_energy_j")) == 70 && [s snapshot].defib.energy == 150, @"energia pediatrica configurabile, energia adulto invariata");
    // cavo delle piastre
    s = NewState(); Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"manual", NULL);
    CHECK(BOOLV(G([s stateDictionary][@"defib"], @"pads_connected")) && EQ(G([s stateDictionary][@"defib"], @"pads_cable"), @"connected"), @"cavo: collegato di serie");
    Cmd(s, @"set_pads_cable", @"disconnected", NULL);
    dd = [s stateDictionary][@"defib"];
    CHECK(!BOOLV(G(dd, @"pads_connected")) && BOOLV(G(dd, @"pads_applied")) && BOOLV(G([s stateDictionary][@"sensors"], @"pads")) && EQ(G(dd, @"message"), @"COLLEGARE IL CAVO DELLE PIASTRE"),
          @"cavo staccato: piastre sul paziente ma il defibrillatore non le vede");
    CHECK(!Cmd(s, @"defib_charge", nil, &err), @"cavo staccato: carica rifiutata");
    RhythmNow(s, @"vf", NULL); Cmd(s, @"defib_mode", @"aed", NULL);
    CHECK([s snapshot].defib.aedPhase == SLAedPads && EQ([s snapshot].defib.voicePrompt, @"Collegare il cavo delle piastre."), @"cavo staccato in DAE: «Collegare il cavo»");
    Cmd(s, @"set_pads_cable", @"connected", NULL);
    CHECK([s snapshot].defib.aedPhase == SLAedAnalyzing && HasEvent(s, @"Cavo delle piastre collegato"), @"cavo collegato: il DAE analizza");
    // impedenza alta: lo shock non parte
    s = NewState(); Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"manual", NULL); RhythmNow(s, @"vf", NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Cmd(s, @"set_pads_contact", @"poor", NULL);
    CHECK(!Cmd(s, @"defib_shock", nil, &err) && [s snapshot].defib.shockCount == 0 && [s snapshot].defib.charge == SLChargeReady &&
          HASSTR([s snapshot].defib.message, @"IMPEDENZA ALTA"), @"impedenza alta: shock non erogato, la carica resta");
    Cmd(s, @"set_pads_contact", @"good", NULL);
    CHECK(Cmd(s, @"defib_shock", nil, &err) && [s snapshot].defib.shockCount == 1, @"contatto ripristinato: shock erogato");

    // --- 4. AVANZAMENTI AUTOMATICI ---
    s = NewState();
    CHECK(EQ(G(G([s stateDictionary][@"defib"], @"config"), @"auto_advance"), @NO) && ISNULL([s stateDictionary], @"auto_action"), @"auto_advance: spento di serie");
    CHECK(!Cmd(s, @"undo_auto_action", nil, &err), @"undo: niente da annullare");
    Cmd(s, @"set_defib_config", @{@"auto_advance": @YES}, NULL);
    Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"manual", NULL); RhythmNow(s, @"afib", NULL); Cmd(s, @"defib_energy", @100, NULL); Cmd(s, @"defib_sync", @YES, NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Cmd(s, @"defib_shock", nil, NULL); [s defibRWaveAt:gNow + 0.2];
    id aa = [s stateDictionary][@"auto_action"];
    CHECK(!BOOLV(G([s stateDictionary][@"defib"], @"outcome_pending")) && HASSTR(G(aa, @"text"), @"Cardioversione") && INTV(G(aa, @"remaining_s")) == 5 && PS(s, 2.5) && EQ([s snapshot].rhythm, @"sinus"),
          @"auto_advance: cardioversione efficace -> sinusale, con «Annulla» per 5 s");
    Tick(s, 2);
    CHECK(Cmd(s, @"undo_auto_action", nil, &err) && EQ([s snapshot].rhythm, @"afib") && BOOLV(G([s stateDictionary][@"defib"], @"outcome_pending")) &&
          ISNULL([s stateDictionary], @"auto_action"), @"undo: torna in FA e la decisione passa all'istruttore");
    Cmd(s, @"defib_outcome", @"stay", NULL); Cmd(s, @"defib_sync", @YES, NULL); Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Cmd(s, @"defib_shock", nil, NULL); [s defibRWaveAt:gNow + 0.2];
    Tick(s, 6);
    CHECK(ISNULL([s stateDictionary], @"auto_action") && !Cmd(s, @"undo_auto_action", nil, &err) && EQ([s snapshot].rhythm, @"sinus"), @"undo: dopo 5 s non si annulla più");

    // --- 5. CARDIOVERSIONE e PACING ---
    s = NewState();
    CHECK(EQ(G(G([s stateDictionary][@"defib"], @"config"), @"sync_off_after_shock"), @YES), @"sync_off_after_shock: vero di serie (come prima)");
    Cmd(s, @"set_defib_config", @{@"sync_off_after_shock": @NO}, NULL);
    CHECK(EQ(G(G([s stateDictionary][@"defib"], @"config"), @"sync_stays_on"), @YES), @"sync_off_after_shock = false -> sync_stays_on");
    Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"manual", NULL); Cmd(s, @"defib_sync", @YES, NULL);
    CHECK(BOOLV(G([s stateDictionary][@"defib"], @"sync_markers")), @"marker di sincronizzazione visibili (manuale, SYNC, sinusale)");
    RhythmNow(s, @"vf", NULL);
    CHECK(!BOOLV(G([s stateDictionary][@"defib"], @"sync_markers")), @"FV: nessun QRS, nessun marker");
    s = NewState(); Sensor(s, @"pads", YES); RhythmNow(s, @"asystole", NULL); Cmd(s, @"defib_mode", @"pacer", NULL);
    Cmd(s, @"defib_pacer", (@{@"rate": @70, @"output_ma": @100, @"demand": @NO, @"running": @YES}), NULL);
    CHECK([s snapshot].defib.paceCapture && [s snapshot].pulsePresent, @"pacing: cattura sopra soglia (di serie)");
    Cmd(s, @"set_defib_config", @{@"false_capture": @YES}, NULL);
    id pc = G([s stateDictionary][@"defib"], @"pacer");
    CHECK(!BOOLV(G(pc, @"capture")) && BOOLV(G(pc, @"false_capture")) && BOOLV(G(pc, @"active")) && ![s snapshot].pulsePresent, @"falsa cattura: spike ma nessuna cattura né polso");
    Cmd(s, @"set_defib_config", (@{@"false_capture": @NO, @"mechanical_capture": @NO}), NULL);
    pc = G([s stateDictionary][@"defib"], @"pacer");
    CHECK(BOOLV(G(pc, @"capture")) && !BOOLV(G(pc, @"mechanical_capture")) && ![s snapshot].pulsePresent, @"cattura elettrica senza cattura meccanica");

    // --- 7. ALLARMI TECNICI e AMBULANZA IN MOVIMENTO ---
    s = NewState();
    CHECK(!Cmd(s, @"set_technical_alarm", (@{@"kind": @"boh", @"on": @YES}), &err) && !Cmd(s, @"set_technical_alarm", @{@"kind": @"low_battery"}, &err),
          @"allarme tecnico: valori non validi rifiutati");
    Cmd(s, @"set_technical_alarm", (@{@"kind": @"ecg_leads_off", @"on": @YES}), NULL);
    NSDictionary *st = [s stateDictionary];
    CHECK(![s snapshot].ecgConnected && BOOLV(G(st[@"sensors"], @"ecg")) && ISNULL(st, @"displayed_heart_rate_bpm") &&
          EQ(G(AT(st[@"technical_alarms"], 0), @"kind"), @"ecg_leads_off") && EQ(G(AT(st[@"technical_alarms"], 0), @"text"), @"ECG ELETTRODI SCOLLEGATI"),
          @"elettrodi scollegati simulati: ECG assente sul monitor, sensore ancora collegato nello stato");
    CHECK([[AlarmManager evaluate:[s snapshot]].messages containsObject:@"ECG ELETTRODI SCOLLEGATI"], @"elettrodi scollegati simulati: allarme tecnico del monitor");
    Cmd(s, @"set_technical_alarm", (@{@"kind": @"ecg_leads_off", @"on": @NO}), NULL);
    CHECK([s snapshot].ecgConnected && [s snapshot].technicalAlarms.count == 0, @"allarme tecnico tolto: ECG di nuovo visibile");
    Cmd(s, @"set_technical_alarm", (@{@"kind": @"spo2_probe_off", @"on": @YES}), NULL);
    CHECK(![s snapshot].spo2Connected && ISNULL([s stateDictionary], @"spo2_displayed"), @"sonda SpO2 staccata simulata");
    Cmd(s, @"set_technical_alarm", (@{@"kind": @"nibp_cuff_error", @"on": @YES}), NULL);
    CHECK(EQ([s stateDictionary][@"nibp_status"], @"error") && EQ([s stateDictionary][@"nibp_error"], @"cuff"), @"errore bracciale simulato");
    RunNibp(s);
    CHECK(EQ([s stateDictionary][@"nibp_status"], @"error"), @"errore bracciale simulato: la misura non riesce");
    Cmd(s, @"set_technical_alarm", (@{@"kind": @"nibp_cuff_error", @"on": @NO}), NULL); RunNibp(s);
    CHECK(EQ([s stateDictionary][@"nibp_status"], @"complete"), @"errore bracciale tolto: la misura riesce");
    Cmd(s, @"set_technical_alarm", (@{@"kind": @"low_battery", @"on": @YES}), NULL);
    CHECK([[s snapshot].technicalAlarms containsObject:@"low_battery"], @"batteria scarica simulata");
    RhythmNow(s, @"vf", NULL);
    CHECK(!Cmd(s, @"set_patient_motion", @"light", &err) && Cmd(s, @"vehicle_motion", @YES, &err), @"ambulanza in movimento: vale anche senza polso");
    st = [s stateDictionary];
    CHECK(BOOLV(st[@"vehicle_motion"]) && EQ(st[@"patient_motion"], @"off") && [s snapshot].patientMotion == 1, @"ambulanza: artefatto come il movimento lieve");
    Cmd(s, @"vehicle_motion", @"off", NULL);
    CHECK(![s snapshot].vehicleMotion && [s snapshot].patientMotion == 0, @"ambulanza ferma");
    Reset(s);
    CHECK([s snapshot].technicalAlarms.count == 0 && ![s snapshot].vehicleMotion, @"reset: niente distrattori");

    // --- 8. ROBUSTEZZA: salvataggio e ripristino ---
    s = NewState(); Cmd(s, @"reset_clock", nil, NULL);
    Cmd(s, @"set_layout", @"extrah", NULL); Sensor(s, @"etco2", YES); Sensor(s, @"pads", YES); Sensor(s, @"art", YES);
    Cmd(s, @"set_alarm_limits", @{@"hr_low": @45}, NULL); Cmd(s, @"set_nibp_interval", @5, NULL); RunNibp(s);
    Cmd(s, @"set_defib_config", (@{@"outcome_sequence": @[@"stay", @"convert"], @"outcome_mode": @"auto"}), NULL);
    Cmd(s, @"defib_mode", @"manual", NULL); RhythmNow(s, @"vf", NULL); Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 20);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); Cmd(s, @"set_cpr", @NO, NULL); Tick(s, 2); Cmd(s, @"defib_shock", nil, NULL);
    Cmd(s, @"transition", (@{@"params": @{@"etco2_mmhg": @20}, @"duration_s": @60}), NULL);
    Cmd(s, @"run_chain", (@{@"name": @"fasi", @"steps": @[@{@"wait_s": @40, @"rhythm": @"asystole", @"label": @"peggiora"}]}), NULL);
    Cmd(s, @"set_technical_alarm", (@{@"kind": @"low_battery", @"on": @YES}), NULL); Cmd(s, @"set_pads_type", @"pediatric", NULL);
    Tick(s, 5);
    NSDictionary *saved = [s exportState];
    NSDictionary *back = JSONRoundTrip(saved);
    SimulationState *s2 = NewStateRaw(); s2.clock = ^NSTimeInterval { return gNow + 5000.0; };            // orologio diverso, come dopo un riavvio
    CHECK([s2 restoreState:back error:&err], @"ripristino: riuscito (%@)", err);
    NSArray *diff = Cmp([s stateDictionary], [s2 stateDictionary]);
    CHECK(diff.count == 0, @"ripristino: stato identico; differenze: %@", diff);
    CHECK(HasEvent(s2, @"Stato ripristinato"), @"ripristino: riga nel registro");
    Tick(s, 20); [s2 tickAtTime:gNow + 5000.0];
    // stesso tempo trascorso per i due: s ha fatto i tick a passi di 0,5 s, s2 un solo tick finale
    diff = Cmp([s stateDictionary], [s2 stateDictionary]);
    CHECK(diff.count == 0, @"ripristino: dopo 20 s i due pazienti evolvono uguali; differenze: %@", diff);
    Tick(s, 30); [s2 tickAtTime:gNow + 5000.0];
    Tick(s, 12); [s2 tickAtTime:gNow + 5000.0];          // ANDROID (transizioni ritmo 22/11): la FV si affina, poi asistolia
    CHECK(EQ([s2 snapshot].rhythm, @"asystole") && EQ([s snapshot].rhythm, @"asystole"), @"ripristino: la catena prosegue e scatta");
    // in pausa: resta in pausa
    Cmd(s, @"set_simulation_running", @NO, NULL);
    SimulationState *s3 = NewStateRaw(); [s3 restoreState:JSONRoundTrip([s exportState]) error:NULL];
    CHECK(![s3 snapshot].simulationRunning && [s3 snapshot].scenarioTime == [s snapshot].scenarioTime, @"ripristino: pausa e tempo di scenario");
    // dati rovinati: valori di ripiego, mai NaN o fuori range
    SimulationState *s4 = NewState();
    CHECK(![s4 restoreState:@{@"format": @99} error:&err] && ![s4 restoreState:@{@"format": @1} error:&err], @"ripristino: formato sbagliato rifiutato");
    NSDictionary *bad = @{@"format": @1, @"patient": @{@"hr": @(NAN), @"spo2": @"x", @"sys": @50, @"dia": @90, @"rhythm": @"boh",
                                                     @"ramps": @[@{@"key": @"spo2_percent", @"to": @500, @"dur": @(NAN)}]},
                          @"defib": @{@"mode": @9, @"energy": @11, @"config": @{@"aed_energy_j": @5000, @"outcome_sequence": @[@"x"]}}};
    CHECK([s4 restoreState:bad error:&err], @"ripristino: dati rovinati accettati con ripiego (%@)", err);
    SLSnapshot *sn4 = [s4 snapshot];
    CHECK(sn4.heartRate == 82 && sn4.spo2 == 98 && sn4.systolic == 50 && sn4.diastolic < 50 && EQ(sn4.rhythm, @"sinus") && sn4.transitions.count == 0 &&
          sn4.defib.mode == SLDefibPacer && sn4.defib.energy == 150 && INTV(G(G([s4 stateDictionary][@"defib"], @"config"), @"aed_energy_j")) == 150 &&
          !HAS(G([s4 stateDictionary][@"defib"], @"config"), @"outcome_sequence"),
          @"ripristino: ripieghi (FC %ld, SpO2 %ld, PA %ld/%ld, modo %ld)", (long)sn4.heartRate, (long)sn4.spo2, (long)sn4.systolic, (long)sn4.diastolic, (long)sn4.defib.mode);
    // NaN nei comandi
    CHECK(!Cmd(s4, @"patient_touch", @(NAN), &err) && !Cmd(s4, @"set_patient_motion", (@{@"level": @"light", @"duration_s": @(NAN)}), &err),
          @"NaN rifiutato (tocco, durata del movimento)");
    s4.muteDuration = NAN;
    CHECK(s4.muteDuration == 20.0, @"silenziamento: durata NaN -> 20 s");
    // scenario a fasi in corso
    SFScenarioStore *sc = [[SFScenarioStore alloc] initWithPath:nil state:s];
    NSString *sid = STR(G(AT([sc scenarios], 0), @"id"));
    [sc start:sid phase:0 error:NULL]; [sc next:NULL];
    NSDictionary *run = [sc exportRun];
    SFScenarioStore *sc2 = [[SFScenarioStore alloc] initWithPath:nil state:s];
    CHECK([sc2 restoreRun:JSONRoundTrip(run) error:&err] && INTV([sc2 runInfo][@"phase"]) == 1 && EQ([sc2 runInfo][@"id"], sid),
          @"ripristino: scenario a fasi in corso con la sua fase");
    CHECK((![sc2 restoreRun:@{@"active": @YES, @"id": @"nessuno"} error:&err] && !BOOLV([sc2 runInfo][@"active"])), @"ripristino: scenario sconosciuto");
}
