// similFranz Monitor — finestra «Trend» e aiuti per le funzioni cliniche aggiunte su Android (porting di SFTrendView.kt, 22/11).
//  - SFTrendView (IN-14): TABELLA (una riga ogni 1/5/15 min) e GRAFICO (FC, SpO2, ART S/D/M e NIBP, FR ed EtCO2, T1/T2, PVC)
//    dai numeri che il cuore registra ogni 5 s (-[SimulationState trendSince:step:], richiesta al cuore). Tasti T-TAB, T-GRA,
//    T-1, T-5, T-15, T-CHIUDI (anche per le prove da Mac). Colori del layout con SFTrendPalette.
//  - SFLongPress (IN-12): tocco lungo (2,5 s) su traccia/riquadro = «controllo e sistemo» il sensore (resolve_technical).
//  - SFTechKindFor / SFTryResolveTech: distrattore tecnico attivo del parametro e sua risoluzione.
//  - SFArtLineStatus (IN-03): stato della linea arteriosa (ZERO IN CORSO, AZZERARE, VERIFICARE LINEA) o nil.
#import <UIKit/UIKit.h>
@class SimulationState, SLSnapshot;

@interface SFTrendPalette : NSObject
@property (nonatomic, strong) UIColor *bg, *panel, *text, *sub, *grid, *accent, *hr, *spo2, *art, *nibp, *co2, *rr, *temp, *cvp;
+ (instancetype)icu;                         // colori dell'ICU (sfondo nero)
@end

@interface SFTrendView : UIView
- (instancetype)initWithFrame:(CGRect)frame state:(SimulationState *)state palette:(SFTrendPalette *)pal onClose:(void (^)(void))onClose;
- (void)tap:(NSString *)key;                 // T-TAB, T-GRA, T-1, T-5, T-15, T-CHIUDI
- (void)close;
- (void)refresh;
@end

// apre/chiude la finestra nel contenitore (secondo tocco = chiude). Ritorna la vista aperta (nil = chiusa).
SFTrendView *SFTrendToggle(UIView *host, CGRect frame, SimulationState *state, SFTrendPalette *pal, SFTrendView *current, void (^onClose)(void));
// righe del trend dal cuore (vuoto se il cuore non ha ancora trendSince:step:)
NSArray<NSDictionary *> *SFTrendRows(SimulationState *state, double since, NSInteger step);

NSString *SFTechKindFor(NSString *param, SLSnapshot *s);
BOOL SFTryResolveTech(SimulationState *state, NSString *param);
NSString *SFArtLineStatus(SLSnapshot *s);

// tocco lungo su un tasto (di solito l'area trasparente di una traccia/riquadro): action dopo `seconds`.
// Dopo un tocco lungo il TouchUpInside dello stesso tocco va ignorato: SFLongPressFired(b) dice se è appena scattato (e lo azzera).
void SFLongPressAttach(UIButton *b, NSTimeInterval seconds, void (^action)(void));
BOOL SFLongPressFired(UIButton *b);
