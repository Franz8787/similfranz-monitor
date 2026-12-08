// similFranz Controller — elementi comuni dell'interfaccia: colori, carte, pulsanti, riga di regolazione di un parametro.
#import <UIKit/UIKit.h>

static inline UIColor *CtlRGB(CGFloat r, CGFloat g, CGFloat b) { return [UIColor colorWithRed:r green:g blue:b alpha:1]; }
// TEMA (05/12): scuro (di serie, identico a prima) o chiaro, scelto dal menu ☰ e ricordato (NSUserDefaults «sf_theme»).
// Tutti i colori dell'app passano da questi gettoni: CTL_T(scuro, chiaro) vale al momento in cui la vista viene costruita;
// al cambio di tema la regia si ricostruisce da capo (CtlThemeSet). Niente colori fissi nei file: solo gettoni.
extern BOOL CtlLight;
void CtlThemeLoad(void);                    // all'avvio, prima di costruire le viste
void CtlThemeSet(BOOL light);               // salva e ricostruisce subito l'interfaccia (AppDelegate)
#define CTL_T(dark, light) (CtlLight ? (light) : (dark))
// Tema chiaro (OKLCH, vedi PROGETTO_LAYOUT_CONTROLLER.md § Temi): neutri freddi nella tinta dell'accento (h 252, croma 0,002-0,022),
// carte bianche, un solo accento blu; clinici a luminosità percepita uguale (L 51-53 %), stati più saturi e separati per tinta.
// Contrasto AA (≥ 4,5:1 testo, ≥ 3:1 testo grande) verificato dall'audit «contrasto».
#define CTL_BG     CTL_T(CtlRGB(0.035, 0.045, 0.060), CtlRGB(0.942, 0.956, 0.973))    // pagina
#define CTL_CARD   CTL_T(CtlRGB(0.085, 0.105, 0.135), CtlRGB(1.000, 1.000, 1.000))    // carte (chiaro: bianco puro)
#define CTL_CARD2  CTL_T(CtlRGB(0.130, 0.155, 0.195), CtlRGB(0.897, 0.918, 0.942))    // elementi in rilievo dentro le carte
#define CTL_NAVY_A(a) [UIColor colorWithRed:0.120 green:0.185 blue:0.257 alpha:(a)]   // inchiostro blu-notte dei neutri (separatori, veli, ombre del chiaro)
#define CTL_LINE   CTL_T([UIColor colorWithWhite:1 alpha:0.09], CTL_NAVY_A(0.14))
#define CTL_HAIR(a) CTL_T([UIColor colorWithWhite:1 alpha:(a)], CTL_NAVY_A(MIN(0.5, (a) * 0.8 + 0.05)))  // bordi, separatori, binari
#define CTL_SCRIM(a) CTL_T([UIColor colorWithWhite:0 alpha:(a)], CTL_NAVY_A(MIN(0.28, (a) * 0.5)))  // velo sotto i fogli
#define CTL_INK    CTL_T(CtlRGB(0.94, 0.96, 0.98), CtlRGB(0.087, 0.116, 0.150))
#define CTL_INK2   CTL_T(CtlRGB(0.66, 0.71, 0.77), CtlRGB(0.279, 0.317, 0.360))
#define CTL_INK3   CTL_T(CtlRGB(0.52, 0.57, 0.63), CtlRGB(0.355, 0.393, 0.438))       // più chiaro (contrasto AA anche per le didascalie piccole)
#define CTL_TINT   CTL_T(CtlRGB(0.04, 0.52, 1.00), CtlRGB(0.005, 0.376, 0.756))        // azzurro di sistema: tutto ciò che si tocca
#define CTL_GREEN  CTL_T(CtlRGB(0.19, 0.82, 0.35), CtlRGB(0.147, 0.465, 0.120))
#define CTL_RED    CTL_T(CtlRGB(1.00, 0.27, 0.23), CtlRGB(0.682, 0.085, 0.061))
#define CTL_ORANGE CTL_T(CtlRGB(1.00, 0.62, 0.04), CtlRGB(0.690, 0.260, 0.028))        // sola osservazione, tasti armati
#define CTL_YELLOW CTL_T(CtlRGB(1.00, 0.84, 0.04), CtlRGB(0.669, 0.381, 0.000))        // IN ATTESA (nel chiaro: ambra pulita, testo ≥ 4,5:1 sul bianco)
#define CTL_YELLOW_FILL CTL_T(CTL_YELLOW, CtlRGB(0.965, 0.597, 0.083))                  // IN ATTESA per pieni e bordi (chiaro: ambra di sistema, testo scuro)
#define CTL_AMBER  CTL_T(CtlRGB(1.00, 0.69, 0.13), CtlRGB(0.611, 0.316, 0.010))        // attenzione dell'istruttore (silenziato, comanda un altro, in pausa)
#define CTL_ON_LIGHT CtlRGB(0.04, 0.07, 0.05)                                       // testo scuro sui fondi chiari pieni
#define CTL_ON_DARK  [UIColor whiteColor]                                           // testo bianco sui fondi scuri pieni
#define CTL_ON_FILL  CTL_T(CTL_ON_LIGHT, CTL_ON_DARK)                             // icone e testo sui pieni colorati (arancio, verde, ambra)
#define CTL_ON_BATT  CTL_T(CtlRGB(0.05, 0.07, 0.09), CTL_ON_DARK)                     // fulmine sulla batteria in carica
#define CTL_LED_OK   CTL_T(CTL_GREEN, CtlRGB(0.222, 0.704, 0.342))                       // LED del metronomo: nel chiaro più luminosi (non sono testo)
#define CTL_LED_WARN CTL_T(CTL_ORANGE, CtlRGB(0.910, 0.449, 0.112))
// colori sullo schermo del monitor nei disegni dei layout: lo schermo resta scuro in tutti e due i temi
#define CTL_SCR_HR   CtlRGB(0.20, 1.00, 0.35)
#define CTL_SCR_SPO2 CtlRGB(0.20, 0.90, 1.00)
#define CTL_SCR_CO2  CtlRGB(1.00, 0.88, 0.20)
#define CTL_ON_WARN  CtlRGB(0.10, 0.08, 0.0)                                                     // testo sui tasti pieni gialli / ambra
#define CTL_ON_GREEN CTL_T(CtlRGB(0.04, 0.08, 0.04), [UIColor whiteColor])           // testo sui tasti pieni verdi
#define CTL_ON_ORANGE CTL_T(CtlRGB(0.10, 0.06, 0.0), [UIColor whiteColor])           // testo sui tasti pieni arancioni
// fondi e testi semantici (strisce, avvisi, barre)
#define CTL_STATUSBAR CTL_T(CtlRGB(0.06, 0.075, 0.10), CtlRGB(0.942, 0.956, 0.973))  // barra di stato in cima
#define CTL_WARN_BG   CTL_T(CtlRGB(0.24, 0.17, 0.02), CtlRGB(0.995, 0.949, 0.868))   // avviso ambra (avanzamento automatico, RCP manuale)
#define CTL_WARN_BG2  CTL_T(CtlRGB(0.26, 0.19, 0.02), CtlRGB(0.995, 0.949, 0.868))   // esito della scarica
#define CTL_WARN_BAR  CTL_T(CtlRGB(0.20, 0.17, 0.03), CtlRGB(0.995, 0.949, 0.868))   // piè con modifiche in attesa
#define CTL_WARN_MSG  CTL_T(CtlRGB(0.16, 0.14, 0.03), CtlRGB(0.995, 0.949, 0.868))   // striscia dei messaggi: IN ATTESA
#define CTL_WARN_LINK CTL_T(CtlRGB(0.22, 0.18, 0.03), CtlRGB(0.995, 0.949, 0.868))   // fascia del collegamento: ricollegamento
#define CTL_OBS_BG    CTL_T(CtlRGB(0.28, 0.19, 0.03), CtlRGB(1.000, 0.922, 0.861))   // fascia di sola osservazione
#define CTL_WARN_INK  CTL_T(CtlRGB(1.0, 0.9, 0.6), CtlRGB(0.431, 0.255, 0.030))         // testo sugli avvisi ambra
#define CTL_WARN_INK2 CTL_T(CtlRGB(1.0, 0.88, 0.6), CtlRGB(0.431, 0.255, 0.030))
#define CTL_WARN_INK3 CTL_T(CtlRGB(1.0, 0.9, 0.55), CtlRGB(0.431, 0.255, 0.030))        // IN ATTESA nella striscia dei messaggi
#define CTL_OBS_INK   CTL_T(CtlRGB(1.0, 0.85, 0.5), CtlRGB(0.525, 0.217, 0.035))        // testo della fascia di sola osservazione
#define CTL_INFO_BG   CTL_T(CtlRGB(0.05, 0.12, 0.21), CtlRGB(0.900, 0.948, 0.999))    // carte azzurre (12D trasmesso, voce del DAE)
#define CTL_INFO_BG2  CTL_T(CtlRGB(0.03, 0.15, 0.28), CtlRGB(0.900, 0.948, 0.999))
#define CTL_INFO_INK  CTL_T(CtlRGB(0.78, 0.90, 1.0), CtlRGB(0.062, 0.296, 0.572))
#define CTL_INFO_INK2 CTL_T(CtlRGB(0.70, 0.84, 1.0), CtlRGB(0.062, 0.296, 0.572))
#define CTL_INFO_MSG  CTL_T(CtlRGB(0.62, 0.82, 1.0), CtlRGB(0.062, 0.296, 0.572))       // messaggio «i» nella striscia
#define CTL_INFO_BTN  CTL_T(CtlRGB(0.45, 0.72, 1.0), CtlRGB(0.062, 0.296, 0.572))
#define CTL_INFO_PULSE CTL_T(CtlRGB(0.55, 0.80, 1.0), CtlRGB(0.005, 0.376, 0.756))     // bordo che pulsa sulla carta del 12D
#define CTL_ERR_BG    CTL_T(CtlRGB(0.30, 0.06, 0.05), CtlRGB(0.995, 0.917, 0.909))
#define CTL_ERR_INK   CTL_T(CtlRGB(1.0, 0.75, 0.72), CtlRGB(0.593, 0.106, 0.092))
#define CTL_WARN_RED  CTL_T(CtlRGB(1.0, 0.62, 0.58), CtlRGB(0.661, 0.139, 0.119))      // testo rosso tenue (ritmo d'arresto, ✕)
#define CTL_THUMB_BG  CTL_T(CtlRGB(0.03, 0.05, 0.06), CtlRGB(1.000, 0.969, 0.967))  // miniature ECG: nel chiaro carta ECG rosata
#define CTL_THUMB_INK CTL_T(CTL_GREEN, CtlRGB(0.114, 0.144, 0.179))                     // traccia delle miniature
#define CTL_THUMB_GRID(a) CTL_T([UIColor colorWithWhite:1 alpha:(a)], [UIColor colorWithRed:0.85 green:0.25 blue:0.25 alpha:(a) * 2.2])
#define CTL_THUMB_LABEL CTL_T([UIColor colorWithWhite:1 alpha:0.55], CtlRGB(0.619, 0.173, 0.173))
#define CTL_SCREEN    CTL_T(CtlRGB(0.02, 0.03, 0.04), CtlRGB(0.105, 0.135, 0.169))     // schermo nei disegni dei layout (resta scuro: è un monitor)
#define CTL_SCREEN_IN CTL_T(CtlRGB(0.16, 0.19, 0.23), CtlRGB(0.827, 0.847, 0.871))
#define CTL_SHADE(a)  CTL_T([UIColor colorWithWhite:0 alpha:(a)], [UIColor colorWithWhite:1 alpha:(a) * 1.4])  // pannellino sotto una scritta su immagine
#define CTL_SELECTED CTL_T(CTL_CARD2, CtlRGB(0.930, 0.956, 0.983))                  // tessera scelta: nel chiaro velo dell'accento al 7 %
#define CTL_TRACK     CTL_T(CtlRGB(0.130, 0.155, 0.195), CtlRGB(0.796, 0.822, 0.853))   // binario dei cursori (parte vuota)
#define CTL_CARD_SHADOW CtlRGB(0.120, 0.185, 0.257)                                   // ombra delle carte nella tinta dei neutri (solo tema chiaro)
#define CTL_VIDEO_BG  [UIColor blackColor]                                           // riquadro del video della Sala: nero in tutti e due i temi
#define CTL_VIDEO_INK [UIColor whiteColor]
#define CTL_SCROLL_IND CTL_T(UIScrollViewIndicatorStyleWhite, UIScrollViewIndicatorStyleBlack)
#define CTL_KEYBOARD  CTL_T(UIKeyboardAppearanceDark, UIKeyboardAppearanceLight)
// colori dei parametri = convenzioni dei monitor
// (identici al monitor dei discenti e alla regia web: lo stesso parametro ha lo stesso colore nelle tre schermate;
//  nel tema chiaro restano riconoscibili ma più scuri, per il contrasto su fondo chiaro)
#define CTL_HR     CTL_T(CtlRGB(0.20, 1.00, 0.35), CtlRGB(0.090, 0.477, 0.251))
#define CTL_BP     CTL_T(CtlRGB(1.00, 0.23, 0.19), CtlRGB(0.693, 0.224, 0.244))
#define CTL_NIBP   CTL_T(CtlRGB(0.94, 0.33, 0.48), CtlRGB(0.654, 0.240, 0.410))
#define CTL_SPO2   CTL_T(CtlRGB(0.20, 0.90, 1.00), CtlRGB(0.053, 0.452, 0.584))
#define CTL_CO2    CTL_T(CtlRGB(1.00, 0.88, 0.20), CtlRGB(0.535, 0.397, 0.094))
#define CTL_TEMP   CTL_T(CtlRGB(0.80, 0.62, 1.00), CtlRGB(0.483, 0.299, 0.706))
#define CTL_W 1024.0
#define CTL_H 768.0

