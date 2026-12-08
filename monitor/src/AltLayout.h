// similFranz Monitor — interfaccia comune dei layout dei dispositivi (alternativi al layout ICU).
#import <UIKit/UIKit.h>
@class SimulationState, SLSnapshot, WaveformEngine, SoundEngine;

@protocol SFAltLayout <NSObject>
- (instancetype)initWithFrame:(CGRect)frame state:(SimulationState *)state engine:(WaveformEngine *)engine sound:(SoundEngine *)sound;
@property (nonatomic, copy) void (^onLayoutMenu)(void);
@property (nonatomic, copy) void (^onInfo)(void);
@property (nonatomic, copy) void (^onVolumes)(void);      // menu › Volumi (pannello comune)
- (void)updateWithSnapshot:(SLSnapshot *)s;
- (void)tick:(NSTimeInterval)now snapshot:(SLSnapshot *)s;
- (void)resetTracesAt:(NSTimeInterval)t;
- (void)setAlarmText:(NSString *)text level:(NSInteger)level severity:(NSDictionary *)severity muted:(BOOL)muted remaining:(NSInteger)rem;
- (BOOL)poweredOff;          // dispositivo spento: niente allarmi, bip o spie
- (void)setDevicePowered:(BOOL)on;   // allinea il layout allo stato di accensione condiviso (idempotente)
- (void)runSelfTestWithShot:(void (^)(NSString *name))shot done:(void (^)(NSInteger fails))done;
@optional
// ANDROID (menu ☰ 21/11): punto del tasto ☰ del menu dell'istruttore nel layout (coordinate della vista del layout).
// Lo crea e lo gestisce MonitorViewController (vedi CONTRATTO_UI.md); se il layout non lo dice: 4,4,48,48 compatto.
- (CGRect)menuButtonFrame;
- (BOOL)menuButtonCompact;
// pulsanti per le prove da Mac (selftest/debugTap): chiave -> azione. Facoltativo.
- (BOOL)debugTap:(NSString *)key;
@end

// Targhetta "SimulaFranz_Monitor" di prima. ANDROID (menu ☰ 21/11): nome, versione e scelta del layout stanno SOLO nel
// menu ☰ di MonitorViewController: la targhetta resta per compatibilità ma NASCOSTA e senza tocco.
static inline UIButton *SFLayoutButton(CGRect f, id target, SEL sel) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = f;
    b.backgroundColor = [UIColor colorWithWhite:0.14 alpha:0.94];
    b.layer.cornerRadius = 8; b.layer.borderWidth = 1; b.layer.borderColor = [UIColor colorWithWhite:0.48 alpha:1].CGColor;
    b.contentEdgeInsets = UIEdgeInsetsMake(2, 3, 2, 3);
    NSString *ver = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init]; ps.alignment = NSTextAlignmentCenter;
    CGFloat fs = 12;                                  // il nome deve stare su una riga sola
    while (fs > 8 && [@"similFranz Monitor" sizeWithAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:fs]}].width > f.size.width - 10) fs -= 0.5;
    NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:@"similFranz Monitor\n"
        attributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:fs], NSForegroundColorAttributeName: [UIColor colorWithWhite:0.95 alpha:1], NSParagraphStyleAttributeName: ps}];
    [t appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"v%@  \u00B7  Layout \u25BE\uFE0E", ver]
        attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:10], NSForegroundColorAttributeName: [UIColor colorWithRed:0.55 green:0.80 blue:1.0 alpha:1], NSParagraphStyleAttributeName: ps}]];
    b.titleLabel.numberOfLines = 2; b.titleLabel.textAlignment = NSTextAlignmentCenter;
    [b setAttributedTitle:t forState:UIControlStateNormal];
    b.accessibilityIdentifier = @"LAYOUT";
    [b addTarget:target action:sel forControlEvents:UIControlEventTouchUpInside];
    b.hidden = YES; b.userInteractionEnabled = NO;
    return b;
}

// Versione pubblica: solo i layout originali di similFranz, che usano i testi generici del modello così come sono.
static inline NSInteger SFLayoutIndex(NSString *layout) { return -1; }
static inline NSString *SFAedScreenText(NSString *layout, NSString *msg) { return msg; }
static inline NSString *SFAlarmText(NSString *layout, NSString *msg) { return msg; }
static inline NSString *SFAedVoiceText(NSString *layout, NSString *v) { return v; }

// iPAD (verifica 04/12): tasti con titolo su DUE righe. Con numberOfLines = 2 adjustsFontSizeToFitWidth di iOS 9 non riduce
// il corpo e una parola più larga del tasto va a capo a metà («Procedur/e», «Avvio/ Stop…»): riduce il corpo finché la riga
// più lunga entra intera (minimo `minScale` del corpo di partenza) e manda a capo solo fra le parole. Da chiamare dopo aver
// impostato frame, titolo, font e titleEdgeInsets.
static inline void SFFitButtonTitle(UIButton *b, CGFloat minScale) {
    NSString *t = [b titleForState:UIControlStateNormal]; UIFont *f = b.titleLabel.font;
    if (!t.length || !f) return;
    // respiro (verifica 05/12, «MANUALE» a filo del tasto): almeno 5 pt di margine interno per lato + 3 pt di gioco
    UIEdgeInsets in = b.titleEdgeInsets;
    if (in.left < 5 || in.right < 5) { in.left = MAX(in.left, 5); in.right = MAX(in.right, 5); b.titleEdgeInsets = in; }
    CGFloat avail = b.bounds.size.width - in.left - in.right - 6, need = 0;
    for (NSString *ln in [t componentsSeparatedByString:@"\n"]) need = MAX(need, ceil([ln sizeWithAttributes:@{NSFontAttributeName: f}].width));
    if (need > avail && avail > 0) {
        CGFloat ps = MAX(f.pointSize * minScale, floor(f.pointSize * avail / need * 2) / 2);
        b.titleLabel.font = [f fontWithSize:ps];
    }
    b.titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
}

// iPAD (verifica 04/12): esecuzione degli autotest a passi CONCATENATI. Prima ogni passo era messo in coda a un tempo
// assoluto (somma dei ritardi): sull'A5, quando un passo (foto, analisi del DAE) durava più del previsto, i passi
// successivi partivano tutti insieme senza fotogrammi in mezzo e controllavano la schermata vecchia (falsi FAIL).
// Ora il ritardo di ogni passo conta dalla FINE del precedente. steps: @[@(ritardo s), blocco].
static inline void SFRunStepsChained(NSArray *steps) {
    __block NSUInteger i = 0;
    __block dispatch_block_t go = nil;
    go = [^{
        if (i >= steps.count) { go = nil; return; }
        NSArray *sp = steps[i++]; dispatch_block_t b = sp[1];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)([sp[0] doubleValue] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            b(); dispatch_block_t g = go; if (g) dispatch_async(dispatch_get_main_queue(), g);
        });
    } copy];
    go();
}
