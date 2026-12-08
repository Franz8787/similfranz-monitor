// similFranz Monitor — 05/12 metronomo del docente: rate_cpm misurato dal docente arriva al modello e ai feedback RCP;
// cpr_feedback dice se il layout ha un feedback proprio; cpr_rate_display (indicatore generico) vale fino al cambio di layout.
#import "Support.h"

void testMetronomo0512(void) {
    SimulationState *s = NewState(); RhythmNow(s, @"vf", NULL); Tick(s, 3);
    Cmd(s, @"set_cpr", @YES, NULL);
    Cmd(s, @"set_cpr_quality", @{@"rate_cpm": @96}, NULL); Tick(s, 1);
    NSDictionary *d = [s stateDictionary];
    CHECK(INTV(d[@"cpr_rate_cpm"]) == 96 && EQ(d[@"cpr_rate_quality"], @"slow"), @"rate_cpm 96: %@ %@", d[@"cpr_rate_cpm"], d[@"cpr_rate_quality"]);
    CHECK([s snapshot].cprCompressionRate == 96.0, @"snapshot: frequenza vera per le viste (%.0f)", [s snapshot].cprCompressionRate);
    CHECK(EQ(d[@"cpr_rate_display"], @NO), @"indicatore generico spento di base");
    // feedback del layout
    Cmd(s, @"set_layout", @"generic_icu", NULL); Tick(s, 0.5);
    CHECK([[s stateDictionary][@"cpr_feedback"] isEqual:[NSNull null]], @"ICU: nessun feedback RCP");
    Cmd(s, @"set_layout", @"dae", NULL); Tick(s, 0.5);
    CHECK([[s stateDictionary][@"cpr_feedback"] isKindOfClass:[NSString class]], @"DAE: feedback RCP presente");
    // indicatore generico: acceso col comando, spento cambiando layout
    Cmd(s, @"set_layout", @"extrah", NULL); Tick(s, 0.5);
    Cmd(s, @"set_cpr_quality", @{@"rate_cpm": @112, @"rate_display": @YES}, NULL); Tick(s, 0.5);
    d = [s stateDictionary];
    CHECK(EQ(d[@"cpr_rate_display"], @YES) && INTV(d[@"cpr_rate_cpm"]) == 112 && [s snapshot].cprRateDisplay, @"rate_display acceso");
    Cmd(s, @"set_cpr_quality", @{@"rate_cpm": @118}, NULL); Tick(s, 0.5);
    CHECK(EQ([s stateDictionary][@"cpr_rate_display"], @YES), @"un invio senza rate_display non lo spegne");
    Cmd(s, @"set_layout", @"generic_icu", NULL); Tick(s, 0.5);
    CHECK(EQ([s stateDictionary][@"cpr_rate_display"], @NO), @"cambio di layout: indicatore spento");
    NSString *err = nil; Cmd(s, @"set_cpr_quality", @{@"rate_display": @"forse"}, &err);
    CHECK(err != nil, @"rate_display non booleano rifiutato");
}
