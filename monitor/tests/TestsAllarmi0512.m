// 05/12/2026 — profili sonori e di comportamento degli allarmi per layout (SFAlarmProfiles) e modi della guardia della pausa.
// Fonti dei profili: INVENTARIO_porting/ALLARMI_REALISMO.md.
#import "Support.h"
#import "Tests.h"
#import "AlarmManager.h"
#import "SFAlarmProfiles.h"

static int Bursts(const SFTonePattern *m) { return m->n; }
static double Energy(const SFSoundProfile *p, int lvl, double t0, double t1) {
    double e = 0; for (double t = t0; t < t1; t += 1.0 / 22050) { double x = SFProfileAlarmSample(p, lvl, t); e += x * x; } return e;
}

void testAllarmi0512(void) {
    // ---- profilo generico IEC 60601-1-8 ----
    SFSoundProfile g = SFSoundProfileForLayout(@"generic_icu");
    CHECK(Bursts(&g.high) == 10, @"IEC: alta = 10 impulsi (%d)", g.high.n);
    CHECK(Bursts(&g.medium) == 3, @"IEC: media = 3 impulsi (%d)", g.medium.n);
    CHECK(g.low.n >= 1 && g.low.n <= 2 && g.low.period > 15, @"IEC: bassa = 1-2 impulsi, ripetuta oltre 15 s");
    // 3 + 2: lo spazio fra il 3° e il 4° impulso è più lungo di quello fra 1° e 2°; fra 5° e 6° la pausa più lunga
    double g12 = g.high.p[1].t - g.high.p[0].t, g34 = g.high.p[3].t - g.high.p[2].t, g56 = g.high.p[5].t - g.high.p[4].t;
    CHECK(g34 > g12 && g56 > g34, @"IEC: ritmo 3+2 / pausa / 3+2 (%.2f %.2f %.2f)", g12, g34, g56);
    for (int i = 0; i < g.high.n; i++) CHECK(g.high.p[i].f >= 150 && g.high.p[i].f <= 1000, @"IEC: fondamentale 150-1000 Hz (%.0f)", g.high.p[i].f);
    int nh = 0; for (int k = 0; k < 6; k++) if (g.harm[k] > 0) nh++;
    CHECK(nh >= 5, @"IEC: almeno 4 armoniche oltre la fondamentale (%d componenti)", nh);
    CHECK(Energy(&g, 3, 0, 0.15) > 1 && Energy(&g, 3, 3.6, 7.9) < 1e-6, @"IEC: suono nella raffica, silenzio fra le raffiche");
    CHECK(g.pauseSec == 120 && g.pauseBreak == SFPauseBreakLethal, @"ICU: pausa audio 2 min, interrotta da un nuovo allarme letale");
    CHECK(fabs(SFProfileBeepHz(&g, 100, YES) - 880) < 1 && SFProfileBeepHz(&g, 85, YES) < SFProfileBeepHz(&g, 95, YES), @"bip: tono che scende con la SpO2");
    CHECK(SFProfileBeepHz(&g, 85, NO) == g.qrsHz, @"bip: SpO2 non misurabile = tono fisso del QRS");
    SFSoundProfile dae = SFSoundProfileForLayout(@"dae");
    CHECK(!dae.monitorAlarms, @"DAE: nessun allarme fisiologico sonoro");
    CHECK(strcmp(SFSoundProfileForLayout(@"layout_sconosciuto").key, "iec_generico") == 0, @"layout personalizzato: profilo generico");
    // ---- alternanza dei messaggi: solo fra quelli della priorità più alta, il più grave per primo ----
    NSArray *msgs = @[@"FIBRILLAZIONE VENTRICOLARE", @"APNEA", @"SpO2 < 90"];
    NSDictionary *lv = @{@"FIBRILLAZIONE VENTRICOLARE": @3, @"APNEA": @3, @"SpO2 < 90": @2};
    NSString *a = SFProfileCycledMessage(&g, msgs, lv, 0.5), *b = SFProfileCycledMessage(&g, msgs, lv, g.cycleSec + 0.5), *c = SFProfileCycledMessage(&g, msgs, lv, 2 * g.cycleSec + 0.5);
    CHECK([a hasPrefix:@"FIBRILLAZIONE"] && [b hasPrefix:@"APNEA"] && [c hasPrefix:@"FIBRILLAZIONE"] && [a hasSuffix:@"(+2)"], @"alternanza: %@ / %@ / %@", a, b, c);
    // ---- guardia della pausa: modi ----
    {
        SimulationState *s = NewState(); Tick(s, 2);
        Cmd(s, @"set_spo2", @80, NULL); Tick(s, 30);
        SLAlarmPauseGuard *none = [SLAlarmPauseGuard new]; none.breakMode = SFPauseBreakNone;
        SLAlarmPauseGuard *any = [SLAlarmPauseGuard new]; any.breakMode = SFPauseBreakNewAny;
        [none update:YES r:[AlarmManager evaluate:[s snapshot]]]; [any update:YES r:[AlarmManager evaluate:[s snapshot]]];
        Cmd(s, @"set_heart_rate", @35, NULL); Tick(s, 20);
        SLAlarmResult *r = [AlarmManager evaluate:[s snapshot]];
        CHECK([r.messages componentsJoinedByString:@","].length > 0, @"pausa: allarme FC presente");
        CHECK([any update:YES r:r], @"pausa (nuovo qualsiasi): un nuovo allarme FC la interrompe (%@)", r.messages);
        RhythmNow(s, @"vf", NULL); Tick(s, 1);
        CHECK(![none update:YES r:[AlarmManager evaluate:[s snapshot]]], @"pausa («allarmi in pausa»): nemmeno la FV la interrompe");
    }
}
