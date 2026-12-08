// Test SOLO iPad (nessun equivalente nei core-tests Android) — back-port 04/12/2026
// testUpdates: spostato qui dal vecchio tests/run-tests.m (aggiornamenti .deb senza computer, SFUpdate).
// testSensoriDaSpento: i sensori si collegano/scollegano anche a monitor spento (comando diretto e via API).
// testLiveApi: GET /api/v1/live/... (Sala, SALA_IPAD.md §4): senza liveHandler 404; controller che comanda 200, un altro 423.
// testApiIpad: /thumbs/<id>.png con whitelist, campo "tablet" delle risposte di stato.
#import "Support.h"
#include <zlib.h>
#import "SFUpdate.h"
#import "APIController.h"
#import "LocalHTTPServer.h"

// --- aggiornamenti senza computer: pacchetto del monitor installato, quelli dei controller conservati e serviti a pezzi ---
static NSData *TGzip(NSData *d) {
    z_stream z; memset(&z, 0, sizeof z); deflateInit2(&z, 9, Z_DEFLATED, 16 + MAX_WBITS, 8, Z_DEFAULT_STRATEGY);
    NSMutableData *o = [NSMutableData dataWithLength:d.length + 1024];
    z.next_in = (Bytef *)d.bytes; z.avail_in = (uInt)d.length; z.next_out = o.mutableBytes; z.avail_out = (uInt)o.length;
    deflate(&z, Z_FINISH); o.length = z.total_out; deflateEnd(&z); return o;
}
static NSData *TDebEd(NSString *pkg, NSString *ver, NSUInteger padding, NSString *edition);
static NSData *TDeb(NSString *pkg, NSString *ver, NSUInteger padding) { return TDebEd(pkg, ver, padding, nil); }
static NSData *TDebEd(NSString *pkg, NSString *ver, NSUInteger padding, NSString *edition) {
    NSData *c = [[NSString stringWithFormat:@"Package: %@\nVersion: %@\nArchitecture: iphoneos-arm\n%@", pkg, ver,
                  edition ? [NSString stringWithFormat:@"X-SimilFranz-Edizione: %@\n", edition] : @""] dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *tar = [NSMutableData dataWithLength:512];
    char *h = tar.mutableBytes; strcpy(h, "./control"); strcpy(h + 100, "0000644"); snprintf(h + 124, 12, "%011lo", (unsigned long)c.length); h[156] = '0';
    [tar appendData:c]; tar.length = 512 + (c.length + 511) / 512 * 512 + 1024;
    NSData *gz = TGzip(tar); NSMutableData *pad = [NSMutableData dataWithLength:padding];
    for (NSUInteger i = 0; i < padding; i++) ((uint8_t *)pad.mutableBytes)[i] = (uint8_t)(i * 7);
    NSMutableData *deb = [[@"!<arch>\n" dataUsingEncoding:NSASCIIStringEncoding] mutableCopy];
    for (NSArray *m in @[@[@"debian-binary", [@"2.0\n" dataUsingEncoding:NSASCIIStringEncoding]], @[@"control.tar.gz", gz], @[@"data.tar.gz", pad]]) {
        NSData *d = m[1];
        [deb appendData:[[NSString stringWithFormat:@"%-16s%-12d%-6d%-6d%-8s%-10lu`\n", [m[0] UTF8String], 0, 0, 0, "100644", (unsigned long)d.length] dataUsingEncoding:NSASCIIStringEncoding]];
        [deb appendData:d]; if (d.length % 2) [deb appendBytes:"\n" length:1];
    }
    return deb;
}
void testUpdates(void) {
    SimulationState *s = NewState();
    APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}];
    api.clock = ^NSTimeInterval { return gNow; };
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"sf-test-pacchetti"];
    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    CHECK(([api handle:Req(@"GET", @"/api/v1/update", @"482913", nil)].status == 404), @"aggiornamenti: senza cartella non disponibili");
    api.packagesDir = dir; api.appVersion = @"0.13.0"; api.updateRepo = @"utente/repo";
    __block NSData *installed = nil;
    api.installHandler = ^NSString *(NSData *deb, NSString **err) { installed = deb; return [SFUpdate inspectDeb:deb allowed:@[@"it.simulafranz.monitor"] error:err][@"Version"]; };
    CHECK(([api handle:Req(@"GET", @"/api/v1/update", nil, nil)].status == 401), @"aggiornamenti: senza PIN -> 401");
    SLHTTPResponse *r = [api handle:Req(@"GET", @"/api/v1/update", @"482913", nil)];
    CHECK((r.status == 200 && [J(r)[@"version"] isEqualToString:@"0.13.0"] && [J(r)[@"repo"] isEqualToString:@"utente/repo"] && [J(r)[@"packages"] count] == 0), @"aggiornamenti: GET versione, repository, nessun pacchetto conservato");
    SLHTTPRequest *up = Req(@"POST", @"/api/v1/update", @"482913", nil); up.body = TDeb(@"it.simulafranz.monitor", @"0.13.1", 10);
    r = [api handle:up];
    CHECK((r.status == 202 && installed && [J(r)[@"to"] isEqualToString:@"0.13.1"]), @"aggiornamenti: il pacchetto del monitor si installa (202)");
    installed = nil; up.body = TDeb(@"it.simulafranz.pocket", @"0.2.0", 70000);
    r = [api handle:up];
    CHECK((r.status == 200 && !installed && [J(r)[@"stored"] isEqualToString:@"0.2.0"]), @"aggiornamenti: il pacchetto del Pocket resta sul monitor");
    r = [api handle:Req(@"GET", @"/api/v1/update", @"482913", nil)];
    CHECK(([J(r)[@"packages"][@"it.simulafranz.pocket"] isEqualToString:@"0.2.0"]), @"aggiornamenti: il monitor dichiara il pacchetto conservato");
    up.body = TDeb(@"it.simulafranz.saturimetro", @"9.9", 10);
    CHECK(([api handle:up].status == 400), @"aggiornamenti: pacchetto estraneo rifiutato");
    up.body = [@"boh" dataUsingEncoding:NSUTF8StringEncoding];
    CHECK(([api handle:up].status == 400), @"aggiornamenti: file qualsiasi rifiutato");
    // un controller ricompone il pacchetto a pezzi (come farà via collegamento diretto)
    NSMutableData *joined = [NSMutableData data]; long long off = 0, size = -1; int pieces = 0;
    while (size < 0 || off < size) {
        SLHTTPRequest *cq = Req(@"GET", @"/api/v1/update/chunk", @"482913", nil); cq.query = [NSString stringWithFormat:@"pkg=it.simulafranz.pocket&offset=%lld", off];
        NSDictionary *j = J([api handle:cq]);
        if (![j[@"ok"] boolValue]) break;
        NSData *d = [[NSData alloc] initWithBase64EncodedString:j[@"data"] options:0];
        [joined appendData:d]; off += d.length; size = [j[@"size"] longLongValue]; pieces++;
        if (!d.length || pieces > 100) break;
    }
    CHECK(([joined isEqualToData:TDeb(@"it.simulafranz.pocket", @"0.2.0", 70000)] && pieces >= 3), @"aggiornamenti: pacchetto ricomposto identico da %d pezzi", pieces);
    SLHTTPRequest *cq = Req(@"GET", @"/api/v1/update/chunk", @"482913", nil); cq.query = @"pkg=it.simulafranz.monitor&offset=0";
    CHECK(([api handle:cq].status == 400), @"aggiornamenti: il pacchetto del monitor non si distribuisce a pezzi");
    cq.query = @"pkg=it.simulafranz.controller&offset=0";
    CHECK(([api handle:cq].status == 404), @"aggiornamenti: pacchetto non conservato -> 404");
    // edizione privata (layout aggiuntivi): il pacchetto pubblico del monitor è rifiutato, quello privato e i controller passano
    api.edition = @"privata"; installed = nil;
    r = [api handle:Req(@"GET", @"/api/v1/update", @"482913", nil)];
    CHECK(([J(r)[@"edition"] isEqualToString:@"privata"]), @"aggiornamenti: il monitor dichiara l'edizione privata");
    up.body = TDebEd(@"it.simulafranz.monitor", @"0.15.0", 10, @"pubblica");
    CHECK(([api handle:up].status == 409 && !installed), @"edizione privata: pacchetto PUBBLICO del monitor rifiutato (i layout restano)");
    up.body = TDeb(@"it.simulafranz.monitor", @"0.15.0", 10);
    CHECK(([api handle:up].status == 409 && !installed), @"edizione privata: pacchetto del monitor senza edizione rifiutato");
    up.body = TDebEd(@"it.simulafranz.monitor", @"0.15.0", 10, @"privata");
    CHECK(([api handle:up].status == 202 && installed), @"edizione privata: pacchetto privato del monitor installato");
    up.body = TDebEd(@"it.simulafranz.controller", @"0.4.0", 10, @"pubblica");
    CHECK(([api handle:up].status == 200), @"edizione privata: il controller pubblico si conserva come sempre");
    api.edition = @"pubblica"; installed = nil;
    up.body = TDebEd(@"it.simulafranz.monitor", @"0.15.1", 10, @"pubblica");
    CHECK(([api handle:up].status == 202 && installed), @"edizione pubblica: pacchetto pubblico installato");
}


