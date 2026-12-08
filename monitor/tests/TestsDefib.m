// Portato da core-tests/src/main/kotlin/it/simulafranz/coretests/TestsDefib.kt (cuore Android) — back-port 04/12/2026
// testDefib, testSpO2TempCrt, testMotion, testSites, testCrtAssess, testCuffError, testAnalisi2111. Le prime sei sostituiscono
// le funzioni omonime del vecchio tests/run-tests.m. testUpdates (solo iPad) è in TestsSoloIpad.m.
#import "Support.h"
#import "WaveformEngine.h"
#import "AlarmManager.h"
#import "SFLayoutCatalog.h"

void testDefib(void) {
    SimulationState *s = NewState();
    NSString *err = nil;
    SLDefibInfo *d = [s snapshot].defib;
    CHECK(d.mode == SLDefibOff && !d.padsConnected && d.energy == 150 && d.shockCount == 0, @"defib: stato iniziale spento");
    CHECK(!Cmd(s, @"defib_mode", @"boh", &err), @"defib_mode non valido rifiutato");

    CHECK(EQ(G(G([s stateDictionary][@"defib"], @"config"), @"outcome_mode"), @"instructor"), @"esito predefinito: decide l'istruttore dopo ogni scarica");
    Cmd(s, @"set_defib_config", @{@"outcome_mode": @"instructor"}, NULL);
    CHECK(!Cmd(s, @"set_defib_config", @{@"outcome_mode": @"boh"}, &err), @"outcome_mode non valido rifiutato");
    // decide l'istruttore: lo shock non cambia il ritmo finché non sceglie
    Cmd(s, @"defib_mode", @"manual", NULL); Sensor(s, @"pads", YES); RhythmNow(s, @"vf", NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Cmd(s, @"defib_shock", nil, NULL);
    id dd = [s stateDictionary][@"defib"];
    CHECK(EQ([s snapshot].rhythm, @"vf") && BOOLV(G(dd, @"outcome_pending")) && EQ(G(dd, @"outcome_from"), @"vf"),
          @"istruttore: dopo lo shock resta FV in attesa della decisione");
    CHECK(!Cmd(s, @"defib_outcome", @"boh", &err), @"defib_outcome non valido rifiutato");
    CHECK(Cmd(s, @"defib_outcome", @"stay", &err) && EQ([s snapshot].rhythm, @"vf") &&
          !BOOLV(G([s stateDictionary][@"defib"], @"outcome_pending")), @"istruttore: resta nel ritmo pre-shock");
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Cmd(s, @"defib_shock", nil, NULL);
    CHECK(Cmd(s, @"defib_outcome", @"sinus", &err) && PS(s, 7.0) && EQ([s snapshot].rhythm, @"sinus") && [s snapshot].pulsePresent,
          @"istruttore: torna in sinusale (ROSC)");
    // anche la scarica SINCRONIZZATA chiede l'esito, e lo stato dice che era sincronizzata e con quanti joule
    RhythmNow(s, @"afib", NULL); Cmd(s, @"defib_energy", @100, NULL); Cmd(s, @"defib_sync", @YES, NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Cmd(s, @"defib_shock", nil, NULL); [s defibRWaveAt:gNow + 0.2];
    dd = [s stateDictionary][@"defib"];
    CHECK(BOOLV(G(dd, @"outcome_pending")) && BOOLV(G(dd, @"outcome_sync")) && INTV(G(dd, @"outcome_energy_j")) == 100 &&
          EQ(G(dd, @"outcome_from"), @"afib") && EQ([s snapshot].rhythm, @"afib"),
          @"istruttore: cardioversione sincronizzata in attesa della decisione (FA, 100 J, SYNC)");
    CHECK(Cmd(s, @"defib_outcome", @"sinus", &err) && PS(s, 3.0) && EQ([s snapshot].rhythm, @"sinus"), @"istruttore: cardioversione → sinusale");
    Cmd(s, @"defib_sync", @NO, NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5);
    Cmd(s, @"defib_charge", nil, NULL);
    CHECK([s snapshot].defib.charge == SLChargeReady, @"CARICA da già carico: non ricomincia la carica");
    Cmd(s, @"defib_disarm", nil, NULL);
    Sensor(s, @"pads", NO); Sensor(s, @"ecg", YES);
    Cmd(s, @"defib_sync", @YES, NULL);
    CHECK(!Cmd(s, @"defib_charge", nil, &err), @"solo elettrodi ECG: il defibrillatore non ha le piastre");
    Cmd(s, @"defib_sync", @NO, NULL);
    Cmd(s, @"defib_mode", @"off", NULL);
    Reset(s);
    Cmd(s, @"set_defib_config", @{@"outcome_mode": @"auto"}, NULL);     // i test seguenti verificano le regole automatiche

    // --- MANUALE ---
    Cmd(s, @"defib_mode", @"manual", NULL);
    CHECK(!Cmd(s, @"defib_charge", nil, &err) && HASSTR([s snapshot].defib.message, @"PIASTRE"), @"carica senza piastre rifiutata");
    Sensor(s, @"pads", YES);
    CHECK(!Cmd(s, @"defib_energy", @"12", &err) && !Cmd(s, @"defib_energy", @11, &err), @"energia non selezionabile rifiutata");
    CHECK(Cmd(s, @"defib_energy", @200, &err) && [s snapshot].defib.energy == 200, @"energia 200 J");
    CHECK(!Cmd(s, @"defib_shock", nil, &err), @"shock senza carica rifiutato");
    Cmd(s, @"defib_charge", nil, NULL);
    CHECK([s snapshot].defib.charge == SLChargeCharging, @"carica in corso");
    Tick(s, 6);
    CHECK([s snapshot].defib.charge == SLChargeReady && [s snapshot].defib.chargedEnergy == 200, @"carica completa ~5 s");
    Cmd(s, @"defib_energy", @150, NULL);
    CHECK([s snapshot].defib.charge == SLChargeNone, @"cambio energia da carico: carica annullata");
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Tick(s, 61);
    CHECK([s snapshot].defib.charge == SLChargeNone, @"scarica interna dopo 60 s");

    // FV: shock asincrono 150 J -> conversione al ritmo configurato (sinusale) e ROSC
    RhythmNow(s, @"vf", NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5);
    CHECK(Cmd(s, @"defib_shock", nil, &err), @"shock erogato");
    PS(s, 7.0);                                                     // ANDROID (EF-04): pausa e primi complessi lenti
    SLSnapshot *sn = [s snapshot];
    CHECK(sn.defib.shockCount == 1 && sn.defib.lastShockEnergy == 150 && EQ(sn.rhythm, @"sinus") && sn.pulsePresent,
          @"FV + 150 J -> sinusale");
    // energia sotto la soglia: nessuna conversione
    RhythmNow(s, @"vf", NULL); Cmd(s, @"defib_energy", @50, NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 3); Cmd(s, @"defib_shock", nil, NULL);
    CHECK(EQ([s snapshot].rhythm, @"vf"), @"FV + 50 J (sotto soglia 120): resta FV");
    // servono 2 shock efficaci
    Cmd(s, @"set_defib_config", (@{@"shocks_to_convert": @2, @"post_shock_rhythm": @"pea"}), NULL);
    Cmd(s, @"defib_energy", @200, NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); Cmd(s, @"defib_shock", nil, NULL);
    CHECK(EQ([s snapshot].rhythm, @"vf"), @"1° shock efficace su 2: resta FV");
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); Cmd(s, @"defib_shock", nil, NULL);
    CHECK(EQ([s snapshot].rhythm, @"pea"), @"2° shock: ritmo post-shock configurato (PEA)");
    CHECK(!Cmd(s, @"set_defib_config", @{@"post_shock_rhythm": @"torsade"}, &err) && !Cmd(s, @"set_defib_config", @{@"boh": @1}, &err),
          @"config non valida rifiutata");
    Cmd(s, @"set_defib_config", (@{@"shocks_to_convert": @1, @"post_shock_rhythm": @"sinus"}), NULL);

    // R su T: shock NON sincronizzato su FA -> FV
    RhythmNow(s, @"afib", NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); Cmd(s, @"defib_shock", nil, NULL);
    CHECK(EQ([s snapshot].rhythm, @"vf"), @"FA + shock asincrono -> FV (R su T)");

    // Cardioversione sincronizzata: lo shock attende l'onda R
    RhythmNow(s, @"afib", NULL);
    CHECK(Cmd(s, @"defib_sync", @YES, &err) && [s snapshot].defib.sync, @"SYNC attivo");
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6);
    Cmd(s, @"defib_shock", nil, NULL);
    sn = [s snapshot];
    CHECK(sn.defib.syncPending && sn.defib.shockCount == 5 && EQ(sn.rhythm, @"afib"), @"SYNC: shock in attesa dell'onda R");
    [s defibRWaveAt:gNow - 1];
    CHECK([s snapshot].defib.syncPending, @"onda R precedente alla pressione ignorata");
    [s defibRWaveAt:gNow + 0.2];
    PS(s, 3.0); sn = [s snapshot];
    CHECK(!sn.defib.syncPending && sn.defib.shockCount == 6 && sn.defib.lastShockSynced && EQ(sn.rhythm, @"sinus"),
          @"SYNC: erogato sull'onda R, FA -> sinusale");
    CHECK(!sn.defib.sync, @"dopo lo shock il SYNC si disattiva (predefinito)");
    Cmd(s, @"set_defib_config", @{@"sync_stays_on": @YES}, NULL);
    RhythmNow(s, @"vt_pulse", NULL); Cmd(s, @"defib_sync", @YES, NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); Cmd(s, @"defib_shock", nil, NULL); [s defibRWaveAt:gNow + 0.1];
    PS(s, 3.0); sn = [s snapshot];
    CHECK(EQ(sn.rhythm, @"sinus") && sn.defib.sync, @"TV con polso: cardioversione e SYNC che resta attivo");
    Cmd(s, @"defib_sync", @NO, NULL);
    // piastre staccate da carico: disarmo
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6);
    Sensor(s, @"pads", NO);
    CHECK([s snapshot].defib.charge == SLChargeNone, @"piastre staccate: carica annullata");

    // --- DAE ---
    Reset(s);
    RhythmNow(s, @"vf", NULL);
    Cmd(s, @"defib_mode", @"aed", NULL);
    d = [s snapshot].defib;
    CHECK(d.aedPhase == SLAedPads && HASSTR(d.voicePrompt, @"piastre"), @"DAE: chiede le piastre");
    NSUInteger seq = d.promptSeq;
    CHECK(!Cmd(s, @"defib_energy", @200, &err), @"DAE: energia non modificabile");
    Sensor(s, @"pads", YES);
    d = [s snapshot].defib;
    CHECK(d.aedPhase == SLAedAnalyzing && d.promptSeq > seq, @"DAE: piastre -> analisi con voce");
    Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 10);
    CHECK([s snapshot].defib.aedPhase == SLAedAnalyzing && HASSTR([s snapshot].defib.message, @"MOVIMENTO"), @"DAE: RCP durante l'analisi = movimento");
    Cmd(s, @"set_cpr", @NO, NULL); Tick(s, 8.5);
    d = [s snapshot].defib;
    CHECK(d.aedShockAdvised && (d.aedPhase == SLAedCharging || d.aedPhase == SLAedReady), @"DAE: FV -> shock consigliato");
    Tick(s, 5);
    CHECK([s snapshot].defib.aedPhase == SLAedReady && [s snapshot].defib.charge == SLChargeReady, @"DAE: carico, premere shock");
    Cmd(s, @"defib_shock", nil, NULL);
    PS(s, 7.0); sn = [s snapshot];
    CHECK(sn.defib.aedPhase == SLAedCPR && sn.defib.shockCount == 1 && sn.defib.lastShockEnergy == 150 && EQ(sn.rhythm, @"sinus"),
          @"DAE: shock 150 J, conversione, RCP");
    RhythmNow(s, @"asystole", NULL);
    Tick(s, 114);                                              // ANDROID (EF-04): 7 s già passati nel preludio dopo la scarica
    CHECK([s snapshot].defib.aedPhase == SLAedAnalyzing, @"DAE: dopo 2 min di RCP nuova analisi");
    Tick(s, 9);
    d = [s snapshot].defib;
    CHECK(!d.aedShockAdvised && d.aedPhase == SLAedCPR, @"DAE: asistolia -> shock non consigliato");
    Cmd(s, @"defib_analyze", nil, NULL);
    CHECK([s snapshot].defib.aedPhase == SLAedAnalyzing, @"DAE: ANALIZZA manuale");
    RhythmNow(s, @"vf", NULL); Tick(s, 9); Tick(s, 5); Tick(s, 61);
    CHECK([s snapshot].defib.aedPhase == SLAedCPR && [s snapshot].defib.shockCount == 1, @"DAE: shock non premuto -> scarica interna e RCP");
    RhythmNow(s, @"vt_pulse", NULL); Cmd(s, @"set_heart_rate", @180, NULL); Cmd(s, @"defib_analyze", nil, NULL); Tick(s, 9);
    CHECK([s snapshot].defib.aedShockAdvised, @"DAE: TV rapida (>=150) consigliata anche con polso");

    // --- PACER ---
    Reset(s);
    RhythmNow(s, @"sinus_bradycardia", NULL);       // FC 45
    Cmd(s, @"defib_mode", @"pacer", NULL);
    CHECK(!Cmd(s, @"defib_pacer", @{@"running": @YES}, &err), @"pacing senza piastre rifiutato");
    Sensor(s, @"pads", YES);
    CHECK(!Cmd(s, @"defib_pacer", @{@"rate": @250}, &err), @"frequenza fuori range rifiutata");
    Cmd(s, @"defib_pacer", (@{@"rate": @70, @"output_ma": @40, @"running": @YES}), NULL);
    d = [s snapshot].defib;
    CHECK(d.paceRunning && d.paceActive && !d.paceCapture && [s snapshot].displayedHeartRate == 45, @"40 mA sotto soglia (70): spike senza cattura");
    Cmd(s, @"defib_pacer", @{@"output_ma": @80}, NULL);
    sn = [s snapshot];
    CHECK(sn.defib.paceCapture && sn.defib.paceMechanical && sn.displayedHeartRate == 70 && sn.pulseRate == 70, @"80 mA: cattura elettrica e meccanica a 70");
    Cmd(s, @"defib_pacer", @{@"rate": @40}, NULL);
    CHECK(![s snapshot].defib.paceActive, @"demand: inibito con ritmo proprio (45) >= frequenza (40)");
    Cmd(s, @"defib_pacer", @{@"demand": @NO}, NULL);
    d = [s snapshot].defib;
    CHECK(d.paceActive && !d.paceCapture, @"fisso: spike anche con ritmo proprio, ma senza cattura");
    Cmd(s, @"defib_pacer", (@{@"rate": @70, @"demand": @YES}), NULL);
    RhythmNow(s, @"asystole", NULL);
    sn = [s snapshot];
    CHECK(sn.defib.paceCapture && sn.defib.paceMechanical && sn.pulsePresent, @"asistolia: cattura meccanica (predefinita) genera polso");
    Cmd(s, @"set_defib_config", @{@"mechanical_capture": @NO}, NULL);
    sn = [s snapshot];
    CHECK(sn.defib.paceCapture && !sn.defib.paceMechanical && !sn.pulsePresent, @"istruttore: solo cattura elettrica, nessun polso");
    RhythmNow(s, @"sinus_bradycardia", NULL);
    CHECK(![s snapshot].pulsePresent, @"bradicardia stimolata senza cattura meccanica: niente polso");
    Cmd(s, @"set_defib_config", @{@"mechanical_capture": @YES}, NULL); RhythmNow(s, @"asystole", NULL);
    CHECK(![[AlarmManager evaluate:sn].messages containsObject:@"ASISTOLIA"], @"asistolia stimolata: niente allarme asistolia");
    Cmd(s, @"set_defib_config", @{@"capture_possible": @NO}, NULL);
    CHECK(![s snapshot].defib.paceCapture, @"istruttore: cattura impossibile");
    Cmd(s, @"set_defib_config", @{@"capture_possible": @YES}, NULL);
    // PAUSE: 25% della frequenza impostata (ritmo proprio visibile)
    RhythmNow(s, @"sinus_bradycardia", NULL); Cmd(s, @"set_heart_rate", @40, NULL);
    Cmd(s, @"defib_pacer", (@{@"rate": @80, @"paused": @YES}), NULL);
    d = [s snapshot].defib;
    CHECK(d.pacePaused && d.paceRate == 20 && d.paceSetRate == 80 && !d.paceActive, @"PAUSE: 25%% (20 ppm), demand inibito dal ritmo proprio");
    Cmd(s, @"defib_pacer", @{@"paused": @NO}, NULL);
    CHECK([s snapshot].defib.paceRate == 80 && [s snapshot].defib.paceActive, @"PAUSE rilasciato: 80 ppm");
    CHECK(Cmd(s, @"defib_energy", @4, &err), @"energia 4 J accettata");
    Cmd(s, @"defib_mode", @"pacer", NULL);
    Cmd(s, @"set_layout", @"generic_icu", NULL); Cmd(s, @"set_heart_rate", @45, NULL); Cmd(s, @"defib_pacer", @{@"rate": @70}, NULL);
    Sensor(s, @"pads", NO);
    CHECK(![s snapshot].defib.paceRunning, @"piastre staccate: pacing interrotto");

    // forme d'onda: spike e battiti stimolati
    RhythmNow(s, @"sinus_bradycardia", NULL); Sensor(s, @"pads", YES);
    Cmd(s, @"defib_pacer", (@{@"rate": @80, @"output_ma": @90, @"running": @YES}), NULL);
    WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:7];
    [e updateWithSnapshot:[s snapshot]];
    int spikes = 0, beats = 0; double lastB = -1;
    for (double t = 0; t < 6.0; t += 0.004) {
        [e ecgAt:t lead:SLLeadII];
        if ([e markersFrom:t to:t + 0.004 sync:NO] & SLMarkerPace) spikes++;
        double b = [e lastBeatAtOrBefore:t]; if (b > lastB) { lastB = b; beats++; }
    }
    CHECK(spikes >= 7 && spikes <= 9 && beats >= 7 && beats <= 9, @"pacing 80/min: ~8 spike e ~8 battiti in 6 s (spike %d, battiti %d)", spikes, beats);
    CHECK([e ecgAt:6.1 lead:SLLeadPads] != 0.0 || [e ecgAt:6.2 lead:SLLeadPads] != 0.0, @"derivazione piastre attiva");

    // reset: config dell'istruttore conservata, stato del defibrillatore azzerato
    Cmd(s, @"set_defib_config", @{@"capture_threshold_ma": @55}, NULL);
    Reset(s);
    NSDictionary *st = [s stateDictionary];
    CHECK(EQ(G(st[@"defib"], @"mode"), @"off") && INTV(G(G(st[@"defib"], @"config"), @"capture_threshold_ma")) == 55 &&
          !BOOLV(G(st[@"sensors"], @"pads")), @"reset: defib spento, config conservata");
}

