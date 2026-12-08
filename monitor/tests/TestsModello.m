// Portato da core-tests/src/main/kotlin/it/simulafranz/coretests/TestsModello.kt (cuore Android) — back-port 04/12/2026
// testState, testTransitions, testWaveforms, testAlarms. Sostituiscono le funzioni omonime del vecchio tests/run-tests.m
// (da cui il Kotlin era stato portato), con i controlli nuovi del cuore Android.
#import "Support.h"
#import "WaveformEngine.h"
#import "AlarmManager.h"

void testState(void) {
    SimulationState *s = NewState();
    SLSnapshot *sn = [s snapshot];
    CHECK([sn.rhythm isEqualToString:@"sinus"] && sn.heartRate == 82 && sn.spo2 == 98, @"valori iniziali");
    SLSnapshot *raw = [NewStateRaw() snapshot];
    CHECK(!raw.ecgConnected && !raw.spo2Connected && !raw.nibpConnected && !raw.etco2Connected && !raw.artConnected,
          @"all'avvio tutti i sensori sono scollegati");
    NSString *err = nil;
    CHECK(Cmd(s, @"set_heart_rate", @110, &err) && [s snapshot].heartRate == 110, @"set_heart_rate 110");
    CHECK(!Cmd(s, @"set_heart_rate", @400, &err) && HASSTR(err, @"range"), @"FC fuori range rifiutata");
    CHECK(!Cmd(s, @"set_heart_rate", @"abc", &err), @"FC stringa rifiutata");
    CHECK(!Cmd(s, @"set_heart_rate", @YES, &err), @"FC booleana rifiutata");
    CHECK(!RhythmNow(s, @"torsade", &err), @"ritmo non supportato rifiutato");
    CHECK(!Cmd(s, @"boom", nil, &err) && HASSTR(err, @"unknown"), @"comando sconosciuto");
    CHECK(!Apply(s, @{@"command": @"set_spo2", @"value": @90, @"device_id": @"altro"}, &err), @"device_id errato");
    CHECK(!Cmd(s, @"set_bp", (@{@"systolic": @80, @"diastolic": @90}), &err), @"diastolica >= sistolica rifiutata");
    CHECK(Cmd(s, @"set_bp", (@{@"systolic": @95, @"diastolic": @60}), &err), @"set_bp valido");
    CHECK(Cmd(s, @"set_nibp", (@{@"systolic": @95, @"diastolic": @60}), &err), @"set_nibp (alias compatibilità)");
    CHECK(!Cmd(s, @"set_sensor", (@{@"sensor": @"eeg", @"connected": @YES}), &err), @"sensore sconosciuto rifiutato");
    CHECK(!Cmd(s, @"set_sensor", (@{@"sensor": @"ecg", @"connected": @1}), &err), @"set_sensor richiede booleano");
    CHECK(!Cmd(s, @"set_volume", @150, &err) && Cmd(s, @"set_volume", @40, &err) && [s snapshot].volume == 40, @"volume 0..100");
    CHECK(Cmd(s, @"set_qrs_beep", @NO, &err) && ![s snapshot].qrsBeepEnabled, @"bip QRS disattivabile");

    NSUInteger rev = [s snapshot].revision;
    Cmd(s, @"set_spo2", @91, NULL);
    CHECK([s snapshot].revision == rev + 1, @"revision incrementale");

    RhythmNow(s, @"vf", NULL);
    sn = [s snapshot];
    CHECK(!sn.pulsePresent && !sn.spo2Displayable && sn.displayedHeartRate == -1, @"VF senza polso");
    CHECK(ISNULL([s stateDictionary], @"spo2_displayed"), @"VF: spo2_displayed null");
    RhythmNow(s, @"asystole", NULL);
    CHECK([s snapshot].displayedHeartRate == 0, @"asistolia FC 0");
    RhythmNow(s, @"pea", NULL);
    sn = [s snapshot];
    CHECK(!sn.pulsePresent && sn.displayedHeartRate > 0, @"PEA: attività elettrica senza polso");
    RhythmNow(s, @"sinus_tachycardia", NULL);
    CHECK([s snapshot].heartRate > 100 && [s snapshot].pulsePresent, @"preset tachicardia sinusale");

    // Sensori
    Sensor(s, @"spo2", NO);
    CHECK(![s snapshot].spo2Displayable && [s snapshot].spo2 == 91, @"sonda staccata: valore non mostrato");
    Sensor(s, @"spo2", YES);
    Sensor(s, @"ecg", NO);
    CHECK([s snapshot].displayedHeartRate == -1, @"elettrodi staccati: FC ECG '---'");
    Sensor(s, @"ecg", YES);
    CHECK([s snapshot].artDisplayedSystolic == -1, @"ART non collegata: '--'");
    Sensor(s, @"art", YES);
    Cmd(s, @"set_bp", (@{@"systolic": @130, @"diastolic": @70}), NULL);
    CHECK([s snapshot].artDisplayedSystolic == 130 && [s snapshot].artDisplayedDiastolic == 70, @"ART mostra la PA del paziente");
    RhythmNow(s, @"vf", NULL);
    // ANDROID (ART RCP 22/11): la pressione crolla in pochi secondi verso il riempimento sistemico (~15), non più 20 fisso
    gNow += 15; [s tickAtTime:gNow];
    CHECK(IN([s snapshot].artDisplayedSystolic, 12, 20) && IN([s snapshot].artDisplayedDiastolic, 10, 18),
          @"ART in arresto ~15 mmHg (%ld/%ld)", (long)[s snapshot].artDisplayedSystolic, (long)[s snapshot].artDisplayedDiastolic);
    RhythmNow(s, @"sinus", NULL);

    // NIBP: profilo realistico (gonfiaggio -> gradini -> scarico)
    Cmd(s, @"set_bp", (@{@"systolic": @120, @"diastolic": @80}), NULL);
    CHECK([s startNibpMeasurementError:NULL], @"avvio NIBP");
    CHECK(![s startNibpMeasurementError:&err], @"NIBP già in corso rifiutato");
    double p = 0; NSInteger step = -1;
    SLSnapshot *m = [s snapshot];
    SLNibpPhase ph = [m nibpPhaseAt:gNow + 2 pressure:&p step:&step];
    CHECK(ph == SLNibpPhaseInflating && p > 30, @"fase gonfiaggio (%.0f mmHg)", p);
    double pk = 0; [m nibpPhaseAt:gNow + 5.74 pressure:&pk step:&step];
    CHECK(pk > 140, @"picco di gonfiaggio sopra la sistolica (%.0f mmHg)", pk);
    ph = [m nibpPhaseAt:gNow + 9 pressure:&p step:&step];
    CHECK(ph == SLNibpPhaseDeflating && step >= 0 && p < pk, @"sgonfiaggio a gradini");
    gNow += 3; [s tickAtTime:gNow];
    CHECK([s snapshot].nibpStatus == SLNibpMeasuring, @"NIBP in misura dopo 3 s");
    gNow += 60; [s tickAtTime:gNow];
    sn = [s snapshot];
    CHECK(sn.nibpStatus == SLNibpComplete && labs(sn.nibpLastSystolic - 120) <= 4 && labs(sn.nibpLastDiastolic - 80) <= 3,
          @"NIBP completata ~120/80 (%ld/%ld, scarto realistico)", (long)sn.nibpLastSystolic, (long)sn.nibpLastDiastolic);
    CHECK(labs(sn.meanArterialPressure - 93) <= 4, @"PAM ~93 (%ld)", (long)sn.meanArterialPressure);
    RhythmNow(s, @"vf", NULL); RunNibp(s);
    CHECK([s snapshot].nibpStatus == SLNibpError && EQ([s snapshot].nibpError, @"no_pulse"), @"NIBP in VF: nessuna oscillazione");
    RhythmNow(s, @"sinus", NULL); Sensor(s, @"nibp", NO); RunNibp(s);
    CHECK(EQ([s snapshot].nibpError, @"cuff"), @"NIBP con bracciale staccato: errore bracciale");
    Sensor(s, @"nibp", YES);
    [s startNibpMeasurementError:NULL]; Sensor(s, @"nibp", NO);
    CHECK([s snapshot].nibpStatus == SLNibpError, @"bracciale staccato durante la misura: interrotta");
    Sensor(s, @"nibp", YES);

    // Bassa perfusione: SpO2 con "?" e allarme tecnico
    Cmd(s, @"set_bp", (@{@"systolic": @62, @"diastolic": @38}), NULL);
    CHECK([s snapshot].lowPerfusion && BOOLV([s stateDictionary][@"spo2_low_perfusion"]), @"ipotensione marcata: SpO2 con ?");
    CHECK(HASSTR(JOIN([AlarmManager evaluate:[s snapshot]].messages, @","), @"BASSA PERFUSIONE"), @"allarme bassa perfusione");
    Cmd(s, @"set_bp", (@{@"systolic": @120, @"diastolic": @80}), NULL); Tick(s, 25);   // ANDROID (perfusione 22/11): la perfusione segue la PAM in qualche secondo
    CHECK(![s snapshot].lowPerfusion, @"PA normale: niente ?");

    // Allarme disattivato per parametro (i ritmi letali suonano comunque)
    Cmd(s, @"set_alarm_limits", @{@"hr_high": @80}, NULL); Cmd(s, @"set_heart_rate", @100, NULL);
    Tick(s, 6);   // ANDROID (numerici realistici 22/11): gli allarmi guardano il numero a schermo (misurato con qualche secondo)
    CHECK(INTV([AlarmManager evaluate:[s snapshot]].severity[@"hr"]) > 0, @"FC 100 > 80: allarme");
    CHECK(Cmd(s, @"set_alarm_enabled", (@{@"param": @"hr", @"enabled": @NO}), &err), @"disattiva allarme FC");
    CHECK(INTV([AlarmManager evaluate:[s snapshot]].severity[@"hr"]) == 0, @"allarme FC disattivato: niente allarme");
    RhythmNow(s, @"vf", NULL);
    CHECK([AlarmManager evaluate:[s snapshot]].level == SLAlarmHigh, @"FV suona anche con allarme FC disattivato");
    RhythmNow(s, @"sinus", NULL); Cmd(s, @"set_alarm_enabled", (@{@"param": @"hr", @"enabled": @YES}), NULL);
    Cmd(s, @"reset_alarm_limits", nil, NULL); Cmd(s, @"set_heart_rate", @82, NULL); Cmd(s, @"set_bp", (@{@"systolic": @120, @"diastolic": @80}), NULL);
    CHECK(!Cmd(s, @"set_alarm_enabled", (@{@"param": @"xx", @"enabled": @NO}), &err), @"parametro sconosciuto rifiutato");

    // NIBP automatica ogni 5 minuti
    CHECK(!Cmd(s, @"set_nibp_interval", @7, &err), @"intervallo non previsto rifiutato");
    CHECK(Cmd(s, @"set_nibp_interval", @5, &err) && INTV([s stateDictionary][@"nibp_next_in_s"]) == 300, @"NIBP auto: prossima tra 300 s");
    gNow += 299; [s tickAtTime:gNow];
    CHECK([s snapshot].nibpStatus != SLNibpMeasuring, @"non ancora partita a 299 s");
    gNow += 2; [s tickAtTime:gNow];
    CHECK([s snapshot].nibpStatus == SLNibpMeasuring, @"misura automatica partita allo scadere");
    gNow += 60; [s tickAtTime:gNow];
    CHECK([s snapshot].nibpStatus == SLNibpComplete && INTV([s stateDictionary][@"nibp_next_in_s"]) > 200, @"misura completata, ciclo successivo programmato");
    Cmd(s, @"set_nibp_interval", @0, NULL);
    CHECK(ISNULL([s stateDictionary], @"nibp_next_in_s"), @"NIBP auto spenta");

    // Silenziamento con scadenza
    Cmd(s, @"mute_alarms", @YES, NULL);
    CHECK([s snapshot].alarmsMuted && [s snapshot].alarmsMutedRemaining == 20, @"allarmi silenziati per 20 s");
    gNow += 12; [s tickAtTime:gNow];
    CHECK([s snapshot].alarmsMuted && [s snapshot].alarmsMutedRemaining == 8, @"countdown: 8 s rimanenti");
    gNow += 9; [s tickAtTime:gNow];
    CHECK(![s snapshot].alarmsMuted, @"dopo 20 s gli allarmi si riattivano da soli");

    // Limiti di allarme
    CHECK(Cmd(s, @"set_alarm_limits", (@{@"hr_high": @100, @"spo2_low": @94}), &err) &&
          [[s snapshot] limit:@"hr_high"] == 100 && [[s snapshot] limit:@"hr_low"] == 50, @"limiti parziali applicati");
    CHECK(!Cmd(s, @"set_alarm_limits", @{@"hr_low": @110}, &err) && HASSTR(err, @"lower"), @"limite min >= max rifiutato");
    CHECK(!Cmd(s, @"set_alarm_limits", @{@"foo": @1}, &err), @"limite sconosciuto rifiutato");
    CHECK(!Cmd(s, @"set_alarm_limits", @{@"spo2_low": @20}, &err), @"limite fuori range rifiutato");
    Reset(s);
    CHECK(EQ([s snapshot].rhythm, @"sinus") && [s snapshot].heartRate == 82, @"reset_scenario");
    CHECK([[s snapshot] limit:@"hr_high"] == 100, @"i limiti NON si azzerano con il reset dello scenario");
    Cmd(s, @"reset_alarm_limits", nil, NULL);
    CHECK([[s snapshot] limit:@"hr_high"] == 120, @"reset_alarm_limits");
}

