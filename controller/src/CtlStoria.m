// similFranz Controller — «Storia Sim». Portato da CtlStoria.kt (Android). Contratto dei record: STORIA_SIM.md.
// Bozza del debriefing (titolo e squadra, tenuta finché non si salva o si scarta, anche a scenario in corso), simulazioni
// salvate (copia locale ~/Library/SimilFranz_Controller/storia/<id>.json + archivio del monitor /api/v1/archive) e PDF in
// ~/Library/SimilFranz_Controller/Storia Sim/ (CtlStoriaPdf), aperti e condivisi con CtlPdfViewer.
#import "CtlStoria.h"
#import "CtlStoriaPdf.h"
#import "CtlModel.h"
#import "SFLog.h"

static NSString *const kDraftKey = @"sf_storia_draft", *const kDelKey = @"sf_storia_del";

NSString *CtlStoriaPdfDir(void) {
    NSString *d = [CtlDataDir() stringByAppendingPathComponent:@"Storia Sim"];
    [[NSFileManager defaultManager] createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:NULL];
    return d;
}
static NSString *LocalDir(void) {
    NSString *d = [CtlDataDir() stringByAppendingPathComponent:@"storia"];
    [[NSFileManager defaultManager] createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:NULL];
    return d;
}
static NSString *SStr(id v) { return [v isKindOfClass:[NSString class]] ? v : nil; }
static NSInteger SInt(id v) { return ([v isKindOfClass:[NSNumber class]] || [v isKindOfClass:[NSString class]]) ? [v integerValue] : 0; }
static NSString *Trim(NSString *s) { return [s ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]; }
static id OrNull(id v) { return v ?: [NSNull null]; }
static NSDateFormatter *Fmt(NSString *f) { NSDateFormatter *d = [NSDateFormatter new]; d.dateFormat = f; d.locale = [NSLocale localeWithLocaleIdentifier:@"it_IT"]; return d; }
// JSON con i soli tipi ammessi (le voci possono contenere NSNull o numeri non finiti)
static id JSONClean(id v) {
    if ([v isKindOfClass:[NSDictionary class]]) { NSMutableDictionary *o = [NSMutableDictionary dictionary]; [v enumerateKeysAndObjectsUsingBlock:^(id k, id x, BOOL *s) { if ([k isKindOfClass:[NSString class]]) o[k] = JSONClean(x); }]; return o; }
    if ([v isKindOfClass:[NSArray class]]) { NSMutableArray *o = [NSMutableArray array]; for (id x in v) [o addObject:JSONClean(x)]; return o; }
    if ([v isKindOfClass:[NSNumber class]]) { double d = [v doubleValue]; return (isnan(d) || isinf(d)) ? [NSNull null] : v; }
    if ([v isKindOfClass:[NSString class]] || v == [NSNull null]) return v;
    return v ? [v description] : [NSNull null];
}

@implementation CtlStoria {
    __weak CtlModel *_m;
    NSArray<NSDictionary *> *_cache;
    NSMutableSet<NSString *> *_sending;
    BOOL _syncing; double _lastSyncAt;
}

- (instancetype)initWithModel:(CtlModel *)m {
    if ((self = [super init])) {
        _m = m; _team = [NSMutableArray array]; _sending = [NSMutableSet set]; _lastSyncAt = -1e9;
        NSDictionary *d = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kDraftKey];
        if (d) {
            _draftTitle = SStr(d[@"title"]); _scenarioName = SStr(d[@"scenario"]); _stateName = SStr(d[@"state"]);
            for (NSDictionary *p in [d[@"team"] isKindOfClass:[NSArray class]] ? d[@"team"] : @[]) if ([p isKindOfClass:[NSDictionary class]]) [_team addObject:[p mutableCopy]];
        }
    }
    return self;
}

#pragma mark - Bozza (titolo + squadra)