void testSpO2TempCrt(void) {
    SimulationState *s = NewStateRaw();
    NSString *err = nil;
    CHECK(Cmd(s, @"set_spo2_delay", @10, &err) && !Cmd(s, @"set_spo2_delay", @500, &err), @"ritardo SpO2 0..120 s");
    Sensor(s, @"ecg", YES); Sensor(s, @"spo2", YES);
    SLSnapshot *sn = [s snapshot];
    CHECK(sn.spo2Searching && sn.spo2Acquiring && !sn.spo2Displayable, @"sonda appena messa: ricerca, valore nascosto");
    Tick(s, 5.5);
    sn = [s snapshot];
    CHECK(!sn.spo2Searching && sn.spo2Acquiring && !sn.spo2Displayable, @"metà ritardo: onda presente, valore ancora nascosto");
    Tick(s, 5);
    CHECK([s snapshot].spo2Displayable, @"dopo 10 s il valore compare");
    Sensor(s, @"spo2", NO); Sensor(s, @"spo2", YES);
    CHECK([s snapshot].spo2Acquiring, @"ricollegando la sonda il ritardo riparte");
    Cmd(s, @"set_spo2_delay", @0, NULL); Sensor(s, @"spo2", NO); Sensor(s, @"spo2", YES);
    CHECK([s snapshot].spo2Displayable, @"ritardo 0: valore subito");
    CHECK(Cmd(s, @"set_spo2_low_perfusion", @YES, &err) && [s snapshot].lowPerfusion && BOOLV([s stateDictionary][@"spo2_low_perfusion"]),
          @"flag bassa perfusione con PA normale");
    Cmd(s, @"set_spo2_low_perfusion", @NO, NULL);
    CHECK(![s snapshot].lowPerfusion, @"flag bassa perfusione disattivato");

    CHECK(Cmd(s, @"set_temperature", @38.6, &err) && [s snapshot].temperatureTenths == 386, @"temperatura 38.6");
    CHECK(!Cmd(s, @"set_temperature", @50, &err) && !Cmd(s, @"set_temperature", @YES, &err), @"temperatura fuori range rifiutata");
    CHECK(ISNULL([s stateDictionary], @"temperature_displayed"), @"temperatura nascosta senza sonda");
    Sensor(s, @"temp", YES);
    CHECK(fabs(DBLV([s stateDictionary][@"temperature_displayed"]) - 38.6) < 0.01, @"temperatura mostrata con la sonda");
    Sensor(s, @"pads", YES);
    CHECK(BOOLV(G([s stateDictionary][@"sensors"], @"temp")) && BOOLV(G([s stateDictionary][@"sensors"], @"pads")), @"stato API: sensori temp e pads");
    CHECK(Cmd(s, @"set_crt", @3.5, &err) && [s snapshot].crtTenths == 35 && !Cmd(s, @"set_crt", @0, &err), @"refill capillare 0.5..10 s");
    CHECK(Cmd(s, @"set_crt_enabled", @NO, &err) && ![s snapshot].crtEnabled, @"refill disattivabile");
    // NIBP: seconda misura senza bracciale -> errore "cuff" e il valore precedente sparisce
    Sensor(s, @"nibp", YES); RhythmNow(s, @"sinus", NULL); RunNibp(s);
    CHECK([s snapshot].nibpLastSystolic > 0, @"prima misura NIBP valida");
    Sensor(s, @"nibp", NO); RunNibp(s);
    CHECK(EQ([s snapshot].nibpError, @"cuff") && [s snapshot].nibpLastSystolic < 0, @"bracciale tolto: errore perdite e valore precedente cancellato");
    CHECK(Cmd(s, @"mute_alarms", @120, &err) && [s snapshot].alarmsMuted && [s snapshot].alarmsMutedRemaining == 120, @"silenzio di 120 s");
    CHECK(!Cmd(s, @"mute_alarms", @2000, &err), @"silenzio oltre 15 min rifiutato");
    Cmd(s, @"mute_alarms", @NO, NULL);
    // layout originali (versione pubblica) per primi nel catalogo, con i loro nomi
    NSArray<NSDictionary *> *cat = [SimulationState layoutCatalog];
    CHECK(cat.count >= 3 && EQ(cat[0][@"id"], @"generic_icu") && EQ(cat[0][@"name"], @"ICU")
          && EQ(cat[1][@"id"], @"extrah") && EQ(cat[1][@"name"], @"extraH")
          && EQ(cat[2][@"id"], @"dae") && EQ(cat[2][@"name"], @"DAE"), @"catalogo dei layout: ICU, extraH, DAE per primi");
    CHECK(EQ([s stateDictionary][@"layouts"], cat) && [SimulationState supportedLayouts].count == cat.count, @"catalogo nello stato, elenco degli id coerente");
    // ANDROID (categorie dei layout 22/11): ogni voce ha categoria e tipo; prima «Default», poi «Personalizzati», per tipo
    BOOL allCat = YES; NSMutableArray *defIds = [NSMutableArray array]; NSInteger lastDef = -1, firstCus = -1;
    NSArray *kOrd = @[@"icu", @"ward", @"defib", @"aed"]; NSMutableArray<NSNumber *> *cusK = [NSMutableArray array]; NSMutableSet *ids = [NSMutableSet set];
    for (NSUInteger i = 0; i < cat.count; i++) {
        NSDictionary *it = cat[i];
        if (!((EQ(it[@"category"], @"default") || EQ(it[@"category"], @"custom")) && it[@"kind"] != nil)) allCat = NO;
        if (EQ(it[@"category"], @"default")) { [defIds addObject:it[@"id"] ?: @""]; lastDef = (NSInteger)i; }
        if (EQ(it[@"category"], @"custom")) {
            if (firstCus < 0) firstCus = (NSInteger)i;
            NSUInteger k = [kOrd indexOfObject:it[@"kind"] ?: @""]; [cusK addObject:@(k == NSNotFound ? 9 : (NSInteger)k)];
        }
        if (it[@"id"]) [ids addObject:it[@"id"]];
    }
    CHECK(allCat, @"catalogo: ogni layout ha categoria e tipo");
    CHECK(([defIds isEqualToArray:@[@"generic_icu", @"extrah", @"dae"]]), @"categoria Default: ICU, extraH, DAE");
    CHECK(lastDef < (firstCus >= 0 ? firstCus : (NSInteger)cat.count), @"Default prima di Personalizzati");
    CHECK([cusK isEqualToArray:[cusK sortedArrayUsingSelector:@selector(compare:)]], @"Personalizzati ordinati per tipo (terapia intensiva, reparto, defibrillatore, DAE)");
    CHECK(ids.count == cat.count, @"catalogo senza id doppi");
    // ANDROID (DAE alcuni dispositivi/alcuni dispositivi 22/11): ogni layout di tipo «aed» del catalogo è un DAE dedicato (spento all'arrivo)
    CHECK(SFLayoutIsAed(@"dae") && !SFLayoutIsAed(@"extrah") && !SFLayoutIsAed(nil), @"SFLayoutIsAed: dae sì, extrah no");
    for (NSDictionary *it in cat) {
        if (!EQ(it[@"kind"], @"aed")) continue;
        NSString *a = it[@"id"];
        SimulationState *t = NewState(); Cmd(t, @"set_layout", @"extrah", NULL); Cmd(t, @"defib_mode", @"aed", NULL);
        CHECK(Cmd(t, @"set_layout", a, &err) && [t snapshot].defib.mode == SLDefibOff && !t.devicePowered, @"DAE %@: arriva spento", a);
    }
    CHECK(Cmd(s, @"set_layout", @"extrah", &err) && EQ([s snapshot].layout, @"extrah"), @"layout extrah");
    CHECK(Cmd(s, @"set_layout", @"dae", &err) && EQ([s snapshot].layout, @"dae"), @"layout dae");
    CHECK(!Cmd(s, @"set_layout", @"boh", &err) && HASSTR(err, @"extrah") && HASSTR(err, @"dae"), @"layout sconosciuto: l'errore elenca quelli disponibili");
    // extraH: il defibrillatore usa anche gli elettrodi ECG del dispositivo, e nessuna regola aggiuntiva
    Cmd(s, @"set_layout", @"extrah", NULL);
    CHECK(!Cmd(s, @"set_layout", @"boh", &err) && Cmd(s, @"set_layout", @"extrah", &err) && EQ([s snapshot].layout, @"extrah"), @"layout valido / non valido");
    CHECK(Cmd(s, @"defib_event", nil, &err) && EQ(G([s snapshot].defib.events.lastObject, @"text"), @"Evento marcato"), @"tasto EVENT nel registro");
    Reset(s);
    CHECK([s snapshot].temperatureTenths == 368 && [s snapshot].crtTenths == 20 && ![s snapshot].tempConnected, @"reset: 36.8 °C, refill 2 s, sonda staccata");
    CHECK(![s snapshot].crtEnabled && EQ([s snapshot].layout, @"extrah"), @"reset: refill e layout sono impostazioni del monitor, restano");
}

