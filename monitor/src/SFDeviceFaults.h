// similFranz Monitor — malfunzionamenti simulati del dispositivo (porting di SFDeviceFaults.kt, Android 22/11;
// RICERCA_MALFUNZIONAMENTI_DAE.md cap. 4). Il cuore dice nello snapshot QUANDO suonare (faultBeepIntervalS,
// faultBeepDouble: 0 = nessun bip); il layout (o MonitorViewController) suona con SFFaultBeeper.
#import <Foundation/Foundation.h>
@class SLSnapshot, SoundEngine;

// Bip da spento: un «cip» ogni N s (doppio con il guasto grave). In pausa e a scenario terminato tace.
@interface SFFaultBeeper : NSObject
- (void)tick:(NSTimeInterval)now snapshot:(SLSnapshot *)s sound:(SoundEngine *)sound;
@end

// Scritta a schermo di un malfunzionamento per layout (= SLDeviceFaultScreen del cuore; "" se sconosciuto).
// Chiavi: svc, battery_low, battery_replace, battery_replaced, no_shock_battery, no_shock_internal, pads_expired,
// pads_damaged, maintenance, shock_stuck, memory, temperature.
NSString *SFDeviceFaultScreen(NSString *layout, NSString *key);
// Tutte le scritte dei malfunzionamenti del layout (per non coprirle con i messaggi propri del layout).
NSSet<NSString *> *SFFaultScreenTexts(NSString *layout);
