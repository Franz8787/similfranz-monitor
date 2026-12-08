// similFranz Controller — pannello centrale «Farmaci» (05/12/2026), dal modulo Farmaci del cuore del monitor
// (INVENTARIO_porting/FARMACI.md): catalogo letto una volta (GET /api/v1/drugs), give_drug {drug, dose, route, response},
// stop_drug {id}; stato "drugs" = {active:[…], effect, effective, pulse} (assente finché non si dà il primo farmaco).
// In alto si compone la somministrazione (farmaco da un elenco a gruppi, dose, risposta del paziente, via), sotto i farmaci
// in corso con fase, tempo, effetto, «Interrompi» e i segni attesi da recitare/osservare (non vanno sul monitor).
#import <UIKit/UIKit.h>
@class CtlModel, CtlButton;

@interface CtlDrugsPanel : UIView
- (instancetype)initWithFrame:(CGRect)frame model:(CtlModel *)model;
@property (nonatomic, copy) BOOL (^observing)(void);
// manda un comando partito da un tasto (esito sul tasto + messaggio verde): lo fa la regia
@property (nonatomic, copy) void (^send)(CtlButton *b, NSString *name, id value, NSDictionary *extra, NSString *okText);
- (void)refresh;                                   // dallo stato del monitor (anche per il catalogo da leggere)
- (void)reloadCatalog;
@property (nonatomic, readonly, copy) NSString *helpText;   // testo dietro «i»
// riassunti per la regia: farmaci in corso (non interrotti) e «FC +12 · PAs −8» (nil = nessun effetto)
+ (NSInteger)activeCount:(NSDictionary *)state;
+ (NSString *)effectText:(NSDictionary *)effect;
@end