void testMotion(void) {
    NSString *err = nil;
    SimulationState *s = NewState();
    CHECK(!Cmd(s, @"set_patient_motion", @"jump", &err), @"movimento: livello non valido rifiutato");
    CHECK(!Cmd(s, @"set_patient_motion", (@{@"level": @"light", @"duration_s": @500}), &err), @"movimento: durata fuori range rifiutata");
    CHECK(Cmd(s, @"set_patient_motion", @"strong", &err) && [s snapshot].patientMotion == 2, @"movimento marcato continuo");
    CHECK(EQ([s stateDictionary][@"patient_motion"], @"strong"), @"stato JSON: patient_motion");
    CHECK([s snapshot].lowPerfusion, @"movimento marcato: SpO2 incerta ('?')");
    // ECG con artefatto: la differenza fra con e senza movimento deve essere ampia
    WaveformEngine *e1 = [[WaveformEngine alloc] initWithSeed:7], *e2 = [[WaveformEngine alloc] initWithSeed:7];
    [e1 updateWithSnapshot:[s snapshot]];
    Cmd(s, @"set_patient_motion", @"off", NULL);
    [e2 updateWithSnapshot:[s snapshot]];
    double maxd = 0; for (int i = 0; i < 500; i++) { double t = 10 + i * 0.01; maxd = MAX(maxd, fabs([e1 ecgAt:t lead:SLLeadII] - [e2 ecgAt:t lead:SLLeadII])); }
    CHECK(maxd > 0.5, @"movimento: artefatto visibile sull'ECG");
    // a tempo: si ferma da solo
    Cmd(s, @"set_patient_motion", (@{@"level": @"light", @"duration_s": @5}), NULL);
    CHECK([s snapshot].patientMotion == 1 && [s snapshot].patientMotionRemaining == 5, @"movimento lieve per 5 s");
    gNow += 6; [s tickAtTime:gNow];
    CHECK([s snapshot].patientMotion == 0, @"movimento a tempo: finisce da solo");
    // NIBP: movimenti marcati durante la misura -> misura non riuscita
    [s startNibpMeasurementError:NULL];
    Cmd(s, @"set_patient_motion", (@{@"level": @"strong", @"duration_s": @3}), NULL);
    gNow += 60; [s tickAtTime:gNow];
    CHECK([s snapshot].nibpStatus == SLNibpError && EQ([s snapshot].nibpError, @"motion"), @"NIBP: movimento marcato = misura non riuscita");
    RunNibp(s);
    CHECK([s snapshot].nibpStatus == SLNibpComplete, @"NIBP: paziente fermo = misura riuscita");
    // senza polso il paziente non si muove: movimenti rifiutati e quelli in corso si fermano
    Cmd(s, @"set_patient_motion", @"strong", NULL);
    RhythmNow(s, @"vf", NULL); gNow += 0.5; [s tickAtTime:gNow];
    CHECK([s snapshot].patientMotion == 0, @"movimento: si ferma quando il polso scompare");
    CHECK(!Cmd(s, @"set_patient_motion", @"light", &err) && HASSTR(err, @"pulse"), @"movimento: rifiutato in FV (senza polso)");
    CHECK(Cmd(s, @"set_patient_motion", @"off", &err), @"movimento: 'off' sempre accettato");
    CHECK(!Cmd(s, @"patient_touch", @30, &err) && Cmd(s, @"patient_touch", nil, &err) && [s snapshot].operatorTouch, @"tocco operatore: con qualsiasi ritmo (3 s)");
    WaveformEngine *e3 = [[WaveformEngine alloc] initWithSeed:7]; Sensor(s, @"pads", YES); [e3 updateWithSnapshot:[s snapshot]];
    gNow += 3.5; [s tickAtTime:gNow];
    CHECK(![s snapshot].operatorTouch, @"tocco operatore: finisce da solo");
    WaveformEngine *e4 = [[WaveformEngine alloc] initWithSeed:7]; [e4 updateWithSnapshot:[s snapshot]];
    maxd = 0; for (int i = 0; i < 300; i++) { double t = 20 + i * 0.01; maxd = MAX(maxd, fabs([e3 ecgAt:t lead:SLLeadPads] - [e4 ecgAt:t lead:SLLeadPads])); }
    CHECK(maxd > 0.8, @"tocco operatore: artefatto sulle piastre");
    Sensor(s, @"pads", NO);
    // DAE: il tocco interrompe l'analisi, che riparte da capo quando nessuno tocca il paziente
    Cmd(s, @"defib_mode", @"aed", NULL); Sensor(s, @"pads", YES);
    Tick(s, 7);      // ANDROID (25/11): prima l'invito «Analisi in corso. Non toccare il paziente», il movimento si controlla dopo
    Cmd(s, @"patient_touch", @10, NULL); Tick(s, 1);
    SLDefibInfo *d = [s snapshot].defib;
    CHECK(d.aedPhase == SLAedAnalyzing && HASSTR(d.message, @"FERMARE IL MOVIMENTO") && HASSTR(d.voicePrompt, @"Fermare il movimento"), @"DAE: movimento = analisi interrotta, non toccare il paziente");
    NSUInteger seq = d.promptSeq;
    Tick(s, 7);
    CHECK([s snapshot].defib.promptSeq > seq && [s snapshot].defib.aedPhase == SLAedAnalyzing, @"DAE: il messaggio si ripete finché il movimento continua");
    Tick(s, 2.5);
    d = [s snapshot].defib;
    CHECK(d.aedPhase == SLAedAnalyzing && HASSTR(d.voicePrompt, @"Analisi del ritmo"), @"DAE: paziente fermo = analisi riprende");
    Tick(s, 5);
    CHECK([s snapshot].defib.aedPhase == SLAedAnalyzing, @"DAE: l'analisi riparte da capo (non ancora finita)");
    Tick(s, 6);
    CHECK([s snapshot].defib.aedPhase == SLAedCharging || [s snapshot].defib.aedPhase == SLAedReady, @"DAE: analisi completata dopo il movimento");
    // ANDROID (A8): piastre con contatto scarso: il DAE non analizza e chiede di controllarle; sistemate, l'analisi riparte
    Sensor(s, @"pads", NO); RhythmNow(s, @"vf", NULL); Sensor(s, @"pads", YES);
    CHECK(!Cmd(s, @"set_pads_contact", @"boh", NULL), @"contatto piastre: valore non valido rifiutato");
    Cmd(s, @"set_pads_contact", @"poor", NULL); Tick(s, 1);
    d = [s snapshot].defib;
    CHECK(d.aedPhase == SLAedAnalyzing && HASSTR(d.message, @"CONTROLLARE LE PIASTRE") && HASSTR(d.voicePrompt, @"Controllare le piastre"), @"DAE: contatto scarso = controllare le piastre");
    Tick(s, 12);
    CHECK([s snapshot].defib.aedPhase == SLAedAnalyzing, @"DAE: con contatto scarso l'analisi non finisce mai");
    Cmd(s, @"set_pads_contact", @"good", NULL); Tick(s, 11);
    CHECK([s snapshot].defib.aedPhase == SLAedCharging || [s snapshot].defib.aedPhase == SLAedReady, @"DAE: contatto ripristinato = analisi completata");
    Cmd(s, @"set_pads_contact", @"poor", NULL); Sensor(s, @"pads", NO); Sensor(s, @"pads", YES);
    CHECK(!HASSTR([s snapshot].defib.message, @"CONTROLLARE LE PIASTRE"), @"piastre riapplicate = contatto di nuovo buono");
    // ANDROID (21/11): RCP ripresa durante la carica = carica annullata, «Movimento rilevato», nuova analisi a RCP ferma
    [s resetScenario];
    Cmd(s, @"defib_mode", @"aed", NULL); RhythmNow(s, @"vf", NULL); Sensor(s, @"pads", YES);
    Tick(s, 11);
    CHECK([s snapshot].defib.aedPhase == SLAedCharging || [s snapshot].defib.aedPhase == SLAedReady, @"DAE: FV → carica");
    Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 0.2);
    d = [s snapshot].defib;
    CHECK(d.aedPhase == SLAedAnalyzing && d.charge == SLChargeNone && HASSTR(d.message, @"MOVIMENTO") && HASSTR(d.voicePrompt, @"Movimento rilevato"), @"RCP durante la carica: carica annullata, movimento rilevato");
    Cmd(s, @"set_cpr", @NO, NULL); Tick(s, 12);
    CHECK([s snapshot].defib.aedPhase == SLAedCharging || [s snapshot].defib.aedPhase == SLAedReady, @"RCP ferma: nuova analisi e nuova carica");
    // tocco del paziente durante la carica: stessa interruzione; in manuale invece nessun effetto
    Tick(s, 0.5);
    if ([s snapshot].defib.aedPhase == SLAedCharging) {
        Cmd(s, @"patient_touch", @3, NULL); Tick(s, 0.2);
        CHECK([s snapshot].defib.aedPhase == SLAedAnalyzing && [s snapshot].defib.charge == SLChargeNone && HASSTR([s snapshot].defib.voicePrompt, @"Fermare il movimento"), @"tocco durante la carica: carica annullata");
    }
    [s resetScenario];
    Cmd(s, @"defib_mode", @"manual", NULL); Sensor(s, @"pads", YES); RhythmNow(s, @"vf", NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 0.5); Cmd(s, @"patient_touch", @3, NULL); Tick(s, 0.5);
    CHECK([s snapshot].defib.charge != SLChargeNone && !HASSTR([s snapshot].defib.message, @"MOVIMENTO"), @"manuale: il tocco durante la carica non cambia nulla");
    // ANDROID (21/11): qualità della RCP scelta dall'istruttore → feedback del DAE durante la RCP
    [s resetScenario];
    Cmd(s, @"defib_mode", @"aed", NULL); RhythmNow(s, @"asystole", NULL); Sensor(s, @"pads", YES);
    Tick(s, 12);
    CHECK([s snapshot].defib.aedPhase == SLAedCPR, @"DAE: asistolia → RCP");
    CHECK(!Cmd(s, @"set_cpr_quality", @{@"rate": @"boh"}, NULL), @"qualità RCP: valore non valido rifiutato");
    Cmd(s, @"set_cpr", @YES, NULL); Cmd(s, @"set_cpr_quality", @{@"depth": @"shallow"}, NULL); Tick(s, 1);
    d = [s snapshot].defib;
    CHECK(EQ(d.message, @"SPINGERE PIÙ FORTE") && HASSTR(d.voicePrompt, @"più forte") && EQ([s snapshot].cprDepthQuality, @"shallow"), @"RCP superficiale: spingere più forte");
    Cmd(s, @"set_cpr_quality", (@{@"depth": @"ok", @"rate": @"fast"}), NULL); Tick(s, 1);
    CHECK(EQ([s snapshot].defib.message, @"SPINGERE PIÙ LENTAMENTE"), @"RCP veloce: più lentamente");
    Cmd(s, @"set_cpr_quality", @{@"rate": @"ok"}, NULL); Tick(s, 1);
    CHECK(EQ([s snapshot].defib.message, @"RCP IN CORSO") && HASSTR([s snapshot].defib.voicePrompt, @"efficaci"), @"RCP corretta: compressioni efficaci");
    [s resetScenario];
    CHECK([s snapshot].patientMotion == 0, @"reset: paziente fermo");
    CHECK(EQ([s snapshot].cprRateQuality, @"ok") && EQ([s snapshot].cprDepthQuality, @"ok"), @"reset: RCP di nuovo corretta");
}

