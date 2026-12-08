#import "CtlModel.h"
#import "CtlStoria.h"
#import "SFLog.h"
#import "SFUpdate.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

static NSString *const kPinKey = @"sf_pin", *const kMonKey = @"sf_monitor", *const kClientKey = @"sf_client";
static NSString *const kResetPendingKey = @"sf_reset_pending";
const double kReconnectGrace = 60.0;
static const double kCmdMaxAge = 15.0;          // un comando non arrivato si rimanda per al massimo 15 s
static const double kLogMaxAge = 180.0;         // una voce del registro si tiene in coda fino a 3 minuti
static const double kUncertainMaxAge = 120.0;   // partito senza risposta: si verifica al ricollegamento per 2 minuti

NSString *CtlDataDir(void) {
    static NSString *dir;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/SimilFranz_Controller"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    });
    return dir;
}
static NSString *EndSnapPath(void) { return [CtlDataDir() stringByAppendingPathComponent:@"fine_scenario.json"]; }
static double NowEpoch(void) { return [[NSDate date] timeIntervalSince1970]; }
static void After(double s, dispatch_block_t b) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), b); }
static void Async(dispatch_block_t b) { dispatch_async(dispatch_get_main_queue(), b); }
static NSInteger Int0(id v) { return [v isKindOfClass:[NSNumber class]] ? [v integerValue] : -1; }

// comando in attesa di conferma dal monitor (coda dei comandi durante una caduta del collegamento)
@interface CtlQueued : NSObject
@property (nonatomic, copy) NSString *path, *label, *ident, *key;
@property (nonatomic, copy) NSDictionary *body;
@property (nonatomic, copy) void (^done)(BOOL, NSString *, NSDictionary *);
@property (nonatomic) BOOL isLog, sending, sentOnce;
@property (nonatomic) NSInteger tapClock;
@property (nonatomic) double at;
@end
@implementation CtlQueued
@end

@implementation CtlModel {
    NSString *_pin, *_wanted, *_clientId, *_clientName;
    NSTimer *_timer; BOOL _polling; NSInteger _cmdSeq;
    BOOL _authorized, _suspended, _resumeReconnect;
    NSMutableArray<NSDictionary *> *_logEntries; NSInteger _logNext; BOOL _logLoading; NSInteger _silent;
    NSMutableArray<CtlQueued *> *_queue, *_uncertain; NSMutableArray<NSString *> *_lostList;
    BOOL _flushing; NSInteger _cmdNum;
    double _lastPollAt, _lastCmdAt, _pollRtt;
    BOOL _warnedBattery, _warnedVolume;
    NSNumber *_clockEstimate; double _wallSentAt; BOOL _wallUnsupported;
    NSDictionary *_debugOverlay;
    double _trendReadAt;
    BOOL _resetSending; double _resetAskedAt, _resetRetryAt;
    CtlStoria *_storiaObj;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        _pin = [d stringForKey:kPinKey]; _wanted = [d stringForKey:kMonKey];
        _clientId = [d stringForKey:kClientKey];
        if (!_clientId.length) {
            _clientId = [NSString stringWithFormat:@"ipad-%08x%08x", arc4random(), arc4random()];
            [d setObject:_clientId forKey:kClientKey];
        }
        // nome con cui questo controller compare sul monitor (preferenza "sf_name"; il numero distingue più controller)
        _clientName = [d stringForKey:@"sf_name"].length ? [d stringForKey:@"sf_name"] : @"similFranz Controller 1";
        _queue = [NSMutableArray array]; _uncertain = [NSMutableArray array]; _lostList = [NSMutableArray array];
        _wallSentAt = -1e9; _trendReadAt = -100;
        [self loadAway];
        _link = [[SFLink alloc] initWithDisplayName:_clientName];
        __weak CtlModel *me = self;
        _link.onChange = ^{ [me linkChanged]; };
    }
    return self;
}

- (void)notify { if (self.onUpdate) self.onUpdate(); }
- (void)setMessage:(NSString *)t { _lastMessage = [t copy]; _lastMessageAt = CACurrentMediaTime(); }
- (void)notice:(NSString *)t { SFLog(@"avviso: %@", t); if (self.onNotice) self.onNotice(t); }
- (NSArray<NSDictionary *> *)log { return [_logEntries copy] ?: @[]; }
// si può comandare: nessuno comanda, comandiamo noi, oppure chi comanda è fermo da più di un minuto (il primo comando passa)
- (BOOL)mine { return !_controller || [_controller[@"mine"] boolValue] || ![_controller[@"active"] boolValue] || [_controller[@"protected"] isEqual:@NO]; }
- (NSString *)monitorName { return _link.connectedName ?: _wanted; }
- (BOOL)awayOK { return _endSnap != nil || _resetPending != nil; }
- (BOOL)reconnecting { return _reconnectSince > 0 && (self.awayOK || CACurrentMediaTime() - _reconnectSince < kReconnectGrace); }
- (NSInteger)queued { return (NSInteger)_queue.count; }
- (NSArray<NSString *> *)lost { return [_lostList copy]; }
- (void)clearLost { [_lostList removeAllObjects]; [self notify]; }
- (double)pollRtt { return _pollRtt; }
- (BOOL)linkSlow { return _link.state == SFLinkConnected && (_silent > 0 || _pollRtt > 0.7); }
- (CtlStoria *)storia { if (!_storiaObj) _storiaObj = [[CtlStoria alloc] initWithModel:self]; return _storiaObj; }

- (void)start {
    _suspended = NO;
    [_link start];
    if (!_timer) _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    // di ritorno dal secondo piano con un monitor già autorizzato: la regia resta a schermo con «Ricollegamento…»
    if (_resumeReconnect) { _resumeReconnect = NO; if (_reconnectSince == 0) _reconnectSince = CACurrentMediaTime(); }
    [self notify];
}
- (void)suspend {
    _suspended = YES;
    [_timer invalidate]; _timer = nil;
    // app in background (iPad bloccato): lascia libero il comando, così nessuno resta bloccato
    BOOL release = _authorized && [_controller[@"mine"] boolValue];
    if (release) [self control:@"release"];
    _resumeReconnect = _authorized || self.reconnecting;
    _authorized = NO; _stage = CtlStageSearching; _reconnectSince = 0;
    if (release) After(0.4, ^{ if (!self->_timer) [self->_link stop]; });
    else [_link stop];
}

- (void)connect:(SFLinkMonitor *)m {
    _reconnectSince = 0; [self failQueue:@"scelto un altro monitor"];
    if (![m.name isEqualToString:_wanted]) _clockEstimate = nil;
    _wanted = [m.name copy];
    [[NSUserDefaults standardUserDefaults] setObject:_wanted forKey:kMonKey];
    _pinError = nil;
    [_link connectTo:m];
}

