// Allineato a core-api/src/main/kotlin/it/simulafranz/core/APIController.kt (cuore Android) — back-port 04/12/2026
#import "APIController.h"
#import "SimulationState.h"
#import "SFControl.h"
#import "SFScenarioStore.h"
#import "SFSessionLog.h"
#import "SFArchive.h"
#import "SFFunzioni2211.h"
#import "SFUpdate.h"
#import "SFNetUpdate.h"
#import "SimulationState+Drugs.h"   // 05/12 farmaci

static NSString *const kSLIdChars = @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.:-";
static const NSUInteger kSLDoneCmdsMax = 512;   // ANDROID (audit 26/11, RETE-R07): prima 64

static SLHTTPResponse *SLError(NSInteger status, NSString *msg) {
    return [SLHTTPResponse status:status json:@{@"ok": @NO, @"error": msg ?: @"error"}];
}

// Confronto a tempo costante (evita di rivelare il PIN tramite tempi di risposta)
static BOOL SLConstantTimeEquals(NSString *a, NSString *b) {
    NSData *da = [a dataUsingEncoding:NSUTF8StringEncoding], *db = [b dataUsingEncoding:NSUTF8StringEncoding];
    if (da.length != db.length || da.length == 0) return NO;
    const uint8_t *pa = da.bytes, *pb = db.bytes; uint8_t diff = 0;
    for (NSUInteger i = 0; i < da.length; i++) diff |= pa[i] ^ pb[i];
    return diff == 0;
}

static NSString *SLClean(NSString *s, NSString *allowed, NSUInteger max) {
    if (![s isKindOfClass:[NSString class]] || !s.length) return nil;
    NSMutableString *o = [NSMutableString string];
    NSCharacterSet *ok = allowed ? [NSCharacterSet characterSetWithCharactersInString:allowed] : nil;
    for (NSUInteger i = 0; i < s.length && o.length < max; i++) {
        unichar c = [s characterAtIndex:i];
        if (ok ? [ok characterIsMember:c] : (c >= 0x20 && c != 0x7f)) [o appendFormat:@"%C", c];
    }
    return o.length ? o : nil;
}

// come il Kotlin SLJson: nil se il body è vuoto o non è JSON valido
static id SLJson(NSData *body) {
    return body.length ? [NSJSONSerialization JSONObjectWithData:body options:0 error:NULL] : nil;
}

// numeri, booleani, stringhe -> intero (come respondsToSelector:@selector(integerValue))
static NSInteger SLIntegerValue(id v) {
    return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 0;
}

static NSArray<NSString *> *SLQueryParts(SLHTTPRequest *req) { return [req.query ?: @"" componentsSeparatedByString:@"&"]; }

// come toDoubleOrNull / toIntOrNull del Kotlin: tutta la stringa deve essere un numero
static BOOL SLStrictDouble(NSString *s, double *out) {
    NSScanner *sc = [NSScanner scannerWithString:s]; sc.charactersToBeSkipped = nil;
    double d = 0;
    if (!s.length || ![sc scanDouble:&d] || !sc.isAtEnd || isnan(d)) return NO;
    *out = d; return YES;
}
static BOOL SLStrictInt(NSString *s, NSInteger *out) {
    NSScanner *sc = [NSScanner scannerWithString:s]; sc.charactersToBeSkipped = nil;
    long long v = 0;
    if (!s.length || ![sc scanLongLong:&v] || !sc.isAtEnd || v > INT32_MAX || v < INT32_MIN) return NO;
    *out = (NSInteger)v; return YES;
}

