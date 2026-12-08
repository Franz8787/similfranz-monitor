// similFranz Controller — metronomo RCP per l'istruttore (05/12), dentro «Come vedi l'RCP?» con la RCP in corso.
//  - striscia nel pannello RCP: LED che lampeggia al ritmo scelto, ritmo, audio sì/no, «Metronomo e misura»;
//  - foglio «Metronomo RCP»: LED grande, ritmo 80–140/min (fascia verde 100–120), clic audio dall'altoparlante del
//    controller (spento di base), «Batti il tempo» che misura la frequenza dei partecipanti, «Riporta al monitor»
//    (set_cpr_quality {rate_cpm}) e «Aggiorna di continuo» (al monitor ogni 4 battiti, al più ogni 2 s);
//  - il LED gira con CADisplayLink solo se è a schermo e la RCP è in corso; l'audio è un PCM di un battito in loop
//    (AVAudioPlayer, tempo esatto senza timer) e si ferma da solo quando la RCP si ferma.
#import <UIKit/UIKit.h>
@class CtlModel;

@interface CtlMetronome : NSObject
- (instancetype)initWithModel:(CtlModel *)m width:(CGFloat)w;
@property (nonatomic, copy) BOOL (^observing)(void);
@property (nonatomic, copy) BOOL (^cprActive)(void);
@property (nonatomic, readonly) UIView *strip;        // 600 × 48, va nella carta del pannello RCP
- (void)showSheetOver:(UIView *)card;                 // foglio grande sulla carta del pannello (stessa cornice)
- (void)hideSheet;
- (void)update:(BOOL)panelVisible;                    // a ogni refresh / chiusura del pannello
- (void)debug:(NSDictionary<NSString *, NSString *> *)q;
- (void)retire;                                       // cambio di tema: la regia si ricostruisce, questo si ferma
@end
