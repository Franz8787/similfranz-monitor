// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/SFArchive.kt (cuore Android) — back-port 04/12/2026
// ANDROID (storia sim 22/11) — «Storia Sim»: archivio delle simulazioni salvate dal debriefing (controller o web regia).
//   - Un file JSON per simulazione: <dir>/archivio/<id>.json (accanto a registro.json).
//   - Scrittura atomica (writeToFile:atomically:YES = file temporaneo nella stessa cartella, poi rinomina).
//   - Al massimo kArchiveMax simulazioni: oltre, si toglie la più vecchia (saved_w più piccolo).
//   - L'id è controllato (solo lettere, cifre e «-», al massimo 64): nessun accesso fuori dalla cartella.
//   - Elenco tenuto in memoria (riassunto di ogni simulazione), letto dai file la prima volta che serve.
// Foundation pura, thread-safe (@synchronized). Testabile sul Mac.
#import <Foundation/Foundation.h>

static const NSInteger kArchiveMax = 500;
static const NSInteger kArchiveMaxBytes = 2 * 1024 * 1024;

/** esito di save: id salvato oppure errore */
@interface SFArchiveSave : NSObject
@property (nonatomic, readonly, copy) NSString *id_;     // `id` del Kotlin (nil se errore)
@property (nonatomic, readonly, copy) NSString *error;   // nil se salvato
- (instancetype)initWithId:(NSString *)id_ error:(NSString *)error;
@end

@interface SFArchive : NSObject
/** cartella dell'archivio (<dir>/archivio), nil = solo in memoria (test) */
@property (nonatomic, readonly, copy) NSString *folder;
@property (nonatomic) NSInteger max;                      // kArchiveMax di serie
/** dir: cartella del registro (la stessa di SFSessionLog), percorso; nil = solo in memoria */
- (instancetype)initWithDir:(NSString *)dir;
+ (BOOL)validId:(id)i;
/** riassunto per l'elenco: {id,title,date_text,saved_w,duration_s,team_n,source,saved_by} */
+ (NSDictionary<NSString *, id> *)summaryOf:(NSDictionary<NSString *, id> *)r;
/** elenco dei riassunti, i più recenti prima */
- (NSArray<NSDictionary<NSString *, id> *> *)items;
- (NSInteger)count;
/** record completo, oppure nil se non c'è (o l'id non è valido) */
- (NSDictionary<NSString *, id> *)item:(NSString *)i;
/** salva (stesso id = sostituisce); oltre max si toglie la più vecchia (mai quella appena salvata) */
- (SFArchiveSave *)save:(NSDictionary<NSString *, id> *)record;
/** toglie una simulazione; YES se c'era */
- (BOOL)delete:(NSString *)i;
@end
