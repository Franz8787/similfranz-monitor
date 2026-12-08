// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/app/src/main/java/it/simulafranz/monitor/AltLayout.kt (object SFAedLayoutTexts) — back-port 04/12/2026
#import "SFAedLayoutTexts.h"

@implementation SFAedLayoutTexts
+ (NSMutableDictionary *)screen { static NSMutableDictionary *d; static dispatch_once_t o; dispatch_once(&o, ^{ d = [NSMutableDictionary dictionary]; }); return d; }
+ (NSMutableDictionary *)voice { static NSMutableDictionary *d; static dispatch_once_t o; dispatch_once(&o, ^{ d = [NSMutableDictionary dictionary]; }); return d; }
+ (NSMutableDictionary *)metronome { static NSMutableDictionary *d; static dispatch_once_t o; dispatch_once(&o, ^{ d = [NSMutableDictionary dictionary]; }); return d; }
+ (BOOL)metronomeOn:(NSString *)layout {
    if (!layout) return YES;
    SFAedMetronome f = [self metronome][layout];
    return f ? f() : YES;
}
@end