// /thumbs/<id>.png: solo nomi semplici [a-z0-9_]{1,40}
static BOOL SLIsThumbPath(NSString *p) {
    if (![p hasPrefix:@"/thumbs/"] || ![p hasSuffix:@".png"]) return NO;
    NSString *name = [p substringWithRange:NSMakeRange(8, p.length >= 12 ? p.length - 12 : 0)];
    if (name.length < 1 || name.length > 40 || p.length < 13) return NO;
    NSCharacterSet *bad = [[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789_"] invertedSet];
    return [name rangeOfCharacterFromSet:bad].location == NSNotFound;
}

@implementation APIController {
    SimulationState *_state;
    NSString *(^_pinProvider)(void);
    NSDictionary<NSString *, NSData *> *_files;
    NSMutableDictionary<NSString *, NSMutableArray<NSNumber *> *> *_failures; // ip -> timestamps
    NSMutableDictionary<NSString *, NSNumber *> *_lockedUntil;               // ip -> time
    NSTimeInterval _startTime;
    // ANDROID (audit 21/11): comandi già eseguiti, per identificativo (header X-SimulaFranz-Cmd-Id). Un controller che non ha
    // ricevuto la risposta (collegamento caduto a metà) rimanda lo stesso comando con lo stesso identificativo: qui non si
    // ripete (niente doppia scarica, doppia adrenalina nel registro, doppio «Fase successiva»). Si ricordano gli ultimi 512.
    NSMutableSet<NSString *> *_doneSet;
    NSMutableArray<NSString *> *_doneOrder;
}

- (instancetype)initWithState:(SimulationState *)state
                  pinProvider:(NSString *(^)(void))pinProvider
                  staticFiles:(NSDictionary<NSString *, NSData *> *)staticFiles {
    if ((self = [super init])) {
        _state = state;
        _pinProvider = [pinProvider copy];
        _files = [staticFiles copy] ?: @{};
        _failures = [NSMutableDictionary dictionary];
        _lockedUntil = [NSMutableDictionary dictionary];
        _doneSet = [NSMutableSet set];
        _doneOrder = [NSMutableArray array];
        _maxFailures = 5; _failureWindow = 60; _lockoutSeconds = 30;
        _clock = ^NSTimeInterval { return [NSProcessInfo processInfo].systemUptime; };
        _startTime = _clock();
        _control = [SFControl new];
    }
    return self;
}

// l'orologio dell'API vale anche per il controllo (un solo controller alla volta)
- (void)setClock:(NSTimeInterval (^)(void))clock { _clock = [clock copy]; _control.clock = _clock; }

- (NSDictionary *(^)(void))tabletInfoProvider { return self.tabletInfo; }
- (void)setTabletInfoProvider:(NSDictionary *(^)(void))p { self.tabletInfo = p; }

#pragma mark - Idempotenza (X-SimulaFranz-Cmd-Id)

- (NSString *)cmdKey:(SLHTTPRequest *)req client:(NSArray<NSString *> *)c {
    NSString *cid = SLClean(req.headers[@"x-simulafranz-cmd-id"], kSLIdChars, 64);
    if (!cid) return nil;
    return [NSString stringWithFormat:@"%@|%@", c ? c[0] : (req.remoteAddress ?: @"?"), cid];
}
- (BOOL)alreadyDone:(NSString *)key {
    if (!key) return NO;
    @synchronized (_doneSet) { return [_doneSet containsObject:key]; }
}
- (void)markDone:(NSString *)key {
    if (!key) return;
    @synchronized (_doneSet) {
        if ([_doneSet containsObject:key]) return;
        [_doneSet addObject:key]; [_doneOrder addObject:key];
        while (_doneOrder.count > kSLDoneCmdsMax) { [_doneSet removeObject:_doneOrder[0]]; [_doneOrder removeObjectAtIndex:0]; }
    }
}

#pragma mark - Autenticazione e stato

// Ritorna nil se autorizzato, altrimenti la risposta di errore
- (SLHTTPResponse *)checkAuth:(SLHTTPRequest *)req {
    NSString *ip = req.remoteAddress ?: @"?";
    NSTimeInterval now = self.clock();
    @synchronized (self) {
        NSNumber *until = _lockedUntil[ip];
        if (until && now < until.doubleValue) {
            SLHTTPResponse *r = SLError(429, @"too many failed attempts, retry later");
            r.extraHeaders = @{@"Retry-After": [NSString stringWithFormat:@"%.0f", ceil(until.doubleValue - now)]};
            return r;
        }
        NSString *token = req.headers[@"x-simulafranz-token"];
        NSString *pin = _pinProvider ? _pinProvider() : nil;
        if (token && pin && SLConstantTimeEquals(token, pin)) {
            [_failures removeObjectForKey:ip];
            if ([req.headers[@"x-simulafranz-device"] isEqualToString:@"oximeter"]) [_state noteOximeterSeen];   // il saturimetro è in linea
            return nil;
        }
        NSMutableArray *f = _failures[ip] ?: [NSMutableArray array];
        [f addObject:@(now)];
        NSTimeInterval win = self.failureWindow;
        [f filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSNumber *t, NSDictionary *b) { return now - t.doubleValue <= win; }]];
        _failures[ip] = f;
        if (f.count >= self.maxFailures) {
            _lockedUntil[ip] = @(now + self.lockoutSeconds);
            [_failures removeObjectForKey:ip];
        }
    }
    return SLError(401, @"missing or invalid X-SimulaFranz-Token");
}

// ANDROID (dispositivi 29/11): stato del tablet, oppure NSNull (blocco assente, nil o eccezione)
- (id)tabletJSON {
    NSDictionary *(^ti)(void) = self.tabletInfo;
    if (!ti) return [NSNull null];
    NSDictionary *d = nil;
    @try { d = ti(); } @catch (NSException *e) { d = nil; }
    return [d isKindOfClass:[NSDictionary class]] ? d : [NSNull null];
}

- (SLHTTPResponse *)okWithState:(NSString *)cid {
    NSDictionary *st = [_state stateDictionary];
    SFScenarioStore *sc = _scenarios; SFSessionLog *log = _sessionLog;
    return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"state": st, @"revision": st[@"revision"] ?: [NSNull null], @"error": [NSNull null],
                                             @"controller": [_control infoFor:cid],
                                             @"scenario": sc ? [sc runInfo] : @{@"active": @NO},
                                             @"log_next": @(log ? (long)[log nextIndex] : 0),
                                             @"log_session": @(log ? (long)[log currentSession] : 0),
                                             @"tablet": [self tabletJSON]}];
}

#pragma mark - Un solo controller alla volta

// Identità del controller che fa la richiesta: @[id, nome, tipo, canale]. nil = dispositivo seguace (non è un controller).
// Canale: "direct" per il collegamento diretto fra iPad (richieste del ponte SFPeerLink), altrimenti "wifi".
// Senza l'header X-SimulaFranz-Client (vecchi client, curl) l'identità è l'indirizzo di provenienza.
- (NSArray<NSString *> *)clientOf:(SLHTTPRequest *)req {
    if (req.headers[@"x-simulafranz-device"].length) return nil;
    NSString *remote = req.remoteAddress ?: @"?";
    BOOL direct = [remote hasPrefix:@"peer:"];
    NSString *cid = SLClean(req.headers[@"x-simulafranz-client"], kSLIdChars, 64);
    NSString *name = SLClean([req.headers[@"x-simulafranz-client-name"] stringByRemovingPercentEncoding], nil, 40);
    NSString *kind = SLClean(req.headers[@"x-simulafranz-client-kind"], @"abcdefghijklmnopqrstuvwxyz0123456789_-", 16);
    if (!cid) cid = [@"addr:" stringByAppendingString:remote];
    if (!name) name = direct ? [remote substringFromIndex:5] : [@"browser " stringByAppendingString:remote];
    return @[cid, name, kind ?: (direct ? @"ipad" : @"web"), direct ? @"direct" : @"wifi"];
}

