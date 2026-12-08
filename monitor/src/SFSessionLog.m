// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/SFSessionLog.kt (cuore Android) — back-port 04/12/2026
#import "SFSessionLog.h"
#import "SimulationState+Drugs.h"   // 05/12 farmaci
#import "SimulationState.h"
#import "SFFunzioni2211.h"
#import "AlarmManager.h"

static const NSUInteger kMaxEntries = 3000, kMaxSessions = 20;

/** ANDROID (IN-06): allarme in corso nel diario (inizio, priorità, ultimo istante visto, silenziato dopo N s) */
@interface SLAlarmJournalItem : NSObject
@property (nonatomic, copy) NSString *m;
@property (nonatomic) double t0, seen;
@property (nonatomic) NSInteger lvl;
@property (nonatomic, strong) NSNumber *muteAfter;     // nil = non silenziato
@end
@implementation SLAlarmJournalItem
@end

NSString *const SFSessionLogReplyNotification = @"SFSessionLogReplyNotification";

@implementation SFSessionLog {
    NSString *_path; SimulationState *_state;
    NSMutableArray<NSMutableDictionary *> *_e; NSInteger _next;
    NSDictionary *_prev; NSInteger _lastDefibSeq; BOOL _dirty; NSTimeInterval _savedAt;
    NSMutableArray<NSMutableDictionary *> *_sessions; NSInteger _session; NSTimeInterval _ventLoggedAt;      // {id, title, w}
    // ANDROID (avvio scenario 22/11): ultimo avvio visto (scenarioStartSeq). In PRONTO il registro non scrive; al primo segno
    // dell'avvio (voce, comando o giro di observe) si apre la sessione e si scrive «Scenario avviato».
    NSInteger _startSeqSeen;
    // ANDROID (funzioni mancanti 22/11, IN-05/IN-06): voci prodotte dal cuore (ultimo numero letto) e allarmi in corso (in ordine)
    NSInteger _stSeq;
    NSMutableArray<SLAlarmJournalItem *> *_active;
}

+ (NSArray<NSString *> *)kinds { return @[@"phase", @"patient", @"monitor", @"electric", @"timer", @"action", @"drug", @"plus", @"minus", @"note", @"alarm"]; }   // ANDROID (IN-06): + alarm

static NSDateFormatter *SLHms(void) {
    static NSDateFormatter *f; static dispatch_once_t once;
    dispatch_once(&once, ^{ f = [NSDateFormatter new]; f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; f.dateFormat = @"HH:mm:ss"; });
    return f;
}
static NSString *SLHmsOf(int64_t ms) { NSDateFormatter *f = SLHms(); @synchronized (f) { return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:ms / 1000.0]]; } }
static NSDictionary *SLDict(id v) { return [v isKindOfClass:[NSDictionary class]] ? v : @{}; }
static NSInteger SLInt(id v) { return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 0; }
static BOOL SLBool(id v) { return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : NO; }
// come "%@" (nil = "(null)")
static NSString *SLDesc(id v) { return [NSString stringWithFormat:@"%@", v]; }

- (instancetype)initWithDir:(NSString *)dir state:(SimulationState *)state {
    return [self initWithPath:dir ? [dir stringByAppendingPathComponent:@"registro.json"] : nil state:state];
}

- (instancetype)initWithPath:(NSString *)path state:(SimulationState *)state {
    if ((self = [super init])) {
        _path = [path copy]; _state = state; _e = [NSMutableArray array];
        _sessions = [NSMutableArray array]; _active = [NSMutableArray array];
        _startSeqSeen = state.scenarioStartSeq; _stSeq = [state stateEventSeq];
        NSData *d = path ? [NSData dataWithContentsOfFile:path] : nil;
        id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
        id entries = [j isKindOfClass:[NSDictionary class]] ? j[@"entries"] : ([j isKindOfClass:[NSArray class]] ? j : nil);   // vecchio formato: solo le voci
        if ([entries isKindOfClass:[NSArray class]]) for (id x in entries) if ([x isKindOfClass:[NSDictionary class]] && [x[@"text"] isKindOfClass:[NSString class]]) [_e addObject:[x mutableCopy]];
        if ([j isKindOfClass:[NSDictionary class]] && [j[@"sessions"] isKindOfClass:[NSArray class]]) for (id x in j[@"sessions"]) if ([x isKindOfClass:[NSDictionary class]]) [_sessions addObject:[x mutableCopy]];
        _next = _e.count ? SLInt(_e.lastObject[@"i"]) + 1 : 0;
        if (!_sessions.count) [_sessions addObject:[@{@"id": @1LL, @"title": @"Sessione libera", @"w": @([self nowEpoch])} mutableCopy]];
        _session = SLInt(_sessions.lastObject[@"id"]);
        if ([self countIn:_session]) [self addEntry:@"timer" text:@"similFranz Monitor riavviato (il registro è stato conservato)" tag:nil by:nil force:YES];   // ANDROID (avvio scenario 22/11): anche in PRONTO
    }
    return self;
}

// ora reale in secondi. ANDROID (ora 22/11): l'ora sincronizzata con il controller (set_wall_clock), se l'ha mandata
- (long long)nowEpoch { return (long long)([_state wallNowMs] / 1000); }

- (NSUInteger)countIn:(NSInteger)sid { NSUInteger n = 0; for (NSDictionary *d in _e) if (SLInt(d[@"s"]) == sid) n++; return n; }
- (NSInteger)currentSession { @synchronized (self) { return _session; } }

- (NSInteger)newSession:(NSString *)title {
    @synchronized (self) {
        NSString *t = [title isKindOfClass:[NSString class]] && title.length ? (title.length > 60 ? [title substringToIndex:60] : title) : @"Sessione libera";
        NSMutableDictionary *cur = _sessions.lastObject;
        if ([self countIn:_session] == 0) { cur[@"title"] = t; cur[@"w"] = @([self nowEpoch]); _dirty = YES; return _session; }
        _session++;
        [_sessions addObject:[@{@"id": @((long long)_session), @"title": t, @"w": @([self nowEpoch])} mutableCopy]];
        while (_sessions.count > kMaxSessions) {            // si tengono le ultime: la più vecchia esce con le sue voci
            NSInteger old = SLInt(_sessions.firstObject[@"id"]); [_sessions removeObjectAtIndex:0];
            [_e filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *d, NSDictionary *b) { return SLInt(d[@"s"]) != old; }]];
        }
        _dirty = YES;
        return _session;
    }
}

- (NSArray<NSDictionary *> *)sessions {
    @synchronized (self) {
        NSMutableArray *out = [NSMutableArray array];
        for (NSDictionary *m in _sessions) {
            NSInteger sid = SLInt(m[@"id"]), n = 0, dur = 0;
            for (NSDictionary *d in _e) if (SLInt(d[@"s"]) == sid) { n++; dur = MAX(dur, SLInt(d[@"t"])); }
            [out addObject:@{@"id": m[@"id"] ?: [NSNull null], @"title": m[@"title"] ?: @"", @"w": m[@"w"] ?: @0, @"entries": @((long long)n),
                             @"duration_s": @((long long)dur), @"current": sid == _session ? @YES : @NO}];
        }
        return out;
    }
}

// Salvataggio: si fotografa il registro sotto il lucchetto (altri thread possono aggiungere voci nello stesso momento)
// e lo si scrive su disco in background, così il thread principale non si ferma. Da chiamare SENZA il lucchetto.
// Le scritture passano tutte da una coda seriale: l'ordine su disco è quello delle fotografie, e flush aspetta anche una
// scrittura in background già partita (prima: flush subito dopo un salvataggio automatico trovava _dirty = NO e tornava
// prima che il file fosse scritto: il registro riletto subito dopo era vuoto).
static dispatch_queue_t SFLogWriteQueue(void) {
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("it.simulafranz.registro.scrittura", DISPATCH_QUEUE_SERIAL); });
    return q;
}

- (void)saveIfNeeded:(BOOL)force {
    NSDictionary *doc = nil; NSString *path = nil;
    @synchronized (self) {
        if (!_path) return;
        if (!_dirty) { if (force) dispatch_sync(SFLogWriteQueue(), ^{}); return; }   // forzato: attende le scritture in corso
        NSTimeInterval now = [NSDate date].timeIntervalSince1970;
        if (!force && now - _savedAt < 5) return;
        doc = @{@"sessions": [[NSArray alloc] initWithArray:_sessions copyItems:YES], @"entries": [[NSArray alloc] initWithArray:_e copyItems:YES]};
        _dirty = NO; _savedAt = now; path = _path;
    }
    void (^w)(void) = ^{
        // AUDIT PRESTAZIONI (05/12): il JSON (fino a 3000 voci) si prepara qui, sulla coda di scrittura, non più sul main
        // thread ogni 5 s durante lo scenario; la copia delle voci resta sotto il lucchetto
        NSData *d = [NSJSONSerialization dataWithJSONObject:doc options:0 error:NULL];
        if (!d) return;
        // scrittura atomica (file temporaneo nella stessa cartella, poi rinomina); gli errori si ignorano
        [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL];
        [d writeToFile:path atomically:YES];
    };
    if (force) dispatch_sync(SFLogWriteQueue(), w); else dispatch_async(SFLogWriteQueue(), w);
}

