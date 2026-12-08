// similFranz Monitor — jingle di fine scenario (porting di SFEndJingle.kt, Android 22/11, STORIA_SIM.md punto 6).
// Quando scenarioEnded passa da falso a vero suona UNA volta fine_scenario.wav (5,2 s, CC0, nel bundle dell'app).
//  - Volume = volume generale del monitor: a 0 non suona.
//  - Il primo stato visto all'avvio fa solo da riferimento (dopo una ripresa con lo scenario già terminato non risuona).
//  - Scenario azzerato (scenarioEnded torna falso) mentre suona: si ferma subito.
#import <Foundation/Foundation.h>

@interface SFEndJingle : NSObject
+ (void)updateEnded:(BOOL)ended volume:(double)volume;   // a ogni aggiornamento dello stato (main thread)
+ (void)stop;
@end
