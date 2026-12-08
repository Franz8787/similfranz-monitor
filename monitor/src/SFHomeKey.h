// SimulaFranz_Monitor — tasto Home fisico = SCARICA (richiesta utente 04/12/2026, come il tasto del guscio Android).
// Con l'app monitor in primo piano l'app chiede a SpringBoard di girarle il tasto Home (SpringBoardServices,
// SBSSetInterceptsMenuButtonForever): una pressione = SCARICA (dopo 0,45 s, per distinguerla da tre pressioni),
// tre pressioni ravvicinate (ognuna entro 0,45 s dalla precedente) = Home normale. Nessun modulo dentro SpringBoard.
// Il pacing non c'entra. Uscendo dal primo piano l'intercettazione si toglie sempre.
#import <UIKit/UIKit.h>

@interface SFHomeKey : NSObject
+ (void)activate:(BOOL)on;          // chiamato all'entrata/uscita dal primo piano
+ (void)pressDown;                  // tasto premuto (evento consegnato da SpringBoard)
+ (void)pressUp;                    // tasto rilasciato
+ (void)physicalDown;                // tasto Home giù (dal modulo di SpringBoard)
+ (void)physicalUp;                  // tasto Home su
+ (void)exitWarning;                 // 2ª pressione: «Premi ancora Home per uscire»
+ (void)shock;
@end
