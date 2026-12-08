// similFranz Controller — regia: «Subito» / «Prepara» con «Applica» e «Scarta», Avvia / pausa, menu di regia (timer), FINE
// SCENARIO con piano di debriefing e Storia Sim, menu del monitor e dei layout, sonde e azioni, colonna sinistra (Stati,
// Scenario, Registro, Storia Sim), stati salvati, editor degli scenari. Portato da CtlViewController.kt (Android), 0.4.0.
#import "CtlVCPrivate.h"
#import "CtlEcgMorph.h"
#import "CtlMancanti.h"
#import "CtlCprPanel.h"
#import "CtlDebriefView.h"
#import "CtlStoria.h"
#import "CtlPdfViewer.h"
#import "CtlScenarioEditor.h"
#import "CtlUpdater.h"

static NSString *SensorName(NSString *k) {
    return @{@"ecg": @"ECG", @"spo2": @"SpO₂", @"nibp": @"Bracciale NIBP", @"etco2": @"Capnografia", @"art": @"Arteria", @"pads": @"Placche", @"temp": @"Temperatura"}[k] ?: k;
}

// Menu rapido del registro: un tocco = una voce con il tempo di scenario. @[categoria, testo, tag]; «…» chiede due parole.
static NSArray<NSArray *> *QuickMenu(void) {
    return @[ @[@"RICONOSCIMENTO"],
              @[@"action", @"Riconosciuto l'arresto cardiaco", @"ac"], @[@"action", @"Chiamato aiuto / attivato il team", @"help"],
              @[@"action", @"Valutazione ABCDE", @""], @[@"action", @"Valutato il ritmo", @""], @[@"action", @"ECG a 12 derivazioni", @"ecg12"],
              @[@"RCP"],
              @[@"action", @"Iniziate le compressioni", @"cpr_start"], @[@"action", @"Cambio dell'operatore alle compressioni", @""], @[@"action", @"Ventilazioni", @""],
              @[@"VIE AEREE E ACCESSI"],
              @[@"action", @"Ossigeno", @""], @[@"action", @"Presidio sovraglottico", @""], @[@"action", @"Intubazione", @""],
              @[@"action", @"Accesso venoso", @""], @[@"action", @"Accesso intraosseo", @""],
              @[@"FARMACI"],
              @[@"drug", @"Adrenalina 1 mg", @""], @[@"drug", @"Amiodarone 300 mg", @""], @[@"drug", @"Amiodarone 150 mg", @""],
              @[@"drug", @"Atropina 0,5 mg", @""], @[@"drug", @"Liquidi 500 ml", @""], @[@"drug", @"Altro farmaco…", @""],
              @[@"PER IL DEBRIEFING"],
              @[@"plus", @"Punto di forza…", @""], @[@"minus", @"Da discutere…", @""], @[@"note", @"Nota libera…", @""] ];
}

@implementation CtlViewController (Regia)

#pragma mark - Subito / Prepara

- (NSInteger)pendingCount { return (NSInteger)_pending.count + (_pendingRhythm ? 1 : 0) + (_pendingMorph ? 1 : 0); }
- (NSString *)pendingSummary {
    NSMutableDictionary *p = [NSMutableDictionary dictionary], *x = [NSMutableDictionary dictionary];
    for (NSString *k in _pending) { if ([VCPDef(k)[@"now"] length]) x[k] = _pending[k]; else p[k] = _pending[k]; }
    NSString *b = !_pending.count && !_pendingRhythm ? @"" : CtlDescribeBlock(_pendingRhythm, p, x);
    NSString *e = !_pendingMorph ? @"" : [@"ECG → " stringByAppendingString:[_pendingMorph isEqual:@"normal"] ? @"normale" : CtlEcgShort([self effMorph], NO)];
    NSMutableArray *a = [NSMutableArray array]; if (b.length) [a addObject:b]; if (e.length) [a addObject:e];
    return a.count ? [a componentsJoinedByString:@" · "] : @"nessun cambiamento";
}
// tornare a «Subito» non applica di nascosto le modifiche preparate: si chiede
- (void)modeChanged:(BOOL)want {
    if (!want && _prepare && [self pendingCount] > 0) { [self askLeavePrepare]; return; }
    _prepare = want;
    [self refresh];
}
- (void)askLeavePrepare {
    NSInteger n = [self pendingCount];
    CtlSheet *a = [CtlSheet confirm:n == 1 ? @"1 modifica in attesa" : VCF(@"%ld modifiche in attesa", (long)n) message:VCF(@"%@.\nPassando a «Subito», che cosa ne faccio?", [self pendingSummary])];
    a.cancelTitle = @"Resta in «Prepara»";
    CtlViewController *me = self;
    [a addTitle:VCF(@"Applica ora (in %@)", VCDur(_prepSec)) style:CtlSheetNormal handler:^{ [me applyPending]; me->_prepare = NO; [me refresh]; }];
    [a addTitle:@"Scarta le modifiche" style:CtlSheetDestructive handler:^{ [me cancelPending]; me->_prepare = NO; [me refresh]; }];
    [a present];
}
// stati, azzeramento e fasi dello scenario cancellano le modifiche in attesa: prima si avvisa
- (void)guardPending:(NSString *)what go:(void (^)(void))go {
    NSInteger n = [self pendingCount];
    if (n == 0) { go(); return; }
    CtlSheet *a = [CtlSheet confirm:@"Modifiche preparate non applicate"
                            message:VCF(@"%@ scarta %@ in attesa: %@.", what, n == 1 ? @"la modifica" : VCF(@"le %ld modifiche", (long)n), [self pendingSummary])];
    [a addTitle:@"Scarta e continua" style:CtlSheetDestructive handler:^{ go(); }];
    [a present];
}
- (void)applyPending {
    if ([self pendingCount] == 0) return;
    NSInteger sec = _prepSec;
    NSMutableDictionary *params = [NSMutableDictionary dictionary], *extra = [NSMutableDictionary dictionary];
    for (NSString *k in _pending) { NSString *now = VCPDef(k)[@"now"]; if (now.length) extra[k] = _pending[k]; else params[k] = @(lround(_pending[k].doubleValue)); }
    NSString *what = [self pendingSummary]; NSString *r = _pendingRhythm; id em = _pendingMorph;
    CtlViewController *me = self;
    if (params.count || r || em) {
        NSMutableDictionary *v = [@{@"params": params, @"duration_s": @(sec)} mutableCopy];
        if (r) { v[@"rhythm"] = r; v[@"onset"] = [self onsetMode]; _lastRhy = @[@"transition", [v copy]]; }
        if (em) v[@"ecg_morphology"] = em;           // nel pacchetto di «Applica»
        [_m command:@"transition" value:v done:^(BOOL ok, NSString *e) {
            if (ok) [me flash:VCF(@"Avviato (%@): %@", VCDur(sec), what)];
            else if (e && em) [me flash:[@"Non avviato: " stringByAppendingString:CtlEcgErrIt(e)]];
        }];
    }
    // temperatura e refill: comandi diretti (sul monitor non hanno una rampa)
    for (NSString *k in extra) [_m command:VCPDef(k)[@"now"] value:extra[k]];
    if (!params.count && !r && !em) [self flash:VCF(@"Applicato: %@", what)];
    [_pending removeAllObjects]; _pendingRhythm = nil; _pendingMorph = nil;
    [self refresh];
}
- (void)cancelPending { [_pending removeAllObjects]; _pendingRhythm = nil; _pendingMorph = nil; _cancelArmed = 0; [self refresh]; }
// «Scarta (N)» = secondo tocco entro 3 s; dopo lo scarto «Ripristina» per 5 s
- (void)cancelTapped {
    double now = CACurrentMediaTime(); CtlViewController *me = self;
    if ([self pendingCount] == 0) {
        if (!_hasDiscarded) return;
        if (now < _discardedUntil) {
            [_pending removeAllObjects]; [_pending addEntriesFromDictionary:_discarded ?: @{}]; _pendingRhythm = _discardedRhythm; _pendingMorph = _discardedMorph;
            _prepare = YES; _hasDiscarded = NO; _discarded = nil; [self flash:@"Modifiche preparate ripristinate"];
        }
        [self refresh]; return;
    }
    if (now < _cancelArmed) {
        _discarded = [_pending copy]; _discardedRhythm = _pendingRhythm; _discardedMorph = _pendingMorph; _hasDiscarded = YES; _discardedUntil = now + 5;
        NSInteger n = [self pendingCount]; [self cancelPending];
        [self flashInfo:n == 1 ? @"1 modifica scartata · «Ripristina» per 5 s" : VCF(@"%ld modifiche scartate · «Ripristina» per 5 s", (long)n) sec:5];
        [self afterDelay:5.1 run:^{ [me refresh]; }];
        return;
    }
    _cancelArmed = now + 3; [self refresh];
    [self afterDelay:3.1 run:^{ [me refresh]; }];
}