- (void)saveDraft {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if (_draftTitle) d[@"title"] = _draftTitle;
    if (_scenarioName) d[@"scenario"] = _scenarioName;
    if (_stateName) d[@"state"] = _stateName;
    d[@"team"] = [[NSArray alloc] initWithArray:_team copyItems:YES];
    [[NSUserDefaults standardUserDefaults] setObject:d forKey:kDraftKey];
}
- (void)clearDraft {
    _draftTitle = nil; [_team removeAllObjects]; _scenarioName = nil; _stateName = nil;
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kDraftKey];
}
- (NSString *)autoTitle { return _scenarioName ?: _stateName ?: [@"Simulazione del " stringByAppendingString:[Fmt(@"dd/MM/yyyy") stringFromDate:[NSDate date]]]; }
- (NSString *)title { NSString *t = Trim(_draftTitle); return t.length ? t : [self autoTitle]; }
- (void)setDraftTitle:(NSString *)t { _draftTitle = [t copy]; }
// chiamato a ogni aggiornamento: ricorda il nome dello scenario a fasi in corso
- (void)noteScenario:(NSDictionary *)sc {
    if (![sc isKindOfClass:[NSDictionary class]] || ![sc[@"active"] isEqual:@YES]) return;
    NSString *n = Trim(SStr(sc[@"name"]));
    if (n.length && ![n isEqualToString:_scenarioName]) { _scenarioName = n; [self saveDraft]; }
}
- (void)noteState:(NSString *)n { if (n.length && ![n isEqualToString:_stateName]) { _stateName = [n copy]; [self saveDraft]; } }
- (void)addMember { [_team addObject:[@{@"name": @"", @"role": @"", @"achieved": @"", @"reinforce": @""} mutableCopy]]; [self saveDraft]; }
- (void)removeMember:(NSInteger)i { if (i >= 0 && i < (NSInteger)_team.count) { [_team removeObjectAtIndex:i]; [self saveDraft]; } }
- (void)setMember:(NSInteger)i key:(NSString *)key value:(NSString *)v { if (i >= 0 && i < (NSInteger)_team.count) { _team[i][key] = v ?: @""; [self saveDraft]; } }

#pragma mark - Record

- (NSString *)layoutName {
    CtlModel *m = _m; NSDictionary *st = m.state;
    id lid = st[@"layout"]; if (!lid || lid == [NSNull null]) return nil;
    for (NSDictionary *l in CtlArr(st[@"layouts"])) if (CtlDict(l) && [l[@"id"] isEqual:lid]) return [l[@"name"] description];
    return [lid description];
}

- (NSMutableDictionary *)buildRecord {
    CtlModel *m = _m;
    NSDate *now = [NSDate date];
    NSString *ident = [[Fmt(@"yyyyMMdd-HHmmss") stringFromDate:now] stringByAppendingFormat:@"-%04x", arc4random_uniform(0x10000)];
    // dopo FINE SCENARIO tutto viene dall'istantanea di fine (anche senza monitor)
    NSDictionary *snap = m.endSnap;
    NSDictionary *summary = (snap ? CtlDict(snap[@"summary"]) : m.logSummary) ?: @{};
    NSDictionary *e = nil;
    if (snap) e = CtlDict(snap[@"end"]);
    else if (m.endMark && SInt(m.endMark[@"session"]) == m.logSession) e = m.endMark;
    NSArray *entries;
    if (snap) entries = CtlArr(snap[@"entries"]) ?: @[];
    else {
        NSMutableArray *a = [NSMutableArray array];
        for (NSDictionary *d in m.log) { NSMutableDictionary *x = [d mutableCopy]; NSNumber *w = [m wallOf:d[@"w"]]; if (w) x[@"wall"] = w; [a addObject:x]; }
        entries = a;
    }
    NSInteger dur;
    if (CtlNum(summary[@"duration_s"])) dur = [summary[@"duration_s"] integerValue];
    else if (e) dur = SInt(e[@"t"]);
    else dur = SInt(snap ? snap[@"scenario_time_s"] : m.state[@"scenario_time_s"]);
    NSMutableArray *members = [NSMutableArray array];
    for (NSDictionary *p in _team) {
        NSString *n = Trim(SStr(p[@"name"])), *r = Trim(SStr(p[@"role"])), *a = Trim(SStr(p[@"achieved"])), *b = Trim(SStr(p[@"reinforce"]));
        if (!(n.length || r.length || a.length || b.length)) continue;
        [members addObject:@{@"name": n, @"role": r, @"achieved": a, @"reinforce": b}];
    }
    NSString *savedBy = [[NSUserDefaults standardUserDefaults] stringForKey:@"sf_name"];
    if (!savedBy.length) savedBy = @"similFranz Controller 1";
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    r[@"id"] = ident; r[@"v"] = @1; r[@"saved_w"] = @((long long)now.timeIntervalSince1970);
    r[@"date_text"] = [Fmt(@"dd/MM/yyyy HH:mm") stringFromDate:now];
    r[@"title"] = [self title]; r[@"source"] = @"controller"; r[@"saved_by"] = savedBy;
    r[@"monitor"] = OrNull(snap ? snap[@"monitor"] : m.monitorName);
    r[@"layout"] = OrNull(snap ? snap[@"layout"] : m.state[@"layout"]);
    r[@"layout_name"] = OrNull(snap ? snap[@"layout_name"] : [self layoutName]);
    r[@"duration_s"] = @(dur);
    r[@"team"] = members; r[@"summary"] = summary;
    r[@"cpr"] = OrNull(CtlDict(snap ? snap[@"cpr"] : m.state[@"cpr_metrics"]));
    r[@"end"] = e ? @{@"t": OrNull(e[@"t"]), @"w": OrNull(e[@"w"])} : [NSNull null];
    r[@"entries"] = entries;
    NSArray *tr = snap ? CtlArr(snap[@"trend"]) : nil;
    r[@"trend"] = OrNull(tr ?: m.trendCache);
    return r;
}

