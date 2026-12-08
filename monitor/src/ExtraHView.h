// similFranz Monitor — layout "extraH": monitor-defibrillatore preospedaliero ORIGINALE (non riproduce alcun
// dispositivo in commercio: disposizione dei tasti, colori, proporzioni e testi sono di similFranz).
//   a sinistra   le prese dei sensori (ECG, SpO2, NIBP, CO2, TEMP e, staccata, PLACCHE: SFSocketPanel, cavi verso
//                sinistra; si collegano e si staccano anche a dispositivo spento) e i tasti ACCENSIONE / MENU
//   al centro    lo schermo: tracce ECG / pletismografia / CO2, numerici, riquadro della terapia elettrica
//   sotto        MONITORAGGIO (NIBP, allarmi, derivazione) e PACER (frequenza, uscita, modo, avvio)
//   a destra     il defibrillatore: modo, analisi, poi 1 energia, 2 carica, 3 scarica (tasto tondo con anello-spia)
// MENU del dispositivo: ECG a 12 derivazioni, trasmissione simulata alla Centrale Operativa, volumi.
// Il menu ☰ dell'istruttore (layout, controller, volumi) lo gestisce MonitorViewController (menuButtonFrame).
// Frontale digitale pensato per un guscio stampato in 3D.
#import <UIKit/UIKit.h>
#import "AltLayout.h"

@interface ExtraHView : UIView <SFAltLayout>
@property (nonatomic, copy) void (^onLayoutMenu)(void);
@property (nonatomic, copy) void (^onInfo)(void);
@property (nonatomic, copy) void (^onVolumes)(void);
- (BOOL)tapKey:(NSString *)key;      // tocco simulato di un tasto (verifica da Mac, debugTap e autotest)
@end