- (NSDictionary *)add:(NSString *)kind text:(NSString *)text tag:(NSString *)tag by:(NSString *)by {
    // ANDROID (EtCO2 RCP 22/11): due voci del registro cambiano il paziente simulato (anche in PRONTO, quando il registro non scrive):
    // «Cambio dell'operatore alle compressioni» finisce l'affaticamento della RCP, l'adrenalina abbassa per poco l'EtCO2
    NSString *low = [text isKindOfClass:[NSString class]] ? [[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString] : @"";
    // 05/12 farmaci: le voci rapide «Adrenalina 1 mg», «Amiodarone 300/150 mg», «Atropina…», «Liquidi…» = give_drug (effetto,
    // registro, tempi critici, doppioni entro 60 s contati una volta): la voce la scrive il cuore e la si raccoglie subito
    if ([kind isEqual:@"drug"] && [_state drugFromQuickLog:text by:by]) {
        @synchronized (self) { NSUInteger n0 = _e.count; [self stateEventsAndAlarms];
            for (NSUInteger i = _e.count; i > n0; i--) { NSDictionary *d = _e[i - 1]; if ([d[@"tag"] hasPrefix:@"drug"]) return d; }
            return nil; }
    }
    if ([kind isEqual:@"action"] && [low containsString:@"cambio"] && [low containsString:@"compressioni"]) [_state noteCprRescuerSwap];
    else if ([kind isEqual:@"drug"] && ([low hasPrefix:@"adrenalina"] || [low hasPrefix:@"epinefrina"])) [_state noteEpinephrine];
    return [self addEntry:kind text:text tag:tag by:by force:NO];
}

// ANDROID (avvio scenario 22/11): avvio dello scenario visto per la prima volta: sessione nuova (se quella corrente ha già
// voci; se è vuota la si tiene, con il suo titolo, e le si aggiorna l'ora d'inizio) e, se withEntry, «Scenario avviato · ore …».
// Lo scenario a fasi scrive la sua voce di avvio (tag scenario_start) e non vuole quella generica.
- (void)syncStart:(BOOL)withEntry {
    @synchronized (self) {
        NSInteger seq = _state.scenarioStartSeq;
        if (seq == _startSeqSeen) return;
        _startSeqSeen = seq;
        // 05/12: via le voci del 12D scritte in PRONTO; una trasmissione ancora senza risposta resta (con l'ora di allora)
        NSDictionary *carry = nil;
        for (NSDictionary *d in _e) if (SLInt(d[@"s"]) == _session && [d[@"pre"] boolValue]) carry = [d[@"tag"] isEqual:@"ecg12_tx"] ? d : nil;
        NSIndexSet *drop = [_e indexesOfObjectsPassingTest:^BOOL(NSDictionary *d, NSUInteger i, BOOL *stop) { return SLInt(d[@"s"]) == self->_session && [d[@"pre"] boolValue]; }];
        if (drop.count) { [_e removeObjectsAtIndexes:drop]; _dirty = YES; }
        if ([self countIn:_session] != 0) [self newSession:nil]; else { _sessions.lastObject[@"w"] = @([self nowEpoch]); _dirty = YES; }
        // i cambi fatti in PRONTO non diventano voci: il confronto riparte dallo stato del momento dell'avvio
        NSDictionary *st = [_state stateDictionary]; _prev = st;
        _stSeq = [_state stateEventSeq]; [_active removeAllObjects];        // ANDROID (IN-06): le prove in PRONTO non sono voci
        id ev = SLDict(st[@"defib"])[@"events"];
        if ([ev isKindOfClass:[NSArray class]] && [ev count]) _lastDefibSeq = MAX(_lastDefibSeq, SLInt(SLDict([ev lastObject])[@"seq"]));
        if (withEntry) [self addEntry:@"phase" text:[NSString stringWithFormat:@"Scenario avviato · ore %@", SLHmsOf([_state wallNowMs])] tag:@"scenario_start" by:nil force:YES];
        if (carry) {
            NSMutableDictionary *c = [carry mutableCopy]; [c removeObjectForKey:@"pre"];
            c[@"i"] = @((long long)_next++); c[@"s"] = @((long long)_session); c[@"t"] = @0;
            [_e addObject:c]; _dirty = YES;
        }
    }
}

- (NSMutableDictionary *)addEntry:(NSString *)kind text:(id)text tag:(NSString *)tag by:(NSString *)by force:(BOOL)force {
    if (![text isKindOfClass:[NSString class]]) return nil;
    // ANDROID (avvio scenario 22/11): in PRONTO (scenario non avviato) il registro non scrive niente
    // 05/12: eccezione, la trasmissione del 12D e la risposta della centrale (si provano anche prima di «Avvia»): voci «pre»,
    // tolte all'avvio (resta solo una trasmissione ancora senza risposta, che passa allo scenario)
    BOOL pre = NO;
    if (!force) { [self syncStart:![tag isEqual:@"scenario_start"]];
        if (![_state isScenarioStarted]) { if ([tag isEqual:@"ecg12_tx"] || [tag isEqual:@"ecg12_rx"]) pre = YES; else return nil; } }
    NSString *t = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!t.length) return nil;
    if (t.length > 240) t = [t substringToIndex:240];
    if (![kind isKindOfClass:[NSString class]] || ![[SFSessionLog kinds] containsObject:kind]) kind = @"note";
    @synchronized (self) {
        NSMutableDictionary *d = [@{@"i": @((long long)_next++), @"s": @((long long)_session), @"t": @((long long)_state.snapshot.scenarioTime), @"w": @([self nowEpoch]),
                                    @"k": kind, @"text": t} mutableCopy];
        if ([tag isKindOfClass:[NSString class]] && tag.length && tag.length <= 24) d[@"tag"] = tag;
        if (pre) d[@"pre"] = @YES;
        if ([tag isEqual:@"ecg12_rx"]) dispatch_async(dispatch_get_main_queue(), ^{ [[NSNotificationCenter defaultCenter] postNotificationName:SFSessionLogReplyNotification object:nil]; });
        if ([by isKindOfClass:[NSString class]] && by.length) d[@"by"] = by.length > 40 ? [by substringToIndex:40] : by;
        // 05/12 tempi critici: all'avvio il ritmo e il polso (scenario che parte già in arresto = episodio dall'avvio)
        if ([tag isEqual:@"scenario_start"]) { SLSnapshot *sn = _state.snapshot; if (sn.rhythm) d[@"rhythm"] = sn.rhythm; d[@"pulse"] = @((BOOL)sn.pulsePresent); }
        [_e addObject:d];
        while (_e.count > kMaxEntries) [_e removeObjectAtIndex:0];
        _dirty = YES;
        return d;
    }
}

- (void)flush { [self saveIfNeeded:YES]; }
- (void)clear {
    @synchronized (self) {
        [_e removeAllObjects]; [_sessions removeAllObjects]; _session++;
        [_sessions addObject:[@{@"id": @((long long)_session), @"title": @"Sessione libera", @"w": @([self nowEpoch])} mutableCopy]];
        _dirty = YES;
    }
    [self saveIfNeeded:YES];
}
- (NSInteger)nextIndex { @synchronized (self) { return _next; } }
- (NSArray<NSDictionary *> *)entriesSince:(NSInteger)index { return [self entriesSince:index session:0]; }
// sid 0 = tutte le sessioni
- (NSArray<NSDictionary *> *)entriesSince:(NSInteger)index session:(NSInteger)sid {
    @synchronized (self) {
        NSMutableArray *a = [NSMutableArray array];
        for (NSDictionary *d in _e) if (SLInt(d[@"i"]) >= index && (sid == 0 || SLInt(d[@"s"]) == sid)) [a addObject:[d copy]];      // copie: la voce originale può ancora cambiare (etichetta della scarica)
        return a;
    }
}

#pragma mark - Voci automatiche

static NSString *RName(id r) {
    NSString *n = [r isKindOfClass:[NSString class]] ? @{@"sinus": @"sinusale", @"sinus_tachycardia": @"tachicardia sinusale", @"sinus_bradycardia": @"bradicardia sinusale",
             @"afib": @"fibrillazione atriale", @"vt_pulse": @"TV con polso", @"vt": @"TV senza polso", @"vf": @"fibrillazione ventricolare",
             @"asystole": @"asistolia", @"pea": @"PEA", @"svt": @"TPSV", @"atrial_flutter": @"flutter atriale", @"torsades": @"torsione di punta"}[r] : nil;
    return n ?: (r ? SLDesc(r) : @"?");
}
static NSString *SName(NSString *s) {
    return @{@"ecg": @"Elettrodi ECG", @"spo2": @"Sonda SpO₂", @"nibp": @"Bracciale NIBP", @"art": @"Linea arteriosa", @"etco2": @"Capnografia",
             @"temp": @"Sonda temperatura", @"pads": @"Piastre", @"oxi": @"Sensore del saturimetro",
             @"cvp": @"Trasduttore PVC", @"temp2": @"Sonda temperatura centrale"}[s] ?: s;   // ANDROID (IN-13)
}
// -isEqual: (un messaggio a nil vale NO)
static BOOL SLEq(id a, id b) { return a != nil && [a isEqual:b]; }