void testSensoriDaSpento(void) {
    // diretto sullo stato
    SimulationState *s = NewStateRaw(); s.devicePowered = NO; Cmd(s, @"defib_mode", @"off", NULL);
    for (NSString *k in [SimulationState supportedSensors]) {
        NSString *prop = [k stringByAppendingString:@"Connected"]; NSString *e = nil;
        BOOL ok = Cmd(s, @"set_sensor", (@{@"sensor": k, @"connected": @YES}), &e);
        CHECK(ok && [[[s snapshot] valueForKey:prop] boolValue] && EQ([s stateDictionary][@"sensors"][k], @YES), @"spento: %@ collegato (%@)", k, e);
        ok = Cmd(s, @"set_sensor", (@{@"sensor": k, @"connected": @NO}), &e);
        CHECK(ok && ![[[s snapshot] valueForKey:prop] boolValue] && EQ([s stateDictionary][@"sensors"][k], @NO), @"spento: %@ scollegato (%@)", k, e);
    }
    CHECK(!s.devicePowered, @"spento: i sensori non accendono il monitor");
    // via API, monitor spento
    SimulationState *t = NewStateRaw(); t.devicePowered = NO; Cmd(t, @"defib_mode", @"off", NULL);
    APIController *api = [[APIController alloc] initWithState:t pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}]; api.clock = ^NSTimeInterval { return gNow; };
    for (NSString *k in [SimulationState supportedSensors]) {
        NSString *prop = [k stringByAppendingString:@"Connected"];
        for (NSNumber *on in @[@YES, @NO]) {
            NSString *body = [NSString stringWithFormat:@"{\"command\":\"set_sensor\",\"value\":{\"sensor\":\"%@\",\"connected\":%@}}", k, on.boolValue ? @"true" : @"false"];
            SLHTTPResponse *r = [api handle:CReq(@"POST", @"/api/v1/command", body, @"ctlA", @"Ctl A", nil)];
            CHECK(r.status == 200 && [[[t snapshot] valueForKey:prop] boolValue] == on.boolValue && EQ([t stateDictionary][@"sensors"][k], on),
                  @"API, spento: %@ %@ (%ld %@)", k, on, (long)r.status, J(r)[@"error"]);
        }
    }
}