void testTransitions(void) {
    SimulationState *s = NewState(); NSString *err = nil;
    // Rampa lineare FC 82 -> 142 in 60 s
    CHECK(Cmd(s, @"transition", (@{@"params": @{@"heart_rate_bpm": @142}, @"duration_s": @60}), &err), @"transizione accettata");
    gNow += 30; [s tickAtTime:gNow];
    NSInteger hr = [s snapshot].heartRate;
    CHECK(hr >= 110 && hr <= 114, @"a metà rampa FC ~112 (%ld)", (long)hr);
    CHECK(INTV(G(G([s stateDictionary], @"transitions"), @"heart_rate_bpm")[@"remaining_s"]) == 30, @"tempo residuo esposto");
    gNow += 31; [s tickAtTime:gNow];
    CHECK([s snapshot].heartRate == 142 && COUNT([s stateDictionary][@"transitions"]) == 0, @"rampa completata");
    // Comando manuale annulla la rampa di quel parametro
    Cmd(s, @"transition", (@{@"params": @{@"spo2_percent": @80}, @"duration_s": @100}), NULL);
    gNow += 10; [s tickAtTime:gNow];
    Cmd(s, @"set_spo2", @95, NULL); gNow += 50; [s tickAtTime:gNow];
    CHECK([s snapshot].spo2 == 95, @"set manuale interrompe la rampa");
    // Interruzione di un solo parametro: resta al valore raggiunto, l'altro continua
    Cmd(s, @"transition", (@{@"params": @{@"heart_rate_bpm": @100, @"respiratory_rate_rpm": @26}, @"duration_s": @20}), NULL);
    gNow += 10; [s tickAtTime:gNow];
    NSInteger hrMid = [s snapshot].heartRate;
    CHECK(Cmd(s, @"cancel_transitions", @[@"heart_rate_bpm"], &err), @"interruzione singolo parametro");
    gNow += 15; [s tickAtTime:gNow];
    CHECK([s snapshot].heartRate == hrMid && [s snapshot].respRate == 26, @"FC ferma a %ld, FR completata a 26", (long)hrMid);
    CHECK(!Cmd(s, @"cancel_transitions", @"x", &err), @"cancel_transitions con valore non valido rifiutato");
    CHECK(!Cmd(s, @"transition", (@{@"params": @{@"pippo": @1}, @"duration_s": @10}), &err), @"parametro sconosciuto rifiutato");
    CHECK(!Cmd(s, @"transition", (@{@"params": @{@"diastolic_mmhg": @150}, @"duration_s": @10}), &err), @"diastolica >= sistolica rifiutata");
    CHECK(!Cmd(s, @"transition", @{@"duration_s": @10}, &err), @"transizione vuota rifiutata");
    // Sinusale -> tachicardia sinusale in 10 s: ritmo subito, FC in rampa verso 130 (non a scatto)
    SimulationState *t = NewState();
    Cmd(t, @"set_heart_rate", @80, NULL);
    Cmd(t, @"transition", (@{@"params": @{@"spo2_percent": @97}, @"duration_s": @10, @"rhythm": @"sinus_tachycardia"}), NULL);
    CHECK(EQ([t snapshot].rhythm, @"sinus_tachycardia") && [t snapshot].heartRate == 80, @"ritmo cambiato subito, FC ancora 80 (%ld)", (long)[t snapshot].heartRate);
    gNow += 5; [t tickAtTime:gNow];
    NSInteger hrT = [t snapshot].heartRate;
    CHECK(hrT >= 100 && hrT <= 110, @"a metà la FC sale gradualmente (~105: %ld)", (long)hrT);
    gNow += 6; [t tickAtTime:gNow];
    CHECK([t snapshot].heartRate == 130, @"a fine rampa FC 130 (%ld)", (long)[t snapshot].heartRate);
    // ANDROID (transizioni ritmo 22/11): la FV in una transizione parte con il suo preludio (pochi secondi), poi arriva;
    // con "onset": "immediate" è istantanea come prima
    Cmd(t, @"transition", (@{@"params": @{@"spo2_percent": @90}, @"duration_s": @10, @"rhythm": @"vf"}), NULL);
    CHECK(EQ([t snapshot].rhythm, @"sinus_tachycardia") && EQ(G(G([t stateDictionary], @"rhythm_onset"), @"to"), @"vf"), @"FV in una transizione: prima il preludio");
    Tick(t, 7.0);
    CHECK(EQ([t snapshot].rhythm, @"vf"), @"FV in una transizione: arrivata entro 7 s");
    Cmd(t, @"transition", (@{@"duration_s": @0, @"rhythm": @"sinus", @"onset": @"immediate"}), NULL);
    Cmd(t, @"transition", (@{@"params": @{@"spo2_percent": @90}, @"duration_s": @10, @"rhythm": @"vf", @"onset": @"immediate"}), NULL);
    CHECK(EQ([t snapshot].rhythm, @"vf"), @"FV immediata in una transizione con onset immediate");

    // FC 0 = asistolia (diretta o al termine di una rampa)
    Reset(s);
    Cmd(s, @"set_heart_rate", @0, NULL);
    CHECK(EQ([s snapshot].rhythm, @"asystole"), @"FC 0 -> asistolia");
    Reset(s);
    Cmd(s, @"transition", (@{@"params": @{@"heart_rate_bpm": @0}, @"duration_s": @10}), NULL);
    gNow += 11; [s tickAtTime:gNow];
    CHECK(EQ([s snapshot].rhythm, @"asystole"), @"rampa FC fino a 0 -> asistolia");

    // Fisiologia automatica: arresto -> SpO2/FR/EtCO2 a 0; ROSC -> recupero
    Reset(s); Sensor(s, @"etco2", YES);
    RhythmNow(s, @"vf", NULL);
    gNow += 60; [s tickAtTime:gNow];
    SLSnapshot *sn = [s snapshot];
    CHECK(sn.spo2 == 0 && sn.respRate == 0 && sn.etco2 == 0, @"arresto: SpO2 %ld FR %ld EtCO2 %ld a 0", (long)sn.spo2, (long)sn.respRate, (long)sn.etco2);
    gNow += 1; [s tickAtTime:gNow];
    CHECK([s snapshot].systolic <= 50, @"arresto: la PA del paziente crolla (%ld)", (long)[s snapshot].systolic);
    RhythmNow(s, @"sinus", NULL);
    gNow += 2; [s tickAtTime:gNow];
    CHECK([s snapshot].systolic <= 62 && [s snapshot].pulsePresent, @"ROSC: la PA riparte bassa (%ld)", (long)[s snapshot].systolic);
    gNow += 58; [s tickAtTime:gNow];
    sn = [s snapshot];
    CHECK(sn.spo2 == 98 && sn.respRate == 16 && IN(sn.etco2, 36, 48), @"ROSC: SpO2 e FR di prima; EtCO2 ancora sopra (CO2 accumulata in smaltimento, 24/11)");
    gNow += 120; [s tickAtTime:gNow];
    CHECK([s snapshot].etco2 == 35, @"ROSC: ritorno ai valori pre-arresto");
    CHECK(sn.systolic > 60 && sn.systolic < 110, @"ROSC: dopo 60 s la PA sta ancora risalendo (%ld)", (long)sn.systolic);
    gNow += 70; [s tickAtTime:gNow];
    CHECK([s snapshot].systolic == 120 && [s snapshot].diastolic == 80, @"ROSC: PA tornata a 120/80 dopo ~2 minuti");
    Cmd(s, @"set_auto_physiology", @NO, NULL);
    RhythmNow(s, @"asystole", NULL); gNow += 60; [s tickAtTime:gNow];
    CHECK([s snapshot].spo2 == 98, @"fisiologia automatica disattivabile");

    // ROSC: picco di EtCO2 nei primi secondi
    Cmd(s, @"set_auto_physiology", @YES, NULL);
    Reset(s); Sensor(s, @"etco2", YES);
    RhythmNow(s, @"vf", NULL); gNow += 60; [s tickAtTime:gNow];
    RhythmNow(s, @"sinus", NULL); gNow += 6; [s tickAtTime:gNow];
    CHECK([s snapshot].etco2 >= 45, @"ROSC: picco di EtCO2 (%ld)", (long)[s snapshot].etco2);
    gNow += 50; [s tickAtTime:gNow];
    CHECK(IN([s snapshot].etco2, 38, 48), @"ROSC: CO2 accumulata ancora in smaltimento dopo ~1 min (%ld)", (long)[s snapshot].etco2);
    gNow += 110; [s tickAtTime:gNow];
    CHECK([s snapshot].etco2 == 35, @"ROSC: EtCO2 tornata a 35 in ~2-3 min");

    // RCP in arresto: EtCO2 10-20, ventilazioni; stop -> crollo
    Reset(s); Sensor(s, @"etco2", YES);
    RhythmNow(s, @"vf", NULL); gNow += 60; [s tickAtTime:gNow];
    CHECK(Cmd(s, @"set_cpr", @YES, &err) && [s snapshot].cprActive, @"RCP avviata");
    gNow += 15; [s tickAtTime:gNow];
    // ANDROID (EtCO2 RCP 22/11): non più 15 fisso: RCP corretta ~15-20 mmHg dal modello (dopo 15 s ancora in salita)
    CHECK(IN(INTV([s stateDictionary][@"etco2_mmhg"]), 14, 20) && [s snapshot].respRateSet == 10.0, @"RCP: EtCO2 %ld (14-20), FR impostata 10", (long)INTV([s stateDictionary][@"etco2_mmhg"]));
    // ventilazione manuale: senza insufflazioni niente CO2 a monitor; ogni "ventilate" = un'onda e il valore
    CHECK([s snapshot].ventilationManual && [s snapshot].respRate == 0 && ISNULL([s stateDictionary], @"etco2_displayed"), @"RCP: senza ventilazioni l'EtCO2 non compare");
    CHECK(Cmd(s, @"ventilate", nil, &err) && Cmd(s, @"ventilate", nil, &err), @"RCP: ventilazione segnalata");
    CHECK([s snapshot].breathTimes.count == 1, @"RCP: due tocchi ravvicinati = una insufflazione");
    gNow += 1.5; Cmd(s, @"ventilate", nil, NULL);
    CHECK([s snapshot].respRate == 2 && IN(INTV([s stateDictionary][@"etco2_displayed"]), 14, 20), @"RCP: 2 insufflazioni, EtCO2 %ld (14-20) a monitor", (long)INTV([s stateDictionary][@"etco2_displayed"]));
    {
        WaveformEngine *we = [[WaveformEngine alloc] initWithSeed:1]; [we updateWithSnapshot:[s snapshot]];
        double b0 = [[s snapshot].breathTimes.lastObject doubleValue];
        // ANDROID (EtCO2 RCP 22/11): fuori dall'onda restano solo le piccole oscillazioni da compressione (pochi mmHg)
        CHECK([we capnoAt:b0 + 0.5] < 5 && [we capnoAt:b0 + 2.0] > 10 && [we capnoAt:b0 + 3.5] < 5, @"RCP: capnogramma solo dopo l'insufflazione");
    }
    gNow += 31; CHECK([s snapshot].respRate == 0, @"RCP: 30 s senza ventilare, EtCO2 sparisce");
    RhythmNow(s, @"sinus", NULL);
    CHECK(![s snapshot].cprActive, @"al ROSC la RCP si ferma");

    // TV con polso: polso presente, allarme alto, sigla TV
    Reset(s); RhythmNow(s, @"vt_pulse", NULL);
    CHECK([s snapshot].pulsePresent && [s snapshot].heartRate >= 120, @"TV con polso: polso presente, FC >= 120");
    CHECK([AlarmManager evaluate:[s snapshot]].level == SLAlarmHigh, @"TV con polso: allarme alto");

    // Apnea con polso: desaturazione progressiva, poi recupero
    Reset(s);
    Cmd(s, @"set_resp_rate", @0, NULL);
    for (int i = 0; i < 60; i++) { gNow += 1; [s tickAtTime:gNow]; }
    CHECK([s snapshot].spo2 < 90, @"apnea 60 s: SpO2 in calo (%ld)", (long)[s snapshot].spo2);
    Cmd(s, @"set_resp_rate", @16, NULL);
    for (int i = 0; i < 45; i++) { gNow += 1; [s tickAtTime:gNow]; }
    CHECK([s snapshot].spo2 == 98, @"ripresa del respiro: SpO2 risale a 98");

    // FR -> EtCO2: iperventilazione abbassa l'EtCO2
    Reset(s);
    Cmd(s, @"set_resp_rate", @32, NULL); gNow += 185; [s tickAtTime:gNow];   // ANDROID (AE-13): equilibrio in ~3 min
    CHECK([s snapshot].etco2 >= 16 && [s snapshot].etco2 <= 19, @"FR 16->32: EtCO2 35 -> ~18 (%ld)", (long)[s snapshot].etco2);

    // FA rapida: deficit di polso
    Reset(s); RhythmNow(s, @"afib", NULL); Cmd(s, @"set_heart_rate", @150, NULL);
    CHECK([s snapshot].pulseRate < 150 && [s snapshot].pulseRate > 120, @"FA 150: PR %ld < FC", (long)[s snapshot].pulseRate);

    // Catena: attesa 10 s -> FC 120 in 20 s -> attesa 5 s -> FV immediata
    Reset(s); Cmd(s, @"set_auto_physiology", @YES, NULL);
    NSArray *steps = @[@{@"wait_s": @10, @"duration_s": @20, @"params": @{@"heart_rate_bpm": @122}, @"label": @"tachicardia"},
                       @{@"wait_s": @5, @"duration_s": @0, @"rhythm": @"vf", @"label": @"arresto"}];
    CHECK(Cmd(s, @"run_chain", (@{@"name": @"Test", @"steps": steps}), &err), @"catena avviata");
    gNow += 5; [s tickAtTime:gNow];
    CHECK([s snapshot].heartRate == 82 && EQ(G(G([s stateDictionary], @"chain"), @"phase"), @"waiting"), @"passo 1 in attesa");
    gNow += 15; [s tickAtTime:gNow];
    hr = [s snapshot].heartRate;
    CHECK(hr > 95 && hr < 110, @"passo 1 in rampa (FC %ld)", (long)hr);
    gNow += 16; [s tickAtTime:gNow];
    Tick(s, 7.0);                                         // ANDROID (transizioni ritmo 22/11): preludio della FV
    CHECK([s snapshot].heartRate == 122 && EQ([s snapshot].rhythm, @"vf"), @"passo 2: FV dopo l'attesa");
    CHECK(!BOOLV(G(G([s stateDictionary], @"chain"), @"active")), @"catena terminata");
    CHECK(!Cmd(s, @"run_chain", (@{@"steps": @[@{@"wait_s": @5, @"params": @{@"spo2_percent": @200}}]}), &err) && HASSTR(err, @"step 1"),
          @"passo non valido rifiutato con indicazione del passo");
    Cmd(s, @"run_chain", @{@"steps": steps}, NULL); Cmd(s, @"stop_chain", nil, NULL);
    gNow += 100; [s tickAtTime:gNow];
    CHECK(!BOOLV(G(G([s stateDictionary], @"chain"), @"active")), @"stop_chain");
}