- (void)observe {
    NSDictionary *s = [_state stateDictionary];
    // ANDROID (avvio scenario 22/11): in PRONTO niente voci automatiche (si tiene solo lo stato per il confronto)
    if (![_state isScenarioStarted]) {
        id ev0 = SLDict(s[@"defib"])[@"events"];
        @synchronized (self) {
            _prev = s;
            if ([ev0 isKindOfClass:[NSArray class]] && [ev0 count]) _lastDefibSeq = MAX(_lastDefibSeq, SLInt(SLDict([ev0 lastObject])[@"seq"]));
            _stSeq = [_state stateEventSeq]; [_active removeAllObjects];
        }
        return;
    }
    [self syncStart:YES];
    @synchronized (self) { [self stateEventsAndAlarms]; }          // ANDROID (funzioni mancanti 22/11, IN-05/IN-06)
    NSDictionary *p; @synchronized (self) { p = _prev; _prev = s; }
    if (!p) { id ev = SLDict(s[@"defib"])[@"events"]; _lastDefibSeq = [ev isKindOfClass:[NSArray class]] ? SLInt(SLDict([ev lastObject])[@"seq"]) : 0; return; }
#define B(d, k) SLBool(d[k])
    if (B(s, @"monitor_on") != B(p, @"monitor_on"))
        [self add:@"monitor" text:B(s, @"monitor_on") ? ([s[@"monitor_on_by"] isEqual:@"istruttore"] ? @"Monitor acceso dall'istruttore (a distanza)" : @"Monitor acceso dai partecipanti") : @"Monitor spento"
              tag:B(s, @"monitor_on") ? @"monitor_on" : nil by:nil];
    NSDictionary *sn = SLDict(s[@"sensors"]), *pn = SLDict(p[@"sensors"]);
    for (NSString *k in sn) if (SLBool(sn[k]) != SLBool(pn[k]) && ![k isEqualToString:@"pads"])     // le piastre arrivano dagli eventi del defibrillatore
        [self add:@"monitor" text:[NSString stringWithFormat:@"%@: %@", SName(k), SLBool(sn[k]) ? @"applicata" : @"tolta"] tag:nil by:nil];
    // defibrillatore: tutti gli eventi nuovi (carica, scariche, DAE, pacing, sync…), con chi li ha fatti
    NSDictionary *df = SLDict(s[@"defib"]), *pdf = SLDict(p[@"defib"]);
    NSArray *ev = [df[@"events"] isKindOfClass:[NSArray class]] ? df[@"events"] : @[];
    // eventi nuovi = numero progressivo più alto dell'ultimo visto (due eventi uguali nello stesso secondo restano due)
    NSMutableArray<NSMutableDictionary *> *added = [NSMutableArray array];
    for (id x0 in ev) {
        NSDictionary *x = SLDict(x0);
        if (SLInt(x[@"seq"]) <= _lastDefibSeq) continue;
        NSMutableDictionary *d = [self addEntry:@"electric" text:x[@"text"] tag:nil by:SLBool(x[@"instructor"]) ? @"istruttore" : @"partecipanti" force:NO];
        if (d) [added addObject:d];
    }
    if (ev.count) _lastDefibSeq = MAX(_lastDefibSeq, SLInt(SLDict(ev.lastObject)[@"seq"]));
    // (pdf) il cambio di modalità è già fra gli eventi del defibrillatore ("Modalità: manuale")
    NSInteger sc = SLInt(df[@"shock_count"]), psc = SLInt(pdf[@"shock_count"]);
    if (sc > psc) {                      // scarica erogata: la voce porta l'energia e il numero progressivo (per il riepilogo)
        NSMutableDictionary *hit = nil;
        for (NSMutableDictionary *d in added) { NSString *l = [d[@"text"] lowercaseString]; if (!hit && ([l hasPrefix:@"shock"] || [l hasPrefix:@"scarica"] || [l containsString:@"erogat"])) hit = d; }
        if (!hit) for (NSMutableDictionary *d in added) { NSString *l = [d[@"text"] lowercaseString]; if (!hit && ([l containsString:@"scaric"] || [l containsString:@"shock"])) hit = d; }
        // ANDROID (notte 01/12): l'energia EROGATA (last_shock_energy_j), non quella selezionata: nel DAE dopo la scarica il
        // dispositivo passa già all'energia successiva (riepilogo «300 J» per una scarica da 200 J)
        NSInteger ej = SLInt(df[@"last_shock_energy_j"]);
        if (!hit) hit = [self addEntry:@"electric" text:[NSString stringWithFormat:@"Scarica n. %ld erogata: %@ J", (long)sc, ej > 0 ? [NSString stringWithFormat:@"%ld", (long)ej] : SLDesc(df[@"energy_j"])] tag:nil by:@"partecipanti" force:NO];
        @synchronized (self) { if (hit) { hit[@"tag"] = @"shock"; hit[@"energy_j"] = ej > 0 ? @((long long)ej) : (df[@"energy_j"] ?: @0LL); hit[@"n"] = @((long long)sc); } _dirty = YES; }
    }
    if (!SLEq(s[@"rhythm"], p[@"rhythm"])) {
        // ANDROID (transizioni ritmo 22/11): una sola voce quando il ritmo arriva, con il modo in cui è iniziato
        NSDictionary *ol = SLDict(s[@"rhythm_onset_last"]), *ol0 = SLDict(p[@"rhythm_onset_last"]);
        NSString *how = SLEq(ol[@"to"], s[@"rhythm"]) && !SLEq(ol[@"id"], ol0[@"id"]) && [ol[@"text"] isKindOfClass:[NSString class]] ? [@" — insorgenza: " stringByAppendingString:ol[@"text"]] : @"";
        NSMutableDictionary *rd = (NSMutableDictionary *)[self add:@"patient" text:[NSString stringWithFormat:@"Ritmo: %@%@", RName(s[@"rhythm"]), how] tag:nil by:nil];
        if (rd && [s[@"rhythm"] isKindOfClass:[NSString class]]) @synchronized (self) { rd[@"rhythm"] = s[@"rhythm"]; }      // 05/12 tempi critici: ritmo senza rileggere il testo
    }
    if (B(s, @"pulse_present") != B(p, @"pulse_present")) {
        NSMutableDictionary *pd = (NSMutableDictionary *)[self add:@"patient" text:B(s, @"pulse_present") ? @"Il paziente ha di nuovo il polso (ROSC)" : @"Paziente senza polso: arresto cardiaco" tag:B(s, @"pulse_present") ? @"rosc" : @"arrest" by:nil];
        // 05/12 tempi critici: all'arresto il ritmo, al ROSC i parametri del momento (SpO₂, PA, EtCO₂, temperatura) per il «dopo il ROSC»
        if (pd) @synchronized (self) {
            if ([s[@"rhythm"] isKindOfClass:[NSString class]]) pd[@"rhythm"] = s[@"rhythm"];
            if (B(s, @"pulse_present")) for (NSString *k in @[@"spo2_percent", @"systolic_mmhg", @"diastolic_mmhg", @"etco2_mmhg", @"temperature_c"]) if ([s[k] isKindOfClass:[NSNumber class]]) pd[k] = s[k];
        }
    }
    if (B(s, @"cpr_active") != B(p, @"cpr_active")) {
        NSMutableDictionary *cd = (NSMutableDictionary *)[self add:@"action" text:B(s, @"cpr_active") ? @"RCP in corso: inizio delle compressioni" : @"RCP: compressioni interrotte" tag:B(s, @"cpr_active") ? @"cpr_start" : @"cpr_stop" by:nil];
        if (cd && B(s, @"cpr_active") && [s[@"cpr_rate_cpm"] isKindOfClass:[NSNumber class]]) @synchronized (self) { cd[@"cpm"] = s[@"cpr_rate_cpm"]; }   // 05/12: frequenza delle compressioni
    }
    if (B(s, @"simulation_running") != B(p, @"simulation_running") && !(B(s, @"scenario_ended") && !B(p, @"scenario_ended")))   // ANDROID (fine scenario 22/11): la fine ha già la sua voce
        [self add:@"timer" text:B(s, @"simulation_running") ? @"Scenario ripreso" : @"Scenario in pausa" tag:nil by:nil];
    if (SLEq(s[@"nibp_status"], @"complete") && !SLEq(p[@"nibp_status"], @"complete"))
        [self add:@"monitor" text:[NSString stringWithFormat:@"NIBP misurata: %@/%@", s[@"nibp_last_systolic_mmhg"], s[@"nibp_last_diastolic_mmhg"]] tag:nil by:nil];
    else if (SLEq(s[@"nibp_status"], @"measuring") && !SLEq(p[@"nibp_status"], @"measuring")) [self add:@"monitor" text:@"Misura NIBP avviata" tag:nil by:nil];
    else if (SLEq(s[@"nibp_status"], @"error") && !SLEq(p[@"nibp_status"], @"error")) [self add:@"monitor" text:@"Misura NIBP non riuscita" tag:nil by:nil];
    // ANDROID (IN-06): «Allarmi silenziati» ora arriva dal cuore (con chi e il tempo di risposta: stateEventsAndAlarms)
    if (!SLEq(s[@"layout"], p[@"layout"])) [self add:@"monitor" text:@"Layout del monitor cambiato" tag:nil by:nil];
#undef B
    [self saveIfNeeded:NO];
}

// ANDROID (funzioni mancanti 22/11, IN-05/IN-06): voci del cuore (zero, lavaggio, limiti, silenzi, ventilazione, esami…) e
// diario degli allarmi: inizio con la priorità, fine con la durata, silenzio con il tempo di risposta. Sotto il lucchetto.
- (void)stateEventsAndAlarms {
    SLSnapshot *sn = _state.snapshot;
    double t = sn.scenarioTime;
    for (SLStateEvent *ev in [_state stateEventsSince:_stSeq]) {
        _stSeq = ev.seq;
        NSString *text = ev.text;
        NSNumber *resp = nil;
        if ([ev.tag isEqual:@"alarm_mute"]) {
            SLAlarmJournalItem *first = nil;          // il più vecchio (a parità d'inizio il più grave)
            for (SLAlarmJournalItem *a in _active) if (a.lvl >= SLAlarmMedium && (!first || a.t0 < first.t0 || (a.t0 == first.t0 && a.lvl > first.lvl))) first = a;
            if (first) {
                NSInteger r = MAX(0, (NSInteger)floor(t - first.t0)); resp = @((long long)r);
                text = [text stringByAppendingFormat:@" — dopo %ld s dall'allarme %@ «%@»", (long)r, first.lvl == SLAlarmHigh ? @"ALTO" : @"MEDIO", first.m];
                for (SLAlarmJournalItem *a in _active) if (!a.muteAfter && a.lvl >= SLAlarmMedium) a.muteAfter = @((long long)MAX(0, (NSInteger)floor(t - a.t0)));
            } else text = [text stringByAppendingString:@" (nessun allarme attivo)"];
        }
        NSString *k = [ev.tag hasPrefix:@"alarm"] && ![ev.tag isEqual:@"alarm_delay"] ? @"alarm" : ev.kind;
        NSMutableDictionary *d = [self addEntry:k text:text tag:ev.tag by:ev.by force:NO];
        if (!d) continue;
        if (resp) d[@"resp_s"] = resp;
        [ev.extra enumerateKeysAndObjectsUsingBlock:^(NSString *kk, id vv, BOOL *stop) { if (vv && vv != [NSNull null]) d[kk] = vv; }];
        _dirty = YES;
    }
    // diario degli allarmi (solo a scenario in corso, monitor acceso)
    if (!sn.simulationRunning) return;
    SLAlarmResult *r = sn.devicePowered ? [AlarmManager evaluate:sn] : nil;
    double now = t;
    NSDictionary<NSString *, NSNumber *> *cur = r.levels ?: @{};
    // stesso ordine del Kotlin (LinkedHashMap: tecnici, medi, alti)
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    for (NSNumber *L in @[@(SLAlarmTechnical), @(SLAlarmMedium), @(SLAlarmHigh)])
        for (NSString *m in r.messages) if ([cur[m] isEqual:L] && ![order containsObject:m]) [order addObject:m];
    for (NSString *m in order) {
        NSInteger lvl = cur[m].integerValue;
        if ([m isEqualToString:@"SpO2 RICERCA POLSO"] || [m isEqualToString:@"ART AZZERAMENTO IN CORSO"]) continue;      // stati brevi, non allarmi da discutere
        SLAlarmJournalItem *a = nil; for (SLAlarmJournalItem *x in _active) if ([x.m isEqualToString:m]) { a = x; break; }
        if (a) { a.seen = now; continue; }
        a = [SLAlarmJournalItem new]; a.m = m; a.t0 = now; a.lvl = lvl; a.seen = now; a.muteAfter = sn.alarmsMuted ? @0LL : nil;
        [_active addObject:a];
        NSString *ln = lvl == SLAlarmHigh ? @"ALTO" : (lvl == SLAlarmMedium ? @"MEDIO" : @"TECNICO");
        NSMutableDictionary *d = [self addEntry:@"alarm" text:[NSString stringWithFormat:@"Allarme %@: %@%@", ln, m, sn.alarmsMuted ? @" (audio in pausa)" : @""] tag:@"alarm_on" by:nil force:NO];
        if (!d) continue;
        d[@"lvl"] = @((long long)lvl); d[@"alarm"] = m;
    }
    for (SLAlarmJournalItem *a in [_active copy]) {
        if (cur[a.m] || now - a.seen < 3.0) continue;                          // isteresi: brevi interruzioni = stesso allarme
        [_active removeObject:a];
        NSInteger dur = MAX(0, (NSInteger)floor(a.seen - a.t0));
        NSString *how = a.lvl == SLAlarmTechnical ? @"" : (a.muteAfter ? [NSString stringWithFormat:@", silenziato dopo %@ s", a.muteAfter] : @", senza silenziare");
        NSMutableDictionary *d = [self addEntry:@"alarm" text:[NSString stringWithFormat:@"Allarme cessato: %@ (durata %ld:%02ld%@)%@", a.m, (long)(dur / 60), (long)(dur % 60), how, r ? @"" : @" — monitor spento"]
                                            tag:@"alarm_off" by:nil force:NO];
        if (!d) continue;
        d[@"lvl"] = @((long long)a.lvl); d[@"alarm"] = a.m; d[@"dur_s"] = @((long long)dur); d[@"a_t0"] = @((long long)floor(a.t0));
        if (a.muteAfter) d[@"mute_s"] = a.muteAfter;
    }
}