void testLiveApi(void) {
    SimulationState *s = NewState();
    APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}]; api.clock = ^NSTimeInterval { return gNow; };
    CHECK([api handle:CReq(@"GET", @"/api/v1/live/video", nil, @"ctlA", @"Ctl A", nil)].status == 404, @"live: senza liveHandler 404");
    __block NSString *gotKind = nil, *gotQuery = nil; __block BOOL gotAllowed = NO;
    api.liveHandler = ^SLHTTPResponse *(NSString *kind, NSString *query, BOOL (^allowed)(void)) {
        gotKind = kind; gotQuery = query; gotAllowed = allowed();
        return [SLHTTPResponse status:200 json:@{@"ok": @YES, @"kind": kind}];
    };
    // ctlA prende il comando con un comando qualsiasi
    CHECK([api handle:CReq(@"POST", @"/api/v1/command", @"{\"command\":\"set_heart_rate\",\"value\":90}", @"ctlA", @"Ctl A", nil)].status == 200, @"live: ctlA comanda");
    SLHTTPRequest *q = CReq(@"GET", @"/api/v1/live/video", nil, @"ctlA", @"Ctl A", nil); q.query = @"w=320";
    SLHTTPResponse *r = [api handle:q];
    CHECK(r.status == 200 && EQ(gotKind, @"video") && EQ(gotQuery, @"w=320") && gotAllowed, @"live: controller che comanda 200 (%ld, %@, %@, %d)", (long)r.status, gotKind, gotQuery, gotAllowed);
    gotKind = nil;
    r = [api handle:CReq(@"GET", @"/api/v1/live/audio", nil, @"ctlB", @"Ctl B", nil)];
    CHECK(r.status == 423 && gotKind == nil, @"live: altro controller 423 senza chiamare il gestore (%ld)", (long)r.status);
    CHECK([api handle:Req(@"GET", @"/api/v1/live/status", nil, nil)].status == 401, @"live: senza PIN 401");
    CHECK([api handle:CReq(@"POST", @"/api/v1/live/video", nil, @"ctlA", @"Ctl A", nil)].status == 405, @"live: POST 405");
}