#pragma mark - Avvia / pausa, menu di regia, comando

// NB: i sì/no vanno sempre scritti @((BOOL)...): @(!x) in Objective-C è un intero e il monitor lo rifiuta
- (void)togglePause {
    // con l'azzeramento del debriefing ancora in sospeso niente Avvia/Riprendi: prima deve arrivare l'azzeramento
    if (_m.resetPending) {
        if (_m.stage == CtlStageReady) { [_m kickReset]; [self flash:@"Prima l'azzeramento rimasto in sospeso dal debriefing: lo mando adesso. Poi tocca di nuovo «Avvia»." sec:6]; }
        else [self flash:@"Azzeramento in sospeso: il monitor non è raggiungibile. Si potrà avviare appena il monitor è azzerato." sec:6];
        return;
    }
    CtlViewController *me = self; CtlButton *pb = _pauseBtn; CtlModel *m = _m;
    // in PRONTO il tasto è «Avvia» = start_scenario (timer da 00:00, registro); un monitor vecchio non lo conosce: «Riprendi»
    if ([VCScenPhase(_m.state) isEqualToString:@"ready"]) {
        if (!_observing) [pb fbSending];
        [_m command:@"start_scenario" value:nil done:^(BOOL ok, NSString *e) {
            if (!ok && [e containsString:@"unknown command"]) { [pb fbClear]; [m command:@"set_simulation_running" value:@YES]; }
            else if (ok) { [pb fbDone:YES]; [me flash:@"Scenario avviato: timer e registro partono adesso"]; }
            else if (e) [pb fbDone:NO]; else [pb fbClear];
        }];
        return;
    }
    BOOL run = !CtlTrue(_m.state[@"simulation_running"]);
    [self send:pb name:@"set_simulation_running" value:@((BOOL)run) critical:YES ok:run ? @"Eseguito dal monitor: simulazione ripresa" : @"Eseguito dal monitor: simulazione in pausa" extra:nil then:nil];
}
// il timer è il «menu di regia»: azzera il timer e, separato, azzera lo scenario
- (void)clockMenu {
    BOOL ready = [VCScenPhase(_m.state) isEqualToString:@"ready"];
    CtlSheet *a = [CtlSheet actions:@"Regia" message:ready ? @"Il timer è fermo a 00:00: parte quando tocchi «Avvia»."
                                                           : @"Il timer conta il tempo di scenario (le pause non contano). Riparte da solo quando avvii uno scenario."];
    CtlViewController *me = self; CtlModel *m = _m;
    if (!ready) [a addTitle:@"Azzera il timer" style:CtlSheetNormal handler:^{
        [m command:@"reset_clock" value:nil done:^(BOOL ok, NSString *e) { if (ok) [me flash:@"Timer azzerato: parametri e sonde restano come sono"]; }];
    }];
    [a addTitle:@"Azzera lo scenario e spegni il monitor…" style:CtlSheetDestructive handler:^{ [me afterDelay:0.2 run:^{ [me confirmReset]; }]; }];
    a.cancelTitle = @"Annulla";
    [a present];
}
// «Prendi il comando» toglie il comando a un collega: due tocchi
- (void)takeControl {
    CtlViewController *me = self;
    if (CACurrentMediaTime() < _takeArmed) { _takeArmed = 0; [_m takeControl]; [self refresh]; return; }
    _takeArmed = CACurrentMediaTime() + 3; [self refresh];
    [self afterDelay:3.1 run:^{ [me refresh]; }];
}

#pragma mark - FINE SCENARIO

// sempre raggiungibile nella barra; chiede sempre conferma. Al monitor end_scenario («Scenario terminato» + pausa), poi il
// piano di debriefing completo
- (void)endTapped {
    NSInteger pn = [self pendingCount];
    CtlSheet *a = [CtlSheet confirm:@"Fine scenario?" message:[@"Sul monitor compare «Scenario terminato» e la simulazione va in pausa. Qui si apre il piano di debriefing con tutta la cronologia."
        stringByAppendingString:pn > 0 ? VCF(@"\n\n%@ in attesa (%@) non verranno applicate.", pn == 1 ? @"1 modifica" : VCF(@"%ld modifiche", (long)pn), [self pendingSummary]) : @""]];
    CtlViewController *me = self;
    [a addTitle:@"Fine scenario" style:CtlSheetDestructive handler:^{ [me endScenarioNow]; }];
    [a present];
}
- (void)endScenarioNow {
    CtlViewController *me = self; CtlModel *m = _m;
    [m markEnd];
    [m takeEndSnapshot];                                  // tutto fissato qui, anche senza monitor dopo
    [_pending removeAllObjects]; _pendingRhythm = nil; _pendingMorph = nil;
    BOOL scenOn = CtlTrue(m.scenario[@"active"]);
    [m command:@"end_scenario" value:nil done:^(BOOL ok, NSString *e) {
        BOOL old = [e containsString:@"unknown command"];
        if (!ok && old && scenOn) [m scenarioAction:@{@"action": @"stop"} done:^(BOOL o, NSString *x, NSDictionary *r) { me->_leftSig = nil; [me refresh]; }];
        if (ok) { me->_leftSig = nil; [m refreshScenarios]; [m noteEndConfirmed]; }
        NSString *note = ok ? nil
            : (old ? @"Il monitor non ha ancora la schermata «Scenario terminato» (versione vecchia): ho messo la simulazione in pausa."
            : (!e || [e isEqualToString:@"offline"] || [e containsString:@"NON ARRIVATO"] || [e containsString:@"non risponde"])
                ? @"Monitor non raggiungibile: il debriefing funziona lo stesso (il monitor si azzera al rientro)" : VCF(@"Fine scenario non arrivata al monitor: %@", e));
        if (!ok && old) [m command:@"set_simulation_running" value:@NO];
        if (note) { [me->_debrief notice:note]; [me flash:note]; }
    }];
    [self afterDelay:0.35 run:^{ [me openDebrief:YES]; }];      // dopo la chiusura dell'avviso di conferma
}
- (void)endScenario { _endArmed = 0; [self endTapped]; }

#pragma mark - Menu del monitor e dei layout

