// similFranz Controller — pannello «Come vedi l'RCP?» sopra la regia: qualità delle compressioni (frequenza, profondità,
// rilascio, mani), stanchezza e cambio, «VENTILAZIONI IN ARRESTO (EtCO₂)», stop. Portato da CtlCprPanel.kt
// (sull'iPad la frequenza si regola con il cursore semplice, niente righello).
#import <UIKit/UIKit.h>
@class CtlModel;

@interface CtlCprPanel : UIView
- (instancetype)initWithFrame:(CGRect)frame model:(CtlModel *)m;
@property (nonatomic, copy) BOOL (^observing)(void);
@property (nonatomic, copy) NSString *(^obsWho)(void);
@property (nonatomic, copy) void (^flash)(NSString *text);
@property (nonatomic, copy) void (^onClose)(void);
@property (nonatomic, readonly) BOOL isOpen;
- (void)openIn:(UIView *)parent;
- (void)close;
- (void)refresh;                                   // valori veri del monitor (chiamato dalla regia a ogni aggiornamento, se aperto)
- (void)setMsg:(NSString *)text color:(UIColor *)color;
- (BOOL)cprActive;
- (void)startCpr;
- (void)retire;                                     // cambio di tema: ferma il metronomo di questo pannello
- (void)debugMetro:(NSDictionary *)q;                // verifica da Mac del metronomo (metro?…)
@end
