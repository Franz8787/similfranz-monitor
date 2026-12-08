// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-state/src/main/kotlin/it/simulafranz/core/SFEcgMorphology.kt (cuore Android) — back-port 04/12/2026
// ANDROID (12 derivazioni 22/11)
// SimulaFranz_Monitor — MORFOLOGIA dell'ECG (separata dal ritmo): alterazioni del tratto ST, blocchi di branca, blocchi AV,
// altre alterazioni utili in simulazione sanitaria d'emergenza. Qui solo lo STATO (impostazioni, validazione, testi in
// italiano); la forma per derivazione (12 derivazioni) la calcola il motore delle curve (SFEcg12) e i blocchi AV
// li genera il motore come veri disturbi di conduzione (onde P, PR, battiti non condotti, scappamento).
//
// Comando (retrocompatibile, campi tutti facoltativi; quelli non indicati restano come sono):
//   {"command":"set_ecg_morphology","value":{"st":"stemi_inferior","st_mm":3,"bbb":"none","av_block":"first","pr_ms":280,
//     "escape":"ventricular","extra":["hyperkalemia"],"interpretation":true}}
//   {"command":"set_ecg_morphology","value":"normal"}  -> tutto normale (anche "none")
// Anche dentro una transizione / fase di scenario: {"command":"transition","value":{..., "ecg_morphology":{...}}}.
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
/** Valori ammessi (nomi dell'API) */
NSArray<NSString *> *SLEcgStValues(void);
NSArray<NSString *> *SLEcgBbbValues(void);
NSArray<NSString *> *SLEcgAvValues(void);
NSArray<NSString *> *SLEcgExtraValues(void);
NSArray<NSString *> *SLEcgEscapeValues(void);
#ifdef __cplusplus
}
#endif

/** Impostazioni della morfologia ECG (immutabile: la condividono cuore, istantanee e motore). */
@interface SLEcgMorph : NSObject <NSCopying>   // immutabile: copy = self (chiave della cache dei modelli)
@property (nonatomic, readonly, copy) NSString *st;           // "none" di serie
@property (nonatomic, readonly) double stMm;                   // ampiezza dello ST nella derivazione più alterata (mm); 0 = di serie del quadro
@property (nonatomic, readonly, copy) NSString *bbb;
@property (nonatomic, readonly, copy) NSString *avBlock;
@property (nonatomic, readonly) NSInteger prMs;                // PR del BAV 1° grado (ms, 210-400); 0 = di serie (280)
@property (nonatomic, readonly, copy) NSString *escape;        // BAV 3°: scappamento "ventricular" (QRS largo) o "junctional"
@property (nonatomic, readonly, copy) NSArray<NSString *> *extras;
@property (nonatomic, readonly) BOOL interpretation;           // interpretazione automatica stampata sulla carta 12D
@property (nonatomic, readonly) BOOL isNormal;
- (instancetype)initWithSt:(NSString *)st stMm:(double)stMm bbb:(NSString *)bbb avBlock:(NSString *)avBlock prMs:(NSInteger)prMs
                    escape:(NSString *)escape extras:(NSArray<NSString *> *)extras interpretation:(BOOL)interpretation NS_DESIGNATED_INITIALIZER;
/** Tutto di serie (normale) con l'interpretazione indicata: SLEcgMorph(interpretation = x) del Kotlin */
- (instancetype)initWithInterpretation:(BOOL)interpretation;
- (instancetype)init;                                          // = NORMAL
- (BOOL)has:(NSString *)x;
/** Oggetto JSON (chiavi st, st_mm, bbb, av_block, pr_ms, escape, extra, interpretation, label; null -> NSNull) */
- (NSDictionary<NSString *, id> *)toMap;
+ (SLEcgMorph *)NORMAL;
@end

@interface SFEcgMorphology : NSObject
/** Rapporto fra atri e ventricoli nei blocchi «a rapporto» (FC = frequenza VENTRICOLARE): 0 = non a rapporto */
+ (double)avRatio:(NSString *)av;
+ (NSString *)avName:(NSString *)av;
+ (NSString *)stName:(NSString *)st;        // nil se sconosciuto/"none"
+ (NSString *)bbbName:(NSString *)b;
+ (NSString *)extraName:(NSString *)x;
/** Descrizione breve in italiano (registro, regia) */
+ (NSString *)describe:(SLEcgMorph *)m;
/** Nuova morfologia da `value` (oggetto parziale o "normal"/"none") a partire da `cur`. nil + *error se non valida.
 *  Combinazioni non sensate rifiutate: WPW con blocchi di branca o con BAV; iperkaliemia e ipokaliemia insieme.
 *  (Kotlin: parse(value, cur): Pair<SLEcgMorph?, String?>) */
+ (SLEcgMorph *)parse:(id)value cur:(SLEcgMorph *)cur error:(NSString **)error;
@end
