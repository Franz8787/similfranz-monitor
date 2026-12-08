// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-state/src/main/kotlin/it/simulafranz/core/SFRhythmOnset.kt (cuore Android) — back-port 04/12/2026
// ANDROID (transizioni ritmo 22/11)
// SimulaFranz_Monitor — «preludio» fisiologico quando cambia il ritmo: come INIZIA davvero il ritmo nuovo
// (extrasistoli, R su T, salve di TV, extrasistoli atriali, bradicardia progressiva, blocco AV, FV che si affina, ROSC...).
// Il preludio è una SEQUENZA DI BATTITI con il loro TIPO e alcune azioni sui parametri (rampe di FC/PA): NON contiene forme
// d'onda (le decide WaveformEngine per derivazione). Il piano è deterministico (SFRandom = java.util.Random, stesso seme del
// Kotlin: stesse varianti a parità di sequenza di comandi). Fonti e numeri: TRANSIZIONI_RITMI.md (Android).
//
// STRUCT C (non classi) — scelta per le prestazioni: SLOnsetBeat è una struct perché il motore delle curve la legge mentre
// genera i battiti (thread di disegno); il piano tiene i battiti in un array C (`beats`, `beatCount`) e le fasi anche in
// array C (`phaseIndexAt:`, `phaseBgAt:`, `phaseNativeAt:` senza messaggi né allocazioni).
#import <Foundation/Foundation.h>

// Tipi di battito del preludio (la forma la decide il motore per derivazione)
static const NSInteger SLBeatSinus = 0;      // QRS stretto con onda P sinusale
static const NSInteger SLBeatNarrow = 1;     // QRS stretto senza P (FA condotta, ritmo giunzionale)
static const NSInteger SLBeatPAC = 2;        // extrasistole atriale: P precoce di forma diversa + QRS stretto
static const NSInteger SLBeatPVC = 3;        // extrasistole ventricolare: QRS largo, T discordante, nessuna P (pol = asse ±)
static const NSInteger SLBeatVT = 4;         // complesso di TV monomorfa (stessa forma del ritmo «vt»)
static const NSInteger SLBeatPolyVT = 5;     // TV polimorfa: ampiezza (amp) e asse (pol) cambiano battito per battito
static const NSInteger SLBeatEscape = 6;     // scappamento idioventricolare: QRS molto largo, lento (widen 0..1 = più largo)
static const NSInteger SLBeatPOnly = 7;      // onda P non condotta (blocco AV): nessun QRS
static const NSInteger SLBeatWidened = 8;    // QRS che si allarga progressivamente (ipossia/acidosi/iperkaliemia): widen 0..1
static const NSInteger SLBeatPEA = 9;        // complesso della PEA (stessa forma del ritmo «pea»)
static const NSInteger SLBeatSVT = 10;       // 05/12: complesso della TPSV: QRS stretto senza P sinusale, P retrograda subito dopo

// Sfondo dell'ECG durante una fase del preludio (oltre ai battiti)
static const NSInteger SLOnsetBgFrom = 0;    // quello del ritmo di partenza
static const NSInteger SLOnsetBgBase = 1;    // linea di base pulita (pausa elettrica: solo la deriva respiratoria)
static const NSInteger SLOnsetBgAsys = 2;    // linea dell'asistolia (ondulazione lenta irregolare)

/** Un battito del preludio (STRUCT C). at = secondi dall'inizio (base) del preludio; rr = intervallo dal battito prima. */
typedef struct {
    double at;
    NSInteger kind;
    double rr;
    BOOL perfused;
    double amp;      // 1.0 di serie
    double widen;    // 0.0 di serie
    double pol;      // 1.0 di serie
    BOOL hasP;       // YES di serie
} SLOnsetBeat;

/** Una fase del preludio: da `at` secondi; native = il motore genera i battiti del ritmo di partenza (rampa di FC del cuore). */
@interface SLOnsetPhase : NSObject
@property (nonatomic, readonly) double at;
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, copy) NSString *label;
@property (nonatomic, readonly) BOOL native;
@property (nonatomic, readonly) NSInteger bg;
- (instancetype)initWithAt:(double)at name:(NSString *)name label:(NSString *)label native:(BOOL)native bg:(NSInteger)bg;
@end

/** Azione del cuore all'inizio di una fase: rampa di un parametro (chiave dell'API) verso `to` in `dur` secondi. */
@interface SLOnsetAction : NSObject
@property (nonatomic, readonly) double at;
@property (nonatomic, readonly, copy) NSString *key;
@property (nonatomic, readonly) NSInteger to;
@property (nonatomic, readonly) double dur;
- (instancetype)initWithAt:(double)at key:(NSString *)key to:(NSInteger)to dur:(double)dur;
@end

