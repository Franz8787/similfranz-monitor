// similFranz Monitor — malfunzionamenti simulati (porting di SFDeviceFaults.kt + SLDeviceFaultScreen).
#import "SFDeviceFaults.h"
#import "SimulationState.h"
#import "SoundEngine.h"
#import "SFCompat.h"
#import "SFLog.h"

@implementation SFFaultBeeper { NSTimeInterval _nextAt; }
- (void)tick:(NSTimeInterval)now snapshot:(SLSnapshot *)s sound:(SoundEngine *)sound {
    NSInteger iv = SFInt(s, @"faultBeepIntervalS", 0);
    if (iv <= 0 || !s.simulationRunning || SFBool(s, @"scenarioEnded", NO)) { _nextAt = 0; return; }
    if (_nextAt == 0) { _nextAt = now + 1.5; return; }          // il primo poco dopo lo spegnimento / l'attivazione
    if (now >= _nextAt) {
        BOOL dbl = SFBool(s, @"faultBeepDouble", NO);
        [sound faultChirp];
        SFLog(@"bip da spento (malfunzionamento simulato)%@, ogni %ld s", dbl ? @", doppio" : @"", (long)iv);
        if (dbl) { __weak SoundEngine *ws = sound; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.22 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [ws faultChirp]; }); }
        _nextAt = now + iv;
    }
}
@end

NSString *SFDeviceFaultScreen(NSString *layout, NSString *key) { return SLDeviceFaultScreen(layout, key) ?: @""; }   // testi del cuore

NSSet<NSString *> *SFFaultScreenTexts(NSString *layout) {
    NSMutableSet *s = [NSMutableSet set];
    for (NSString *k in @[@"svc", @"battery_low", @"battery_replace", @"battery_replaced", @"no_shock_battery", @"no_shock_internal",
                          @"pads_expired", @"pads_damaged", @"maintenance", @"shock_stuck", @"memory"]) [s addObject:SFDeviceFaultScreen(layout, k)];
    [s addObject:@"PIASTRE DANNEGGIATE — SHOCK NON EROGATO"];
    return s;
}
