// similFranz Monitor — modulo FARMACI nel cuore (05/12/2026): punti d'aggancio usati da SimulationState*.m e APIController.
// Da chiamare con @synchronized(self) già acquisito (tranne +drugCatalog).
#import "SimulationState.h"

@interface SimulationState (Drugs)
- (BOOL)drugCommand:(NSString *)name cmd:(NSDictionary *)cmd;   // give_drug / stop_drug (NO = non è un comando farmaci)
- (void)drugsApply:(SLSnapshot *)s;                              // scostamenti nell'istantanea (prima della media del monitor)
- (void)drugFromDeviceEvent:(NSString *)text;                    // tasto evento farmaco del dispositivo (defib_event)
- (BOOL)drugFromQuickLog:(NSString *)text by:(NSString *)by;     // voce rapida «farmaco» del registro = give_drug (con lucchetto)
- (void)drugsTickAt:(double)now;                                 // conversioni, ri-sedazione
- (void)drugsReset;
- (void)drugsShift:(double)d;                                    // ripresa dopo la pausa
- (NSInteger)drugSys;                                            // PA effettiva (NIBP, perfusione)
- (NSInteger)drugDia;
- (NSDictionary *)drugsStateDict;                                // nil = nessun farmaco dato da quando è partita l'app
+ (NSArray<NSDictionary *> *)drugCatalog;
@end
