// Portato da core-tests/.../TestsTransizioni2211.kt (cuore Android) — back-port 04/12/2026
// ANDROID (transizioni ritmo 22/11): preludio fisiologico del cambio di ritmo («onset»), ampiezza della FV, numeri a schermo
// misurati come un monitor vero.
#import "Support.h"
#import "WaveformEngine.h"
#import "SFRhythmOnset.h"
#import "SFScenarioStore.h"
#import "SFSessionLog.h"

static id OnsetOf(SimulationState *s) { return G([s stateDictionary], @"rhythm_onset"); }
// avanza a passi di 0,25 s finché il ritmo diventa `to` (massimo `max` s): ritorna i secondi impiegati (-1 se mai)
static double Until(SimulationState *s, NSString *to, double max, void (^each)(void)) {
    for (double t = 0.0; t <= max; t += 0.25) {
        if (EQ([s snapshot].rhythm, to)) return t;
        gNow += 0.25; [s tickAtTime:gNow]; if (each) each();
    }
    return -1.0;
}
static SLOnsetPlan *PlanOf(SimulationState *s) { return [s snapshot].rhythmOnset; }
static BOOL HasKind(SLOnsetPlan *p, NSInteger k) { for (NSInteger i = 0; p && i < p.beatCount; i++) if (p.beats[i].kind == k) return YES; return NO; }
static double Limit(NSString *from, NSString *to) {
    BOOL fp = [SimulationState rhythmHasPulse:from];
    if ([to isEqualToString:@"vf"] || [to isEqualToString:@"vt"] || [to isEqualToString:@"vt_pulse"] || [to isEqualToString:@"torsades"]) return 7.0;
    if ([to isEqualToString:@"afib"] && fp) return 6.0;
    if (([to isEqualToString:@"svt"] || [to isEqualToString:@"atrial_flutter"] || [to isEqualToString:@"torsades"]) && fp) return 6.0;   // 05/12
    if ([to isEqualToString:@"asystole"] && [from isEqualToString:@"vf"]) return 10.0;
    if ([to isEqualToString:@"asystole"] && fp) return 20.0;
    if ([to isEqualToString:@"asystole"]) return 12.0;
    if ([to isEqualToString:@"pea"]) return 16.0;
    if (!fp) return 7.0;          // ROSC
    return 2.6;                   // fine della FA / TV con polso
}
static double PP(SimulationState *st) {
    WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:5]; [e updateWithSnapshot:[st snapshot]];
    double mn = 9, mx = -9;
    for (double t = gNow; t < gNow + 6; t += 0.004) { double v = [e ecgAt:t lead:SLLeadII]; mn = MIN(mn, v); mx = MAX(mx, v); }
    return mx - mn;
}

