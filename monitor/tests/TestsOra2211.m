// Portato da core-tests/.../TestsOra2211.kt (cuore Android) — back-port 04/12/2026
// ANDROID (ora 22/11): test dell'ora di sistema sincronizzata con il controller (set_wall_clock, wall_clock_synced):
// scarto rispetto all'orologio del tablet usato per gli eventi del defibrillatore, la misura NIBP, il registro della sessione
// e «Fine scenario · ore …»; salvato nella ripresa dopo un crash. Senza il comando tutto come prima (ora del tablet).
#import "Support.h"
#import "SFWallClock.h"
#import "SFSessionLog.h"

static NSString *HMS(int64_t ms) {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; f.dateFormat = @"HH:mm:ss";
    return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:ms / 1000.0]];
}
static NSString *LastEventTime(SimulationState *s) {
    id ev = G([s stateDictionary][@"defib"], @"events");
    return [ev isKindOfClass:[NSArray class]] ? STR(G([ev lastObject], @"time")) : nil;
}
static id RT(id o) { return [NSJSONSerialization JSONObjectWithData:[NSJSONSerialization dataWithJSONObject:o options:0 error:NULL] options:0 error:NULL]; }

void testOra2211(void) {
    const int64_t tablet = 1763800000000LL;                   // orologio del tablet fermo (iniettato)
    SFWallClockSystemBlock oldSys = [SFWallClock system];
    [SFWallClock setSystem:^int64_t { return tablet; }];
    @try {
        // --- di serie: non sincronizzato, ora del tablet ---
        SimulationState *s = NewState();
        CHECK(EQ([s stateDictionary][@"wall_clock_synced"], @NO) && ![s snapshot].wallClockSynced, @"di serie: ora non sincronizzata");
        CHECK([s wallNowMs] == tablet, @"di serie: ora del tablet");
        Cmd(s, @"vehicle_motion", @YES, NULL);
        CHECK(EQ(LastEventTime(s), HMS(tablet)), @"di serie: evento con l'ora del tablet (%@)", LastEventTime(s));

        // --- errori ---
        NSString *e = nil;
        CHECK(!Cmd(s, @"set_wall_clock", @"12:00", &e) && HASSTR(e, @"set_wall_clock: value must be epoch milliseconds"), @"stringa rifiutata");
        CHECK(!Cmd(s, @"set_wall_clock", @YES, &e), @"booleano rifiutato");
        CHECK(!Cmd(s, @"set_wall_clock", @(NAN), &e), @"NaN rifiutato");
        CHECK(!Cmd(s, @"set_wall_clock", @1000LL, &e), @"secondi o valori fuori intervallo rifiutati");
        CHECK(!Cmd(s, @"set_wall_clock", nil, &e), @"valore mancante rifiutato");
        CHECK(![s snapshot].wallClockSynced, @"dopo gli errori: ancora non sincronizzata");

        // --- sincronizzazione: ora del controller 1 h 2 min 3 s avanti ---
        const int64_t ctl = tablet + 3723000LL;
        CHECK(Cmd(s, @"set_wall_clock", @(ctl), NULL), @"set_wall_clock con un Long");
        CHECK(EQ([s stateDictionary][@"wall_clock_synced"], @YES) && [s snapshot].wallClockSynced, @"wall_clock_synced vero");
        CHECK([s wallNowMs] == ctl && [SFWallClock nowMs] == ctl && [SFWallClock synced], @"ora sincronizzata nel cuore e nello specchio comune");
        Cmd(s, @"vehicle_motion", @NO, NULL);
        CHECK(EQ(LastEventTime(s), HMS(ctl)), @"evento del defibrillatore con l'ora del controller (%@ invece di %@)", LastEventTime(s), HMS(ctl));
        CHECK(Cmd(s, @"set_wall_clock", @((double)ctl + 0.4), NULL), @"set_wall_clock con un Double (JSON)");
        CHECK([s wallNowMs] == ctl, @"Double arrotondato al ms");
        // NIBP: orario della misura
        RunNibp(s);
        int64_t mAt = (int64_t)llround([[s snapshot].nibpMeasuredAt timeIntervalSince1970] * 1000.0);
        CHECK(mAt == ctl, @"NIBP: misura con l'ora del controller (%lld)", mAt);

        // --- il reset dello scenario non la toglie ---
        Reset(s);
        CHECK([s snapshot].wallClockSynced && [s wallNowMs] == ctl, @"reset_scenario: resta sincronizzata");

        // --- registro della sessione e fine scenario ---
        SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s]; Cmd(s, @"start_scenario", nil, NULL); [lg observe];
        [lg add:@"note" text:@"prova ora" tag:nil by:nil];
        NSDictionary *ent = nil; for (NSDictionary *x in [lg entriesSince:0]) if (EQ(x[@"text"], @"prova ora")) ent = x;
        CHECK(ent != nil && LONGV(ent[@"w"]) == ctl / 1000, @"registro: voce con l'ora del controller (%@)", ent[@"w"]);
        CHECK(LONGV([[lg sessions] lastObject][@"w"]) <= ctl / 1000, @"registro: sessione con un'ora valida");
        Cmd(s, @"end_scenario", nil, NULL); [lg noteCommand:@{@"command": @"end_scenario"} by:nil]; [lg observe];
        NSDictionary *fin = nil; for (NSDictionary *x in [lg entriesSince:0]) if (HASSTR(x[@"text"], @"Fine scenario")) fin = x;
        CHECK(fin != nil && HASSTR(fin[@"text"], [@"ore " stringByAppendingString:HMS(ctl)]), @"fine scenario: «ore %@» (%@)", HMS(ctl), fin[@"text"]);
        CHECK(HASSTR([lg plainText], HMS(ctl)), @"registro in testo: ora del controller");

        // --- l'orologio del tablet avanza: l'ora sincronizzata avanza con lui ---
        [SFWallClock setSystem:^int64_t { return tablet + 10000LL; }];
        CHECK([s wallNowMs] == ctl + 10000LL && [SFWallClock nowMs] == ctl + 10000LL, @"lo scarto resta: l'ora avanza con il tablet");

        // --- ripresa dopo un crash ---
        NSDictionary *saved = [s exportState];
        NSDictionary *wc = [saved[@"wall_clock"] isKindOfClass:[NSDictionary class]] ? saved[@"wall_clock"] : nil;
        CHECK(wc != nil && EQ(wc[@"synced"], @YES) && LONGV(wc[@"offset_ms"]) == 3723000LL, @"exportState: scarto salvato");
        [SFWallClock apply:0 isSynced:NO];
        SimulationState *r = NewStateRaw();
        CHECK(![r snapshot].wallClockSynced, @"stato nuovo: non sincronizzato");
        CHECK([r restoreState:RT(saved) error:NULL], @"ripristino riuscito");
        CHECK([r snapshot].wallClockSynced && [r wallNowMs] == ctl + 10000LL && [SFWallClock synced] && [SFWallClock nowMs] == ctl + 10000LL,
              @"ripristino: ora sincronizzata come prima del crash");
        // salvataggio senza sincronizzazione: il ripristino non la inventa
        NSDictionary *plain = [NewState() exportState];
        SimulationState *r2 = NewStateRaw();
        CHECK([r2 restoreState:RT(plain) error:NULL] && ![r2 snapshot].wallClockSynced && [r2 wallNowMs] == tablet + 10000LL,
              @"ripristino di uno stato non sincronizzato: ora del tablet");
        // valore non valido nel file: ignorato
        NSMutableDictionary *bad = [plain mutableCopy]; bad[@"wall_clock"] = @{@"synced": @YES, @"offset_ms": @"x"};
        SimulationState *r3 = NewStateRaw();
        CHECK([r3 restoreState:bad error:NULL] && ![r3 snapshot].wallClockSynced, @"ripristino: scarto non valido ignorato");
    } @finally {
        [SFWallClock setSystem:oldSys];
        [SFWallClock apply:0 isSynced:NO];                // gli altri test usano l'ora del tablet
    }
}