- (void)forgetMonitor {
    _reconnectSince = 0; [self failQueue:@"monitor scollegato"];
    _wanted = nil; [[NSUserDefaults standardUserDefaults] removeObjectForKey:kMonKey]; _clockEstimate = nil;
    if (_authorized && self.mine) [self control:@"release"];
    _authorized = NO; _state = nil; _controller = nil; _scenario = nil;
    After(0.3, ^{ [self->_link disconnect]; });
}

- (void)linkChanged {
    switch (_link.state) {
        case SFLinkIdle: {
            _monitorTablet = nil; _pollRtt = 0;
            // caduta mentre si comandava: si entra nel «Ricollegamento…» (la regia resta visibile)
            if (_authorized && _reconnectSince == 0) { _reconnectSince = CACurrentMediaTime(); SFLog(@"collegamento caduto: ricollegamento (la regia resta a schermo)"); }
            _authorized = NO; _stage = CtlStageSearching;
            // il monitor abbinato è di nuovo visibile nella ricerca: ci si ricollega da soli (SFLink, dopo una caduta, svuota
            // l'elenco e riparte da una ricerca pulita: nessun nuovo invito immediato)
            if (_wanted) for (SFLinkMonitor *m in _link.monitors) if ([m.name isEqualToString:_wanted]) { [_link connectTo:m]; break; }
            break;
        }
        case SFLinkConnecting:
            if (_authorized && _reconnectSince == 0) _reconnectSince = CACurrentMediaTime();
            _authorized = NO; _stage = CtlStageConnecting; break;
        case SFLinkConnected:
            if (!_authorized) {
                if (_pin.length) { _stage = CtlStageConnecting; [self poll]; }
                else { _reconnectSince = 0; _stage = CtlStageNeedPin; }
            }
            break;
    }
    [self notify];
}

- (NSDictionary *)headers {
    return @{@"X-SimulaFranz-Token": _pin ?: @"", @"X-SimulaFranz-Client": _clientId,
             @"X-SimulaFranz-Client-Name": [_clientName stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]] ?: @"iPad",
             @"X-SimulaFranz-Client-Kind": @"ipad"};
}
- (NSDictionary *)liveHeaders { return [self headers]; }

- (void)submitPin:(NSString *)pin {
    _pin = [pin copy]; _pinError = nil;
    _stage = CtlStageConnecting; [self notify];
    [self poll];
}

- (NSDictionary *)overlaid:(NSDictionary *)st {
    if (!_debugOverlay) return st;
    NSMutableDictionary *out = [st mutableCopy];
    [_debugOverlay enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) {
        id cur = out[k];
        if ([v isKindOfClass:[NSDictionary class]] && [cur isKindOfClass:[NSDictionary class]]) { NSMutableDictionary *m = [cur mutableCopy]; [m addEntriesFromDictionary:v]; out[k] = m; }
        else out[k] = v;
    }];
    return out;
}
- (void)applyDebugOverlay:(NSDictionary *)o { _debugOverlay = [o copy]; if (_state) _state = [self overlaid:_state]; [self notify]; }

// Risposta comune: aggiorna stato, controller, scenario; gestisce PIN errato e "monitor in uso"
- (BOOL)absorb:(NSInteger)status body:(NSDictionary *)b {
    if (status == 0 || !b) return NO;
    if (status == 401 || status == 429) {
        _authorized = NO; _stage = CtlStageNeedPin; _reconnectSince = 0;
        _pinError = status == 401 ? @"PIN non valido" : @"Troppi tentativi: riprovare fra mezzo minuto";
        if (status == 401) { _pin = nil; [[NSUserDefaults standardUserDefaults] removeObjectForKey:kPinKey]; [self failQueue:@"PIN non più valido"]; }
        return NO;
    }
    if (CtlDict(b[@"controller"])) _controller = b[@"controller"];
    if (CtlDict(b[@"scenario"])) _scenario = b[@"scenario"];
    if (CtlArr(b[@"scenarios"])) _scenarios = b[@"scenarios"];
    if (CtlDict(b[@"state"])) _state = [self overlaid:b[@"state"]];
    if (b[@"tablet"]) [self tabletSeen:CtlDict(b[@"tablet"])];
    [self trendTick];
    id ln = b[@"log_next"];
    if (CtlNum(ln) && strcmp([ln objCType], @encode(BOOL)) != 0) {      // il registro è cresciuto (o è stato svuotato): si rilegge
        NSInteger n = [ln integerValue];
        _logAvailable = YES;
        NSInteger sid = [b[@"log_session"] integerValue];
        if (sid != _logSession) { _logSession = sid; _logEntries = nil; _logNext = 0; [self loadLog]; }      // sessione nuova: si riparte da lì
        else if (n != _logNext && status == 200) [self loadLog];
    }
    if (status == 200 && !_authorized && !_suspended) {
        _authorized = YES; _stage = CtlStageReady; _pinError = nil;
        [[NSUserDefaults standardUserDefaults] setObject:_pin forKey:kPinKey];
        BOOL back = _reconnectSince > 0;
        _reconnectSince = 0;
        SFLog(@"autorizzato dal monitor \"%@\"%@", _link.connectedName, back ? @" (ricollegato)" : @"");
        [self refreshScenarios];
        [self checkUpdate];
        _wallUnsupported = NO; Async(^{ [self sendWallClock:NO]; });
        // dopo un ricollegamento il registro si rilegge solo se è cambiata la sessione (sopra), non da capo
        if (!back) { _logEntries = nil; _logNext = 0; }
        Async(^{ [self flushQueue]; });
        Async(^{ [self.storia sync:YES]; });
    }
    if (status == 200 && _queue.count) Async(^{ [self flushQueue]; });
    if (status == 200 && _authorized) {
        [self updateEndSnap];
        if (_resetPending) [self trySendReset];
        if (_uncertain.count) [self verifyUncertain];
        if (self.storia.unsentCount > 0) [self.storia sync:NO];
    }
    return status == 200;
}

- (void)tick {
    double now = CACurrentMediaTime();
    // lettura dello stato ogni secondo; ogni mezzo secondo per 3 s dopo un comando
    double every = now - _lastCmdAt < 3 ? 0.5 : 1.0;
    if (_link.state == SFLinkConnected && _pin.length && (_authorized || _stage == CtlStageConnecting) && now - _lastPollAt >= every - 0.05) [self poll];
    [self expireQueue];
    if (_authorized && now - _wallSentAt >= 600) [self sendWallClock:NO];
    if (_reconnectSince > 0 && !self.awayOK && now - _reconnectSince >= kReconnectGrace) {
        _reconnectSince = 0; [self failQueue:@"il monitor non risponde da un minuto"];
        SFLog(@"ricollegamento non riuscito in un minuto: torna la scelta del monitor");
        [self notify];
    } else if (_reconnectSince > 0) [self notify];      // la fascia «Ricollegamento… N s» si aggiorna
}