void testTransizioni2211(void) {
    NSString *err = nil;
    // --- sinusale -> FV (auto): extrasistoli, R su T, poi FV entro pochi secondi; polso fino all'arrivo ---
    SimulationState *s = NewState();
    CHECK(Cmd(s, @"set_rhythm", @"vf", NULL), @"set_rhythm vf (auto) accettato");
    SLOnsetPlan *p = PlanOf(s);
    CHECK(p != nil && EQ([s snapshot].rhythm, @"sinus") && [s snapshot].pulsePresent, @"FV: parte il preludio, il ritmo resta sinusale con polso");
    CHECK(EQ(G(OnsetOf(s), @"to"), @"vf") && EQ(G(OnsetOf(s), @"from"), @"sinus") && LEN(G(OnsetOf(s), @"phase_label")) > 0 && DBLV(G(OnsetOf(s), @"remaining_s")) > 0,
          @"FV: rhythm_onset nello stato (to, from, fase, secondi che mancano)");
    CHECK(p != nil && IN(p.duration, 1.0, 6.5) && HasKind(p, SLBeatPVC), @"FV: extrasistoli ventricolari, durata %.1f s (<= 6,5)", p ? p.duration : -1.0);
    __block BOOL pulseOk = YES;
    SimulationState *sv = s;
    double tVf = Until(s, @"vf", 8.0, ^{ if (EQ([sv snapshot].rhythm, @"sinus") && ![sv snapshot].pulsePresent) pulseOk = NO; });
    CHECK(IN(tVf, 1.0, 6.75) && pulseOk && OnsetOf(s) == nil, @"FV arrivata in %.2f s, polso presente fino all'arrivo", tVf);
    CHECK(![s snapshot].pulsePresent && EQ(G([s stateDictionary][@"rhythm_onset_last"], @"to"), @"vf"), @"FV: arresto all'arrivo, ultimo preludio registrato");
    // varianti diverse da un cambio all'altro (deterministiche): almeno due modi di iniziare su 6 prove
    NSMutableSet *variants = [NSMutableSet set];
    for (int i = 0; i < 6; i++) { RhythmNow(s, @"sinus", NULL); Cmd(s, @"set_rhythm", @"vf", NULL); if (PlanOf(s).variant) [variants addObject:PlanOf(s).variant]; }
    CHECK(variants.count >= 2, @"FV: varianti plausibili diverse (%@)", variants);
    SimulationState *a = NewState(), *b = NewState();
    Cmd(a, @"set_rhythm", @"vf", NULL); Cmd(b, @"set_rhythm", @"vf", NULL);
    CHECK(EQ(PlanOf(a).variant, PlanOf(b).variant) && PlanOf(a).beatCount == PlanOf(b).beatCount, @"FV: stessa sequenza a parità di comandi (deterministico)");

    // --- durate massime di tutte le transizioni (20 varianti per coppia di ritmi) ---
    {
        NSArray *all = [SimulationState supportedRhythms];
        NSMutableArray *bad = [NSMutableArray array]; int n = 0;
        for (NSString *from in all) for (NSString *to in all) {
            SimulationState *st = NewState(); RhythmNow(st, from, NULL);
            for (int k = 0; k < 20; k++) {
                RhythmNow(st, from, NULL); Cmd(st, @"set_rhythm", to, NULL);
                SLOnsetPlan *pl = [st snapshot].rhythmOnset; if (!pl) continue;
                n++;
                BOOL order = YES; for (NSInteger i = 1; i < pl.beatCount; i++) if (pl.beats[i].at < pl.beats[i - 1].at) order = NO;
                if (pl.duration > Limit(from, to) || !order) [bad addObject:F(@"%@->%@ %@ %.1f s", from, to, pl.variant, pl.duration)];
            }
        }
        CHECK(n > 300 && bad.count == 0, @"preludi: durate entro i limiti, battiti in ordine (%d piani; fuori: %@)", n, [bad subarrayWithRange:NSMakeRange(0, MIN(bad.count, 6u))]);
    }

    // --- "onset": "immediate" = di colpo, come prima ---
    s = NewState();
    CHECK(RhythmNow(s, @"vf", NULL) && EQ([s snapshot].rhythm, @"vf") && OnsetOf(s) == nil, @"onset immediate: FV di colpo");
    CHECK(!Apply(s, @{@"command": @"set_rhythm", @"value": @"sinus", @"onset": @"boh"}, &err) && HASSTR(err, @"onset"), @"onset non valido rifiutato");
    CHECK(!Cmd(s, @"transition", (@{@"rhythm": @"sinus", @"onset": @3}), &err) && HASSTR(err, @"onset"), @"transition: onset non valido rifiutato");

    // --- interruzione: un nuovo comando di ritmo sostituisce il preludio ---
    s = NewState(); Cmd(s, @"set_rhythm", @"vf", NULL); Tick(s, 1.0);
    Cmd(s, @"set_rhythm", @"sinus", NULL);
    CHECK(OnsetOf(s) == nil && EQ([s snapshot].rhythm, @"sinus"), @"interruzione: il preludio verso la FV si annulla");
    Tick(s, 10);
    CHECK(EQ([s snapshot].rhythm, @"sinus"), @"interruzione: la FV non arriva più");
    s = NewState(); Cmd(s, @"set_rhythm", @"asystole", NULL); Tick(s, 4.0);
    NSInteger hrMid = [s snapshot].heartRate;
    Cmd(s, @"set_rhythm", @"pea", NULL);
    CHECK(EQ(G(OnsetOf(s), @"to"), @"pea"), @"interruzione: asistolia sostituita dalla PEA (nuovo preludio)");
    CHECK(hrMid < 82, @"interruzione: durante la bradicardia progressiva la FC scendeva");
    // la scarica che converte interrompe il preludio
    s = NewState(); Cmd(s, @"set_rhythm", @"asystole", NULL); Tick(s, 2.0); RhythmNow(s, @"sinus", NULL); Tick(s, 20);
    CHECK(EQ([s snapshot].rhythm, @"sinus") && OnsetOf(s) == nil, @"interruzione: comando immediato, nessun arrivo tardivo");
    Tick(s, 10);
    CHECK(IN([s snapshot].heartRate, 78, 86), @"interruzione: la FC mossa dal preludio torna al valore di partenza (%ld)", (long)[s snapshot].heartRate);

    // --- pausa: il preludio si ferma e riparte da dove era ---
    s = NewState(); Cmd(s, @"set_rhythm", @"vf", NULL); Tick(s, 1.0);
    double rem0 = DBLV(G(OnsetOf(s), @"remaining_s"));
    Cmd(s, @"set_simulation_running", @NO, NULL); gNow += 30; [s tickAtTime:gNow];
    CHECK(EQ([s snapshot].rhythm, @"sinus") && fabs(DBLV(G(OnsetOf(s), @"remaining_s")) - rem0) < 0.11, @"pausa: il preludio è fermo");
    double st0 = [s snapshot].rhythmOnsetStartAt;
    Cmd(s, @"set_simulation_running", @YES, NULL);
    CHECK(fabs([s snapshot].rhythmOnsetStartAt - st0) < 0.01, @"pausa: l'inizio per il motore resta allineato alla ripresa");
    double tu = Until(s, @"vf", rem0 + 0.6, nil);
    CHECK(IN(tu, rem0 - 0.3, rem0 + 0.6), @"pausa: alla ripresa arriva dopo il tempo che mancava");

    // --- sinusale -> TV (con e senza polso) ---
    s = NewState(); Cmd(s, @"set_rhythm", @"vt", NULL);
    p = PlanOf(s);
    CHECK(p != nil && HasKind(p, SLBeatVT) && p.duration <= 7.5, @"TV: extrasistole/salve della stessa forma (durata %.1f)", p ? p.duration : -1.0);
    double tVt = Until(s, @"vt", 8.0, nil);
    CHECK(tVt > 0.5 && ![s snapshot].pulsePresent && [s snapshot].heartRate >= 170, @"TV senza polso arrivata in %.2f s, FC %ld", tVt, (long)[s snapshot].heartRate);
    s = NewState(); Cmd(s, @"set_rhythm", @"vt_pulse", NULL);
    double tVp = Until(s, @"vt_pulse", 8.0, nil);
    CHECK(tVp > 0.5 && [s snapshot].pulsePresent, @"TV con polso: arriva dopo il preludio (%.2f s, %@), polso presente", tVp, [s snapshot].rhythm);

    // --- sinusale -> FA: extrasistoli atriali ---
    s = NewState(); Cmd(s, @"set_rhythm", @"afib", NULL);
    p = PlanOf(s);
    CHECK(p != nil && HasKind(p, SLBeatPAC) && p.duration <= 6.0, @"FA: extrasistoli atriali, pochi secondi");
    CHECK(Until(s, @"afib", 6.5, nil) > 0.5, @"FA: arrivata");

    // --- sinusale -> asistolia: bradicardia progressiva / blocco AV, 10-20 s ---
    for (int i = 0; i < 3; i++) {
        s = NewState(); Sensor(s, @"art", YES);
        for (int k = 0; k < i; k++) { Cmd(s, @"set_rhythm", @"asystole", NULL); Cmd(s, @"set_rhythm", @"sinus", NULL); }   // varianti diverse
        Cmd(s, @"set_rhythm", @"asystole", NULL); p = PlanOf(s);
        __block NSInteger minHr = 999; __block BOOL pulse = YES; SimulationState *sa = s;
        double tA = Until(s, @"asystole", 22.0, ^{ if (EQ([sa snapshot].rhythm, @"sinus")) { minHr = MIN(minHr, [sa snapshot].heartRate); if (![sa snapshot].pulsePresent) pulse = NO; } });
        CHECK(IN(tA, 9.0, 20.5) && pulse && minHr < 45, @"asistolia (%@): arrivata in %.1f s (10-20), FC scesa a %ld, polso fino all'arrivo", p.variant, tA, (long)minHr);
        if (EQ(p.variant, @"av_block")) CHECK(HasKind(p, SLBeatPOnly) && HasKind(p, SLBeatEscape), @"asistolia da blocco AV: onde P non condotte e scappamento");
    }

    // --- FV -> asistolia: la FV si affina ---
    s = NewState(); RhythmNow(s, @"vf", NULL); Tick(s, 1);
    double amp0 = DBLV([s stateDictionary][@"vf_amplitude_mv"]);
    Cmd(s, @"set_rhythm", @"asystole", NULL); Tick(s, 4.0);
    double ampMid = DBLV([s stateDictionary][@"vf_amplitude_mv"]);
    CHECK(EQ([s snapshot].rhythm, @"vf") && ampMid < amp0 * 0.6 && ampMid > 0.04, @"FV -> asistolia: l'ampiezza cala (%.2f -> %.2f mV)", amp0, ampMid);
    CHECK(Until(s, @"asystole", 8.0, nil) >= 0, @"FV -> asistolia: arrivata entro 8-10 s");

    // --- PEA: ipovolemica (tachicardia) o ipossica (bradicardia con QRS che si allarga) ---
    s = NewState(); Sensor(s, @"art", YES); RhythmNow(s, @"sinus_tachycardia", NULL); Cmd(s, @"set_heart_rate", @128, NULL);
    Cmd(s, @"set_rhythm", @"pea", NULL); p = PlanOf(s);
    CHECK(EQ(p.variant, @"hypovolemic_obstructive"), @"PEA da tachicardia: ipovolemia / causa ostruttiva");
    Tick(s, 7.0);
    CHECK(EQ([s snapshot].rhythm, @"sinus_tachycardia") && [s snapshot].heartRate > 128 && [s snapshot].systolic < 100 && [s snapshot].pulsePresent,
          @"PEA ipovolemica: FC sale (%ld), pressione che crolla (%ld), polso ancora presente", (long)[s snapshot].heartRate, (long)[s snapshot].systolic);
    CHECK(Until(s, @"pea", 9.0, nil) >= 0 && ![s snapshot].pulsePresent, @"PEA ipovolemica: arrivata, senza polso");
    s = NewState(); Cmd(s, @"set_rhythm", @"pea", NULL); p = PlanOf(s);
    CHECK(EQ(p.variant, @"hypoxic_metabolic") && HasKind(p, SLBeatWidened) && p.beatCount > 0 && p.beats[p.beatCount - 1].widen > 0.7, @"PEA da FC normale: QRS che si allarga");
    CHECK(Until(s, @"pea", 16.0, nil) >= 9.0 && IN([s snapshot].heartRate, 30, 45), @"PEA ipossica: arrivata con FC bassa (%ld)", (long)[s snapshot].heartRate);

    // --- ROSC dalla FV: pausa elettrica, primi complessi lenti che accelerano ---
    s = NewState(); RhythmNow(s, @"vf", NULL); Tick(s, 30);
    Cmd(s, @"set_rhythm", @"sinus", NULL);
    CHECK(EQ(G(OnsetOf(s), @"to"), @"sinus") && EQ(G(OnsetOf(s), @"phase"), @"electrical_pause") && ![s snapshot].pulsePresent, @"ROSC: pausa elettrica, ancora senza polso");
    CHECK(Until(s, @"sinus", 8.0, nil) > 1.0 && IN([s snapshot].heartRate, 45, 60) && [s snapshot].pulsePresent, @"ROSC: primi complessi lenti (FC %ld)", (long)[s snapshot].heartRate);
    Tick(s, 16);
    CHECK(IN([s snapshot].heartRate, 76, 84), @"ROSC: poi la FC sale al valore del ritmo (%ld)", (long)[s snapshot].heartRate);

    // --- tra ritmi sinusali: ritmo subito, FC in rampa (12 s) invece del salto ---
    s = NewState(); Cmd(s, @"set_rhythm", @"sinus_tachycardia", NULL);
    CHECK(EQ([s snapshot].rhythm, @"sinus_tachycardia") && [s snapshot].heartRate == 82, @"sinusale -> tachicardia: ritmo subito, FC ancora 82");
    Tick(s, 6); NSInteger hr6 = [s snapshot].heartRate;
    Tick(s, 7);
    CHECK(IN(hr6, 95, 118) && [s snapshot].heartRate == 130, @"sinusale -> tachicardia: rampa (%ld a 6 s, 130 a 13 s)", (long)hr6);

    // --- fine della FA: pausa di recupero del seno ---
    s = NewState(); RhythmNow(s, @"afib", NULL); Cmd(s, @"set_rhythm", @"sinus", NULL);
    p = PlanOf(s);
    BOOL baseBg = NO; for (SLOnsetPhase *ph in p.phases) if (ph.bg == SLOnsetBgBase) baseBg = YES;
    CHECK(EQ(p.variant, @"termination") && IN(p.duration, 1.0, 2.6) && baseBg, @"FA -> sinusale: pausa post-conversione 1-2,5 s");
    CHECK(Until(s, @"sinus", 3.0, nil) > 0.5, @"FA -> sinusale: arrivato");

    // --- registro: una sola voce, all'arrivo ---
    {
        SimulationState *st = [[SimulationState alloc] initWithDeviceId:@"monitor-01"]; st.clock = ^NSTimeInterval { return gNow; };
        SFSessionLog *log = [[SFSessionLog alloc] initWithPath:nil state:st];
        Cmd(st, @"start_scenario", nil, NULL); [log observe];
        Cmd(st, @"set_rhythm", @"vf", NULL); [log observe];
        for (int i = 0; i < 30; i++) { gNow += 0.25; [st tickAtTime:gNow]; [log observe]; }
        NSMutableArray *rh = [NSMutableArray array];
        for (NSDictionary *x in [log entriesSince:0]) { NSString *t = STR(x[@"text"]) ?: @""; if ([t hasPrefix:@"Ritmo:"]) [rh addObject:t]; }
        CHECK(rh.count == 1 && HASSTR(rh[0], @"fibrillazione ventricolare") && HASSTR(rh[0], @"insorgenza"), @"registro: una sola voce del passaggio (%@)", rh);
    }

    // --- scenario: la prima fase parte di colpo, le successive con il preludio ---
    {
        SimulationState *st = NewState();
        SFScenarioStore *sc = [[SFScenarioStore alloc] initWithPath:nil state:st];
        NSDictionary *r = [sc save:SCJ(@"{\"name\":\"T\",\"phases\":[{\"rhythm\":\"vf\"},{\"rhythm\":\"sinus\",\"duration_s\":0}]}") error:NULL];
        CHECK([sc start:STR(r[@"id"]) phase:0 error:NULL] && EQ([st snapshot].rhythm, @"vf") && OnsetOf(st) == nil, @"scenario: la prima fase parte di colpo");
        [sc next:NULL];
        CHECK(EQ(G(OnsetOf(st), @"to"), @"sinus"), @"scenario: la fase successiva cambia ritmo con il preludio");
    }

    // --- motore: durante il preludio battiti (extrasistoli), poi FV senza QRS ---
    {
        SimulationState *st = NewState(); Cmd(st, @"set_rhythm", @"vf", NULL);
        WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:3]; [e updateWithSnapshot:[st snapshot]];
        SLOnsetPlan *pl = PlanOf(st);
        double t = gNow, lastBeat = -1.0, maxAfter = 0.0, minAfter = 0.0;
        double end = gNow + pl.duration + 4.0;
        while (t < end) {
            if (fabs((t * 4) - round(t * 4)) < 1e-6 && t - gNow > 0) { gNow = t; [st tickAtTime:gNow]; [e updateWithSnapshot:[st snapshot]]; }
            double v = [e ecgAt:t lead:SLLeadII];
            if (t > gNow - 1 && EQ([st snapshot].rhythm, @"vf") && t > end - 2.5) { maxAfter = MAX(maxAfter, v); minAfter = MIN(minAfter, v); }
            lastBeat = [e lastBeatAtOrBefore:t];
            t += 0.004;
        }
        CHECK(lastBeat > 0 && lastBeat < end - 2.5, @"motore: nessun QRS dopo l'arrivo della FV");
        CHECK(maxAfter - minAfter > 0.5, @"motore: FV grossolana all'insorgenza (%.2f mV picco-picco)", maxAfter - minAfter);
    }
    // la FV fine si vede più piccola
    {
        SimulationState *st = NewState(); RhythmNow(st, @"vf", NULL);
        double coarse = PP(st);
        Cmd(st, @"set_vf_amplitude", @"fine", NULL);
        double fine = PP(st);
        CHECK(fine < coarse * 0.25 && fine > 0.05, @"motore: FV fine %.2f mV contro grossolana %.2f mV", fine, coarse);
    }

    // --- ampiezza della FV ---
    s = NewState(); RhythmNow(s, @"vf", NULL);
    NSDictionary *d = [s stateDictionary];
    CHECK(DBLV(d[@"vf_amplitude_mv"]) == 1.0 && EQ(d[@"vf_amplitude_class"], @"coarse") && EQ(d[@"vf_amplitude_mode"], @"auto"), @"FV appena insorta: grossolana 1 mV, automatica");
    Tick(s, 300);
    d = [s stateDictionary];
    CHECK(IN(DBLV(d[@"vf_amplitude_mv"]), 0.45, 0.65), @"FV senza RCP per 5 min: ~0,55 mV (%.2f)", DBLV(d[@"vf_amplitude_mv"]));
    Cmd(s, @"set_cpr", @YES, NULL);
    for (int k = 0; k < 3; k++) { Tick(s, 100); Cmd(s, @"cpr_rescuer_change", nil, NULL); }   // RCP buona = cambio dell'operatore ogni 2 min (25/11)
    CHECK(DBLV([s stateDictionary][@"vf_amplitude_mv"]) >= 0.75, @"FV con RCP buona: si mantiene / migliora");
    CHECK(Cmd(s, @"set_vf_amplitude", @"fine", NULL) && EQ([s stateDictionary][@"vf_amplitude_class"], @"fine") && EQ([s stateDictionary][@"vf_amplitude_mode"], @"instructor"), @"set_vf_amplitude fine");
    Cmd(s, @"set_cpr", @NO, NULL); Tick(s, 120);
    CHECK(DBLV([s stateDictionary][@"vf_amplitude_mv"]) == 0.15, @"valore dell'istruttore: non evolve");
    CHECK(Cmd(s, @"set_vf_amplitude", @0.4, NULL) && DBLV([s stateDictionary][@"vf_amplitude_mv"]) == 0.4 && EQ([s stateDictionary][@"vf_amplitude_class"], @"medium"), @"set_vf_amplitude numerico (mV)");
    CHECK(!Cmd(s, @"set_vf_amplitude", @3.0, &err) && !Cmd(s, @"set_vf_amplitude", @"boh", &err), @"ampiezza fuori intervallo rifiutata");
    CHECK(Cmd(s, @"set_vf_amplitude", @"auto", NULL) && EQ([s stateDictionary][@"vf_amplitude_mode"], @"auto"), @"set_vf_amplitude auto: torna l'evoluzione");
    RhythmNow(s, @"sinus", NULL);
    CHECK(!Cmd(s, @"set_vf_amplitude", @"fine", &err) && HASSTR(err, @"not VF") && G([s stateDictionary], @"vf_amplitude_mv") == nil, @"ampiezza solo con la FV");
    // con set_rhythm: vale all'arrivo
    s = NewState(); Apply(s, @{@"command": @"set_rhythm", @"value": @"vf", @"vf_amplitude": @"fine"}, NULL);
    Until(s, @"vf", 8.0, nil);
    CHECK(DBLV([s stateDictionary][@"vf_amplitude_mv"]) == 0.15, @"set_rhythm vf con vf_amplitude: vale all'arrivo");
    RhythmNow(s, @"sinus", NULL); RhythmNow(s, @"vf", NULL);
    CHECK(EQ([s stateDictionary][@"vf_amplitude_mode"], @"auto") && DBLV([s stateDictionary][@"vf_amplitude_mv"]) == 1.0, @"cambio di ritmo: il valore dell'istruttore decade");
    // adrenalina: più grossolana per qualche minuto
    s = NewState(); RhythmNow(s, @"vf", NULL); Tick(s, 300); double beforeEpi = DBLV([s stateDictionary][@"vf_amplitude_mv"]);
    [s noteEpinephrine]; Tick(s, 90);
    CHECK(DBLV([s stateDictionary][@"vf_amplitude_mv"]) > beforeEpi * 1.1, @"adrenalina: FV più grossolana");

    // --- DAE: FV molto fine (< 0,1 mV) = scarica non consigliata ---
    double amps[3] = {0.08, 0.15, 1.0}; BOOL advs[3] = {NO, YES, YES};
    for (int i = 0; i < 3; i++) {
        s = NewState(); RhythmNow(s, @"vf", NULL); Cmd(s, @"set_vf_amplitude", @(amps[i]), NULL);
        Cmd(s, @"defib_mode", @"aed", NULL); Sensor(s, @"pads", YES); Tick(s, 9);
        CHECK([s snapshot].defib.aedShockAdvised == advs[i], @"DAE: FV %.2f mV -> %@", amps[i], advs[i] ? @"scarica consigliata" : @"scarica NON consigliata");
    }

    // --- numeri a schermo misurati come un monitor vero ---
    s = NewState(); Sensor(s, @"etco2", YES);
    [s snapshot];
    Cmd(s, @"transition", (@{@"params": @{@"heart_rate_bpm": @130, @"spo2_percent": @85}, @"duration_s": @20}), NULL);
    NSMutableArray<NSNumber *> *shown = [NSMutableArray array], *sp = [NSMutableArray array];
    for (int i = 0; i < 40 * 30; i++) {                      // 40 s a 30 fotogrammi al secondo
        gNow += 1.0 / 30; [s tickAtTime:gNow]; SLSnapshot *sn = [s snapshot];
        if (i % 30 == 29) { [shown addObject:@(sn.monDisplayedHeartRate)]; [sp addObject:@(sn.monSpo2)]; }
    }
    NSInteger nSteps = 0, big = 0, same = 0;
    for (NSUInteger i = 1; i < shown.count; i++) { NSInteger dd = shown[i].integerValue - shown[i - 1].integerValue; if (dd != 0) nSteps++; if (dd >= 3) big++; if (dd == 0) same++; }
    CHECK(nSteps > 0 && big >= 3 && same >= 2, @"FC a schermo a gradini irregolari, non +1 alla volta (%@)", [shown componentsJoinedByString:@","]);
    CHECK(shown[4].integerValue < 82 + (130 - 82) * 5 / 20 && IN(shown.lastObject.integerValue, 128, 132), @"FC a schermo: segue la rampa con un lieve ritardo, poi 130 (%@)", [shown componentsJoinedByString:@","]);
    // ANDROID (26/11): niente ritardo di circolazione: il numero segue la rampa (vero a 8 s ≈ 93) e arriva a 85 entro ~3 s dalla fine
    CHECK(IN(sp[7].integerValue, 92, 96) && IN(sp[22].integerValue, 84, 86) && IN(sp.lastObject.integerValue, 84, 86), @"SpO2 a schermo: segue la rampa da vicino, poi 85 (%@)", [sp componentsJoinedByString:@","]);
    CHECK(INTV([s stateDictionary][@"heart_rate_bpm"]) == 130 && IN(INTV(G([s stateDictionary][@"monitor_numerics"], @"heart_rate_bpm")), 128, 132),
          @"valori veri per la regia; monitor_numerics per lo schermo");
    // EtCO2 a ogni espirazione
    Cmd(s, @"set_etco2", @50, NULL); gNow += 0.05; [s tickAtTime:gNow];
    CHECK([s snapshot].monEtco2 != 50, @"EtCO2 a schermo: cambia alla prossima espirazione, non subito");
    for (int i = 0; i < 6 * 30; i++) { gNow += 1.0 / 30; [s tickAtTime:gNow]; [s snapshot]; }
    CHECK([s snapshot].monEtco2 == 50, @"EtCO2 a schermo: valore dell'ultimo atto");
}
