// similFranz Monitor — carta del 12 DERIVAZIONI e trasmissione simulata alla Centrale Operativa
// (porting di SFEcg12View.kt + SFEcg12Tx.kt, Android 22-25/11; ECG_12D.md). Il MODELLO 12D è del cuore (SFEcg12.h).
//  - SFEcg12Show: carta a tutto schermo (3×4 + striscia del ritmo II, 25 mm/s, 10 mm/mV, calibrazione 1 mV) con gli ULTIMI
//    10 s del motore delle curve. Disegnata UNA volta su un thread di sfondo in un'immagine (A5). «Chiudi» rosso in alto a
//    destra, «Trasmetti» verde (stile B) se c'è onTransmit; un tocco fuori dalla carta chiude. Manda ecg12_acquired al cuore.
//  - Dati: -[WaveformEngine capture12] del cuore (richiesta): oggetto con leads (12 serie NSArray<NSNumber> o NSData di
//    float, ordine I II III aVR aVL aVF V1…V6), fs, hr, paceAt, measures (SLEcgMeasures), reading (SLEcgReading),
//    electrodes. Finché manca: derivazioni ricavate da ecgAt:lead: (II e V).
//  - SFEcg12Tx: nessuna rete. Fasi attempt → connecting → connected → sending → done (tempi realistici), poi voce del
//    registro «12 derivazioni trasmesso a Centrale Operativa (…)» con tag ecg12_tx. Le risposte dell'istruttore (tag ecg12_rx)
//    arrivano con +newReplies e le mostra MonitorViewController (SFCentraleBanner + rxChime), solo sul layout che ha trasmesso.
#import <UIKit/UIKit.h>
@class SimulationState, WaveformEngine;

typedef NS_ENUM(NSInteger, SFEcg12Style) { SFEcg12StyleAlt = 0, SFEcg12StyleB = 1 };   // Alt = «12 DERIVAZIONI», B = intestazione estesa

@interface SFEcg12Record : NSObject
@property (nonatomic, readonly) int64_t wallMs;
@property (nonatomic, readonly) NSInteger hr;
@property (nonatomic, readonly, copy) NSString *interp, *morph;
@property (nonatomic, readonly) BOOL electrodes;
@property (nonatomic, readonly) NSMutableArray<NSString *> *sent;   // destinatari a cui è già stato trasmesso
// 05/12: istantanea al momento dell'acquisizione (ritmo, FC, morfologia, misure, referto) che va nel registro con la
// trasmissione (campo "snap" della voce ecg12_tx): la regia la analizza come farebbe la centrale
@property (nonatomic, copy) NSDictionary *snap;
- (NSString *)time;                                                 // HH:mm
@end

@interface SFEcg12View : UIView
@property (nonatomic, readonly) UIButton *txButton;                 // «Trasmetti» (ECG12-TX nelle prove), nil se assente
@property (nonatomic, readonly) SFEcg12Record *record;
- (void)close;
@end

// apre la carta sopra tutto (finestra di host) e registra il 12D; onTransmit riceve il 12D appena acquisito
SFEcg12View *SFEcg12Show(UIView *host, SimulationState *state, WaveformEngine *engine, SFEcg12Style style, NSString *layout,
                         void (^onTransmit)(SFEcg12Record *r), void (^onClose)(void));

@interface SFEcg12Tx : NSObject
// collegamenti (li imposta MonitorViewController): registro della sessione, suoni per fase, layout a schermo
@property (class, nonatomic, copy) BOOL (^log)(NSString *kind, NSString *text, NSString *tag);
@property (class, nonatomic, copy) BOOL (^logTx)(NSString *text, NSDictionary *snap);   // 05/12: voce ecg12_tx con l'istantanea
@property (class, nonatomic, copy) NSArray<NSDictionary *> *(^entriesSince)(NSInteger index);
@property (class, nonatomic, copy) NSInteger (^nextIndex)(void);
@property (class, nonatomic, copy) void (^sound)(NSString *phase);
@property (class, nonatomic, copy) NSString *(^currentLayout)(void);
+ (NSArray<NSString *> *)sites;                                     // @[@"Centrale Operativa"]
+ (NSArray<SFEcg12Record *> *)list:(SimulationState *)state;        // dal più recente (vuota dopo un azzeramento)
+ (NSArray<NSString *> *)newReplies;                                // risposte (ecg12_rx) arrivate dall'ultima chiamata
                                                                    // (05/12: su un altro layout restano in attesa, non si perdono)
+ (NSString *)logSent:(NSString *)site record:(SFEcg12Record *)r layout:(NSString *)layout;
@end

// una trasmissione: status(fase) a ogni passo (e ogni secondo finché è viva), done(ok) alla fine
@interface SFEcg12TxJob : NSObject
@property (nonatomic, readonly, copy) NSString *site, *phase;
@property (nonatomic, readonly) SFEcg12Record *record;
@property (nonatomic, readonly) BOOL active;
- (instancetype)initWithSite:(NSString *)site record:(SFEcg12Record *)r layout:(NSString *)layout
                      status:(void (^)(NSString *phase))status done:(void (^)(BOOL ok))done;
- (void)start;
- (void)cancel;
@end