// Ritorna nil se chi chiede è il controller attivo (o un seguace), altrimenti 423 "monitor in uso".
- (SLHTTPResponse *)checkControl:(NSArray<NSString *> *)c {
    if (!c) return nil;
    if ([_control act:c[0] name:c[1] kind:c[2] transport:c[3]]) return nil;
    NSDictionary *info = [_control infoFor:c[0]];
    return [SLHTTPResponse status:423 json:@{@"ok": @NO, @"error": @"controller_busy",
        @"message": [NSString stringWithFormat:@"monitor in uso da %@", info[@"name"] ?: @"un altro controller"],
        @"controller": info}];
}

- (SLHTTPResponse *)handle:(SLHTTPRequest *)req {
    NSString *m = req.method ?: @"", *p = req.path ?: @"";

    // --- Console Web statica (whitelist) ---
    NSDictionary *statics = @{ @"/": @[@"index.html", @"text/html; charset=utf-8"],
                               @"/index.html": @[@"index.html", @"text/html; charset=utf-8"],
                               @"/style.css": @[@"style.css", @"text/css; charset=utf-8"],
                               @"/app.js": @[@"app.js", @"application/javascript; charset=utf-8"],
                               @"/body.svg": @[@"body.svg", @"image/svg+xml"] };
    NSArray *sp = statics[p];
    if (sp) {
        if (![m isEqualToString:@"GET"] && ![m isEqualToString:@"HEAD"]) return SLError(405, @"method not allowed");
        NSData *d = _files[sp[0]];
        if (!d) return SLError(404, @"console file missing from app bundle");
        return [SLHTTPResponse status:200 type:sp[1] data:d];
    }

    // ANDROID (miniature dei layout 23/11): /thumbs/<id>.png (solo nomi semplici, solo i file caricati all'avvio)
    if (SLIsThumbPath(p)) {
        if (![m isEqualToString:@"GET"] && ![m isEqualToString:@"HEAD"]) return SLError(405, @"method not allowed");
        NSData *d = _files[[p substringFromIndex:1]];
        if (!d) return SLError(404, @"not found");
        return [SLHTTPResponse status:200 type:@"image/png" data:d];
    }

    // --- API v1 ---
    if ([p isEqualToString:@"/api/v1/health"]) {
        if (![m isEqualToString:@"GET"]) return SLError(405, @"method not allowed");
        NSString *ver = _appVersion ?: ([[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?");
        return [SLHTTPResponse status:200 json:@{
            @"ok": @YES, @"service": @"SimulaFranz_Monitor", @"device_id": _state.deviceId ?: @"",
            @"device_type": @"multiparameter", @"version": ver, @"api": @"v1",
            @"uptime_s": @((long)(self.clock() - _startTime)),
            @"auth": @"X-SimulaFranz-Token", @"transports": @[@"wifi", @"direct"],
            @"controller_active": @((BOOL)([_control owner] != nil)),
            @"name": (self.monitorName ? self.monitorName() : nil) ?: @"" }];
    }
    // ANDROID: /api/v1/pair (associazione rapida via Wi-Fi Direct) — non portato sull'iPad: 404 come sul Kotlin senza onPairRequest
    if ([p isEqualToString:@"/api/v1/state"]) {
        if (![m isEqualToString:@"GET"]) return SLError(405, @"method not allowed");
        SLHTTPResponse *deny = [self checkAuth:req]; if (deny) return deny;
        NSArray<NSString *> *c = [self clientOf:req];
        if (c) [_control seen:c[0]];     // leggere è sempre permesso
        return [self okWithState:c[0]];
    }
    // Controllo del monitor: GET = chi comanda; POST {"action":"take"} prende il controllo, {"action":"release"} lo lascia
    if ([p isEqualToString:@"/api/v1/control"]) {
        BOOL post = [m isEqualToString:@"POST"];
        if (!post && ![m isEqualToString:@"GET"]) return SLError(405, @"method not allowed");
        SLHTTPResponse *deny = [self checkAuth:req]; if (deny) return deny;
        NSArray<NSString *> *c = [self clientOf:req];
        if (post) {
            if (!c) return SLError(403, @"a follower device cannot take control");
            id json = SLJson(req.body);
            id action = [json isKindOfClass:[NSDictionary class]] ? json[@"action"] : nil;
            if ([action isEqual:@"take"]) [_control take:c[0] name:c[1] kind:c[2] transport:c[3]];
            else if ([action isEqual:@"release"]) [_control releaseClient:c[0]];
            else return SLError(400, @"action must be \"take\" or \"release\"");
        } else if (c) [_control seen:c[0]];
        return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"controller": [_control infoFor:c[0]], @"error": [NSNull null]}];
    }
    if ([p isEqualToString:@"/api/v1/command"]) {
        // ANDROID (audit 26/11, RETE-R07): GET ?id=<Cmd-Id> → {"ok":true,"id":…,"done":true|false}: il controller che non ha avuto
        // la risposta chiede se il comando è stato eseguito (stessa chiave della deduplica: chi chiede + id), invece di ripeterlo
        if ([m isEqualToString:@"GET"]) {
            BOOL hasId = NO;
            for (NSString *kv in SLQueryParts(req)) if ([kv hasPrefix:@"id="]) hasId = YES;
            if (hasId) {                     // senza id resta 405 come prima
                SLHTTPResponse *deny = [self checkAuth:req]; if (deny) return deny;
                NSArray<NSString *> *c = [self clientOf:req];
                NSString *cmdId = nil;
                for (NSString *kv in SLQueryParts(req)) if ([kv hasPrefix:@"id="]) cmdId = SLClean([kv substringFromIndex:3], kSLIdChars, 64);
                if (!cmdId) return SLError(400, @"id: 1-64 characters [A-Za-z0-9_.:-]");
                NSString *key = [NSString stringWithFormat:@"%@|%@", c ? c[0] : (req.remoteAddress ?: @"?"), cmdId];
                return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"id": cmdId, @"done": @([self alreadyDone:key]), @"error": [NSNull null]}];
            }
        }
        if (![m isEqualToString:@"POST"]) return SLError(405, @"method not allowed");
        SLHTTPResponse *deny = [self checkAuth:req]; if (deny) return deny;
        NSArray<NSString *> *c = [self clientOf:req];
        deny = [self checkControl:c]; if (deny) return deny;
        NSString *ct = [req.headers[@"content-type"] lowercaseString] ?: @"";
        if (![ct hasPrefix:@"application/json"]) return SLError(400, @"Content-Type must be application/json");
        id json = SLJson(req.body);
        if (![json isKindOfClass:[NSDictionary class]]) return SLError(400, @"body must be a valid JSON object");
        NSString *ck = [self cmdKey:req client:c];
        if ([self alreadyDone:ck]) return [self okWithState:c[0]];          // ANDROID (audit 21/11): ripetizione, già eseguito
        // ANDROID (funzioni mancanti 22/11): il cuore sa chi ha dato il comando (registro: «istruttore»/nome della regia)
        __block NSString *err = nil;
        SimulationState *st = _state;
        NSString *by = c[1].length ? c[1] : @"istruttore";
        id ok = [SLCommandSource with:by f:^id {
            NSString *e = nil;
            BOOL r = [st applyCommand:json error:&e];
            err = e;
            return @(r);
        }];
        if (![ok boolValue]) return SLError(400, err ?: @"invalid command");
        [self markDone:ck];
        if ([json[@"command"] isEqual:@"reset_scenario"]) [_scenarios stop];      // il reset chiude anche lo scenario a fasi
        if ([json[@"command"] isEqual:@"end_scenario"]) [_scenarios stop];        // ANDROID (fine scenario 22/11): la fine chiude lo scenario a fasi
        [_sessionLog noteCommand:json by:c[1]];
        return [self okWithState:c[0]];
    }
    // Scenari a fasi: GET = elenco + conduzione in corso; POST {"action": save|delete|start|goto|next|stop, ...}
    SFScenarioStore *sc = _scenarios;
    if ([p isEqualToString:@"/api/v1/scenarios"] && sc) {
        BOOL post = [m isEqualToString:@"POST"];
        if (!post && ![m isEqualToString:@"GET"]) return SLError(405, @"method not allowed");
        SLHTTPResponse *deny = [self checkAuth:req]; if (deny) return deny;
        NSArray<NSString *> *c = [self clientOf:req];
        if (!post) {
            if (c) [_control seen:c[0]];
            return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"scenarios": [sc scenarios], @"scenario": [sc runInfo], @"error": [NSNull null]}];
        }
        deny = [self checkControl:c]; if (deny) return deny;
        id json = SLJson(req.body);
        if (![json isKindOfClass:[NSDictionary class]]) return SLError(400, @"body must be a valid JSON object");
        NSString *action = [json[@"action"] isKindOfClass:[NSString class]] ? json[@"action"] : @"";
        NSString *sid = [json[@"id"] isKindOfClass:[NSString class]] ? json[@"id"] : nil;
        NSInteger phase = SLIntegerValue(json[@"phase"]);
        NSString *ck = [self cmdKey:req client:c];
        if ([self alreadyDone:ck]) {       // ANDROID (audit 21/11): ripetizione, già eseguito: si risponde con lo stato attuale
            NSDictionary *st0 = [_state stateDictionary];
            return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"error": [NSNull null], @"scenario": [sc runInfo], @"state": st0,
                @"revision": st0[@"revision"] ?: [NSNull null], @"controller": [_control infoFor:c[0]], @"scenarios": [sc scenarios]}];
        }
        NSString *err = nil; BOOL ok = YES; NSDictionary *saved = nil;
        if ([action isEqualToString:@"save"]) {
            id scen = [json[@"scenario"] isKindOfClass:[NSDictionary class]] ? json[@"scenario"] : nil;
            saved = [sc save:scen error:&err]; ok = saved != nil;
        }
        else if ([action isEqualToString:@"delete"]) ok = [sc deleteId:sid error:&err];
        else if ([action isEqualToString:@"start"]) {
            // ANDROID (avvio scenario 22/11): da PRONTO l'avvio fa anche start_scenario; avvio e voci del registro sotto il
            // lucchetto del registro, così il giro di observe non apre prima una sessione «libera» con la sua voce di avvio
            SFSessionLog *lg = _sessionLog;
            if (lg) {
                @synchronized (lg) {
                    ok = [sc start:sid phase:phase error:&err];
                    if (ok) {
                        NSDictionary *r0 = [sc runInfo];
                        [lg newSession:[r0[@"name"] isKindOfClass:[NSString class]] ? r0[@"name"] : nil];   // ogni scenario avviato = una sessione del registro
                        [lg add:@"phase" text:[NSString stringWithFormat:@"Scenario «%@» avviato · fase %ld: %@", r0[@"name"], (long)SLIntegerValue(r0[@"phase"]) + 1, r0[@"phase_name"]]
                            tag:@"scenario_start" by:c[1]];
                    }
                }
            } else ok = [sc start:sid phase:phase error:&err];
        }
        else if ([action isEqualToString:@"goto"]) ok = [sc gotoPhase:phase error:&err];
        else if ([action isEqualToString:@"next"]) ok = [sc next:&err];
        else if ([action isEqualToString:@"stop"]) [sc stop];
        else return SLError(400, @"action must be save, delete, start, goto, next or stop");
        if (!ok) return SLError(400, err ?: @"scenario error");
        [self markDone:ck];
        NSDictionary *run = [sc runInfo];            // nel registro: avvio, cambio di fase, fine
        SFSessionLog *log = _sessionLog;
        NSString *by = c[1];
        if ([action isEqualToString:@"start"]) { }                                  // ANDROID (avvio scenario 22/11): voci già scritte sopra
        else if ([action isEqualToString:@"goto"] || [action isEqualToString:@"next"])
            [log add:@"phase" text:[NSString stringWithFormat:@"Fase %ld: %@", (long)SLIntegerValue(run[@"phase"]) + 1, run[@"phase_name"]] tag:nil by:by];
        else if ([action isEqualToString:@"stop"]) [log add:@"phase" text:@"Scenario terminato dall'istruttore" tag:nil by:by];
        NSDictionary *st = [_state stateDictionary];
        NSMutableDictionary *out = [@{@"ok": @YES, @"error": [NSNull null], @"scenario": [sc runInfo], @"state": st, @"revision": st[@"revision"] ?: [NSNull null],
                                      @"controller": [_control infoFor:c[0]]} mutableCopy];
        if (saved) out[@"saved"] = saved;
        if (saved || [action isEqualToString:@"delete"]) out[@"scenarios"] = [sc scenarios];
        return [SLHTTPResponse status:200 json:out];
    }
    // Registro della sessione: GET [?since=n] = voci (da n) + riepilogo per il debriefing; GET ?format=text = testo completo;
    // POST {"action":"add","kind":...,"text":...,"tag":...} aggiunge una voce (anche da chi non comanda: un secondo
    // istruttore può annotare); POST {"action":"clear"} svuota (solo chi comanda).
    SFSessionLog *log = _sessionLog;
    if ([p isEqualToString:@"/api/v1/log"] && log) {
        BOOL post = [m isEqualToString:@"POST"];
        if (!post && ![m isEqualToString:@"GET"]) return SLError(405, @"method not allowed");
        SLHTTPResponse *deny = [self checkAuth:req]; if (deny) return deny;
        NSArray<NSString *> *c = [self clientOf:req];
        NSString *ck = post ? [self cmdKey:req client:c] : nil;
        if (post && [self alreadyDone:ck]) {
            // ANDROID (audit 21/11): voce già registrata (ripetizione dopo una risposta persa): si risponde senza aggiungerla
        } else if (post) {
            id json = SLJson(req.body);
            if (![json isKindOfClass:[NSDictionary class]]) return SLError(400, @"body must be a valid JSON object");
            id action = json[@"action"];
            if ([action isEqual:@"add"]) {
                id text = json[@"text"];
                if (![text isKindOfClass:[NSString class]] || ![[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length]) return SLError(400, @"log: text is required");
                [log add:[json[@"kind"] isKindOfClass:[NSString class]] ? json[@"kind"] : @"note" text:text
                     tag:[json[@"tag"] isKindOfClass:[NSString class]] ? json[@"tag"] : nil by:c[1]];
            } else if ([action isEqual:@"clear"]) {
                deny = [self checkControl:c]; if (deny) return deny;
                [log clear];
            } else if ([action isEqual:@"new_session"]) {
                deny = [self checkControl:c]; if (deny) return deny;
                [log newSession:[json[@"title"] isKindOfClass:[NSString class]] ? json[@"title"] : nil];
            } else return SLError(400, @"action must be add, new_session or clear");
            [self markDone:ck];
        } else if (c) [_control seen:c[0]];
        // ?session=N sceglie la sessione (predefinita: quella corrente; "all" = tutte)
        NSInteger since = 0, sid = [log currentSession]; BOOL text = NO;
        for (NSString *kv in SLQueryParts(req)) {
            if ([kv hasPrefix:@"since="]) since = [[kv substringFromIndex:6] integerValue];
            if ([kv isEqualToString:@"format=text"]) text = YES;
            if ([kv hasPrefix:@"session="]) sid = [[kv substringFromIndex:8] isEqualToString:@"all"] ? 0 : [[kv substringFromIndex:8] integerValue];
        }
        if (text) return [SLHTTPResponse status:200 type:@"text/plain; charset=utf-8" data:[[log plainTextForSession:sid] dataUsingEncoding:NSUTF8StringEncoding]];
        NSArray *entries = [log entriesSince:since session:sid];
        if (entries.count > 400) entries = [entries subarrayWithRange:NSMakeRange(0, 400)];      // a blocchi: il client richiede il resto con since
        NSInteger next = entries.count ? SLIntegerValue([entries.lastObject objectForKey:@"i"]) + 1 : [log nextIndex];
        return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"error": [NSNull null], @"log": entries, @"next": @(next),
                                                 @"more": @((BOOL)(entries.count == 400)), @"summary": [log summaryForSession:sid ?: [log currentSession]],
                                                 @"session": @(sid), @"current_session": @([log currentSession]), @"sessions": [log sessions]}];
    }
    // ANDROID (storia sim 22/11): «Storia Sim», archivio delle simulazioni salvate (vedi SFArchive e STORIA_SIM.md).
    // Stessa autenticazione del registro: leggere e salvare non richiede di comandare (il controller può rimandare
    // più tardi una simulazione rimasta solo in locale). Un dispositivo seguace (saturimetro) non scrive.
    //   GET            → {"ok":true,"items":[{id,title,date_text,saved_w,duration_s,team_n,source,saved_by}]} (più recenti prima)
    //   GET ?id=<id>   → {"ok":true,"item":{…record completo…}} · 404 se non c'è
    //   POST record    → salva (stesso id = sostituisce) → {"ok":true,"id":"…"}
    //   POST {"delete":"<id>"} → {"ok":true}
    SFArchive *arc = _archive;
    if ([p isEqualToString:@"/api/v1/archive"] && arc) {
        BOOL post = [m isEqualToString:@"POST"];
        if (!post && ![m isEqualToString:@"GET"]) return SLError(405, @"method not allowed");
        SLHTTPResponse *deny = [self checkAuth:req]; if (deny) return deny;
        NSArray<NSString *> *c = [self clientOf:req];
        if (!post) {
            if (c) [_control seen:c[0]];
            NSString *aid = nil;
            for (NSString *kv in SLQueryParts(req)) if ([kv hasPrefix:@"id="]) aid = [[kv substringFromIndex:3] stringByRemovingPercentEncoding] ?: @"";
            if (!aid) return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"items": [arc items]}];
            if (![SFArchive validId:aid]) return SLError(400, @"archive: id must be 1-64 characters [0-9a-zA-Z-]");
            NSDictionary *item = [arc item:aid];
            if (!item) return SLError(404, @"archive: not found");
            return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"item": item}];
        }
        if (!c) return SLError(403, @"a follower device cannot write the archive");
        if (req.body.length > (NSUInteger)kArchiveMaxBytes) return SLError(413, @"payload too large");
        id json = SLJson(req.body);
        if (![json isKindOfClass:[NSDictionary class]]) return SLError(400, @"body must be a valid JSON object");
        if (json[@"delete"]) {
            id did = json[@"delete"];
            if (![SFArchive validId:did]) return SLError(400, @"archive: id must be 1-64 characters [0-9a-zA-Z-]");
            [arc delete:did];          // già tolta (ripetizione) = va bene lo stesso
            return [SLHTTPResponse status:200 json:@{@"ok": @YES}];
        }
        SFArchiveSave *r = [arc save:json];
        if (!r.id_) return SLError([r.error isEqualToString:@"payload too large"] ? 413 : 400, r.error ?: @"archive error");
        return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"id": r.id_}];
    }
    // ANDROID (funzioni mancanti 22/11, IN-14): trend dei parametri a schermo. GET [?since=<s di scenario>][&step=<s>]
    //   → {"ok":true,"interval_s":5,"scenario_time_s":…,"samples":[{t,w,rhythm,hr,spo2,pr,rr,etco2,art_s,art_d,art_m,nibp_s,…}]}
    if ([p isEqualToString:@"/api/v1/trend"]) {
        if (![m isEqualToString:@"GET"]) return SLError(405, @"method not allowed");
        SLHTTPResponse *deny = [self checkAuth:req]; if (deny) return deny;
        NSArray<NSString *> *c = [self clientOf:req]; if (c) [_control seen:c[0]];
        double since = 0; NSInteger step = 0;
        for (NSString *kv in SLQueryParts(req)) {
            if ([kv hasPrefix:@"since="]) { double d = 0; since = SLStrictDouble([kv substringFromIndex:6], &d) ? d : 0; }
            if ([kv hasPrefix:@"step="]) { NSInteger v = 0; step = MAX(0, MIN(3600, SLStrictInt([kv substringFromIndex:5], &v) ? v : 0)); }
        }
        NSArray *rows = [_state trendSince:since step:step] ?: @[];
        if (rows.count > 3000) rows = [rows subarrayWithRange:NSMakeRange(rows.count - 3000, 3000)];
        return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"error": [NSNull null], @"interval_s": @((long long)[_state trendIntervalS]),
            @"scenario_time_s": @((long long)floor([_state snapshot].scenarioTime)), @"samples": rows}];
    }
    // 05/12 farmaci: catalogo per i controller (comandi give_drug / stop_drug; stato in "drugs"). Vedi INVENTARIO_porting/FARMACI.md
    if ([p isEqualToString:@"/api/v1/drugs"]) {
        if (![m isEqualToString:@"GET"]) return SLError(405, @"method not allowed");
        SLHTTPResponse *deny = [self checkAuth:req]; if (deny) return deny;
        return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"error": [NSNull null], @"drugs": [SimulationState drugCatalog]}];
    }
    if ([p isEqualToString:@"/api/v1/nibp/start"]) {
        if (![m isEqualToString:@"POST"]) return SLError(405, @"method not allowed");
        SLHTTPResponse *deny = [self checkAuth:req]; if (deny) return deny;
        NSArray<NSString *> *c = [self clientOf:req];
        deny = [self checkControl:c]; if (deny) return deny;
        NSString *ck = [self cmdKey:req client:c];
        if ([self alreadyDone:ck]) return [self okWithState:c[0]];          // ANDROID (audit 21/11): ripetizione
        NSString *err = nil;
        if (![_state startNibpMeasurementError:&err]) return SLError(409, err ?: @"nibp error");
        [self markDone:ck];
        return [self okWithState:c[0]];
    }
    // ANDROID (sala 22/11): «Sala» in diretta (solo il controller che comanda; il flusso si chiude se perde il comando)
    if ([p hasPrefix:@"/api/v1/live/"]) {
        SLLiveHandler lh = self.liveHandler;
        if (!lh) return SLError(404, @"not found");
        if (![m isEqualToString:@"GET"]) return SLError(405, @"method not allowed");
        SLHTTPResponse *deny = [self checkAuth:req]; if (deny) return deny;
        NSArray<NSString *> *c = [self clientOf:req];
        if (!c) return SLError(403, @"a follower device cannot open the room view");
        deny = [self checkControl:c]; if (deny) return deny;
        NSString *kind = [p substringFromIndex:@"/api/v1/live/".length];
        // (collegamento diretto: SFPeerLink risponde da sé 409 live_wifi_only, vedi SALA_IPAD.md §5)
        NSString *cid = c[0];
        SFControl *ctl = _control;
        SLHTTPResponse *r = lh(kind, req.query ?: @"", ^BOOL { return [[ctl infoFor:cid][@"mine"] isEqual:@YES]; });
        return r ?: SLError(500, @"internal error");
    }
    // solo iPad: aggiornamenti delle app (pacchetti .deb), tolti su Android (audit 26/11, PUL-F5)
    if ([p isEqualToString:@"/api/v1/update"] || [p isEqualToString:@"/api/v1/update/chunk"] || [p isEqualToString:@"/api/v1/update/upload"]) return [self handleUpdate:req];
    return SLError(404, @"not found");
}

