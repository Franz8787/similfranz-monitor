// similFranz Monitor — jingle di fine scenario (AVAudioPlayer; categoria Playback già impostata da SoundEngine).
#import "SFEndJingle.h"
#import <AVFoundation/AVFoundation.h>
#import "SFLog.h"

static NSNumber *sLastEnded;            // nil = nessuno stato ancora visto (avvio dell'app)
static AVAudioPlayer *sPlayer;

@implementation SFEndJingle
+ (void)updateEnded:(BOOL)ended volume:(double)volume {
    NSNumber *prev = sLastEnded;
    sLastEnded = @(ended);
    if (!prev) return;                                  // primo stato: solo riferimento
    if (ended && !prev.boolValue) [self play:volume];
    else if (!ended && prev.boolValue) [self stop];
    else if (sPlayer) sPlayer.volume = (float)MAX(0, MIN(1, volume));
}
+ (void)play:(double)volume {
    [self stop];
    if (volume <= 0) return;
    NSString *p = [[NSBundle mainBundle] pathForResource:@"fine_scenario" ofType:@"wav"];
    if (!p) { SFLog(@"jingle fine scenario: file assente nel bundle"); return; }
    NSError *e = nil;
    AVAudioPlayer *a = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:p] error:&e];
    if (!a) { SFLog(@"jingle fine scenario: %@", e); return; }
    a.volume = (float)MAX(0, MIN(1, volume));
    [a prepareToPlay]; [a play];
    sPlayer = a;
}
+ (void)stop { [sPlayer stop]; sPlayer = nil; }
@end
