// SimulaFranz_Monitor — schermata principale del monitor multiparametrico simulato.
#import <UIKit/UIKit.h>
@class SimulationState;

@interface MonitorViewController : UIViewController
- (instancetype)initWithState:(SimulationState *)state;
// Informazioni tecniche mostrate nel pannello (i)
@property (nonatomic, copy) NSString *(^pinProvider)(void);
@property (nonatomic) uint16_t serverPort;
// Stato dei collegamenti per il pannello (i): version, directName, directOn, directError, peers, controller
@property (nonatomic, copy) NSDictionary *(^linkInfo)(void);
@property (nonatomic, copy) NSString *serverStatus;
// "Azzera e spegni" dal menu del monitor: stessa azione del controller (chiude lo scenario a fasi, nuova sessione del registro)
@property (nonatomic, copy) void (^onResetScenario)(void);   // es. "attivo" o messaggio d'errore
- (void)debugSplash:(NSString *)query;   // splash?static=1 | off=1 | (niente = animazione)
- (void)runSelfTest;
- (void)saveShot:(NSString *)name;
- (void)debugTap:(NSString *)key;       // tocco simulato del discente (verifica da Mac): tasto del layout o del cassetto   // screenshot in Caches/selftest/<name>.png
- (void)runSelfTestExtraH;  // layout originale extraH
- (void)runSelfTestDae;     // layout originale DAE
- (void)runDeviceSelfTest:(NSString *)layout title:(NSString *)title after:(NSDictionary *)restore;   // autotest generico di un layout
@property (nonatomic, strong) id sessionLog;   // SFSessionLog del controller API (lo imposta AppDelegate): SFEcg12Tx
#ifndef SF_PUBLIC           // repliche di dispositivi in commercio: solo nella versione privata
- (void)runSelfTestalcuni dispositivi;
- (void)runSelfTestD3;
- (void)runSelfTestalcuni dispositivi;
- (void)runSelfTestTouch;   // DAE + tocco operatore in ogni layout: messaggi nello stile del dispositivo + screenshot
- (void)runSelfTestAed;   // autotest del defibrillatore + screenshot in Caches
#endif
@end