UIColor *CtlReadable(UIColor *ink, UIColor *bg, CGFloat min);   // l'inchiostro schiarito (fondo scuro) o scurito (fondo chiaro) fino al contrasto min
UIColor *CtlFillForWhite(UIColor *c);     // tema scuro: il pieno scurito quanto basta per il testo bianco a 4,6:1
UIColor *CtlOver(UIColor *c, CGFloat a, UIColor *bg);   // c ad alfa a su bg, opaco
UIColor *CtlWash(UIColor *c, CGFloat p);               // colore al p (0-1) sul bianco, opaco (fondi tinti del tema chiaro)
UIView *CtlCard(CGRect frame);                          // carta: nel tema chiaro bianca con ombra leggera
UILabel *CtlLabel(CGRect frame, NSString *text, CGFloat size, BOOL bold, UIColor *color);
// scala unica dei caratteri della regia (0.88: testi più piccoli, tasti e tessere più ariosi); la usano tutti i UIFont dell'app
CGFloat CtlFS(CGFloat size);
UIFont *CtlDigits(CGFloat size, BOOL bold);            // cifre a larghezza fissa (i numeri non "ballano")
double CtlLuma(UIColor *c);                             // luminanza relativa (WCAG): sopra 0,4 il testo va scuro
UILabel *CtlPill(NSString *text, UIColor *fill);        // pillola di stato: testo MAIUSCOLO 10 pt, fondo pieno
NSString *CtlVersionShown(void);                        // versione dell'app (CFBundleShortVersionString)
extern BOOL CtlFitLog;

