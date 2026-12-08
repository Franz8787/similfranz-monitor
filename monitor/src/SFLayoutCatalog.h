// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-state/src/main/kotlin/it/simulafranz/core/SFLayoutCatalog.kt (cuore Android) — back-port 04/12/2026
// (+ src/custom e src/public/.../SFCustomLayoutCatalog.kt: qui nello stesso file, le voci private dentro #ifndef SF_PUBLIC)
// ANDROID (categorie dei layout 22/11): catalogo UNICO dei layout, letto dai menu del monitor, dai controller e dalla
// regia web (campo "layouts" dello stato). Ogni voce: id, name (nome mostrato), category, kind.
//  - category: "default" (i layout originali di similFranz) o "custom" (i layout personalizzati; nella build pubblica
//    SF_PUBLIC l'elenco è vuoto). Nomi mostrati: «Default» e «Personalizzati».
//  - kind: il tipo di dispositivo, che decide il posto nell'elenco (stesso ordine logico in entrambe le categorie):
//    icu (terapia intensiva) → ward (reparto) → defib (monitor-defibrillatore da emergenza/trasporto) → aed (DAE).
//    A parità di tipo resta l'ordine in cui le voci sono scritte. Un tipo sconosciuto va in fondo.
// Chi legge l'elenco senza "category" (monitor vecchi) mette tutto in «Default».
#import <Foundation/Foundation.h>

extern NSString *const SFLayoutCategoryDefault;   // "default"
extern NSString *const SFLayoutCategoryCustom;    // "custom"
extern NSString *const SFLayoutKindIcu;           // "icu"
extern NSString *const SFLayoutKindWard;          // "ward"
extern NSString *const SFLayoutKindDefib;         // "defib"
extern NSString *const SFLayoutKindAed;           // "aed"
/** Testo dei menu quando «Personalizzati» non ha voci. */
extern NSString *const SFLayoutCustomEmptyText;

#ifdef __cplusplus
extern "C" {
#endif
/** Categorie nell'ordine dei menu, con il nome mostrato: @[@[@"default", @"Default"], @[@"custom", @"Personalizzati"]] */
NSArray<NSArray<NSString *> *> *SFLayoutCategories(void);
/** Una voce del catalogo: {id, name, category, kind} */
NSDictionary<NSString *, NSString *> *SFLayoutEntry(NSString *layoutId, NSString *name, NSString *category, NSString *kind);
/** Catalogo completo: prima «Default», poi «Personalizzati»; dentro ciascuna, per tipo (ordinamento stabile). */
NSArray<NSDictionary<NSString *, NSString *> *> *SFLayoutCatalogAll(void);
/** ANDROID (layout DAE 22/11): id dei layout di tipo DAE (kind «aed»): il cuore li tratta tutti come DAE dedicati. */
NSSet<NSString *> *SFLayoutAedIds(void);
BOOL SFLayoutIsAed(NSString *layoutId);
/** 05/12 metronomo del docente: nome del feedback RCP che il dispositivo del layout mostra ai partecipanti (frequenza dalle
 *  compressioni), nil se il layout non ne ha uno (allora il docente può chiedere l'indicatore generico, cpr_rate_display). */
NSString *SFLayoutCprFeedback(NSString *layoutId);
/** ANDROID (22/11): monitor da letto senza defibrillatore (kind icu/ward dei Personalizzati): nessun malfunzionamento del
 *  defibrillatore. L'ICU generico resta a parte (ha il cassetto DEFIB). */
BOOL SFLayoutIsBedsideNoDefib(NSString *layoutId);
#ifdef __cplusplus
}
#endif

/** Catalogo dei layout PERSONALIZZATI di questa edizione (repliche di dispositivi in commercio): l'UNICO punto del cuore che
 *  li elenca. Nella build pubblica (SF_PUBLIC) è vuoto. */
@interface SFCustomLayoutCatalog : NSObject
+ (NSArray<NSDictionary<NSString *, NSString *> *> *)entries;
@end
