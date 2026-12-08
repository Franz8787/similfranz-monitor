// Portato da core-tests/.../TestsFixAnalisi2211c.kt (cuore Android) — back-port 04/12/2026
// ANDROID (fix analisi 22/11, terzo giro): la domanda sull'esito è legata al numero della scarica.
//   - una scarica nuova chiude la domanda rimasta aperta per la precedente (anche con l'avanzamento automatico)
//   - defib_outcome con "shock" vale solo per la scarica in attesa; senza "shock" come prima (regie vecchie)
#import "Support.h"

static BOOL Outcome(SimulationState *s, NSString *v, id shock, NSString **err) {
    NSMutableDictionary *d = [@{@"command": @"defib_outcome", @"value": v} mutableCopy];
    if (shock) d[@"shock"] = shock;
    return Apply(s, d, err);
}

void testFixAnalisi2211c(void) {
    // 1) scarica 1 senza risposta (FV), poi cardioversione sincronizzata con avanzamento automatico (scarica 2)
    SimulationState *s = NewState(); NSString *err = nil;
    Cmd(s, @"set_defib_config", @{@"auto_advance": @YES}, NULL);
    Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"manual", NULL); RhythmNow(s, @"vf", NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Cmd(s, @"defib_shock", nil, NULL);
    id d1 = [s stateDictionary][@"defib"];
    CHECK(BOOLV(G(d1, @"outcome_pending")) && INTV(G(d1, @"outcome_shock")) == 1, @"terzo giro: scarica 1 in attesa di decisione");
    RhythmNow(s, @"afib", NULL); Cmd(s, @"defib_energy", @100, NULL); Cmd(s, @"defib_sync", @YES, NULL);
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Cmd(s, @"defib_shock", nil, NULL); [s defibRWaveAt:gNow + 0.2];
    id d2 = [s stateDictionary][@"defib"];
    CHECK(!BOOLV(G(d2, @"outcome_pending")) && PS(s, 2.5) && EQ([s snapshot].rhythm, @"sinus"), @"terzo giro: la scarica 2 (automatico) chiude la domanda della scarica 1");
    NSString *e1 = nil;
    CHECK(!Cmd(s, @"defib_outcome", @"vf", &e1) && HASSTR(e1, @"no shock awaiting") && EQ([s snapshot].rhythm, @"sinus"),
          @"terzo giro: risposta alla domanda vecchia rifiutata, resta sinusale (%@)", e1);
    CHECK(!Outcome(s, @"vf", @1, NULL) && EQ([s snapshot].rhythm, @"sinus"), @"terzo giro: risposta con shock 1 rifiutata");
    Tick(s, 1);
    CHECK(Cmd(s, @"undo_auto_action", nil, &err), @"terzo giro: annulla dell'automatico (%@)", err);
    id dd3 = [s stateDictionary][@"defib"];
    CHECK(BOOLV(G(dd3, @"outcome_pending")) && INTV(G(dd3, @"outcome_shock")) == 2 && EQ([s snapshot].rhythm, @"afib"),
          @"terzo giro: dopo «Annulla» la domanda è quella della scarica 2 (FA), non della 1");
    NSString *e2 = nil;
    CHECK(!Outcome(s, @"sinus", @1, &e2) && HASSTR(e2, @"not the one awaiting") && EQ([s snapshot].rhythm, @"afib"),
          @"terzo giro: esito per la scarica 1 rifiutato mentre aspetta la 2 (%@)", e2);
    CHECK(Outcome(s, @"stay", @2, &err) && EQ([s snapshot].rhythm, @"afib") && !BOOLV(G([s stateDictionary][@"defib"], @"outcome_pending")),
          @"terzo giro: esito per la scarica 2 accettato (%@)", err);

    // 2) modalità istruttore senza automatico: due scariche senza risposta -> la domanda è della seconda
    SimulationState *t = NewState();
    Cmd(t, @"set_defib_config", @{@"outcome_mode": @"instructor"}, NULL);
    Sensor(t, @"pads", YES); Cmd(t, @"defib_mode", @"manual", NULL); RhythmNow(t, @"vf", NULL);
    Cmd(t, @"defib_charge", nil, NULL); Tick(t, 5); Cmd(t, @"defib_shock", nil, NULL);
    Cmd(t, @"defib_charge", nil, NULL); Tick(t, 5); Cmd(t, @"defib_shock", nil, NULL);
    CHECK(INTV(G([t stateDictionary][@"defib"], @"outcome_shock")) == 2, @"terzo giro: dopo due scariche la domanda è della scarica 2");
    CHECK(!Outcome(t, @"sinus", @1, NULL) && EQ([t snapshot].rhythm, @"vf"), @"terzo giro: esito con shock 1 rifiutato");
    CHECK(!Outcome(t, @"sinus", @"2", NULL) && EQ([t snapshot].rhythm, @"vf"), @"terzo giro: shock non numerico rifiutato");
    CHECK(Outcome(t, @"sinus", @2.0, &err) && PS(t, 7.0) && EQ([t snapshot].rhythm, @"sinus"), @"terzo giro: esito con shock 2 accettato (%@)", err);
    BOOL closed = NO; for (id it in G([t stateDictionary][@"defib"], @"events")) if (HASSTR(G(it, @"text"), @"scarica 1 chiusa senza risposta")) closed = YES;
    CHECK(closed, @"terzo giro: nel registro la domanda della scarica 1 chiusa");
    // senza "shock" (regie vecchie) come prima
    RhythmNow(t, @"vf", NULL); Cmd(t, @"defib_charge", nil, NULL); Tick(t, 5); Cmd(t, @"defib_shock", nil, NULL);
    CHECK(Cmd(t, @"defib_outcome", @"stay", &err) && EQ([t snapshot].rhythm, @"vf"), @"terzo giro: esito senza shock accettato (%@)", err);
}
