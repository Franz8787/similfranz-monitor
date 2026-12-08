// Portato da core-tests/.../TestsStoria2211.kt (cuore Android) — back-port 04/12/2026
// ANDROID (storia sim 22/11): test dell'archivio «Storia Sim» (SFArchive) e dell'API /api/v1/archive (STORIA_SIM.md).
#import "Support.h"
#import "SFArchive.h"
#import "APIController.h"

static NSString *Rec(NSString *rid, long long savedW, NSString *title, NSString *extra) {
    NSString *lay = @"dae";
    return F(@"{\"id\":\"%@\",\"v\":1,\"saved_w\":%lld,\"date_text\":\"22/11/2026 09:30\",\"title\":\"%@\",\"source\":\"controller\","
             "\"saved_by\":\"similFranz Controller 3F2A\",\"layout\":\"%@\",\"duration_s\":754,"
             "\"team\":[{\"name\":\"Mario\",\"role\":\"Team leader\",\"achieved\":\"ok\",\"reinforce\":\"\"},{\"name\":\"Anna\",\"role\":\"Compressioni\"}],"
             "\"summary\":{},\"cpr\":null,\"end\":{\"t\":754,\"w\":1795339990},\"entries\":[]%@}",
             rid, savedW, title ?: @"Arresto in ambulanza", lay, extra ?: @"");
}
static NSString *Rep(NSString *c, NSUInteger n) { return [@"" stringByPaddingToLength:n withString:c startingAtIndex:0]; }
static BOOL Exists(NSString *p) { BOOL dir = NO; return [[NSFileManager defaultManager] fileExistsAtPath:p isDirectory:&dir] && !dir; }
static SLHTTPRequest *Q(SLHTTPRequest *r, NSString *q) { r.query = q; return r; }

