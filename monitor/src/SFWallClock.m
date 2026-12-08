// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-state/src/main/kotlin/it/simulafranz/core/SFWallClock.kt (cuore Android) — back-port 04/12/2026
#import "SFWallClock.h"

static SFWallClockSystemBlock gSystem = nil;
static volatile int64_t gOffsetMs = 0;
static volatile BOOL gSynced = NO;

@implementation SFWallClock
+ (SFWallClockSystemBlock)system {
    @synchronized(self) {
        if (!gSystem) gSystem = ^int64_t { return (int64_t)([[NSDate date] timeIntervalSince1970] * 1000.0); };
        return gSystem;
    }
}
+ (void)setSystem:(SFWallClockSystemBlock)system { @synchronized(self) { gSystem = [system copy]; } }
+ (int64_t)systemMs { return [self system](); }
+ (int64_t)offsetMs { return gOffsetMs; }
+ (BOOL)synced { return gSynced; }
+ (int64_t)nowMs { return [self systemMs] + gOffsetMs; }
+ (NSDate *)now { return [NSDate dateWithTimeIntervalSince1970:(double)[self nowMs] / 1000.0]; }
+ (void)apply:(int64_t)offset isSynced:(BOOL)isSynced { gOffsetMs = isSynced ? offset : 0; gSynced = isSynced; }
@end