- (void)noteCommand:(NSDictionary *)c by:(NSString *)by {
    NSString *n = c[@"command"]; id v = c[@"value"];
    if (![n isKindOfClass:[NSString class]]) return;
    [self syncStart:YES];                          // ANDROID (avvio scenario 22/11): start_scenario (o «riprendi» in PRONTO) apre subito la sessione
    NSDictionary *names = @{@"cvp_mmhg": @"PVC", @"heart_rate_bpm": @"FC", @"spo2_percent": @"SpO₂", @"systolic_mmhg": @"PAs", @"diastolic_mmhg": @"PAd", @"respiratory_rate_rpm": @"FR", @"etco2_mmhg": @"EtCO₂"};
    NSString *text = nil, *kind = @"patient";
    if ([n isEqualToString:@"transition"] && [v isKindOfClass:[NSDictionary class]]) {
        NSMutableArray *a = [NSMutableArray array];
        NSDictionary *pr = SLDict(v[@"params"]);
        for (NSString *k in @[@"heart_rate_bpm", @"systolic_mmhg", @"diastolic_mmhg", @"spo2_percent", @"respiratory_rate_rpm", @"etco2_mmhg", @"cvp_mmhg"]) if (pr[k] && pr[k] != [NSNull null]) [a addObject:[NSString stringWithFormat:@"%@ %@", names[k], pr[k]]];
        NSInteger d = SLInt(v[@"duration_s"]);
        if (a.count) text = [NSString stringWithFormat:@"Parametri: %@ (%@)", [a componentsJoinedByString:@", "], d > 0 ? [NSString stringWithFormat:@"in %ld s", (long)d] : @"subito"];
    }
    else if ([n isEqualToString:@"set_heart_rate"]) text = [NSString stringWithFormat:@"Parametri: FC %@", v];
    else if ([n isEqualToString:@"set_spo2"]) text = [NSString stringWithFormat:@"Parametri: SpO₂ %@", v];
    else if ([n isEqualToString:@"set_resp_rate"]) text = [NSString stringWithFormat:@"Parametri: FR %@", v];
    else if ([n isEqualToString:@"set_etco2"]) text = [NSString stringWithFormat:@"Parametri: EtCO₂ %@", v];
    else if (([n isEqualToString:@"set_bp"] || [n isEqualToString:@"set_nibp"]) && [v isKindOfClass:[NSDictionary class]]) text = [NSString stringWithFormat:@"Parametri: PA %@/%@", v[@"systolic"], v[@"diastolic"]];
    else if ([n isEqualToString:@"set_temperature"]) text = [NSString stringWithFormat:@"Parametri: temperatura %@ °C", v];
    else if ([n isEqualToString:@"set_temperature2"]) text = [NSString stringWithFormat:@"Parametri: temperatura centrale %@ °C", v];   // ANDROID (IN-13)
    else if ([n isEqualToString:@"set_cvp"]) text = [NSString stringWithFormat:@"Parametri: PVC %@", [v isKindOfClass:[NSDictionary class]] ? (v[@"mmhg"] ?: v[@"waveform"]) : v];
    else if ([n isEqualToString:@"ventilate"]) {        // le insufflazioni si raggruppano: una voce ogni ciclo, non ogni tocco
        NSTimeInterval now = [NSDate date].timeIntervalSince1970;
        if (now - _ventLoggedAt < 20) return;
        _ventLoggedAt = now; text = @"Ventilazioni (CO₂ a monitor)"; kind = @"action";
    }
    else if ([n isEqualToString:@"assess_crt"]) { text = @"Refill valutato su richiesta (fatto misurare dall'istruttore)"; kind = @"action"; }
    else if ([n isEqualToString:@"set_crt"]) text = [NSString stringWithFormat:@"Parametri: refill %@ s", v];
    else if ([n isEqualToString:@"reset_clock"]) { text = @"Timer di scenario azzerato"; kind = @"timer"; }
    else if ([n isEqualToString:@"end_scenario"]) {          // ANDROID (fine scenario 22/11): orario e timer dello scenario
        NSInteger ts = MAX(0, (NSInteger)floor(_state.snapshot.scenarioTime));
        [self add:@"phase" text:[NSString stringWithFormat:@"Fine scenario · ore %@ · timer %02ld:%02ld", SLHmsOf([_state wallNowMs]), (long)(ts / 60), (long)(ts % 60)] tag:@"scenario_end" by:by];
        return;
    }
    else if ([n isEqualToString:@"reset_scenario"]) {      // azzeramento = sessione nuova; i cambi provocati dall'azzeramento stesso (ritmo, polso) non sono voci
        [self newSession:nil];
        @synchronized (self) { _prev = nil; _startSeqSeen = _state.scenarioStartSeq; _stSeq = [_state stateEventSeq]; [_active removeAllObjects]; }
        return;
    }
    else if ([n isEqualToString:@"defib_outcome"]) { text = [NSString stringWithFormat:@"Esito della scarica deciso dall'istruttore: %@", SLEq(v, @"stay") ? @"nessun cambiamento" : RName(v)]; kind = @"electric"; }
    if (text) [self add:kind text:text tag:nil by:by];
}

#pragma mark - Riepilogo per il debriefing

- (NSDictionary *)summary { return [self summaryForSession:[self currentSession]]; }
- (NSDictionary *)summaryForSession:(NSInteger)sid {
    static NSRegularExpression *shockRe; static dispatch_once_t once;
    dispatch_once(&once, ^{ shockRe = [NSRegularExpression regularExpressionWithPattern:@"^Shock \\d+: (\\d+) J" options:0 error:NULL]; });
    @synchronized (self) {
        NSMutableArray<NSDictionary *> *e = [NSMutableArray array];          // solo le voci della sessione chiesta
        for (NSDictionary *d in _e) if (SLInt(d[@"s"]) == sid) [e addObject:d];
        NSMutableDictionary *first = [NSMutableDictionary dictionary];     // tag -> tempo della prima voce dopo l'ultimo azzeramento
        NSMutableArray *shocks = [NSMutableArray array], *drugs = [NSMutableArray array];
        NSInteger plus = 0, minus = 0, last = 0;
        for (NSDictionary *d in e) {
            NSString *tag = [d[@"tag"] isKindOfClass:[NSString class]] ? d[@"tag"] : nil;
            if (tag && !first[tag]) first[tag] = d[@"t"] ?: [NSNull null];
            if ([tag isEqual:@"shock"]) {
                // 01/12: sessioni vecchie, l'energia vera dal testo
                NSString *tx = [d[@"text"] isKindOfClass:[NSString class]] ? d[@"text"] : @"";
                NSTextCheckingResult *mt = [shockRe firstMatchInString:tx options:0 range:NSMakeRange(0, tx.length)];
                id ej = mt ? @([[tx substringWithRange:[mt rangeAtIndex:1]] longLongValue]) : (d[@"energy_j"] ?: @0LL);
                [shocks addObject:@{@"t": d[@"t"] ?: [NSNull null], @"energy_j": ej}];
            }
            if ([d[@"k"] isEqual:@"drug"]) [drugs addObject:@{@"t": d[@"t"] ?: [NSNull null], @"text": d[@"text"] ?: [NSNull null]}];
            if ([d[@"k"] isEqual:@"plus"]) plus++;
            if ([d[@"k"] isEqual:@"minus"]) minus++;
            last = MAX(last, SLInt(d[@"t"]));        // durata = tempo di scenario più alto raggiunto
        }
        NSMutableDictionary *out = [@{@"entries": @((long long)e.count), @"duration_s": @((long long)last), @"shocks": shocks, @"drugs": drugs,
                                      @"plus": @((long long)plus), @"minus": @((long long)minus)} mutableCopy];
        out[@"alarms"] = [self alarmSummary:e];                    // ANDROID (funzioni mancanti 22/11, IN-06)
        // 05/12: tempi critici IRC 2025 per episodio d'arresto (sessione in corso: fino a ora, parametri dal vivo)
        BOOL cur = sid == _session && [_state isScenarioStarted];
        NSDictionary *live = nil; NSInteger nowT = last;
        if (cur) {
            SLSnapshot *sn = _state.snapshot; nowT = MAX(last, (NSInteger)floor(sn.scenarioTime));
            live = @{@"spo2_percent": @(sn.spo2), @"systolic_mmhg": @(sn.systolic), @"diastolic_mmhg": @(sn.diastolic), @"etco2_mmhg": @(sn.etco2Set), @"temperature_c": @(sn.temperatureTenths / 10.0)};
        }
        out[@"critical"] = [SFSessionLog criticalTimesForEntries:e now:nowT live:live];
        id arrest = first[@"arrest"];
        if (arrest) {
            out[@"arrest_at_s"] = arrest;
            // tempi delle azioni critiche contati dall'arresto
            for (NSArray *m in @[@[@"ac", @"to_recognition_s"], @[@"help", @"to_help_s"], @[@"cpr_start", @"to_cpr_s"], @[@"shock", @"to_first_shock_s"], @[@"rosc", @"to_rosc_s"]]) {
                id t = nil;
                for (NSDictionary *d in e) if ([d[@"tag"] isEqual:m[0]] && SLInt(d[@"t"]) >= SLInt(arrest)) { t = d[@"t"]; break; }
                if (t) out[m[1]] = @((long long)(SLInt(t) - SLInt(arrest)));
            }
        }
        return out;
    }
}

