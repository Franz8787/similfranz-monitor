// similFranz Controller — tasti fisici del volume: «Di quale dispositivo vuoi variare il volume?» (05/12/2026).
// Collegato a un monitor (stage Ready), la PRIMA pressione di + o − non cambia il volume del controller e non mostra il
// riquadro di sistema: si apre il pannello a tema con «Questo controller» / «Monitor (<nome>)» / Annulla; il verso del tasto
// si applica subito al dispositivo scelto. La scelta vale per FINESTRA_S = 6 s dall'ultima pressione: le pressioni seguenti
// agiscono sullo stesso dispositivo senza chiedere, con un piccolo indicatore (nome + barra + %). Dopo 6 s si richiede.
// Se a pannello aperto si continua a premere senza scegliere, vale «Questo controller» (dalla 2ª pressione in poi).
//  - controller: volume di uscita dell'iPad (cursore di MPVolumeView fuori schermo), passi di 1/16 ≈ 6 %;
//  - monitor: comando set_tablet_volume (volume di sistema del tablet monitor, lo stesso del controller Android), passi di 6 %.
// Rilevamento: KVO su AVAudioSession.outputVolume (sessione attiva, la prepara CtlSound); i ritorni al valore di prima fatti
// da qui sono riconosciuti e ignorati. Nessun timer a riposo: la finestra è un confronto di orari alla pressione.
// Limiti di iOS: a volume 0 % il tasto − non genera nulla, a 100 % il tasto + nemmeno: per questo, collegati, il volume del
// controller resta al massimo a 94 % (15/16). In sola osservazione la voce Monitor è bloccata con il motivo; un comando
// rifiutato dal monitor compare nell'indicatore in ambra (mai come riuscito). Scollegati: niente pannello, i tasti fanno come sempre (riquadro di sistema).
#import <UIKit/UIKit.h>
@class CtlModel;

@interface CtlVolumeKeys : NSObject
+ (void)installWithModel:(CtlModel *)model;      // da AppDelegate, dopo makeKeyAndVisible
+ (void)simulate:(NSInteger)dir;
+ (void)themeChanged;                            // cambio di tema: l'indicatore si ricostruisce con i colori nuovi
// verifiche da Mac: simulafranz-controller://volkey?dir=up|down (pressione) · volkey?choose=controller|monitor (tocco nel pannello)
+ (void)debug:(NSDictionary<NSString *, NSString *> *)q;
@end
