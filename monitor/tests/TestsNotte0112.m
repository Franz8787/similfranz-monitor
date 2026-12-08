// Portato da core-tests/.../TestsNotte0112.kt (cuore Android) — back-port 04/12/2026
// ANDROID (notte 01/12): bug trovati percorrendo i flussi di simulazione sui due tablet.
#import "Support.h"
#import "SFSessionLog.h"

static SimulationState *Started(void) { SimulationState *s = NewState(); Cmd(s, @"start_scenario", nil, NULL); s.devicePowered = YES; return s; }

void testNotte0112(void) {
    // riepilogo del debriefing: l'energia della scarica è quella EROGATA, anche se subito dopo l'energia selezionata cambia
    // (nel DAE il dispositivo passa da solo all'energia successiva: il riepilogo diceva «300 J» per una scarica da 200 J)
    {
        SimulationState *s = Started(); SFSessionLog *lg = [[SFSessionLog alloc] initWithPath:nil state:s]; [lg observe];
        Cmd(s, @"defib_mode", @"manual", NULL); Sensor(s, @"pads", YES); RhythmNow(s, @"vf", NULL); [lg observe];
        Cmd(s, @"defib_energy", @200, NULL); Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5);
        Cmd(s, @"defib_shock", nil, NULL); Cmd(s, @"defib_energy", @300, NULL); [lg observe];
        NSArray *sh = [lg summary][@"shocks"];
        CHECK(sh.count == 1 && INTV(G(sh[0], @"energy_j")) == 200, @"riepilogo: scarica da 200 J anche con 300 J selezionati dopo (%@)", sh);
    }
}
