// 05/12/2026 — matrice farmaco × situazione clinica (INVENTARIO_porting/FARMACI.md, «Matrice»): ogni farmaco anche dove NON
// va usato deve fare l'effetto della realtà (o l'approssimazione dichiarata). Tabella guidata: situazione, farmaco, dose,
// risposta, secondi dopo la dose, attese sugli scostamenti (effettivo − impostato) o sul ritmo.
// Codici: «+» ≥ +3 · «++» ≥ +15 · «-» ≤ −3 · «--» ≤ −10 · «0» |Δ| ≤ 2 · «~» |Δ| ≤ 10 · «=x» ritmo x dopo il tempo.
#import "Support.h"
#import "Tests.h"

static SimulationState *Situazione(NSString *k) {
    SimulationState *s = NewState(); Tick(s, 2);
    if ([k isEqual:@"tachi"]) RhythmNow(s, @"sinus_tachycardia", NULL);
    else if ([k isEqual:@"bradi"]) { RhythmNow(s, @"sinus_bradycardia", NULL); Cmd(s, @"set_heart_rate", @40, NULL); }
    else if ([k isEqual:@"bav2"]) { RhythmNow(s, @"sinus_bradycardia", NULL); Cmd(s, @"set_ecg_morphology", @{@"av_block": @"mobitz2"}, NULL); }
    else if ([k isEqual:@"bav3"]) Cmd(s, @"set_ecg_morphology", (@{@"av_block": @"third", @"escape": @"ventricular"}), NULL);
    else if ([k isEqual:@"fa"]) { RhythmNow(s, @"afib", NULL); Cmd(s, @"set_heart_rate", @140, NULL); }
    else if ([k isEqual:@"flutter"]) RhythmNow(s, @"atrial_flutter", NULL);
    else if ([k isEqual:@"tpsv"]) RhythmNow(s, @"svt", NULL);
    else if ([k isEqual:@"tv_polso"]) RhythmNow(s, @"vt_pulse", NULL);
    else if ([k isEqual:@"fv"] || [k isEqual:@"asistolia"] || [k isEqual:@"pea"] || [k isEqual:@"torsione"])
        RhythmNow(s, @{@"fv": @"vf", @"asistolia": @"asystole", @"pea": @"pea", @"torsione": @"torsades"}[k], NULL);
    else if ([k isEqual:@"rosc"]) { RhythmNow(s, @"vf", NULL); Tick(s, 30); RhythmNow(s, @"sinus", NULL); }
    else if ([k isEqual:@"ipovolemia"]) { RhythmNow(s, @"sinus_tachycardia", NULL); Cmd(s, @"set_heart_rate", @125, NULL); Cmd(s, @"set_bp", (@{@"systolic": @80, @"diastolic": @50}), NULL); }
    else if ([k isEqual:@"cardiogeno"]) { Cmd(s, @"set_heart_rate", @100, NULL); Cmd(s, @"set_bp", (@{@"systolic": @80, @"diastolic": @55}), NULL); Cmd(s, @"set_spo2", @92, NULL); }
    else if ([k isEqual:@"ipertensione"]) Cmd(s, @"set_bp", (@{@"systolic": @190, @"diastolic": @110}), NULL);
    else if ([k isEqual:@"oppioidi"]) { Apply(s, @{@"command": @"give_drug", @"drug": @"morfina", @"dose": @10, @"response": @"grave"}, NULL); Tick(s, 1200); }
    Tick(s, 2);
    return s;
}

static NSDictionary *Delta(SimulationState *s) {
    NSDictionary *st = [s stateDictionary], *e = st[@"drugs"][@"effective"];
    if (!e) return @{@"hr": @0, @"sys": @0, @"dia": @0, @"rr": @0, @"etco2": @0, @"spo2": @0};
    NSDictionary *set = @{@"hr": st[@"heart_rate_bpm"], @"sys": st[@"systolic_mmhg"], @"dia": st[@"diastolic_mmhg"], @"rr": st[@"respiratory_rate_rpm"], @"etco2": st[@"etco2_mmhg"], @"spo2": st[@"spo2_percent"]};
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *k in set) d[k] = @(INTV(e[k]) - INTV(set[k]));
    return d;
}

static BOOL Ok(NSString *code, NSInteger v) {
    if ([code isEqual:@"++"]) return v >= 15;
    if ([code isEqual:@"--"]) return v <= -10;
    if ([code isEqual:@"+"]) return v >= 3;
    if ([code isEqual:@"-"]) return v <= -3;
    if ([code isEqual:@"0"]) return labs(v) <= 2;
    if ([code isEqual:@"~"]) return labs(v) <= 10;
    return NO;
}