// ANDROID (IN-06): metriche degli allarmi della sessione per il debriefing (piano, Storia Sim, PDF)
- (NSDictionary *)alarmSummary:(NSArray<NSDictionary *> *)e {
    NSInteger hi = 0, me = 0, te = 0, lim = 0, dis = 0, res = 0, ack = 0, noMute = 0; id firstHigh = nil;
    NSMutableArray<NSNumber *> *mutes = [NSMutableArray array]; NSMutableArray<NSDictionary *> *items = [NSMutableArray array];
    NSMutableArray<NSString *> *openKeys = [NSMutableArray array]; NSMutableDictionary<NSString *, NSDictionary *> *open = [NSMutableDictionary dictionary];
    id N = [NSNull null];
    for (NSDictionary *d in e) {
        id tag = d[@"tag"];
        if ([tag isEqual:@"alarm_on"]) {
            switch (SLInt(d[@"lvl"])) { case 3: hi++; if (!firstHigh) firstHigh = d[@"t"]; break; case 2: me++; break; default: te++; }
            NSString *a = SLDesc(d[@"alarm"]);
            if (!open[a]) [openKeys addObject:a];
            open[a] = d;
        } else if ([tag isEqual:@"alarm_off"]) {
            NSString *a = SLDesc(d[@"alarm"]); [open removeObjectForKey:a]; [openKeys removeObject:a];
            if (items.count < 60) [items addObject:@{@"t": d[@"a_t0"] ?: d[@"t"] ?: N, @"alarm": a, @"lvl": d[@"lvl"] ?: N, @"dur_s": d[@"dur_s"] ?: N, @"mute_s": d[@"mute_s"] ?: N}];
            if (SLInt(d[@"lvl"]) >= 2 && !d[@"mute_s"] && SLInt(d[@"dur_s"]) >= 30) noMute++;
        }
        else if ([tag isEqual:@"alarm_mute"]) { id r = d[@"resp_s"]; if ([r isKindOfClass:[NSNumber class]]) [mutes addObject:r]; }
        else if ([tag isEqual:@"alarm_limit"]) lim++;
        else if ([tag isEqual:@"alarm_disabled"]) dis++;
        else if ([tag isEqual:@"tech_resolved"]) res++;
        else if ([tag isEqual:@"alarm_ack"]) ack++;
    }
    for (NSString *a in openKeys) { NSDictionary *d = open[a]; if (items.count < 60) [items addObject:@{@"t": d[@"t"] ?: N, @"alarm": a, @"lvl": d[@"lvl"] ?: N, @"dur_s": N, @"mute_s": N, @"active": @YES}]; }
    // ordinamento stabile per tempo (come sortBy del Kotlin)
    NSArray *sorted = [items sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
        NSInteger a = SLInt(x[@"t"]), b = SLInt(y[@"t"]); return a < b ? NSOrderedAscending : (a > b ? NSOrderedDescending : NSOrderedSame);
    }];
    id mean = N, mx = N;
    if (mutes.count) {
        double sum = 0; NSInteger m = NSIntegerMin;
        for (NSNumber *x in mutes) { sum += x.integerValue; m = MAX(m, x.integerValue); }
        mean = @((long long)floor(sum / mutes.count + 0.5)); mx = @((long long)m);       // Math.round
    }
    return @{@"high": @((long long)hi), @"medium": @((long long)me), @"technical": @((long long)te), @"total": @((long long)(hi + me + te)),
             @"first_high_at_s": firstHigh ?: N, @"silenced": @((long long)mutes.count), @"mean_silence_s": mean, @"max_silence_s": mx,
             @"unanswered": @((long long)noMute), @"still_active": @((long long)open.count),
             @"limits_changed": @((long long)lim), @"alarms_disabled": @((long long)dis), @"tech_resolved": @((long long)res), @"acknowledged": @((long long)ack),
             @"items": sorted};
}

#pragma mark - 05/12 Tempi critici (IRC 2025) per il debriefing

// Soglie SOLO da INVENTARIO_porting/TEMPI_CRITICI_IRC2025.md (IRC 2025 cap. 4 BLS adulto e cap. 5 ALS; post-ROSC: ERC-ESICM 2025
// via RCUK). Dove la linea guida dice «il prima possibile» / «immediato» il tempo misurato ha stato «discuss» (nessuna soglia
// inventata); ok / out solo per le soglie numeriche verificate. Tempo = tempo di scenario delle voci (le pause non contano).
// Un EPISODIO va dall'arresto (voce «arrest», o avvio dello scenario già senza polso) al ROSC (o alla fine dei dati).
// Stati: ok, out (fuori obiettivo), discuss (da discutere), verify (da verificare), none (non rilevato), info (dato).
static NSString *CTMmss(NSInteger s) { s = MAX(0, s); return [NSString stringWithFormat:@"%02ld:%02ld", (long)(s / 60), (long)(s % 60)]; }
static NSString *CTSec(NSInteger s) { return [NSString stringWithFormat:@"%ld s", (long)MAX(0, s)]; }
static NSString *CTShocksN(NSInteger n) { return n == 0 ? @"prima di qualsiasi scarica" : (n == 1 ? @"dopo 1 scarica" : [NSString stringWithFormat:@"dopo %ld scariche", (long)n]); }
static BOOL CTShockable(NSString *r) { return [r isEqual:@"vf"] || [r isEqual:@"vt"] || [r isEqual:@"torsades"]; }   // 05/12: + torsione
static NSString *CTRhythmFromText(NSString *tx) {        // voci vecchie senza "rhythm": dal testo «Ritmo: …»
    if (![tx hasPrefix:@"Ritmo: "]) return nil;
    NSString *n = [tx substringFromIndex:7]; NSRange r = [n rangeOfString:@" — "]; if (r.location != NSNotFound) n = [n substringToIndex:r.location];
    NSDictionary *m = @{@"sinusale": @"sinus", @"tachicardia sinusale": @"sinus_tachycardia", @"bradicardia sinusale": @"sinus_bradycardia", @"fibrillazione atriale": @"afib",
                        @"TV con polso": @"vt_pulse", @"TV senza polso": @"vt", @"fibrillazione ventricolare": @"vf", @"asistolia": @"asystole", @"PEA": @"pea",
                        @"TPSV": @"svt", @"flutter atriale": @"atrial_flutter", @"torsione di punta": @"torsades"};
    return m[n] ?: n;
}
static NSDictionary *CTRow(NSString *g, NSString *ident, NSString *name, NSString *value, id valueS, NSString *target, NSString *status, NSString *note, NSString *src) {
    NSDictionary *st = @{@"ok": @"ok", @"out": @"fuori obiettivo", @"discuss": @"da discutere", @"verify": @"da verificare", @"none": @"non rilevato", @"info": @"dato"};
    NSMutableDictionary *r = [@{@"g": g, @"id": ident, @"name": name, @"value": value ?: @"—", @"value_s": valueS ?: [NSNull null], @"target": target ?: @"—",
                                @"status": status, @"status_text": st[status] ?: status, @"src": src ?: @""} mutableCopy];
    if (note.length) r[@"note"] = note;
    return r;
}
static NSInteger CTFirstMatch(NSRegularExpression *re, NSString *s, NSInteger group, BOOL *found) {
    NSTextCheckingResult *m = s ? [re firstMatchInString:s options:0 range:NSMakeRange(0, s.length)] : nil;
    if (!m || [m rangeAtIndex:group].location == NSNotFound) { if (found) *found = NO; return 0; }
    if (found) *found = YES;
    return [[s substringWithRange:[m rangeAtIndex:group]] integerValue];
}

