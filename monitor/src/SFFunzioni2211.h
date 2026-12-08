// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-state/src/main/kotlin/it/simulafranz/core/SFFunzioni2211.kt (cuore Android) — back-port 04/12/2026
// ANDROID (funzioni mancanti 22/11)
// Pezzi di supporto delle funzioni aggiunte dopo gli audit clinici:
//  - SLAlarmGate: ritardi d'allarme per parametro (IN-08): un allarme di limite compare solo se la condizione dura da almeno
//    N secondi (tempo clinico). Lo tiene lo stato (uno per monitor), AlarmManager lo consulta dall'istantanea.
//  - SFTrendStore: storia dei parametri a schermo (IN-14) campionata ogni 5 s di scenario.
//  - SLArtLineMath: effetto della linea arteriosa (smorzamento, livello del trasduttore, occlusione: IN-03/OP-04) sui numeri.
//  - SLStateEvent: voci per il registro prodotte dal cuore, con chi le ha fatte.
//  - SLCommandSource: sorgente del comando in corso sul thread.
//  - SLLabFields / SLLabText: valori «da laboratorio/bilancio» (IN-13).
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
/** Ritardi d'allarme di serie (secondi): hr 0, spo2 5, rr 5, etco2 5, art 0, nibp 0, temp 10, apnea 20. */
NSDictionary<NSString *, NSNumber *> *SLDefaultAlarmDelays(void);
/** Ordine delle chiavi di SLDefaultAlarmDelays (LinkedHashMap del Kotlin) */
NSArray<NSString *> *SLDefaultAlarmDelayKeys(void);
/** Limiti d'allarme NUOVI (IN-09). 0 = spento. Temperature in decimi di °C. */
NSDictionary<NSString *, NSNumber *> *SLExtraLimitDefaults(void);
NSArray<NSString *> *SLExtraLimitKeys(void);   // ordine delle chiavi
/** Intervalli ammessi dei limiti nuovi: chiave -> @[min, max] (0 sempre ammesso per quelli spegnibili). */
NSDictionary<NSString *, NSArray<NSNumber *> *> *SLExtraLimitRanges(void);
NSSet<NSString *> *SLOffableLimits(void);
/** Nome leggibile di un limite (registro, regia). */
NSString *SLLimitLabel(NSString *k);
NSString *SLLimitValueText(NSString *k, NSInteger v);
/** Linea arteriosa in C (nessuna allocazione): scrive S/D risultanti in *outS e *outD. */
void SLArtLineMathApplyC(NSInteger s, NSInteger d, NSInteger damping, BOOL occluded, double offset, NSInteger *outS, NSInteger *outD);
/** IN-13: chiave -> @[min, max, decimali, etichetta, unità] */
NSDictionary<NSString *, NSArray *> *SLLabFields(void);
NSArray<NSString *> *SLLabFieldKeys(void);     // ordine delle chiavi (LinkedHashMap del Kotlin)
NSString *SLLabText(NSString *k, double v);
#ifdef __cplusplus
}
#endif

/** Ritardi d'allarme: istante (tempo clinico) dell'inizio di ogni condizione in corso. Thread-safe. */
@interface SLAlarmGate : NSObject
/** YES se cond vale da almeno delay secondi (delay <= 0: subito). Una condizione che cade si azzera. */
- (BOOL)held:(NSString *)key cond:(BOOL)cond now:(double)now delay:(NSInteger)delay;
- (void)clear;
@end

/** ANDROID (IN-14): storia dei parametri MOSTRATI dal monitor (NSNull = «---» a schermo o sensore non collegato). Thread-safe. */
@interface SFTrendStore : NSObject
@property (nonatomic, readonly) double intervalS;    // 5 s
- (void)clear;
- (BOOL)due:(double)t;
- (void)add:(double)t row:(NSDictionary<NSString *, id> *)row;
/** Righe con t >= since; step > intervallo = una riga ogni step secondi (la prima di ogni finestra). */
- (NSArray<NSDictionary<NSString *, id> *> *)since:(double)since step:(NSInteger)step;
- (NSInteger)size;
@end

/** ANDROID (IN-03/OP-04): effetto della linea arteriosa sui numeri S/D. damping: 0 ottimale, 1 sovrasmorzata, 2 sottosmorzata. */
@interface SLArtLineMath : NSObject
/** @[S, D] (Pair del Kotlin). Nei percorsi caldi usare SLArtLineMathApplyC. */
+ (NSArray<NSNumber *> *)apply:(NSInteger)s d:(NSInteger)d damping:(NSInteger)damping occluded:(BOOL)occluded offset:(double)offset;
/** mmHg letti in più (+) o in meno (−) per il livello del trasduttore: +cm = trasduttore SOPRA l'asse flebostatico. */
+ (double)levelOffset:(NSInteger)levelCm;
+ (NSString *)dampingName:(NSInteger)k;
/** "over"/"overdamped" 1, "under"/"underdamped" 2, "optimal" 0, altro -1 */
+ (NSInteger)dampingIndex:(id)n;
@end

/** ANDROID (funzioni mancanti 22/11): voce per il registro prodotta dal cuore. kind come SFSessionLog (monitor, alarm, action…). */
@interface SLStateEvent : NSObject
@property (nonatomic, readonly) NSInteger seq;
@property (nonatomic, readonly, copy) NSString *kind;
@property (nonatomic, readonly, copy) NSString *text;
@property (nonatomic, readonly, copy) NSString *tag;     // nullable
@property (nonatomic, readonly, copy) NSString *by;      // nullable
@property (nonatomic, readonly, copy) NSDictionary<NSString *, id> *extra;   // nullable
- (instancetype)initWithSeq:(NSInteger)seq kind:(NSString *)kind text:(NSString *)text tag:(NSString *)tag by:(NSString *)by
                      extra:(NSDictionary<NSString *, id> *)extra;
@end

/** ANDROID (funzioni mancanti 22/11): sorgente del comando in corso sul thread (regia dall'API, scenario a fasi). Senza sorgente
 *  il comando viene dal monitor = «partecipanti». (ThreadLocal del Kotlin -> threadDictionary di NSThread) */
@interface SLCommandSource : NSObject
+ (NSString *)current;
+ (id)with:(NSString *)by f:(id (^)(void))f;
@end
