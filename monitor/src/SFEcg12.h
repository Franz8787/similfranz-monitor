// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/SFEcg12.kt (cuore Android) — back-port 04/12/2026
// ANDROID (12 derivazioni 22/11)
// SimulaFranz_Monitor — MODELLO dell'ECG a 12 derivazioni: forma del complesso P-QRS-T di un battito condotto per ognuna delle
// 12 derivazioni, a partire dalla morfologia impostata (SFEcgMorphology), più le misure (PR, QRS, QT/QTc, assi) e
// l'interpretazione automatica stampata sulla carta (sobria, come fanno i dispositivi). Ricerca e fonti: ECG_12D.md (Android).
//  - le derivazioni INDIPENDENTI sono 8: I, II, V1-V6 (somma di gaussiane: P, q/R/S/R', delta, ST, J, T, U);
//  - III, aVR, aVL, aVF si RICAVANO da I e II (Einthoven / Goldberger);
//  - i valori «normali» di II e V5 sono ESATTAMENTE quelli del monitor di prima: senza morfologia il tracciato resta identico.
//
// STRUCT C (non classi) — scelta per le prestazioni: il modello è valutato per OGNI campione di ogni derivazione disegnata,
// quindi i parametri stanno in struct C (SLLeadTpl, SLEcgModelC) e la valutazione è una funzione C (SLEcgModelInd) senza
// messaggi né allocazioni. SLEcgModel (classe ObjC) è solo il contenitore immutabile memorizzato per morfologia.
#import <Foundation/Foundation.h>
#import "SFEcgMorphology.h"

// Derivazioni della carta (ordine standard)
static const NSInteger SL12I = 0;
static const NSInteger SL12II = 1;
static const NSInteger SL12III = 2;
static const NSInteger SL12aVR = 3;
static const NSInteger SL12aVL = 4;
static const NSInteger SL12aVF = 5;
static const NSInteger SL12V1 = 6;
static const NSInteger SL12V2 = 7;
static const NSInteger SL12V3 = 8;
static const NSInteger SL12V4 = 9;
static const NSInteger SL12V5 = 10;
static const NSInteger SL12V6 = 11;

// derivazioni indipendenti (indice interno): 0 I, 1 II, 2..7 V1..V6
#define SLInd 8
static inline NSInteger SL12ToInd(NSInteger l) { return l <= SL12II ? l : (l >= SL12V1 ? l - 4 : -1); }
/** Le 12 derivazioni dalle 8 indipendenti (Einthoven / Goldberger) */
static inline double SL12FromInd(const double *v, NSInteger l) {
    switch (l) {
        case 0: return v[0]; case 1: return v[1]; case 2: return v[1] - v[0];
        case 3: return -(v[0] + v[1]) / 2; case 4: return v[0] - v[1] / 2; case 5: return v[1] - v[0] / 2;
        default: return v[l - 4];
    }
}

/** Parametri di una derivazione indipendente (mV, s; tempi relativi al picco R = 0; tPos/tSig in frazioni del QT) */
typedef struct {
    double pA, pA2, pSig;      // P (pA2: parte terminale negativa, V1)
    double prSeg;              // livello del tratto PR (pericardite)
    double q[30]; int nq;      // componenti del QRS: ampiezza, centro, sigma
    double delta;              // onda delta (WPW)
    double stJ, stT;           // livello dello ST al punto J e al picco della T
    double stCvx;              // convessità dello ST (STEMI: «a cupola»)
    double jWave;              // onda J (Osborn / cupola del Brugada)
    double tA, tPos, tSig;     // T
    double uA;                 // U
} SLLeadTpl;

/** Modello di un battito condotto (dati C) */
typedef struct {
    SLLeadTpl t[SLInd];
    double qrsK, qtK, prFixed, qrsOn, jPt, alternans;
} SLEcgModelC;

#ifdef __cplusplus
extern "C" {
#endif
NSArray<NSString *> *SL12LeadNames(void);   // "I", "II", "III", "aVR", "aVL", "aVF", "V1".."V6"
/** Derivazione indipendente i (0 I, 1 II, 2..7 V1..V6) all'istante tau dal picco R. pr = PR del battito (-1 = del modello);
 *  qa = fattore del QRS (alternanza); pOnly = solo onda P non condotta. Nessuna allocazione. */
double SLEcgModelInd(const SLEcgModelC *m, int i, double tau, double rr, BOOL hasP, double pr, double qa, BOOL pOnly);
#ifdef __cplusplus
}
#endif

/** Misure della carta (ms, gradi); nil dove non misurabili */
@interface SLEcgMeasures : NSObject
@property (nonatomic, readonly, strong) NSNumber *prMs;     // nil = non misurabile
@property (nonatomic, readonly) NSInteger qrsMs, qtMs, qtcMs;
@property (nonatomic, readonly, strong) NSNumber *axisP;    // nil = non misurabile
@property (nonatomic, readonly) NSInteger axisQrs, axisT;
- (instancetype)initWithPrMs:(NSNumber *)prMs qrsMs:(NSInteger)qrsMs qtMs:(NSInteger)qtMs qtcMs:(NSInteger)qtcMs axisP:(NSNumber *)axisP
                     axisQrs:(NSInteger)axisQrs axisT:(NSInteger)axisT;
@end

/** Modello di un battito condotto per la morfologia `morph` (immutabile, costruito una volta per morfologia) */
@interface SLEcgModel : NSObject
@property (nonatomic, readonly, strong) SLEcgMorph *morph;
@property (nonatomic, readonly) double qrsK, qtK, prFixed, qrsOn, jPt, alternans;
/** dati C per la valutazione per campione (validi finché vive l'oggetto) */
@property (nonatomic, readonly) const SLEcgModelC *c;
- (instancetype)initWithMorph:(SLEcgMorph *)morph model:(const SLEcgModelC *)model;
- (double)ind:(NSInteger)i tau:(double)tau rr:(double)rr hasP:(BOOL)hasP pr:(double)pr qa:(double)qa pOnly:(BOOL)pOnly;
/** Una delle 12 derivazioni (SL12…); pr = -1: quello del modello */
- (double)lead:(NSInteger)l tau:(double)tau rr:(double)rr hasP:(BOOL)hasP pr:(double)pr;
/** Misure per un intervallo R-R (PR del battito se il blocco lo cambia; -1 = del modello) */
- (SLEcgMeasures *)measures:(double)rr hasP:(BOOL)hasP pr:(double)pr;
@end

/** Testo stampato sulla carta */
@interface SLEcgReading : NSObject
@property (nonatomic, readonly, copy) NSString *headline;   // nil = nessuno (es. «*** STEMI ACUTO ***»)
@property (nonatomic, readonly, copy) NSArray<NSString *> *lines;
- (instancetype)initWithHeadline:(NSString *)headline lines:(NSArray<NSString *> *)lines;
@end

@interface SFEcg12 : NSObject
/** Modello per la morfologia (memorizzato: si costruisce una volta). Thread-safe. */
+ (SLEcgModel *)model:(SLEcgMorph *)m;
/** Testo stampato sulla carta. rhythm = ritmo ufficiale; hr = FC ventricolare; atrial = frequenza atriale; avActive = blocco
 *  in atto; paced = stimolazione con cattura; meas = misure (nil se non misurabili). */
+ (SLEcgReading *)interpret:(SLEcgMorph *)m rhythm:(NSString *)rhythm hr:(NSInteger)hr atrial:(NSInteger)atrial avActive:(BOOL)avActive
                      paced:(BOOL)paced meas:(SLEcgMeasures *)meas;
@end
