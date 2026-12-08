// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/WaveformEngine.kt (cuore Android) — back-port 04/12/2026
// SimulaFranz_Monitor — generatore di forme d'onda SIMULATE.
// Foundation + libm: nessuna dipendenza UIKit, testabile su macOS.
//
// Modello temporale continuo: battiti e atti respiratori vengono programmati
// man mano che il tempo avanza; le curve sono funzioni del tempo calcolate
// sommando i contributi dei battiti vicini (niente immagini/GIF).
//
// PRESTAZIONI (iPad mini 1, A5): nessuna allocazione per campione. I battiti (coda di 16 e storico di 128 per la carta 12D)
// sono STRUCT C in buffer circolari allocati con l'oggetto (struct SLBeat, privata nel .m); il modello a 12 derivazioni è
// una struct C (SFEcg12.h); ritmi, blocchi AV, onde della PVC ed elettrodi sono codici interi calcolati in updateWithSnapshot:;
// il preludio (SLOnsetPlan) è copiato in array C quando cambia; i tempi delle insufflazioni in un array C a 128 posti.
// La carta 12D (capture12) si calcola SOLO su richiesta e allora alloca il suo risultato.
// Le query devono avvenire con tempi non decrescenti (per canale), sullo stesso thread (quello che disegna).

#import <Foundation/Foundation.h>
@class SLSnapshot, SLEcgMeasures, SLEcgReading, SLEcgMorph;

typedef NS_ENUM(NSInteger, SLLead) { SLLeadII = 0, SLLeadV = 1, SLLeadPads = 2 };   // Pads = ECG dalle piastre

// Marcatori disegnati sopra i tracciati ECG
typedef NS_OPTIONS(NSInteger, SLMarker) { SLMarkerNone = 0, SLMarkerSync = 1, SLMarkerPace = 2 };

/** ANDROID (12 derivazioni 22/11): carta 12D: 12 derivazioni (ordine SL12… di SFEcg12.h) campionate a `fs` Hz per `seconds` s
 *  fino a adesso; spike del pacemaker (s dall'inizio); FC dagli R-R; misure del battito condotto (nil se non misurabili);
 *  interpretazione automatica. */
@interface SLEcg12Capture : NSObject
@property (nonatomic, readonly) NSInteger fs;
@property (nonatomic, readonly) double seconds;
@property (nonatomic, readonly) NSInteger sampleCount;                 // campioni per derivazione
@property (nonatomic, readonly, copy) NSArray<NSData *> *leads;        // 12 NSData di float (sampleCount ciascuno)
@property (nonatomic, readonly, copy) NSArray<NSNumber *> *paceAt;     // secondi dall'inizio della carta
@property (nonatomic, readonly) NSInteger hr;                          // -1 = non misurabile
@property (nonatomic, readonly, strong) SLEcgMeasures *measures;       // nil = non misurabili
@property (nonatomic, readonly, strong) SLEcgReading *reading;
@property (nonatomic, readonly) BOOL electrodes;
@property (nonatomic, readonly, copy) NSString *rhythm;
@property (nonatomic, readonly, strong) SLEcgMorph *morph;
/** campioni (float) della derivazione l (SL12…), sampleCount valori */
- (const float *)lead:(NSInteger)l;
- (instancetype)initWithFs:(NSInteger)fs seconds:(double)seconds leads:(NSArray<NSData *> *)leads paceAt:(NSArray<NSNumber *> *)paceAt hr:(NSInteger)hr
                  measures:(SLEcgMeasures *)measures reading:(SLEcgReading *)reading electrodes:(BOOL)electrodes rhythm:(NSString *)rhythm
                     morph:(SLEcgMorph *)morph;
@end

@interface WaveformEngine : NSObject

- (instancetype)initWithSeed:(unsigned int)seed;

// Aggiorna i parametri (ritmo, FC, PA, FR, EtCO2, stato dei sensori...).
- (void)updateWithSnapshot:(SLSnapshot *)snapshot;

// Le query devono avvenire con tempi non decrescenti (per canale).
- (double)ecgAt:(NSTimeInterval)t lead:(SLLead)lead;  // mV circa, 0 = linea di base
// respiro da impedenza toracica (dagli elettrodi ECG): movimenti, tocco e RCP la disturbano come l'ECG
- (double)respImpedanceAt:(NSTimeInterval)t rate:(NSInteger)rr;
- (double)plethAt:(NSTimeInterval)t;                  // ~0..1 (può superare 1: nessun taglio)
- (double)artAt:(NSTimeInterval)t;                    // mmHg letti dal trasduttore (zero, lavaggio, smorzamento, livello, occlusione)
- (double)capnoAt:(NSTimeInterval)t;                  // mmHg
// ANDROID (IN-13): mmHg: pressione venosa centrale (onde a, c, v; discese x, y)
- (double)cvpAt:(NSTimeInterval)t;

// Marcatori nell'intervallo [t0, t1): spike del pacemaker e (se sync) onde R riconosciute.
- (SLMarker)markersFrom:(NSTimeInterval)t0 to:(NSTimeInterval)t1 sync:(BOOL)sync;

// Tempo dell'ultimo complesso QRS <= t, -1 se nessuno.
- (NSTimeInterval)lastBeatAtOrBefore:(NSTimeInterval)t;
// Tempo dell'ultimo battito PERFUSO (con sistole efficace) <= t, -1 se nessuno.
- (NSTimeInterval)lastPerfusedBeatAtOrBefore:(NSTimeInterval)t;
// ANDROID (sincronia polso 22/11): arrivo dell'onda pletismografica al dito dell'ultimo battito efficace <= t (bip del
// saturimetro). -1 se nessuno.
- (NSTimeInterval)lastPulseArrivalAtOrBefore:(NSTimeInterval)t;

// ANDROID (12 derivazioni 22/11): carta 12D con gli stessi battiti e lo stesso ritmo del tracciato (storico del motore); da
// chiamare sul thread che disegna le curve. Di serie: 10 s, 250 Hz, fino all'ultimo istante chiesto.
- (SLEcg12Capture *)capture12;
- (SLEcg12Capture *)capture12:(double)seconds fs:(NSInteger)fs tEnd:(double)tEnd;
/** istante più avanti già chiesto al motore (tEnd di serie della carta 12D) */
- (double)lastT;

@end
