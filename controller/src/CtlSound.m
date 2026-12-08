// similFranz Controller — «cia-clack» della scarica. shock.wav è la stessa sintesi di shockSound() del monitor Android
// (SoundEngine.kt, «scatto» + «colpo», 25/11), resa una volta sul Mac (16 bit mono 44,1 kHz, 0,39 s).
// Sessione audio «Playback» con mescolamento: non interrompe l'audio della Sala né altri suoni.
#import "CtlSound.h"
#import <AVFoundation/AVFoundation.h>
#import "SFLog.h"

static AVAudioPlayer *gShock;

@implementation CtlSound
+ (void)prepare {
    if (gShock) return;
    NSError *e = nil;
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback withOptions:AVAudioSessionCategoryOptionMixWithOthers error:&e];
    [[AVAudioSession sharedInstance] setActive:YES error:NULL];
    NSString *p = [[NSBundle mainBundle] pathForResource:@"shock" ofType:@"wav"];
    if (!p) { SFLog(@"suono: shock.wav assente nel bundle"); return; }
    gShock = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:p] error:&e];
    if (!gShock) { SFLog(@"suono: shock.wav non caricato: %@", e.localizedDescription); return; }
    [gShock prepareToPlay];
}
+ (void)shock {
    if (!gShock) [self prepare];
    if (!gShock) return;
    gShock.currentTime = 0;
    [gShock play];
}
@end
