// 05/12/2026 — modulo FARMACI (SFDrugs + SimulationState+Drugs): scostamenti nel tempo sommati ai valori dell'istruttore,
// contesto clinico, combinazioni, pausa, stop, registro (tempi critici). Regole: INVENTARIO_porting/FARMACI.md.
#import "Support.h"
#import "Tests.h"
#import "SFSessionLog.h"
#import "SFDrugs.h"
#import "APIController.h"

static BOOL Give(SimulationState *s, NSDictionary *v, NSString **err) {
    NSMutableDictionary *d = [v mutableCopy]; d[@"command"] = @"give_drug"; return Apply(s, d, err);
}
static NSDictionary *Drugs(SimulationState *s) { return [s stateDictionary][@"drugs"]; }
static NSDictionary *First(SimulationState *s) { return AT(Drugs(s)[@"active"], 0); }

void testFarmaci0512(void) {
    // 0) senza farmaci lo stato non cambia (parità con Android)
    {
        SimulationState *s = NewState(); Tick(s, 2);
        CHECK(!HAS([s stateDictionary], @"drugs"), @"senza farmaci nessuna chiave drugs");
        CHECK([SFDrugs catalog].count >= 14, @"catalogo: %lu farmaci", (unsigned long)[SFDrugs catalog].count);
        NSString *e = nil;
        CHECK(!Give(s, @{@"drug": @"aspirina"}, &e) && HASSTR(e, @"allowed"), @"farmaco sconosciuto rifiutato (%@)", e);
        CHECK(!Give(s, @{@"drug": @"atropina", @"dose": @7}, &e) && HASSTR(e, @"dose"), @"dose non prevista rifiutata (%@)", e);
        CHECK(!Apply(s, @{@"command": @"stop_drug", @"id": @99}, &e), @"stop di un id inesistente rifiutato");
        APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}];
        api.clock = ^NSTimeInterval { return gNow; };
        SLHTTPResponse *r = [api handle:CReq(@"GET", @"/api/v1/drugs", nil, @"web-A", @"Web", nil)];
        CHECK(r.status == 200 && COUNT(J(r)[@"drugs"]) == (NSInteger)[SFDrugs catalog].count, @"GET /api/v1/drugs: catalogo (%ld)", (long)r.status);
        r = [api handle:CReq(@"POST", @"/api/v1/command", @"{\"command\":\"give_drug\",\"drug\":\"metoprololo\",\"dose\":5}", @"web-A", @"Web", nil)];
        CHECK(r.status == 200 && COUNT(G(J(r)[@"state"], @"drugs")[@"active"]) == 1, @"POST give_drug via API (%ld %@)", (long)r.status, J(r)[@"error"]);
    }
    // 1) atropina 0,5 mg nella bradicardia sinusale: latenza, salita, picco; il valore impostato non cambia
    {
        SimulationState *s = NewState(); RhythmNow(s, @"sinus_bradycardia", NULL); Cmd(s, @"set_heart_rate", @40, NULL); Tick(s, 20);
        CHECK(Give(s, @{@"drug": @"atropina", @"dose": @"0.5"}, NULL), @"atropina data");
        Tick(s, 20);
        CHECK([s snapshot].heartRate <= 41 && EQ(G(First(s), @"phase"), @"latency"), @"atropina: a 20 s ancora latenza (%ld, %@)", (long)[s snapshot].heartRate, G(First(s), @"phase"));
        NSInteger prev = [s snapshot].monDisplayedHeartRate, maxStep = 0;
        for (int i = 0; i < 400; i++) { Tick(s, 0.5); NSInteger h = [s snapshot].monDisplayedHeartRate; if (prev >= 0 && h >= 0) maxStep = MAX(maxStep, labs(h - prev)); prev = h; }
        NSInteger hr = [s snapshot].heartRate;
        CHECK(IN(hr, 52, 65), @"atropina 0,5 mg: FC ~ +15-20 al picco (%ld)", (long)hr);
        CHECK(maxStep <= 4, @"FC a schermo senza salti (passo massimo %ld)", (long)maxStep);
        CHECK(INTV([s stateDictionary][@"heart_rate_bpm"]) == 40, @"lo stato espone la FC IMPOSTATA (%@)", [s stateDictionary][@"heart_rate_bpm"]);
        CHECK(EQ(G(First(s), @"phase"), @"peak") && INTV(G(G(Drugs(s), @"effective"), @"hr")) == hr, @"fase picco, effettivi (%@)", Drugs(s));
        CHECK(Give(s, @{@"drug": @"atropina", @"dose": @1}, NULL), @"seconda dose");
        Tick(s, 240);
        NSInteger hr2 = [s snapshot].heartRate;
        CHECK(hr2 > hr && hr2 <= 80, @"atropina cumulativa con saturazione (%ld -> %ld)", (long)hr, (long)hr2);
    }
    // 2) atropina nel BAV 3° grado: quasi nessun effetto; non responder: nessuno
    {
        SimulationState *s = NewState(); RhythmNow(s, @"sinus", NULL);
        Cmd(s, @"set_ecg_morphology", (@{@"av_block": @"third", @"escape": @"ventricular"}), NULL); Tick(s, 3);
        NSInteger h0 = [s snapshot].heartRate;
        Give(s, @{@"drug": @"atropina", @"dose": @1}, NULL); Tick(s, 240);
        CHECK([s snapshot].heartRate - h0 <= 4, @"BAV 3°: atropina quasi inefficace (%ld -> %ld)", (long)h0, (long)[s snapshot].heartRate);
        CHECK(HASSTR(G(First(s), @"cue"), @"pacing"), @"BAV 3°: suggerimento all'istruttore (%@)", G(First(s), @"cue"));
        SimulationState *t = NewState(); RhythmNow(t, @"sinus_bradycardia", NULL); Cmd(t, @"set_heart_rate", @40, NULL);
        Give(t, @{@"drug": @"atropina", @"dose": @1, @"response": @"non_responder"}, NULL); Tick(t, 240);
        CHECK([t snapshot].heartRate == 40, @"cuore denervato: nessuna risposta (%ld)", (long)[t snapshot].heartRate);
    }
    // 3) pausa: il tempo dei farmaci si ferma; interruzione di un bolo = sfuma
    {
        SimulationState *s = NewState(); Tick(s, 2);
        Give(s, @{@"drug": @"fentanyl", @"dose": @100}, NULL); Tick(s, 60);
        NSInteger el = INTV(G(First(s), @"elapsed_s"));
        Cmd(s, @"set_simulation_running", @NO, NULL);
        for (int i = 0; i < 1200; i++) { gNow += 0.5; [s tickAtTime:gNow]; }
        CHECK(INTV(G(First(s), @"elapsed_s")) == el, @"pausa: tempo del farmaco fermo (%ld / %@)", (long)el, G(First(s), @"elapsed_s"));
        Cmd(s, @"set_simulation_running", @YES, NULL); Tick(s, 10);
        CHECK(IN(INTV(G(First(s), @"elapsed_s")), el + 9, el + 11), @"ripresa: riparte da dove era (%@)", G(First(s), @"elapsed_s"));
        Tick(s, 200);
        NSInteger rr = [s snapshot].respRate;
        CHECK(rr < 16 && [s snapshot].etco2 > 35, @"fentanyl: FR giù, EtCO2 su (%ld, %ld)", (long)rr, (long)[s snapshot].etco2);
        Apply(s, @{@"command": @"stop_drug", @"id": G(First(s), @"id")}, NULL); Tick(s, 30);
        CHECK([s snapshot].respRate == 16 && COUNT(Drugs(s)[@"active"]) == 0, @"interrotto: effetto sparito (%ld)", (long)[s snapshot].respRate);
    }
    // 4) oppioide + naloxone: inversione in 1-2 min e ri-sedazione quando il naloxone si esaurisce (accelerato)
    {
        SimulationState *s = NewState(); SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s];
        Cmd(s, @"start_scenario", nil, NULL); s.devicePowered = YES; [lg observe];
        Give(s, @{@"drug": @"morfina", @"dose": @10, @"response": @"grave"}, NULL); Tick(s, 1200); [lg observe];
        NSInteger rr0 = [s snapshot].respRate;
        CHECK(rr0 <= 6, @"morfina 10 mg grave: bradipnea (%ld)", (long)rr0);
        Give(s, @{@"drug": @"naloxone", @"dose": @"0.4", @"response": @"accelerata"}, NULL); Tick(s, 150); [lg observe];
        CHECK([s snapshot].respRate >= 14, @"naloxone: FR ripristinata in ~2 min (%ld)", (long)[s snapshot].respRate);
        Tick(s, 600); [lg observe];
        CHECK([s snapshot].respRate <= 8, @"ri-sedazione dopo l'esaurimento del naloxone (%ld)", (long)[s snapshot].respRate);
        CHECK(LogHas(lg, @"Morfina 10 mg EV") && LogHas(lg, @"Naloxone 0,4 mg EV") && LogHas(lg, @"ri-sedazione"), @"registro: somministrazioni e ri-sedazione");
    }
    // 5) noradrenalina: titolazione e stop graduale
    {
        SimulationState *s = NewState(); Cmd(s, @"set_bp", (@{@"systolic": @80, @"diastolic": @45}), NULL); Tick(s, 2);
        Give(s, @{@"drug": @"noradrenalina", @"dose": @"0.1"}, NULL); Tick(s, 30);
        CHECK([s snapshot].systolic <= 81, @"noradrenalina: latenza (%ld)", (long)[s snapshot].systolic);
        Tick(s, 420);
        NSInteger s1 = [s snapshot].systolic;
        CHECK(IN(s1, 95, 115) && EQ(G(First(s), @"phase"), @"steady"), @"noradrenalina 0,1: PAs su di ~20 a regime (%ld, %@)", (long)s1, G(First(s), @"phase"));
        Give(s, @{@"drug": @"noradrenalina", @"dose": @"0.3"}, NULL); Tick(s, 420);
        CHECK([s snapshot].systolic > s1 + 10 && COUNT(Drugs(s)[@"active"]) == 1, @"titolazione sulla stessa infusione (%ld)", (long)[s snapshot].systolic);
        Apply(s, @{@"command": @"stop_drug", @"all": @YES}, NULL); Tick(s, 90);
        CHECK([s snapshot].systolic > 90 && EQ(G(First(s), @"phase"), @"offset"), @"stop: calo graduale (%ld)", (long)[s snapshot].systolic);
        Tick(s, 900);
        CHECK(IN([s snapshot].systolic, 80, 82) && COUNT(Drugs(s)[@"active"]) == 0, @"stop: torna al valore impostato (%ld)", (long)[s snapshot].systolic);
        // NIBP misura la PA effettiva
        Give(s, @{@"drug": @"noradrenalina", @"dose": @"0.2"}, NULL); Tick(s, 480); RunNibp(s);
        CHECK([s snapshot].nibpLastSystolic > 95, @"NIBP: PA con il farmaco (%ld)", (long)[s snapshot].nibpLastSystolic);
    }
    // 6) amiodarone in FA: frequenza giù, conversione a scelta dell'istruttore
    {
        SimulationState *s = NewState(); RhythmNow(s, @"afib", NULL); Cmd(s, @"set_heart_rate", @150, NULL); Tick(s, 2);
        Give(s, @{@"drug": @"amiodarone", @"dose": @300, @"response": @"converte"}, NULL); Tick(s, 600);
        CHECK([s snapshot].heartRate < 140 && EQ([s snapshot].rhythm, @"afib"), @"amiodarone: FC della FA giù (%ld)", (long)[s snapshot].heartRate);
        Tick(s, 360);
        CHECK(EQ([s snapshot].rhythm, @"sinus"), @"amiodarone «converte»: ritmo sinusale (%@)", [s snapshot].rhythm);
    }
    // 7) bolo di liquidi: responder e sovraccarico
    {
        SimulationState *s = NewState(); Cmd(s, @"set_bp", (@{@"systolic": @85, @"diastolic": @50}), NULL); Cmd(s, @"set_heart_rate", @120, NULL); Tick(s, 2);
        Give(s, @{@"drug": @"liquidi", @"dose": @500}, NULL); Tick(s, 960);
        CHECK([s snapshot].systolic >= 98 && [s snapshot].heartRate <= 114, @"liquidi responder (%ld, %ld)", (long)[s snapshot].systolic, (long)[s snapshot].heartRate);
        SimulationState *t = NewState(); Tick(t, 2);
        Give(t, @{@"drug": @"liquidi", @"dose": @500, @"response": @"sovraccarico"}, NULL); Tick(t, 960);
        CHECK([t snapshot].spo2 <= 95 && [t snapshot].systolic == 120, @"liquidi nel cardiogeno: SpO2 giù, PA ferma (%ld, %ld)", (long)[t snapshot].spo2, (long)[t snapshot].systolic);
    }
    // 8) arresto: adrenalina e amiodarone nel registro con i testi letti dai tempi critici; nessun effetto sui valori
    {
        SimulationState *s = NewState(); SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s];
        Cmd(s, @"start_scenario", nil, NULL); s.devicePowered = YES; [lg observe];
        Tick(s, 10); RhythmNow(s, @"asystole", NULL); [lg observe]; Tick(s, 30);
        Give(s, @{@"drug": @"adrenalina"}, NULL); Tick(s, 2); [lg observe];
        Give(s, @{@"drug": @"amiodarone", @"dose": @150}, NULL); Tick(s, 2); [lg observe];
        Give(s, @{@"drug": @"adrenalina_inf", @"dose": @"0.05"}, NULL); Tick(s, 2); [lg observe];
        CHECK(LogHas(lg, @"Adrenalina 1 mg EV/IO") && LogHas(lg, @"Amiodarone 150 mg") && LogHas(lg, @"Infusione di adrenalina"), @"registro dei farmaci in arresto");
        NSDictionary *ep = AT([lg summary][@"critical"][@"episodes"], 0);
        NSInteger nAdr = 0;
        for (NSDictionary *r in ep[@"rows"]) { if (EQ(r[@"id"], @"adrenaline") && !EQ(r[@"status"], @"none")) nAdr++; }
        CHECK(nAdr == 1, @"tempi critici: adrenalina riconosciuta (%@)", ep[@"rows"]);
        NSInteger nDrug = 0; for (NSDictionary *d in [lg entriesSince:0]) if ([d[@"k"] isEqual:@"drug"] && [[d[@"text"] lowercaseString] hasPrefix:@"adrenalina"]) nDrug++;
        CHECK(nDrug == 1, @"l'infusione di adrenalina NON conta come dose da arresto (%ld)", (long)nDrug);
    }
    // 9) torsione di punta + magnesio (solo se il ritmo esiste nel cuore)
    if ([[SimulationState supportedRhythms] containsObject:@"torsades"]) {
        SimulationState *s = NewState(); RhythmNow(s, @"torsades", NULL); Tick(s, 2);
        Give(s, @{@"drug": @"magnesio"}, NULL); Tick(s, 150);
        CHECK(!EQ([s snapshot].rhythm, @"torsades"), @"magnesio: torsione soppressa (%@)", [s snapshot].rhythm);
    }
    // 10) evento farmaco segnato a monitor (tasto evento del dispositivo) = somministrazione; doppioni monitor/regia entro 60 s
    //     contati una volta, in tutti e due gli ordini; oltre la finestra due dosi
    {
        SimulationState *s = NewState(); SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s];
        Cmd(s, @"start_scenario", nil, NULL); s.devicePowered = YES; [lg observe];
        Tick(s, 10); RhythmNow(s, @"vf", NULL); [lg observe]; Tick(s, 20);
        Cmd(s, @"defib_event", @"Adrenalina 1 mg", NULL); Tick(s, 1); [lg observe];          // monitor prima
        Give(s, @{@"drug": @"adrenalina"}, NULL); Tick(s, 1); [lg observe];                  // poi il controller: doppione
        CHECK(COUNT(Drugs(s)[@"active"]) == 1 && EQ(G(First(s), @"source"), @"monitor") && EQ(G(First(s), @"also"), @"regia"), @"monitor poi regia: una dose, fonti (%@)", Drugs(s)[@"active"]);
        Give(s, @{@"drug": @"amiodarone", @"dose": @300}, NULL); Tick(s, 30); [lg observe];  // regia prima
        Cmd(s, @"defib_event", @"Amiodarone 300 mg", NULL); Tick(s, 1); [lg observe];        // poi il monitor: doppione
        CHECK(COUNT(Drugs(s)[@"active"]) == 2, @"regia poi monitor: una dose di amiodarone (%@)", Drugs(s)[@"active"]);
        Tick(s, 240); Cmd(s, @"defib_event", @"Adrenalina 1 mg", NULL); Tick(s, 1); [lg observe];   // oltre 60 s: dose nuova
        Cmd(s, @"defib_event", @"Amiodarone 300 mg", NULL); Tick(s, 1); [lg observe];                // seconda amiodarone: 150 mg
        NSInteger nAdr = 0, nAmio = 0, nDup = 0; BOOL a150 = NO;
        for (NSDictionary *d in [lg entriesSince:0]) {
            NSString *l = [d[@"text"] lowercaseString];
            if ([d[@"k"] isEqual:@"drug"] && [l hasPrefix:@"adrenalina"]) nAdr++;
            if ([d[@"k"] isEqual:@"drug"] && [l containsString:@"amiodarone"]) { nAmio++; if ([l containsString:@"150"]) a150 = YES; }
            if ([d[@"tag"] isEqual:@"drug_dup"]) nDup++;
        }
        CHECK(nAdr == 2 && nAmio == 2 && a150 && nDup == 2, @"registro: 2 adrenaline, 2 amiodarone (2ª 150 mg), 2 doppioni (%ld %ld %d %ld)", (long)nAdr, (long)nAmio, a150, (long)nDup);
        CHECK(LogHas(lg, @"Segnato anche a monitor") && LogHas(lg, @"Dato anche dal controller") && LogHas(lg, @"segnata a monitor"), @"registro: fonti annotate");
        NSDictionary *ep = AT([lg summary][@"critical"][@"episodes"], 0); NSInteger r300 = 0, r150 = 0;
        for (NSDictionary *r in ep[@"rows"]) { if (EQ(r[@"id"], @"amiodarone_300")) r300++; if (EQ(r[@"id"], @"amiodarone_150")) r150++; }
        CHECK(r300 == 1 && r150 == 1, @"tempi critici: amiodarone 300 e 150 una volta ciascuna (%@)", ep[@"rows"]);
        // effetto identico: atropina dal monitor in bradicardia
        SimulationState *t = NewState(); RhythmNow(t, @"sinus_bradycardia", NULL); Cmd(t, @"set_heart_rate", @40, NULL);
        SimulationState *u = NewState(); RhythmNow(u, @"sinus_bradycardia", NULL); Cmd(u, @"set_heart_rate", @40, NULL);
        Cmd(t, @"defib_event", @"Atropina 0,5 mg", NULL); Give(u, @{@"drug": @"atropina", @"dose": @"0.5"}, NULL);
        Tick(t, 200); Tick(u, 0); gNow -= 200; Tick(u, 200);
        CHECK([t snapshot].heartRate == [u snapshot].heartRate && [t snapshot].heartRate > 50, @"atropina dal monitor = dal controller (%ld / %ld)", (long)[t snapshot].heartRate, (long)[u snapshot].heartRate);
        Cmd(t, @"defib_event", @"Lidocaina 100 mg", NULL);
        CHECK(COUNT(Drugs(t)[@"active"]) == 1, @"lidocaina: solo evento del dispositivo");
    }
    // 11) voci rapide «farmaco» del registro (regia web, controller) = give_drug, doppioni contati una volta
    {
        SimulationState *s = NewState(); SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s];
        Cmd(s, @"start_scenario", nil, NULL); s.devicePowered = YES; [lg observe];
        Tick(s, 10); RhythmNow(s, @"vf", NULL); [lg observe]; Tick(s, 20);
        NSDictionary *e = [lg add:@"drug" text:@"Adrenalina 1 mg" tag:nil by:@"Regia"];
        CHECK(e && [e[@"k"] isEqual:@"drug"] && COUNT(Drugs(s)[@"active"]) == 1, @"voce rapida adrenalina = somministrazione (%@)", e);
        Tick(s, 5); Give(s, @{@"drug": @"adrenalina"}, NULL); Tick(s, 1); [lg observe];
        Cmd(s, @"defib_event", @"Adrenalina 1 mg", NULL); Tick(s, 1); [lg observe];
        [lg add:@"drug" text:@"Amiodarone 150 mg" tag:nil by:@"Regia"]; Tick(s, 1); [lg observe];
        NSInteger nAdr = 0, nAmio = 0; BOOL a150 = NO;
        for (NSDictionary *d in [lg entriesSince:0]) { NSString *l = [d[@"text"] lowercaseString];
            if ([d[@"k"] isEqual:@"drug"] && [l hasPrefix:@"adrenalina"]) nAdr++;
            if ([d[@"k"] isEqual:@"drug"] && [l containsString:@"amiodarone"]) { nAmio++; a150 = [l containsString:@"150"]; } }
        CHECK(nAdr == 1 && nAmio == 1 && a150 && COUNT(Drugs(s)[@"active"]) == 2, @"voce rapida + pannello + monitor entro 60 s: una adrenalina; amiodarone 150 dalla voce (%ld %ld %d)", (long)nAdr, (long)nAmio, a150);
        CHECK([lg add:@"drug" text:@"Altro farmaco: lidocaina" tag:nil by:@"Regia"] != nil, @"voce rapida non riconosciuta: solo registro");
    }
}