- (void)monitorMenu {
    // 05/12: lo stato del collegamento come nella barra di stato (Multipeer: Wi-Fi diretto fra i due iPad, anche senza router)
    NSString *ls = _m.reconnecting ? @"Ricollegamento in corso…" : (_m.link.state == SFLinkConnected ? @"Collegato via Wi-Fi, direttamente fra i due iPad (anche senza router)" : @"Non collegato");
    CtlSheet *a = [CtlSheet actions:_m.monitorName ?: @"Monitor" message:VCF(@"%@. Per azzerare lo scenario tocca il timer (menu di regia).", ls)];
    CtlViewController *me = self; CtlModel *m = _m;
    NSString *lt = _m.state[@"layout"] ? VCF(@"Layout: %@", [self layoutName:_m.state[@"layout"]]) : nil;
    [a addTitle:lt ? [lt stringByAppendingString:@" · cambia"] : @"Layout del monitor" style:CtlSheetNormal handler:^{ [me afterDelay:0.25 run:^{ [me layoutMenu]; }]; }];
    [a addTitle:@"Allarmi, audio, movimenti" style:CtlSheetNormal handler:^{ [me openMonitorPanel]; }];
    [a addTitle:@"Trend dei parametri" style:CtlSheetNormal handler:^{ [me->_fxPanel openIn:me.view tab:0]; [me refresh]; }];
    [a addTitle:[_sel isEqualToString:@"sala"] ? @"Chiudi la Sala" : @"Sala: video e audio dal monitor" style:CtlSheetNormal handler:^{ [me openSala]; }];
    [a addTitle:VCF(@"Aspetto: %@ · cambia", CtlLight ? @"chiaro" : @"scuro") style:CtlSheetNormal handler:^{ [me afterDelay:0.25 run:^{ [me themeMenu]; }]; }];
    [a addTitle:@"Aggiornamenti" style:CtlSheetNormal handler:^{ [me afterDelay:0.25 run:^{ [[CtlUpdater shared] showMenuWithModel:m]; }]; }];   // 05/12 un clic da GitHub
    [a addTitle:@"Scollega e scegli un altro monitor" style:CtlSheetNormal handler:^{ [m forgetMonitor]; }];
    a.cancelTitle = @"Annulla";
    [a present];
}
// 05/12: aspetto del controller, Scuro (di serie) o Chiaro; si applica subito e resta per i prossimi avvii.
// Riguarda solo questo controller: il monitor dei partecipanti non cambia.
- (void)themeMenu {
    CtlSheet *sh = [CtlSheet actions:@"Aspetto del controller" message:@"Solo su questo controller: il monitor dei partecipanti non cambia. La scelta resta per i prossimi avvii."];
    sh.idPrefix = @"theme"; sh.columns = 2;
    NSMutableArray *items = [NSMutableArray array];
    for (NSArray *t in @[@[@"dark", @"Scuro", @"Di serie: fondo scuro, per la sala di regia in penombra"], @[@"light", @"Chiaro", @"Fondo chiaro, per gli ambienti molto illuminati"]]) {
        BOOL light = [t[0] isEqualToString:@"light"];
        CtlSheetItem *it = [CtlSheetItem itemWithTitle:t[1] handler:^(CtlButton *b) { CtlThemeSet(light); }];
        it.sub = t[2]; it.selected = light == CtlLight; it.ident = [@"theme." stringByAppendingString:t[0]];
        [items addObject:it];
    }
    [sh addSection:[CtlSheetSection sectionWithTitle:nil items:items empty:nil]];
    sh.cancelTitle = @"Chiudi";
    [sh present];
}
- (void)confirmReset {
    NSInteger pn = [self pendingCount];
    CtlSheet *a = [CtlSheet confirm:@"Azzerare lo scenario?" message:[@"Parametri, sonde, contatori e orologio tornano all'inizio e il monitor si spegne. Gli scenari salvati restano."
        stringByAppendingString:pn > 0 ? VCF(@"\n\nAttenzione: %@ in attesa (%@) verranno scartate.", pn == 1 ? @"1 modifica" : VCF(@"%ld modifiche", (long)pn), [self pendingSummary]) : @""]];
    CtlViewController *me = self;
    [a addTitle:@"Azzera" style:CtlSheetDestructive handler:^{
        [me->_pending removeAllObjects]; me->_pendingRhythm = nil; me->_pendingMorph = nil; me->_lastState = nil;
        [me->_m command:@"reset_scenario" value:nil];
    }];
    [a present];
}
// elenco e nomi dei layout arrivano dal monitor (campo "layouts" dello stato)
- (NSString *)layoutName:(id)lid {
    for (id l in CtlArr(_m.state[@"layouts"]) ?: @[]) if ([CtlDict(l)[@"id"] isEqual:lid]) return VCDesc(CtlDict(l)[@"name"]);
    return CtlStr(lid) ?: @"--";
}
// pannello nel tema: sezioni «Default» e «Personalizzati»; ogni layout è una tessera con miniatura, nome, tipo e «● In uso».
// Tocco = set_layout con l'esito sulla tessera; al ✓ il pannello si chiude da solo. In sola osservazione: lucchetto.
- (void)layoutMenu {
    NSString *cur = CtlStr(_m.state[@"layout"]);
    NSArray *list = CtlArr(_m.state[@"layouts"]) ?: @[];
    CtlViewController *me = self; CtlModel *m = _m;
    NSArray *kindRank = @[@"icu", @"ward", @"defib", @"aed"];
    BOOL obs = _observing;
    CtlSheet *sh = [CtlSheet actions:@"Layout del monitor" message:@"Che cosa vede il partecipante sul monitor"];
    sh.idPrefix = @"layout"; sh.columns = 3;
    if (obs) sh.banner = VCF(@"Sola osservazione: comanda %@. Puoi consultare l'elenco; per cambiare layout tocca «Prendi il comando».", _obsWho ?: @"un collega");
    __block BOOL busy = NO;
    __weak CtlSheet *wsh = sh;
    for (NSArray *cat in @[@[@"default", @"Default"], @[@"custom", @"Personalizzati"]]) {
        NSMutableArray *group = [NSMutableArray array];
        for (id x in list) { NSDictionary *d = CtlDict(x); if (!d) continue; NSString *c = [d[@"category"] isEqual:@"custom"] ? @"custom" : @"default"; if ([c isEqualToString:cat[0]]) [group addObject:d]; }
        NSArray *sorted = [group sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            NSUInteger ia = [kindRank indexOfObject:CtlStr(a[@"kind"]) ?: @""], ib = [kindRank indexOfObject:CtlStr(b[@"kind"]) ?: @""];
            if (ia == NSNotFound) ia = kindRank.count; if (ib == NSNotFound) ib = kindRank.count;
            return ia < ib ? NSOrderedAscending : (ia > ib ? NSOrderedDescending : NSOrderedSame);
        }];
        if (!sorted.count && [cat[0] isEqualToString:@"default"]) continue;
        NSMutableArray *items = [NSMutableArray array];
        for (NSDictionary *item in sorted) {
            NSString *l = CtlStr(item[@"id"]), *nm = CtlStr(item[@"name"]) ?: l ?: @"";
            __block __weak CtlSheetItem *selfItem = nil;
            CtlSheetItem *it = [CtlSheetItem itemWithTitle:nm handler:^(CtlButton *b) {
                CtlSheet *s = wsh;
                if (me->_observing) {
                    [s note:VCF(@"Comanda %@: tocca «Prendi il comando» per cambiare layout", me->_obsWho ?: @"un collega") color:CTL_AMBER sec:4];
                    [m command:@"set_layout" value:l];      // non parte: il modello lo blocca e mostra l'avviso breve
                    return;
                }
                if (busy || !l) return;
                busy = YES;
                [b fbSending]; [s note:@"Invio al monitor…" color:nil sec:0];
                me->_layoutAskedAt = CACurrentMediaTime();       // scelto da qui: la regia cambia subito
                [m command:@"set_layout" value:l done:^(BOOL ok, NSString *e) {
                    busy = NO;
                    if (ok) {
                        [b fbDone:YES]; if (selfItem) [s markSelected:selfItem]; [s note:[@"Eseguito dal monitor: " stringByAppendingString:nm] color:CTL_GREEN sec:0];
                        [me flash:[@"Layout del monitor: " stringByAppendingString:nm]];
                        [me afterDelay:0.9 run:^{ [s dismiss]; }];
                    } else if (e) { [b fbDone:NO]; [s note:VCF(@"Non arrivato al monitor: %@", e) color:CTL_RED sec:6]; }
                    else { [b fbClear]; [s note:nil color:nil sec:0]; }
                }];
            }];
            it.sub = CtlLayoutKindName(CtlStr(item[@"kind"])); it.selected = l && [l isEqualToString:cur]; it.thumb = CtlStr(item[@"kind"]) ?: @"";
            it.ident = [@"layout." stringByAppendingString:l ?: nm]; it.keepOpen = YES; it.locked = obs;
            selfItem = it;
            [items addObject:it];
        }
        [sh addSection:[CtlSheetSection sectionWithTitle:cat[1] items:items empty:[cat[0] isEqualToString:@"custom"] ? @"Nessun layout personalizzato: vedi la guida per crearne uno" : nil]];
    }
    sh.cancelTitle = @"Chiudi";
    [sh present];
}

#pragma mark - Sonde e azioni

// a scenario avviato staccare una sonda attaccata chiede un secondo tocco entro 3 s; attaccare resta a un tocco
- (void)sensorTapped:(CtlSensorTile *)t {
    double now = CACurrentMediaTime(); CtlViewController *me = self;
    if (t.isOn && !_observing && ![VCScenPhase(_m.state) isEqualToString:@"ready"]) {
        if (now < _sensorArmed[t.key].doubleValue) { [_sensorArmed removeObjectForKey:t.key]; [self sensorSet:t on:NO]; [self refresh]; return; }
        _sensorArmed[t.key] = @(now + 3); [t setArmed:YES];
        [self flashInfo:VCF(@"Tocca di nuovo «%@» entro 3 s per staccarla dal paziente", SensorName(t.key)) sec:3];
        [self afterDelay:3.1 run:^{ [me refresh]; }];
        return;
    }
    [self sensorSet:t on:!t.isOn];
}
- (void)ventilate {
    CtlButton *vb = _ventBtn;
    [self send:vb name:@"ventilate" value:nil critical:NO ok:nil extra:nil then:nil];
    [UIView animateWithDuration:0.12 animations:^{ vb.backgroundColor = [CTL_GREEN colorWithAlphaComponent:0.45]; }
                     completion:^(BOOL f) { [UIView animateWithDuration:0.35 animations:^{ vb.backgroundColor = CTL_CARD2; }]; }];
}
// RCP ferma → parte subito (qualità corretta) e si apre il pannello; RCP in corso → si riapre il pannello (si ferma solo con
// «Interrompi RCP»). In sola osservazione il pannello si apre in lettura. Un tocco doppio = un tocco.
- (void)cprTapped {
    double now = CACurrentMediaTime();
    if (now - _cprTapAt < 0.8) return;
    _cprTapAt = now;
    if (!_observing && ![_cprPanel cprActive]) [_cprPanel startCpr];
    [_cprPanel openIn:self.view]; [self refresh]; [self refreshMsg];
}
- (void)toggleMute {
    BOOL on = [_m.state[@"alarms_muted_remaining_s"] integerValue] <= 0;
    [self send:_muteBtn name:@"mute_alarms" value:@((BOOL)on) critical:NO ok:on ? @"Eseguito dal monitor: allarmi silenziati" : @"Eseguito dal monitor: allarmi riattivati" extra:nil then:nil];
}
- (void)touchPatient { [self send:_touchBtn name:@"patient_touch" value:nil critical:NO ok:@"Eseguito dal monitor: tocco operatore, 3 s di artefatto" extra:nil then:nil]; }