void testSites(void) {
    SimulationState *s = NewStateRaw(); NSString *err = nil;
    CHECK(Cmd(s, @"set_sensor", (@{@"sensor": @"nibp", @"connected": @YES, @"site": @"upper_arm_r"}), &err), @"set_sensor con posizione");
    CHECK(EQ([s snapshot].sensorSites[@"nibp"], @"upper_arm_r"), @"posizione del bracciale salvata");
    CHECK(!Cmd(s, @"set_sensor", (@{@"sensor": @"spo2", @"connected": @YES, @"site": @"Dito Destro!"}), &err), @"posizione non valida rifiutata");
    CHECK(Cmd(s, @"set_sensor", (@{@"sensor": @"spo2", @"connected": @YES, @"site": @"finger_r2"}), &err), @"SpO2 al dito destro");
    CHECK([s snapshot].spo2SignalValid && ![s snapshot].spo2CuffOccluded, @"bracciale fermo: SpO2 regolare");
    [s startNibpMeasurementError:NULL];
    SLSnapshot *sn = [s snapshot];
    CHECK(sn.spo2CuffOccluded && !sn.spo2SignalValid && sn.spo2SignalSetting, @"NIBP sullo stesso braccio: SpO2 occlusa durante la misura");
    NSDictionary *j = [s stateDictionary];
    CHECK(BOOLV(j[@"spo2_cuff_occluded"]) && BOOLV(j[@"spo2_signal_valid"]) && EQ(G(j[@"sensor_sites"], @"spo2"), @"finger_r2"), @"JSON: posizioni e occlusione");
    Cmd(s, @"set_sensor", (@{@"sensor": @"spo2", @"connected": @NO}), NULL);
    Cmd(s, @"set_sensor", (@{@"sensor": @"spo2", @"connected": @YES, @"site": @"finger_l4"}), NULL);
    CHECK(![s snapshot].spo2CuffOccluded, @"SpO2 sul braccio opposto: nessuna occlusione");
    Cmd(s, @"set_sensor", (@{@"sensor": @"nibp", @"connected": @NO}), NULL);
    CHECK([s snapshot].sensorSites[@"nibp"] == nil, @"scollegato: posizione rimossa");
    [s resetScenario];
    CHECK([s snapshot].sensorSites.count == 0, @"reset: nessuna posizione");
    // senza lato indicato (Pocket, stati, scenari) vale quello di serie che mostrano le regie: bracciale a destra
    Cmd(s, @"set_sensor", (@{@"sensor": @"nibp", @"connected": @YES}), NULL);
    Cmd(s, @"set_sensor", (@{@"sensor": @"spo2", @"connected": @YES, @"site": @"finger_r2"}), NULL);
    CHECK(EQ([s snapshot].sensorSites[@"nibp"], @"upper_arm_r") && EQ(G([s stateDictionary][@"sensor_sites"], @"nibp"), @"upper_arm_r"),
          @"bracciale senza lato: braccio destro di serie, anche nel JSON");
    [s startNibpMeasurementError:NULL];
    CHECK([s snapshot].spo2CuffOccluded, @"bracciale di serie (dx) e SpO2 al dito destro: occlusa durante la misura");
    // linea arteriosa radiale sullo stesso braccio: curva piatta durante la misura, poi torna
    Cmd(s, @"set_sensor", (@{@"sensor": @"art", @"connected": @YES, @"site": @"radial_r"}), NULL);
    SLSnapshot *a1 = [s snapshot];
    CHECK(a1.artCuffOccluded && a1.artDisplayedSystolic == 26 && a1.artDisplayedDiastolic == 24 && BOOLV([s stateDictionary][@"art_cuff_occluded"]),
          @"ART radiale destra con bracciale destro in misura: smorzata (26/24)");
    Tick(s, 60);
    SLSnapshot *a2 = [s snapshot];
    CHECK(!a2.artCuffOccluded && a2.artDisplayedSystolic == a2.systolic, @"misura finita: la curva arteriosa torna pulsatile");
    Cmd(s, @"set_sensor", (@{@"sensor": @"art", @"connected": @NO}), NULL);
    Cmd(s, @"set_sensor", (@{@"sensor": @"art", @"connected": @YES}), NULL);
    [s startNibpMeasurementError:NULL];
    CHECK(EQ([s snapshot].sensorSites[@"art"], @"radial_l") && ![s snapshot].artCuffOccluded, @"ART di serie a sinistra, bracciale a destra: nessun effetto");
    Cmd(s, @"set_sensor", (@{@"sensor": @"art", @"connected": @NO}), NULL);
    Cmd(s, @"set_sensor", (@{@"sensor": @"art", @"connected": @YES, @"site": @"femoral_r"}), NULL);
    CHECK(![s snapshot].artCuffOccluded, @"ART femorale: il bracciale non la influenza");
}