NSInteger CountBeats(WaveformEngine *e, double t0, double secs, double thr) {
    NSInteger n = 0; BOOL above = NO;
    for (double t = t0; t < t0 + secs; t += 0.002) {
        double v = [e ecgAt:t lead:SLLeadII];
        if (!above && v > thr) { n++; above = YES; } else if (above && v < thr * 0.5) above = NO;
    }
    return n;
}

void testWaveforms(void) {
    SimulationState *s = NewState();
    Sensor(s, @"art", YES); Sensor(s, @"etco2", YES);
    WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:42];
    [e updateWithSnapshot:[s snapshot]];
    NSInteger beats = CountBeats(e, 0, 30, 0.6);
    CHECK(beats >= 38 && beats <= 44, @"sinusale 82 bpm: %ld battiti in 30 s", (long)beats);

    double t;
    double maxP = 0; for (t = 30; t < 33; t += 0.01) maxP = MAX(maxP, [e plethAt:t]);
    CHECK(maxP > 0.5, @"pletismografia presente (max %.2f)", maxP);
    double amx = 0, amn = 999; for (t = 33; t < 38; t += 0.005) { double a = [e artAt:t]; amx = MAX(amx, a); amn = MIN(amn, a); }
    CHECK(fabs(amx - 120) < 12 && fabs(amn - 80) < 8, @"ART sinusale: max %.0f min %.0f (atteso ~120/80)", amx, amn);

    // Derivazione V diversa da II
    double diff = 0; for (t = 40; t < 42; t += 0.004) diff += fabs([e ecgAt:t lead:SLLeadII] - [e ecgAt:t lead:SLLeadV]);
    CHECK(diff > 20, @"II e V hanno morfologie diverse (diff %.1f)", diff);

    // Elettrodi staccati: ECG piatto
    Sensor(s, @"ecg", NO); [e updateWithSnapshot:[s snapshot]];
    double mxe = 0; for (t = 43; t < 45; t += 0.004) mxe = MAX(mxe, fabs([e ecgAt:t lead:SLLeadV]));
    CHECK(mxe == 0.0, @"elettrodi staccati: ECG piatto");
    Sensor(s, @"ecg", YES);

    RhythmNow(s, @"vf", NULL); [e updateWithSnapshot:[s snapshot]];
    double mn = 9, mx = -9; for (t = 50; t < 55; t += 0.004) { double v = [e ecgAt:t lead:SLLeadII]; mn = MIN(mn, v); mx = MAX(mx, v); }
    CHECK(mx - mn > 0.4, @"VF: attività caotica ampia (%.2f mV)", mx - mn);
    double maxPv = 0; for (t = 58; t < 62; t += 0.01) maxPv = MAX(maxPv, [e plethAt:t]);
    CHECK(maxPv < 0.01, @"VF: pletismografia piatta");
    // ANDROID (ART RCP 22/11): appena dopo l'arresto la pressione sta ancora crollando (dal valore di prima): si controlla che
    // non ci siano onde pulsatili (oscillazione < 4 mmHg) e, a pressione scesa, che sia vicina al riempimento sistemico
    double av = 0, avMin = 999; for (t = 62; t < 64; t += 0.01) { av = MAX(av, [e artAt:t]); avMin = MIN(avMin, [e artAt:t]); }
    CHECK(av - avMin < 4, @"VF: ART senza onde pulsatili (%.1f-%.1f)", avMin, av);
    {
        SimulationState *s9 = NewState(); Sensor(s9, @"art", YES); RhythmNow(s9, @"vf", NULL); gNow += 20; [s9 tickAtTime:gNow];
        WaveformEngine *e2 = [[WaveformEngine alloc] initWithSeed:3]; [e2 updateWithSnapshot:[s9 snapshot]];
        double a2 = 0; for (double tt = gNow; tt < gNow + 2; tt += 0.01) a2 = MAX(a2, [e2 artAt:tt]);
        CHECK(a2 < 20, @"VF dopo 20 s: ART ~15 mmHg (max %.1f)", a2);
    }

    RhythmNow(s, @"asystole", NULL); [e updateWithSnapshot:[s snapshot]];
    double amp = 0; for (t = 70; t < 75; t += 0.004) amp = MAX(amp, fabs([e ecgAt:t lead:SLLeadII]));
    CHECK(amp > 0.1 && amp < 0.35, @"asistolia: linea ondulata non piatta, senza QRS (max %.3f mV)", amp);

    RhythmNow(s, @"vt", NULL); [e updateWithSnapshot:[s snapshot]];
    NSInteger vtBeats = CountBeats(e, 80, 10, 0.6);
    CHECK(vtBeats >= 25 && vtBeats <= 35, @"TV 180 bpm: %ld battiti in 10 s", (long)vtBeats);
    double above = 0; for (t = 90; t < 100; t += 0.001) if ([e ecgAt:t lead:SLLeadII] > 0.6) above += 0.001;
    RhythmNow(s, @"sinus", NULL); [e updateWithSnapshot:[s snapshot]];
    double aboveS = 0; for (t = 110; t < 120; t += 0.001) if ([e ecgAt:t lead:SLLeadII] > 0.6) aboveS += 0.001;
    CHECK(above / MAX(vtBeats, 1) > 2.5 * aboveS / 13.0, @"QRS TV più largo del sinusale");

    RhythmNow(s, @"afib", NULL); Cmd(s, @"set_heart_rate", @100, NULL); [e updateWithSnapshot:[s snapshot]];
    NSMutableArray<NSNumber *> *rr = [NSMutableArray array]; double last = -1; BOOL up = NO;
    for (t = 130; t < 160; t += 0.002) {
        double v = [e ecgAt:t lead:SLLeadII];
        if (!up && v > 0.6) { if (last > 0) [rr addObject:@(t - last)]; last = t; up = YES; } else if (up && v < 0.3) up = NO;
    }
    double mean = 0; for (NSNumber *x in rr) mean += x.doubleValue; mean = rr.count ? mean / rr.count : 0;
    double vr = 0; for (NSNumber *x in rr) vr += pow(x.doubleValue - mean, 2.0);
    CHECK(sqrt(vr / MAX((double)rr.count, 1)) / mean > 0.12, @"FA: RR irregolare");

    RhythmNow(s, @"pea", NULL); [e updateWithSnapshot:[s snapshot]];
    NSInteger peaBeats = CountBeats(e, 170, 10, 0.6);
    double maxPP = 0; for (t = 175; t < 180; t += 0.01) maxPP = MAX(maxPP, [e plethAt:t]);
    CHECK(peaBeats > 5 && maxPP < 0.01, @"PEA: %ld QRS, pleth assente", (long)peaBeats);

    RhythmNow(s, @"sinus", NULL); Cmd(s, @"set_etco2", @40, NULL); [e updateWithSnapshot:[s snapshot]];
    double cmax = 0, cmin = 99; for (t = 200; t < 215; t += 0.01) { double v = [e capnoAt:t]; cmax = MAX(cmax, v); cmin = MIN(cmin, v); }
    CHECK(fabs(cmax - 40) < 1.5 && cmin < 1, @"capnogramma: max %.1f, min %.1f", cmax, cmin);
    Sensor(s, @"etco2", NO); [e updateWithSnapshot:[s snapshot]];
    CHECK([e capnoAt:220.0] == 0.0, @"sensore CO2 staccato: capnogramma piatto");
    Sensor(s, @"etco2", YES); RhythmNow(s, @"sinus", NULL);
    Cmd(s, @"set_bp", (@{@"systolic": @120, @"diastolic": @80}), NULL);   // annulla le rampe post-ROSC dei passi precedenti
    // Frequenze alte: ART e pleth restano nel range impostato (niente accumulo dei battiti)
    for (NSNumber *fn in @[@150, @200, @250]) {
        NSInteger f = fn.integerValue;
        Cmd(s, @"set_heart_rate", fn, NULL); [e updateWithSnapshot:[s snapshot]];
        double ax = 0, an = 999, px = 0, pn = 9;
        double t0 = 1000 + 10 * (double)f;
        for (t = t0; t < t0 + 6; t += 0.002) { double a = [e artAt:t], p = [e plethAt:t]; ax = MAX(ax, a); an = MIN(an, a); px = MAX(px, p); pn = MIN(pn, p); }
        CHECK(ax <= 121 && an >= 79 && ax > 110, @"FC %ld: ART %.0f/%.0f entro 120/80", (long)f, ax, an);
        CHECK(px <= 0.85 && pn < 0.1, @"FC %ld: pleth %.2f..%.2f non sale verso l'alto", (long)f, pn, px);
    }
}