#pragma mark - Colonna sinistra

- (void)leftChanged {
    [[NSUserDefaults standardUserDefaults] setInteger:_leftSeg.selectedSegmentIndex forKey:@"sf_left"];
    _open = -1; _leftSig = nil;
    _leftResetTop = YES;                                 // ogni scheda si apre dall'inizio
    if (_leftSeg.selectedSegmentIndex == 1) [_m refreshScenarios];
    if (_leftSeg.selectedSegmentIndex == 3) [_m.storia sync:YES];      // invii in sospeso e archivio del monitor
    [self refresh];
}
- (NSArray<NSDictionary *> *)allStates { return [VCPresetStates() arrayByAddingObjectsFromArray:_custom ?: @[]]; }
// dopo ogni ricostruzione lo scorrimento va riportato dentro i limiti del nuovo contenuto e della nuova altezza
- (void)fixLeftScroll:(CGFloat)contentH keep:(CGFloat)keep {
    _leftScroll.contentSize = CGSizeMake(VCLW, contentH);
    CGFloat maxY = MAX(0, contentH - _leftScroll.bounds.size.height);
    CGFloat y = _leftResetTop ? 0 : MIN(MAX(0, keep), maxY);
    _leftResetTop = NO;
    if (_leftScroll.contentOffset.y != y) _leftScroll.contentOffset = CGPointMake(0, y);
}
// riga dell'elenco: titolo + dettaglio a destra; se aperta, sotto compaiono testo e pulsanti
- (CGFloat)addRow:(NSString *)title detail:(NSString *)detail marked:(BOOL)marked index:(NSInteger)idx y:(CGFloat)y
             body:(NSString *)body buttons:(NSArray<CtlButton *> *)buttons {
    CGFloat W = VCLW; BOOL open = idx == _open;
    // titolo sempre intero: la riga cresce quando il nome va su più righe
    NSString *tt = marked ? [@"▸ " stringByAppendingString:title ?: @""] : (title ?: @"");
    CGFloat tw = W - 12 - 12 - 80;
    UILabel *t = CtlLabel(CGRectMake(12, 0, tw, 50), tt, 15, marked, marked ? CTL_GREEN : CTL_INK); t.numberOfLines = 0;
    CGFloat th = ceil([t sizeThatFits:CGSizeMake(tw, 400)].height), rh = MAX(50, th + 14);
    t.frame = CGRectMake(12, (rh - th) / 2, tw, th);
    UIControl *row = [[UIControl alloc] initWithFrame:CGRectMake(6, y, W - 12, rh)];
    row.backgroundColor = open ? CTL_CARD2 : [UIColor clearColor]; row.layer.cornerRadius = 9; row.tag = idx;
    row.accessibilityIdentifier = VCF(@"left.row.%ld", (long)idx);
    [row addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
    if (marked) {       // «siamo qui»: barra verde + freccia, mai solo colore
        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 8, 4, rh - 16)]; bar.backgroundColor = CTL_GREEN; bar.layer.cornerRadius = 2; bar.userInteractionEnabled = NO; [row addSubview:bar];
    }
    t.userInteractionEnabled = NO; [row addSubview:t];
    // la riga si apre (dettagli e tasti sotto): «›» a destra, ruotato verso il basso quando è aperta; righe separate da un filo
    UILabel *chev = CtlLabel(CGRectMake(W - 12 - 20, 0, 14, rh), @"›", 20, YES, open ? CTL_TINT : CTL_INK3); chev.textAlignment = NSTextAlignmentCenter;
    chev.userInteractionEnabled = NO; if (open) chev.transform = CGAffineTransformMakeRotation(M_PI_2); [row addSubview:chev];
    if (!open) { UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(12, rh - 0.5, W - 36, 0.5)]; sep.backgroundColor = CTL_LINE; sep.userInteractionEnabled = NO; [row addSubview:sep]; }
    UILabel *d = CtlLabel(CGRectMake(W - 12 - 22 - 56, 0, 52, rh), detail, 12, NO, CTL_INK3); d.textAlignment = NSTextAlignmentRight; d.font = CtlDigits(12, NO);
    d.adjustsFontSizeToFitWidth = YES; d.minimumScaleFactor = 0.8; d.userInteractionEnabled = NO; [row addSubview:d];
    [_leftScroll addSubview:row];
    y += rh + 2;
    if (!open) return y;
    UIView *ex = [[UIView alloc] initWithFrame:CGRectMake(6, y - 2, W - 12, 10)]; ex.backgroundColor = CTL_CARD2; ex.layer.cornerRadius = 9;
    UILabel *b = CtlLabel(CGRectMake(12, 4, W - 36, 10), body, 12.5, NO, CTL_INK2); b.numberOfLines = 0;
    CGSize sz = [b sizeThatFits:CGSizeMake(W - 36, 2000)]; b.frame = CGRectMake(12, 4, W - 36, sz.height); [ex addSubview:b];
    CGFloat by = CGRectGetMaxY(b.frame) + 8;
    for (CtlButton *btn in buttons) { btn.frame = CGRectMake(10, by, W - 32, btn.frame.size.height ?: 42); [ex addSubview:btn]; by += btn.frame.size.height + 6; }
    ex.frame = CGRectMake(6, y - 2, W - 12, by + 4);
    [_leftScroll addSubview:ex];
    _openRect = CGRectMake(0, row.frame.origin.y - 4, W, CGRectGetMaxY(ex.frame) - row.frame.origin.y + 12);
    return CGRectGetMaxY(ex.frame) + 6;
}
- (void)rowTapped:(UIControl *)row { if (CACurrentMediaTime() < _rowsFrozenUntil) return; _open = _open == row.tag ? -1 : row.tag; _leftSig = nil; [self refresh]; }
- (void)setFooter:(NSArray<UIView *> *)views height:(CGFloat)h {
    for (UIView *v in [_leftFooter.subviews copy]) [v removeFromSuperview];
    _leftFooter.frame = CGRectMake(0, VCLEFTH - h, VCLW, h);
    _leftScroll.frame = CGRectMake(0, 0, VCLW, VCLEFTH - h);
    if (h > 0) { UIView *ln = [[UIView alloc] initWithFrame:CGRectMake(0, 0, VCLW, 0.5)]; ln.backgroundColor = CTL_LINE; [_leftFooter addSubview:ln]; }
    for (UIView *v in views) [_leftFooter addSubview:v];
}

