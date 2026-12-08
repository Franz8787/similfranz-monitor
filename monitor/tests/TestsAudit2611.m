// Portato da core-tests/.../TestsAudit2611.kt (cuore Android) — back-port 04/12/2026
// ANDROID (audit 26/11): test dei fix dell'audit pre-release.
// RETE-R04 (POST /api/v1/pair solo dal collegamento Wi-Fi Direct): non portato — sull'iPad non c'è associazione rapida né Wi-Fi Direct.
#import "Support.h"
#import "APIController.h"
#import "LocalHTTPServer.h"
#import "SFScenarioStore.h"
#import "WaveformEngine.h"

void testAudit2611(void) {
    // --- RETE-R04: non portato (vedi sopra) ---

    // --- RETE-R07: esito di un comando chiesto per id (GET /api/v1/command?id=…) ---
    {
        SimulationState *s = NewState();
        APIController *api = [[APIController alloc] initWithState:s pinProvider:^NSString *{ return @"482913"; } staticFiles:@{}]; api.clock = ^NSTimeInterval { return gNow; };
        SLHTTPResponse *(^post)(NSString *) = ^SLHTTPResponse *(NSString *cid) {
            SLHTTPRequest *r = CReq(@"POST", @"/api/v1/command", @"{\"command\":\"set_heart_rate\",\"value\":97}", @"ctlA", @"Ctl A", nil);
            NSMutableDictionary *h = [r.headers mutableCopy] ?: [NSMutableDictionary dictionary]; h[@"x-simulafranz-cmd-id"] = cid; r.headers = h;
            return [api handle:r];
        };
        NSDictionary *(^ask)(NSString *, NSString *) = ^NSDictionary *(NSString *cid, NSString *ctl) {
            SLHTTPRequest *r = CReq(@"GET", @"/api/v1/command", nil, ctl, @"Ctl", nil); r.query = [@"id=" stringByAppendingString:cid];
            return J([api handle:r]);
        };
        CHECK(EQ(ask(@"x-1", @"ctlA")[@"done"], @NO), @"comando mai arrivato: done falso");
        CHECK(post(@"x-1").status == 200 && [s snapshot].heartRate == 97, @"comando eseguito");
        CHECK(EQ(ask(@"x-1", @"ctlA")[@"done"], @YES), @"dopo l'esecuzione: done vero");
        CHECK(EQ(ask(@"x-1", @"ctlB")[@"done"], @NO), @"un altro controller con lo stesso id: done falso (chiave per controller)");
        Cmd(s, @"set_heart_rate", @60, NULL);
        CHECK(post(@"x-1").status == 200 && [s snapshot].heartRate == 60, @"ripetizione con lo stesso id: non rieseguito");
        SLHTTPRequest *g = Req(@"GET", @"/api/v1/command", nil, nil); g.query = @"id=x-1";
        CHECK([api handle:g].status == 401, @"senza PIN: 401");
        SLHTTPRequest *g2 = CReq(@"GET", @"/api/v1/command", nil, @"ctlA", @"Ctl A", nil); g2.query = @"";
        CHECK([api handle:g2].status == 405, @"senza id: 405 come prima");
        for (int k = 1; k <= 300; k++) post([NSString stringWithFormat:@"y-%d", k]);
        CHECK(EQ(ask(@"y-1", @"ctlA")[@"done"], @YES), @"ricordati più di 64 comandi (512)");
    }

    // --- BUG-A6: diastolica < sistolica anche nella validazione delle fasi (salvataggio scenari) ---
    {
        SimulationState *s = NewState();
        NSString *(^tr)(NSDictionary *) = ^NSString *(NSDictionary *p) { NSString *e = nil; return [s validateTransition:@{@"params": p} error:&e] ? nil : (e ?: @"?"); };
        CHECK(HASSTR(tr(@{@"systolic_mmhg": @60, @"diastolic_mmhg": @80}), @"diastolic must be lower"), @"coppia invertita rifiutata in validazione");
        CHECK(tr(@{@"systolic_mmhg": @80, @"diastolic_mmhg": @80}) != nil, @"coppia uguale rifiutata");
        CHECK(tr(@{@"systolic_mmhg": @120, @"diastolic_mmhg": @70}) == nil, @"coppia giusta accettata");
        CHECK(tr(@{@"diastolic_mmhg": @130}) == nil, @"solo la diastolica: accettata (si controlla quando si applica)");
        CHECK(tr(@{@"systolic_mmhg": @50}) == nil, @"solo la sistolica: accettata");
        NSString *d = TempDir(@"sf_audit2611_scen"); [[NSFileManager defaultManager] createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:NULL];
        SFScenarioStore *st = [[SFScenarioStore alloc] initWithPath:d state:s];
        NSDictionary *bad = @{@"name": @"Prova A6", @"phases": @[@{@"name": @"fase", @"duration_s": @10, @"params": @{@"systolic_mmhg": @60, @"diastolic_mmhg": @80}}]};
        NSString *err = nil; NSDictionary *r = [st save:bad error:&err];
        CHECK(r == nil && HASSTR(err, @"diastolic must be lower"), @"SFScenarioStore: scenario con la coppia invertita non salvato (%@)", err);
        NSDictionary *good = @{@"name": @"Prova A6 ok", @"phases": @[@{@"name": @"fase", @"duration_s": @10, @"params": @{@"systolic_mmhg": @120, @"diastolic_mmhg": @80}}]};
        err = nil; [st save:good error:&err];
        CHECK(err == nil, @"SFScenarioStore: coppia giusta salvata (%@)", err);
    }

    // --- BUG-B2: perdita del polso sul pleth: niente taglio verticale, ultima onda finita, poi zero ---
    {
        SimulationState *s = NewState(); Cmd(s, @"set_heart_rate", @75, NULL);
        WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:3]; [e updateWithSnapshot:[s snapshot]];
        double t = 0.0, dt = 1.0 / 120;
        while (t < 15.0) { [e ecgAt:t lead:SLLeadII]; [e plethAt:t]; t += dt; }
        NSString *err = nil;
        CHECK(Apply(s, (@{@"command": @"set_rhythm", @"value": @"vf", @"onset": @"immediate"}), &err), @"FV immediata (%@)", err);
        SLSnapshot *sn = [s snapshot];
        CHECK(!sn.pulsePresent, @"FV: senza polso");
        double prev = [e plethAt:t - dt]; [e updateWithSnapshot:sn];
        double maxStep = 0.0, peakAfter = 0.0, tl = t;
        while (t < tl + 4.0) { [e ecgAt:t lead:SLLeadII]; double v = [e plethAt:t]; maxStep = MAX(maxStep, fabs(v - prev)); if (t < tl + 1.0) peakAfter = MAX(peakAfter, v); prev = v; t += dt; }
        CHECK(maxStep < 0.1, @"pleth alla perdita del polso: nessun salto (passo massimo %.3f)", maxStep);
        CHECK(peakAfter > 0.05, @"pleth: l'onda in corso continua dopo la perdita (massimo %.3f)", peakAfter);
        CHECK([e plethAt:t] < 0.01, @"pleth: a zero dopo 4 s (%.3f)", [e plethAt:t]);
    }

    // --- BUG-A7: FC molto bassa → alta: il QRS successivo arriva alla nuova FC, non un vecchio RR dopo ---
    {
        SimulationState *s = NewState(); Cmd(s, @"set_heart_rate", @10, NULL);
        WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:7]; [e updateWithSnapshot:[s snapshot]];
        double t = 0.0;
        while (t < 20.0) { [e ecgAt:t lead:SLLeadII]; t += 0.004; }
        double r0 = [e lastBeatAtOrBefore:20.0];
        while ([e lastBeatAtOrBefore:t] <= r0 && t < 40.0) { [e ecgAt:t lead:SLLeadII]; t += 0.004; }
        double r = [e lastBeatAtOrBefore:t];
        while (t < r + 0.5) { [e ecgAt:t lead:SLLeadII]; t += 0.004; }
        Cmd(s, @"set_heart_rate", @80, NULL); [e updateWithSnapshot:[s snapshot]];
        NSMutableArray<NSNumber *> *qs = [NSMutableArray array]; double last = r;
        while (t < r + 8.0 && qs.count < 4) { [e ecgAt:t lead:SLLeadII]; double b = [e lastBeatAtOrBefore:t]; if (b > last + 0.05) { [qs addObject:@(b)]; last = b; } t += 0.004; }
        CHECK(r > 0 && qs.count > 0 && qs[0].doubleValue - r < 1.5, @"FC 10 → 80: primo QRS dopo %.2f s (prima fino a 6 s)", qs.count ? qs[0].doubleValue - r : -1.0);
        BOOL ok = qs.count >= 4; NSMutableString *rr = [NSMutableString string];
        for (NSUInteger i = 1; i < qs.count; i++) { double d = qs[i].doubleValue - qs[i - 1].doubleValue; [rr appendFormat:@"%.2f ", d]; if (fabs(d - 0.75) >= 0.15) ok = NO; }
        CHECK(ok, @"poi RR della nuova FC (%@)", rr);
        // FC che scende: nessun anticipo (si allunga normalmente al battito dopo)
        Cmd(s, @"set_heart_rate", @40, NULL); [e updateWithSnapshot:[s snapshot]];
        NSMutableArray<NSNumber *> *q2 = [NSMutableArray array]; last = [e lastBeatAtOrBefore:t];
        while (q2.count < 3 && t < r + 30) { [e ecgAt:t lead:SLLeadII]; double b = [e lastBeatAtOrBefore:t]; if (b > last + 0.05) { [q2 addObject:@(b)]; last = b; } t += 0.004; }
        CHECK(q2.count == 3 && fabs(q2[2].doubleValue - q2[1].doubleValue - 1.5) < 0.25, @"FC 80 → 40: RR 1,5 s (%@)", q2);
    }

    // --- RETE-R05: archivio, registro e trend con un lucchetto loro (non fermano comandi e stato) ---
    CHECK(SLUsesDiskLock(@"/api/v1/archive") && SLUsesDiskLock(@"/api/v1/log") && SLUsesDiskLock(@"/api/v1/trend"), @"archive/log/trend: lucchetto del disco");
    CHECK(!SLUsesDiskLock(@"/api/v1/command") && !SLUsesDiskLock(@"/api/v1/state") && !SLUsesDiskLock(@"/api/v1/scenarios") && !SLUsesDiskLock(@"/api/v1/control") && !SLUsesDiskLock(@"/api/v1/pair"),
          @"command/state/scenarios/control/pair: lucchetto comune");
}
