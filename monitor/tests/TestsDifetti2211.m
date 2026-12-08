// Portato da core-tests/.../TestsDifetti2211.kt (cuore Android) — back-port 04/12/2026
// ANDROID (difetti clinici evidenti 22/11): un test per ogni difetto corretto dalle revisioni cliniche
// (analisi-fisiologia/specialisti/INFERMIERISTICA.md IN-xx, EMODINAMICA.md EM-xx, ONDE_DI_POLSO.md OP-xx,
// ELETTROFISIOLOGIA.md EF-xx, CARDIOLOGIA_CARDIOCHIRURGIA.md CC-xx). Elenco con le prove: analisi-fisiologia/CORRETTI.md
// PS (Kotlin: definito in questo file) è in Support.m.
#import "Support.h"
#import "AlarmManager.h"
#import "WaveformEngine.h"
#import "SFEcg12.h"

static NSString *Msgs(SimulationState *s) { return [[AlarmManager evaluate:[s snapshot]].messages componentsJoinedByString:@","]; }
static void Bp(SimulationState *s, int a, int b) { Cmd(s, @"set_bp", (@{@"systolic": @(a), @"diastolic": @(b)}), NULL); }

void testDifetti2211(void) {
    // ---- IN-01: sonde mai collegate = parametri spenti, nessun allarme tecnico; staccate dopo l'uso = allarme ----
    {
        SimulationState *s = NewStateRaw();                                   // nessun sensore mai collegato
        Tick(s, 2);
        SLAlarmResult *r = [AlarmManager evaluate:[s snapshot]];
        CHECK(r.level == SLAlarmNone && r.messages.count == 0, @"IN-01: nessun sensore mai collegato: nessun allarme (%@)", r.messages);
        Sensor(s, @"ecg", YES); Tick(s, 2);
        r = [AlarmManager evaluate:[s snapshot]];
        CHECK(!HASSTR([r.messages componentsJoinedByString:@","], @"SpO2"), @"IN-01: solo ECG, SpO2 mai collegata: niente «SONDA SCOLLEGATA» (%@)", r.messages);
        CHECK(r.level == SLAlarmNone, @"IN-01: solo ECG in sinusale: nessun allarme, nessun tono");
        Sensor(s, @"spo2", YES); Tick(s, 15); Sensor(s, @"spo2", NO); Tick(s, 1);
        CHECK(HASSTR(Msgs(s), @"SpO2 SONDA SCOLLEGATA") && [s snapshot].spo2ProbeOffAlarm, @"IN-01: sonda SpO2 usata e poi staccata: allarme tecnico");
        Sensor(s, @"ecg", NO); Tick(s, 1);
        CHECK(HASSTR(Msgs(s), @"ECG ELETTRODI SCOLLEGATI"), @"IN-01: elettrodi usati e poi staccati: allarme tecnico");
        [s resetScenario]; Tick(s, 1);
        CHECK([AlarmManager evaluate:[s snapshot]].messages.count == 0, @"IN-01: reset_scenario: di nuovo nessun sensore in uso, nessun allarme");
        // distrattore dell'istruttore: allarme anche se la sonda non era mai stata messa
        SimulationState *t = NewStateRaw();
        Cmd(t, @"set_technical_alarm", (@{@"kind": @"spo2_probe_off", @"on": @YES}), NULL); Tick(t, 1);
        CHECK(HASSTR(Msgs(t), @"SpO2 SONDA SCOLLEGATA"), @"IN-01: distrattore «sonda staccata»: allarme anche senza sonda (%@)", Msgs(t));
        // sopravvive al salvataggio/ripresa
        SimulationState *u = NewState(); Sensor(u, @"spo2", NO);
        SimulationState *v = NewStateRaw(); [v restoreState:[u exportState] error:NULL];
        CHECK([v snapshot].spo2ProbeOffAlarm, @"IN-01: dopo la ripresa la sonda risulta ancora «usata e staccata»");
    }
    // ---- IN-02, rivisto il 30/11 (scelta dell'utente): linea arteriosa staccata dalla regia = NESSUN avviso, né dopo l'uso né
    //      alla ripresa dopo un riavvio (prima: tecnico «ART TRASDUTTORE SCOLLEGATO» finché non la si ricollegava) ----
    {
        SimulationState *s = NewState();
        Tick(s, 1);
        CHECK(!HASSTR(Msgs(s), @"ART"), @"IN-02: ART mai collegata: nessun allarme");
        Sensor(s, @"art", YES); Tick(s, 5); Sensor(s, @"art", NO); Tick(s, 1);
        SLAlarmResult *r = [AlarmManager evaluate:[s snapshot]];
        CHECK(!HASSTR([r.messages componentsJoinedByString:@","], @"ART") && ![s snapshot].artLineOffAlarm && [r.severity[@"art"] integerValue] == 0,
              @"IN-02 (30/11): ART staccata dopo l'uso: nessun avviso (%@, livello %ld)", r.messages, (long)r.level);
        SimulationState *v = NewStateRaw(); [v restoreState:[s exportState] error:NULL]; Tick(v, 1);
        CHECK(!HASSTR(Msgs(v), @"ART") && ![v snapshot].artLineOffAlarm, @"IN-02 (30/11): ripresa con l'arteria staccata: nessun avviso (%@)", Msgs(v));
        Sensor(s, @"art", YES); Tick(s, 1);
        CHECK(!HASSTR(Msgs(s), @"ART TRASDUTTORE"), @"IN-02: ricollegata: nessun avviso");
    }
    // ---- 30/11: lo stato «Sano» (controller e regia web) manda anche set_temperature 36,8: è la temperatura di un paziente
    //      nuovo, e la transizione da sola non la tocca ----
    {
        SimulationState *s = NewState();
        CHECK([s snapshot].temperatureTenths == 368, @"Sano 30/11: la temperatura normale del cuore è 36,8 (%ld)", (long)[s snapshot].temperatureTenths);
        Cmd(s, @"set_temperature", @39.5, NULL);
        Cmd(s, @"transition", (@{@"params": @{@"heart_rate_bpm": @80, @"systolic_mmhg": @120, @"diastolic_mmhg": @80, @"spo2_percent": @98,
            @"respiratory_rate_rpm": @14, @"etco2_mmhg": @38}, @"duration_s": @10, @"rhythm": @"sinus"}), NULL);
        Tick(s, 12);
        CHECK([s snapshot].temperatureTenths == 395, @"Sano 30/11: la transizione non cambia la temperatura (serve il comando a parte)");
        CHECK(Cmd(s, @"set_temperature", @36.8, NULL) && [s snapshot].temperatureTenths == 368, @"Sano 30/11: set_temperature 36,8 riporta la temperatura normale");
    }
    // ---- IN-04: un NUOVO allarme letale interrompe la pausa audio; quelli già presenti restano silenziati ----
    {
        SimulationState *s = NewState(); SLAlarmPauseGuard *g = [SLAlarmPauseGuard new];
        Cmd(s, @"set_sensor", (@{@"sensor": @"etco2", @"connected": @YES}), NULL);
        Tick(s, 2); Cmd(s, @"set_spo2", @82, NULL); Tick(s, 30);
        CHECK(![g update:[s snapshot].alarmsMuted r:[AlarmManager evaluate:[s snapshot]]], @"IN-04: non silenziato: niente da interrompere");
        Cmd(s, @"mute_alarms", @120, NULL); Tick(s, 1);
        CHECK(![g update:YES r:[AlarmManager evaluate:[s snapshot]]], @"IN-04: silenzio della desaturazione: pausa attiva");
        RhythmNow(s, @"vf", NULL); Tick(s, 1);
        CHECK([g update:YES r:[AlarmManager evaluate:[s snapshot]]], @"IN-04: FV durante la pausa: la pausa si interrompe (suona)");
        // silenziare DURANTE la FV: resta silenziata finché non compare un allarme letale nuovo
        SLAlarmPauseGuard *g2 = [SLAlarmPauseGuard new];
        [g2 update:YES r:[AlarmManager evaluate:[s snapshot]]]; Tick(s, 5);
        CHECK(![g2 update:YES r:[AlarmManager evaluate:[s snapshot]]], @"IN-04: FV già presente quando si silenzia: resta silenziata");
        RhythmNow(s, @"asystole", NULL); Tick(s, 1);
        CHECK([g2 update:YES r:[AlarmManager evaluate:[s snapshot]]], @"IN-04: FV → asistolia durante la pausa: nuovo allarme, suona");
    }
    // ---- IN-07: movimento marcato = artefatto, non bassa perfusione ----
    {
        SimulationState *s = NewState(); Tick(s, 20);
        Cmd(s, @"set_patient_motion", @"strong", NULL); Tick(s, 1);
        NSString *m = Msgs(s);
        CHECK(HASSTR(m, @"SpO2 ARTEFATTO DA MOVIMENTO") && !HASSTR(m, @"BASSA PERFUSIONE"), @"IN-07: movimento: «ARTEFATTO DA MOVIMENTO» (%@)", m);
        Cmd(s, @"set_patient_motion", @"off", NULL); Bp(s, 70, 40); Tick(s, 25);
        CHECK(HASSTR(Msgs(s), @"SpO2 BASSA PERFUSIONE"), @"IN-07: la bassa perfusione vera (PA 70/40) resta «bassa perfusione» (%@)", Msgs(s));
    }
    // ---- IN-11: monitor-defibrillatore con le sole piastre: allarme del ritmo, non «elettrodi staccati» ----
    {
        SimulationState *i = NewStateRaw(); Sensor(i, @"pads", YES); RhythmNow(i, @"vf", NULL); Tick(i, 2);   // ICU: le piastre del cassetto non arrivano al monitor
        CHECK(!HASSTR(Msgs(i), @"FIBRILLAZIONE"), @"IN-11: ICU senza elettrodi: il monitor da letto non vede le piastre");
    }
    // ---- EM-05: al ROSC SpO2 in ricerca qualche secondo, poi un valore plausibile (mai 0 %) ----
    {
        SimulationState *s = NewState(); Tick(s, 20);
        RhythmNow(s, @"vf", NULL); Tick(s, 60);
        CHECK([s snapshot].spo2 < 30, @"EM-05: in arresto la SpO2 vera crolla (premessa)");
        RhythmNow(s, @"sinus", NULL); Tick(s, 1);
        SLSnapshot *sn = [s snapshot];
        CHECK(sn.spo2Searching && !sn.spo2Displayable, @"EM-05: al ROSC il saturimetro cerca il polso («---»)");
        CHECK(!HASSTR(Msgs(s), @"SpO2 <"), @"EM-05: durante la ricerca nessun allarme SpO2 rosso (%@)", Msgs(s));
        Tick(s, 9); sn = [s snapshot];
        CHECK(sn.spo2Displayable && sn.spo2 >= 75 && sn.monSpo2 >= 70, @"EM-05: dopo la ricerca SpO2 plausibile (%ld / schermo %ld)", (long)sn.spo2, (long)sn.monSpo2);
    }
    // ---- EM-06: fase di ROSC dello scenario con EtCO2: vale il valore della fase (con il picco iniziale) ----
    {
        SimulationState *s = NewState(); Cmd(s, @"set_etco2", @36, NULL); Tick(s, 5);
        RhythmNow(s, @"vf", NULL); Tick(s, 30);
        Cmd(s, @"transition", (@{@"rhythm": @"sinus", @"onset": @"immediate", @"duration_s": @20, @"params": @{@"etco2_mmhg": @44}}), NULL);
        Tick(s, 6);
        CHECK([s snapshot].etco2 >= 50, @"EM-06: picco da wash-out al ROSC (%ld)", (long)[s snapshot].etco2);
        Tick(s, 60);
        CHECK([s snapshot].etco2 == 44, @"EM-06: dopo 1 min l'EtCO2 è quella della fase, 44 (%ld)", (long)[s snapshot].etco2);
    }
    // ---- EM-07: asistolia + pacing con cattura meccanica = paziente con polso (PA, SpO2, EtCO2 di ROSC) ----
    {
        SimulationState *s = NewState(); Sensor(s, @"etco2", YES); Sensor(s, @"art", YES); Tick(s, 10);
        RhythmNow(s, @"asystole", NULL); Tick(s, 40);
        CHECK([s snapshot].systolic <= 50, @"EM-07: asistolia: PA d'arresto (premessa)");
        Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"pacer", NULL); Cmd(s, @"defib_pacer", (@{@"rate": @70, @"output_ma": @90, @"demand": @NO, @"running": @YES}), NULL);
        Tick(s, 2);
        SLSnapshot *sn = [s snapshot];
        CHECK(sn.defib.paceCapture && sn.pulsePresent, @"EM-07: cattura meccanica: polso (%@)", sn.defib.message);
        Tick(s, 120); sn = [s snapshot];
        CHECK(sn.systolic >= 80 && sn.spo2 >= 85 && sn.etco2 >= 25 && !sn.ventilationManual,
              @"EM-07: con la cattura PA %ld, SpO2 %ld, EtCO2 %ld da paziente con polso", (long)sn.systolic, (long)sn.spo2, (long)sn.etco2);
        Cmd(s, @"defib_pacer", @{@"running": @NO}, NULL); Tick(s, 30); sn = [s snapshot];
        CHECK(!sn.pulsePresent && sn.systolic <= 50, @"EM-07: perdita della cattura = di nuovo arresto (PA %ld)", (long)sn.systolic);
    }
    // ---- CC-05: bradicardia ipotesa + cattura meccanica a frequenza più alta: la PA migliora; cardioversione efficace idem ----
    {
        SimulationState *s = NewState(); Cmd(s, @"set_rhythm", @"sinus_bradycardia", NULL); Cmd(s, @"set_heart_rate", @38, NULL); Bp(s, 78, 45); Tick(s, 15);
        Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"pacer", NULL); Cmd(s, @"defib_pacer", (@{@"rate": @70, @"output_ma": @90, @"demand": @NO, @"running": @YES}), NULL);
        Tick(s, 20);
        CHECK([s snapshot].systolic >= 95, @"CC-05: pacing con cattura a 70 su bradicardia a 38: PA sale (%ld)", (long)[s snapshot].systolic);
        Cmd(s, @"defib_pacer", @{@"running": @NO}, NULL); Tick(s, 15);
        CHECK([s snapshot].systolic <= 80, @"CC-05: fine della cattura: PA di prima (%ld)", (long)[s snapshot].systolic);
        SimulationState *c = NewState(); Cmd(c, @"set_defib_config", @{@"outcome_mode": @"auto"}, NULL);
        RhythmNow(c, @"afib", NULL); Cmd(c, @"set_heart_rate", @165, NULL); Bp(c, 86, 56); Tick(c, 5);
        Sensor(c, @"pads", YES); Cmd(c, @"defib_mode", @"manual", NULL); Cmd(c, @"defib_energy", @120, NULL); Cmd(c, @"defib_sync", @YES, NULL);
        Cmd(c, @"defib_charge", nil, NULL); Tick(c, 6); Cmd(c, @"defib_shock", nil, NULL); [c defibRWaveAt:gNow + 0.2]; Tick(c, 35);
        CHECK(EQ([c snapshot].rhythm, @"sinus") && [c snapshot].systolic >= 100, @"CC-05: cardioversione efficace: PA migliora (%ld)", (long)[c snapshot].systolic);
        NSString *e = nil;
        CHECK(Cmd(c, @"set_defib_config", @{@"capture_params": @{@"systolic_mmhg": @110, @"diastolic_mmhg": @70}}, &e), @"CC-05: capture_params accettati (%@)", e);
        CHECK(!Cmd(c, @"set_defib_config", @{@"capture_params": @{@"heart_rate_bpm": @80}}, NULL), @"CC-05: parametro non ammesso rifiutato");
    }
    // ---- CC-06: rosc_params: al ROSC il paziente va dove dice l'istruttore (causa rimossa), non ai valori di prima ----
    {
        SimulationState *s = NewState(); Bp(s, 72, 62); Tick(s, 5);
        RhythmNow(s, @"pea", NULL); Tick(s, 30);
        Cmd(s, @"set_defib_config", @{@"rosc_params": @{@"systolic_mmhg": @118, @"diastolic_mmhg": @72}}, NULL);
        RhythmNow(s, @"sinus_tachycardia", NULL); Tick(s, 130);
        CHECK([s snapshot].systolic == 118 && [s snapshot].diastolic == 72, @"CC-06: ROSC verso rosc_params 118/72 (%ld/%ld)", (long)[s snapshot].systolic, (long)[s snapshot].diastolic);
    }
    // ---- CC-02: al ROSC la ART a schermo non rimostra la PA di prima dell'arresto ----
    {
        SimulationState *s = NewState(); Sensor(s, @"art", YES); Bp(s, 130, 80);
        for (int i = 0; i < 130; i++) { gNow += 0.25; [s tickAtTime:gNow]; [s snapshot]; }   // buffer della media pieno e «girato»
        RhythmNow(s, @"vf", NULL);
        for (int i = 0; i < 240; i++) { gNow += 0.25; [s tickAtTime:gNow]; [s snapshot]; }
        RhythmNow(s, @"sinus", NULL);
        NSInteger mx = 0;
        for (int i = 0; i < 16; i++) { gNow += 0.25; [s tickAtTime:gNow]; SLSnapshot *sn = [s snapshot]; if (sn.pulsePresent && sn.monArtSystolic > mx) mx = sn.monArtSystolic; }
        CHECK(IN(mx, 1, 90), @"CC-02: primi 4 s dopo il ROSC: ART a schermo bassa (max %ld), non 130 di prima", (long)mx);
    }
    // ---- EF-04: dopo una scarica efficace pausa elettrica e complessi lenti che accelerano ----
    {
        SimulationState *s = NewState(); Cmd(s, @"set_defib_config", @{@"outcome_mode": @"auto"}, NULL);
        Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"manual", NULL); RhythmNow(s, @"vf", NULL); Tick(s, 5);
        Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); Cmd(s, @"defib_shock", nil, NULL); Tick(s, 0.5);
        NSDictionary *sn = [s stateDictionary];
        CHECK(EQ([s snapshot].rhythm, @"vf") && EQ(G(sn[@"rhythm_onset"], @"variant"), @"rosc") && EQ(G(sn[@"rhythm_onset"], @"to"), @"sinus"),
              @"EF-04: subito dopo la scarica: preludio ROSC (pausa) in corso (%@)", sn[@"rhythm_onset"]);
        Tick(s, 7);
        CHECK(EQ([s snapshot].rhythm, @"sinus") && [s snapshot].heartRate < 70, @"EF-04: poi sinusale con complessi lenti (FC %ld)", (long)[s snapshot].heartRate);
        Tick(s, 20);
        CHECK([s snapshot].heartRate >= 75, @"EF-04: che accelerano (FC %ld)", (long)[s snapshot].heartRate);
        SimulationState *t = NewState(); Cmd(t, @"set_defib_config", (@{@"outcome_mode": @"auto", @"post_shock_onset": @"immediate"}), NULL);
        Sensor(t, @"pads", YES); Cmd(t, @"defib_mode", @"manual", NULL); RhythmNow(t, @"vf", NULL); Cmd(t, @"defib_charge", nil, NULL); Tick(t, 6); Cmd(t, @"defib_shock", nil, NULL);
        CHECK(EQ([t snapshot].rhythm, @"sinus"), @"EF-04: post_shock_onset immediate = come prima");
    }
    // ---- CC-01 / EM-16 / AE-04: scenari 118 con la morfologia giusta e perdita di cattura vera ----
    // 118: non portato (blocco @privato del Kotlin sugli scenari te118-…)
    // ---- AE-02 / AE-05: demand senza elettrodi e messaggio della PAUSA ----
    {
        NSArray *lays = @[@"extrah", @"generic_icu"]; BOOL stopsA[2] = {NO, NO};
        for (NSUInteger li = 0; li < lays.count; li++) {
            NSString *lay = lays[li]; BOOL stops = stopsA[li];
            SimulationState *s = NewState(); Cmd(s, @"set_layout", lay, NULL); RhythmNow(s, @"sinus_bradycardia", NULL); Cmd(s, @"set_heart_rate", @34, NULL);
            Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"pacer", NULL); Cmd(s, @"defib_pacer", (@{@"rate": @70, @"output_ma": @90, @"demand": @YES, @"running": @YES}), NULL); Tick(s, 2);
            Sensor(s, @"ecg", NO); Tick(s, 2);
            SLDefibInfo *d = [s snapshot].defib;
            if (stops) CHECK(!d.paceRunning, @"AE-02: %@: elettrodi staccati in demand: pacing fermato (%@)", lay, d.message);
            else CHECK(d.paceRunning && HASSTR(d.message, @"NON-DEMAND"), @"AE-02: %@: elettrodi staccati in demand: stimolazione fissa con messaggio (%@)", lay, d.message);
        }
        SimulationState *s = NewState(); RhythmNow(s, @"sinus_bradycardia", NULL); Cmd(s, @"set_heart_rate", @34, NULL);
        Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"pacer", NULL); Cmd(s, @"defib_pacer", (@{@"rate": @70, @"output_ma": @90, @"demand": @YES, @"running": @YES, @"paused": @YES}), NULL); Tick(s, 1);
        CHECK(HASSTR([s snapshot].defib.message, @"PAUSA"), @"AE-05: in PAUSA il messaggio della pausa (%@)", [s snapshot].defib.message);
    }
    // ---- AE-03: soglia meccanica più alta (facoltativa) ----
    {
        SimulationState *s = NewState(); RhythmNow(s, @"asystole", NULL); Sensor(s, @"pads", YES);
        Cmd(s, @"set_defib_config", @{@"mechanical_threshold_ma": @80}, NULL);
        Cmd(s, @"defib_mode", @"pacer", NULL); Cmd(s, @"defib_pacer", (@{@"rate": @70, @"output_ma": @75, @"demand": @NO, @"running": @YES}), NULL); Tick(s, 2);
        SLDefibInfo *d = [s snapshot].defib;
        CHECK(d.paceCapture && !d.paceMechanical && ![s snapshot].pulsePresent, @"AE-03: tra le soglie: cattura elettrica senza polso");
        Cmd(s, @"defib_pacer", @{@"output_ma": @85}, NULL); Tick(s, 2); d = [s snapshot].defib;
        CHECK(d.paceCapture && d.paceMechanical && [s snapshot].pulsePresent, @"AE-03: sopra la soglia meccanica: polso");
    }
    // ---- EM-02 / AE-10 / AE-14: CO2 in apnea con polso, intubazione esofagea, arresto asfittico ----
    {
        SimulationState *s = NewState(); Sensor(s, @"etco2", YES); Cmd(s, @"set_etco2", @50, NULL); Cmd(s, @"set_resp_rate", @0, NULL); Tick(s, 90);
        Cmd(s, @"ventilate", nil, NULL); Tick(s, 3);
        NSInteger first = [s snapshot].etco2;
        CHECK(first >= 60, @"EM-02: apnea di 90 s: la prima insufflazione porta CO2 ALTA (%ld)", (long)first);
        for (int i = 0; i < 30; i++) { Cmd(s, @"ventilate", nil, NULL); Tick(s, 6); }
        CHECK([s snapshot].etco2 < first - 10, @"EM-02: ventilando bene l'EtCO2 scende (%ld da %ld)", (long)[s snapshot].etco2, (long)first);
        SimulationState *e = NewState(); Sensor(e, @"etco2", YES); Cmd(e, @"set_resp_rate", @0, NULL); Cmd(e, @"set_etco2", @0, NULL); Tick(e, 5);
        Cmd(e, @"ventilate", nil, NULL); Tick(e, 3);
        BOOL flat = YES; for (NSNumber *x in [e snapshot].breathCo2) if (x.doubleValue != 0.0) flat = NO;
        CHECK([e snapshot].etco2 == 0 && flat, @"AE-10: EtCO2 0 (tubo in esofago): insufflazioni piatte (%ld)", (long)[e snapshot].etco2);
        SimulationState *a = NewState(); Sensor(a, @"etco2", YES); Cmd(a, @"set_etco2", @50, NULL); Cmd(a, @"set_resp_rate", @0, NULL); Tick(a, 180);
        RhythmNow(a, @"pea", NULL); Cmd(a, @"set_cpr", @YES, NULL); Tick(a, 40); Cmd(a, @"ventilate", nil, NULL); Tick(a, 3);
        CHECK([a snapshot].etco2 >= 35, @"AE-14: arresto asfittico: prime ventilazioni in RCP con EtCO2 alta (%ld)", (long)[a snapshot].etco2);
        SimulationState *f = NewState(); Sensor(f, @"etco2", YES); Tick(f, 5);
        RhythmNow(f, @"vf", NULL); Cmd(f, @"set_cpr", @YES, NULL); Tick(f, 40); Cmd(f, @"ventilate", nil, NULL); Tick(f, 3);
        CHECK([f snapshot].etco2 < 25, @"AE-14: arresto cardiaco primario: EtCO2 in RCP più bassa (%ld)", (long)[f snapshot].etco2);
    }
    // ---- AE-11: SpO2 rialzata dall'istruttore in apnea: tiene ----
    {
        SimulationState *s = NewState(); Cmd(s, @"set_resp_rate", @0, NULL); Tick(s, 120);
        NSInteger low = [s snapshot].spo2;
        Cmd(s, @"transition", (@{@"params": @{@"spo2_percent": @95}, @"duration_s": @30}), NULL); Tick(s, 32);
        CHECK([s snapshot].spo2 >= 93, @"AE-11: a fine rampa la SpO2 resta quella dell'istruttore (%ld, prima %ld)", (long)[s snapshot].spo2, (long)low);
        Tick(s, 15);
        CHECK([s snapshot].spo2 >= 93, @"AE-11: e non ricade di colpo (%ld)", (long)[s snapshot].spo2);
    }
    // ---- AE-13: EtCO2 dopo un cambio di FR: equilibrio in minuti ----
    {
        SimulationState *s = NewState(); Cmd(s, @"set_etco2", @36, NULL); Tick(s, 2); Cmd(s, @"set_resp_rate", @25, NULL); Tick(s, 40);
        CHECK([s snapshot].etco2 >= 28, @"AE-13: dopo 40 s di iperventilazione l'EtCO2 è ancora in discesa (%ld)", (long)[s snapshot].etco2);
        Tick(s, 150);
        CHECK([s snapshot].etco2 <= 25, @"AE-13: dopo ~3 min al nuovo equilibrio (%ld)", (long)[s snapshot].etco2);
    }
    // ---- EF-01 / EF-02 / EF-12-01: pacing con cattura (BAV III): ogni spike cattura, QRS DOPO lo spike, carta 12D aggiornata ----
    {
        SimulationState *s = NewState(); RhythmNow(s, @"sinus", NULL); Cmd(s, @"set_ecg_morphology", (@{@"av_block": @"third", @"escape": @"ventricular"}), NULL); Tick(s, 3);
        Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"pacer", NULL); Cmd(s, @"defib_pacer", (@{@"rate": @70, @"output_ma": @90, @"demand": @NO, @"running": @YES}), NULL);
        WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:31]; [e updateWithSnapshot:[s snapshot]];
        double tt = gNow, end = gNow + 24.0; int k = 0;
        while (tt < end) { [e ecgAt:tt lead:SLLeadII]; [e ecgAt:tt lead:SLLeadV]; [e plethAt:tt]; tt += 0.004; k++; if (k % 125 == 0) { gNow = tt; [s tickAtTime:gNow]; [e updateWithSnapshot:[s snapshot]]; } }
        gNow = end;
        SLEcg12Capture *c = [e capture12];
        const float *ii = [c lead:1]; NSInteger nii = c.sampleCount;
        double (^v)(double) = ^double(double at) { NSInteger i = (NSInteger)(at * c.fs); return (i >= 0 && i < nii) ? (double)ii[i] : 0.0; };   // paceAt: secondi dall'inizio della carta
        NSMutableArray<NSNumber *> *sp = [NSMutableArray array];
        for (NSNumber *x in c.paceAt) if (x.doubleValue > 0.2 && x.doubleValue < c.seconds - 0.6) [sp addObject:x];
        CHECK(sp.count >= 8, @"EF-12-01: carta 12D durante il pacing: spike nella carta (%lu, FC %ld)", (unsigned long)sp.count, (long)c.hr);
        double before = 0.0; int missed = 0;
        for (NSNumber *pn in sp) { double p = pn.doubleValue;
            before = MAX(before, fabs(v(p - 0.02) - v(p - 0.07)));
            double mx = 0.0; for (double x = p + 0.01; x < p + 0.12; x += 0.004) mx = MAX(mx, fabs(v(x) - v(p - 0.07)));
            if (mx < 0.5) missed++; }
        CHECK(before < 0.08, @"EF-01: prima dello spike nessuna deflessione del QRS stimolato (max %.2f mV)", before);
        CHECK(missed == 0, @"EF-02: BAV III + pacing sopra soglia: ogni spike cattura (%d su %lu senza QRS)", missed, (unsigned long)sp.count);
    }
    // ---- EF-03: PEA stretta per causa meccanica (da tachicardia), larga per le metaboliche ----
    {
        SimulationState *s = NewState(); RhythmNow(s, @"sinus_tachycardia", NULL); Cmd(s, @"set_heart_rate", @135, NULL); Tick(s, 2);
        RhythmNow(s, @"pea", NULL); Tick(s, 1);
        CHECK([s snapshot].peaNarrow && [s snapshot].heartRate >= 120, @"EF-03: PEA da tachicardia: complessi stretti e rapidi (FC %ld)", (long)[s snapshot].heartRate);
        WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:5]; [e updateWithSnapshot:[s snapshot]];
        double tt = gNow, end = gNow + 12.0; int k = 0;
        while (tt < end) { [e ecgAt:tt lead:SLLeadII]; tt += 0.004; k++; if (k % 125 == 0) { gNow = tt; [s tickAtTime:gNow]; [e updateWithSnapshot:[s snapshot]]; } }
        gNow = end;
        SLEcgReading *rd = [e capture12].reading;
        BOOL sinus = HASSTR(rd.headline, @"inusale"); for (NSString *l in rd.lines) if (HASSTR(l, @"inusale")) sinus = YES;
        CHECK(sinus, @"EF-03: la 12D descrive il ritmo che vede (%@ %@)", rd.headline, rd.lines);
        SimulationState *w = NewState(); Tick(w, 2); RhythmNow(w, @"pea", NULL); Tick(w, 1);
        CHECK(![w snapshot].peaNarrow, @"EF-03: PEA da ritmo normale/lento: larga (metabolica)");
    }
    // ---- OP-02: capnogramma a FR bassa: salita e discesa brevi, plateau lungo (non obliquo) ----
    {
        SimulationState *s = NewState(); Sensor(s, @"etco2", YES); Cmd(s, @"set_resp_rate", @6, NULL); Cmd(s, @"set_etco2", @60, NULL); Tick(s, 2);
        WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:3]; [e updateWithSnapshot:[s snapshot]];
        double t0 = gNow, rise0 = -1, rise1 = -1, fall0 = -1, fall1 = -1, prev = 0, mx = 0;
        for (double tt = t0; tt < t0 + 10.0; tt += 0.002) mx = MAX(mx, [e capnoAt:tt]);
        for (double tt = t0; tt < t0 + 10.0; tt += 0.002) {
            double c = [e capnoAt:tt];
            if (rise0 < 0 && prev < 0.1 * mx && c >= 0.1 * mx) rise0 = tt;
            if (rise0 > 0 && rise1 < 0 && c >= 0.8 * mx) rise1 = tt;
            if (rise1 > 0 && fall0 < 0 && prev >= 0.9 * mx && c < 0.9 * mx) fall0 = tt;
            if (fall0 > 0 && fall1 < 0 && c < 0.1 * mx) { fall1 = tt; break; }
            prev = c;
        }
        CHECK(IN(rise1 - rise0, 0.0, 0.35) && IN(fall1 - fall0, 0.0, 0.25) && fall0 - rise1 > 4.0,
              @"OP-02: FR 6: salita %.2f s, discesa %.2f s, plateau %.1f s (fisiologici)", rise1 - rise0, fall1 - fall0, fall0 - rise1);
    }
    // ---- Perfusione dalla PAM (richiesta utente, AE-16/OP-12): onda più piccola, «bassa perfusione», poi «---», e ritorno ----
    {
        SimulationState *s = NewState(); Tick(s, 20);
        SLSnapshot *sn = [s snapshot];
        CHECK(sn.perfusionFraction > 0.95 && !sn.lowPerfusion && sn.spo2Displayable, @"perfusione: 120/80 piena");
        Bp(s, 80, 45); Tick(s, 30); sn = [s snapshot];
        CHECK(IN(sn.perfusionFraction, 0.3, 0.55) && sn.spo2Displayable && sn.perfusionIndex < 2.5, @"perfusione: 80/45 (PAM 57) onda ridotta (%.2f, PI %.1f)", sn.perfusionFraction, sn.perfusionIndex);
        Bp(s, 60, 30); Tick(s, 4); sn = [s snapshot];
        CHECK(sn.lowPerfusion && sn.spo2Displayable && HASSTR(Msgs(s), @"BASSA PERFUSIONE"), @"perfusione: 60/30 nei primi secondi: «bassa perfusione», numero ancora presente (%@)", Msgs(s));
        Tick(s, 30); sn = [s snapshot];
        CHECK(sn.spo2WeakSignal && !sn.spo2Displayable && HASSTR(Msgs(s), @"SpO2 SEGNALE DEBOLE") && !HASSTR(Msgs(s), @"SpO2 <"),
              @"perfusione: PAM 40 per >8 s: «---», «segnale debole», nessun allarme di limite (%@)", Msgs(s));
        // forma: onda piccola ma regolare (ampiezza tra battiti entro ±10%)
        Bp(s, 72, 40); Tick(s, 30);
        WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:7]; [e updateWithSnapshot:[s snapshot]];
        double tS = gNow, tt = gNow, end = gNow + 20.0; int k = 0; NSMutableArray<NSNumber *> *pk = [NSMutableArray array]; double cur = 0.0, last = [e lastBeatAtOrBefore:tt], lo = 9.0;
        while (tt < end) {
            double v = [e plethAt:tt]; cur = MAX(cur, v); lo = MIN(lo, v);
            double b = [e lastBeatAtOrBefore:tt]; if (b > last + 0.2) { if (tt > tS + 3) [pk addObject:@(cur - lo)]; cur = 0.0; lo = 9.0; last = b; }
            tt += 0.004; k++; if (k % 125 == 0) { gNow = tt; [s tickAtTime:gNow]; [e updateWithSnapshot:[s snapshot]]; }
        }
        gNow = end;
        double mn = INFINITY, mxp = -INFINITY; for (NSNumber *x in pk) { mn = MIN(mn, x.doubleValue); mxp = MAX(mxp, x.doubleValue); }
        double ratio = pk.count ? mn / mxp : 0.0;
        CHECK(pk.count >= 10 && ratio > 0.70, @"AE-16: PA 72/40: picchi del pleth regolari (min/max %.2f su %lu battiti)", ratio, (unsigned long)pk.count);
        Bp(s, 120, 80); Tick(s, 40); sn = [s snapshot];
        CHECK(!sn.spo2WeakSignal && sn.spo2Displayable && sn.perfusionFraction > 0.9 && !sn.lowPerfusion, @"perfusione: PA di nuovo 120/80: tutto torna");
        // ampiezza dell'onda: 80/45 visibilmente più piccola che a 120/80
        double (^ampAt)(int, int) = ^double(int a, int b) {
            Bp(s, a, b); Tick(s, 30);
            WaveformEngine *e2 = [[WaveformEngine alloc] initWithSeed:8]; [e2 updateWithSnapshot:[s snapshot]];
            double t2 = gNow, mx2 = -9.0, mn2 = 9.0; int j = 0;
            while (t2 < gNow + 8.0) { double v = [e2 plethAt:t2]; if (t2 > gNow + 2) { mx2 = MAX(mx2, v); mn2 = MIN(mn2, v); } t2 += 0.004; j++; if (j % 125 == 0) [e2 updateWithSnapshot:[s snapshot]]; }
            gNow = t2;
            return mx2 - mn2;
        };
        double aN = ampAt(120, 80), aL = ampAt(80, 45);
        CHECK(aL < aN * 0.6, @"perfusione: ampiezza del pleth a 80/45 = %.2f contro %.2f a 120/80", aL, aN);
        SimulationState *f = NewState(); Cmd(f, @"set_spo2_low_perfusion", @YES, NULL); Tick(f, 2);
        CHECK([f snapshot].lowPerfusion && [f snapshot].perfusionFraction <= 0.35, @"perfusione: l'opzione manuale «bassa perfusione» ha la precedenza");
    }
    // ---- AE-09: SYNC: SHOCK rilasciato prima dell'onda R = scarica non erogata (la carica resta) ----
    {
        SimulationState *s = NewState(); RhythmNow(s, @"afib", NULL); Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"manual", NULL); Cmd(s, @"defib_energy", @120, NULL); Cmd(s, @"defib_sync", @YES, NULL);
        Cmd(s, @"defib_charge", nil, NULL); Tick(s, 6); Cmd(s, @"defib_shock", nil, NULL);
        CHECK([s snapshot].defib.syncPending, @"AE-09: SYNC: scarica in attesa dell'onda R (premessa)");
        Cmd(s, @"defib_shock_release", nil, NULL);
        SLDefibInfo *d = [s snapshot].defib;
        CHECK(!d.syncPending && d.shockCount == 0 && d.charge == SLChargeReady, @"AE-09: rilasciato prima della R: niente scarica, carica pronta");
        [s defibRWaveAt:gNow + 0.2];
        CHECK([s snapshot].defib.shockCount == 0, @"AE-09: l'onda R dopo il rilascio non scarica");
    }
}