- (void)refreshLeft {
    NSInteger seg = _leftSeg.selectedSegmentIndex;
    BOOL scen = seg == 1, reg = seg == 2;
    if (_debrief.presentingViewController) [_debrief reload];
    if (_m.logSession != _quickSession) { _quickSession = _m.logSession; [_quickCount removeAllObjects]; if (reg) _leftSig = nil; }
    if (reg) { [self refreshRegistro]; return; }
    if (seg == 3) { [self refreshStoria]; return; }
    NSDictionary *run = _m.scenario ?: @{};
    BOOL active = CtlTrue(run[@"active"]);
    // quando uno scenario parte o finisce l'elenco cambia natura (scenari ↔ fasi): si riparte chiusi e dall'alto
    NSString *runKey = active ? VCDesc(run[@"id"]) : @"";
    if (![runKey isEqualToString:_lastRunKey]) { if (_lastRunKey) { _open = -1; _leftResetTop = YES; } _lastRunKey = runKey; }
    NSString *sig = scen ? VCF(@"S|%d|%@|%@|%ld|%lu|%@|%d", active, run[@"id"], run[@"phase"], (long)_open, (unsigned long)_m.scenarios.hash, _m.scenarios ? @"y" : @"n", (int)(CACurrentMediaTime() < _endArmed))
                         : VCF(@"T|%ld|%@|%lu", (long)_open, _lastState, (unsigned long)_custom.count);
    if (scen && active) _phaseClock.text = VCClock([run[@"phase_time_s"] integerValue]);
    if ([sig isEqualToString:_leftSig]) return;
    if (_leftScroll.dragging || _leftScroll.decelerating) return;       // mai ricostruire sotto il dito
    _leftSig = sig; _openRect = CGRectZero;
    CGFloat keep = _leftScroll.contentOffset.y;
    for (UIView *v in [_leftScroll.subviews copy]) [v removeFromSuperview];
    _phaseClock = nil;
    CGFloat y = 6; CtlViewController *me = self;

    if (!scen) {
        // ----- Stati: pacchetti di parametri attivabili con un tocco -----
        NSArray *sts = [self allStates]; NSInteger i = 0, nPre = (NSInteger)VCPresetStates().count;
        for (NSDictionary *st in sts) {
            NSInteger idx = i; BOOL custom = i >= nPre;
            CtlButton *go = [CtlButton buttonWithTitle:VCF(@"Attiva · %@", VCDur([st[@"d"] integerValue])) style:CtlButtonFilled color:CTL_TINT frame:CGRectMake(0, 0, 0, 44) target:nil action:NULL];
            go.accessibilityIdentifier = @"state.go";
            go.onTap = ^{ [me guardPending:VCF(@"Attivare lo stato «%@»", VCDesc(st[@"n"])) go:^{ [me activateState:idx]; }]; };
            NSMutableArray *btns = [NSMutableArray arrayWithObject:go];
            if (custom) {
                CtlButton *del = [CtlButton buttonWithTitle:@"Elimina questo stato" style:CtlButtonTinted color:CTL_RED frame:CGRectMake(0, 0, 0, 36) target:nil action:NULL];
                del.titleLabel.font = [UIFont systemFontOfSize:CtlFS(13)]; del.onTap = ^{ [me deleteState:idx]; };
                [btns addObject:del];
            }
            NSMutableDictionary *ex = [CtlDict(st[@"now"]) ?: @{} mutableCopy]; if (st[@"ecg"]) ex[@"ecg_morphology"] = st[@"ecg"];
            y = [self addRow:VCDesc(st[@"n"]) detail:VCDur([st[@"d"] integerValue]) marked:[st[@"n"] isEqual:_lastState] index:i y:y
                        body:CtlDescribeBlock(CtlStr(st[@"r"]), CtlDict(st[@"p"]), ex) buttons:btns];
            i++;
        }
        CtlButton *save = [CtlButton buttonWithTitle:@"Salva lo stato attuale" style:CtlButtonTinted color:CTL_TINT frame:CGRectMake(10, 8, VCLW - 20, 40) target:self action:@selector(saveState)];
        save.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; save.accessibilityIdentifier = @"state.save"; [save setIcon:@"plus" above:NO];
        [self setFooter:@[save] height:56];
    } else if (!_m.scenarios) {
        UILabel *l = CtlLabel(CGRectMake(16, 16, VCLW - 32, 120), @"Questo monitor non ha ancora gli scenari: va aggiornato similFranz Monitor (versione 0.12 o successiva).", 14, NO, CTL_INK2);
        l.numberOfLines = 0; [_leftScroll addSubview:l]; y = 140;
        [self setFooter:@[] height:0];
    } else if (!active) {
        // ----- Scenari salvati sul monitor -----
        NSInteger i = 0;
        for (NSDictionary *sc in _m.scenarios) {
            NSArray *ph = CtlArr(sc[@"phases"]) ?: @[]; id sid = sc[@"id"];
            NSMutableString *body = [NSMutableString string];
            if ([CtlStr(sc[@"notes"]) length]) [body appendFormat:@"%@\n\n", sc[@"notes"]];
            NSInteger n = 1; for (id p in ph) [body appendFormat:@"%ld. %@\n", (long)n++, VCDesc(CtlDict(p)[@"name"])];
            CtlButton *go = [CtlButton buttonWithTitle:@"Avvia lo scenario" style:CtlButtonFilled color:CTL_GREEN frame:CGRectMake(0, 0, 0, 44) target:nil action:NULL];
            go.accessibilityIdentifier = @"scen.start"; go.onTap = ^{ [me scenario:@{@"action": @"start", @"id": sid ?: [NSNull null], @"phase": @0} flash:@"Scenario avviato: fase 1"]; };
            CtlButton *ed = [CtlButton buttonWithTitle:@"Modifica" style:CtlButtonQuiet color:nil frame:CGRectMake(0, 0, 0, 38) target:nil action:NULL];
            ed.accessibilityIdentifier = @"scen.edit"; ed.onTap = ^{ [me editScenario:sc]; };
            y = [self addRow:VCDesc(sc[@"name"]) detail:VCF(@"%lu fasi", (unsigned long)ph.count) marked:NO index:i y:y body:body buttons:@[go, ed]];
            i++;
        }
        CtlButton *nw = [CtlButton buttonWithTitle:@"Nuovo scenario" style:CtlButtonTinted color:CTL_TINT frame:CGRectMake(10, 8, VCLW - 20, 40) target:nil action:NULL];
        nw.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; nw.accessibilityIdentifier = @"scen.new"; [nw setIcon:@"plus" above:NO]; nw.onTap = ^{ [me editScenario:nil]; };
        [self setFooter:@[nw] height:56];
    } else {
        // ----- Scenario in corso: le fasi avanzano solo quando lo dice l'istruttore -----
        NSDictionary *sc = nil; for (NSDictionary *s in _m.scenarios) if ([s[@"id"] isEqual:run[@"id"]]) sc = s;
        UILabel *nm = CtlLabel(CGRectMake(16, y + 2, VCLW - 32, 36), CtlStr(run[@"name"]), 13, YES, CTL_INK2); nm.numberOfLines = 2; [_leftScroll addSubview:nm];
        y += 42;
        NSInteger cur = [run[@"phase"] integerValue], i = 0;
        for (id p0 in CtlArr(sc[@"phases"]) ?: @[]) {
            NSDictionary *p = CtlDict(p0) ?: @{};
            NSInteger idx = i; BOOL here = i == cur;
            NSString *note = CtlStr(p[@"note"]);
            NSString *body = VCF(@"%@\nTransizione: %@%@", CtlDescribeBlock(CtlStr(p[@"rhythm"]), CtlDict(p[@"params"]), p), VCDur([p[@"duration_s"] integerValue]),
                                 note.length ? [@"\n\n" stringByAppendingString:note] : @"");
            CtlButton *go = [CtlButton buttonWithTitle:here ? @"Riapplica questa fase" : @"Vai a questa fase" style:here ? CtlButtonQuiet : CtlButtonFilled color:CTL_TINT frame:CGRectMake(0, 0, 0, 42) target:nil action:NULL];
            go.accessibilityIdentifier = @"scen.goto";
            go.onTap = ^{ me->_open = -1; [me scenario:@{@"action": @"goto", @"phase": @(idx)} flash:VCF(@"Fase %ld: %@", (long)idx + 1, VCDesc(p[@"name"]))]; };
            CGFloat y0 = y;
            NSInteger ds = [p[@"duration_s"] integerValue];
            y = [self addRow:VCF(@"%ld. %@", (long)i + 1, VCDesc(p[@"name"])) detail:here ? VCClock([run[@"phase_time_s"] integerValue]) : (ds > 0 ? VCDur(ds) : @"")
                      marked:here index:i y:y body:body buttons:@[go]];
            if (here) {
                for (UIView *v in _leftScroll.subviews) if (v.tag == i && [v isKindOfClass:[UIControl class]] && fabs(v.frame.origin.y - y0) < 1)
                    for (UILabel *l in v.subviews) if ([l isKindOfClass:[UILabel class]] && l.textAlignment == NSTextAlignmentRight) { _phaseClock = l; l.textColor = CTL_GREEN; }
                if (note.length && _open != i) {          // la nota della fase corrente è sempre in vista
                    UILabel *nl = CtlLabel(CGRectMake(22, y - 2, VCLW - 38, 10), note, 12, NO, CTL_INK2); nl.numberOfLines = 0;
                    CGSize sz = [nl sizeThatFits:CGSizeMake(VCLW - 38, 600)]; nl.frame = CGRectMake(22, y - 2, VCLW - 38, sz.height); [_leftScroll addSubview:nl];
                    y += sz.height + 8;
                }
            }
            i++;
        }
        NSString *next = CtlStr(run[@"next_name"]);
        CtlButton *nx = [CtlButton buttonWithTitle:next ? VCF(@"Fase successiva\n%@", next) : @"Ultima fase raggiunta" style:CtlButtonFilled color:CTL_GREEN frame:CGRectMake(10, 8, VCLW - 20, 64) target:nil action:NULL];
        nx.enabled = next != nil; nx.accessibilityIdentifier = @"scen.next";
        // fase di arrivo assoluta (goto N+1, idempotente): un secondo tocco non fa saltare una fase
        NSInteger nextIdx = cur + 1;
        nx.onTap = ^{ me->_open = -1; [me scenario:@{@"action": @"goto", @"phase": @(nextIdx)} flash:[@"Fase successiva: " stringByAppendingString:next ?: @""]]; };
        CtlButton *end = [CtlButton buttonWithTitle:@"Termina lo scenario" style:CtlButtonQuiet color:CTL_RED frame:CGRectMake(10, 80, VCLW - 20, 36) target:self action:@selector(endScenario)];
        end.titleLabel.font = [UIFont systemFontOfSize:CtlFS(13)]; end.accessibilityIdentifier = @"scen.end";
        [self setFooter:@[nx, end] height:124];
    }
    [self fixLeftScroll:y + 6 keep:keep];
    if (_open >= 0 && !CGRectIsEmpty(_openRect)) [_leftScroll scrollRectToVisible:_openRect animated:NO];
}

