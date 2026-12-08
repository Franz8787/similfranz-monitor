// similFranz Monitor — aggiornamento con un clic da GitHub (05/12/2026), vedi SFNetUpdate.h.
// All'avvio (dopo 25 s, al massimo una volta al giorno, mai con uno scenario avviato) e dal menu ☰ › Aggiornamenti:
// «Aggiornamento disponibile x.y.z» con le novità e «Aggiorna» -> scarica (con avanzamento) i pacchetti di Controller e
// Pocket, che restano sul monitor per i controller collegati (meccanismo «Installa ora» di sempre), poi il monitor stesso,
// che l'aiutante root installa (dpkg -i, uicache, riapertura, ritorno alla versione di prima se la nuova non parte).
// Edizione privata: menu ☰ › Aggiornamenti › «Chiave della repository privata» (una volta sola, mai nei sorgenti).
#import <UIKit/UIKit.h>
@class APIController;

@interface SFMonitorUpdater : NSObject
+ (instancetype)shared;
@property (nonatomic, strong) APIController *api;
@property (nonatomic, copy) NSString *repo, *edition, *version;
- (void)appStarted;                    // conferma d'avvio per l'aiutante, esito dell'ultimo aggiornamento, controllo automatico
- (void)showMenu;                      // ☰ › Aggiornamenti
- (void)checkInteractive:(BOOL)interactive;
- (NSString *)menuSubtitle;
- (void)runPendingForTest;        // solo build di prova: come il tocco su «Aggiorna»
@end
