// similFranz Controller — "Piano di debriefing": tutto lo scenario com'è andato, dal registro tenuto sul monitor
// (o dall'istantanea di FINE SCENARIO, anche senza collegamento, o da una simulazione salvata in Storia Sim).
// In alto il riepilogo (durata, tempi delle azioni critiche dall'arresto, scariche, farmaci, metriche RCP, allarmi, trend),
// «Squadra ed esito» (titolo, data, partecipanti con ruolo Medico/Infermiere/OTAS, obiettivi raggiunti/da rinforzare),
// sotto la cronologia completa con i filtri. Portato da CtlDebriefView.kt (Android).
#import <UIKit/UIKit.h>
@class CtlModel;

@interface CtlDebriefView : UIViewController
- (instancetype)initWithModel:(CtlModel *)model;
- (instancetype)initWithModel:(CtlModel *)model record:(NSDictionary *)archive;   // archive = simulazione salvata (sola lettura + PDF)
@property (nonatomic) BOOL startAll;                     // aperto da FINE SCENARIO: filtro «Tutto»
@property (nonatomic) BOOL fromEnd;                      // «Chiudi» chiede «Salva in Storia Sim» / «Non salvare»
@property (nonatomic, copy) void (^onEndChoice)(BOOL saved);
@property (nonatomic, copy) void (^onDeleted)(void);
- (void)notice:(NSString *)text;
- (void)reload;
@end

// etichetta breve e colore di una categoria del registro (usati anche nella colonna Registro)
NSString *CtlLogKindName(NSString *kind);
UIColor *CtlLogKindColor(NSString *kind);
// 05/12: «Tempi critici» IRC 2025 (summary.critical del monitor): segno di stato con forma + testo, mai solo colore.
// status: ok (cerchio con spunta), out (quadrato con croce), discuss/verify (rombo con «?»), none (cerchio vuoto con trattino), info (quadratino).
// print = colori per la carta (PDF). Disegna nel contesto grafico corrente.
void CtlCritMarkDraw(NSString *status, CGRect r, BOOL print);
UIColor *CtlCritColor(NSString *status, BOOL print);
NSString *CtlCritStatusText(NSDictionary *row);
