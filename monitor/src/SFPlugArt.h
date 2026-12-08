// similFranz Monitor — connettori realistici delle sonde (porting di SFPlugArt.kt + parte di SFSidePanel.kt, Android 22/11).
// SFPlugArt: SPINA MASCHIO INSERITA (testa sulla presa, gomito con collarino nel colore della sonda, pressacavo, cavo con
// curva naturale verso il bordo, ombra portata) oppure (female = YES) PRESA LIBERA (sede incassata, ghiera colorata,
// fondo concavo con la porta tipica della sonda). Varianti per sensore: "ecg" (rettangolare multipolare), "pads" (spina
// grossa con levetta e fulmine inciso), "nibp" (raccordo metallico), "etco2" (luer con tubicino trasparente), il resto
// circolare multipin ("spo2", "art", "temp", "cvp", "temp2").
// PRESTAZIONI (A5): disegno UNA volta in un'immagine (cache per sonda/colori/misura); a schermo solo layer.contents.
// Nessuna interazione (userInteractionEnabled = NO): il tocco lo riceve il tasto che la contiene.
//
// SFSocketPanel: colonna di prese DENTRO il layout 4:3 dell'iPad (su Android stavano nella fascia laterale sinistra, che
// sull'iPad non esiste). Ogni presa è un UIButton (accessibilityIdentifier "PLUG-<etichetta>") con la presa libera sempre
// visibile e la spina che compare quando la sonda è collegata; etichetta centrata sull'asse della presa.
// Regole Android (CN4, BugFix #2): un tocco collega, un secondo tocco stacca, anche a dispositivo SPENTO (SFPlugToggle).
#import <UIKit/UIKit.h>
@class SimulationState, SLSnapshot;

// codice colore della presa per sonda (come sulle prese vere)
UIColor *SFSideAccent(NSString *sensor);

@interface SFPlugArt : UIView
// cx = centro della presa (x, nella vista); d = diametro della ghiera; il centro verticale è a metà altezza.
// cableRight = NO: il cavo esce verso sinistra (bordo x 0); YES: verso destra (bordo destro della vista).
- (instancetype)initWithFrame:(CGRect)frame sensor:(NSString *)sensor accent:(UIColor *)accent cx:(CGFloat)cx d:(CGFloat)d
                    lightBody:(BOOL)lightBody cableTone:(UIColor *)cable female:(BOOL)female faceTone:(UIColor *)face
                   cableRight:(BOOL)cableRight;
@end

@interface SFSocketPanel : UIView
// labelColor = scritte sulla scocca; face = fondo della presa; cable = guaina dei cavi; lightBody = scocca chiara (ombre più tenui)
- (instancetype)initWithFrame:(CGRect)frame labelColor:(UIColor *)label socketFace:(UIColor *)face cable:(UIColor *)cable
                    lightBody:(BOOL)lightBody;
@property (nonatomic) BOOL cableRight;            // cavi verso destra (prese sul fianco destro); default NO
@property (nonatomic) CGFloat axisFraction;       // asse delle prese in frazione della larghezza (default 0.56)
@property (nonatomic) CGFloat topInset, bottomInset;   // margini interni (default 22 / 8)
@property (nonatomic) CGFloat maxDiameter;        // diametro massimo della ghiera (default 54)
@property (nonatomic, strong) UIFont *labelFont;  // default bold 11
// fila ORIZZONTALE (es. barra inferiore dell'ICU): celle da sinistra a destra, etichetta a sinistra della presa,
// cavo che scende verso il bordo inferiore dello schermo (cableDown punti sotto il centro della presa)
@property (nonatomic) BOOL horizontal;
@property (nonatomic) CGFloat labelWidth;         // solo orizzontale (default 26)
// Aggiunge una presa (dall'alto) e ridistribuisce. apart = staccata dalle altre, in fondo (es. cavo di terapia).
- (UIButton *)addSocket:(NSString *)sensor label:(NSString *)label accent:(UIColor *)accent apart:(BOOL)apart;
- (UIButton *)buttonForSensor:(NSString *)sensor;
// spina inserita (sonda collegata) o presa libera; cambia solo se serve
- (void)setConnected:(BOOL)on sensor:(NSString *)sensor;
// allinea tutte le prese allo snapshot (ecg, spo2, nibp, etco2, art, temp, pads, + cvp/temp2 se il cuore li ha)
- (void)syncWithSnapshot:(SLSnapshot *)s;
@end

// stato "collegato" di una sonda nello snapshot (anche cvp/temp2, protetti)
BOOL SFSensorConnected(SLSnapshot *s, NSString *sensor);
// tocco su presa/spina: collega se libera, stacca se inserita; funziona anche a dispositivo spento. Ritorna il nuovo stato.
BOOL SFPlugToggle(SimulationState *state, NSString *sensor);