// riquadro tratteggiato (stato «in attesa» come FORMA, non come colore)
@interface CtlDashBox : UIView
- (instancetype)initWithFrame:(CGRect)frame color:(UIColor *)color;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic) CGFloat radius;
@end

// Schede di NAVIGAZIONE in colonne uguali (sostituisce UISegmentedControl, che tronca i titoli): fondo carta, quella aperta in
// rilievo con testo bianco e linea azzurra di 3 pt in basso. ValueChanged al tocco, come UISegmentedControl.
@interface CtlTabs : UIControl
- (instancetype)initWithFrame:(CGRect)frame titles:(NSArray<NSString *> *)titles;
@property (nonatomic) NSInteger selectedSegmentIndex;
@end

// Elenco che scorre anche partendo con il dito sopra un pulsante (di norma un pulsante "trattiene" il tocco).
@interface CtlScrollView : UIScrollView
@end

// Filled = tasto d'azione pieno (Applica, Avvia, conferme critiche); Chosen = la SCELTA attuale fra più tasti (ritmo, Subito/Prepara,
// insorgenza…): nel tema scuro è identica a Filled, nel chiaro è «tinted» (fondo del colore al 13 %, testo e filo nel colore),
// come le scelte delle app di sistema: i pieni restano solo per le azioni.
typedef NS_ENUM(NSInteger, CtlButtonStyle) { CtlButtonFilled, CtlButtonTinted, CtlButtonQuiet, CtlButtonChosen };