// tablet del monitor (batteria, in carica, volume): avvisi UNA volta per collegamento (batteria < 20 %, volume a zero)
- (void)tabletSeen:(NSDictionary *)t {
    _monitorTablet = t;
    NSNumber *bat = CtlNum(t[@"battery"]); BOOL chg = CtlTrue(t[@"charging"]);
    if (bat && bat.integerValue < 20 && !chg) { if (!_warnedBattery) { _warnedBattery = YES; [self notice:[NSString stringWithFormat:@"Batteria del monitor al %ld %%: mettilo in carica", (long)bat.integerValue]]; } }
    else if (bat && (bat.integerValue >= 25 || chg)) _warnedBattery = NO;
    NSNumber *vol = CtlNum(t[@"volume"]);
    if (vol && vol.integerValue == 0) { if (!_warnedVolume) { _warnedVolume = YES; [self notice:@"Volume del tablet monitor a zero: allarmi e bip non si sentono"]; } }
    else if (vol) _warnedVolume = NO;
}

- (void)poll {
    if (_polling) return;
    _lastPollAt = CACurrentMediaTime();
    _polling = YES; NSInteger seq = _cmdSeq;
    [_link request:@"GET" path:@"/api/v1/state" headers:[self headers] body:nil completion:^(NSInteger status, NSDictionary *b) {
        self->_polling = NO;
        // una sessione Multipeer può morire in silenzio: dopo due letture senza risposta si chiude e ci si ricollega
        if (status == 0) { if (++self->_silent >= 2) { self->_silent = 0; [self->_link resetAfterSilence]; } }
        else { self->_silent = 0; double rtt = CACurrentMediaTime() - self->_lastPollAt; self->_pollRtt = self->_pollRtt == 0 ? rtt : self->_pollRtt * 0.7 + rtt * 0.3; }
        if (status == 503) { [self notify]; return; }                // occupato: si rilegge al prossimo giro
        if (seq != self->_cmdSeq && status == 200) return;      // nel frattempo è partito un comando: lettura superata
        [self absorb:status body:b];
        [self notify];
    }];
}

static NSString *Explain(NSInteger status, NSDictionary *b) {
    if (status == 0) return @"Il monitor non risponde";
    if (status == 423) return [NSString stringWithFormat:@"Comando non eseguito: il monitor è comandato da %@", CtlStr(CtlDict(b[@"controller"])[@"name"]) ?: @"un altro controller"];
    if (status == 503) return @"Monitor occupato (troppe connessioni): comando non eseguito";
    NSString *e = CtlStr(b[@"error"]);
    if ([e containsString:@"no shock awaiting"]) return @"Esito della scarica già deciso: nessuna scarica in attesa";
    if ([e containsString:@"is not the one awaiting"]) return @"Esito non applicato: nel frattempo è arrivata un'altra scarica (rispondi alla domanda nuova)";
    return e.length ? [@"Non eseguito: " stringByAppendingString:e] : @"Comando non eseguito";
}

#pragma mark - Comandi con coda
// Ogni comando ha un identificativo (X-SimulaFranz-Cmd-Id: il monitor non lo esegue due volte); se non arriva risposta resta
// in coda e riparte da solo appena il monitor risponde, in ordine. Dopo 15 s (3 minuti per le voci del registro) è NON ARRIVATO.
// I comandi «di stato» uguali in coda si sostituiscono: parte solo l'ultimo valore.

