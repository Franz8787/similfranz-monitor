// similFranz Controller — unico suono del controller: il «cia-clack» della scarica (al posto della vibrazione, che l'iPad non
// ha), a ogni scarica di defibrillazione e cardioversione. Niente per il pacing. File nel bundle: shock.wav.
#import <Foundation/Foundation.h>
@interface CtlSound : NSObject
+ (void)prepare;          // precarica (all'avvio)
+ (void)shock;
@end
