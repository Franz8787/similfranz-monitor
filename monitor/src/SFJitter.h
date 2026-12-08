// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/SFJitter.kt (cuore Android) — back-port 04/12/2026
// SimulaFranz_Monitor — variabilità fisiologica dei numerici nei layout dei dispositivi (come GENERIC ICU):
// piccola deriva casuale limitata, aggiornata ogni ~2 s, uguale per tutti i riquadri che mostrano lo stesso parametro.
// Allineato al Kotlin (04/12): stato UNICO per tutta l'app (prima ogni file .m che includeva l'header aveva la sua copia
// statica: due layout potevano mostrare derive diverse dello stesso parametro) e accesso sincronizzato (synchronized).
// Header-only: lo stato condiviso è un simbolo «weak» (il linker tiene una sola copia). Orologio monotono come
// System.nanoTime() (systemUptime: niente dipendenza da QuartzCore per i test sul Mac).
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>

__attribute__((weak)) NSMutableDictionary<NSString *, NSArray *> *SFJitterSt = nil;   // chiave -> [v, at]
__attribute__((weak)) dispatch_once_t SFJitterOnce = 0;

static inline double SFJitterOffset(NSString *key, double lim) {
    dispatch_once(&SFJitterOnce, ^{ SFJitterSt = [NSMutableDictionary dictionary]; });
    @synchronized(SFJitterSt) {
        NSTimeInterval now = [[NSProcessInfo processInfo] systemUptime];
        NSArray *e = SFJitterSt[key];
        double v = e ? [e[0] doubleValue] : 0; NSTimeInterval at = e ? [e[1] doubleValue] : 0;
        if (now - at >= 2.0) {
            v += ((double)arc4random_uniform(1001) / 1000.0 - 0.5) * lim * 0.9;
            v = MAX(-lim, MIN(lim, v * 0.85));
            SFJitterSt[key] = @[@(v), @(now)];
        }
        return v;
    }
}
// valore mostrato = valore impostato + deriva (mai sotto 0; SpO2 mai sopra 100)
// lround del C: arrotonda al più vicino, i mezzi lontano dallo zero (come SFJitterState.lround del Kotlin)
static inline NSInteger SFJ(NSString *key, NSInteger value, double lim) {
    if (value <= 0) return value;
    NSInteger r = MAX(0, value + (NSInteger)lround(SFJitterOffset(key, lim)));
    return [key isEqualToString:@"spo2"] ? MIN(100, r) : r;
}

// iPAD (05/12, «-1» a schermo tornando a un ritmo): -1 = nessuna misura (SFMonitorNumerics). Il numero si mostra solo se
// valido, altrimenti il trattino del layout. SFNumTenths: decimi (temperatura) con un decimale.
static inline NSString *SFNumStr(NSInteger v, NSString *dash) { return v < 0 ? dash : [NSString stringWithFormat:@"%ld", (long)v]; }
static inline NSString *SFNumTenths(NSInteger t, NSString *dash) { return t < 0 ? dash : [NSString stringWithFormat:@"%.1f", t / 10.0]; }

