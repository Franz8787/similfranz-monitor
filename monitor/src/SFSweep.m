// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/SFSweep.kt (cuore Android) — back-port 04/12/2026
#import "SFSweep.h"
#include <math.h>

static double gSFSweepEpoch = 0.0;

@implementation SFSweep
- (instancetype)initWithSpeed:(double)speed {
    if ((self = [super init])) { _speed = speed; _lastPix = SFSweepNoPix; _skipped = 0; }
    return self;
}
- (instancetype)init { return [self initWithSpeed:100.0]; }
- (int64_t)pixAt:(double)t { return (int64_t)floor((t - gSFSweepEpoch) * _speed); }
- (void)setSpeed:(double)v {
    if (v == _speed || v <= 0) return;
    if (_lastPix != SFSweepNoPix) _lastPix = (int64_t)floor((double)(_lastPix + 1) / _speed * v) - 1;
    _speed = v;
}
- (void)reset:(double)t { _lastPix = [self pixAt:t] - 1; _skipped = 0; }
- (NSInteger)advance:(double)t { return [self advance:t maxSeconds:1.0]; }
- (NSInteger)advance:(double)t maxSeconds:(double)maxSeconds {
    _skipped = 0;
    if (_lastPix == SFSweepNoPix) { [self reset:t]; return 0; }
    int64_t np = [self pixAt:t] - 1;                    // pixel completi fino a t
    int64_t n = np - _lastPix;
    if (n <= 0) return 0;
    int64_t mx = MAX((int64_t)1, (int64_t)ceil(_speed * maxSeconds));
    if (n > mx) { _skipped = n - mx; n = mx; }
    _lastPix = np;
    return (NSInteger)n;
}
- (double)timeOf:(int64_t)p { return (double)p / _speed + gSFSweepEpoch; }
- (NSInteger)column:(NSInteger)w { return [SFSweep colOf:_lastPix w:w]; }
+ (double)epoch { return gSFSweepEpoch; }
+ (void)setEpoch:(double)epoch { gSFSweepEpoch = epoch; }
+ (NSInteger)colOf:(int64_t)p w:(NSInteger)w { int64_t m = p % (int64_t)w; return (NSInteger)(m < 0 ? m + w : m); }
@end
