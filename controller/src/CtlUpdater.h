// similFranz Controller — aggiornamento con un clic da GitHub (05/12/2026), vedi SFNetUpdate.h (stesso file del Monitor).
// Basta internet su UN dispositivo: il controller con internet scarica anche il pacchetto del monitor (e del Pocket) e lo porta
// al monitor collegato sul collegamento diretto (POST /api/v1/update/upload, a pezzi); poi aggiorna sé stesso.
// Il canale segue l'edizione del MONITOR collegato (GET /api/v1/update: edition, repo), ricordata per quando non è collegato:
// monitor pubblico = repository pubblica senza chiave; monitor privato = repository privata con la chiave di QUESTO iPad.
// Controllo all'avvio (dopo 30 s, al massimo una volta al giorno) e da ☰ › Aggiornamenti; mai con uno scenario avviato.
// Nessuna riga in AppDelegate: l'avvio si aggancia da solo (+load), il modello lo dà il menu ☰ (o il controller della regia).
#import <UIKit/UIKit.h>
@class CtlModel;

@interface CtlUpdater : NSObject
+ (instancetype)shared;
- (void)showMenuWithModel:(CtlModel *)model;     // ☰ › Aggiornamenti
- (void)checkWithModel:(CtlModel *)model interactive:(BOOL)interactive;
@end