void testApiIpad(void) {
    SimulationState *s = NewState();
    NSData *png = [@"PNGDATA" dataUsingEncoding:NSUTF8StringEncoding];
    APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{@"thumbs/extrah.png": png, @"index.html": png}];
    api.clock = ^NSTimeInterval { return gNow; };
    SLHTTPResponse *r = [api handle:Req(@"GET", @"/thumbs/extrah.png", nil, nil)];
    CHECK(r.status == 200 && [r.body isEqualToData:png] && HASSTR(r.contentType, @"image/png"), @"thumbs: miniatura servita (%ld)", (long)r.status);
    CHECK([api handle:Req(@"GET", @"/thumbs/dae.png", nil, nil)].status == 404, @"thumbs: non caricata 404");
    for (NSString *p in @[@"/thumbs/../index.html.png", @"/thumbs/Extrah.png", @"/thumbs/.png", @"/thumbs/a%2Fb.png", @"/thumbs/index.html"])
        CHECK([api handle:Req(@"GET", p, nil, nil)].status == 404, @"thumbs: %@ fuori whitelist 404", p);
    CHECK([api handle:Req(@"POST", @"/thumbs/extrah.png", nil, nil)].status == 405, @"thumbs: POST 405");
    // campo "tablet": null senza provider, il dizionario con il provider, null se il provider lancia
    r = [api handle:CReq(@"GET", @"/api/v1/state", nil, @"ctlA", @"Ctl A", nil)];
    CHECK(r.status == 200 && HAS(J(r), @"tablet") && G(J(r), @"tablet") == nil, @"tablet: null senza provider (%@)", J(r)[@"tablet"]);
    api.tabletInfo = ^NSDictionary *{ return @{@"battery": @64, @"charging": @YES, @"volume": @40}; };
    r = [api handle:CReq(@"GET", @"/api/v1/state", nil, @"ctlA", @"Ctl A", nil)];
    CHECK(INTV(G(J(r)[@"tablet"], @"battery")) == 64 && EQ(G(J(r)[@"tablet"], @"charging"), @YES), @"tablet: stato del tablet nella risposta (%@)", J(r)[@"tablet"]);
    api.tabletInfo = ^NSDictionary *{ @throw [NSException exceptionWithName:@"x" reason:@"prova" userInfo:nil]; };
    r = [api handle:CReq(@"GET", @"/api/v1/state", nil, @"ctlA", @"Ctl A", nil)];
    CHECK(r.status == 200 && G(J(r), @"tablet") == nil, @"tablet: provider che lancia = null, la risposta resta 200");
}