#pragma mark - Registro e piano di debriefing

- (void)refreshRegistro {
    NSDictionary *last = _m.log.lastObject;
    NSString *lastText = last ? VCF(@"%@  %@", VCClock([last[@"t"] integerValue]), VCDesc(last[@"text"])) : @"Registro di questa sessione: vuoto";
    // prima di «Avvia» niente registro e niente piano di debriefing
    BOOL ready = [VCScenPhase(_m.state) isEqualToString:@"ready"];
    NSString *debTitle = ready ? @"Piano di debriefing · dopo «Avvia»" : VCF(@"Piano di debriefing · %lu voci", (unsigned long)_m.log.count);
    NSString *sig = VCF(@"R|%d|%@|%d|%d", (int)_m.logAvailable, _quickCount, (int)(CACurrentMediaTime() < _quickFlashUntil), (int)ready);
    if ([sig isEqualToString:_leftSig]) {
        if (![_regLast.text isEqualToString:lastText]) _regLast.text = lastText;
        if (![[_regDeb titleForState:UIControlStateNormal] isEqualToString:debTitle]) [_regDeb setTitle:debTitle forState:UIControlStateNormal];
        return;
    }
    if (_leftScroll.dragging || _leftScroll.decelerating) return;
    _leftSig = sig; _openRect = CGRectZero; _phaseClock = nil;
    CGFloat keep = _leftScroll.contentOffset.y;
    for (UIView *v in [_leftScroll.subviews copy]) [v removeFromSuperview];
    CGFloat y = 4; NSInteger idx = 0; CtlViewController *me = self;
    if (!_m.logAvailable) {
        UILabel *l = CtlLabel(CGRectMake(16, 16, VCLW - 32, 120), @"Questo monitor non ha ancora il registro: va aggiornato similFranz Monitor.", 14, NO, CTL_INK2); l.numberOfLines = 0; [_leftScroll addSubview:l];
        [self setFooter:@[] height:0]; [self fixLeftScroll:140 keep:0]; return;
    }
    if (ready) {
        UILabel *rn = CtlLabel(CGRectMake(12, y + 6, VCLW - 24, 48), @"Il registro parte con «Avvia»: prima le voci restano spente (anche per chi annota).", 12.5, YES, CTL_YELLOW);
        rn.numberOfLines = 3; rn.accessibilityIdentifier = @"log.readyNote"; [_leftScroll addSubview:rn]; y += 58;
    }
    for (NSArray *q in QuickMenu()) {
        if (q.count == 1) { [_leftScroll addSubview:CtlLabel(CGRectMake(14, y + 8, VCLW - 28, 16), q[0], 10.5, YES, CTL_INK3)]; y += 28; continue; }
        NSString *kind = q[0], *text = q[1];
        UIColor *col = CtlLogKindColor(kind);
        BOOL just = [text isEqualToString:_quickFlash] && CACurrentMediaTime() < _quickFlashUntil;
        UIControl *row = [[UIControl alloc] initWithFrame:CGRectMake(6, y, VCLW - 12, 40)];
        row.backgroundColor = just ? [col colorWithAlphaComponent:0.30] : CTL_CARD2; row.layer.cornerRadius = 9;
        row.accessibilityIdentifier = VCF(@"quick.%ld", (long)idx);
        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 7, 4, 26)]; bar.backgroundColor = col; bar.layer.cornerRadius = 2; bar.userInteractionEnabled = NO; [row addSubview:bar];
        NSInteger n = _quickCount[text].integerValue;
        UILabel *t = CtlLabel(CGRectMake(14, 0, n ? VCLW - 66 : VCLW - 34, 40), just ? [@"✓ " stringByAppendingString:text] : text, 14, NO, CTL_INK);
        t.numberOfLines = 2; t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.85; t.userInteractionEnabled = NO; [row addSubview:t];
        if (n) { UILabel *c = CtlLabel(CGRectMake(VCLW - 48, 0, 28, 40), VCF(@"%ld", (long)n), 14, YES, col); c.font = CtlDigits(14, YES); c.textAlignment = NSTextAlignmentRight; c.userInteractionEnabled = NO; [row addSubview:c]; }
        [row addTarget:self action:@selector(quickTapped:) forControlEvents:UIControlEventTouchUpInside]; row.tag = idx;
        if (ready) row.alpha = 0.4;
        [_leftScroll addSubview:row];
        y += 44; idx++;
    }
    CGFloat contentH = y + 6;
    UILabel *lastL = CtlLabel(CGRectMake(12, 6, VCLW - 24, 34), lastText, 11.5, NO, CTL_INK2);
    lastL.numberOfLines = 2; _regLast = lastL;
    CtlButton *deb = [CtlButton buttonWithTitle:debTitle style:CtlButtonFilled color:CTL_TINT frame:CGRectMake(10, 44, VCLW - 20, 44) target:nil action:NULL];
    deb.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; deb.maxLines = 1; deb.minFont = 11; deb.accessibilityIdentifier = @"log.debrief"; deb.onTap = ^{ [me openDebrief:NO]; }; _regDeb = deb;
    if (ready) [deb setStyle:CtlButtonQuiet color:nil];
    [self setFooter:@[lastL, deb] height:96];
    [self fixLeftScroll:contentH keep:keep];
}
- (void)quickTapped:(UIControl *)row {
    NSInteger idx = 0; NSArray *hit = nil;
    for (NSArray *q in QuickMenu()) { if (q.count == 1) continue; if (idx == row.tag) { hit = q; break; } idx++; }
    if (!hit) return;
    if ([VCScenPhase(_m.state) isEqualToString:@"ready"]) { [self flash:kNotStartedText]; return; }
    NSString *kind = hit[0], *text = hit[1], *tag = [hit[2] length] ? hit[2] : nil;
    if ([text hasSuffix:@"…"]) { [self askQuick:kind title:[text substringToIndex:text.length - 1]]; return; }
    // 05/12: le voci rapide dei farmaci passano dal modulo Farmaci (effetto + una dose sola entro 60 s con pannello e monitor)
    NSDictionary *give = @{@"Adrenalina 1 mg": @{@"drug": @"adrenalina", @"dose": @"1"},
                           @"Amiodarone 300 mg": @{@"drug": @"amiodarone", @"dose": @"300"},
                           @"Amiodarone 150 mg": @{@"drug": @"amiodarone", @"dose": @"150"},
                           @"Atropina 0,5 mg": @{@"drug": @"atropina", @"dose": @"0.5"},
                           @"Liquidi 500 ml": @{@"drug": @"liquidi", @"dose": @"500"}}[text];
    if (give) {
        CtlViewController *me = self;
        [self flash:VCF(@"In invio: %@", text)];
        [_m command:@"give_drug" value:give done:^(BOOL ok, NSString *e) {
            if (!ok) { [me flash:e ?: @"Farmaco non inviato"]; return; }
            me->_quickCount[text] = @(me->_quickCount[text].integerValue + 1);
            me->_quickFlash = [text copy]; me->_quickFlashUntil = CACurrentMediaTime() + 1.6; me->_leftSig = nil;
            [me flash:VCF(@"Somministrato: %@", text)]; [me refresh];
            [me afterDelay:1.7 run:^{ me->_leftSig = nil; [me refresh]; }];
        }];
        return;
    }
    [self logQuick:kind text:text tag:tag key:text];
}
// «Registrato» e il contatore solo quando il monitor ha confermato la voce; se il collegamento è giù resta in coda col tempo del tocco
- (void)logQuick:(NSString *)kind text:(NSString *)text tag:(NSString *)tag key:(NSString *)key {
    NSInteger t = [_m.state[@"scenario_time_s"] integerValue];
    CtlViewController *me = self;
    _quickFlash = [key copy]; _quickFlashUntil = CACurrentMediaTime() + 1.6; _leftSig = nil;
    [self flash:VCF(@"In invio al registro (%@): %@", VCClock(t), text)];
    [_m logAdd:kind text:text tag:tag tapClock:t done:^(BOOL ok, NSString *e) {
        if (!ok) return;
        me->_quickCount[key] = @(me->_quickCount[key].integerValue + 1);
        me->_quickFlash = [key copy]; me->_quickFlashUntil = CACurrentMediaTime() + 1.6; me->_leftSig = nil;
        [me flash:VCF(@"Registrato a %@: %@", VCClock(t), text)];
        [me refresh];
        [me afterDelay:1.7 run:^{ me->_leftSig = nil; [me refresh]; }];
    }];
    if (!_m.reconnecting || _m.stage == CtlStageReady) { [self refresh]; [self afterDelay:1.7 run:^{ me->_leftSig = nil; [me refresh]; }]; }
    else { [self flash:VCF(@"Collegamento giù: «%@» resta in coda con il tempo %@", text, VCClock(t))]; [self refresh]; }
}
// voce con testo libero: due parole dell'istruttore
- (void)askQuick:(NSString *)kind title:(NSString *)title {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:@"Scrivi due parole: finiscono nel registro con il tempo di scenario." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.autocapitalizationType = UITextAutocapitalizationTypeSentences; tf.placeholder = [kind isEqualToString:@"drug"] ? @"es. Midazolam 2 mg" : @"es. Comunicazione a circuito chiuso"; }];
    CtlViewController *me = self; __weak UIAlertController *wa = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Annulla" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Registra" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *t = [wa.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (t.length) [me logQuick:kind text:t tag:nil key:[title stringByAppendingString:@"…"]];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
// all = dopo FINE SCENARIO: cronologia completa; «Chiudi» chiede se salvare in Storia Sim, poi si azzera lo scenario
- (void)openDebrief:(BOOL)all {
    if (self.presentedViewController) return;
    if ([VCScenPhase(_m.state) isEqualToString:@"ready"] && !(all && _m.endSnap)) { [self flash:kNotStartedText]; return; }
    if (all) _endReopenTried = YES;
    CtlDebriefView *d = [[CtlDebriefView alloc] initWithModel:_m]; _debrief = d; d.startAll = all; d.fromEnd = all;
    CtlViewController *me = self;
    d.onEndChoice = ^(BOOL saved) { [me afterEndChoice:saved]; };
    d.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:d animated:YES completion:nil];
}
// «Salva in Storia Sim» o «Non salvare»: azzeramento automatico; se il monitor non risponde resta in sospeso e parte al rientro
- (void)afterEndChoice:(BOOL)saved {
    _endReopenTried = YES;
    [_pending removeAllObjects]; _pendingRhythm = nil; _pendingMorph = nil; _lastState = nil; _m.endMark = nil;
    [_m requestReset:saved];
    [_m clearEndSnap];
    if (_m.stage != CtlStageReady) [self flash:VCF(@"%@ · monitor non raggiungibile: lo azzero da solo appena torni nella sala di simulazione", saved ? @"Salvata in Storia Sim (PDF pronto)" : @"Non salvata") sec:10];
    _leftSig = nil; [self refresh];
}