void testFarmaciMatrice0512(void) {
    // situazione, farmaco, dose, risposta (nil = di serie), secondi, attese
    NSArray *M = @[
        // --- atropina 1 mg ---
        @[@"normale", @"atropina", @"1", @"", @240, @"hr:+ sys:0"],           // sano: tachicardia
        @[@"tachi", @"atropina", @"1", @"", @240, @"hr:~"],                   // già tachicardico: poco
        @[@"bradi", @"atropina", @"1", @"", @240, @"hr:++"],                  // indicazione
        @[@"bav2", @"atropina", @"1", @"", @240, @"hr:0"],                    // Mobitz II: inefficace
        @[@"bav3", @"atropina", @"1", @"", @240, @"hr:0"],                    // BAV 3° infranodale: inefficace
        @[@"fa", @"atropina", @"1", @"", @240, @"hr:~"],
        @[@"tpsv", @"atropina", @"1", @"", @240, @"hr:0"],
        @[@"tv_polso", @"atropina", @"1", @"", @240, @"hr:0"],
        @[@"fv", @"atropina", @"1", @"", @240, @"hr:0 sys:0 =vf"],
        @[@"asistolia", @"atropina", @"1", @"", @240, @"hr:0 =asystole"],
        @[@"cardiogeno", @"atropina", @"1", @"", @240, @"hr:+"],
        // --- amiodarone 300 mg ---
        @[@"normale", @"amiodarone", @"300", @"", @600, @"hr:- sys:-"],      // sinusale: lieve bradicardia e ipotensione
        @[@"bradi", @"amiodarone", @"300", @"", @900, @"hr:-"],              // peggiora la bradicardia
        @[@"fa", @"amiodarone", @"300", @"", @900, @"hr:--"],
        @[@"flutter", @"amiodarone", @"300", @"", @900, @"hr:--"],
        @[@"tpsv", @"amiodarone", @"300", @"", @900, @"hr:-"],
        @[@"tv_polso", @"amiodarone", @"300", @"", @900, @"hr:--"],
        @[@"cardiogeno", @"amiodarone", @"300", @"", @600, @"sys:--"],       // ipoteso: calo maggiore
        @[@"fa", @"amiodarone", @"300", @"converte", @960, @"=sinus"],
        @[@"tv_polso", @"amiodarone", @"300", @"converte", @660, @"=sinus"],
        @[@"fv", @"amiodarone", @"300", @"converte", @960, @"=vf hr:0"],     // in arresto nessuna conversione automatica
        @[@"rosc", @"amiodarone", @"300", @"", @600, @"hr:- sys:-"],
        // --- metoprololo 5 mg ---
        @[@"normale", @"metoprololo", @"5", @"", @900, @"hr:-- sys:-"],
        @[@"tachi", @"metoprololo", @"5", @"", @900, @"hr:--"],
        @[@"bradi", @"metoprololo", @"5", @"", @900, @"hr:- sys:-"],          // peggiora
        @[@"bav3", @"metoprololo", @"5", @"", @900, @"hr:-"],
        @[@"fa", @"metoprololo", @"5", @"", @900, @"hr:--"],
        @[@"tv_polso", @"metoprololo", @"5", @"", @900, @"hr:0"],
        @[@"cardiogeno", @"metoprololo", @"5", @"", @900, @"hr:-- sys:--"],   // peggiora
        @[@"ipertensione", @"metoprololo", @"5", @"", @900, @"sys:-"],
        // --- magnesio 2 g ---
        @[@"torsione", @"magnesio", @"2", @"", @150, @"=sinus"],
        @[@"torsione", @"magnesio", @"2", @"non_termina", @150, @"=torsades"],
        @[@"fv", @"magnesio", @"2", @"", @150, @"=vf"],                       // TV/FV non da torsione: nessun effetto
        @[@"normale", @"magnesio", @"2", @"", @150, @"sys:- hr:0"],
        // --- liquidi 500 mL ---
        @[@"ipovolemia", @"liquidi", @"500", @"", @960, @"sys:++ hr:-"],
        @[@"normale", @"liquidi", @"500", @"", @960, @"sys:~ hr:0"],         // normovolemico: minimo
        @[@"ipertensione", @"liquidi", @"500", @"", @960, @"sys:~"],
        @[@"cardiogeno", @"liquidi", @"500", @"sovraccarico", @960, @"sys:0 spo2:- rr:+"],
        @[@"cardiogeno", @"liquidi", @"500", @"non_responder", @960, @"sys:~ spo2:0"],
        @[@"fv", @"liquidi", @"500", @"", @960, @"sys:0 =vf"],
        // --- noradrenalina 0,2 / adrenalina inf 0,1 ---
        @[@"ipovolemia", @"noradrenalina", @"0.2", @"", @480, @"sys:++"],
        @[@"cardiogeno", @"noradrenalina", @"0.2", @"", @480, @"sys:++"],
        @[@"ipertensione", @"noradrenalina", @"0.2", @"", @480, @"sys:++"],  // la alza ancora (pericoloso)
        @[@"normale", @"noradrenalina", @"0.2", @"refrattario", @480, @"sys:+"],
        @[@"fv", @"noradrenalina", @"0.2", @"", @480, @"sys:0 =vf"],
        @[@"normale", @"adrenalina_inf", @"0.1", @"", @480, @"sys:++ hr:++"],
        @[@"bradi", @"adrenalina_inf", @"0.1", @"", @480, @"hr:++"],
        // --- nitroglicerina ---
        @[@"normale", @"nitroglicerina", @"0.4", @"", @400, @"sys:-- hr:+"],
        @[@"ipovolemia", @"nitroglicerina", @"0.4", @"", @400, @"sys:--"],   // ipotensione grave (vedi il confronto sotto)
        @[@"ipertensione", @"nitroglicerina", @"0.4", @"", @400, @"sys:--"],
        @[@"ipertensione", @"nitroglicerina_inf", @"50", @"", @400, @"sys:--"],
        // --- adrenalina 1 mg ---
        @[@"normale", @"adrenalina", @"1", @"", @90, @"hr:++ sys:++"],      // crisi ipertensiva, tachicardia marcata
        @[@"fv", @"adrenalina", @"1", @"", @120, @"hr:0 sys:0 =vf"],          // nessun ROSC automatico
        @[@"asistolia", @"adrenalina", @"1", @"", @120, @"=asystole"],
        @[@"pea", @"adrenalina", @"1", @"", @120, @"=pea"],
        // --- oppioidi e sedativi ---
        @[@"normale", @"morfina", @"10", @"", @1200, @"rr:- etco2:+ spo2:-"],
        @[@"normale", @"fentanyl", @"100", @"", @300, @"rr:- etco2:+"],
        @[@"normale", @"midazolam", @"5", @"", @300, @"rr:- sys:-"],
        @[@"normale", @"propofol", @"2", @"", @120, @"rr:-- sys:--"],
        @[@"ipovolemia", @"propofol", @"2", @"", @120, @"sys:--"],
        @[@"oppioidi", @"fentanyl", @"100", @"", @300, @"rr:--"],          // si somma alla morfina (FR al minimo 4)
        // --- naloxone 0,4 mg ---
        @[@"normale", @"naloxone", @"0.4", @"", @150, @"rr:0 hr:0 sys:0"],    // senza oppioidi: nessun effetto
        @[@"oppioidi", @"naloxone", @"0.4", @"", @150, @"rr:0 etco2:0"],      // morfina antagonizzata (Δ annullato)
    ];
    for (NSArray *r in M) {
        SimulationState *s = Situazione(r[0]);
        NSMutableDictionary *g = [@{@"command": @"give_drug", @"drug": r[1], @"dose": r[2]} mutableCopy];
        if ([r[3] length]) g[@"response"] = r[3];
        NSString *err = nil;
        if (!Apply(s, g, &err)) { CHECK(NO, @"%@ in %@: rifiutato (%@)", r[1], r[0], err); continue; }
        Tick(s, [r[4] doubleValue]);
        NSDictionary *d = Delta(s);
        for (NSString *e in [r[5] componentsSeparatedByString:@" "]) {
            if ([e hasPrefix:@"="]) { CHECK(EQ([s snapshot].rhythm, [e substringFromIndex:1]), @"%@ %@ in %@: ritmo %@ (atteso %@)", r[1], r[2], r[0], [s snapshot].rhythm, [e substringFromIndex:1]); continue; }
            NSArray *kv = [e componentsSeparatedByString:@":"];
            NSInteger v = INTV(d[kv[0]]);
            CHECK(Ok(kv[1], v), @"%@ %@ (%@) in %@: Δ%@ = %ld, atteso «%@»", r[1], r[2], [r[3] length] ? r[3] : @"di serie", r[0], kv[0], (long)v, kv[1]);
        }
    }
    // confronti: la nitroglicerina e il propofol abbassano di più la PA dell'ipoteso; midazolam non è antagonizzato dal naloxone
    {
        SimulationState *a = Situazione(@"normale"), *b = Situazione(@"ipovolemia");
        for (SimulationState *s in @[a, b]) Apply(s, @{@"command": @"give_drug", @"drug": @"nitroglicerina"}, NULL);
        Tick(a, 400); Tick(b, 400);
        CHECK(INTV(Delta(b)[@"sys"]) < INTV(Delta(a)[@"sys"]) - 5, @"nitroglicerina: calo maggiore nell'ipoteso (%@ / %@)", Delta(b)[@"sys"], Delta(a)[@"sys"]);
        SimulationState *m = Situazione(@"normale");
        Apply(m, @{@"command": @"give_drug", @"drug": @"midazolam", @"dose": @5}, NULL); Tick(m, 240);
        NSInteger rr0 = INTV(Delta(m)[@"rr"]);
        Apply(m, @{@"command": @"give_drug", @"drug": @"naloxone", @"dose": @"0.4"}, NULL); Tick(m, 150);
        CHECK(rr0 <= -3 && INTV(Delta(m)[@"rr"]) <= -3, @"naloxone non antagonizza il midazolam (%ld → %@)", (long)rr0, Delta(m)[@"rr"]);
    }
    // adenosina (modulo dei ritmi) sulla TV: nessun effetto sul ritmo
    {
        SimulationState *s = Situazione(@"tv_polso");
        if (Cmd(s, @"drug_adenosine", @{@"dose_mg": @6}, NULL)) { Tick(s, 60); CHECK(EQ([s snapshot].rhythm, @"vt_pulse"), @"adenosina sulla TV: nessun effetto (%@)", [s snapshot].rhythm); }
    }
}