static NSString *FileOf(NSString *ident) {
    NSMutableString *s = [NSMutableString string];
    for (NSUInteger i = 0; i < ident.length; i++) {
        unichar c = [ident characterAtIndex:i];
        BOOL ok = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
        unichar o = ok ? c : (unichar)'_'; [s appendString:[NSString stringWithCharacters:&o length:1]];
    }
    return [LocalDir() stringByAppendingPathComponent:[s stringByAppendingString:@".json"]];
}
static NSDictionary *LocalMeta(NSDictionary *rec) { return CtlDict(rec[@"_local"]) ?: @{}; }
static NSDictionary *Clean(NSDictionary *rec) { NSMutableDictionary *o = [rec mutableCopy]; [o removeObjectForKey:@"_local"]; return o; }

- (void)write:(NSDictionary *)rec unsent:(BOOL)unsent pdf:(NSString *)pdf {
    NSMutableDictionary *out = [Clean(rec) mutableCopy];
    out[@"_local"] = @{@"unsent": @((BOOL)unsent), @"pdf": pdf ?: [NSNull null]};
    NSData *d = [NSJSONSerialization dataWithJSONObject:JSONClean(out) options:0 error:NULL];
    if (!d || ![d writeToFile:FileOf(SStr(rec[@"id"]) ?: @"x") atomically:YES]) SFLog(@"storia: non scritto %@", rec[@"id"]);
    _cache = nil; _rev++;
}

- (NSDictionary *)load:(NSString *)ident {
    if (!ident.length) return nil;
    NSData *d = [NSData dataWithContentsOfFile:FileOf(ident)];
    id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
    return CtlDict(j) ? [self energieVere:j] : nil;
}

