// similFranz Monitor — menu dell'istruttore ☰ (porting di SFMonitorMenu.kt, Android 21-25/11).
// UN SOLO tasto ☰ in alto a sinistra in TUTTI i layout (sull'iPad dentro il 4:3: ogni layout può indicare il punto con
// -[SFAltLayout menuButtonFrame], altrimenti 4,4,48,48 compatto come nell'ICU). Pallino verde = controller collegato.
// Il menu: Controller ▸ · Layout ▸ (categorie Default / Personalizzati) · Volumi · Volume del tablet (− / +) ·
// Informazioni e collegamenti · Azzera lo scenario e spegni. Nome, versione, codice e scelta del layout stanno SOLO qui.
// Avvisi di 3 s «Controller collegato/scollegato: NOME»; fascia verde «RISPOSTA DELLA CENTRALE OPERATIVA» (15 s);
// «IN DIRETTA» della Sala: SFLiveBadge (SFLiveCam.h), già sopra tutta la finestra.
#import <UIKit/UIKit.h>
@class SoundEngine;

// chi apre il menu (MonitorViewController)
@protocol SFMonitorMenuHost <NSObject>
- (NSArray<NSString *> *)menuPeers;          // controller collegati (nomi)
- (NSString *)menuPin;                       // PIN a gruppi di 3 cifre
- (NSString *)menuLayoutShown;               // id del layout a schermo
- (void)menuChooseLayout:(NSString *)layoutId;
- (void)showVolumes;
- (void)showInfo;                            // apre (mai chiude) «Informazioni e collegamenti»
- (void)confirmResetScenario;
- (SoundEngine *)menuSound;
@end

@interface SFMenuButton : UIButton
@property (nonatomic) BOOL connected;        // pallino verde (ridisegna solo se cambia)
@property (nonatomic) BOOL compact;          // disegno più piccolo (barra superiore); area di tocco = frame intero (>= 44)
@end

@interface SFMonitorMenuPanel : UIView
- (instancetype)initWithHost:(UIView *)host owner:(id<SFMonitorMenuHost>)owner atLayouts:(BOOL)atLayouts;
- (void)close;
- (void)showRoot;
- (BOOL)tapIdent:(NSString *)ident;   // prove: tocco di una riga (MENU-LAYOUT, MENU-LC-default, MENU-L-extrah, MENU-VOLUMI…)
@end

// nome con cui il monitor compare nei controller e codice (deviceId); versione mostrata
NSString *SFMonitorName(void);
NSString *SFVersionShown(void);

// categorie dei layout e testo della categoria vuota: dal cuore (SFLayoutCatalog.h)
#import "SFLayoutCatalog.h"

// volume di SISTEMA dell'iPad (MPMusicPlayerController caricato a runtime; 16 passi come i tasti)
@interface SFTabletVolume : NSObject
+ (NSInteger)level;                          // 0…max, -1 = non disponibile
+ (NSInteger)max;
+ (void)setLevel:(NSInteger)v;
+ (NSInteger)percent;
+ (void)setPercent:(NSInteger)p;
@end

#define SF_MENU_TAG      7790
#define SF_TOAST_TAG     7791
#define SF_CENTRALE_TAG  7798

// avviso temporaneo in alto al centro (si impilano); alert = fondo rosso pieno, sostituisce il precedente
void SFMenuToast(UIView *host, NSString *text, BOOL ok, double seconds, BOOL alert);
// risposta della Centrale Operativa: fascia verde grande in alto, 15 s, lampeggia tre volte all'arrivo
void SFCentraleBanner(UIView *host, NSString *reply);
void SFCentraleDismiss(UIView *host);          // come il tasto «Ricevuto»
BOOL SFCentraleShown(UIView *host);
void SFCentraleTapOutside(UIView *host);      // verifica da Mac: tocco fuori dall'avviso
// «● IN DIRETTA»: lo mostra già SFLiveBadge (SFLiveCam.h, collegato in AppDelegate) sopra tutta la finestra.