static NSString *CoalesceKey(NSString *path, NSDictionary *body) {
    if (![path isEqualToString:@"/api/v1/command"]) return nil;
    NSString *c = CtlStr(body[@"command"]); if (!c) return nil;
    if (!([c hasPrefix:@"set_"] || [c isEqualToString:@"defib_mode"] || [c isEqualToString:@"mute_alarms"] || [c isEqualToString:@"vehicle_motion"])) return nil;
    NSDictionary *v = CtlDict(body[@"value"]);
    if (v) return [NSString stringWithFormat:@"%@|%@|%@", c, v[@"sensor"] ?: v[@"kind"] ?: @"", [[v.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","]];
    return c;
}
static NSString *LabelOf(NSDictionary *body) {
    NSString *c = CtlStr(body[@"command"]) ?: CtlStr(body[@"action"]) ?: @"comando";
    id v = body[@"value"];
    if ([c isEqualToString:@"set_rhythm"]) return [@"Ritmo " stringByAppendingString:CtlRhythmName(CtlStr(v))];
    if ([c isEqualToString:@"transition"]) return @"Transizione dei parametri";
    if ([c isEqualToString:@"drug_adenosine"]) return [NSString stringWithFormat:@"Adenosina %@ mg", CtlDict(v)[@"dose_mg"] ?: @""];
    if ([c isEqualToString:@"set_flutter_conduction"]) return [NSString stringWithFormat:@"Conduzione del flutter %@", CtlStr(v) ?: @""];
    if ([c isEqualToString:@"set_cpr"]) return CtlTrue(v) ? @"Avvio RCP" : @"Stop RCP";
    if ([c isEqualToString:@"set_sensor"]) return [NSString stringWithFormat:@"Sonda %@", CtlDict(v)[@"sensor"] ?: @""];
    if ([c isEqualToString:@"set_simulation_running"]) return CtlTrue(v) ? @"Riprendi" : @"Pausa";
    NSDictionary *names = @{@"defib_outcome": @"Esito della scarica", @"set_device_power": @"Accensione del dispositivo", @"next": @"Fase successiva",
        @"goto": @"Cambio di fase", @"start": @"Avvio dello scenario", @"stop": @"Fine dello scenario",
        @"set_volume": @"Volume", @"set_tablet_volume": @"Volume del tablet monitor", @"set_qrs_beep": @"Bip del battito", @"set_layout": @"Layout del monitor",
        @"defib_mode": @"Modo della terapia elettrica", @"set_defib_config": @"Impostazione della terapia elettrica", @"set_alarm_limits": @"Limiti di allarme",
        @"mute_alarms": @"Silenzia allarmi", @"ventilate": @"Ventilazione", @"patient_touch": @"Tocco del paziente", @"set_patient_motion": @"Movimenti del paziente",
        @"set_temperature": @"Temperatura", @"set_crt": @"Refill", @"reset_scenario": @"Azzeramento dello scenario", @"reset_clock": @"Azzeramento del timer",
        @"set_pads_contact": @"Contatto delle placche", @"set_pads_type": @"Placche pediatriche", @"set_pads_cable": @"Cavo delle placche",
        @"set_aed_child_mode": @"Modalità bambino", @"vehicle_motion": @"Ambulanza in movimento", @"set_technical_alarm": @"Allarme tecnico",
        @"undo_auto_action": @"Annulla l'avanzamento automatico", @"end_scenario": @"Fine scenario", @"start_scenario": @"Avvio dello scenario",
        @"set_ecg_morphology": @"Morfologia ECG", @"set_vf_amplitude": @"Ampiezza della FV", @"set_device_fault": @"Malfunzionamento del dispositivo",
        @"clear_device_faults": @"Dispositivo a posto", @"set_device_fault_beep": @"Bip da spento", @"set_cpr_quality": @"Qualità della RCP",
        @"assess_crt": @"Valutazione del refill", @"set_spo2_low_perfusion": @"Bassa perfusione SpO₂", @"set_spo2_signal_valid": @"Segnale SpO₂",
        @"set_auto_physiology": @"Fisiologia automatica", @"set_nibp_interval": @"NIBP automatica", @"reset_alarm_limits": @"Limiti di allarme predefiniti",
        @"set_ventilation": @"Ventilazione in arresto", @"set_cpr_view": @"Vista della RCP", @"tx12_reply": @"Risposta della Centrale",
        @"save": @"Salvataggio dello scenario", @"delete": @"Eliminazione dello scenario"};
    return names[c] ?: [c stringByReplacingOccurrencesOfString:@"_" withString:@" "];
}

- (void)post:(NSString *)path body:(NSDictionary *)body done:(void (^)(BOOL, NSString *, NSDictionary *))done {
    [self enqueue:path body:body done:done label:LabelOf(body) key:CoalesceKey(path, body) isLog:NO tapClock:-1];
}

- (void)enqueue:(NSString *)path body:(NSDictionary *)body done:(void (^)(BOOL, NSString *, NSDictionary *))done label:(NSString *)label
            key:(NSString *)key isLog:(BOOL)isLog tapClock:(NSInteger)tapClock {
    _cmdSeq++; _lastCmdAt = CACurrentMediaTime();
    CtlQueued *q = [CtlQueued new];
    q.path = path; q.body = body; q.done = done; q.label = label; q.key = key; q.isLog = isLog; q.tapClock = tapClock; q.at = CACurrentMediaTime();
    q.ident = [NSString stringWithFormat:@"%@-%ld-%ld", [_clientId substringFromIndex:MAX(0, (NSInteger)_clientId.length - 6)], (long)((long long)NowEpoch() % 100000), (long)++_cmdNum];
    if (key) {        // stesso comando di stato non ancora partito: vale solo l'ultimo valore
        for (CtlQueued *old in [_queue copy]) if ([old.key isEqualToString:key] && !old.sending) { [_queue removeObject:old]; if (old.done) old.done(NO, nil, nil); break; }
    }
    // sola osservazione (comanda un altro): il comando non parte, la regia mostra un avviso breve. Le voci del registro passano.
    if (!isLog && self.observing && self.observing()) { if (done) done(NO, nil, nil); if (self.onBlocked) self.onBlocked(); return; }
    if (!_wanted && _link.state != SFLinkConnected) {     // nessun monitor: non c'è nessuno a cui mandarlo
        [self setMessage:@"Nessun monitor collegato"]; if (done) done(NO, _lastMessage, nil); [self notify]; return;
    }
    [_queue addObject:q];
    [self flushQueue];
    if (!_authorized) [self notify];
}

// manda in ordine i comandi in coda; uno alla volta, così l'ordine resta quello dei tocchi
- (void)flushQueue {
    if (_flushing || !_queue.count) return;
    if (_link.state != SFLinkConnected || !_authorized) return;
    if (_resetSending) return;             // prima la risposta dell'azzeramento in volo
    CtlQueued *q = _queue.firstObject;
    _flushing = YES; q.sending = YES;
    NSDictionary *body = q.body;
    // voce del registro arrivata in ritardo: nel testo il tempo vero del tocco
    if (q.isLog && q.tapClock >= 0 && CACurrentMediaTime() - q.at > 3) {
        NSMutableDictionary *m = [body mutableCopy];
        m[@"text"] = [NSString stringWithFormat:@"%@ · segnata a %02ld:%02ld (arrivata in ritardo)", body[@"text"] ?: @"", (long)(q.tapClock / 60), (long)(q.tapClock % 60)];
        body = m;
    }
    NSMutableDictionary *h = [[self headers] mutableCopy]; h[@"X-SimulaFranz-Cmd-Id"] = q.ident;
    [_link request:@"POST" path:q.path headers:h body:body completion:^(NSInteger status, NSDictionary *b) {
        self->_flushing = NO; q.sending = NO;
        if (status == 0) {          // nessuna risposta: resta in coda (il monitor non lo ripete se l'aveva già eseguito)
            q.sentOnce = YES;
            SFLog(@"%@: nessuna risposta, resta in coda", q.label);
            if (++self->_silent >= 2) { self->_silent = 0; [self->_link resetAfterSilence]; }
            [self notify]; return;
        }
        if (status == 503) {        // monitor occupato: niente eseguito, si riprova fra 1 s
            self->_silent = 0;
            After(1.0, ^{ [self flushQueue]; });
            [self notify]; return;
        }
        self->_silent = 0;
        [self->_queue removeObject:q];
        BOOL ok;
        if (q.isLog) {
            ok = status == 200 && b;
            if (ok) [self absorbLog:b reset:NO live:YES];
            [self setMessage:ok ? nil : [@"Voce non registrata: " stringByAppendingString:q.label]];
        } else {
            ok = [self absorb:status body:b];
            [self setMessage:ok ? nil : Explain(status, b)];
            if (!ok) SFLog(@"%@ %@ -> %ld %@", q.path, q.body[@"command"] ?: q.body[@"action"] ?: @"", (long)status, b[@"error"] ?: @"");
        }
        if (q.done) q.done(ok, self->_lastMessage, b);
        [self notify];
        if (self->_queue.count) Async(^{ [self flushQueue]; });
    }];
}

- (void)expireQueue {
    double now = CACurrentMediaTime();
    BOOL any = NO;
    for (CtlQueued *q in [_uncertain copy]) if (!q.sending && now - q.at > kUncertainMaxAge) { [_uncertain removeObject:q]; [self lostOne:q why:@"esito non verificato: il monitor non ha risposto"]; any = YES; }
    for (CtlQueued *q in [_queue copy]) {
        if (q.sending || now - q.at <= (q.isLog ? kLogMaxAge : kCmdMaxAge)) continue;
        [_queue removeObject:q]; any = YES;
        if (q.sentOnce) { [_uncertain addObject:q]; SFLog(@"%@: scaduto senza risposta, esito da verificare al ricollegamento", q.label); }
        else [self lostOne:q why:@"il monitor non ha risposto"];
    }
    if (any) [self notify];
}
// con il monitor di nuovo raggiungibile si chiede l'esito dei comandi incerti (per id)
- (void)verifyUncertain {
    for (CtlQueued *q in [_uncertain copy]) {
        if (q.sending) continue;
        q.sending = YES;
        [_link request:@"GET" path:[@"/api/v1/command?id=" stringByAppendingString:q.ident] headers:[self headers] body:nil completion:^(NSInteger status, NSDictionary *b) {
            q.sending = NO;
            if (status == 0 || ![self->_uncertain containsObject:q]) return;
            [self->_uncertain removeObject:q];
            if (status == 200 && CtlTrue(b[@"done"])) { SFLog(@"%@: eseguito dal monitor (verificato dopo la scadenza)", q.label); if (q.done) q.done(YES, nil, nil); }
            else [self lostOne:q why:status == 200 ? @"il monitor non l'ha ricevuto" : @"il monitor non ha risposto"];
            [self notify];
        }];
    }
}
- (void)failQueue:(NSString *)why {
    for (CtlQueued *q in [_uncertain copy]) if (!q.sending) { [_uncertain removeObject:q]; [self lostOne:q why:why]; }
    for (CtlQueued *q in [_queue copy]) if (!q.sending) { [_queue removeObject:q]; [self lostOne:q why:why]; }
}
- (void)lostOne:(CtlQueued *)q why:(NSString *)why {
    SFLog(@"NON ARRIVATO: %@ (%@)", q.label, why);
    // la fine scenario persa durante l'uscita verso la sala debriefing: ci pensa l'azzeramento in sospeso al rientro
    if (_endSnap && [q.body[@"command"] isEqual:@"end_scenario"]) { if (q.done) q.done(NO, @"offline", nil); return; }
    [_lostList addObject:q.label]; while (_lostList.count > 6) [_lostList removeObjectAtIndex:0]; _lostAt = CACurrentMediaTime();
    [self setMessage:[NSString stringWithFormat:@"NON ARRIVATO: %@ (%@)", q.label, why]];
    if (q.done) q.done(NO, _lastMessage, nil);
}

- (void)command:(NSString *)name value:(id)value { [self command:name value:value extra:nil done:nil]; }
- (void)command:(NSString *)name value:(id)value done:(void (^)(BOOL, NSString *))done { [self command:name value:value extra:nil done:done]; }
- (void)command:(NSString *)name value:(id)value extra:(NSDictionary *)extra done:(void (^)(BOOL, NSString *))done {
    NSMutableDictionary *b = [@{@"command": name} mutableCopy];
    if (value) b[@"value"] = value;
    if (extra) [b addEntriesFromDictionary:extra];
    [self post:@"/api/v1/command" body:b done:^(BOOL ok, NSString *e, NSDictionary *r) { if (done) done(ok, e); }];
}
- (void)startNibp { [self startNibp:nil]; }
- (void)startNibp:(void (^)(BOOL, NSString *))done {
    [self enqueue:@"/api/v1/nibp/start" body:@{} done:done ? ^(BOOL ok, NSString *e, NSDictionary *r) { done(ok, e); } : nil label:@"Misura NIBP" key:@"nibp" isLog:NO tapClock:-1];
}
// il posto di comando non passa dalla coda (prendere o lasciare il comando ha senso solo adesso)
- (void)control:(NSString *)action {
    _cmdSeq++;
    [_link request:@"POST" path:@"/api/v1/control" headers:[self headers] body:@{@"action": action} completion:^(NSInteger status, NSDictionary *b) {
        BOOL ok = [self absorb:status body:b];
        [self setMessage:ok ? nil : Explain(status, b)];
        [self notify];
    }];
}
- (void)takeControl { [self control:@"take"]; }

- (void)api:(NSString *)method path:(NSString *)path body:(NSDictionary *)body done:(void (^)(NSInteger, NSDictionary *))done {
    if (_link.state != SFLinkConnected || !_authorized) { if (done) done(0, nil); return; }
    [_link request:method path:path headers:[self headers] body:body completion:done];
}

#pragma mark - Ora del monitor

- (BOOL)wallClockSynced { return CtlTrue(_state[@"wall_clock_synced"]); }
- (BOOL)controllerClockWrong {
    return [[NSCalendar currentCalendar] component:NSCalendarUnitYear fromDate:[NSDate date]] < 2025;
}
- (NSNumber *)clockOffset { return (self.wallClockSynced || self.controllerClockWrong) ? @0 : _clockEstimate; }
- (void)noteMonitorClock:(id)w {
    if (self.wallClockSynced || !CtlNum(w)) return;
    double off = NowEpoch() - [w doubleValue];
    if (!_clockEstimate || off < _clockEstimate.doubleValue) _clockEstimate = @(off);
}
- (NSNumber *)wallOf:(id)w { return CtlNum(w) ? @([w doubleValue] + self.clockOffset.doubleValue) : nil; }
// ora del controller al monitor ({"command":"set_wall_clock","value":<epoch ms>}) a ogni collegamento e poi ogni 10 minuti,
// fuori dalla coda dei comandi. Un monitor che non lo conosce si lascia stare fino al collegamento successivo.
- (void)sendWallClock:(BOOL)force {
    if (!force && (_wallUnsupported || self.controllerClockWrong)) return;
    if (_link.state != SFLinkConnected || !_authorized) return;
    _wallSentAt = CACurrentMediaTime();
    [_link request:@"POST" path:@"/api/v1/command" headers:[self headers] body:@{@"command": @"set_wall_clock", @"value": @((long long)(NowEpoch() * 1000))} completion:^(NSInteger status, NSDictionary *b) {
        NSString *e = CtlStr(b[@"error"]) ?: @"";
        if (status != 200 && [e containsString:@"unknown command"]) { self->_wallUnsupported = YES; SFLog(@"ora: il monitor non conosce set_wall_clock (versione vecchia)"); }
        else if (status != 200) self->_wallSentAt = CACurrentMediaTime() - 600 + 30;
        else SFLog(@"ora del controller mandata al monitor");
    }];
}
- (void)markEnd { _endMark = @{@"t": @([_state[@"scenario_time_s"] integerValue]), @"w": @(NowEpoch()), @"session": @(_logSession)}; }

#pragma mark - Trend

- (void)trendTick {
    if (!_state[@"trend_interval_s"] || !CtlTrue(_state[@"scenario_started"])) return;
    if (CACurrentMediaTime() - _trendReadAt < 60) return;
    _trendReadAt = CACurrentMediaTime(); [self loadTrend60:nil];
}
- (void)loadTrend60:(void (^)(NSArray<NSDictionary *> *))done {
    [self api:@"GET" path:@"/api/v1/trend?since=0&step=60" body:nil done:^(NSInteger status, NSDictionary *b) {
        NSArray *rows = status == 200 ? CtlArr(b[@"samples"]) : nil;
        if (rows) {
            self->_trendCache = rows;
            NSMutableDictionary *s = self->_endSnap;
            if (s && (!CtlTrue(s[@"end_ok"]) || !s[@"trend"] || rows.count >= CtlArr(s[@"trend"]).count)) { s[@"trend"] = rows; [self saveEndSnap]; }
        }
        if (done) done(rows);
    }];
}

#pragma mark - Aggiornamento dal monitor

static NSString *MyPackage(void) { return [NSBundle mainBundle].bundleIdentifier ?: @""; }     // it.simulafranz.controller / .pocket
static NSString *MyShort(void) { return [MyPackage() componentsSeparatedByString:@"."].lastObject ?: @""; }
static NSString *HelperPath(void) { return [NSString stringWithFormat:@"/usr/libexec/similfranz-%@-aggiorna", MyShort()]; }
static NSString *DebPath(void) { return [NSString stringWithFormat:@"/var/mobile/Library/Caches/similfranz-aggiornamento-%@.deb", MyShort()]; }

- (void)checkUpdate {
    if (![SFUpdate installerAvailable:HelperPath()]) return;           // versione senza aiutante: si aggiorna dal computer
    [_link request:@"GET" path:@"/api/v1/update" headers:[self headers] body:nil completion:^(NSInteger status, NSDictionary *b) {
        if (status != 200 || ![b[@"packages"] isKindOfClass:[NSDictionary class]]) return;
        NSString *v = b[@"packages"][MyPackage()], *mine = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"0";
        if ([v isKindOfClass:[NSString class]] && [SFUpdate compareVersion:v to:mine] == NSOrderedDescending) {
            self->_updateVersion = [v copy]; self->_updateProgress = -1;
            SFLog(@"aggiornamento disponibile sul monitor: %@ (installata %@)", v, mine);
            [self notify];
        }
    }];
}

- (void)installUpdate:(void (^)(NSString *))done {
    if (!_updateVersion) { if (done) done(@"nessun aggiornamento disponibile"); return; }
    NSMutableData *buf = [NSMutableData data];
    _updateProgress = 0; [self notify];
    __block void (^next)(void);
    __weak CtlModel *me = self;
    void (^fail)(NSString *) = ^(NSString *e) { CtlModel *s = me; if (s) { s->_updateProgress = -1; [s notify]; } next = nil; if (done) done(e); };
    next = ^{
        CtlModel *s = me; if (!s) return;
        NSString *path = [NSString stringWithFormat:@"/api/v1/update/chunk?pkg=%@&offset=%lu", MyPackage(), (unsigned long)buf.length];
        [s->_link request:@"GET" path:path headers:[s headers] body:nil completion:^(NSInteger status, NSDictionary *b) {
            CtlModel *t = me; if (!t) return;
            NSData *d = status == 200 && [b[@"data"] isKindOfClass:[NSString class]] ? [[NSData alloc] initWithBase64EncodedString:b[@"data"] options:0] : nil;
            long long size = [b[@"size"] longLongValue];
            if (!d || size <= 0 || size > 8 * 1024 * 1024) { fail(status == 0 ? @"il monitor non risponde: riprova" : @"pacchetto non disponibile sul monitor"); return; }
            [buf appendData:d];
            t->_updateProgress = (double)buf.length / size; [t notify];
            if ((long long)buf.length < size && d.length) { next(); return; }
            NSString *err = nil;
            NSString *v = [SFUpdate installDeb:buf package:MyPackage() debPath:DebPath() helper:HelperPath() error:&err];
            SFLog(@"aggiornamento %@: %@", v ? @"avviato" : @"NON riuscito", v ?: err);
            if (!v) { fail(err); return; }
            next = nil; if (done) done(nil);      // l'aiutante chiude e riapre l'app fra pochi secondi
        }];
    };
    next();
}

- (void)refreshScenarios {
    [_link request:@"GET" path:@"/api/v1/scenarios" headers:[self headers] body:nil completion:^(NSInteger status, NSDictionary *b) {
        if (status == 200) { [self absorb:status body:b]; [self notify]; }
        else if (status == 404) { self->_scenarios = nil; }      // monitor vecchio, senza scenari
    }];
}
#pragma mark - Registro

- (void)absorbLog:(NSDictionary *)b reset:(BOOL)reset live:(BOOL)live {
    if (reset || !_logEntries) _logEntries = [NSMutableArray array];
    NSArray *entries = CtlArr(b[@"log"]) ?: @[];
    NSInteger firstNew = entries.count ? [entries.firstObject[@"i"] integerValue] : NSIntegerMax;
    // registro svuotato sul monitor: gli indici ripartono da voci che abbiamo già "oltre" -> si tiene solo il nuovo
    while (_logEntries.count && [_logEntries.lastObject[@"i"] integerValue] >= firstNew) [_logEntries removeLastObject];
    [_logEntries addObjectsFromArray:entries];
    if (!reset && live) for (NSDictionary *d in entries) [self noteMonitorClock:d[@"w"]];      // voci appena nate = ora del monitor
    _logNext = [b[@"next"] integerValue];
    if (CtlDict(b[@"summary"])) _logSummary = b[@"summary"];
    if (CtlArr(b[@"sessions"])) _logSessions = b[@"sessions"];
}
- (void)loadSession:(NSInteger)sid done:(void (^)(NSArray<NSDictionary *> *, NSDictionary *))done {
    NSMutableArray *all = [NSMutableArray array];
    __block void (^step)(NSInteger); __weak CtlModel *me = self;
    step = ^(NSInteger since) {
        [me.link request:@"GET" path:[NSString stringWithFormat:@"/api/v1/log?session=%ld&since=%ld", (long)sid, (long)since] headers:[me headers] body:nil completion:^(NSInteger status, NSDictionary *b) {
            if (status != 200) { if (done) done(all, nil); step = nil; return; }
            [all addObjectsFromArray:CtlArr(b[@"log"]) ?: @[]];
            if ([b[@"more"] boolValue] && step) { step([b[@"next"] integerValue]); return; }
            if (done) done(all, CtlDict(b[@"summary"])); step = nil;
        }];
    };
    step(0);
}
- (void)newSession:(NSString *)title {
    NSMutableDictionary *body = [@{@"action": @"new_session"} mutableCopy]; if (title.length) body[@"title"] = title;
    [_link request:@"POST" path:@"/api/v1/log" headers:[self headers] body:body completion:^(NSInteger status, NSDictionary *b) {
        if (status == 200) { self->_logSession = [b[@"current_session"] integerValue]; [self absorbLog:b reset:YES live:NO]; }
        else [self setMessage:Explain(status, b)];
        [self notify];
    }];
}
- (void)loadLog {
    if (_logLoading) return;
    _logLoading = YES;
    NSInteger since = _logEntries ? _logNext : 0;
    [_link request:@"GET" path:[NSString stringWithFormat:@"/api/v1/log?since=%ld", (long)since] headers:[self headers] body:nil completion:^(NSInteger status, NSDictionary *b) {
        self->_logLoading = NO;
        if (status == 404) { self->_logAvailable = NO; return; }
        if (status != 200) return;
        // registro svuotato o sessione cambiata sul monitor mentre si leggeva: si rilegge da capo
        NSInteger cs = [b[@"current_session"] integerValue];
        BOOL cleared = [CtlDict(b[@"summary"])[@"entries"] integerValue] < (NSInteger)self->_logEntries.count || cs != self->_logSession;
        if (cs) self->_logSession = cs;
        if (cleared && since > 0) { self->_logEntries = nil; self->_logNext = 0; [self loadLog]; return; }
        [self absorbLog:b reset:since == 0 live:since > 0];
        if ([b[@"more"] boolValue]) [self loadLog];
        [self notify];
    }];
}
- (void)logAdd:(NSString *)kind text:(NSString *)text tag:(NSString *)tag { [self logAdd:kind text:text tag:tag tapClock:-1 done:nil]; }
- (void)logAdd:(NSString *)kind text:(NSString *)text tag:(NSString *)tag tapClock:(NSInteger)tapClock done:(void (^)(BOOL, NSString *))done {
    NSMutableDictionary *body = [@{@"action": @"add", @"kind": kind, @"text": text} mutableCopy];
    if (tag) body[@"tag"] = tag;
    [self enqueue:[NSString stringWithFormat:@"/api/v1/log?since=%ld", (long)_logNext] body:body
             done:^(BOOL ok, NSString *e, NSDictionary *r) { if (done) done(ok, e); }
            label:[@"Registro: " stringByAppendingString:text] key:nil isLog:YES tapClock:tapClock];
}
- (void)logClear:(void (^)(BOOL, NSString *))done {
    [_link request:@"POST" path:@"/api/v1/log" headers:[self headers] body:@{@"action": @"clear"} completion:^(NSInteger status, NSDictionary *b) {
        if (status == 200 && b) {
            // svuotando, il monitor apre una sessione nuova: istantanea di fine e azzeramento in sospeso seguono il numero nuovo
            NSInteger old = self->_logSession;
            NSInteger cs = [b[@"current_session"] integerValue]; if (cs) self->_logSession = cs;
            [self absorbLog:b reset:YES live:NO];
            NSMutableDictionary *sn = self->_endSnap;
            if (sn && Int0(sn[@"session"]) == old) {
                sn[@"session"] = @(self->_logSession); sn[@"entries"] = @[]; if (b[@"summary"]) sn[@"summary"] = b[@"summary"];
                for (NSDictionary *s in self->_logSessions) if (CtlTrue(s[@"current"])) sn[@"session_info"] = s;
                [self saveEndSnap];
            }
            if (self->_resetPending && Int0(self->_resetPending[@"session"]) == old) {
                NSMutableDictionary *n = [self->_resetPending mutableCopy]; n[@"session"] = @(self->_logSession);
                self->_resetPending = n; [[NSUserDefaults standardUserDefaults] setObject:n forKey:kResetPendingKey];
            }
        }
        if (done) done(status == 200, status == 200 ? nil : Explain(status, b));
        [self notify];
    }];
}

#pragma mark - Debriefing scollegato
// FINE SCENARIO → l'istruttore porta l'iPad in sala debriefing e il collegamento cade. Tutto quello che serve al piano di
// debriefing e al salvataggio è fissato al tocco di FINE SCENARIO («istantanea di fine»), aggiornato finché il collegamento c'è
// e la sessione è la stessa, salvato in un file. Dopo «Salva» / «Non salvare» l'azzeramento resta «in sospeso» finché il
// monitor non risponde; parte solo se il monitor è ancora sulla stessa simulazione terminata.

static id JSONSafe(id v) {      // NSNull al posto di nil, numeri e testi come sono
    return v ?: [NSNull null];
}
- (void)loadAway {
    NSData *d = [NSData dataWithContentsOfFile:EndSnapPath()];
    id j = d ? [NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:NULL] : nil;
    if (CtlDict(j)) _endSnap = j;
    _resetPending = CtlDict([[NSUserDefaults standardUserDefaults] objectForKey:kResetPendingKey]);
    if (_endSnap || _resetPending) SFLog(@"avvio: istantanea di fine %@, azzeramento in sospeso %@", _endSnap ? @"presente" : @"no", _resetPending ? @"sì" : @"no");
}
- (void)saveEndSnap {
    if (!_endSnap) [[NSFileManager defaultManager] removeItemAtPath:EndSnapPath() error:NULL];
    else {
        NSData *d = [NSJSONSerialization isValidJSONObject:_endSnap] ? [NSJSONSerialization dataWithJSONObject:_endSnap options:0 error:NULL] : nil;
        if (d) [d writeToFile:EndSnapPath() atomically:YES]; else SFLog(@"fine scenario: istantanea non scritta");
    }
    _endSnapRev++;
}
- (NSString *)layoutNameNow {
    id lid = _state[@"layout"]; if (!lid) return nil;
    for (NSDictionary *l in CtlArr(_state[@"layouts"])) if (CtlDict(l) && [l[@"id"] isEqual:lid]) return [l[@"name"] description];
    return [lid description];
}
- (NSArray *)snapEntries {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *d in self.log) { NSMutableDictionary *m = [d mutableCopy]; NSNumber *w = [self wallOf:d[@"w"]]; if (w) m[@"wall"] = w; [out addObject:m]; }
    return out;
}
- (NSDictionary *)currentSessionInfo { for (NSDictionary *s in _logSessions) if (CtlTrue(s[@"current"])) return s; return nil; }
- (void)takeEndSnapshot {
    NSDictionary *e = _endMark;
    NSMutableDictionary *s = [@{@"session": @(_logSession), @"taken_w": @((long long)NowEpoch()), @"end_ok": @NO, @"entries": [self snapEntries]} mutableCopy];
    s[@"monitor"] = JSONSafe(self.monitorName); s[@"layout"] = JSONSafe(_state[@"layout"]); s[@"layout_name"] = JSONSafe([self layoutNameNow]);
    s[@"end"] = e ? @{@"t": e[@"t"] ?: @0, @"w": e[@"w"] ?: @0} : [NSNull null];
    s[@"summary"] = JSONSafe(_logSummary); s[@"cpr"] = JSONSafe(_state[@"cpr_metrics"]);
    s[@"session_info"] = JSONSafe([self currentSessionInfo]); s[@"scenario_time_s"] = JSONSafe(_state[@"scenario_time_s"]);
    s[@"trend"] = JSONSafe(_trendCache);
    _endSnap = s; [self saveEndSnap];
    if (_authorized) [self loadTrend60:nil];
    SFLog(@"fine scenario: istantanea presa (sessione %ld, %lu voci)", (long)_logSession, (unsigned long)self.log.count);
    NSInteger sid = _logSession;
    if (_authorized) [self loadSession:sid done:^(NSArray<NSDictionary *> *all, NSDictionary *sum) {
        NSMutableDictionary *cur = self->_endSnap;
        if (!cur || Int0(cur[@"session"]) != sid || all.count < CtlArr(cur[@"entries"]).count) return;
        NSMutableArray *ents = [NSMutableArray array];
        for (NSDictionary *d in all) { NSMutableDictionary *m = [d mutableCopy]; NSNumber *w = [self wallOf:d[@"w"]]; if (w) m[@"wall"] = w; [ents addObject:m]; }
        cur[@"entries"] = ents; if (sum) cur[@"summary"] = sum;
        [self saveEndSnap]; SFLog(@"fine scenario: registro completo scaricato (%lu voci)", (unsigned long)all.count); [self notify];
    }];
}
- (void)noteEndConfirmed { if (_endSnap) { _endSnap[@"end_ok"] = @YES; [self saveEndSnap]; } }
- (void)updateEndSnap {
    NSMutableDictionary *s = _endSnap; if (!s) return;
    if (Int0(s[@"session"]) != _logSession || !_logEntries) return;
    NSUInteger n = _logEntries.count, old = CtlArr(s[@"entries"]).count;
    id cpr = _state[@"cpr_metrics"];
    BOOL changed = n > old || (n == old && _logSummary && ![_logSummary isEqual:s[@"summary"]]) || (CtlDict(cpr) && ![cpr isEqual:s[@"cpr"]]);
    if (!changed || n < old) return;
    s[@"entries"] = [self snapEntries]; if (_logSummary) s[@"summary"] = _logSummary; if (CtlDict(cpr)) s[@"cpr"] = cpr;
    NSDictionary *si = [self currentSessionInfo]; if (si) s[@"session_info"] = si;
    [self saveEndSnap];
}
- (void)clearEndSnap { if (_endSnap) { _endSnap = nil; [self saveEndSnap]; } }