// Le simulazioni salvate da versioni vecchie riportano per ogni scarica l'energia selezionata subito dopo (DAE: «300 J» per
// una scarica da 200 J). Il testo della voce del registro («Shock 2: 200 J (DAE)») ha sempre quella vera: all'apertura il
// riepilogo si corregge da lì, la k-esima scarica con la k-esima voce «shock».
static NSNumber *ShockJ(NSDictionary *e) {
    NSString *t = SStr(e[@"text"]) ?: @"";
    static NSRegularExpression *re; static dispatch_once_t once;
    dispatch_once(&once, ^{ re = [NSRegularExpression regularExpressionWithPattern:@"^Shock \\d+: (\\d+) J" options:0 error:NULL]; });
    NSTextCheckingResult *r = [re firstMatchInString:t options:0 range:NSMakeRange(0, t.length)];
    return r ? @([[t substringWithRange:[r rangeAtIndex:1]] longLongValue]) : nil;
}
- (NSDictionary *)energieVere:(NSDictionary *)rec {
    NSDictionary *sum = CtlDict(rec[@"summary"]); NSArray *shocks = CtlArr(sum[@"shocks"]);
    if (!shocks) return rec;
    NSMutableArray *vere = [NSMutableArray array];
    for (NSDictionary *e in CtlArr(rec[@"entries"])) if (CtlDict(e) && [e[@"tag"] isEqual:@"shock"]) [vere addObject:ShockJ(e) ?: [NSNull null]];
    if (vere.count != shocks.count) return rec;
    BOOL changed = NO; NSMutableArray *nuove = [NSMutableArray array];
    for (NSUInteger k = 0; k < shocks.count; k++) {
        NSDictionary *x = CtlDict(shocks[k]); id j = vere[k];
        if (x && [j isKindOfClass:[NSNumber class]] && !([CtlNum(x[@"energy_j"]) longLongValue] == [j longLongValue] && CtlNum(x[@"energy_j"]))) {
            NSMutableDictionary *y = [x mutableCopy]; y[@"energy_j"] = j; [nuove addObject:y]; changed = YES;
        } else [nuove addObject:shocks[k]];
    }
    if (!changed) return rec;
    NSMutableDictionary *ns = [sum mutableCopy]; ns[@"shocks"] = nuove;
    NSMutableDictionary *out = [rec mutableCopy]; out[@"summary"] = ns;
    NSMutableArray *ents = [NSMutableArray array];
    for (NSDictionary *e in CtlArr(rec[@"entries"])) {
        NSNumber *j = CtlDict(e) && [e[@"tag"] isEqual:@"shock"] ? ShockJ(e) : nil;
        if (j && ![CtlNum(e[@"energy_j"]) isEqual:j]) { NSMutableDictionary *y = [e mutableCopy]; y[@"energy_j"] = j; [ents addObject:y]; } else [ents addObject:e];
    }
    out[@"entries"] = ents;
    return out;
}

// simulazioni salvate su questo iPad, più recenti prima (record completi, con _local)
- (NSArray<NSDictionary *> *)list {
    if (_cache) return _cache;
    NSMutableArray *out = [NSMutableArray array];
    NSString *dir = LocalDir();
    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL]) {
        if (![f hasSuffix:@".json"]) continue;
        NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:f]];
        id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
        if (CtlDict(j) && SStr(j[@"id"])) [out addObject:[self energieVere:j]];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        double x = [CtlNum(a[@"saved_w"]) doubleValue], y = [CtlNum(b[@"saved_w"]) doubleValue];
        return x > y ? NSOrderedAscending : (x < y ? NSOrderedDescending : NSOrderedSame);
    }];
    _cache = out; return out;
}
- (NSInteger)unsentCount { NSInteger n = 0; for (NSDictionary *r in [self list]) if ([LocalMeta(r)[@"unsent"] isEqual:@YES]) n++; return n; }

#pragma mark - PDF