+ (NSDictionary *)criticalTimesForEntries:(NSArray<NSDictionary *> *)entries now:(NSInteger)nowT live:(NSDictionary *)live {
    static NSRegularExpression *rePause, *reWait, *reRate, *reSpo2, *rePas, *rePad, *rePa, *reEt, *reTemp, *reNibp;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSRegularExpression *(^R)(NSString *) = ^(NSString *p) { return [NSRegularExpression regularExpressionWithPattern:p options:0 error:NULL]; };
        rePause = R(@"^Scarica (\\d+): pausa pre (?:(\\d+) s|—), post (?:(\\d+) s|—)");
        reWait = R(@"^Scarica (\\d+): SHOCK premuto (\\d+) s dopo (la carica completata|l'invito del DAE)");
        reRate = R(@"^RCP: frequenza [^(]*\\((\\d+)/min\\)");
        reSpo2 = R(@"SpO₂ (\\d+)"); rePas = R(@"PAs (\\d+)"); rePad = R(@"PAd (\\d+)"); rePa = R(@"PA (\\d+)/(\\d+)"); reEt = R(@"EtCO₂ (\\d+)");
        reTemp = R(@"temperatura (\\d+(?:[.,]\\d+)?) °C"); reNibp = R(@"^NIBP misurata: (\\d+)/(\\d+)");
    });
    NSString *G0 = @"Riconoscimento e RCP", *G1 = @"Defibrillazione", *G2 = @"Farmaci", *G3 = @"Vie aeree", *G4 = @"Esito e dopo il ROSC";
    NSString *S4 = @"IRC 2025 cap.4", *S5 = @"IRC 2025 cap.5", *S45 = @"IRC 2025 cap.4 e 5", *SR = @"ERC-ESICM 2025 (RCUK)";
    NSInteger last = 0; for (NSDictionary *d in entries) last = MAX(last, SLInt(d[@"t"]));
    NSInteger endAll = MAX(last, nowT);
    // --- linee del tempo ---
    NSMutableArray<NSArray *> *rh = [NSMutableArray array];               // [t, ritmo]
    NSMutableArray<NSArray *> *cprIv = [NSMutableArray array];            // [inizio, fine (-1 = in corso)] compressioni viste dal simulatore
    NSMutableArray<NSArray *> *rate = [NSMutableArray array];             // [t, compressioni/min]
    NSMutableArray<NSDictionary *> *eps = [NSMutableArray array];         // {a, b, rosc}
    BOOL cprOn = NO; NSInteger openA = -1;
    for (NSDictionary *d in entries) {
        NSInteger t = SLInt(d[@"t"]); NSString *tag = [d[@"tag"] isKindOfClass:[NSString class]] ? d[@"tag"] : nil, *tx = [d[@"text"] isKindOfClass:[NSString class]] ? d[@"text"] : @"";
        NSString *r = [d[@"rhythm"] isKindOfClass:[NSString class]] ? d[@"rhythm"] : ([d[@"k"] isEqual:@"patient"] ? CTRhythmFromText(tx) : nil);
        if (r) [rh addObject:@[@(t), r]];
        if ([tag isEqual:@"cpr_start"] && [tx hasPrefix:@"RCP in corso"]) {
            if (!cprOn) [cprIv addObject:@[@(t), @(-1)]];
            cprOn = YES;
            if ([d[@"cpm"] isKindOfClass:[NSNumber class]]) [rate addObject:@[@(t), d[@"cpm"]]];
        } else if ([tag isEqual:@"cpr_stop"]) {
            if (cprOn) cprIv[cprIv.count - 1] = @[cprIv.lastObject[0], @(t)];
            cprOn = NO;
        }
        BOOL ok = NO; NSInteger cpm = CTFirstMatch(reRate, tx, 1, &ok); if (ok) [rate addObject:@[@(t), @(cpm)]];
        BOOL startArrest = [tag isEqual:@"scenario_start"] && [d[@"pulse"] isEqual:@NO];
        if (([tag isEqual:@"arrest"] || startArrest) && openA < 0) openA = t;
        else if ([tag isEqual:@"rosc"] && openA >= 0) { [eps addObject:@{@"a": @(openA), @"b": @(t), @"rosc": @YES}]; openA = -1; }
        else if ([tag isEqual:@"scenario_end"] && openA >= 0) { [eps addObject:@{@"a": @(openA), @"b": @(t), @"rosc": @NO}]; openA = -1; }
    }
    if (openA >= 0) [eps addObject:@{@"a": @(openA), @"b": @(endAll), @"rosc": @NO}];
    BOOL cprData = cprIv.count > 0;
    NSString *(^rhythmAt)(NSInteger) = ^NSString *(NSInteger t) { NSString *x = nil; for (NSArray *p in rh) { if ([p[0] integerValue] <= t) x = p[1]; else break; } return x; };
    NSInteger (^rateAt)(NSInteger) = ^NSInteger(NSInteger t) { NSInteger x = 110; for (NSArray *p in rate) { if ([p[0] integerValue] <= t) x = [p[1] integerValue]; else break; } return x; };
    NSMutableArray *outEps = [NSMutableArray array];
    NSInteger prevEnd = 0;
    for (NSUInteger ei = 0; ei < eps.count; ei++) {
        NSInteger a = [eps[ei][@"a"] integerValue], b = [eps[ei][@"b"] integerValue]; BOOL rosc = [eps[ei][@"rosc"] boolValue];
        NSInteger wEnd = ei + 1 < eps.count ? [eps[ei + 1][@"a"] integerValue] : endAll;     // finestra dopo il ROSC
        NSMutableArray *rows = [NSMutableArray array];
        NSArray *(^inEp)(NSInteger, NSInteger) = ^NSArray *(NSInteger lo, NSInteger hi) { NSMutableArray *x = [NSMutableArray array]; for (NSDictionary *d in entries) { NSInteger t = SLInt(d[@"t"]); if (t >= lo && t <= hi) [x addObject:d]; } return x; };
        NSArray *E = inEp(a, b);
        NSDictionary *(^firstTag)(NSArray *, NSString *) = ^NSDictionary *(NSArray *arr, NSString *tg) { for (NSDictionary *d in arr) if ([d[@"tag"] isEqual:tg]) return d; return nil; };
        NSString *r0 = rhythmAt(a);
        // compressioni (dal simulatore) dentro l'episodio
        NSMutableArray<NSArray *> *iv = [NSMutableArray array];
        for (NSArray *p in cprIv) {
            NSInteger s0 = [p[0] integerValue], s1 = [p[1] integerValue]; BOOL open = s1 < 0; if (open) s1 = endAll;
            if (s1 < a || s0 > b) continue;
            [iv addObject:@[@(MAX(s0, a)), @(MIN(s1, b)), @((BOOL)(!open && s1 <= b))]];      // [inizio, fine, fermata vera dentro l'episodio]
        }
        // 1. riconoscimento
        NSDictionary *ac = firstTag(E, @"ac"), *cs = firstTag(E, @"cpr_start");
        if (ac) [rows addObject:CTRow(G0, @"recognition", @"Arresto → riconoscimento", CTMmss(SLInt(ac[@"t"]) - a), @(SLInt(ac[@"t"]) - a), @"immediato", @"discuss", @"«Arresto riconosciuto» segnato dall'istruttore", S45)];
        else if (cs) [rows addObject:CTRow(G0, @"recognition", @"Arresto → riconoscimento", CTMmss(SLInt(cs[@"t"]) - a), @(SLInt(cs[@"t"]) - a), @"immediato", @"discuss", @"non segnato: contato fino alle prime compressioni", S45)];
        else [rows addObject:CTRow(G0, @"recognition", @"Arresto → riconoscimento", nil, nil, @"immediato", @"none", @"né segnato né compressioni", S45)];
        // 2. chiamata d'aiuto / team (anche prima dell'arresto, dopo l'episodio precedente)
        NSDictionary *help = firstTag(inEp(prevEnd, b), @"help");
        if (help && SLInt(help[@"t"]) < a) [rows addObject:CTRow(G0, @"help", @"Arresto → chiamata d'aiuto / team", @"prima", @0, @"subito", @"ok", @"aiuto chiamato prima dell'arresto", S4)];
        else if (help) [rows addObject:CTRow(G0, @"help", @"Arresto → chiamata d'aiuto / team", CTMmss(SLInt(help[@"t"]) - a), @(SLInt(help[@"t"]) - a), @"subito", @"discuss", nil, S4)];
        else [rows addObject:CTRow(G0, @"help", @"Arresto → chiamata d'aiuto / team", nil, nil, @"subito", @"none", @"voce «Chiamato aiuto» non segnata", S4)];
        // 3. no-flow
        if (cs) [rows addObject:CTRow(G0, @"no_flow", @"Arresto → prime compressioni (no-flow)", CTMmss(SLInt(cs[@"t"]) - a), @(SLInt(cs[@"t"]) - a), @"immediato", @"discuss", nil, S45)];
        else [rows addObject:CTRow(G0, @"no_flow", @"Arresto → prime compressioni (no-flow)", nil, nil, @"immediato", @"none", nil, S45)];
        // 4. frazione di compressione
        NSInteger comp = 0; for (NSArray *p in iv) comp += [p[1] integerValue] - [p[0] integerValue];
        NSInteger dur = b - a;
        if (!cprData) [rows addObject:CTRow(G0, @"ccf", @"Frazione di compressione (CCF)", nil, nil, @"≥ 60 %, il più alta possibile", @"none", @"compressioni non segnate sul simulatore", S4)];
        else if (dur < 10) [rows addObject:CTRow(G0, @"ccf", @"Frazione di compressione (CCF)", nil, nil, @"≥ 60 %, il più alta possibile", @"none", @"arresto troppo breve", S4)];
        else { NSInteger pc = (NSInteger)lround(100.0 * comp / dur);
            [rows addObject:CTRow(G0, @"ccf", @"Frazione di compressione (CCF)", [NSString stringWithFormat:@"%ld %%", (long)pc], @(pc), @"≥ 60 %, il più alta possibile", pc >= 60 ? @"ok" : @"out",
                                  [NSString stringWithFormat:@"compressioni %@ su %@ di arresto", CTMmss(comp), CTMmss(dur)], S4)]; }
        // 5. frequenza delle compressioni (quella impostata sul simulatore, pesata sul tempo di compressione)
        if (comp > 0) {
            NSInteger inR = 0, lo = 1000, hi = 0;
            for (NSArray *p in iv) for (NSInteger t = [p[0] integerValue]; t < [p[1] integerValue]; t++) { NSInteger c = rateAt(t); lo = MIN(lo, c); hi = MAX(hi, c); if (c >= 100 && c <= 120) inR++; }
            NSInteger pc = (NSInteger)lround(100.0 * inR / comp);
            NSString *v = lo == hi ? [NSString stringWithFormat:@"%ld/min", (long)lo] : [NSString stringWithFormat:@"%ld–%ld/min", (long)lo, (long)hi];
            [rows addObject:CTRow(G0, @"rate", @"Frequenza delle compressioni", v, @(lo), @"100–120/min", inR == comp ? @"ok" : @"out",
                                  inR == comp ? nil : [NSString stringWithFormat:@"%ld %% del tempo nell'intervallo", (long)pc], S4)];
        } else [rows addObject:CTRow(G0, @"rate", @"Frequenza delle compressioni", nil, nil, @"100–120/min", @"none", nil, S4)];
        // 6. pause delle compressioni (controllo ritmo/polso) e 7. intervallo fra i controlli
        NSMutableArray<NSArray *> *pauses = [NSMutableArray array];            // [inizio, durata]
        for (NSUInteger k = 0; k + 1 < iv.count; k++) if ([iv[k][2] boolValue]) [pauses addObject:@[iv[k][1], @([iv[k + 1][0] integerValue] - [iv[k][1] integerValue])]];
        if (pauses.count) {
            NSInteger mx = 0, over = 0; for (NSArray *p in pauses) { mx = MAX(mx, [p[1] integerValue]); if ([p[1] integerValue] >= 10) over++; }
            [rows addObject:CTRow(G0, @"pauses", @"Pause delle compressioni (controllo del ritmo)", [NSString stringWithFormat:@"max %@", CTSec(mx)], @(mx), @"< 10 s ciascuna", over ? @"out" : @"ok",
                                  [NSString stringWithFormat:@"%lu %@%@", (unsigned long)pauses.count, pauses.count == 1 ? @"pausa" : @"pause", over ? [NSString stringWithFormat:@", %ld da 10 s o più", (long)over] : @""], S5)];
        } else [rows addObject:CTRow(G0, @"pauses", @"Pause delle compressioni (controllo del ritmo)", nil, nil, @"< 10 s ciascuna", @"none", cprData ? @"nessuna pausa fra due cicli" : nil, S5)];
        NSMutableArray<NSNumber *> *cyc = [NSMutableArray array];
        for (NSArray *p in iv) if ([p[2] boolValue]) [cyc addObject:@([p[1] integerValue] - [p[0] integerValue])];
        if (cyc.count) {
            NSInteger sum = 0, offN = 0; for (NSNumber *c in cyc) { sum += c.integerValue; if (c.integerValue < 100 || c.integerValue > 140) offN++; }
            NSMutableArray *ls = [NSMutableArray array]; for (NSNumber *c in cyc) [ls addObject:CTMmss(c.integerValue)];
            [rows addObject:CTRow(G0, @"cycles", @"Cicli fra due controlli del ritmo", [NSString stringWithFormat:@"media %@", CTMmss((NSInteger)lround((double)sum / cyc.count))], @((NSInteger)lround((double)sum / cyc.count)),
                                  @"ogni 2 min", offN ? @"out" : @"ok", [NSString stringWithFormat:@"%@ (tolleranza ±20 s)", [ls componentsJoinedByString:@" · "]], S5)];
        } else [rows addObject:CTRow(G0, @"cycles", @"Cicli fra due controlli del ritmo", nil, nil, @"ogni 2 min", @"none", nil, S5)];
        // --- defibrillazione ---
        BOOL padsBefore = NO; NSDictionary *padsOn = nil;
        for (NSDictionary *d in entries) {
            NSString *tx = [d[@"text"] isKindOfClass:[NSString class]] ? d[@"text"] : @""; NSInteger t = SLInt(d[@"t"]);
            if (![d[@"k"] isEqual:@"electric"]) continue;
            BOOL on = [tx hasPrefix:@"Piastre applicate"], off = [tx hasPrefix:@"Piastre staccate"];
            if (t <= a) { if (on) padsBefore = YES; if (off) padsBefore = NO; }
            else if (t <= b && on && !padsOn) padsOn = d;
        }
        if (padsBefore) [rows addObject:CTRow(G1, @"pads", @"Arresto → piastre applicate", @"prima", @0, @"il prima possibile", @"ok", @"già applicate all'arresto", S5)];
        else if (padsOn) [rows addObject:CTRow(G1, @"pads", @"Arresto → piastre applicate", CTMmss(SLInt(padsOn[@"t"]) - a), @(SLInt(padsOn[@"t"]) - a), @"il prima possibile", @"discuss", nil, S5)];
        else [rows addObject:CTRow(G1, @"pads", @"Arresto → piastre applicate", nil, nil, @"il prima possibile", @"none", nil, S5)];
        NSMutableArray<NSDictionary *> *shocks = [NSMutableArray array]; for (NSDictionary *d in E) if ([d[@"tag"] isEqual:@"shock"]) [shocks addObject:d];
        NSInteger onset = -1;
        if (CTShockable(r0)) onset = a; else for (NSArray *p in rh) { NSInteger t = [p[0] integerValue]; if (t > a && t <= b && CTShockable(p[1])) { onset = t; break; } }
        if (onset < 0) [rows addObject:CTRow(G1, @"first_shock", @"Ritmo defibrillabile → prima scarica", @"—", nil, @"< 3 min in ospedale", @"none", @"nessun ritmo defibrillabile (FV/TV senza polso)", S5)];
        else {
            NSDictionary *fs = nil; for (NSDictionary *d in shocks) if (SLInt(d[@"t"]) >= onset) { fs = d; break; }
            if (fs) { NSInteger v = SLInt(fs[@"t"]) - onset; [rows addObject:CTRow(G1, @"first_shock", @"Ritmo defibrillabile → prima scarica", CTMmss(v), @(v), @"< 3 min in ospedale", v < 180 ? @"ok" : @"out", nil, S5)]; }
            else [rows addObject:CTRow(G1, @"first_shock", @"Ritmo defibrillabile → prima scarica", @"nessuna", nil, @"< 3 min in ospedale", b - onset >= 180 ? @"out" : @"discuss", @"nessuna scarica erogata nell'episodio", S5)];
        }
        if (shocks.count) {
            NSMutableSet *ns = [NSMutableSet set]; for (NSDictionary *d in shocks) if (d[@"n"]) [ns addObject:@(SLInt(d[@"n"]))];
            NSMutableArray *waits = [NSMutableArray array], *pre = [NSMutableArray array], *post = [NSMutableArray array]; BOOL aed = NO;
            for (NSDictionary *d in E) {
                NSString *tx = [d[@"text"] isKindOfClass:[NSString class]] ? d[@"text"] : nil; if (!tx || ![tx hasPrefix:@"Scarica "]) continue;
                NSTextCheckingResult *m = [reWait firstMatchInString:tx options:0 range:NSMakeRange(0, tx.length)];
                if (m && (!ns.count || [ns containsObject:@([[tx substringWithRange:[m rangeAtIndex:1]] integerValue])])) {
                    [waits addObject:@([[tx substringWithRange:[m rangeAtIndex:2]] integerValue])]; if ([[tx substringWithRange:[m rangeAtIndex:3]] hasPrefix:@"l'invito"]) aed = YES; continue; }
                m = [rePause firstMatchInString:tx options:0 range:NSMakeRange(0, tx.length)];
                if (m && (!ns.count || [ns containsObject:@([[tx substringWithRange:[m rangeAtIndex:1]] integerValue])])) {
                    if ([m rangeAtIndex:2].location != NSNotFound) [pre addObject:@([[tx substringWithRange:[m rangeAtIndex:2]] integerValue])];
                    if ([m rangeAtIndex:3].location != NSNotFound) [post addObject:@([[tx substringWithRange:[m rangeAtIndex:3]] integerValue])];
                }
            }
            NSString *(^lst)(NSArray *) = ^NSString *(NSArray *x) { NSMutableArray *o = [NSMutableArray array]; for (NSNumber *n in x) [o addObject:CTSec(n.integerValue)]; return [o componentsJoinedByString:@" · "]; };
            NSInteger (^mxOf)(NSArray *) = ^NSInteger(NSArray *x) { NSInteger m = 0; for (NSNumber *n in x) m = MAX(m, n.integerValue); return m; };
            if (waits.count) [rows addObject:CTRow(G1, @"charge_shock", aed ? @"Invito del DAE → SHOCK premuto" : @"Carica pronta → scarica", [NSString stringWithFormat:@"max %@", CTSec(mxOf(waits))], @(mxOf(waits)),
                                                   @"il prima possibile (carica durante le compressioni)", @"discuss", waits.count > 1 ? lst(waits) : nil, S5)];
            else [rows addObject:CTRow(G1, @"charge_shock", @"Carica pronta → scarica", nil, nil, @"il prima possibile (carica durante le compressioni)", @"none", nil, S5)];
            for (NSArray *q in @[@[@"pre_shock", @"Pausa pre-scarica", pre], @[@"post_shock", @"Pausa post-scarica", post]]) {
                NSArray *x = q[2];
                if (!x.count) { [rows addObject:CTRow(G1, q[0], q[1], nil, nil, @"< 5 s", @"none", cprData ? nil : @"compressioni non segnate sul simulatore", S5)]; continue; }
                NSInteger m = mxOf(x);
                [rows addObject:CTRow(G1, q[0], q[1], [NSString stringWithFormat:@"max %@", CTSec(m)], @(m), @"< 5 s", m < 5 ? @"ok" : @"out", x.count > 1 ? lst(x) : nil, S5)];
            }
        }
        // --- farmaci (voci del menu rapido) ---
        NSMutableArray<NSDictionary *> *adr = [NSMutableArray array], *amio = [NSMutableArray array];
        for (NSDictionary *d in E) {
            if (![d[@"k"] isEqual:@"drug"]) continue;
            NSString *l = [[d[@"text"] description] lowercaseString];
            if ([l hasPrefix:@"adrenalina"] || [l hasPrefix:@"epinefrina"]) [adr addObject:d]; else if ([l containsString:@"amiodarone"]) [amio addObject:d];
        }
        NSInteger (^shocksBy)(NSInteger) = ^NSInteger(NSInteger t) { NSInteger n = 0; for (NSDictionary *d in shocks) if (SLInt(d[@"t"]) <= t) n++; return n; };
        if (adr.count) {
            NSInteger t1 = SLInt(adr[0][@"t"]), nb = shocksBy(t1);
            NSString *rAt = rhythmAt(t1);
            if (nb >= 3) [rows addObject:CTRow(G2, @"adrenaline", @"Adrenalina 1 mg (1ª dose)", CTMmss(t1 - a), @(t1 - a), @"ritmo defibrillabile: dopo la 3ª scarica", @"ok", [NSString stringWithFormat:@"dopo la %ldª scarica", (long)nb], S5)];
            else if (CTShockable(rAt) || (onset >= 0 && onset <= t1 && !rAt)) [rows addObject:CTRow(G2, @"adrenaline", @"Adrenalina 1 mg (1ª dose)", CTMmss(t1 - a), @(t1 - a), @"ritmo defibrillabile: dopo la 3ª scarica", @"out",
                                                                       [NSString stringWithFormat:@"data %@, su ritmo defibrillabile", CTShocksN(nb)], S5)];
            else [rows addObject:CTRow(G2, @"adrenaline", @"Adrenalina 1 mg (1ª dose)", CTMmss(t1 - a), @(t1 - a), @"non defibrillabile: il prima possibile", @"discuss", nil, S5)];
            if (adr.count > 1) {
                NSMutableArray *ls = [NSMutableArray array]; BOOL bad = NO;
                for (NSUInteger k = 1; k < adr.count; k++) { NSInteger g = SLInt(adr[k][@"t"]) - SLInt(adr[k - 1][@"t"]); [ls addObject:CTMmss(g)]; if (g < 180 || g > 300) bad = YES; }
                [rows addObject:CTRow(G2, @"adrenaline_repeat", @"Adrenalina, intervallo fra le dosi", [ls componentsJoinedByString:@" · "], nil, @"ogni 3–5 min", bad ? @"out" : @"ok", nil, S5)];
            } else if (b - t1 > 300) [rows addObject:CTRow(G2, @"adrenaline_repeat", @"Adrenalina, intervallo fra le dosi", @"una sola dose", nil, @"ogni 3–5 min", @"discuss", [NSString stringWithFormat:@"arresto proseguito %@ dopo la dose", CTMmss(b - t1)], S5)];
        } else [rows addObject:CTRow(G2, @"adrenaline", @"Adrenalina 1 mg (1ª dose)", nil, nil, CTShockable(r0) ? @"ritmo defibrillabile: dopo la 3ª scarica" : @"non defibrillabile: il prima possibile", @"none", @"non registrata", S5)];
        NSDictionary *a300 = nil, *a150 = nil;
        for (NSDictionary *d in amio) { NSString *l = [[d[@"text"] description] lowercaseString];
            if ([l containsString:@"150"]) { if (!a150) a150 = d; } else if ([l containsString:@"300"] || !a300) { if (!a300) a300 = d; else if (!a150) a150 = d; } }
        for (NSArray *q in @[@[@"amiodarone_300", @"Amiodarone 300 mg", @3, a300 ?: [NSNull null]], @[@"amiodarone_150", @"Amiodarone 150 mg", @5, a150 ?: [NSNull null]]]) {
            NSDictionary *d = q[3] == [NSNull null] ? nil : q[3]; NSInteger need = [q[2] integerValue];
            NSString *tg = [NSString stringWithFormat:@"dopo la %ldª scarica", (long)need];
            if (d) { NSInteger t = SLInt(d[@"t"]), nb = shocksBy(t);
                [rows addObject:CTRow(G2, q[0], q[1], CTMmss(t - a), @(t - a), tg, nb >= need ? @"ok" : @"out", [@"data " stringByAppendingString:CTShocksN(nb)], S5)]; }
            else if ((NSInteger)shocks.count >= need) [rows addObject:CTRow(G2, q[0], q[1], nil, nil, tg, @"none", @"non registrato", S5)];
        }
        // --- vie aeree (voci del menu rapido) ---
        NSDictionary *aw = nil, *intub = nil;
        for (NSDictionary *d in E) { if (![d[@"k"] isEqual:@"action"]) continue; NSString *l = [[d[@"text"] description] lowercaseString];
            BOOL it = [l containsString:@"intubazione"] || [l containsString:@"intubato"];
            if (it || [l containsString:@"sovraglottico"] || [l containsString:@"via aerea avanzata"]) { if (!aw) aw = d; if (it && !intub) intub = d; } }
        if (aw) {
            [rows addObject:CTRow(G3, @"airway", @"Arresto → via aerea avanzata", CTMmss(SLInt(aw[@"t"]) - a), @(SLInt(aw[@"t"]) - a), @"—", @"discuss", [aw[@"text"] description], S5)];
            if (intub) {
                NSInteger t = SLInt(intub[@"t"]); NSArray *best = nil;
                for (NSArray *p in pauses) {           // la pausa attorno alla voce o finita da poco (la voce si scrive a tubo messo), non quella di una scarica
                    NSInteger s0 = [p[0] integerValue], e0 = s0 + [p[1] integerValue]; BOOL shockIn = NO;
                    for (NSDictionary *d in shocks) if (SLInt(d[@"t"]) >= s0 && SLInt(d[@"t"]) <= e0) shockIn = YES;
                    if (!shockIn && s0 <= t + 2 && e0 >= t - 15) best = p;
                }
                BOOL running = NO; for (NSArray *p in iv) if ([p[0] integerValue] <= t && [p[1] integerValue] >= t) running = YES;
                if (best) [rows addObject:CTRow(G3, @"intubation_pause", @"Pausa delle compressioni per l'intubazione", CTSec([best[1] integerValue]), best[1], @"< 5 s", [best[1] integerValue] < 5 ? @"ok" : @"out",
                                                @"la pausa più vicina alla voce «Intubazione»", S5)];
                else if (running) [rows addObject:CTRow(G3, @"intubation_pause", @"Pausa delle compressioni per l'intubazione", @"0 s", @0, @"< 5 s", @"ok", @"compressioni in corso", S5)];
                else [rows addObject:CTRow(G3, @"intubation_pause", @"Pausa delle compressioni per l'intubazione", nil, nil, @"< 5 s", @"none", nil, S5)];
            }
        }
        // --- esito e dopo il ROSC ---
        [rows addObject:CTRow(G4, @"rosc", @"Arresto → ROSC", rosc ? CTMmss(b - a) : @"nessun ROSC", rosc ? @(b - a) : nil, @"—", @"info", rosc ? nil : [NSString stringWithFormat:@"arresto di %@ senza ROSC registrato", CTMmss(b - a)], S5)];
        if (rosc) {
            NSArray *W = inEp(b, wEnd);
            NSDictionary *ecg = nil; for (NSDictionary *d in W) { NSString *tx = [d[@"text"] description]; if ([d[@"tag"] isEqual:@"ecg12"] || [tx hasPrefix:@"12 derivazioni acquisito"]) { ecg = d; break; } }
            if (ecg) [rows addObject:CTRow(G4, @"ecg12", @"ROSC → ECG a 12 derivazioni", CTMmss(SLInt(ecg[@"t"]) - b), @(SLInt(ecg[@"t"]) - b), @"nessun tempo esplicito", @"verify", nil, SR)];
            else [rows addObject:CTRow(G4, @"ecg12", @"ROSC → ECG a 12 derivazioni", nil, nil, @"nessun tempo esplicito", @"none", @"non registrato", SR)];
            // parametri: quelli del momento del ROSC, poi i cambi dell'istruttore e le NIBP misurate; dal vivo se è l'ultimo episodio
            NSMutableDictionary *v = [NSMutableDictionary dictionary];
            NSDictionary *rd = firstTag(W, @"rosc");
            for (NSString *k in @[@"spo2_percent", @"systolic_mmhg", @"diastolic_mmhg", @"etco2_mmhg", @"temperature_c"]) if ([rd[k] isKindOfClass:[NSNumber class]]) v[k] = rd[k];
            for (NSDictionary *d in W) {
                NSString *tx = [d[@"text"] isKindOfClass:[NSString class]] ? d[@"text"] : @""; BOOL f = NO; NSInteger x;
                if ([tx hasPrefix:@"NIBP misurata: "]) { NSTextCheckingResult *m = [reNibp firstMatchInString:tx options:0 range:NSMakeRange(0, tx.length)];
                    if (m) { v[@"systolic_mmhg"] = @([[tx substringWithRange:[m rangeAtIndex:1]] integerValue]); v[@"diastolic_mmhg"] = @([[tx substringWithRange:[m rangeAtIndex:2]] integerValue]); } continue; }
                if (![tx hasPrefix:@"Parametri: "]) continue;
                x = CTFirstMatch(reSpo2, tx, 1, &f); if (f) v[@"spo2_percent"] = @(x);
                x = CTFirstMatch(rePas, tx, 1, &f); if (f) v[@"systolic_mmhg"] = @(x);
                x = CTFirstMatch(rePad, tx, 1, &f); if (f) v[@"diastolic_mmhg"] = @(x);
                NSTextCheckingResult *m = [rePa firstMatchInString:tx options:0 range:NSMakeRange(0, tx.length)];
                if (m) { v[@"systolic_mmhg"] = @([[tx substringWithRange:[m rangeAtIndex:1]] integerValue]); v[@"diastolic_mmhg"] = @([[tx substringWithRange:[m rangeAtIndex:2]] integerValue]); }
                x = CTFirstMatch(reEt, tx, 1, &f); if (f) v[@"etco2_mmhg"] = @(x);
                m = [reTemp firstMatchInString:tx options:0 range:NSMakeRange(0, tx.length)];
                if (m) v[@"temperature_c"] = @([[[tx substringWithRange:[m rangeAtIndex:1]] stringByReplacingOccurrencesOfString:@"," withString:@"."] doubleValue]);
            }
            BOOL lastEp = ei + 1 == eps.count;
            if (lastEp && live) for (NSString *k in @[@"spo2_percent", @"systolic_mmhg", @"diastolic_mmhg", @"etco2_mmhg", @"temperature_c"]) if ([live[k] isKindOfClass:[NSNumber class]]) v[k] = live[k];
            NSString *when = @"ultimo valore dopo il ROSC";
            NSNumber *sp = v[@"spo2_percent"], *sy = v[@"systolic_mmhg"], *di = v[@"diastolic_mmhg"], *et = v[@"etco2_mmhg"], *te = v[@"temperature_c"];
            if (sp) [rows addObject:CTRow(G4, @"spo2", @"SpO₂ dopo il ROSC", [NSString stringWithFormat:@"%ld %%", (long)sp.integerValue], sp, @"94–98 %", (sp.integerValue >= 94 && sp.integerValue <= 98) ? @"ok" : @"out", when, @"IRC 2025 cap.5, ERC-ESICM 2025")];
            else [rows addObject:CTRow(G4, @"spo2", @"SpO₂ dopo il ROSC", nil, nil, @"94–98 %", @"none", nil, @"IRC 2025 cap.5, ERC-ESICM 2025")];
            if (sy && di) {
                NSInteger map = (NSInteger)lround((sy.doubleValue + 2 * di.doubleValue) / 3.0);
                NSString *stt = (sy.integerValue > 100 || map > 65) ? @"ok" : (map > 60 ? @"discuss" : @"out");
                [rows addObject:CTRow(G4, @"bp", @"Pressione dopo il ROSC", [NSString stringWithFormat:@"%ld/%ld (PAM %ld)", (long)sy.integerValue, (long)di.integerValue, (long)map], @(map), @"PAS > 100 o PAM > 60–65 mmHg", stt, when, SR)];
            } else [rows addObject:CTRow(G4, @"bp", @"Pressione dopo il ROSC", nil, nil, @"PAS > 100 o PAM > 60–65 mmHg", @"none", nil, SR)];
            if (et) [rows addObject:CTRow(G4, @"etco2", @"EtCO₂ dopo il ROSC", [NSString stringWithFormat:@"%ld mmHg", (long)et.integerValue], et, @"normocapnia (PaCO₂ 35–45 mmHg)", @"discuss",
                                          [when stringByAppendingString:@"; l'obiettivo è sulla PaCO₂ (emogas)"], SR)];
            if (te) [rows addObject:CTRow(G4, @"temp", @"Temperatura dopo il ROSC", [[NSString stringWithFormat:@"%.1f °C", te.doubleValue] stringByReplacingOccurrencesOfString:@"." withString:@","], te,
                                          @"≤ 37,5 °C (prevenire la febbre)", te.doubleValue <= 37.5 ? @"ok" : @"out", when, SR)];
        }
        [outEps addObject:@{@"n": @(ei + 1), @"arrest_at_s": @(a), @"end_at_s": @(b), @"rosc": @(rosc), @"rhythm": r0 ? RName(r0) : @"?", @"shockable": @((BOOL)(onset >= 0)), @"rows": rows}];
        prevEnd = b;
    }
    return @{@"version": @1, @"episodes": outEps,
             @"source": @"IRC 2025 cap. 4 (BLS adulto) e cap. 5 (ALS); dopo il ROSC: linee guida ERC-ESICM 2025 (sintesi RCUK)",
             @"rule": @"Tempo clinico dello scenario (le pause non contano). Dove la linea guida dice «immediato» o «il prima possibile» il tempo misurato è «da discutere»: nessuna soglia inventata. Tolleranza dei cicli di 2 min: ±20 s (scelta dell'app). Farmaci, vie aeree, aiuto e riconoscimento vengono dalle voci del menu rapido dell'istruttore."};
}