- (void)requestReset:(BOOL)saved {
    NSDictionary *s = _endSnap;
    NSMutableDictionary *rp = [NSMutableDictionary dictionary];
    rp[@"session"] = s[@"session"] ?: @(_logSession);
    rp[@"monitor"] = CtlStr(s[@"monitor"]) ?: self.monitorName ?: @"";
    rp[@"end_ok"] = @((BOOL)CtlTrue(s[@"end_ok"])); rp[@"saved"] = @((BOOL)saved); rp[@"at"] = @((long long)NowEpoch());
    rp[@"id"] = [NSString stringWithFormat:@"%@-r%lld", [_clientId substringFromIndex:MAX(0, (NSInteger)_clientId.length - 6)], (long long)(NowEpoch() * 1000) % 100000000];
    _resetPending = rp; [[NSUserDefaults standardUserDefaults] setObject:rp forKey:kResetPendingKey];
    _resetAskedAt = CACurrentMediaTime();
    SFLog(@"azzeramento in sospeso (sessione %@, fine arrivata %@)", rp[@"session"], rp[@"end_ok"]);
    if (_link.state == SFLinkConnected && _authorized) [self poll];
    [self notify];
}
- (void)dropReset:(NSString *)why {
    _resetPending = nil; [[NSUserDefaults standardUserDefaults] removeObjectForKey:kResetPendingKey];
    if (why) [self notice:why];
    [self notify];
}
// chiamato da absorb (stato e sessione appena letti): manda l'azzeramento solo sulla stessa simulazione terminata
- (void)trySendReset {
    NSDictionary *rp = _resetPending; if (!rp) return;
    if (_resetSending || _link.state != SFLinkConnected || !_authorized || CACurrentMediaTime() < _resetRetryAt) return;
    if (_flushing || _queue.count) return;      // l'azzeramento sta nell'ordine della coda
    NSString *rm = CtlStr(rp[@"monitor"]);
    if (rm.length && self.monitorName.length && ![rm isEqualToString:self.monitorName]) { SFLog(@"azzeramento in sospeso di un altro monitor: lasciato"); [self dropReset:nil]; return; }
    NSDictionary *st = _state; if (!st) return;
    NSString *phase = CtlStr(st[@"scenario_phase"]);
    BOOL sameSession = !_logAvailable || _logSession == Int0(rp[@"session"]);
    BOOL endOk = CtlTrue(rp[@"end_ok"]);
    BOOL go = sameSession && (!phase || [phase isEqualToString:@"ended"] || (!endOk && ([phase isEqualToString:@"running"] || [phase isEqualToString:@"paused"])));
    if (!go) {
        SFLog(@"azzeramento in sospeso NON mandato: fase %@, sessione %ld (era %@)", phase, (long)_logSession, rp[@"session"]);
        [self dropReset:([phase isEqualToString:@"ready"] || !sameSession) ? @"Al rientro il monitor era già stato azzerato (o c'è già una simulazione nuova): non l'ho azzerato di nuovo"
                                                                            : @"Al rientro la simulazione sul monitor era ripresa: non l'ho azzerata"];
        return;
    }
    _resetSending = YES;
    BOOL quick = CACurrentMediaTime() - _resetAskedAt < 8;
    NSMutableDictionary *h = [[self headers] mutableCopy]; h[@"X-SimulaFranz-Cmd-Id"] = rp[@"id"];
    _cmdSeq++; _lastCmdAt = CACurrentMediaTime();
    [_link request:@"POST" path:@"/api/v1/command" headers:h body:@{@"command": @"reset_scenario"} completion:^(NSInteger status, NSDictionary *b) {
        self->_resetSending = NO;
        if (self->_queue.count) Async(^{ [self flushQueue]; });
        if (status == 0) return;
        if (![self->_resetPending[@"id"] isEqual:rp[@"id"]]) return;
        if (status == 200) {
            SFLog(@"azzeramento in sospeso eseguito%@", quick ? @"" : @" (al rientro)");
            [self dropReset:quick ? (CtlTrue(rp[@"saved"]) ? @"Salvata in Storia Sim · scenario azzerato" : @"Non salvata · scenario azzerato") : @"Monitor azzerato al rientro"];
            [self absorb:status body:b];
        } else {
            SFLog(@"azzeramento in sospeso rifiutato: %ld %@", (long)status, b[@"error"] ?: @"");
            if (status == 423) { self->_resetRetryAt = CACurrentMediaTime() + 3; return; }
            [self dropReset:[@"Azzeramento non eseguito: " stringByAppendingString:[Explain(status, b) stringByReplacingOccurrencesOfString:@"Non eseguito: " withString:@""]]];
        }
    }];
}
- (void)kickReset { if (_resetPending) { _resetRetryAt = 0; if (_link.state == SFLinkConnected && _authorized) [self poll]; } }

- (void)scenarioAction:(NSDictionary *)body done:(void (^)(BOOL, NSString *, NSDictionary *))done {
    [self post:@"/api/v1/scenarios" body:body done:done];
}
@end
