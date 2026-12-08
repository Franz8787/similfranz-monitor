// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-state/src/main/kotlin/it/simulafranz/core/SFWallClock.kt (cuore Android) — back-port 04/12/2026
// ORA DI SISTEMA sincronizzata con il controller.
// Il tablet monitor spesso non ha rete Internet (hotspot senza dati) e la sua ora può essere sbagliata:
// il controller manda {"command":"set_wall_clock","value":<epoch ms>} a ogni collegamento e ogni 10 minuti. Il cuore
// (SimulationState) memorizza lo SCARTO rispetto all'orologio del tablet e lo usa per gli orari del registro, degli
// eventi del defibrillatore, della misura NIBP e di «Fine scenario · ore …». Questo oggetto è lo specchio comune per
// l'interfaccia: tutti gli orologi a schermo dei layout leggono [SFWallClock now] al posto di [NSDate date].
// Senza set_wall_clock lo scarto è 0: l'ora è quella del tablet, come prima.
// Millisecondi epoch in int64_t (armv7: NSInteger è a 32 bit).
#import <Foundation/Foundation.h>

typedef int64_t (^SFWallClockSystemBlock)(void);

@interface SFWallClock : NSObject
/** orologio del tablet (iniettabile nei test); nil = ripristina quello di serie */
+ (SFWallClockSystemBlock)system;
+ (void)setSystem:(SFWallClockSystemBlock)system;
/** ms epoch dell'orologio del tablet (chiama il blocco `system`) */
+ (int64_t)systemMs;
/** scarto in ms: ora del controller − ora del tablet (0 = non sincronizzato) */
+ (int64_t)offsetMs;
+ (BOOL)synced;
/** ora sincronizzata in ms epoch (quella del tablet se il controller non l'ha mai mandata) */
+ (int64_t)nowMs;
+ (NSDate *)now;
/** lo imposta SimulationState (set_wall_clock e ripristino dopo un crash) */
+ (void)apply:(int64_t)offset isSynced:(BOOL)isSynced;
@end
