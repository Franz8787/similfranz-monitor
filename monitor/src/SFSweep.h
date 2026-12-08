// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/SFSweep.kt (cuore Android) — back-port 04/12/2026
// ANDROID (sincronia polso 22/11)
// SimulaFranz_Monitor — orologio di un tracciato a «sweep»: ogni pixel (colonna) corrisponde a un istante ASSOLUTO
// (pixel p = intervallo [p/v, (p+1)/v) con v = pixel al secondo) e la colonna sullo schermo è p modulo la larghezza.
// Prima ogni tracciato contava i propri pixel da quando era stato azzerato: azzerare solo l'ECG, una vista nascosta o ferma
// per più di 1 s, un tracciato creato dopo gli altri spostavano per sempre il suo cursore rispetto a quello della pleth/ART.
// Con l'orologio assoluto le tracce con la stessa velocità e larghezza hanno il cursore sempre alla stessa colonna.
// Foundation pura, nessuna allocazione dopo la creazione (lo usa TraceView a ogni fotogramma). Pixel in int64_t (Long del Kotlin).
#import <Foundation/Foundation.h>

static const int64_t SFSweepNoPix = INT64_MIN;   // Long.MIN_VALUE = nessun pixel disegnato

@interface SFSweep : NSObject
/** pixel al secondo */
@property (nonatomic, readonly) double speed;
/** ultimo pixel disegnato (SFSweepNoPix = nessuno) */
@property (nonatomic, readonly) int64_t lastPix;
/** pixel saltati nell'ultimo advance (pausa lunga: si disegna solo l'ultimo secondo) */
@property (nonatomic, readonly) int64_t skipped;
- (instancetype)initWithSpeed:(double)speed;
- (int64_t)pixAt:(double)t;
/** nuova velocità: l'ultimo istante disegnato resta lo stesso */
- (void)setSpeed:(double)v;
/** azzera all'istante t (il prossimo pixel è quello di t) */
- (void)reset:(double)t;
/** avanza fino a t: numero di pixel nuovi da disegnare (gli ultimi, lastPix - n + 1 .. lastPix), al massimo ~maxSeconds */
- (NSInteger)advance:(double)t maxSeconds:(double)maxSeconds;
- (NSInteger)advance:(double)t;                  // maxSeconds = 1
/** istante d'inizio del pixel p */
- (double)timeOf:(int64_t)p;
/** colonna dell'ultimo pixel disegnato su un tracciato largo w */
- (NSInteger)column:(NSInteger)w;
/** ANDROID (onde 22/11): origine COMUNE dell'orologio dei tracciati. Chi la cambia deve azzerare i tracciati. */
+ (double)epoch;
+ (void)setEpoch:(double)epoch;
+ (NSInteger)colOf:(int64_t)p w:(NSInteger)w;
@end