#pragma mark - Aggiornamenti delle app

static NSString *const kPkgMonitor = @"it.simulafranz.monitor";
static NSArray<NSString *> *SFPackages(void) { return @[@"it.simulafranz.monitor", @"it.simulafranz.controller", @"it.simulafranz.pocket"]; }

// versioni dei pacchetti dei controller conservati sul monitor: {package: version}
- (NSDictionary<NSString *, NSString *> *)storedPackages {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *pkg in SFPackages()) {
        if ([pkg isEqualToString:kPkgMonitor] || !_packagesDir) continue;
        NSString *v = [NSString stringWithContentsOfFile:[_packagesDir stringByAppendingFormat:@"/%@.version", pkg] encoding:NSUTF8StringEncoding error:NULL];
        if (v.length && [[NSFileManager defaultManager] fileExistsAtPath:[_packagesDir stringByAppendingFormat:@"/%@.deb", pkg]]) d[pkg] = v;
    }
    return d;
}

- (SLHTTPResponse *)handleUpdate:(SLHTTPRequest *)req {
    SLHTTPResponse *deny = [self checkAuth:req]; if (deny) return deny;
    if (!_packagesDir) return SLError(404, @"updates not available");
    NSString *m = req.method;
    NSMutableDictionary *q = [NSMutableDictionary dictionary];
    for (NSString *kv in [req.query ?: @"" componentsSeparatedByString:@"&"]) {
        NSRange r = [kv rangeOfString:@"="];
        if (r.location != NSNotFound) q[[kv substringToIndex:r.location]] = [[kv substringFromIndex:r.location + 1] stringByRemovingPercentEncoding] ?: @"";
    }
    if ([req.path isEqualToString:@"/api/v1/update/chunk"]) {
        // un pezzo (max 32 KB, in base64) di un pacchetto conservato: il collegamento diretto porta messaggi piccoli
        if (![m isEqualToString:@"GET"]) return SLError(405, @"method not allowed");
        NSString *pkg = q[@"pkg"];
        if (![SFPackages() containsObject:pkg ?: @""] || [pkg isEqualToString:kPkgMonitor]) return SLError(400, @"unknown package");
        NSString *path = [_packagesDir stringByAppendingFormat:@"/%@.deb", pkg];
        NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
        if (!attr) return SLError(404, @"package not stored on this monitor");
        unsigned long long size = attr.fileSize, off = (unsigned long long)MAX(0, [q[@"offset"] longLongValue]);
        if (off > size) return SLError(400, @"offset beyond end");
        NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
        [fh seekToFileOffset:off];
        NSData *chunk = [fh readDataOfLength:(NSUInteger)MIN(32 * 1024, size - off)]; [fh closeFile];
        return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"package": pkg, @"version": [self storedPackages][pkg] ?: @"",
                                                 @"size": @(size), @"offset": @(off), @"data": [chunk base64EncodedStringWithOptions:0]}];
    }
    if ([m isEqualToString:@"GET"]) {
        return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"package": kPkgMonitor, @"version": _appVersion ?: @"?",
            @"repo": _updateRepo ?: @"", @"edition": _edition ?: @"pubblica", @"installer": @((BOOL)([SFUpdate installerAvailable:@"/usr/libexec/similfranz-monitor-aggiorna"] || _installHandler != nil)),
            @"packages": [self storedPackages], @"upload": @YES, @"scenario_running": @([self scenarioRunning])}];
    }
    if ([req.path isEqualToString:@"/api/v1/update/upload"]) return [self handleUpload:req];
    if (![m isEqualToString:@"POST"]) return SLError(405, @"method not allowed");
    return [self acceptPackage:req.body];
}