// Pulsante con risposta al tocco (si abbassa di tono mentre è premuto) e tre stili.
@interface CtlButton : UIButton
+ (instancetype)buttonWithTitle:(NSString *)title style:(CtlButtonStyle)style color:(UIColor *)color frame:(CGRect)frame
                         target:(id)target action:(SEL)action;
- (void)setStyle:(CtlButtonStyle)style color:(UIColor *)color;
- (UIColor *)inkColor;      // colore del testo per lo stile attuale (contrasto garantito)
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic) NSInteger maxLines;      // righe ammesse per il testo (default 2)
// Icona disegnata (nessuna emoji): nome fra quelli di CtlIcon. sopra = YES: icona sopra il testo; NO: a sinistra.
- (void)setIcon:(NSString *)name above:(BOOL)above;
@property (nonatomic) CGFloat padLeft;         // spazio in più a sinistra del testo (es. striscia colorata), default 0
@property (nonatomic) CGFloat minFont;         // il testo di un comando non scende sotto (default 13 pt)
// esito del comando SUL tasto toccato: «…» in invio, ✓ eseguito (1,5 s), ✕ non arrivato (fino al tocco successivo)
- (void)fbSending;
- (void)fbDone:(BOOL)ok;
- (void)fbClear;
// etichetta fissa in alto a sinistra (SUBITO, IN ATTESA; icon = "lock" in sola osservazione); nil = nessuna
- (void)setTag:(NSString *)text fill:(UIColor *)fill icon:(NSString *)icon;
// miniatura in alto a tutta larghezza (figurine della morfologia ECG): il testo sta sotto. nil = nessuna
- (UIImageView *)setThumb:(UIImage *)img height:(CGFloat)h;
@end