#pragma mark - Storia Sim

- (void)refreshStoria {
    CtlStoria *st = _m.storia;
    [st sync:NO];                                         // al più ogni 30 s; all'apertura della scheda subito
    NSArray *list = [st list];
    NSString *sig = VCF(@"H|%ld|%lu|%@", (long)st.rev, (unsigned long)list.count, st.status ?: @"");
    if ([sig isEqualToString:_leftSig]) return;
    if (_leftScroll.dragging || _leftScroll.decelerating) return;
    _leftSig = sig; _openRect = CGRectZero; _phaseClock = nil;
    CGFloat keep = _leftScroll.contentOffset.y;
    for (UIView *v in [_leftScroll.subviews copy]) [v removeFromSuperview];
    CGFloat y = 6; CtlViewController *me = self;
    if (!list.count) {
        // stato vuoto centrato nella carta: icona, titolo, come si arriva qui
        CGFloat avail = _leftScroll.bounds.size.height - _leftFooter.frame.size.height, top = MAX(16, floor(avail / 2 - 120));
        UIImageView *ic = [[UIImageView alloc] initWithFrame:CGRectMake(VCLW / 2 - 20, top, 40, 40)]; ic.image = CtlIcon(@"doc", 40, CTL_INK3); ic.contentMode = UIViewContentModeCenter; [_leftScroll addSubview:ic];
        UILabel *h = CtlLabel(CGRectMake(16, top + 52, VCLW - 32, 22), @"Nessuna simulazione salvata", 16, YES, CTL_INK); h.textAlignment = NSTextAlignmentCenter; [_leftScroll addSubview:h];
        UILabel *l = CtlLabel(CGRectMake(20, top + 80, VCLW - 40, 120), @"A fine simulazione: FINE SCENARIO → piano di debriefing (titolo e squadra in «Squadra ed esito») → «Chiudi» → «Salva in Storia Sim».", 13, NO, CTL_INK2);
        l.numberOfLines = 0; l.textAlignment = NSTextAlignmentCenter; [l sizeToFit]; l.frame = CGRectMake(20, top + 80, VCLW - 40, l.frame.size.height); [_leftScroll addSubview:l];
        y = CGRectGetMaxY(l.frame) + 16;
    }
    NSInteger i = 0;
    for (NSDictionary *r in list) {
        UIControl *row = [[UIControl alloc] initWithFrame:CGRectMake(6, y, VCLW - 12, 64)]; row.backgroundColor = CTL_CARD2; row.layer.cornerRadius = 9;
        row.accessibilityIdentifier = VCF(@"storia.row.%ld", (long)i); row.tag = i;
        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 10, 4, 44)]; bar.backgroundColor = CTL_TINT; bar.layer.cornerRadius = 2; bar.userInteractionEnabled = NO; [row addSubview:bar];
        UILabel *t = CtlLabel(CGRectMake(14, 6, VCLW - 36, 22), VCDesc(r[@"title"]), 15, YES, CTL_INK); t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.75; t.userInteractionEnabled = NO; [row addSubview:t];
        NSUInteger nTeam = CtlArr(r[@"team"]).count;
        BOOL unsent = CtlTrue(CtlDict(r[@"_local"])[@"unsent"]);
        NSString *sub = VCF(@"%@ · %@ · %@", VCDesc(r[@"date_text"]), VCClock([r[@"duration_s"] integerValue]), nTeam == 1 ? @"1 partecipante" : VCF(@"%lu partecipanti", (unsigned long)nTeam));
        UILabel *d = CtlLabel(CGRectMake(14, 30, VCLW - 36, 16), sub, 12, NO, CTL_INK2); d.adjustsFontSizeToFitWidth = YES; d.minimumScaleFactor = 0.8; d.userInteractionEnabled = NO; [row addSubview:d];
        UILabel *u = CtlLabel(CGRectMake(14, 46, VCLW - 36, 14), unsent ? @"solo su questo iPad: da inviare al monitor" : @"inviata al monitor", 10.5, unsent, unsent ? CTL_ORANGE : CTL_INK3);
        u.adjustsFontSizeToFitWidth = YES; u.minimumScaleFactor = 0.8; u.userInteractionEnabled = NO; [row addSubview:u];
        [row addTarget:self action:@selector(storiaTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_leftScroll addSubview:row];
        y += 70; i++;
    }
    NSMutableArray *views = [NSMutableArray array]; CGFloat fh = 0;
    if (st.status) { UILabel *l = CtlLabel(CGRectMake(12, 6, VCLW - 24, 30), st.status, 11, NO, CTL_YELLOW); l.numberOfLines = 2; l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.8; [views addObject:l]; fh = 36; }
    CtlButton *folder = [CtlButton buttonWithTitle:@"Apri la cartella dei PDF" style:CtlButtonQuiet color:nil frame:CGRectMake(10, fh + 8, VCLW - 20, 40) target:nil action:NULL];
    folder.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; folder.maxLines = 1; folder.accessibilityIdentifier = @"storia.folder"; folder.onTap = ^{ [me openPdf:nil]; };
    [views addObject:folder];
    [self setFooter:views height:fh + 56];
    [self fixLeftScroll:y + 6 keep:keep];
}
- (void)storiaTapped:(UIControl *)row {
    NSArray *list = [_m.storia list];
    if (row.tag >= 0 && row.tag < (NSInteger)list.count) [self openArchived:list[row.tag]];
}
- (void)openArchived:(NSDictionary *)r {
    if (self.presentedViewController) return;
    NSString *ident = CtlStr(r[@"id"]); if (!ident) return;
    NSDictionary *rec = [_m.storia load:ident] ?: r;
    CtlDebriefView *d = [[CtlDebriefView alloc] initWithModel:_m record:rec];
    CtlViewController *me = self;
    d.onDeleted = ^{ me->_leftSig = nil; [me flash:@"Simulazione eliminata da Storia Sim"]; [me refresh]; };
    d.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:d animated:YES completion:nil];
}
// path nil = elenco dei PDF della cartella Storia Sim
- (void)openPdf:(NSString *)path {
    if (self.presentedViewController) return;
    CtlPdfViewer *v = [[CtlPdfViewer alloc] initWithPath:path];
    v.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:v animated:YES completion:nil];
}