void testCrtAssess(void) {
    SimulationState *s = NewStateRaw();
    NSInteger q0 = [s snapshot].crtAssessSeq;
    Cmd(s, @"set_crt_enabled", @NO, NULL);
    CHECK(Cmd(s, @"assess_crt", nil, NULL) && [s snapshot].crtAssessSeq == q0 + 1 && [s snapshot].crtEnabled, @"refill: l'istruttore fa valutare (e il riquadro torna visibile)");
    CHECK(INTV([s stateDictionary][@"crt_assess_seq"]) == q0 + 1, @"refill: contatore nello stato");
}

void testCuffError(void) {
    SimulationState *s = NewStateRaw();
    [s startNibpMeasurementError:NULL]; Tick(s, 40);
    CHECK([s snapshot].nibpStatus == SLNibpError && EQ([s snapshot].nibpError, @"cuff"), @"NIBP senza bracciale: errore perdita");
    Cmd(s, @"set_sensor", (@{@"sensor": @"nibp", @"connected": @YES}), NULL);
    CHECK([s snapshot].nibpStatus == SLNibpIdle && [s snapshot].nibpError == nil, @"bracciale collegato: errore cancellato");
}

// ANDROID (analisi 21/11): correzioni del cuore segnalate dall'analisi esperta (pausa, DAE, layout, energie, alcuni dispositivi DAE)
void testAnalisi2111(void) {
    NSString *err = nil;
    // --- 1. PAUSA: il paziente e i dispositivi si fermano davvero, alla ripresa ripartono da dove erano ---
    SimulationState *s = NewState();
    Cmd(s, @"transition", (@{@"params": @{@"heart_rate_bpm": @142}, @"duration_s": @60}), NULL);
    Tick(s, 30);
    NSInteger hrMid = [s snapshot].heartRate;
    CHECK(IN(hrMid, 110, 114), @"pausa: rampa a metà (FC %ld)", (long)hrMid);
    Cmd(s, @"set_simulation_running", @NO, NULL); Tick(s, 120);
    CHECK([s snapshot].heartRate == hrMid && INTV(G(G([s stateDictionary][@"transitions"], @"heart_rate_bpm"), @"remaining_s")) == 30,
          @"pausa: la rampa non avanza e il tempo rimanente resta fermo");
    Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 15);
    CHECK(IN([s snapshot].heartRate, 125, 129), @"ripresa: la rampa riparte da dove era (FC %ld)", (long)[s snapshot].heartRate);
    Tick(s, 16);
    CHECK([s snapshot].heartRate == 142, @"ripresa: rampa completata dopo il tempo rimanente");
    // catena (fasi dello scenario)
    Cmd(s, @"run_chain", (@{@"name": @"t", @"steps": @[@{@"wait_s": @20, @"params": @{@"heart_rate_bpm": @50}}]}), NULL);
    Tick(s, 10);
    Cmd(s, @"set_simulation_running", @NO, NULL); Tick(s, 60);
    CHECK([s snapshot].heartRate == 142 && INTV(G([s stateDictionary][@"chain"], @"remaining_s")) == 10, @"pausa: la fase dello scenario non scatta");
    Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 9);
    CHECK([s snapshot].heartRate == 142, @"ripresa: la fase aspetta ancora il suo tempo");
    Tick(s, 2);
    CHECK([s snapshot].heartRate == 50, @"ripresa: la fase scatta dopo il tempo rimanente");
    // fisiologia automatica: arresto dato in pausa, la desaturazione parte solo alla ripresa
    Cmd(s, @"set_simulation_running", @NO, NULL);
    RhythmNow(s, @"vf", NULL); Tick(s, 60);
    CHECK([s snapshot].spo2 == 98, @"pausa: arresto dato in pausa, la SpO2 non cala");
    Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 20);
    CHECK(IN([s snapshot].spo2, 45, 52), @"ripresa: la desaturazione parte ora (SpO2 %ld)", (long)[s snapshot].spo2);
    // apnea con polso
    s = NewState(); Cmd(s, @"set_resp_rate", @0, NULL); Tick(s, 30);
    NSInteger spoA = [s snapshot].spo2;
    Cmd(s, @"set_simulation_running", @NO, NULL); Tick(s, 200);
    CHECK(spoA < 98 && [s snapshot].spo2 == spoA, @"pausa: l'apnea non desatura");
    Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 10);
    CHECK([s snapshot].spo2 < spoA && [s snapshot].spo2 >= spoA - 4, @"ripresa: l'apnea continua da dove era (%ld -> %ld)", (long)spoA, (long)[s snapshot].spo2);
    // NIBP in misura e NIBP automatica
    s = NewState(); [s startNibpMeasurementError:NULL]; Tick(s, 5);
    Cmd(s, @"set_simulation_running", @NO, NULL); Tick(s, 100);
    SLSnapshot *sn = [s snapshot];
    CHECK(sn.nibpStatus == SLNibpMeasuring && fabs((gNow - sn.nibpStartedAt) - 5.0) < 0.6, @"pausa: la misura NIBP resta ferma (anche per la UI)");
    Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 60);
    CHECK([s snapshot].nibpStatus == SLNibpComplete, @"ripresa: la misura NIBP si completa");
    Cmd(s, @"set_nibp_interval", @1, NULL); Tick(s, 30);
    Cmd(s, @"set_simulation_running", @NO, NULL); Tick(s, 120);
    CHECK([s snapshot].nibpStatus == SLNibpComplete && INTV([s stateDictionary][@"nibp_next_in_s"]) == 30, @"pausa: la NIBP automatica non parte, il conto alla rovescia è fermo");
    Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 31);
    CHECK([s snapshot].nibpStatus == SLNibpMeasuring, @"ripresa: la NIBP automatica parte dopo il tempo rimanente");
    // silenziamento degli allarmi: non è tempo clinico, scade anche in pausa
    Cmd(s, @"mute_alarms", @10, NULL); Cmd(s, @"set_simulation_running", @NO, NULL); Tick(s, 11);
    CHECK(![s snapshot].alarmsMuted, @"pausa: il silenziamento degli allarmi scade comunque");
    Cmd(s, @"set_simulation_running", @YES, NULL);
    // DAE: analisi, carica, pronto (timeout), RCP 2 min
    s = NewState(); RhythmNow(s, @"vf", NULL); Cmd(s, @"defib_mode", @"aed", NULL); Sensor(s, @"pads", YES);
    Tick(s, 4);
    Cmd(s, @"set_simulation_running", @NO, NULL); Tick(s, 30);
    SLDefibInfo *d = [s snapshot].defib;
    CHECK(d.aedPhase == SLAedAnalyzing && d.aedRemaining == 4, @"pausa: l'analisi del DAE è ferma");
    Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 4.5);
    CHECK([s snapshot].defib.aedPhase == SLAedCharging, @"ripresa: l'analisi finisce, carica");
    Tick(s, 1);
    Cmd(s, @"set_simulation_running", @NO, NULL);
    double prog = [s snapshot].defib.chargeProgress;
    Tick(s, 60);
    CHECK([s snapshot].defib.charge == SLChargeCharging && fabs([s snapshot].defib.chargeProgress - prog) < 1e-9, @"pausa: la carica non avanza");
    Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 5);
    CHECK([s snapshot].defib.charge == SLChargeReady, @"ripresa: carica completata");
    Tick(s, 30);
    Cmd(s, @"set_simulation_running", @NO, NULL); Tick(s, 120);
    CHECK([s snapshot].defib.charge == SLChargeReady && [s snapshot].defib.aedPhase == SLAedReady, @"pausa: lo shock pronto non scade");
    Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 25);
    CHECK([s snapshot].defib.charge == SLChargeReady, @"ripresa: il timeout conta solo il tempo in corsa");
    Cmd(s, @"defib_shock", nil, NULL); Tick(s, 60);
    Cmd(s, @"set_simulation_running", @NO, NULL); Tick(s, 200);
    d = [s snapshot].defib;
    CHECK(d.aedPhase == SLAedCPR && d.aedRemaining == 60, @"pausa: il ciclo di RCP di 2 min è fermo (fase %ld, %ld s)", (long)d.aedPhase, (long)d.aedRemaining);
    Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 61);
    CHECK([s snapshot].defib.aedPhase == SLAedAnalyzing, @"ripresa: a fine RCP nuova analisi");
    // manuale: carica ferma in pausa
    s = NewState(); Cmd(s, @"defib_mode", @"manual", NULL); Sensor(s, @"pads", YES);
    Cmd(s, @"set_simulation_running", @NO, NULL); Cmd(s, @"defib_charge", nil, NULL); Tick(s, 30);
    CHECK([s snapshot].defib.charge == SLChargeCharging && [s snapshot].defib.chargeProgress == 0.0, @"pausa: carica manuale avviata in pausa non avanza");
    Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 5);
    CHECK([s snapshot].defib.charge == SLChargeReady, @"ripresa: carica manuale completata");
    // reset in pausa: riparte in corsa e il tempo clinico riparte
    Cmd(s, @"set_simulation_running", @NO, NULL); Reset(s);
    CHECK([s snapshot].simulationRunning, @"reset: simulazione in corsa");

    // --- 2. Disarmo in modalità DAE: mai bloccato su «Premere SHOCK» ---
    s = NewState(); RhythmNow(s, @"vf", NULL); Cmd(s, @"defib_mode", @"aed", NULL); Sensor(s, @"pads", YES);
    Tick(s, 9); Tick(s, 5);
    CHECK([s snapshot].defib.aedPhase == SLAedReady, @"DAE: pronto");
    Cmd(s, @"defib_disarm", nil, NULL);
    d = [s snapshot].defib;
    CHECK(d.charge == SLChargeNone && d.aedPhase == SLAedCPR && !HASSTR(d.message, @"PREMERE SHOCK") && HASSTR(d.voicePrompt, @"RCP"),
          @"DAE: disarmo da pronto -> shock non erogato, RCP");
    Tick(s, 121);
    CHECK([s snapshot].defib.aedPhase == SLAedAnalyzing, @"DAE: dopo il disarmo il ciclo continua (nuova analisi)");
    Tick(s, 9);
    CHECK([s snapshot].defib.aedPhase == SLAedCharging, @"DAE: in carica");
    Cmd(s, @"defib_disarm", nil, NULL);
    CHECK([s snapshot].defib.charge == SLChargeNone && [s snapshot].defib.aedPhase == SLAedCPR, @"DAE: disarmo durante la carica -> RCP");
    Cmd(s, @"defib_analyze", nil, NULL);
    CHECK([s snapshot].defib.aedPhase == SLAedAnalyzing, @"DAE: dopo il disarmo ANALIZZA funziona");
    // regola dell'utente invariata: movimento in carica -> «Movimento rilevato» e nuova analisi (non RCP)
    Tick(s, 9); Cmd(s, @"patient_touch", @2, NULL); Tick(s, 0.5);
    CHECK([s snapshot].defib.aedPhase == SLAedAnalyzing && [s snapshot].defib.charge == SLChargeNone, @"DAE: tocco in carica -> nuova analisi (regola invariata)");

    // --- 3. Ritmo che diventa non defibrillabile durante la carica / con lo shock pronto ---
    s = NewState(); RhythmNow(s, @"vf", NULL); Cmd(s, @"defib_mode", @"aed", NULL); Sensor(s, @"pads", YES);
    Tick(s, 9);
    CHECK([s snapshot].defib.aedPhase == SLAedCharging, @"DAE: carica su FV");
    RhythmNow(s, @"sinus", NULL); Tick(s, 0.5);
    d = [s snapshot].defib;
    CHECK(d.charge == SLChargeNone && d.aedPhase == SLAedCPR && HASSTR(d.voicePrompt, @"Ritmo cambiato") && HASSTR(d.voicePrompt, @"annullato"),
          @"DAE: ROSC durante la carica -> scarica annullata, RCP");
    RhythmNow(s, @"vf", NULL); Cmd(s, @"defib_analyze", nil, NULL); Tick(s, 9); Tick(s, 5);
    CHECK([s snapshot].defib.aedPhase == SLAedReady, @"DAE: pronto su FV");
    RhythmNow(s, @"asystole", NULL);
    CHECK(!Cmd(s, @"defib_shock", nil, &err) && [s snapshot].defib.shockCount == 0 && [s snapshot].defib.aedPhase == SLAedCPR,
          @"DAE: asistolia con shock pronto -> SHOCK rifiutato, scarica annullata, RCP");
    RhythmNow(s, @"vf", NULL); Cmd(s, @"defib_analyze", nil, NULL); Tick(s, 9); Tick(s, 5);
    RhythmNow(s, @"pea", NULL); Tick(s, 0.5);
    CHECK([s snapshot].defib.charge == SLChargeNone && [s snapshot].defib.aedPhase == SLAedCPR, @"DAE: PEA con shock pronto -> annullata");
    // TV con polso >= 150 consigliata dal DAE: esito come per FV/TV senza polso, non R su T
    Cmd(s, @"set_defib_config", @{@"outcome_mode": @"auto"}, NULL);
    RhythmNow(s, @"vt_pulse", NULL); Cmd(s, @"set_heart_rate", @180, NULL); Cmd(s, @"defib_analyze", nil, NULL); Tick(s, 9); Tick(s, 5);
    CHECK(Cmd(s, @"defib_shock", nil, &err) && PS(s, 7.0) && EQ([s snapshot].rhythm, @"sinus"), @"DAE: TV con polso 180 scaricata dal DAE -> ritmo post-shock (non FV)");
    Cmd(s, @"set_defib_config", @{@"outcome_mode": @"instructor"}, NULL);
    RhythmNow(s, @"vt_pulse", NULL); Cmd(s, @"set_heart_rate", @180, NULL); Cmd(s, @"defib_analyze", nil, NULL); Tick(s, 9); Tick(s, 5);
    Cmd(s, @"defib_shock", nil, NULL);
    id dd = [s stateDictionary][@"defib"];
    CHECK(EQ([s snapshot].rhythm, @"vt_pulse") && BOOLV(G(dd, @"outcome_pending")), @"DAE: TV con polso, decide l'istruttore (non FV automatica)");
    Cmd(s, @"defib_outcome", @"stay", NULL);
    // la regola R su T resta per la scarica MANUALE non sincronizzata
    Cmd(s, @"defib_mode", @"manual", NULL); RhythmNow(s, @"vt_pulse", NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Cmd(s, @"defib_shock", nil, NULL);
    CHECK(EQ([s snapshot].rhythm, @"vf"), @"manuale: TV con polso + scarica non sincronizzata -> FV (R su T invariata)");

    // --- 4. Cambio di layout verso un DAE a dispositivo acceso: il DAE parte spento, nessuna analisi ---
    s = NewState(); Sensor(s, @"pads", YES); RhythmNow(s, @"vf", NULL);
    s.devicePowered = YES; Cmd(s, @"defib_mode", @"manual", NULL);
    Cmd(s, @"set_layout", @"dae", NULL); Tick(s, 10);
    d = [s snapshot].defib;
    CHECK(!s.devicePowered && d.mode == SLDefibOff && d.charge == SLChargeNone && d.shockCount == 0, @"layout DAE: dispositivo spento, nessuna terapia, nessuna analisi");

    // --- 5. Energia: al cambio di layout e al reset torna al valore di serie ---
    s = NewState();
    Cmd(s, @"set_layout", @"extrah", NULL); Cmd(s, @"defib_mode", @"aed", NULL);
    CHECK([s snapshot].defib.energy == 150, @"energia DAE: extraH 150 J di serie");
    Cmd(s, @"set_defib_config", @{@"aed_energy_j": @360}, NULL); Reset(s); Cmd(s, @"defib_mode", @"aed", NULL);
    CHECK([s snapshot].defib.energy == 150, @"reset: energia DAE di serie del layout (extraH 150 J)");
}