// Icone vettoriali monocromatiche: pause, play, bell, bell.slash, gauge (NIBP), cpr, lungs, tap, monitor, plus, next, stop, trash,
// ecg, pads, finger, artline, co2, thermo, cuff, power, bolt, camera, lock, info, more, speaker.0/1/2/slash (altoparlante con onde),
// signal.0…3 (tacche del segnale), tablet, share, doc
UIImage *CtlIcon(NSString *name, CGFloat size, UIColor *color);

// Riga di regolazione: titolo, valore grande, cursore con − e + ai lati.
// onChange(valore, definitivo): definitivo = NO mentre si trascina, YES al rilascio o con − / +.
@interface CtlParamRow : UIView
- (instancetype)initWithFrame:(CGRect)frame title:(NSString *)title unit:(NSString *)unit color:(UIColor *)color
                          min:(double)min max:(double)max step:(double)step decimals:(NSInteger)decimals;
@property (nonatomic, readonly) double value;
@property (nonatomic, readonly) BOOL dragging;
@property (nonatomic, copy) void (^onChange)(double value, BOOL final);
- (void)showValue:(double)value pending:(BOOL)pending;     // dal modello (ignorato mentre si trascina)
- (void)setNote:(NSString *)note;                          // riga piccola sotto il titolo (es. "→ 45 in 11 s")
- (void)setTitle:(NSString *)title;                        // es. «FC al ROSC» in arresto
- (void)debugSet:(double)value;                            // verifica da Mac: come un rilascio del cursore
@end