/** Piano completo di un preludio (immutabile: lo condividono cuore, istantanee e motore). */
@interface SLOnsetPlan : NSObject
@property (nonatomic, readonly) NSInteger id_;               // `id` del Kotlin (parola riservata in ObjC)
@property (nonatomic, readonly, copy) NSString *from;
@property (nonatomic, readonly, copy) NSString *to;
@property (nonatomic, readonly, copy) NSString *variant;     // nome della variante (es. "vt_to_vf", "r_on_t", "sinus_arrest")
@property (nonatomic, readonly, copy) NSString *text;        // descrizione per il registro e la regia
@property (nonatomic, readonly) double duration;             // secondi: alla fine il cuore applica il ritmo `to`
@property (nonatomic, readonly) BOOL anchor;                 // il motore aggancia l'inizio al prossimo battito del ritmo di partenza
@property (nonatomic, readonly, copy) NSArray<SLOnsetPhase *> *phases;
@property (nonatomic, readonly) const SLOnsetBeat *beats;    // array C (valido finché vive il piano)
@property (nonatomic, readonly) NSInteger beatCount;
@property (nonatomic, readonly, copy) NSArray<SLOnsetAction *> *actions;
@property (nonatomic, readonly) double vfAmpFrom, vfAmpTo;   // FV che si affina: ampiezza picco-picco (mV) da / a; -1 = non usata
@property (nonatomic, readonly) double vfFreqFrom, vfFreqTo; // fattore della frequenza dominante della FV da / a
@property (nonatomic, readonly) NSInteger roscHrStart;       // ROSC: FC dei primi complessi; 0 = nessuna
- (instancetype)initWithId:(NSInteger)id_ from:(NSString *)from to:(NSString *)to variant:(NSString *)variant text:(NSString *)text
                  duration:(double)duration anchor:(BOOL)anchor phases:(NSArray<SLOnsetPhase *> *)phases
                     beats:(const SLOnsetBeat *)beats beatCount:(NSInteger)beatCount actions:(NSArray<SLOnsetAction *> *)actions
                 vfAmpFrom:(double)vfAmpFrom vfAmpTo:(double)vfAmpTo vfFreqFrom:(double)vfFreqFrom vfFreqTo:(double)vfFreqTo
               roscHrStart:(NSInteger)roscHrStart;
- (SLOnsetPhase *)phaseAt:(double)off;
- (NSInteger)phaseIndexAt:(double)off;
// accessi C-veloci per il motore (nessun messaggio ObjC nei cicli: chiamarli una volta e usare i valori)
- (NSInteger)phaseBgAt:(double)off;
- (BOOL)phaseNativeAt:(double)off;
/** ampiezza della FV (mV) a `off` secondi (solo FV -> asistolia): calo esponenziale */
- (double)vfAmpAt:(double)off;
- (double)vfFreqAt:(double)off;
@end

@interface SFRhythmOnset : NSObject
+ (BOOL)isSinusFamily:(NSString *)r;
/** Piano del preludio da `from` a `to`, oppure nil se il ritmo cambia di colpo. hr/sys/dia = valori di adesso;
 *  vfAmp = ampiezza della FV adesso; auto_ = fisiologia automatica; avBlock/atrial = blocco AV impostato e frequenza atriale. */
+ (SLOnsetPlan *)build:(NSInteger)id_ from:(NSString *)from to:(NSString *)to hr:(NSInteger)hr sys:(NSInteger)sys dia:(NSInteger)dia
                 vfAmp:(double)vfAmp auto:(BOOL)auto_ avBlock:(NSString *)avBlock atrial:(NSInteger)atrial;
/** avBlock = "none", atrial = 0 */
+ (SLOnsetPlan *)build:(NSInteger)id_ from:(NSString *)from to:(NSString *)to hr:(NSInteger)hr sys:(NSInteger)sys dia:(NSInteger)dia
                 vfAmp:(double)vfAmp auto:(BOOL)auto_;
/** 05/12 «Effetto adenosina»: piano dell'effetto sul ritmo `from` (che resta il ritmo di partenza; `to` = sinusale se la
 *  TPSV converte). Parte quando il farmaco arriva al cuore (il tempo di circolo lo conta il cuore). outcome = "auto" |
 *  "convert" | "recur" | "slow_only"; *resolved = esito applicato ("convert", "recur", "slow_only"). nil = nessun effetto sul
 *  ritmo (TV, FV, asistolia, PEA, torsione). atrial = frequenza delle onde F del flutter. Tempi: ADENOSINA_TPSV_FLUTTER.md. */
+ (SLOnsetPlan *)adenosine:(NSInteger)id_ from:(NSString *)from hr:(NSInteger)hr atrial:(NSInteger)atrial dose:(NSInteger)dose
                   outcome:(NSString *)outcome resolved:(NSString **)resolved;
/** 05/12: asse/ampiezza del complesso n-esimo della torsione di punta (rotazione attorno alla linea di base, ~12 battiti per giro) */
+ (double)torsadesPol:(NSInteger)n;
@end

// MARK: ANDROID (ampiezza FV 22/11) — ampiezza della fibrillazione ventricolare (mV picco-picco; 1 mV = 10 mm)
// Weaver 1985: 0,55 ± 0,25 mV all'arrivo dei soccorsi; la FV non trattata si affina in minuti; DAE: sotto 0,1 mV = asistolia.
static const double SLVfCoarseMv = 1.0;           // preset "coarse" e ampiezza all'insorgenza
static const double SLVfFineMv = 0.15;            // preset "fine": ancora riconosciuta dal DAE, ma può sembrare asistolia
static const double SLVfMinMv = 0.05;
static const double SLVfMaxMv = 1.5;
static const double SLAedVfMinMv = 0.10;          // soglia del DAE
#ifdef __cplusplus
extern "C" {
#endif
NSString *SLVfAmplitudeClass(double mv);
#ifdef __cplusplus
}
#endif