#pragma mark - Scenari e stati

- (void)scenario:(NSDictionary *)body flash:(NSString *)text {
    // avvio e fasi cambiano i parametri: prima si avvisa delle modifiche in attesa; «Termina» lascia il paziente com'è
    NSString *act = CtlStr(body[@"action"]);
    if ([act isEqualToString:@"stop"]) { [self doScenario:body flash:text clear:NO]; return; }
    NSString *what = @{@"start": @"Avviare lo scenario", @"goto": @"Andare a questa fase", @"next": @"Passare alla fase successiva"}[act ?: @""] ?: @"Cambiare fase";
    CtlViewController *me = self;
    [self guardPending:what go:^{ [me doScenario:body flash:text clear:YES]; }];
}
// una richiesta di scenario alla volta, più 1 s dopo il tocco (niente doppio salto di fase)
- (void)doScenario:(NSDictionary *)body flash:(NSString *)text clear:(BOOL)clear {
    if (_scenBusy || CACurrentMediaTime() < _scenBusyUntil) return;
    _scenBusy = YES; _scenBusyUntil = CACurrentMediaTime() + 1.0;
    CtlViewController *me = self;
    if ([body[@"action"] isEqual:@"start"]) for (NSDictionary *s in _m.scenarios) if ([s[@"id"] isEqual:body[@"id"]]) [_m.storia noteScenario:s];
    [_m scenarioAction:body done:^(BOOL ok, NSString *e, NSDictionary *r) {
        me->_scenBusy = NO;
        if (ok) { if (clear) { [me->_pending removeAllObjects]; me->_pendingRhythm = nil; me->_pendingMorph = nil; } [me flash:text]; }
        me->_leftSig = nil; [me refresh];
    }];
}
- (void)activateState:(NSInteger)idx {
    if (CACurrentMediaTime() < _stateBusyUntil) return;          // doppio tocco su «Attiva» = un solo stato
    _stateBusyUntil = CACurrentMediaTime() + 1.5;
    NSArray *all = [self allStates]; if (idx < 0 || idx >= (NSInteger)all.count) return;
    NSDictionary *st = all[idx];
    NSDictionary *p = CtlDict(st[@"p"]) ?: @{};
    NSString *name = VCF(@"Stato «%@» attivato · %@", VCDesc(st[@"n"]), VCDur([st[@"d"] integerValue]));
    CtlViewController *me = self; CtlModel *m = _m;
    void (^logIt)(void) = ^{ [m logAdd:@"phase" text:name tag:nil]; [me flash:name]; };   // la voce solo quando il monitor ha accettato
    if (p.count || st[@"r"] || st[@"ecg"]) {
        NSMutableDictionary *v = [@{@"params": p, @"duration_s": st[@"d"] ?: @0} mutableCopy];
        if (st[@"ecg"]) v[@"ecg_morphology"] = st[@"ecg"];
        if (st[@"r"]) { v[@"rhythm"] = st[@"r"]; v[@"onset"] = [self onsetMode]; _lastRhy = @[@"transition", [v copy]]; }
        [_m command:@"transition" value:v done:^(BOOL ok, NSString *e) { if (ok) logIt(); }];
    }
    NSDictionary *now = CtlDict(st[@"now"]);
    if (now[@"crt_s"]) [_m command:@"set_crt" value:now[@"crt_s"]];
    if (now[@"temperature_c"]) [_m command:@"set_temperature" value:now[@"temperature_c"]];
    if (!p.count && !st[@"r"] && !st[@"ecg"]) logIt();
    _rowsFrozenUntil = CACurrentMediaTime() + 1.5;
    _lastState = [CtlStr(st[@"n"]) copy]; _open = -1; [_pending removeAllObjects]; _pendingRhythm = nil; _pendingMorph = nil;
    [_m.storia noteState:_lastState];
    if (_m.stage != CtlStageReady) [self flash:VCF(@"Collegamento giù: «%@» in coda", VCDesc(st[@"n"]))];
    _leftSig = nil; [self refresh];
}
// eliminare uno stato personale chiede conferma
- (void)deleteState:(NSInteger)idx {
    NSInteger i = idx - (NSInteger)VCPresetStates().count;
    if (i < 0 || i >= (NSInteger)_custom.count) return;
    NSString *nome = VCDesc(_custom[i][@"n"]); CtlViewController *me = self;
    CtlSheet *a = [CtlSheet confirm:VCF(@"Eliminare lo stato «%@»?", nome) message:@"Lo stato salvato sparisce da questo controller. Non si può annullare."];
    [a addTitle:@"Elimina" style:CtlSheetDestructive handler:^{
        NSInteger j = idx - (NSInteger)VCPresetStates().count;
        if (j < 0 || j >= (NSInteger)me->_custom.count || ![VCDesc(me->_custom[j][@"n"]) isEqualToString:nome]) return;
        [me->_custom removeObjectAtIndex:j]; [[NSUserDefaults standardUserDefaults] setObject:me->_custom forKey:@"sf_states"];
        me->_open = -1; me->_leftSig = nil; [me refresh];
    }];
    [a present];
}
- (NSDictionary *)currentBlock {
    NSMutableDictionary *p = [NSMutableDictionary dictionary];
    for (NSString *k in @[@"heart_rate_bpm", @"systolic_mmhg", @"diastolic_mmhg", @"spo2_percent", @"respiratory_rate_rpm", @"etco2_mmhg"]) { id v = [self valueFor:k]; if (v) p[k] = v; }
    NSMutableDictionary *b = [@{@"params": p} mutableCopy];
    if (CtlStr(_m.state[@"rhythm"])) b[@"rhythm"] = _m.state[@"rhythm"];
    if ([self valueFor:@"temperature_c"]) b[@"temperature_c"] = [self valueFor:@"temperature_c"];
    if ([self valueFor:@"crt_s"]) b[@"crt_s"] = [self valueFor:@"crt_s"];
    CtlMorph *em = CtlEcgOf(_m.state); if (!em.isNormal) b[@"ecg_morphology"] = CtlEcgPayload(em);
    return b;
}
- (void)saveState {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Salva lo stato attuale"
        message:@"I valori veri del paziente in questo momento diventano uno stato richiamabile con un tocco." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.placeholder = @"Nome dello stato"; tf.autocapitalizationType = UITextAutocapitalizationTypeSentences; }];
    CtlViewController *me = self; __weak UIAlertController *wa = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Annulla" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Salva" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *n = [wa.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (!n.length) n = VCF(@"Stato %lu", (unsigned long)me->_custom.count + 1);
        NSDictionary *b = [me currentBlock];
        NSMutableDictionary *now = [NSMutableDictionary dictionary];
        if (b[@"crt_s"]) now[@"crt_s"] = b[@"crt_s"];
        if (b[@"temperature_c"]) now[@"temperature_c"] = b[@"temperature_c"];
        NSMutableDictionary *stt = [@{@"n": n, @"d": @30, @"r": b[@"rhythm"] ?: @"sinus", @"p": b[@"params"], @"now": now} mutableCopy];
        if (b[@"ecg_morphology"]) stt[@"ecg"] = b[@"ecg_morphology"];
        [me->_custom addObject:stt];
        [[NSUserDefaults standardUserDefaults] setObject:me->_custom forKey:@"sf_states"];
        me->_leftSig = nil; [me refresh];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)editScenario:(NSDictionary *)sc {
    CtlScenarioEditor *ed = [[CtlScenarioEditor alloc] initWithScenario:sc currentBlock:[self currentBlock]];
    CtlViewController *me = self; __weak CtlScenarioEditor *wed = ed;
    ed.onSave = ^(NSDictionary *scenario) {
        [me->_m scenarioAction:@{@"action": @"save", @"scenario": scenario} done:^(BOOL ok, NSString *e, NSDictionary *r) {
            if (ok) { [wed dismissViewControllerAnimated:YES completion:nil]; me->_open = -1; me->_leftSig = nil; [me flash:@"Scenario salvato sul monitor"]; [me refresh]; }
            else [wed showError:e ?: @"il monitor non ha risposto"];
        }];
    };
    ed.onDelete = ^(NSString *sid) {
        [me->_m scenarioAction:@{@"action": @"delete", @"id": sid} done:^(BOOL ok, NSString *e, NSDictionary *r) {
            if (ok) { [wed dismissViewControllerAnimated:YES completion:nil]; me->_open = -1; me->_leftSig = nil; [me refresh]; }
            else [wed showError:e ?: @"il monitor non ha risposto"];
        }];
    };
    ed.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:ed animated:YES completion:nil];
}
@end
