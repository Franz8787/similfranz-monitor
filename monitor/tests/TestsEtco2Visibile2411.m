// Portato da core-tests/.../TestsEtco2Visibile2411.kt (cuore Android) — back-port 04/12/2026
// ANDROID (EtCO2 visibile 24/11, richiesta utente): in arresto l'EtCO2 compare anche se l'istruttore non preme «Ventila».
// "auto" (di serie): espirazioni automatiche dopo l'avvio della RCP, 30:2 con maschera o 10/min con via aerea avanzata;
// "always": numero sempre a schermo, valore forzato fisso; "realistic": solo le ventilazioni vere.
#import "Support.h"

// -1 = nessun numero a schermo (null del Kotlin)
static NSInteger Shown(SimulationState *s) { id v = [s stateDictionary][@"etco2_displayed"]; return (v && v != [NSNull null]) ? INTV(v) : -1; }
static SimulationState *VfArrest(BOOL airway, NSString *mode) {
    SimulationState *s = NewState(); Sensor(s, @"etco2", YES);
    if (mode) Cmd(s, @"set_ventilation", @{@"etco2_cpr_display": mode}, NULL);
    if (airway) Cmd(s, @"set_ventilation", (@{@"mode": @"bag", @"advanced_airway": @YES}), NULL);
    RhythmNow(s, @"vf", NULL); Tick(s, 20);
    return s;
}

void testEtco2Visibile2411(void) {
    // di serie: modalità automatica, esposta nello stato
    SimulationState *s = VfArrest(NO, nil);
    CHECK(EQ(G([s stateDictionary][@"ventilation"], @"etco2_cpr_display"), @"auto"), @"di serie: EtCO2 in arresto con espirazioni automatiche");
    CHECK(Shown(s) == -1, @"arresto senza RCP: nessuno ventila ancora, niente numero");

    // maschera 30:2: due espirazioni per ciclo, numero 15-20 senza premere «Ventila»
    Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 60);
    SLSnapshot *sn = [s snapshot];
    CHECK(IN(Shown(s), 14, 21), @"30:2 automatico: EtCO2 a monitor con le compressioni 14-21 (%ld)", (long)Shown(s));
    CHECK(IN((NSInteger)sn.breathTimes.count, 4, 8), @"30:2 automatico: 2 espirazioni per ciclo di ~20 s (%lu al minuto)", (unsigned long)sn.breathTimes.count);
    // in pausa con la maschera non si ventila: dopo 30 s il numero sparisce (---)
    Cmd(s, @"set_cpr", @NO, NULL); Tick(s, 35);
    CHECK(Shown(s) == -1, @"30:2: in pausa niente insufflazioni, dopo 30 s il numero sparisce");

    // via aerea avanzata: 10/min continue; la pausa porta l'EtCO2 verso 0 in ~30 s, col numero a schermo
    s = VfArrest(YES, nil);
    Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 60);
    sn = [s snapshot];
    CHECK(IN((NSInteger)sn.breathTimes.count, 9, 11), @"via aerea avanzata: 10 espirazioni al minuto (%lu)", (unsigned long)sn.breathTimes.count);
    NSInteger run = Shown(s);
    CHECK(IN(run, 14, 21), @"via aerea avanzata: EtCO2 con RCP 14-21 (%ld)", (long)run);
    Cmd(s, @"set_cpr", @NO, NULL); Tick(s, 12);
    NSInteger mid = Shown(s);
    Tick(s, 24);
    NSInteger end = Shown(s);
    // Gutiérrez 2021: -11 % per ventilazione in pausa (a 10/min: ~-45 % in 30 s)
    CHECK(mid < run && end < mid && IN(end, (NSInteger)(run * 0.35), (NSInteger)(run * 0.7)), @"pausa: l'EtCO2 cala a ogni ventilazione (%ld -> %ld -> %ld)", (long)run, (long)mid, (long)end);

    // «Ventila» non fa doppioni con le automatiche
    s = VfArrest(YES, nil); Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 30);
    NSInteger n0 = (NSInteger)[s snapshot].breathTimes.count;
    Cmd(s, @"ventilate", nil, NULL); Tick(s, 6);
    NSInteger n1 = (NSInteger)[s snapshot].breathTimes.count;
    CHECK(IN(n1 - n0, 1, 2), @"«Ventila» + automatica: nessun doppione (%ld atti in 6 s)", (long)(n1 - n0));

    // valore forzato = «con il massaggio»: massaggio buono e continuo +2-4 mmHg, superficiale più basso
    s = VfArrest(YES, nil); Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 10);
    Cmd(s, @"set_etco2", @20, NULL); Cmd(s, @"cpr_rescuer_change", nil, NULL); Tick(s, 60);
    NSInteger good = Shown(s);
    CHECK(IN(good, 21, 24), @"forzato 20 con RCP buona e continua: sale a 21-24 (%ld)", (long)good);
    Cmd(s, @"set_cpr_quality", @{@"depth": @"shallow"}, NULL); Tick(s, 60);
    // toccare la qualità riporta al modello (comportamento di prima): si rimette il valore forzato
    Cmd(s, @"set_etco2", @20, NULL); Tick(s, 40);
    NSInteger sh = Shown(s);
    CHECK(IN(sh, 8, 14), @"forzato 20 con RCP superficiale: più basso (%ld)", (long)sh);

    // sempre visibile: valore forzato fisso, anche in pausa e senza RCP
    s = VfArrest(NO, @"always");
    CHECK(Shown(s) != -1, @"sempre visibile: numero a schermo anche prima della RCP");
    Cmd(s, @"set_etco2", @25, NULL); Tick(s, 15);
    CHECK(Shown(s) == 25, @"sempre visibile: valore forzato a schermo");
    Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 60); Cmd(s, @"set_cpr", @NO, NULL); Tick(s, 60);
    CHECK(Shown(s) == 25, @"sempre visibile: il valore forzato resta fisso in pausa");

    // realistica: senza «Ventila» niente numero (come prima)
    s = VfArrest(NO, @"realistic"); Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 60);
    CHECK(Shown(s) == -1, @"realistica: senza ventilazioni nessun numero");
    NSString *err = nil;
    CHECK(!Cmd(s, @"set_ventilation", @{@"etco2_cpr_display": @"boh"}, &err), @"modalità sconosciuta rifiutata");

    // ROSC: le automatiche si fermano, torna il respiro del paziente
    s = VfArrest(NO, nil); Cmd(s, @"set_cpr", @YES, NULL); Tick(s, 60);
    RhythmNow(s, @"sinus", NULL); Tick(s, 30);
    CHECK([s snapshot].pulsePresent && Shown(s) >= 30, @"ROSC: EtCO2 del paziente (%ld)", (long)Shown(s));
}