// 05/12/2026: scenario avviato (non finito) = niente installazione del monitor (l'aggiornamento si rimanda)
- (BOOL)scenarioRunning { SLSnapshot *s = [_state snapshot]; return s.scenarioStarted && !s.scenarioEnded; }

// Pacchetto completo arrivato (regia web, controller dal collegamento diretto, o scaricato da GitHub dal monitor stesso):
// quello del monitor si installa (stessa edizione, nessuno scenario avviato), quelli dei controller restano qui.
- (SLHTTPResponse *)acceptPackage:(NSData *)deb {
    NSString *err = nil;
    NSDictionary *f = [SFUpdate inspectDeb:deb allowed:SFPackages() error:&err];
    if (!f) return SLError(400, err);
    NSString *pkg = f[@"Package"], *ver = f[@"Version"];
    if ([pkg isEqualToString:kPkgMonitor]) {
        NSString *mine = _edition ?: @"pubblica", *theirs = f[@"X-SimilFranz-Edizione"] ?: @"pubblica";
        if ([mine isEqualToString:@"privata"] && ![theirs isEqualToString:@"privata"])
            return SLError(409, @"questo monitor ha l'edizione privata, con layout aggiuntivi: il pacchetto pubblico li toglierebbe. "
                                 "Aggiorna il monitor con il pacchetto della sua edizione");
        if (![mine isEqualToString:@"privata"] && [theirs isEqualToString:@"privata"])
            return SLError(409, @"questo monitor ha l'edizione pubblica: il pacchetto dell'edizione privata non si installa qui");
        if ([self scenarioRunning])
            return SLError(409, @"c'è uno scenario avviato: l'aggiornamento del monitor è rimandato. Finisci o azzera lo scenario e riprova");
        NSString *v = _installHandler ? _installHandler(deb, &err)
            : [SFUpdate installDeb:deb package:kPkgMonitor debPath:@"/var/mobile/Library/Caches/similfranz-aggiornamento-monitor.deb"
                            helper:@"/usr/libexec/similfranz-monitor-aggiorna" error:&err];
        if (!v) return SLError(400, err ?: @"installazione non riuscita");
        return [SLHTTPResponse status:202 json:@{@"ok": @YES, @"package": pkg, @"from": _appVersion ?: @"?", @"to": v,
                                                 @"message": @"installazione in corso: il monitor si riapre da solo fra pochi secondi"}];
    }
    // pacchetto di un controller: resta sul monitor, i controller lo prendono da qui
    [[NSFileManager defaultManager] createDirectoryAtPath:_packagesDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *path = [_packagesDir stringByAppendingFormat:@"/%@.deb", pkg];
    if (![deb writeToFile:path atomically:YES] ||
        ![ver writeToFile:[_packagesDir stringByAppendingFormat:@"/%@.version", pkg] atomically:YES encoding:NSUTF8StringEncoding error:NULL])
        return SLError(500, @"impossibile salvare il pacchetto");
    return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"package": pkg, @"stored": ver,
                                             @"message": @"conservato sul monitor: i controller lo vedono al prossimo collegamento"}];
}