- (NSString *)plainText { return [self plainTextForSession:0]; }
- (NSString *)plainTextForSession:(NSInteger)sid {
    @synchronized (self) {
        NSMutableArray<NSDictionary *> *e = [NSMutableArray array];
        for (NSDictionary *d in _e) if (sid == 0 || SLInt(d[@"s"]) == sid) [e addObject:d];
        NSInteger shownSession = -1;
        NSDictionary *kn = @{@"phase": @"SCENARIO", @"patient": @"PAZIENTE", @"monitor": @"MONITOR", @"electric": @"TERAPIA ELETTRICA", @"timer": @"TIMER", @"action": @"AZIONE",
                             @"drug": @"FARMACO", @"plus": @"PUNTO DI FORZA", @"minus": @"DA DISCUTERE", @"note": @"NOTA", @"alarm": @"ALLARME"};
        NSMutableString *s = [NSMutableString stringWithString:@"similFranz — registro della sessione\n\n"];
        for (NSDictionary *d in e) {
            NSInteger t = SLInt(d[@"t"]);
            if (SLInt(d[@"s"]) != shownSession) {
                shownSession = SLInt(d[@"s"]);
                NSString *title = @""; for (NSDictionary *m in _sessions) if (SLInt(m[@"id"]) == shownSession) title = SLDesc(m[@"title"]);
                [s appendFormat:@"\n=== Sessione %ld · %@ ===\n", (long)shownSession, title];
            }
            // le etichette sono ASCII: %-17s conta i caratteri come String.format
            [s appendFormat:@"%02ld:%02ld  %@  %-17s %@%@\n", (long)(t / 60), (long)(t % 60), SLHmsOf((int64_t)([d[@"w"] doubleValue] * 1000)),
             [(kn[d[@"k"]] ?: @"") UTF8String], SLDesc(d[@"text"]), d[@"by"] ? [NSString stringWithFormat:@"  (%@)", d[@"by"]] : @""];
        }
        return s;
    }
}
@end
