// Portato da core-tests/.../TestsExtraH2511.kt (cuore Android) — back-port 04/12/2026
// similFranz Monitor — test generici del layout extraH (25/11): pacing in demand senza elettrodi ECG e analisi del
// semiautomatico con il paziente in movimento. Valgono anche per l'edizione pubblica: nessun layout personalizzato.
#import "Support.h"

void testExtraH2511(void) {
    // ---- volume di sistema del tablet comandato dalla regia (25/11): ignoto finché il monitor non lo legge, poi comando e sequenza
    {
        SimulationState *s = NewState();
        CHECK([s snapshot].tabletVolume == -1 && [s snapshot].tabletVolumeSeq == 0, @"volume del tablet: ignoto all'avvio");
        [s reportTabletVolume:40];
        CHECK([s snapshot].tabletVolume == 40 && [s snapshot].tabletVolumeSeq == 0, @"volume del tablet: quello letto dal monitor, senza comando");
        Cmd(s, @"set_tablet_volume", @73, NULL);
        CHECK([s snapshot].tabletVolume == 73 && [s snapshot].tabletVolumeSeq == 1, @"set_tablet_volume: valore e sequenza del comando");
    }
    // ---- pacing su extraH senza elettrodi ECG: il demand non può «sentire» il paziente, quindi stimola a frequenza
    //      fissa e lo dice; con gli elettrodi torna in demand e un ritmo proprio più veloce lo inibisce
    {
        SimulationState *s = NewState(); Cmd(s, @"set_layout", @"extrah", NULL); RhythmNow(s, @"sinus", NULL); Cmd(s, @"set_heart_rate", @90, NULL);
        Sensor(s, @"ecg", YES); Sensor(s, @"pads", YES); Cmd(s, @"defib_mode", @"pacer", NULL);
        Cmd(s, @"defib_pacer", (@{@"rate": @70, @"output_ma": @90, @"demand": @YES, @"running": @YES}), NULL); Tick(s, 2);
        CHECK([s snapshot].defib.paceRunning && ![s snapshot].defib.paceActive && ![s snapshot].defib.paceLeadsOff,
              @"extraH: demand con elettrodi, FC propria 90 > 70 ppm: pacing inibito");
        Sensor(s, @"ecg", NO); Tick(s, 2);
        SLDefibInfo *d = [s snapshot].defib;
        CHECK(d.paceRunning && d.paceLeadsOff && d.paceActive && HASSTR(d.message, @"NON-DEMAND"),
              @"extraH: demand senza elettrodi ECG: stimola a frequenza fissa e lo segnala (%@)", d.message);
        Sensor(s, @"ecg", YES); Tick(s, 2);
        d = [s snapshot].defib;
        CHECK(d.paceRunning && !d.paceLeadsOff && !d.paceActive, @"extraH: elettrodi ricollegati: di nuovo demand, inibito (%@)", d.message);
    }
    // ---- semiautomatico su extraH con il paziente in movimento: l'analisi aspetta, non carica; a movimento finito riparte
    {
        SimulationState *s = NewState(); Cmd(s, @"set_layout", @"extrah", NULL); RhythmNow(s, @"vf", NULL); Cmd(s, @"defib_mode", @"aed", NULL); Sensor(s, @"pads", YES);
        Cmd(s, @"vehicle_motion", @YES, NULL); Tick(s, 40);
        SLDefibInfo *d = [s snapshot].defib;
        CHECK(d.aedPhase == SLAedAnalyzing && d.charge == SLChargeNone && HASSTR(d.message, @"MOVIMENTO") && HASSTR(d.voicePrompt, @"Fermare il movimento"),
              @"extraH: movimento durante l'analisi: analisi in attesa, nessuna carica (%@)", d.message);
        Cmd(s, @"vehicle_motion", @NO, NULL); Tick(s, 9);
        d = [s snapshot].defib;
        CHECK(d.aedPhase == SLAedCharging || d.aedPhase == SLAedReady, @"extraH: movimento finito: l'analisi riparte e arriva alla carica (%@)", d.message);
    }
}