// 05/12/2026: un controller con internet porta al monitor un pacchetto scaricato da GitHub, a pezzi (il collegamento diretto
// porta messaggi di 64 KB al massimo). POST {"package", "size", "sha256", "offset", "data": base64 ≤ 32 KB}: i pezzi vanno in
// ordine (offset = byte già ricevuti, altrimenti 409 con "expected"); all'ultimo il SHA-256 deve tornare, poi acceptPackage.
- (SLHTTPResponse *)handleUpload:(SLHTTPRequest *)req {
    if (![req.method isEqualToString:@"POST"]) return SLError(405, @"method not allowed");
    NSDictionary *b = req.body.length ? [NSJSONSerialization JSONObjectWithData:req.body options:0 error:NULL] : nil;
    if (![b isKindOfClass:[NSDictionary class]]) return SLError(400, @"invalid JSON");
    NSString *pkg = b[@"package"], *sha = b[@"sha256"];
    long long size = [b[@"size"] longLongValue], off = [b[@"offset"] longLongValue];
    NSData *chunk = [b[@"data"] isKindOfClass:[NSString class]] ? [[NSData alloc] initWithBase64EncodedString:b[@"data"] options:0] : nil;
    if (![pkg isKindOfClass:[NSString class]] || ![SFPackages() containsObject:pkg]) return SLError(400, @"unknown package");
    if (![sha isKindOfClass:[NSString class]] || sha.length != 64 || size <= 0 || size > 64LL * 1024 * 1024 || !chunk || chunk.length > 48 * 1024)
        return SLError(400, @"invalid upload");
    if ([pkg isEqualToString:kPkgMonitor] && off == 0 && [self scenarioRunning])
        return SLError(409, @"c'è uno scenario avviato: l'aggiornamento del monitor è rimandato. Finisci o azzera lo scenario e riprova");
    [[NSFileManager defaultManager] createDirectoryAtPath:_packagesDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *part = [_packagesDir stringByAppendingFormat:@"/arrivo-%@-%@.part", pkg, sha];
    if (off == 0) {
        for (NSString *n in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:_packagesDir error:NULL])
            if ([n hasPrefix:@"arrivo-"]) [[NSFileManager defaultManager] removeItemAtPath:[_packagesDir stringByAppendingPathComponent:n] error:NULL];
        [[NSData data] writeToFile:part atomically:NO];
    }
    unsigned long long have = [[NSFileManager defaultManager] attributesOfItemAtPath:part error:NULL].fileSize;
    if (![[NSFileManager defaultManager] fileExistsAtPath:part] || (long long)have != off)
        return [SLHTTPResponse status:409 json:@{@"ok": @NO, @"error": @"out of order", @"expected": @(have)}];
    if (off + (long long)chunk.length > size) return SLError(400, @"upload larger than declared");
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:part];
    [fh seekToEndOfFile]; [fh writeData:chunk]; [fh closeFile];
    long long now = off + (long long)chunk.length;
    if (now < size) return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"received": @(now), @"size": @(size)}];
    NSData *deb = [NSData dataWithContentsOfFile:part];
    [[NSFileManager defaultManager] removeItemAtPath:part error:NULL];
    if (![[SFNetUpdate sha256Hex:deb] isEqualToString:sha]) return SLError(400, @"SHA-256 del pacchetto arrivato diverso: trasferimento da rifare");
    return [self acceptPackage:deb];
}

@end