// --- 05/12/2026 aggiornamento con un clic da GitHub (SFNetUpdate): manifest, canale, versioni, edizioni, spazio, pezzi ---
#import "SFNetUpdate.h"
static NSDictionary *TEntry(NSString *pkg, NSString *ver, NSData *deb) {
    return @{@"package": pkg, @"version": ver, @"file": [NSString stringWithFormat:@"%@_%@_iphoneos-arm.deb", pkg, ver],
             @"sha256": [SFNetUpdate sha256Hex:deb], @"size": @(deb.length), @"min_ios": @"9.0", @"notes": @"Correzioni."};
}
static NSData *TJson(id o) { return [NSJSONSerialization dataWithJSONObject:o options:0 error:NULL]; }
void testNetUpdate(void) {
    NSString *e = nil, *why = nil;
    CHECK(([[SFNetUpdate sha256Hex:[@"abc" dataUsingEncoding:NSUTF8StringEncoding]] isEqualToString:@"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"]), @"SHA-256 di abc");
    // indirizzi: solo HTTPS verso GitHub
    CHECK([SFNetUpdate allowedURL:[NSURL URLWithString:@"https://api.github.com/repos/a/b/releases/latest"]], @"api.github.com ammesso");
    CHECK([SFNetUpdate allowedURL:[NSURL URLWithString:@"https://release-assets.githubusercontent.com/x"]], @"githubusercontent ammesso");
    CHECK(![SFNetUpdate allowedURL:[NSURL URLWithString:@"http://api.github.com/x"]], @"HTTP rifiutato");
    CHECK(![SFNetUpdate allowedURL:[NSURL URLWithString:@"https://github.com.evil.example/x"]], @"host simile rifiutato");
    CHECK(![SFNetUpdate allowedURL:[NSURL URLWithString:@"https://evilgithubusercontent.com/x"]], @"suffisso senza punto rifiutato");
    CHECK(![SFNetUpdate allowedURL:[NSURL URLWithString:@"https://api.github.com:8443/x"]], @"porta strana rifiutata");
    CHECK(![SFNetUpdate isTestBuild] && [[SFNetUpdate apiBase] isEqualToString:@"https://api.github.com"], @"build normale: nessun server di prova");
    // canale: la pubblica non manda MAI la chiave, la privata la esige
    NSMutableURLRequest *r = [SFNetUpdate latestRequestForRepo:@"Utente/similfranz-monitor" edition:@"pubblica" token:@"ghp_abcdefghijklmnopqrstuvwxyz0123456789" error:&e];
    CHECK((r && [r.URL.absoluteString isEqualToString:@"https://api.github.com/repos/Utente/similfranz-monitor/releases/latest"] && ![r valueForHTTPHeaderField:@"Authorization"]), @"pubblica: senza chiave (%@)", e);
    r = [SFNetUpdate latestRequestForRepo:@"Utente/similfranz-privata" edition:@"privata" token:nil error:&e];
    CHECK((!r && [e containsString:@"chiave"]), @"privata senza chiave: errore leggibile");
    r = [SFNetUpdate latestRequestForRepo:@"Utente/similfranz-privata" edition:@"privata" token:@" github_pat_ABCDEFGHIJKLMNOPQRSTUV_123 \n" error:&e];
    CHECK(([[r valueForHTTPHeaderField:@"Authorization"] isEqualToString:@"token github_pat_ABCDEFGHIJKLMNOPQRSTUV_123"]), @"privata: chiave nell'intestazione");
    CHECK(![SFNetUpdate latestRequestForRepo:@"Utente/x" edition:@"privata" token:@"chiave con spazi'" error:&e], @"chiave con caratteri strani rifiutata");
    CHECK(![SFNetUpdate latestRequestForRepo:@"../../x" edition:@"pubblica" token:nil error:&e], @"repository non valida");
    CHECK(![SFNetUpdate latestRequestForRepo:@"a/b" edition:@"altra" token:nil error:&e], @"edizione sconosciuta");
    // manifest
    NSData *mon = TDebEd(@"it.simulafranz.monitor", @"0.16.0", 3000, @"pubblica"), *ctl = TDeb(@"it.simulafranz.controller", @"0.5.0", 2000);
    NSMutableDictionary *man = [@{@"schema": @1, @"edition": @"pubblica", @"release": @"0.16.0",
        @"apps": @{@"monitor": TEntry(@"it.simulafranz.monitor", @"0.16.0", mon), @"controller": TEntry(@"it.simulafranz.controller", @"0.5.0", ctl)}} mutableCopy];
    NSDictionary *m = [SFNetUpdate parseManifest:TJson(man) error:&e];
    CHECK(m != nil, @"manifest valido letto (%@)", e);
    NSMutableDictionary *bad = [man mutableCopy]; bad[@"schema"] = @2;
    CHECK(![SFNetUpdate parseManifest:TJson(bad) error:&e], @"schema futuro rifiutato");
    NSMutableDictionary *ba = [man[@"apps"][@"monitor"] mutableCopy]; ba[@"sha256"] = @"xyz";
    bad = [man mutableCopy]; bad[@"apps"] = @{@"monitor": ba};
    CHECK(![SFNetUpdate parseManifest:TJson(bad) error:&e], @"SHA-256 malformato rifiutato");
    ba = [man[@"apps"][@"monitor"] mutableCopy]; ba[@"url"] = @"http://esempio.it/x.deb"; bad[@"apps"] = @{@"monitor": ba};
    CHECK(![SFNetUpdate parseManifest:TJson(bad) error:&e], @"URL non HTTPS/GitHub rifiutato");
    ba = [man[@"apps"][@"monitor"] mutableCopy]; ba[@"package"] = @"it.simulafranz.controller"; bad[@"apps"] = @{@"monitor": ba};
    CHECK(![SFNetUpdate parseManifest:TJson(bad) error:&e], @"pacchetto scambiato rifiutato");
    ba = [man[@"apps"][@"monitor"] mutableCopy]; ba[@"file"] = @"../../etc/x.deb"; bad[@"apps"] = @{@"monitor": ba};
    CHECK(![SFNetUpdate parseManifest:TJson(bad) error:&e], @"nome di file con percorso rifiutato");
    CHECK(![SFNetUpdate parseManifest:[@"[1,2]" dataUsingEncoding:NSUTF8StringEncoding] error:&e], @"JSON non oggetto rifiutato");
    // offerta: versione più nuova, stessa edizione, iOS sufficiente
    CHECK([SFNetUpdate offerIn:m app:@"monitor" edition:@"pubblica" installed:@"0.15.0" ios:@"9.3.5" reason:&why] != nil, @"0.16.0 > 0.15.0: proposta");
    CHECK((![SFNetUpdate offerIn:m app:@"monitor" edition:@"pubblica" installed:@"0.16.0" ios:@"9.3.5" reason:&why] && [why containsString:@"già"]), @"versione uguale: niente");
    CHECK(![SFNetUpdate offerIn:m app:@"monitor" edition:@"pubblica" installed:@"0.16.1" ios:@"9.3.5" reason:&why], @"versione più vecchia: niente");
    CHECK(![SFNetUpdate offerIn:m app:@"monitor" edition:@"pubblica" installed:@"0.15.10" ios:@"9.3.5" reason:&why] == NO, @"0.16.0 > 0.15.10 (confronto numerico)");
    CHECK((![SFNetUpdate offerIn:m app:@"monitor" edition:@"privata" installed:@"0.15.0" ios:@"9.3.5" reason:&why] && [why containsString:@"edizione"]), @"edizione sbagliata: niente");
    CHECK(![SFNetUpdate offerIn:m app:@"pocket" edition:@"pubblica" installed:@"0.1.0" ios:@"9.3.5" reason:&why], @"app non pubblicata: niente");
    CHECK((![SFNetUpdate offerIn:m app:@"monitor" edition:@"pubblica" installed:@"0.15.0" ios:@"8.4" reason:&why] && [why containsString:@"iOS"]), @"iOS troppo vecchio: niente");
    // pacchetto scaricato
    NSDictionary *em = m[@"apps"][@"monitor"];
    CHECK([SFNetUpdate checkDeb:mon entry:em edition:@"pubblica" installed:@"0.15.0"] == nil, @"pacchetto giusto accettato");
    NSMutableData *alt = [mon mutableCopy]; ((uint8_t *)alt.mutableBytes)[alt.length - 5] ^= 1;
    CHECK([[SFNetUpdate checkDeb:alt entry:em edition:@"pubblica" installed:@"0.15.0"] containsString:@"SHA-256"], @"hash sbagliato: rifiutato");
    CHECK([SFNetUpdate checkDeb:[mon subdataWithRange:NSMakeRange(0, 100)] entry:em edition:@"pubblica" installed:@"0.15.0"] != nil, @"pacchetto troncato: rifiutato");
    CHECK([[SFNetUpdate checkDeb:mon entry:em edition:@"pubblica" installed:@"0.16.0"] containsString:@"più nuovo"], @"versione uguale nel pacchetto: rifiutato");
    NSData *monPriv = TDebEd(@"it.simulafranz.monitor", @"0.16.0", 3000, @"privata");
    CHECK([[SFNetUpdate checkDeb:monPriv entry:TEntry(@"it.simulafranz.monitor", @"0.16.0", monPriv) edition:@"pubblica" installed:@"0.15.0"] containsString:@"edizione"], @"monitor privato su pubblica: rifiutato");
    CHECK([[SFNetUpdate checkDeb:mon entry:em edition:@"privata" installed:@"0.15.0"] containsString:@"edizione"], @"monitor pubblico su privata: rifiutato");
    CHECK([SFNetUpdate checkDeb:ctl entry:m[@"apps"][@"controller"] edition:@"privata" installed:@"0.4.0"] == nil, @"controller (senza edizione) accettato in entrambe");
    NSData *ver2 = TDebEd(@"it.simulafranz.monitor", @"0.17.0", 3000, @"pubblica");
    CHECK([SFNetUpdate checkDeb:ver2 entry:TEntry(@"it.simulafranz.monitor", @"0.16.0", ver2) edition:@"pubblica" installed:@"0.15.0"] != nil, @"versione nel pacchetto diversa dall'annuncio: rifiutato");
    // spazio
    long long MB = 1024 * 1024;
    CHECK([SFNetUpdate spaceProblemForDebSize:5 * MB freeRoot:490 * MB freeVar:9000 * MB] == nil, @"monitor (490 MB su /): spazio sufficiente");
    CHECK([SFNetUpdate spaceProblemForDebSize:5 * MB freeRoot:20 * MB freeVar:9000 * MB] != nil, @"/ quasi pieno: rifiutato");
    CHECK([SFNetUpdate spaceProblemForDebSize:5 * MB freeRoot:490 * MB freeVar:10 * MB] != nil, @"/var pieno: rifiutato");
    // controllo automatico: una volta al giorno, mai durante uno scenario
    NSDate *now = [NSDate date];
    CHECK([SFNetUpdate shouldAutoCheckLast:nil now:now scenarioRunning:NO], @"mai controllato: sì");
    CHECK(![SFNetUpdate shouldAutoCheckLast:nil now:now scenarioRunning:YES], @"scenario avviato: no");
    CHECK(![SFNetUpdate shouldAutoCheckLast:[now dateByAddingTimeInterval:-60] now:now scenarioRunning:NO] ||
          ![[NSCalendar currentCalendar] isDate:[now dateByAddingTimeInterval:-60] inSameDayAsDate:now], @"un minuto fa: no");
    CHECK([SFNetUpdate shouldAutoCheckLast:[now dateByAddingTimeInterval:-86400 * 1.5] now:now scenarioRunning:NO], @"ieri: sì");

    // monitor: pacchetto portato a pezzi da un controller (POST /api/v1/update/upload), scenario avviato = rimandato
    SimulationState *s = NewState();
    APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}];
    api.clock = ^NSTimeInterval { return gNow; };
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"sf-test-pacchetti-net"];
    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    api.packagesDir = dir; api.appVersion = @"0.15.0"; api.edition = @"pubblica";
    __block NSData *installed = nil;
    api.installHandler = ^NSString *(NSData *deb, NSString **err) { installed = deb; return [SFUpdate inspectDeb:deb allowed:@[@"it.simulafranz.monitor"] error:err][@"Version"]; };
    NSData *big = TDebEd(@"it.simulafranz.monitor", @"0.16.0", 100000, @"pubblica");
    NSString *sha = [SFNetUpdate sha256Hex:big];
    SLHTTPResponse *(^send)(NSData *, NSString *, long long, NSUInteger, NSString *) = ^SLHTTPResponse *(NSData *deb, NSString *pkg, long long off, NSUInteger len, NSString *h) {
        NSDictionary *b = @{@"package": pkg, @"size": @(deb.length), @"sha256": h, @"offset": @(off),
                            @"data": [[deb subdataWithRange:NSMakeRange((NSUInteger)off, len)] base64EncodedStringWithOptions:0]};
        SLHTTPRequest *q = Req(@"POST", @"/api/v1/update/upload", @"482913", nil); q.body = TJson(b); return [api handle:q];
    };
    SLHTTPResponse *resp = nil; long long off = 0;
    Cmd(s, @"start_scenario", nil, NULL);
    resp = send(big, @"it.simulafranz.monitor", 0, 32768, sha);
    CHECK((resp.status == 409 && !installed), @"scenario avviato: aggiornamento del monitor rimandato (%ld)", (long)resp.status);
    SLHTTPRequest *whole = Req(@"POST", @"/api/v1/update", @"482913", nil); whole.body = big;
    CHECK(([api handle:whole].status == 409 && !installed), @"scenario avviato: anche dalla regia web rimandato");
    Cmd(s, @"end_scenario", nil, NULL);
    while (off < (long long)big.length) {
        NSUInteger len = (NSUInteger)MIN(32768, (long long)big.length - off);
        resp = send(big, @"it.simulafranz.monitor", off, len, sha); off += len;
        if (resp.status != 200) break;
    }
    CHECK((resp.status == 202 && [installed isEqualToData:big]), @"pezzi ricomposti: monitor installato (%ld)", (long)resp.status);
    installed = nil;
    resp = send(big, @"it.simulafranz.monitor", 32768, 1000, sha);
    CHECK((resp.status == 409 && [J(resp)[@"expected"] longLongValue] == 0), @"pezzo fuori ordine: 409 con expected");
    off = 0; NSString *wrong = [@"" stringByPaddingToLength:64 withString:@"0" startingAtIndex:0];
    while (off < (long long)big.length) { NSUInteger len = (NSUInteger)MIN(32768, (long long)big.length - off); resp = send(big, @"it.simulafranz.monitor", off, len, wrong); off += len; if (resp.status != 200) break; }
    CHECK((resp.status == 400 && !installed), @"hash sbagliato all'arrivo: niente installazione");
    NSData *priv = TDebEd(@"it.simulafranz.monitor", @"0.16.0", 100, @"privata");
    resp = send(priv, @"it.simulafranz.monitor", 0, priv.length, [SFNetUpdate sha256Hex:priv]);
    CHECK((resp.status == 409 && !installed), @"monitor pubblico: pacchetto privato rifiutato");
    NSData *pk = TDeb(@"it.simulafranz.pocket", @"0.4.0", 50);
    resp = send(pk, @"it.simulafranz.pocket", 0, pk.length, [SFNetUpdate sha256Hex:pk]);
    CHECK((resp.status == 200 && [[api storedPackages][@"it.simulafranz.pocket"] isEqualToString:@"0.4.0"]), @"Pocket portato dal controller: conservato sul monitor");
    SLHTTPResponse *g = [api handle:Req(@"GET", @"/api/v1/update", @"482913", nil)];
    CHECK(([J(g)[@"upload"] isEqual:@YES] && [J(g)[@"scenario_running"] isEqual:@NO]), @"GET update: upload e scenario_running");
}
