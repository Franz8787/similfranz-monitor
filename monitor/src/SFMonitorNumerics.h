// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-state/src/main/kotlin/it/simulafranz/core/SFMonitorNumerics.kt (cuore Android) — back-port 04/12/2026
// ANDROID (numerici realistici 22/11)
// SimulaFranz_Monitor — i NUMERI che il monitor mostra ai partecipanti, calcolati come fa un monitor vero e non come un
// contatore: il cuore conosce il valore «vero» (impostato, in rampa), il monitor lo MISURA con medie e ritardi.
//  - FC: dagli intervalli R-R (media degli ultimi 8 battiti, 4 sotto 40/min), aggiornata al primo battito dopo almeno 1 s.
//  - PR del saturimetro: stesso metodo sulla frequenza del polso (FA: deficit di polso).
//  - SpO2: media breve (3 s) con latenza tecnica minima, aggiornata ogni 1 s.
//  - EtCO2 (respiro spontaneo): il valore di fine espirazione di ogni atto; FR: dagli ultimi 4 atti.
//  - PA cruenta: media degli ultimi ~4 s, aggiornata ogni 1,5 s.
//  - Temperatura: sonda lenta (costante ~20 s), aggiornata ogni 2 s, in decimi.
// Le CURVE seguono subito la fisiologia; questi sono solo i numeri «a schermo» (monitor_numerics nello stato).
// Uso: update a ogni istantanea con il tempo clinico (fermo in pausa). Se tra due chiamate passano più di 5 s i numeri si
// riallineano subito ai valori veri.
// iPad: tutte le finestre sono buffer circolari C a dimensione fissa (nessuna allocazione per chiamata). Non thread-safe:
// lo chiama SimulationState dentro il suo @synchronized.
#import <Foundation/Foundation.h>

@class SLSnapshot;

@interface SFMonitorNumerics : NSObject
// valori mostrati (-1 = non ancora calcolato)
@property (nonatomic, readonly) NSInteger hr, pr, spo2, etco2, rr, artS, artD, tempT;
@property (nonatomic, readonly) NSInteger cvp, temp2T;   // ANDROID (IN-13)
/** Riallinea tutto ai valori veri (reset, salto di tempo). */
- (void)settle:(SLSnapshot *)s;
/** s = istantanea con i valori veri; now = tempo clinico; hrTrue = frequenza dei QRS (pacing incluso). */
- (void)update:(double)now s:(SLSnapshot *)s hrTrue:(NSInteger)hrTrue irregular:(BOOL)irregular;
@end