- (NSString *)pdfName:(NSDictionary *)rec {
    NSDate *w = [NSDate dateWithTimeIntervalSince1970:[CtlNum(rec[@"saved_w"]) doubleValue]];
    NSString *t = SStr(rec[@"title"]) ?: @"Simulazione";
    for (NSString *c in @[@"\\", @"/", @":", @"*", @"?", @"\"", @"<", @">", @"|", @"\n", @"\r", @"\t"]) t = [t stringByReplacingOccurrencesOfString:c withString:@"-"];
    t = Trim(t); while ([t hasSuffix:@"."]) t = [t substringToIndex:t.length - 1];
    if (t.length > 60) t = Trim([t substringToIndex:60]);
    if (!t.length) t = @"Simulazione";
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"yyyy-MM-dd HH.mm"; f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    return [NSString stringWithFormat:@"%@ %@.pdf", [f stringFromDate:w], t];
}
- (NSString *)pdfPath:(NSDictionary *)rec {
    NSString *n = SStr(LocalMeta(rec)[@"pdf"]); if (!n.length) return nil;
    NSString *p = [CtlStoriaPdfDir() stringByAppendingPathComponent:n];
    return [[NSFileManager defaultManager] fileExistsAtPath:p] ? p : nil;
}
// scrive il PDF in secondo piano (priorità bassa); done(percorso o nil) sul main thread
- (void)makePdf:(NSDictionary *)rec done:(void (^)(NSString *))done {
    NSDictionary *r = Clean(rec);
    NSString *old = SStr(LocalMeta(rec)[@"pdf"]);
    NSString *ident = SStr(r[@"id"]) ?: @"";
    NSString *name0 = [self pdfName:r];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        NSString *dir = CtlStoriaPdfDir(), *name = name0, *path = nil;
        NSFileManager *fm = [NSFileManager defaultManager];
        @try {
            if (![name isEqualToString:old] && [fm fileExistsAtPath:[dir stringByAppendingPathComponent:name]])
                name = [NSString stringWithFormat:@"%@ (%@).pdf", [name substringToIndex:name.length - 4], ident.length > 4 ? [ident substringFromIndex:ident.length - 4] : ident];
            NSString *tmp = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@".%@.tmp", name]];
            if (CtlStoriaPdfWrite(r, tmp)) {
                NSString *dst = [dir stringByAppendingPathComponent:name];
                [fm removeItemAtPath:dst error:NULL];
                if ([fm moveItemAtPath:tmp toPath:dst error:NULL]) path = dst;
                if (path && old.length && ![old isEqualToString:name]) [fm removeItemAtPath:[dir stringByAppendingPathComponent:old] error:NULL];
            } else [fm removeItemAtPath:tmp error:NULL];
        } @catch (NSException *x) { SFLog(@"storia: PDF non creato: %@", x); path = nil; }
        dispatch_async(dispatch_get_main_queue(), ^{
            NSDictionary *cur = [self load:ident];
            if (cur && path) [self write:cur unsent:[LocalMeta(cur)[@"unsent"] isEqual:@YES] pdf:path.lastPathComponent];
            if (!path) { self->_status = @"PDF non creato (memoria dell'iPad piena?)"; self->_rev++; }
            if (done) done(path);
        });
    });
}

#pragma mark - Salvataggio, eliminazione, monitor

// salva in locale, manda al monitor (se non arriva resta «da inviare»), poi il PDF. done(record salvato) sul main thread
- (void)save:(NSDictionary *)rec done:(void (^)(NSDictionary *))done {
    [self write:rec unsent:YES pdf:nil];
    SFLog(@"storia: salvata «%@» (%@)", rec[@"title"], rec[@"id"]);
    [self send:rec retry:NO];
    NSString *ident = SStr(rec[@"id"]);
    [self makePdf:rec done:^(NSString *p) { if (done) done([self load:ident] ?: rec); }];
}
// retry = invio rimasto in sospeso (sync al ricollegamento): se arriva lo si dice
- (void)send:(NSDictionary *)rec retry:(BOOL)retry {
    NSString *ident = SStr(rec[@"id"]); if (!ident || [_sending containsObject:ident]) return;
    [_sending addObject:ident];
    CtlModel *m = _m;
    [m api:@"POST" path:@"/api/v1/archive" body:JSONClean(Clean(rec)) done:^(NSInteger st, NSDictionary *b) {
        [self->_sending removeObject:ident];
        if (st == 200 && [b[@"ok"] isEqual:@YES]) {
            NSDictionary *cur = [self load:ident];
            if (cur) [self write:cur unsent:NO pdf:SStr(LocalMeta(cur)[@"pdf"])];
            self->_status = nil;
            if (retry) [m notice:[NSString stringWithFormat:@"Storia Sim: «%@» inviata al monitor", SStr(rec[@"title"]) ?: @"simulazione"]];
        } else {
            self->_status = st == 404 ? @"Il monitor non ha ancora la Storia Sim (aggiorna similFranz Monitor): le simulazioni restano su questo iPad"
                : (st == 0 ? @"Monitor non raggiungibile: le simulazioni «da inviare» partono da sole appena torna raggiungibile"
                           : [@"Monitor: " stringByAppendingString:SStr(b[@"error"]) ?: [NSString stringWithFormat:@"salvataggio non riuscito (%ld)", (long)st]]);
        }
        self->_rev++;
    }];
}

