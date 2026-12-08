// similFranz Controller — 12 derivazioni TRASMESSO dal monitor alla Centrale Operativa (05/12/2026).
// La regia fa da centrale: «Analizza ECG» apre il responso calcolato dall'ISTANTANEA della trasmissione (campo "snap" della
// voce del registro ecg12_tx: ritmo, FC, morfologia, misure e referto della carta acquisita), non dallo stato di adesso.
// Il responso è simulato, per la formazione: ritmo, frequenza, regolarità, PR/QRS/QT(c), asse, reperti ST e morfologia,
// miniature della derivazione tipica (CtlEcgThumb) e una conclusione «come il cardiologo al telefono».
// Dal responso si risponde: «Centralizzare il paziente» / «Non centralizzare il paziente» + indicazione libera facoltativa.
#import <UIKit/UIKit.h>

// Analisi. snap = istantanea della trasmissione (o, se manca, lo stato del monitor visto dalla regia); fallback = dati letti
// dal testo della voce (fc, interp, ecg). Risultato: rows @[@[voce, valore]], measNote, findings @[testo], thumbs
// @[@[gruppo, valore, sigla]], headline, conclusion, advice («Centralizzare il paziente» / «Non centralizzare il paziente» / nil).
NSDictionary *CtlTx12Analyze(NSDictionary *snap, NSDictionary *fallback);
NSDictionary *CtlTx12MorphFromLabel(NSString *label);     // etichetta della morfologia (testo della voce) → campi ecg_morphology

extern BOOL CtlTypeOld;               // verifica da Mac: comportamento di prima (correzione automatica, refresh pieno) per il confronto
extern NSString *const CtlTx12Yes;      // «Centralizzare il paziente»
extern NSString *const CtlTx12No;       // «Non centralizzare il paziente»

// Responso a tutto schermo sopra la regia (si chiude con «Chiudi» o toccando fuori)
@interface CtlTx12Report : UIView
- (instancetype)initWithAnalysis:(NSDictionary *)a subtitle:(NSString *)sub source:(NSString *)source;
@property (nonatomic, copy) void (^onReply)(NSString *decision, NSString *note);
@property (nonatomic, copy) void (^onClose)(void);
- (void)openIn:(UIView *)host;
- (void)close;
- (void)debugReply:(NSString *)decision note:(NSString *)note;     // verifica da Mac
- (UITextField *)noteField;                                         // verifica da Mac (prova di battitura)
@end
