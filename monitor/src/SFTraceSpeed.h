// similFranz Monitor — velocità di scorrimento dei tracciati come sul dispositivo vero (porting di SFTraceSpeed.kt, 22/11).
//  - Layout «a grandezza naturale» (GENERIC ICU, extraH): mm/s veri sul vetro dell'iPad. iPad mini 1: 163 ppi e
//    1 punto = 1 pixel -> 6,417 punti/mm (25 mm/s = 160 punti/s, il valore di sempre sull'iPad). Altri iPad non Retina
//    o Retina a 132 punti/pollice (iPad 2, Air): 5,197 punti/mm.
//  - Repliche in scala di un dispositivo vero: lo schermo della replica (screenPt punti) rappresenta lo schermo vero
//    (realMm): la velocità si scala, così una traccia mostra gli stessi secondi del dispositivo vero.
#import <UIKit/UIKit.h>
#include <sys/sysctl.h>


// punti della tela per millimetro del vetro
static inline double SFPtPerMm(void) {
    static double v = 0;
    if (v > 0) return v;
    char m[64] = {0}; size_t n = sizeof(m) - 1;
    sysctlbyname("hw.machine", m, &n, NULL, 0);
    NSString *s = [NSString stringWithUTF8String:m] ?: @"";
    // iPad mini (1, 2, 3, 4): 163 punti per pollice; gli altri iPad: 132
    BOOL mini = [s isEqualToString:@"iPad2,5"] || [s isEqualToString:@"iPad2,6"] || [s isEqualToString:@"iPad2,7"]
             || [s hasPrefix:@"iPad4,4"] || [s hasPrefix:@"iPad4,5"] || [s hasPrefix:@"iPad4,6"] || [s hasPrefix:@"iPad4,7"]
             || [s hasPrefix:@"iPad4,8"] || [s hasPrefix:@"iPad4,9"] || [s hasPrefix:@"iPad5,1"] || [s hasPrefix:@"iPad5,2"];
    v = ((mini || ![s hasPrefix:@"iPad"]) ? 163.0 : 132.0) / 25.4;   // simulatore/sconosciuto: come il mini
    return v;
}
// velocità a grandezza naturale: mm/s veri sul vetro -> punti/s
static inline double SFSpeedLife(double mmPerS) { return mmPerS * SFPtPerMm(); }
// velocità di un layout in scala: schermo del layout largo screenPt punti = realMm sul dispositivo vero -> punti/s
static inline double SFSpeedScaled(double mmPerS, double screenPt, double realMm) { return mmPerS * screenPt / realMm; }