void testStoria2211(void) {
    // --- SFArchive su file ---
    NSString *dir = TempDir(@"sf-storia-test");
    SFArchive *a = [[SFArchive alloc] initWithDir:dir];
    CHECK([a items].count == 0, @"archivio: vuoto all'inizio");
    CHECK([a save:SCJ(Rec(@"20261122-093012-a1b2", 1795340000, nil, nil))].error == nil, @"archivio: salvataggio");
    CHECK(Exists([dir stringByAppendingPathComponent:@"archivio/20261122-093012-a1b2.json"]), @"archivio: un file per record in archivio/");
    BOOL tmp = NO; for (NSString *n in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:[dir stringByAppendingPathComponent:@"archivio"] error:NULL]) if ([n hasSuffix:@".tmp"]) tmp = YES;
    CHECK(!tmp, @"archivio: nessun file temporaneo rimasto");
    CHECK([a save:SCJ(Rec(@"20261122-100000-c3d4", 1795342000, @"Secondo", nil))].error == nil, @"archivio: secondo record");
    NSArray *it0 = [a items];
    CHECK(it0.count == 2 && EQ(it0[0][@"id"], @"20261122-100000-c3d4"), @"archivio: più recenti prima");
    CHECK(INTV(it0[1][@"team_n"]) == 2 && LONGV(it0[1][@"duration_s"]) == 754 && EQ(it0[1][@"source"], @"controller")
          && EQ(it0[1][@"date_text"], @"22/11/2026 09:30") && EQ(it0[1][@"saved_by"], @"similFranz Controller 3F2A"), @"archivio: riassunto completo");
    CHECK(COUNT(it0[0]) == 8, @"archivio: riassunto con 8 campi");
    // stesso id = sostituisce
    CHECK([a save:SCJ(Rec(@"20261122-093012-a1b2", 1795340000, @"Rinominato", nil))].error == nil, @"archivio: sostituzione");
    CHECK([a count] == 2 && EQ([a item:@"20261122-093012-a1b2"][@"title"], @"Rinominato"), @"archivio: stesso id sostituisce");
    // persistenza: un'altra istanza rilegge i file
    a = [[SFArchive alloc] initWithDir:dir];
    CHECK([a count] == 2 && EQ([a item:@"20261122-093012-a1b2"][@"title"], @"Rinominato"), @"archivio: riletto dai file");
    CHECK(COUNT([a item:@"20261122-093012-a1b2"][@"team"]) == 2, @"archivio: record completo");
    // id non validi
    CHECK([a save:SCJ(Rec(@"../evil", 1, nil, nil))].error != nil, @"archivio: id con / rifiutato");
    CHECK([a save:SCJ(Rec(@"a_b", 1, nil, nil))].error != nil, @"archivio: id con _ rifiutato");
    CHECK([a save:SCJ(Rec(Rep(@"x", 65), 1, nil, nil))].error != nil, @"archivio: id oltre 64 rifiutato");
    CHECK([a save:SCJ(Rec(Rep(@"x", 64), 1, nil, nil))].error == nil, @"archivio: id di 64 accettato");
    CHECK([a save:SCJ(@"{\"title\":\"senza id\"}")].error != nil, @"archivio: senza id rifiutato");
    CHECK([a item:@"../registro"] == nil, @"archivio: lettura con id non valido = null");
    CHECK([a delete:Rep(@"x", 64)] && ![a delete:Rep(@"x", 64)], @"archivio: cancellazione");
    CHECK(!Exists([dir stringByAppendingPathComponent:F(@"archivio/%@.json", Rep(@"x", 64))]), @"archivio: file tolto");
    // tetto: oltre max si toglie il più vecchio (mai quello appena salvato)
    NSString *d2 = TempDir(@"sf-storia-max");
    SFArchive *b = [[SFArchive alloc] initWithDir:d2]; b.max = 3;
    for (int i = 1; i <= 3; i++) [b save:SCJ(Rec(F(@"r%d", i), 1000 + i, nil, nil))];
    [b save:SCJ(Rec(@"r4", 2000, nil, nil))];
    CHECK([b count] == 3 && [b item:@"r1"] == nil && [b item:@"r4"] != nil, @"archivio: tetto, tolto il più vecchio");
    CHECK(!Exists([d2 stringByAppendingPathComponent:@"archivio/r1.json"]), @"archivio: tetto, file del più vecchio tolto");
    [b save:SCJ(Rec(@"r0", 10, nil, nil))];       // più vecchio di tutti ma appena salvato: resta
    CHECK([b count] == 3 && [b item:@"r0"] != nil && [b item:@"r2"] == nil, @"archivio: tetto, il record appena salvato resta");
    CHECK(kArchiveMax == 500, @"archivio: massimo 500 record");

    // --- API /api/v1/archive ---
    SimulationState *s = NewState();
    APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}];
    api.clock = ^NSTimeInterval { return gNow; };
    CHECK([api handle:CReq(@"GET", @"/api/v1/archive", nil, @"ctl-A", @"Ctl%20A", nil)].status == 404, @"API archivio: assente senza archivio");
    api.archive = [[SFArchive alloc] initWithDir:TempDir(@"sf-storia-api")];
    CHECK([api handle:Req(@"GET", @"/api/v1/archive", nil, nil)].status == 401, @"API archivio: senza PIN 401");
    CHECK([api handle:Req(@"POST", @"/api/v1/archive", @"000000", Rec(@"abc", 1, nil, nil))].status == 401, @"API archivio: PIN errato 401");
    CHECK([api handle:CReq(@"PUT", @"/api/v1/archive", nil, @"ctl-A", @"Ctl%20A", nil)].status == 405, @"API archivio: metodo 405");
    SLHTTPResponse *r = [api handle:CReq(@"POST", @"/api/v1/archive", Rec(@"20261122-093012-a1b2", 1795340000, nil, nil), @"ctl-A", @"Ctl%20A", nil)];
    CHECK(r.status == 200 && EQ(J(r)[@"ok"], @YES) && EQ(J(r)[@"id"], @"20261122-093012-a1b2"), @"API archivio: salva -> {ok,id} %@", [[NSString alloc] initWithData:r.body encoding:NSUTF8StringEncoding]);
    // salvare non richiede il comando: un secondo controller (non comanda) può salvare
    [api handle:CReq(@"POST", @"/api/v1/control", @"{\"action\":\"take\"}", @"web-B", @"Web%20B", nil)];
    r = [api handle:CReq(@"POST", @"/api/v1/archive", Rec(@"20261122-100000-c3d4", 1795342000, @"Secondo", nil), @"ctl-A", @"Ctl%20A", nil)];
    CHECK(r.status == 200, @"API archivio: salva anche chi non comanda");
    // seguace (saturimetro): non scrive, legge sì
    SLHTTPRequest *ox = Req(@"POST", @"/api/v1/archive", @"482913", Rec(@"oxi", 5, nil, nil)); HDR(ox, @"x-simulafranz-device", @"oximeter");
    CHECK([api handle:ox].status == 403, @"API archivio: seguace non scrive");
    r = [api handle:CReq(@"GET", @"/api/v1/archive", nil, @"ctl-A", @"Ctl%20A", nil)];
    id items = J(r)[@"items"];
    CHECK(r.status == 200 && EQ(J(r)[@"ok"], @YES) && COUNT(items) == 2 && EQ(G(AT(items, 0), @"id"), @"20261122-100000-c3d4"), @"API archivio: elenco, più recenti prima");
    CHECK(INTV(G(AT(items, 0), @"team_n")) == 2 && EQ(G(AT(items, 0), @"title"), @"Secondo") && HAS(AT(items, 0), @"saved_w") && !HAS(AT(items, 0), @"entries"), @"API archivio: elenco con i riassunti");
    r = [api handle:Q(CReq(@"GET", @"/api/v1/archive", nil, @"ctl-A", @"Ctl%20A", nil), @"id=20261122-093012-a1b2")];
    id item = J(r)[@"item"];
    CHECK(r.status == 200 && EQ(G(item, @"title"), @"Arresto in ambulanza") && COUNT(G(item, @"team")) == 2 && HAS(item, @"entries"), @"API archivio: record completo");
    r = [api handle:Q(CReq(@"GET", @"/api/v1/archive", nil, @"ctl-A", @"Ctl%20A", nil), @"id=nonc-e")];
    CHECK(r.status == 404 && EQ(J(r)[@"ok"], @NO), @"API archivio: 404 se non c'è");
    r = [api handle:Q(CReq(@"GET", @"/api/v1/archive", nil, @"ctl-A", @"Ctl%20A", nil), @"id=..%2Fregistro")];
    CHECK(r.status == 400, @"API archivio: id non valido in lettura 400");
    CHECK([api handle:CReq(@"POST", @"/api/v1/archive", Rec(@"bad/id", 1, nil, nil), @"ctl-A", @"Ctl%20A", nil)].status == 400, @"API archivio: id non valido 400");
    CHECK([api handle:CReq(@"POST", @"/api/v1/archive", @"[1,2]", @"ctl-A", @"Ctl%20A", nil)].status == 400, @"API archivio: corpo non oggetto 400");
    CHECK([api handle:CReq(@"POST", @"/api/v1/archive", @"{\"delete\":\"a/b\"}", @"ctl-A", @"Ctl%20A", nil)].status == 400, @"API archivio: cancellazione con id non valido 400");
    // corpo oltre 2 MB
    NSString *big = Rec(@"big", 1, nil, [NSString stringWithFormat:@",\"pad\":\"%@\"", Rep(@"x", (NSUInteger)kArchiveMaxBytes)]);
    CHECK([api handle:CReq(@"POST", @"/api/v1/archive", big, @"ctl-A", @"Ctl%20A", nil)].status == 413, @"API archivio: oltre 2 MB 413");
    // cancellazione (anche ripetuta)
    r = [api handle:CReq(@"POST", @"/api/v1/archive", @"{\"delete\":\"20261122-093012-a1b2\"}", @"ctl-A", @"Ctl%20A", nil)];
    CHECK(r.status == 200 && EQ(J(r)[@"ok"], @YES) && COUNT(J(r)) == 1, @"API archivio: cancellazione -> {ok:true}");
    CHECK([api handle:CReq(@"POST", @"/api/v1/archive", @"{\"delete\":\"20261122-093012-a1b2\"}", @"ctl-A", @"Ctl%20A", nil)].status == 200, @"API archivio: cancellazione ripetuta va bene");
    CHECK(COUNT(J([api handle:CReq(@"GET", @"/api/v1/archive", nil, @"ctl-A", @"Ctl%20A", nil)])[@"items"]) == 1, @"API archivio: resta un record");
}