void testAlarms(void) {
    SimulationState *s = NewState();
    CHECK([AlarmManager evaluate:[s snapshot]].level == SLAlarmNone, @"nessun allarme a riposo");
    Cmd(s, @"set_spo2", @88, NULL);
    CHECK([AlarmManager evaluate:[s snapshot]].level == SLAlarmNone, @"SpO2 88: il numero a schermo arriva dopo il ritardo del dito, l'allarme pure");
    Tick(s, 6);   // ANDROID (numerici realistici 22/11)
    [AlarmManager evaluate:[s snapshot]]; Tick(s, 5);   // ANDROID (IN-08): + ritardo d'allarme della SpO2 (5 s di serie)
    SLAlarmResult *r = [AlarmManager evaluate:[s snapshot]];
    CHECK(r.level == SLAlarmMedium && [r.violated containsObject:@"spo2"], @"SpO2 88 < 90 -> allarme medio");
    Cmd(s, @"set_alarm_limits", @{@"spo2_low": @85}, NULL);
    CHECK([AlarmManager evaluate:[s snapshot]].level == SLAlarmNone, @"abbassando il limite l'allarme rientra");
    RhythmNow(s, @"vf", NULL);
    r = [AlarmManager evaluate:[s snapshot]];
    CHECK(r.level == SLAlarmHigh && HASSTR(r.messages.firstObject, @"FIBRILLAZIONE"), @"VF -> allarme alto");
    Sensor(s, @"ecg", NO);
    r = [AlarmManager evaluate:[s snapshot]];
    CHECK(!HASSTR(r.messages.firstObject, @"FIBRILLAZIONE") && HASSTR(JOIN(r.messages, @","), @"ELETTRODI"),
          @"elettrodi staccati: il monitor non vede la VF, solo allarme tecnico");
    Reset(s); Sensor(s, @"spo2", NO);
    CHECK([AlarmManager evaluate:[s snapshot]].level == SLAlarmTechnical, @"sonda staccata -> allarme tecnico");
    Reset(s); Cmd(s, @"set_alarm_limits", @{@"hr_high": @80}, NULL);
    r = [AlarmManager evaluate:[s snapshot]];
    CHECK(r.level == SLAlarmMedium && [r.violated containsObject:@"hr"], @"FC 82 > limite 80 -> allarme medio");
    CHECK(EQ(r.messages.firstObject, @"FC > 80"), @"il banner indica solo il limite superato (%@)", r.messages.firstObject);
    CHECK(INTV(r.severity[@"hr"]) == SLAlarmMedium, @"FC appena sopra il limite: riquadro GIALLO");
    Cmd(s, @"set_heart_rate", @140, NULL); Tick(s, 6);
    CHECK(INTV([AlarmManager evaluate:[s snapshot]].severity[@"hr"]) == SLAlarmHigh, @"FC molto sopra il limite: riquadro ROSSO");
    Cmd(s, @"set_spo2", @75, NULL); Tick(s, 6);   // limite SpO2 attuale 85 (impostato sopra): 75 < 85-5 -> critico
    [AlarmManager evaluate:[s snapshot]]; Tick(s, 5);   // ANDROID (IN-08): ritardo d'allarme della SpO2
    r = [AlarmManager evaluate:[s snapshot]];
    CHECK(INTV(r.severity[@"spo2"]) == SLAlarmHigh && INTV(r.severity[@"hr"]) == SLAlarmHigh, @"più valori in allarme insieme");
    Reset(s); Cmd(s, @"reset_alarm_limits", nil, NULL); Sensor(s, @"etco2", YES); Cmd(s, @"set_resp_rate", @0, NULL);
    CHECK([AlarmManager evaluate:[s snapshot]].level == SLAlarmHigh, @"apnea (con CO2) -> allarme alto");
    Sensor(s, @"etco2", NO);
    CHECK(HASSTR(JOIN([AlarmManager evaluate:[s snapshot]].messages, @","), @"APNEA"), @"apnea rilevata anche dall'impedenza ECG senza CO2");
}
