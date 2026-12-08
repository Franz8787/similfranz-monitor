// similFranz Monitor — layout "DAE": defibrillatore semiautomatico generico ORIGINALE per l'accesso pubblico
// (non riproduce alcun dispositivo in commercio). ANDROID (DAE generico 21/11, portato 04/12): paraurti giallo e frontale
// grafite; tre passi numerati in colonna con i loro comandi (1 accendi, 2 collega le placche, 3 scarica), schermo con le
// istruzioni a testo e il riscontro della RCP, spia "non toccare", altoparlante, tasto Bambino discreto, presa delle placche
// sul fianco destro con la spina (dentro la tela 4:3: l'iPad non ha le fasce laterali). Niente allarmi da monitor né bip.
#import <UIKit/UIKit.h>
#import "AltLayout.h"

@interface GenericAedView : UIView <SFAltLayout>
@property (nonatomic, copy) void (^onLayoutMenu)(void);
@property (nonatomic, copy) void (^onInfo)(void);
@property (nonatomic, copy) void (^onVolumes)(void);
- (BOOL)tapKey:(NSString *)key;
@end