- (NSMutableArray<NSString *> *)pendingDeletes {
    NSMutableArray *o = [NSMutableArray array];
    for (id x in [[NSUserDefaults standardUserDefaults] arrayForKey:kDelKey]) if (SStr(x)) [o addObject:x];
    return o;
}
- (void)setPendingDeletes:(NSArray *)l {
    if (l.count) [[NSUserDefaults standardUserDefaults] setObject:l forKey:kDelKey];
    else [[NSUserDefaults standardUserDefaults] removeObjectForKey:kDelKey];
}
// elimina la copia locale, il PDF e quella sul monitor (se il monitor non risponde, si riprova alla sincronizzazione)
- (void)remove:(NSString *)ident {
    NSDictionary *rec = [self load:ident];
    NSString *p = rec ? [self pdfPath:rec] : nil;
    if (p) [[NSFileManager defaultManager] removeItemAtPath:p error:NULL];
    [[NSFileManager defaultManager] removeItemAtPath:FileOf(ident) error:NULL];
    _cache = nil; _rev++;
    NSMutableArray *pd = [self pendingDeletes]; if (![pd containsObject:ident]) { [pd addObject:ident]; [self setPendingDeletes:pd]; }
    [self sendDeletes];
}
- (void)sendDeletes {
    CtlModel *m = _m;
    for (NSString *ident in [self pendingDeletes]) {
        [m api:@"POST" path:@"/api/v1/archive" body:@{@"delete": ident} done:^(NSInteger st, NSDictionary *b) {
            if (st == 200 || st == 404) { NSMutableArray *pd = [self pendingDeletes]; [pd removeObject:ident]; [self setPendingDeletes:pd]; }
        }];
    }
}

// all'apertura di Storia Sim (e ogni tanto): eliminazioni e invii rimasti in sospeso, poi le simulazioni solo sul monitor
- (void)sync:(BOOL)force {
    CtlModel *m = _m;
    if (_syncing || !m || m.stage != CtlStageReady) return;
    double now = [NSDate date].timeIntervalSince1970;
    if (!force && now - _lastSyncAt < 30) return;
    _syncing = YES; _lastSyncAt = now;
    [self sendDeletes];
    for (NSDictionary *r in [self list]) if ([LocalMeta(r)[@"unsent"] isEqual:@YES]) [self send:r retry:YES];
    for (NSDictionary *r in [self list]) if (![self pdfPath:r]) [self makePdf:r done:nil];       // PDF mancanti
    [m api:@"GET" path:@"/api/v1/archive" body:nil done:^(NSInteger st, NSDictionary *b) {
        self->_syncing = NO;
        if (st == 404) { self->_status = @"Il monitor non ha ancora la Storia Sim (aggiorna similFranz Monitor)"; self->_rev++; return; }
        if (st != 200 || !b) return;
        NSMutableSet *have = [NSMutableSet set]; for (NSDictionary *r in [self list]) if (r[@"id"]) [have addObject:r[@"id"]];
        NSSet *del = [NSSet setWithArray:[self pendingDeletes]];
        for (NSDictionary *it in CtlArr(b[@"items"])) {
            NSString *ident = SStr(CtlDict(it)[@"id"]); if (!ident || [have containsObject:ident] || [del containsObject:ident]) continue;
            NSString *q = [ident stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]] ?: ident;
            [m api:@"GET" path:[@"/api/v1/archive?id=" stringByAppendingString:q] body:nil done:^(NSInteger s2, NSDictionary *b2) {
                NSDictionary *rec = CtlDict(b2[@"item"]);
                if (s2 == 200 && rec && [rec[@"id"] isEqual:ident] && ![self load:ident]) {
                    [self write:rec unsent:NO pdf:nil]; SFLog(@"storia: scaricata dal monitor «%@»", rec[@"title"]);
                    [self makePdf:rec done:nil];
                }
            }];
        }
    }];
}
@end
