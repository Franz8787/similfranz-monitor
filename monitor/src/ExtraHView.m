#import "ExtraHView.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "SimulationState.h"
#import "WaveformEngine.h"
#import "SoundEngine.h"
#import "TraceView.h"
#import "SFLog.h"
#import "SFTactile.h"
#import "SFBolt.h"
#import "SFJitter.h"
#import "SFFlatten.h"
#import "SFPlugArt.h"
#import "SFBattery.h"
#import "SFDeviceFaults.h"
#import "SFEcg12View.h"
#import "SFTraceSpeed.h"
#import "SFWallClock.h"

static UIColor *EH(CGFloat r, CGFloat g, CGFloat b) { return [UIColor colorWithRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:1]; }

// Aggiornamenti "solo se cambia": il layout si aggiorna a ogni lettura dello stato e ogni 0,25 s. Riassegnare lo stesso
// testo, colore o titolo a etichette e tasti costringeva UIKit a ridisegnarli ogni volta (con i tasti in rilievo
// costa molto, sia all'app sia al compositore di sistema): ora si tocca una vista solo quando il valore cambia davvero.
static inline void EHSetText(UILabel *l, NSString *t) { if (!(l.text == t || [l.text isEqualToString:t])) l.text = t; }
static inline void EHSetColor(UILabel *l, UIColor *c) { if (![l.textColor isEqual:c]) l.textColor = c; }
static inline void EHSetBg(UIView *v, UIColor *c) { if (![v.backgroundColor isEqual:c]) v.backgroundColor = c; }
static inline void EHSetFrame(UIView *v, CGRect f) { if (!CGRectEqualToRect(v.frame, f)) v.frame = f; }
static inline void EHSetHidden(UIView *v, BOOL h) { if (v.hidden != h) v.hidden = h; }
static inline void EHSetAlpha(UIView *v, CGFloat a) { if (fabs(v.alpha - a) > 0.001) v.alpha = a; }
static inline void EHSetTitle(UIButton *b, NSString *t) { if (![[b titleForState:UIControlStateNormal] isEqualToString:t]) [b setTitle:t forState:UIControlStateNormal]; }
static inline void EHSetTitleColor(UIButton *b, UIColor *c) { if (![[b titleColorForState:UIControlStateNormal] isEqual:c]) [b setTitleColor:c forState:UIControlStateNormal]; }
#define EH_ACCENT EH(214, 132, 52)      // arancio smorzato: il colore di extraH (solo filetti e scritte piccole)
#define EH_KEY    EH(74, 79, 86)        // tasti in gomma scura
#define EH_KEYHI  EH(96, 102, 110)
#define EH_HR     EH(70, 235, 110)
#define EH_SPO2   EH(60, 205, 255)
#define EH_NIBP   EH(240, 240, 245)
#define EH_CO2    EH(245, 215, 70)
#define EH_TEMP   EH(205, 160, 255)
#define EH_WHITE  EH(236, 238, 242)
#define EH_GREY   EH(150, 156, 164)
#define EH_RED    EH(226, 70, 56)
#define EH_AMBER  EH(214, 168, 70)
#define EH_SHOCK  EH(226, 82, 34)        // ANDROID (layout 21/11): tasto di scarica arancio-rosso (come sulle macchine vere)
#define EH_MODE_ON EH(255, 160, 50)      // ANDROID (25/11): spia e bordo del modo scelto
#define EH_LINE   EH(96, 101, 110)       // filetti dei pannelli

// I messaggi del modello dicono "shock": su extraH il tasto si chiama SCARICA, e i messaggi lo seguono.
static NSString *EHText(NSString *m) {
    if (!m.length) return m;
    for (NSArray *r in @[@[@"SHOCK NON CONSIGLIATO", @"SCARICA NON CONSIGLIATA"], @[@"SHOCK CONSIGLIATO", @"SCARICA CONSIGLIATA"],
                         @[@"SHOCK EROGATO", @"SCARICA EROGATA"], @[@"SHOCK", @"SCARICA"], @[@"Shock", @"Scarica"]])
        m = [m stringByReplacingOccurrencesOfString:r[0] withString:r[1]];
    return m;
}

@implementation ExtraHView {
    SimulationState *_state; WaveformEngine *_engine; SoundEngine *_sound;
    SLSnapshot *_snap;
    BOOL _off, _flattened, _pads;        // _pads: la traccia ECG viene dalle piastre (nessun elettrodo collegato)
    NSMutableDictionary<NSString *, UIButton *> *_keys;
    NSMutableDictionary<NSString *, UIView *> *_modeLed;
    NSMutableDictionary<NSString *, NSString *> *_plugSensor;      // id del tasto della presa -> sonda
    SFSocketPanel *_side;                                          // prese delle sonde (colonna SENSORI)
    UIView *_screen, *_offCover, *_powerLed, *_chargeTrack, *_chargeFill, *_alarmLamp;
    TraceView *_ecg, *_pleth, *_co2;
    UILabel *_clock, *_modeLbl, *_batt, *_elapsed, *_msg, *_ecgLbl;
    SFBatteryIcon *_battIcon; UIView *_battBolt;                   // icona comune della batteria; fulmine = scariche residue
    SFFaultBeeper *_beeper;                                        // ANDROID (guasti 22/11): bip da spento dei malfunzionamenti
    SFEcg12View *_ecg12; SFEcg12TxJob *_tx; SFEcg12Record *_txRec; // ANDROID (extraH 25/11): 12 derivazioni e trasmissione
    BOOL _shockDownSent;                                           // ANDROID (AE-09): SYNC = tenere premuto SCARICA
    UILabel *_hr, *_sp, *_nibp, *_nibpSt, *_et, *_rr, *_temp;
    UIView *_shockLamp; UILabel *_leadKeyNote; BOOL _leadPads;      // _leadPads: con elettrodi e piastre collegati, la derivazione scelta dall'operatore
    UILabel *_thTitle, *_thBig, *_thBig2, *_thState, *_thSub, *_thSync;
    UIView *_popup;
    NSString *_alarmText, *_note; NSInteger _alarmLevel, _mutedRem; BOOL _muted; NSDictionary *_severity;
    NSTimeInterval _onAt, _lastSlow, _noteUntil;
    NSDateFormatter *_fmt, *_fmtHM;
}

- (instancetype)initWithFrame:(CGRect)frame state:(SimulationState *)state engine:(WaveformEngine *)engine sound:(SoundEngine *)sound {
    if ((self = [super initWithFrame:frame])) {
        _state = state; _engine = engine; _sound = sound;
        _keys = [NSMutableDictionary dictionary]; _plugSensor = [NSMutableDictionary dictionary]; _modeLed = [NSMutableDictionary dictionary];
        _beeper = [SFFaultBeeper new];
        _fmt = [NSDateFormatter new]; _fmt.dateFormat = @"dd/MM/yyyy  HH:mm:ss";
        _fmtHM = [NSDateFormatter new]; _fmtHM.dateFormat = @"HH:mm";
        _snap = [state snapshot];
        _off = !state.devicePowered;
        self.backgroundColor = EH(22, 23, 26);
        [self buildBody];
        [self buildScreen];
        [self buildKeys];
        _offCover.hidden = !_off;
        if (!_off) _onAt = CACurrentMediaTime();
        [self updateWithSnapshot:_snap];
    }
    return self;
}

// la decorazione fissa (scocca, scritte, sfumature) diventa una sola immagine: meno lavoro per il compositore
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window || _flattened) return;
    _flattened = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSMutableArray *keep = [NSMutableArray arrayWithObjects:self->_powerLed, self->_alarmLamp, self->_shockLamp, nil];
        [keep addObjectsFromArray:self->_modeLed.allValues];
        SFFlattenStatic(self, keep);
    });
}

#pragma mark - Utilità

- (UIView *)box:(CGRect)f color:(UIColor *)c radius:(CGFloat)r in:(UIView *)v {
    UIView *b = [[UIView alloc] initWithFrame:f];
    b.backgroundColor = c; b.layer.cornerRadius = r; b.userInteractionEnabled = NO;
    [v addSubview:b];
    return b;
}
- (UILabel *)label:(CGRect)f in:(UIView *)v size:(CGFloat)size bold:(BOOL)bold color:(UIColor *)c align:(NSTextAlignment)a {
    UILabel *l = [[UILabel alloc] initWithFrame:f];
    l.backgroundColor = [UIColor clearColor]; l.textColor = c; l.textAlignment = a;
    l.font = bold ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size];
    l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.5; l.userInteractionEnabled = NO;
    [v addSubview:l];
    return l;
}
- (CAGradientLayer *)gradient:(CGRect)f colors:(NSArray<UIColor *> *)cols radius:(CGFloat)r in:(UIView *)v {
    UIView *h = [[UIView alloc] initWithFrame:f]; h.userInteractionEnabled = NO; h.layer.cornerRadius = r;
    CAGradientLayer *g = [CAGradientLayer layer]; g.frame = h.bounds; g.cornerRadius = r;
    NSMutableArray *cg = [NSMutableArray array]; for (UIColor *c in cols) [cg addObject:(id)c.CGColor];
    g.colors = cg; [h.layer addSublayer:g]; [v addSubview:h];
    return g;
}
// tasto fisico: gomma scura con scritta chiara (o colore dato), in rilievo e con animazione di pressione
- (UIButton *)key:(NSString *)name title:(NSString *)title frame:(CGRect)f bg:(UIColor *)bg fg:(UIColor *)fg size:(CGFloat)size action:(SEL)sel {
    return [self key:name title:title frame:f bg:bg fg:fg size:size radius:9 action:sel];
}
- (UIButton *)key:(NSString *)name title:(NSString *)title frame:(CGRect)f bg:(UIColor *)bg fg:(UIColor *)fg size:(CGFloat)size radius:(CGFloat)radius action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = f; b.backgroundColor = bg; b.layer.cornerRadius = radius;
    b.layer.borderWidth = 1; b.layer.borderColor = [UIColor colorWithWhite:0 alpha:0.55].CGColor;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:fg forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:size];
    b.titleLabel.numberOfLines = 2; b.titleLabel.textAlignment = NSTextAlignmentCenter; b.titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
    b.titleEdgeInsets = UIEdgeInsetsMake(0, 4, 0, 4);
    if (sel) [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:b];
    _keys[name] = b;
    [SFTactile applyToFace:b control:b radius:radius strength:1];
    // tasto fermo = una sola immagine per il compositore (ombra, riflesso e scritta insieme): si rifà solo se il tasto cambia
    b.layer.shouldRasterize = YES; b.layer.rasterizationScale = [UIScreen mainScreen].scale;
    return b;
}

#pragma mark - Scocca

// pannello di un gruppo di tasti: fondo appena più scuro, filetto sottile e legenda piccola in alto a sinistra
- (void)panel:(CGRect)f legend:(NSString *)legend {
    UIView *p = [self box:f color:EH(40, 43, 48) radius:10 in:self];
    p.layer.borderWidth = 1; p.layer.borderColor = EH_LINE.CGColor;
    [self label:CGRectMake(f.origin.x + 10, f.origin.y + 5, f.size.width - 20, 13) in:self size:9.5 bold:YES color:EH_GREY align:NSTextAlignmentLeft].text = legend;
}
// passo numerato del defibrillatore: numero in un cerchietto PIENO + nome del passo (ANDROID 21/11)
- (void)stepLabel:(NSString *)n text:(NSString *)t at:(CGPoint)o {
    UIView *c = [self box:CGRectMake(o.x, o.y, 20, 20) color:EH_ACCENT radius:10 in:self];
    [self label:c.bounds in:c size:12.5 bold:YES color:EH(30, 22, 14) align:NSTextAlignmentCenter].text = n;
    [self label:CGRectMake(o.x + 27, o.y, 202 - 27, 20) in:self size:13 bold:YES color:EH_WHITE align:NSTextAlignmentLeft].text = t;
}

// iPAD (verifica 05/12, richiesta utente «migliora il layout di extraH»): griglia unica per il 4:3 senza fasce laterali.
// Colonne: prese 12…122 | schermo 130…790 | terapia 798…1012. Righe: fascia alta 0…44 (☰, targhetta, spia d'allarme,
// altoparlante) | schermo 44…582 | tasti 590…752 (tutti i tasti della fascia bassa sulla stessa riga, 640…716).
// Le prese sono una colonna della scocca (come il pannello delle prese di un monitor-defibrillatore vero), non una fascia.
static const CGFloat kEHLeftX = 12, kEHLeftW = 110, kEHScrX = 130, kEHScrY = 44, kEHScrW = 660, kEHScrH = 538;
static const CGFloat kEHRightX = 798, kEHRightW = 214, kEHBandY = 590, kEHBandB = 752, kEHPaceX = 480;
static const CGFloat kEHTitleY = 616, kEHKeyY = 638, kEHKeyH = 76, kEHCapY = 720;

- (void)buildBody {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    // scocca grafite opaca, luce appena accennata dall'alto, bordo sottile
    CAGradientLayer *body = [self gradient:CGRectMake(4, 4, W - 8, H - 8) colors:@[EH(58, 61, 67), EH(46, 49, 54), EH(36, 38, 42)] radius:22 in:self];
    body.borderWidth = 1; body.borderColor = EH(84, 88, 96).CGColor;
    // fascia alta: targhetta (come su Android, accanto al ☰), spia d'allarme al centro dello schermo, griglia dell'altoparlante
    UILabel *brand = [self label:CGRectMake(62, 10, 70, 26) in:self size:20 bold:YES color:EH_WHITE align:NSTextAlignmentLeft];
    NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:@"extra" attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:20 weight:UIFontWeightLight], NSForegroundColorAttributeName: EH_WHITE}];
    [t appendAttributedString:[[NSAttributedString alloc] initWithString:@"H" attributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:20], NSForegroundColorAttributeName: EH_ACCENT}]];
    brand.attributedText = t;
    [self label:CGRectMake(kEHScrX + 6, 17, 260, 13) in:self size:9 bold:NO color:EH_GREY align:NSTextAlignmentLeft].text = @"similFranz  ·  SIMULAZIONE  ·  NON PER USO CLINICO";
    CGFloat lampX = kEHScrX + kEHScrW / 2 - 40;
    _alarmLamp = [self box:CGRectMake(lampX, 18, 80, 10) color:EH(60, 20, 18) radius:5 in:self];
    _alarmLamp.layer.borderWidth = 1; _alarmLamp.layer.borderColor = EH(20, 20, 22).CGColor;
    [self label:CGRectMake(lampX + 88, 16, 60, 13) in:self size:8.5 bold:NO color:EH_GREY align:NSTextAlignmentLeft].text = @"ALLARME";
    for (int rr = 0; rr < 2; rr++) for (int c = 0; c < 12; c++)
        [self box:CGRectMake(kEHRightX + 66 + c * 12, 15 + rr * 11, 5, 5) color:EH(22, 23, 26) radius:2.5 in:self];
    // (4) prese dei sensori: colonna a sinistra alta quanto lo schermo
    [self panel:CGRectMake(kEHLeftX, kEHScrY, kEHLeftW, kEHScrH) legend:@"SENSORI"];
    // (3) dispositivo, sotto le prese: accensione con la sua spia e menu
    [self panel:CGRectMake(kEHLeftX, kEHBandY, kEHLeftW, kEHBandB - kEHBandY) legend:@"DISPOSITIVO"];
    _powerLed = [self box:CGRectMake(kEHLeftX + kEHLeftW / 2 - 11, 671, 22, 5) color:EH(40, 60, 44) radius:2.5 in:self];
    [self label:CGRectMake(kEHLeftX, 678, kEHLeftW, 12) in:self size:9 bold:NO color:EH_GREY align:NSTextAlignmentCenter].text = @"ACCENSIONE";
    // cornice dello schermo
    UIView *bez = [self box:CGRectMake(kEHScrX, kEHScrY, kEHScrW, kEHScrH) color:EH(14, 15, 17) radius:8 in:self];
    bez.layer.borderWidth = 1; bez.layer.borderColor = EH(84, 88, 96).CGColor;
    // (2) monitoraggio, sotto lo schermo a sinistra: tre tasti con il loro titolo, sulla stessa riga dei tasti del pacer
    CGFloat mw = kEHPaceX - 8 - kEHScrX;
    [self panel:CGRectMake(kEHScrX, kEHBandY, mw, kEHBandB - kEHBandY) legend:@"MONITORAGGIO"];
    NSArray *mt = @[@[@"PRESSIONE", @"misura singola"], @[@"ALLARMI", @"pausa 2 min"], @[@"ECG", @"elettrodi · piastre"]];
    for (NSUInteger i = 0; i < 3; i++) {
        CGFloat x = kEHScrX + 12 + i * 110;
        [self label:CGRectMake(x - 4, kEHTitleY, 106, 14) in:self size:10.5 bold:YES color:EH_WHITE align:NSTextAlignmentCenter].text = mt[i][0];
        [self label:CGRectMake(x - 4, kEHCapY, 106, 12) in:self size:9 bold:NO color:EH_GREY align:NSTextAlignmentCenter].text = mt[i][1];
    }
    // (1) terapia elettrica: un solo pannello a L (colonna a destra dello schermo + fascia in basso con il pacer)
    CGFloat x0 = kEHPaceX, x1 = kEHRightX, x2 = kEHRightX + kEHRightW, y0 = kEHScrY, y1 = kEHBandY, y2 = kEHBandB;
    UIBezierPath *l = [UIBezierPath bezierPath]; CGFloat r = 10;
    [l moveToPoint:CGPointMake(x1 + r, y0)];
    [l addLineToPoint:CGPointMake(x2 - r, y0)]; [l addQuadCurveToPoint:CGPointMake(x2, y0 + r) controlPoint:CGPointMake(x2, y0)];
    [l addLineToPoint:CGPointMake(x2, y2 - r)]; [l addQuadCurveToPoint:CGPointMake(x2 - r, y2) controlPoint:CGPointMake(x2, y2)];
    [l addLineToPoint:CGPointMake(x0 + r, y2)]; [l addQuadCurveToPoint:CGPointMake(x0, y2 - r) controlPoint:CGPointMake(x0, y2)];
    [l addLineToPoint:CGPointMake(x0, y1 + r)]; [l addQuadCurveToPoint:CGPointMake(x0 + r, y1) controlPoint:CGPointMake(x0, y1)];
    [l addLineToPoint:CGPointMake(x1 - r, y1)]; [l addQuadCurveToPoint:CGPointMake(x1, y1 - r) controlPoint:CGPointMake(x1, y1)];
    [l addLineToPoint:CGPointMake(x1, y0 + r)]; [l addQuadCurveToPoint:CGPointMake(x1 + r, y0) controlPoint:CGPointMake(x1, y0)];
    [l closePath];
    UIView *lp = [[UIView alloc] initWithFrame:self.bounds]; lp.userInteractionEnabled = NO; [self addSubview:lp];
    CAShapeLayer *ls = [CAShapeLayer layer]; ls.path = l.CGPath; ls.fillColor = EH(40, 43, 48).CGColor; ls.strokeColor = EH_ACCENT.CGColor; ls.lineWidth = 1;
    [lp.layer addSublayer:ls];
    CGFloat rx = kEHRightX + 10, rw = kEHRightW - 20;
    [self label:CGRectMake(rx, 49, rw, 13) in:self size:9.5 bold:YES color:EH_ACCENT align:NSTextAlignmentLeft].text = @"TERAPIA ELETTRICA";
    [self label:CGRectMake(rx, 128, rw, 12) in:self size:9 bold:NO color:EH_GREY align:NSTextAlignmentCenter].text = @"MODO  ·  di nuovo = solo monitoraggio";
    [self stepLabel:@"1" text:@"ENERGIA" at:CGPointMake(rx, 204)];
    [self stepLabel:@"2" text:@"CARICA" at:CGPointMake(rx, 286)];
    [self stepLabel:@"3" text:@"SCARICA" at:CGPointMake(rx, 418)];
    [self label:CGRectMake(rx + 96, 422, rw - 96, 12) in:self size:9 bold:YES color:EH_GREY align:NSTextAlignmentRight].text = @"SPIA ACCESA = CARICO";
    // pacer: tre colonne con titolo, due tasti e didascalia — frequenza, uscita, modo e avvio
    [self label:CGRectMake(x0 + 12, 595, 300, 13) in:self size:9.5 bold:YES color:EH_ACCENT align:NSTextAlignmentLeft].text = @"PACER  ·  attivo nel modo PACER";
    NSArray *pt = @[@[@"FREQUENZA", @"ppm · 5 a ogni tocco"], @[@"USCITA", @"mA · 5 a ogni tocco"], @[@"STIMOLAZIONE", @"modo · avvio"]];
    for (NSUInteger i = 0; i < 3; i++) {
        CGFloat cx = x0 + 12 + i * 180, cw = i < 2 ? 168 : 148;
        [self label:CGRectMake(cx, kEHTitleY, cw, 14) in:self size:10.5 bold:YES color:EH_WHITE align:NSTextAlignmentCenter].text = pt[i][0];
        [self label:CGRectMake(cx, kEHCapY, cw, 12) in:self size:9 bold:NO color:EH_GREY align:NSTextAlignmentCenter].text = pt[i][1];
        if (i) [self box:CGRectMake(cx - 6, kEHTitleY, 1, kEHCapY + 12 - kEHTitleY) color:EH(74, 78, 86) radius:0 in:self];
    }
}

#pragma mark - Schermo

- (TraceView *)trace:(CGRect)f color:(UIColor *)c speed:(double)sp min:(double)mn max:(double)mx sampler:(double (^)(NSTimeInterval))smp {
    TraceView *t = [[TraceView alloc] initWithFrame:f];
    t.traceColor = c; t.label = @""; t.minValue = mn; t.maxValue = mx; t.sweepSpeed = sp; t.sampler = smp;
    [_screen addSubview:t];
    return t;
}
// riquadro numerico: intestazione piccola colorata + valore grande
- (UILabel *)numeric:(NSString *)title unit:(NSString *)unit frame:(CGRect)f color:(UIColor *)c size:(CGFloat)size {
    UIView *ln = [self box:CGRectMake(f.origin.x, f.origin.y, f.size.width, 1) color:EH(50, 54, 60) radius:0 in:_screen]; (void)ln;
    [self label:CGRectMake(f.origin.x + 4, f.origin.y + 3, f.size.width * 0.6, 14) in:_screen size:11.5 bold:YES color:c align:NSTextAlignmentLeft].text = title;
    [self label:CGRectMake(f.origin.x + f.size.width * 0.5, f.origin.y + 3, f.size.width * 0.5 - 4, 14) in:_screen size:10 bold:NO color:EH_GREY align:NSTextAlignmentRight].text = unit;
    UILabel *v = [self label:CGRectMake(f.origin.x + 2, f.origin.y + 16, f.size.width - 4, f.size.height - 18) in:_screen size:size bold:YES color:c align:NSTextAlignmentCenter];
    v.font = [UIFont monospacedDigitSystemFontOfSize:size weight:UIFontWeightBold];
    return v;
}

- (void)buildScreen {
    CGRect sf = CGRectMake(kEHScrX + 6, kEHScrY + 6, kEHScrW - 12, kEHScrH - 12);      // 648 × 526
    _screen = [[UIView alloc] initWithFrame:sf];
    _screen.backgroundColor = [UIColor blackColor]; _screen.opaque = YES;      // niente ritaglio: le tracce stanno già dentro lo schermo
    [self addSubview:_screen];
    CGFloat SW = sf.size.width;
    // barra di stato
    [self box:CGRectMake(0, 0, SW, 24) color:EH(26, 28, 32) radius:0 in:_screen];
    _clock = [self label:CGRectMake(6, 2, 190, 20) in:_screen size:12 bold:NO color:EH_WHITE align:NSTextAlignmentLeft];
    _modeLbl = [self label:CGRectMake(210, 2, 208, 20) in:_screen size:13 bold:YES color:EH_ACCENT align:NSTextAlignmentCenter];
    _batt = [self label:CGRectMake(SW - 196, 2, 96, 20) in:_screen size:12 bold:YES color:EH_WHITE align:NSTextAlignmentRight];
    // ANDROID (batteria 21/11): icona comune con riempimento colorato e fulmine in carica, a sinistra della percentuale
    _battIcon = [[SFBatteryIcon alloc] initWithFrame:CGRectMake(SW - 196, 5, 30, 14) outline:EH_WHITE]; [_screen addSubview:_battIcon];
    // batteria simulata con le scariche residue: fulmine disegnato davanti al numero (niente glifi che il font non ha)
    _battBolt = [[UIView alloc] initWithFrame:CGRectMake(SW - 130, 5, 10, 14)]; _battBolt.userInteractionEnabled = NO; _battBolt.hidden = YES;
    CAShapeLayer *bb = [CAShapeLayer layer]; bb.path = SFBoltPath(_battBolt.bounds).CGPath; bb.fillColor = EH_AMBER.CGColor;
    [_battBolt.layer addSublayer:bb]; [_screen addSubview:_battBolt];
    _elapsed = [self label:CGRectMake(SW - 94, 2, 88, 20) in:_screen size:14 bold:YES color:EH_WHITE align:NSTextAlignmentRight];
    _elapsed.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightBold];
    // riga dei messaggi e degli allarmi
    _msg = [self label:CGRectMake(6, 26, SW - 12, 24) in:_screen size:15 bold:YES color:EH_WHITE align:NSTextAlignmentLeft];

    __weak WaveformEngine *eng = _engine; __weak ExtraHView *ws = self;
    CGFloat tw = 436, tx = 4;
    // ANDROID (ritardo R-polso 22/11): extraH è un dispositivo originale a grandezza naturale: 25 mm/s veri sul vetro per ECG e
    // pletismografia, 6,25 mm/s per la CO2 (SFTraceSpeed.h; prima 90 e 30 punti/s)
    double v25 = SFSpeedLife(25), v6 = SFSpeedLife(6.25);
    _ecg = [self trace:CGRectMake(tx, 54, tw, 134) color:EH_HR speed:v25 min:-0.9 max:1.7 sampler:^double(NSTimeInterval t) {
        ExtraHView *me = ws; if (!me) return 0;
        SLSnapshot *s = me->_snap;
        if (me->_pads ? !s.padsConnected : !s.ecgConnected) return 0;
        return [eng ecgAt:t lead:me->_pads ? SLLeadPads : SLLeadII];
    }];
    _ecg.edgeArtifacts = YES; _ecg.markerYOffset = 16;
    _ecg.markerSampler = ^NSInteger(NSTimeInterval t0, NSTimeInterval t1) {
        ExtraHView *me = ws; if (!me) return 0;
        SLSnapshot *s = me->_snap;
        if (me->_pads ? !s.padsConnected : !s.ecgConnected) return 0;
        return [eng markersFrom:t0 to:t1 sync:(s.defib.mode == SLDefibManual && s.defib.sync)];
    };
    _ecgLbl = [self label:CGRectMake(tx + 4, 54, 200, 15) in:_screen size:12 bold:NO color:EH_HR align:NSTextAlignmentLeft];
    _pleth = [self trace:CGRectMake(tx, 192, tw, 88) color:EH_SPO2 speed:v25 min:-0.05 max:1.05 sampler:^double(NSTimeInterval t) { return [eng plethAt:t]; }];
    _pleth.autoScale = 1; _pleth.minSpan = 0.6;            // ANDROID (perfusione 22/11): onde piccole restano piccole
    [self label:CGRectMake(tx + 4, 192, 200, 15) in:_screen size:12 bold:NO color:EH_SPO2 align:NSTextAlignmentLeft].text = @"Pletismografia";
    _co2 = [self trace:CGRectMake(tx, 284, tw, 88) color:EH_CO2 speed:v6 min:-1 max:60 sampler:^double(NSTimeInterval t) { return [eng capnoAt:t]; }];
    _co2.filled = YES; _co2.showScaleLabels = YES; _co2.autoScale = 4;      // ANDROID (OP-01): scala che segue la curva
    [self label:CGRectMake(tx + 4, 284, 200, 15) in:_screen size:12 bold:NO color:EH_CO2 align:NSTextAlignmentLeft].text = @"CO₂   mmHg";

    // numerici a destra, ognuno all'altezza della sua traccia
    CGFloat nx = 444, nw = SW - nx - 2;
    _hr = [self numeric:@"FC" unit:@"bpm" frame:CGRectMake(nx, 54, nw, 134) color:EH_HR size:78];
    _sp = [self numeric:@"SpO₂" unit:@"%" frame:CGRectMake(nx, 192, nw, 88) color:EH_SPO2 size:50];
    _nibp = [self numeric:@"NIBP" unit:@"mmHg" frame:CGRectMake(nx, 284, nw, 88) color:EH_NIBP size:30];
    _nibp.frame = CGRectMake(nx + 2, 304, nw - 4, 40);
    _nibpSt = [self label:CGRectMake(nx + 4, 346, nw - 8, 22) in:_screen size:11 bold:NO color:EH_GREY align:NSTextAlignmentCenter];
    _et = [self numeric:@"EtCO₂" unit:@"mmHg" frame:CGRectMake(nx, 376, nw / 2, 78) color:EH_CO2 size:34];
    _rr = [self numeric:@"FR" unit:@"/min" frame:CGRectMake(nx + nw / 2, 376, nw / 2, 78) color:EH_WHITE size:34];
    _temp = [self numeric:@"TEMP" unit:@"°C" frame:CGRectMake(nx, 458, nw, 66) color:EH_TEMP size:30];

    // riquadro della terapia elettrica, sotto le tracce
    UIView *th = [self box:CGRectMake(tx, 378, tw, 144) color:EH(18, 20, 23) radius:0 in:_screen];
    th.layer.borderWidth = 1.5; th.layer.borderColor = EH_ACCENT.CGColor;
    _thTitle = [self label:CGRectMake(10, 6, 250, 16) in:th size:12 bold:YES color:EH_ACCENT align:NSTextAlignmentLeft];
    _thSync = [self label:CGRectMake(tw - 84, 6, 74, 18) in:th size:12 bold:YES color:EH(20, 20, 20) align:NSTextAlignmentCenter];
    _thSync.layer.backgroundColor = EH_AMBER.CGColor; _thSync.text = @"SYNC"; _thSync.hidden = YES;
    _thBig = [self label:CGRectMake(10, 26, 190, 64) in:th size:52 bold:YES color:EH_ACCENT align:NSTextAlignmentLeft];
    _thBig.font = [UIFont monospacedDigitSystemFontOfSize:52 weight:UIFontWeightBold];
    _thBig2 = [self label:CGRectMake(204, 26, 220, 64) in:th size:52 bold:YES color:EH_ACCENT align:NSTextAlignmentLeft];
    _thBig2.font = [UIFont monospacedDigitSystemFontOfSize:52 weight:UIFontWeightBold];
    _thState = [self label:CGRectMake(204, 28, 220, 62) in:th size:19 bold:YES color:EH_WHITE align:NSTextAlignmentLeft];
    _thState.numberOfLines = 3;
    _chargeTrack = [self box:CGRectMake(10, 100, tw - 20, 10) color:EH(48, 52, 58) radius:0 in:th];
    _chargeFill = [self box:CGRectMake(0, 0, 0, 10) color:EH_ACCENT radius:0 in:_chargeTrack];
    _thSub = [self label:CGRectMake(10, 118, tw - 20, 18) in:th size:12.5 bold:NO color:EH_GREY align:NSTextAlignmentLeft];

    _offCover = [[UIView alloc] initWithFrame:_screen.bounds]; _offCover.backgroundColor = EH(6, 6, 7);
    [_screen addSubview:_offCover];
}

#pragma mark - Tasti

// ANDROID (connettori 22/11, BugFix #2; iPad CN4): prese realistiche (SFSocketPanel) nella colonna SENSORI, dentro il 4:3.
// Presa libera sempre visibile; con la sonda collegata compare la spina con il cavo, che esce verso il bordo sinistro.
// Un tocco collega, un secondo tocco stacca, anche a dispositivo SPENTO. PLACCHE (cavo di terapia) staccata dalle altre.
- (void)buildSockets {
    CGFloat pw = kEHLeftX + kEHLeftW;                          // da 0: il cavo esce dal bordo sinistro della scocca
    _side = [[SFSocketPanel alloc] initWithFrame:CGRectMake(0, kEHScrY + 20, pw, kEHScrH - 26) labelColor:EH_WHITE socketFace:EH(22, 23, 26)
                                           cable:EH(30, 32, 36) lightBody:NO];
    _side.topInset = 4; _side.bottomInset = 6;
    _side.labelFont = [UIFont boldSystemFontOfSize:12];
    _side.axisFraction = (kEHLeftX + kEHLeftW / 2) / pw;     // asse delle prese al centro del pannello
    [self addSubview:_side];
    NSArray *socks = @[@[@"ecg", @"ECG", EH_HR], @[@"spo2", @"SpO₂", EH_SPO2], @[@"nibp", @"NIBP", EH_NIBP],
                       @[@"etco2", @"CO₂", EH_CO2], @[@"temp", @"TEMP", EH_TEMP], @[@"pads", @"PLACCHE", EH_ACCENT]];   // ANDROID (21/11): «Placche»
    for (NSArray *s in socks) {
        UIButton *b = [_side addSocket:s[0] label:s[1] accent:s[2] apart:[s[0] isEqualToString:@"pads"]];
        [b addTarget:self action:@selector(plugTapped:) forControlEvents:UIControlEventTouchUpInside];
        _keys[b.accessibilityIdentifier] = b; _plugSensor[b.accessibilityIdentifier] = s[0];
    }
    _keys[@"PLUG-PADS"] = _keys[@"PLUG-PLACCHE"];                   // nome di prima, per debugTap e prove già scritte
}

// ANDROID (layout 21/11): tasto di scarica — ghiera incassata, anello-spia, tasto tondo a cupola arancio-rosso, fulmine
// bianco. L'anello si accende e lampeggia solo a defibrillatore carico. Niente «3» sul tasto (il passo è già scritto sopra).
- (void)buildShock {
    CGFloat cx = kEHRightX + kEHRightW / 2, cy = 508, dG = 124, dL = 112, dK = 98;
    UIView *g = [self box:CGRectMake(cx - dG / 2, cy - dG / 2, dG, dG) color:EH(20, 21, 24) radius:dG / 2 in:self];
    g.layer.borderWidth = 1.5; g.layer.borderColor = EH(78, 82, 90).CGColor;
    UIView *gi = [self box:CGRectMake(cx - dG / 2 + 3, cy - dG / 2 + 3, dG - 6, dG - 6) color:EH(14, 15, 17) radius:(dG - 6) / 2 in:self];
    gi.layer.borderWidth = 1; gi.layer.borderColor = [UIColor blackColor].CGColor;
    _shockLamp = [self box:CGRectMake(cx - dL / 2, cy - dL / 2, dL, dL) color:EH(58, 26, 20) radius:dL / 2 in:self];
    _shockLamp.layer.borderWidth = 1; _shockLamp.layer.borderColor = EH(10, 10, 11).CGColor;
    UIButton *sh = [self key:@"SHOCK" title:@"" frame:CGRectMake(cx - dK / 2, cy - dK / 2, dK, dK) bg:EH_SHOCK fg:EH_WHITE size:12 radius:dK / 2 action:@selector(kShock)];
    sh.layer.borderWidth = 1.5; sh.layer.borderColor = EH(96, 30, 14).CGColor;
    [sh addTarget:self action:@selector(kShockDown) forControlEvents:UIControlEventTouchDown];          // ANDROID (AE-09)
    [sh addTarget:self action:@selector(kShockRelease) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    CGFloat bs = 48;
    CAShapeLayer *shadow = [CAShapeLayer layer]; shadow.path = SFBoltPath(CGRectMake((dK - bs) / 2 + 1.5, (dK - bs) / 2 + 2.5, bs, bs)).CGPath;
    shadow.fillColor = [UIColor colorWithWhite:0 alpha:0.28].CGColor; shadow.lineJoin = kCALineJoinRound;
    [sh.layer addSublayer:shadow];
    CAShapeLayer *bolt = [CAShapeLayer layer]; bolt.path = SFBoltPath(CGRectMake((dK - bs) / 2, (dK - bs) / 2, bs, bs)).CGPath;
    bolt.fillColor = EH(255, 250, 244).CGColor; bolt.strokeColor = EH(110, 34, 16).CGColor; bolt.lineWidth = 1.2; bolt.lineJoin = kCALineJoinRound;
    [sh.layer addSublayer:bolt];
}

- (void)buildKeys {
    // (4) prese dei sensori
    [self buildSockets];
    // (3) dispositivo: accensione (tasto tondo scuro con anello verde sottile) e menu del dispositivo
    CGFloat lc = kEHLeftX + kEHLeftW / 2;
    UIButton *pw = [self key:@"POWER" title:@"" frame:CGRectMake(lc - 30, 608, 60, 60) bg:EH_KEY fg:EH_WHITE size:12 radius:30 action:@selector(kPower)];
    pw.layer.borderWidth = 1.5; pw.layer.borderColor = EH(70, 190, 110).CGColor;
    CAShapeLayer *sym = [CAShapeLayer layer]; CGPoint c = CGPointMake(30, 31.5);
    UIBezierPath *p = [UIBezierPath bezierPathWithArcCenter:c radius:12 startAngle:-M_PI_2 + 0.62 endAngle:-M_PI_2 - 0.62 + 2 * M_PI clockwise:YES];
    [p moveToPoint:CGPointMake(c.x, c.y - 17)]; [p addLineToPoint:CGPointMake(c.x, c.y - 3)];
    sym.path = p.CGPath; sym.strokeColor = EH(120, 220, 150).CGColor; sym.fillColor = nil; sym.lineWidth = 2.5; sym.lineCap = kCALineCapRound;
    [pw.layer addSublayer:sym];
    [self key:@"MENU" title:@"MENU" frame:CGRectMake(kEHLeftX + 10, 698, kEHLeftW - 20, 42) bg:EH_KEY fg:EH_WHITE size:13 action:@selector(kMenu)];

    // (2) monitoraggio: tre tasti sulla riga dei tasti del pacer
    CGFloat mx = kEHScrX + 12;
    [self key:@"NIBP" title:@"AVVIA\nNIBP" frame:CGRectMake(mx, kEHKeyY, 98, kEHKeyH) bg:EH_KEY fg:EH_WHITE size:13 action:@selector(kNibp)];
    [self key:@"SILENCE" title:@"SILENZIA\nALLARMI" frame:CGRectMake(mx + 110, kEHKeyY, 98, kEHKeyH) bg:EH_KEY fg:EH_AMBER size:13 action:@selector(kSilence)];
    UIButton *ld = [self key:@"LEAD" title:@"DERIVAZIONE" frame:CGRectMake(mx + 220, kEHKeyY, 98, kEHKeyH) bg:EH_KEY fg:EH_WHITE size:11.5 action:@selector(kLead)];
    ld.titleEdgeInsets = UIEdgeInsetsMake(0, 4, 18, 4);
    _leadKeyNote = [self label:CGRectMake(4, 44, 90, 16) in:ld size:12 bold:YES color:EH_HR align:NSTextAlignmentCenter];

    // (1) terapia elettrica — colonna: modo (spia sopra ogni tasto), analisi, poi 1 energia, 2 carica, 3 scarica
    CGFloat rx = kEHRightX + 10, rw = kEHRightW - 20, kw = floor((rw - 2 * 7) / 3);      // 60
    NSArray *modes = @[@[@"MODE-DAE", @"DAE"], @[@"MODE-MAN", @"MANUALE"], @[@"MODE-PACE", @"PACER"]];
    for (NSUInteger i = 0; i < modes.count; i++) {
        CGFloat x = rx + i * (kw + 7) + (i == 2 ? rw - 3 * kw - 14 : 0);
        UIButton *b = [self key:modes[i][0] title:modes[i][1] frame:CGRectMake(x, 80, kw, 42) bg:EH_KEYHI fg:EH_WHITE size:9.5 action:@selector(modeTapped:)];
        // stesso corpo nei tre tasti, scelto perché «MANUALE» lasci ~7 pt per lato (prima 11 pt con 1 pt di margine: a filo)
        b.tag = (NSInteger)i + 1; b.titleEdgeInsets = UIEdgeInsetsMake(0, 5, 0, 5); b.titleLabel.adjustsFontSizeToFitWidth = YES; b.titleLabel.minimumScaleFactor = 0.85; b.titleLabel.numberOfLines = 1;
        UIView *led = [self box:CGRectMake(x + kw / 2 - 16, 68, 32, 7) color:EH(70, 50, 30) radius:3.5 in:self];
        led.layer.borderWidth = 1; led.layer.borderColor = EH(20, 20, 22).CGColor;
        led.layer.shadowColor = EH_MODE_ON.CGColor; led.layer.shadowOffset = CGSizeZero; led.layer.shadowRadius = 4; led.layer.shadowOpacity = 0;
        led.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:led.bounds cornerRadius:3.5].CGPath;      // alone senza calcolo della sagoma
        _modeLed[modes[i][0]] = led;
    }
    [self key:@"ANALYZE" title:@"ANALIZZA (DAE)" frame:CGRectMake(rx, 150, rw, 42) bg:EH_KEY fg:EH(150, 196, 240) size:13.5 action:@selector(kAnalyze)];      // l'analisi viene prima della carica
    CGFloat hw = floor((rw - 8) / 2);
    [self key:@"ENERGY-" title:@"−" frame:CGRectMake(rx, 232, hw, 44) bg:EH_KEYHI fg:EH_WHITE size:26 action:@selector(kEnergyDown)];
    [self key:@"ENERGY+" title:@"+" frame:CGRectMake(rx + rw - hw, 232, hw, 44) bg:EH_KEYHI fg:EH_WHITE size:26 action:@selector(kEnergyUp)];
    [self key:@"CHARGE" title:@"CARICA" frame:CGRectMake(rx, 314, rw, 48) bg:EH(120, 96, 44) fg:EH(250, 232, 190) size:17 action:@selector(kCharge)];
    [self key:@"DISARM" title:@"ANNULLA\nCARICA" frame:CGRectMake(rx, 368, hw, 40) bg:EH_KEY fg:EH_WHITE size:10.5 action:@selector(kDisarm)];
    [self key:@"SYNC" title:@"SYNC" frame:CGRectMake(rx + rw - hw, 368, hw, 40) bg:EH_KEY fg:EH_AMBER size:13 action:@selector(kSync)];
    [self buildShock];
    // pacer, nella fascia bassa dello stesso pannello: frequenza, uscita, modo e avvio — sei tasti sulla stessa riga
    CGFloat px = kEHPaceX + 12;
    [self key:@"RATE-" title:@"−" frame:CGRectMake(px, kEHKeyY, 80, kEHKeyH) bg:EH_KEY fg:EH_WHITE size:26 action:@selector(kRateDown)];
    [self key:@"RATE+" title:@"+" frame:CGRectMake(px + 88, kEHKeyY, 80, kEHKeyH) bg:EH_KEY fg:EH_WHITE size:26 action:@selector(kRateUp)];
    [self key:@"MA-" title:@"−" frame:CGRectMake(px + 180, kEHKeyY, 80, kEHKeyH) bg:EH_KEY fg:EH_WHITE size:26 action:@selector(kMaDown)];
    [self key:@"MA+" title:@"+" frame:CGRectMake(px + 268, kEHKeyY, 80, kEHKeyH) bg:EH_KEY fg:EH_WHITE size:26 action:@selector(kMaUp)];
    [self key:@"DEMAND" title:@"DEMAND\nFISSO" frame:CGRectMake(px + 360, kEHKeyY, 70, kEHKeyH) bg:EH_KEY fg:EH_WHITE size:11.5 action:@selector(kDemand)];
    [self key:@"PACE" title:@"AVVIA" frame:CGRectMake(px + 438, kEHKeyY, 70, kEHKeyH) bg:EH_KEY fg:EH(120, 220, 150) size:15 action:@selector(kPace)];
}

// menu ☰ dell'istruttore (MonitorViewController): nella fascia libera sopra la colonna SENSORI, lontano dalle prese
- (CGRect)menuButtonFrame { return CGRectMake(10, 0, 44, 44); }
- (BOOL)menuButtonCompact { return YES; }

#pragma mark - Stato

- (void)setAlarmText:(NSString *)text level:(NSInteger)level severity:(NSDictionary *)severity muted:(BOOL)muted remaining:(NSInteger)rem {
    _alarmText = text; _alarmLevel = level; _severity = severity; _muted = muted; _mutedRem = rem;
}
- (BOOL)poweredOff { return _off; }
- (void)setDevicePowered:(BOOL)on { if (on != !_off) [self kPower]; }
- (BOOL)on { return !_off; }
- (void)note:(NSString *)t { _note = t; _noteUntil = CACurrentMediaTime() + 3; }

- (void)updateWithSnapshot:(SLSnapshot *)s {
    _snap = s;
    SLDefibInfo *d = s.defib;
    // sorgente della traccia ECG: gli elettrodi; se ci sono solo le piastre, le piastre
    // derivazione: con una sola sorgente collegata si usa quella; con entrambe decide l'operatore (tasto DERIVAZIONE)
    BOOL pads = s.padsConnected && (!s.ecgConnected || _leadPads);
    if (pads != _pads) { _pads = pads; [_ecg resetAtTime:CACurrentMediaTime()]; }
    EHSetText(_leadKeyNote, _pads ? @"piastre" : @"II");
    BOOL src = _pads ? s.padsConnected : s.ecgConnected;
    _ecg.disconnected = !src; _ecg.noSignalText = nil;
    EHSetText(_ecgLbl, _pads ? @"ECG dalle piastre" : @"ECG  II");
    _pleth.disconnected = !s.spo2Connected; _pleth.noSignalText = nil;
    _pleth.flatWhenNoSignal = s.spo2Connected && (!s.pulsePresent || s.spo2Searching);
    _co2.disconnected = !s.etco2Connected; _co2.noSignalText = nil;
    [_side syncWithSnapshot:s];                                    // spina presente o presa libera (cambia solo se serve)
    NSString *hr = @"---";
    if (src) {
        NSString *r = s.rhythm;
        if (d.paceCapture) hr = [NSString stringWithFormat:@"%ld", (long)d.paceRate];
        else if ([r isEqualToString:SLRhythmVentricularFib]) hr = @"FV";
        else if ([r isEqualToString:SLRhythmVentricularTachy] || [r isEqualToString:SLRhythmVentricularTachyPulse]) hr = @"TV";
        else if ([r isEqualToString:SLRhythmAsystole]) hr = @"Asi";
        else hr = SFNumStr(SFJ(@"hr", s.monHeartRate, 2), @"---");      // numeri a schermo: campi mon… (come un monitor vero)
    }
    EHSetText(_hr, hr);
    BOOL leak = s.nibpStatus == SLNibpError && [s.nibpError isEqualToString:@"cuff"];
    EHSetText(_nibp, s.nibpLastSystolic >= 0 ? [NSString stringWithFormat:@"%ld/%ld (%ld)", (long)s.nibpLastSystolic, (long)s.nibpLastDiastolic, (long)s.meanArterialPressure] : @"---/---");
    EHSetText(_nibpSt, s.nibpStatus == SLNibpMeasuring ? @"misura in corso…" : (leak ? @"bracciale non collegato" :
                   (s.nibpStatus == SLNibpError ? ([s.nibpError isEqualToString:@"motion"] ? @"artefatto da movimento" : @"nessun polso rilevato") :
                   (s.nibpMeasuredAt ? [@"misurata alle " stringByAppendingString:[_fmtHM stringFromDate:s.nibpMeasuredAt]] : (s.nibpConnected ? @"premere AVVIA NIBP" : @"bracciale non collegato")))));
    EHSetText(_et, (s.etco2Connected && s.monRespRate > 0) ? SFNumStr(SFJ(@"co2", s.monEtco2, 1), @"---") : @"---");
    EHSetText(_rr, (s.etco2Connected || s.ecgConnected) ? SFNumStr(SFJ(@"rr", s.monRespRate, 1), @"---") : @"---");
    EHSetText(_temp, s.tempConnected ? [SFNumTenths(s.monTemperatureTenths, @"---") stringByReplacingOccurrencesOfString:@"." withString:@","] : @"---");

    // modo attivo: spia accesa e nome nella barra di stato
    NSString *active = d.mode == SLDefibAED ? @"MODE-DAE" : (d.mode == SLDefibManual ? @"MODE-MAN" : (d.mode == SLDefibPacer ? @"MODE-PACE" : @"MODE-MON"));
    // ANDROID (25/11): il modo scelto si vede a colpo d'occhio: spia accesa sopra il tasto, bordo luminoso e scritta ambra
    for (NSString *k in _modeLed) {
        BOOL on = !_off && [k isEqualToString:active];
        EHSetBg(_modeLed[k], on ? EH_MODE_ON : EH(70, 50, 30));
        float glow = on ? 0.9f : 0; if (_modeLed[k].layer.shadowOpacity != glow) _modeLed[k].layer.shadowOpacity = glow;      // spia accesa con alone
        UIButton *b = _keys[k]; if (!b) continue;
        CGFloat bw = on ? 3 : 1;
        if (b.layer.borderWidth != bw) { b.layer.borderWidth = bw; b.layer.borderColor = (on ? EH_MODE_ON : [UIColor colorWithWhite:0 alpha:0.55]).CGColor; }
        EHSetTitleColor(b, on ? EH(255, 200, 130) : EH_WHITE);
    }
    // i tasti di ogni terapia sono attivi solo nel loro modo (gli altri restano visibili ma spenti)
    BOOL pm = !_off && d.mode == SLDefibPacer, mm = !_off && d.mode == SLDefibManual, am = !_off && d.mode == SLDefibAED;
    // tasto spento = stesso tasto, più scuro e con la scritta grigia: OPACO (niente trasparenze, che costano a ogni fotogramma)
    NSDictionary *groups = @{@"RATE-": @(pm), @"RATE+": @(pm), @"MA-": @(pm), @"MA+": @(pm), @"DEMAND": @(pm), @"PACE": @(pm),
                             @"ENERGY-": @(mm), @"ENERGY+": @(mm), @"CHARGE": @(mm), @"DISARM": @(mm), @"SYNC": @(mm),
                             @"ANALYZE": @(am), @"SHOCK": @((BOOL)(mm || am))};
    for (NSString *k in groups) {
        UIButton *b = _keys[k]; BOOL on = [groups[k] boolValue];
        if (b.enabled == on && b.tag != 0) continue;            // nessun cambiamento: non si tocca il tasto
        if (b.tag == 0) { b.tag = 77; objc_setAssociatedObject(b, "ehbg", b.backgroundColor, OBJC_ASSOCIATION_RETAIN); }
        b.enabled = on;
        b.backgroundColor = on ? objc_getAssociatedObject(b, "ehbg") : ([k isEqualToString:@"SHOCK"] ? EH(112, 46, 26) : EH(50, 53, 58));   // la scarica resta arancio (spento = scuro)
        [b setTitleColor:EH(104, 109, 116) forState:UIControlStateDisabled];
    }
    EHSetText(_modeLbl, @{@"MODE-MON": @"MONITOR", @"MODE-DAE": @"DAE", @"MODE-MAN": @"DEFIBRILLATORE MANUALE", @"MODE-PACE": @"PACER"}[active]);
    EHSetTitle(_keys[@"PACE"], d.paceRunning ? @"FERMA" : @"AVVIA");
    EHSetTitleColor(_keys[@"PACE"], d.paceRunning ? EH_RED : EH(120, 220, 150));
    EHSetTitleColor(_keys[@"SYNC"], d.sync ? EH(30, 24, 8) : EH_AMBER);
    if (mm) EHSetBg(_keys[@"SYNC"], d.sync ? EH_AMBER : EH_KEY);
    EHSetTitle(_keys[@"SILENCE"], s.alarmsMuted ? @"RIATTIVA\nALLARMI" : @"SILENZIA\nALLARMI");
    [self updateTherapy:d];
}

// riquadro della terapia: cambia contenuto con il modo
- (void)updateTherapy:(SLDefibInfo *)d {
    CGFloat full = _chargeTrack.bounds.size.width;
    EHSetHidden(_thSync, !(d.mode == SLDefibManual && d.sync));
    EHSetHidden(_thBig2, YES); EHSetHidden(_thState, NO); EHSetHidden(_chargeTrack, YES);
    EHSetFrame(_thBig, CGRectMake(10, 26, 190, 64));
    NSString *shocks = d.shockCount ? [NSString stringWithFormat:@"Scariche erogate: %ld", (long)d.shockCount] : @"Nessuna scarica erogata";
    if (d.mode == SLDefibManual) {
        EHSetText(_thTitle, @"DEFIBRILLATORE MANUALE");
        EHSetText(_thBig, [NSString stringWithFormat:@"%ld J", (long)(d.charge == SLChargeNone ? d.energy : d.chargedEnergy ?: d.energy)]);
        EHSetText(_thState, d.charge == SLChargeCharging ? @"IN CARICA…" : (d.charge == SLChargeReady ? (d.syncPending ? @"IN ATTESA\nDELL'ONDA R" : @"CARICO\nPREMERE SCARICA") : @"PRONTO\nPER LA CARICA"));
        EHSetColor(_thState, d.charge == SLChargeReady ? EH_RED : EH_WHITE);
        EHSetHidden(_chargeTrack, NO);
        EHSetFrame(_chargeFill, CGRectMake(0, 0, full * (d.charge == SLChargeReady ? 1 : (d.charge == SLChargeCharging ? d.chargeProgress : 0)), 10));
        EHSetText(_thSub, [NSString stringWithFormat:@"%@%@", shocks, d.lastShockEnergy ? [NSString stringWithFormat:@"  ·  ultima: %ld J%@", (long)d.lastShockEnergy, d.lastShockSynced ? @" sincronizzata" : @""] : @""]);
    } else if (d.mode == SLDefibAED) {
        EHSetText(_thTitle, @"DAE — SEGUIRE LE ISTRUZIONI");
        EHSetFrame(_thBig, CGRectMake(10, 26, 96, 64));
        EHSetText(_thBig, (d.aedPhase == SLAedCPR || d.aedPhase == SLAedAnalyzing) && d.aedRemaining > 0 ? [NSString stringWithFormat:@"%ld:%02ld", (long)d.aedRemaining / 60, (long)d.aedRemaining % 60] : @"");
        EHSetFrame(_thState, CGRectMake(_thBig.text.length ? 112 : 10, 28, _thBig.text.length ? 314 : 416, 62));
        EHSetText(_thState, EHText(d.message) ?: @"");
        EHSetColor(_thState, d.aedPhase == SLAedReady ? EH_RED : EH_WHITE);
        EHSetHidden(_chargeTrack, d.charge == SLChargeNone);
        EHSetFrame(_chargeFill, CGRectMake(0, 0, full * (d.charge == SLChargeReady ? 1 : d.chargeProgress), 10));
        // ANDROID (funzioni 21/11): l'energia che il DAE caricherà davvero (pediatrica con placche pediatriche/bambino)
        EHSetText(_thSub, [NSString stringWithFormat:@"%@  ·  energia %ld J", shocks, (long)(d.aedEffectiveEnergy > 0 ? d.aedEffectiveEnergy : d.energy)]);
        return;
    } else if (d.mode == SLDefibPacer) {
        EHSetText(_thTitle, d.paceDemand ? @"PACER — MODO DEMAND" : @"PACER — MODO FISSO");
        EHSetText(_thBig, [NSString stringWithFormat:@"%ld", (long)d.paceSetRate]);
        EHSetHidden(_thBig2, NO); EHSetHidden(_thState, YES);
        EHSetText(_thBig2, [NSString stringWithFormat:@"%ld", (long)d.paceOutput]);
        NSString *st = !d.paceRunning ? @"fermo" : (d.pacePaused ? @"in pausa" : (!d.paceActive ? @"non stimola" : (d.paceCapture ? (d.paceMechanical ? @"CATTURA con polso" : @"cattura elettrica") : @"nessuna cattura")));
        EHSetText(_thSub, [NSString stringWithFormat:@"ppm (frequenza)          mA (uscita)          stato: %@", st]);
        EHSetFrame(_thBig, CGRectMake(10, 26, 150, 64)); EHSetFrame(_thBig2, CGRectMake(170, 26, 150, 64));
        return;
    } else {
        EHSetText(_thTitle, @"TERAPIA ELETTRICA");
        EHSetText(_thBig, @"");
        EHSetFrame(_thState, CGRectMake(10, 28, 416, 62));
        EHSetText(_thState, @"Solo monitoraggio.\nPer la terapia scegliere il modo:\nDAE · MANUALE · PACER"); EHSetColor(_thState, EH_GREY);
        EHSetText(_thSub, shocks);
        return;
    }
    EHSetFrame(_thState, CGRectMake(204, 28, 220, 62));
}

- (void)tick:(NSTimeInterval)now snapshot:(SLSnapshot *)s {
    _snap = s;
    SLDefibInfo *d = s.defib;
    BOOL run = s.simulationRunning && !_off;
    for (TraceView *t in @[_ecg, _pleth, _co2]) { if (run) [t advanceTo:now]; else [t resetAtTime:now]; }
    if (now - _lastSlow < 0.25) return;
    _lastSlow = now;
    BOOL blink = fmod(now, 0.5) < 0.25;
    EHSetText(_clock, [_fmt stringFromDate:[SFWallClock now]]);       // ANDROID (ora 22/11): ora sincronizzata con il controller
    NSInteger el = (NSInteger)(now - _onAt);
    EHSetText(_elapsed, [NSString stringWithFormat:@"%02ld:%02ld:%02ld", (long)el / 3600, (long)(el / 60) % 60, (long)el % 60]);
    [self updateBattery:s];
    EHSetText(_sp, s.spo2Displayable ? (s.lowPerfusion && fmod(now, 6) < 4 ? @"?" : SFNumStr(SFJ(@"spo2", s.monSpo2, 1), @"---")) : @"---");
    // valori in allarme lampeggianti, spia in alto
    NSDictionary *map = @{@"hr": _hr, @"spo2": _sp, @"etco2": _et, @"nibp": _nibp};
    for (NSString *k in map) { NSInteger l2 = [_severity[k] integerValue]; EHSetAlpha((UILabel *)map[k], (l2 >= 2 && !blink) ? 0.3 : 1); }
    EHSetBg(_alarmLamp, _off ? EH(60, 20, 18) : (_alarmLevel == 3 ? (blink ? EH(255, 40, 30) : EH(90, 20, 18)) : (_alarmLevel > 0 ? (fmod(now, 1) < 0.5 ? EH(250, 200, 30) : EH(90, 70, 16)) : EH(60, 20, 18))));
    // ANDROID (guasti 22/11): da spento la spia sopra ACCENSIONE fa da spia di prontezza: ambra lampeggiante = attenzione,
    // rossa fissa = guasto, ambra fissa = autotest dopo la batteria; pronto = spenta come prima
    UIColor *pl = EH(40, 60, 44);
    if (!_off) pl = EH(70, 235, 110);
    else if (s.deviceSelfTest) pl = EH(250, 176, 40);
    else if ([s.deviceReadiness isEqualToString:@"attention"]) pl = fmod(now, 1) < 0.5 ? EH(250, 176, 40) : EH(80, 60, 24);
    else if ([s.deviceReadiness isEqualToString:@"fault"]) pl = EH(240, 56, 46);
    EHSetBg(_powerLed, pl);
    [_beeper tick:now snapshot:s sound:_sound];
    BOOL ready = !_off && d.charge == SLChargeReady && !d.syncPending;
    EHSetBg(_shockLamp, ready ? (blink ? EH(255, 196, 92) : EH(236, 96, 40)) : EH(58, 26, 20));      // anello-spia: acceso e lampeggiante solo a defibrillatore carico
    // riga dei messaggi: nota del dispositivo, messaggio della terapia (manuale e pacer), poi l'allarme
    NSString *m = (_note && now < _noteUntil) ? _note : nil;
    if (!m) _note = nil;
    if (!m && (d.mode == SLDefibManual || d.mode == SLDefibPacer)) m = EHText(d.message);
    BOOL isAlarm = NO;
    if (!m.length && _alarmLevel > 0) { m = _muted ? [NSString stringWithFormat:@"Allarmi silenziati %ld s · %@", (long)_mutedRem, _alarmText ?: @""] : _alarmText; isAlarm = YES; }
    // ANDROID (funzioni 21/11, guasti 22/11): allarmi tecnici simulati che AlarmManager non produce (CO2 linea occlusa, batteria
    // scarica) e malfunzionamenti del dispositivo, con i testi di extraH (il monitoraggio resta; il guasto blocca la terapia)
    if (!m.length && !_off) {
        NSMutableArray<NSString *> *tech = [NSMutableArray array];
        for (NSString *k in s.technicalAlarms)
            if ([k isEqualToString:@"etco2_occlusion"] || [k isEqualToString:@"low_battery"]) { NSString *t = SLTechnicalAlarmText(k); if (t.length) [tech addObject:t]; }
        for (NSString *f in [self faultAlarms:s]) if (![tech containsObject:f]) [tech addObject:f];
        if (tech.count) { m = [tech componentsJoinedByString:@"  ·  "]; isAlarm = YES; }
    }
    EHSetText(_msg, m ?: @"");
    EHSetColor(_msg, isAlarm ? (_alarmLevel == 3 ? EH_RED : EH_AMBER) : EH_WHITE);
    [self updateTherapy:d];
}

// ANDROID (batteria 21/11, guasti 22/11): icona comune + percentuale; «BATT.» in rosso con l'allarme tecnico simulato
// «batteria scarica»; con un malfunzionamento della batteria si vede la batteria SIMULATA (fulmine + scariche residue).
- (void)updateBattery:(SLSnapshot *)s {
    SFBatteryState real = SFBatteryRead(), sim = real;
    BOOL isSim = SFBatterySimFor(s, &sim);
    BOOL lowBatt = [s.technicalAlarms containsObject:@"low_battery"], bolt = NO;
    NSString *t;
    if (isSim) { if (s.batteryShocksLeft >= 0) { t = [NSString stringWithFormat:@"%ld", (long)s.batteryShocksLeft]; bolt = YES; } else t = @"BATT."; }
    else if (lowBatt) t = @"BATT.";
    else t = real.level < 0 ? @"--%" : [NSString stringWithFormat:@"%ld%%", (long)lroundf(real.level * 100)];
    if (![_batt.text isEqualToString:t]) {
        _batt.text = t;
        CGFloat w = ceil([t sizeWithAttributes:@{NSFontAttributeName: _batt.font}].width);
        EHSetFrame(_battBolt, CGRectMake(CGRectGetMaxX(_batt.frame) - w - 12, 5, 10, 14));
    }
    EHSetColor(_batt, isSim ? SFBatteryColor(sim.level) : ((lowBatt || (real.level >= 0 && real.level < 0.2f)) ? EH_RED : EH_WHITE));
    EHSetHidden(_battBolt, !bolt);
    SFBatteryState shown = real;
    if (isSim) shown = sim; else if (lowBatt) { shown.level = 0.05f; shown.charging = NO; }
    [_battIcon update:shown];
}

- (void)resetTracesAt:(NSTimeInterval)t { for (TraceView *v in @[_ecg, _pleth, _co2]) [v resetAtTime:t]; }

#pragma mark - Azioni

- (BOOL)cmd:(NSString *)name value:(id)value {
    NSMutableDictionary *c = [@{@"command": name} mutableCopy];
    if (value) c[@"value"] = value;
    NSString *err = nil;
    BOOL ok = [_state applyCommand:c error:&err];
    if ([name hasPrefix:@"defib_"]) SFLog(@"ExtraHView: %@ %@ -> %@", name, value ?: @"", ok ? @"ok" : @"rifiutato");
    _snap = [_state snapshot]; [self updateWithSnapshot:_snap];
    return ok;
}

// ANDROID (guasti 22/11): scritte dei malfunzionamenti simulati per la riga degli allarmi tecnici
- (NSArray<NSString *> *)faultAlarms:(SLSnapshot *)s {
    NSMutableArray<NSString *> *a = [NSMutableArray array];
    void (^add)(NSString *) = ^(NSString *t) { if (t.length) [a addObject:t]; };
    if ([s fault:@"service_required"]) add(SLDeviceFaultScreen(@"extrah", @"svc"));
    if ([s fault:@"battery_replace"]) add(SLDeviceFaultScreen(@"extrah", @"battery_replace"));
    else if ([s fault:@"battery_low"]) add(SLDeviceFaultScreen(@"extrah", @"battery_low"));
    if ([s fault:@"pads_damaged"]) add(@"PIASTRE DANNEGGIATE");
    if ([s fault:@"pads_expired"]) add(SLDeviceFaultScreen(@"extrah", @"pads_expired"));
    if ([s fault:@"maintenance"]) add(SLDeviceFaultScreen(@"extrah", @"maintenance"));
    if ([s fault:@"shock_button_stuck"]) add(@"TASTO SCARICA BLOCCATO");
    if ([s fault:@"temperature"]) add(SLDeviceFaultScreen(@"extrah", @"temperature"));
    if ([s fault:@"memory_full"]) add(SLDeviceFaultScreen(@"extrah", @"memory"));
    return a;
}

- (void)kPower {
    _off = !_off;
    _state.devicePowered = !_off;
    if (!_off && !_state.devicePowered) { _off = YES; return; }      // ANDROID (guasti 22/11): batteria simulata esaurita: non si accende
    _offCover.hidden = !_off;
    [self closePopup];
    if (_off) { [_ecg12 close]; _ecg12 = nil; [_tx cancel]; }        // ANDROID (extraH 25/11)
    if (_off) { if (_snap.defib.paceRunning) [self cmd:@"defib_pacer" value:@{@"running": @NO}]; [self cmd:@"defib_mode" value:@"off"]; }
    else {
        _onAt = CACurrentMediaTime(); [self resetTracesAt:_onAt];
        NSString *f = [self faultAlarms:[_state snapshot]].firstObject;      // ANDROID (guasti 22/11)
        [self note:f ? [@"Autotest: " stringByAppendingString:f] : @"Autotest superato"];
    }
    [self updateWithSnapshot:[_state snapshot]];
}

// ANDROID (connettori 22/11, BugFix #2): le sonde si collegano e si staccano anche a dispositivo SPENTO (il cavo si inserisce
// a prescindere; all'accensione il monitor le trova già collegate). Un secondo tocco su una presa collegata stacca la sonda.
- (void)plugTapped:(UIButton *)b {
    NSString *sensor = _plugSensor[b.accessibilityIdentifier ?: @""];
    if (!sensor) return;
    SFPlugToggle(_state, sensor);
    _snap = [_state snapshot]; [self updateWithSnapshot:_snap];
}

- (void)kLead {
    if (![self on]) return;
    if (_snap.ecgConnected && _snap.padsConnected) { _leadPads = !_leadPads; [self updateWithSnapshot:_snap]; }
    else [self note:_snap.ecgConnected || _snap.padsConnected ? @"Una sola sorgente ECG collegata" : @"Collegare gli elettrodi ECG o le piastre"];
}
// i tasti del modo sono a scatto: di nuovo lo stesso tasto spegne la terapia (resta il monitoraggio)
- (void)modeTapped:(UIButton *)b {
    if (![self on]) return;
    SLDefibInfo *d = _snap.defib;
    NSString *want = @[@"off", @"aed", @"manual", @"pacer"][(NSUInteger)b.tag];
    if ((b.tag == 1 && d.mode == SLDefibAED) || (b.tag == 2 && d.mode == SLDefibManual) || (b.tag == 3 && d.mode == SLDefibPacer)) { want = @"off"; b = nil; }
    NSInteger tag = b ? b.tag : 0;
    if (d.paceRunning && tag != 3) [self cmd:@"defib_pacer" value:@{@"running": @NO}];
    if (d.sync && tag != 2) [self cmd:@"defib_sync" value:@NO];
    [self cmd:@"defib_mode" value:want];
}

// scala delle energie di extraH (bifasico): sottoinsieme di quelle del modello
+ (NSArray<NSNumber *> *)energies { return @[@5, @10, @20, @30, @50, @70, @100, @120, @150, @170, @200, @300, @360]; }
- (void)energyStep:(NSInteger)dir {
    if (![self on]) return;
    if (_snap.defib.mode != SLDefibManual) { [self note:@"L'energia si sceglie nel modo MANUALE"]; return; }
    NSArray<NSNumber *> *list = [ExtraHView energies];
    NSInteger cur = _snap.defib.energy, i = 0;
    for (NSInteger k = 0; k < (NSInteger)list.count; k++) if (list[(NSUInteger)k].integerValue <= cur) i = k;
    i = MAX(0, MIN((NSInteger)list.count - 1, i + dir));
    [self cmd:@"defib_energy" value:list[(NSUInteger)i]];
}
- (void)kEnergyUp { [self energyStep:1]; }
- (void)kEnergyDown { [self energyStep:-1]; }
- (void)kCharge {
    if (![self on]) return;
    if (_snap.defib.mode != SLDefibManual) { [self note:@"La carica manuale è nel modo MANUALE"]; return; }
    if (![self cmd:@"defib_charge" value:nil] && !_snap.padsConnected) [self note:@"Collegare le piastre"];
}
- (void)kDisarm { if ([self on] && _snap.defib.charge != SLChargeNone) { [self cmd:@"defib_disarm" value:nil]; [self note:@"Carica annullata"]; } }
- (void)kShock { if (![self on]) return; if (_shockDownSent) { [self kShockRelease]; return; } [self cmd:@"defib_shock" value:nil]; }
// ANDROID (difetti clinici 22/11, AE-09): con SYNC si tiene premuto SCARICA fino all'onda R. Alla pressione la scarica va in
// attesa dell'onda R; rilasciato prima, non parte (defib_shock_release). Senza SYNC la scarica parte al tocco come prima.
- (BOOL)shockSyncArmed { SLDefibInfo *d = [_state snapshot].defib; return d.mode == SLDefibManual && d.sync; }
- (void)kShockDown { if ([self on] && [self shockSyncArmed]) { _shockDownSent = YES; [self cmd:@"defib_shock" value:nil]; } }
- (void)kShockRelease { if (_shockDownSent) { _shockDownSent = NO; [self cmd:@"defib_shock_release" value:nil]; } }
- (void)kSync {
    if (![self on]) return;
    if (_snap.defib.mode != SLDefibManual) { [self note:@"SYNC è disponibile nel modo MANUALE"]; return; }
    [self cmd:@"defib_sync" value:@((BOOL)!_snap.defib.sync)];
}
- (void)kAnalyze {
    if (![self on]) return;
    if (_snap.defib.mode != SLDefibAED) { [self note:@"L'analisi è nel modo DAE"]; return; }
    [self cmd:@"defib_analyze" value:nil];
}
- (void)kNibp { if ([self on]) { [_state startNibpMeasurementError:NULL]; [self updateWithSnapshot:[_state snapshot]]; } }
- (void)kSilence { if ([self on]) [self cmd:@"mute_alarms" value:[_state snapshot].alarmsMuted ? @NO : @120]; }
- (BOOL)pacer { if (![self on]) return NO; if (_snap.defib.mode != SLDefibPacer) { [self note:@"Prima scegliere il modo PACER"]; return NO; } return YES; }
- (void)kRateUp   { if ([self pacer]) [self cmd:@"defib_pacer" value:@{@"rate": @(MIN(180, _snap.defib.paceSetRate + 5))}]; }
- (void)kRateDown { if ([self pacer]) [self cmd:@"defib_pacer" value:@{@"rate": @(MAX(30, _snap.defib.paceSetRate - 5))}]; }
- (void)kMaUp     { if ([self pacer]) [self cmd:@"defib_pacer" value:@{@"output_ma": @(MIN(200, _snap.defib.paceOutput + 5))}]; }
- (void)kMaDown   { if ([self pacer]) [self cmd:@"defib_pacer" value:@{@"output_ma": @(MAX(0, _snap.defib.paceOutput - 5))}]; }
- (void)kDemand   { if ([self pacer]) [self cmd:@"defib_pacer" value:@{@"demand": @((BOOL)!_snap.defib.paceDemand)}]; }
- (void)kPace     { if ([self pacer]) [self cmd:@"defib_pacer" value:@{@"running": @((BOOL)!_snap.defib.paceRunning)}]; }

#pragma mark - Menu

- (void)closePopup {
    [_popup removeFromSuperview]; _popup = nil;
    for (NSString *k in @[@"M-ECG12", @"M-TX", @"M-VOLUMI", @"M-CHIUDI", @"TX-ANNULLA"]) [_keys removeObjectForKey:k];
    for (NSString *k in [_keys.allKeys copy]) if ([k hasPrefix:@"TX-SITE-"]) [_keys removeObjectForKey:k];
}
// riga di un menu del dispositivo (tasto largo, scritta bianca)
- (UIButton *)menuRow:(NSString *)key title:(NSString *)title y:(CGFloat)y width:(CGFloat)w in:(UIView *)popup action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(16, y, w, 52); b.backgroundColor = EH_KEY; b.layer.borderWidth = 1; b.layer.borderColor = EH(110, 115, 122).CGColor;
    [b setTitle:title forState:UIControlStateNormal]; [b setTitleColor:EH_WHITE forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:16]; b.titleLabel.adjustsFontSizeToFitWidth = YES; b.titleLabel.minimumScaleFactor = 0.6;
    b.titleEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 8);
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [popup addSubview:b]; _keys[key] = b;
    return b;
}
- (UIView *)popupFrame:(CGRect)f title:(NSString *)title {
    UIView *p = [[UIView alloc] initWithFrame:f];
    p.backgroundColor = EH(24, 26, 30); p.layer.borderWidth = 2; p.layer.borderColor = EH_ACCENT.CGColor;
    [self label:CGRectMake(16, 10, f.size.width - 32, 26) in:p size:17 bold:YES color:EH_ACCENT align:NSTextAlignmentLeft].text = title;
    return p;
}
// MENU del dispositivo. ANDROID (menu ☰ 21/11): niente «Layout del monitor» né «Controller e PIN»: sono nel menu ☰ dell'istruttore;
// da spento il tasto non fa nulla.
- (void)kMenu {
    if (![self on]) return;
    if (_popup) { [self closePopup]; return; }
    _popup = [self popupFrame:CGRectMake(kEHScrX + 6 + 134, kEHScrY + 6 + 100, 380, 300) title:@"Menu"];
    NSArray *rows = @[@[@"M-ECG12", @"ECG a 12 derivazioni", NSStringFromSelector(@selector(m12))],          // ANDROID (extraH 25/11)
                      @[@"M-TX", _tx.active ? @"Annulla la trasmissione" : @"Trasmetti l'ultimo ECG", NSStringFromSelector(@selector(mTx))],
                      @[@"M-VOLUMI", @"Volumi", NSStringFromSelector(@selector(mVolumes))],
                      @[@"M-CHIUDI", @"Chiudi", NSStringFromSelector(@selector(closePopup))]];
    CGFloat y = 46;
    for (NSArray *r in rows) { [self menuRow:r[0] title:r[1] y:y width:348 in:_popup action:NSSelectorFromString(r[2])]; y += 60; }
    // ANDROID (audit 21/11): il riquadro è alto quanto le voci e resta centrato dove stava
    CGFloat ph = y + 8; CGRect f = _popup.frame;
    _popup.frame = CGRectMake(f.origin.x, f.origin.y + floor((300 - ph) / 2), f.size.width, ph);
    [self addSubview:_popup];
}
- (void)mVolumes { [self closePopup]; if (self.onVolumes) self.onVolumes(); }

// ANDROID (extraH 25/11) — ECG a 12 derivazioni e trasmissione simulata. La carta è quella comune (SFEcg12View, stile B); la
// trasmissione non usa nessuna rete: mostra le fasi con tempi realistici e scrive nel registro «12 derivazioni trasmesso a …»
// (tag ecg12_tx): la regia risponde facendo da Centrale Operativa (risposte mostrate da MonitorViewController).
- (void)m12 {
    [self closePopup];
    if (_ecg12) return;
    if (!_snap.ecgConnected) { [self note:@"12 derivazioni: collegare gli elettrodi ECG"]; return; }
    __weak ExtraHView *ws = self;
    SFEcg12View *v = SFEcg12Show(self, _state, _engine, SFEcg12StyleB, @"extrah",
        ^(SFEcg12Record *r) { ExtraHView *me = ws; if (!me) return; me->_txRec = r; [me txMenu]; },
        ^{ ExtraHView *me = ws; if (!me) return; me->_ecg12 = nil; [me->_keys removeObjectForKey:@"ECG12-TX"]; [me->_keys removeObjectForKey:@"ECG12-CHIUDI"]; });
    _ecg12 = v;
    if (v.txButton) _keys[@"ECG12-TX"] = v.txButton;
    for (UIView *sv in v.subviews)
        if ([sv isKindOfClass:[UIButton class]] && [sv.accessibilityIdentifier isEqualToString:@"ECG12-CHIUDI"]) _keys[@"ECG12-CHIUDI"] = (UIButton *)sv;
}
- (void)mTx {
    [self closePopup];
    if (_tx.active) { [_tx cancel]; return; }
    SFEcg12Record *r = [SFEcg12Tx list:_state].firstObject;
    if (!r) { _txRec = nil; [self note:@"Nessun ECG a 12 derivazioni in memoria"]; return; }
    _txRec = r; [self txMenu];
}
- (void)txMenu {
    SFEcg12Record *rec = _txRec;
    if (!rec || ![self on]) return;
    if (_tx.active) { [self note:@"Trasmissione già in corso"]; return; }
    [self closePopup];
    NSArray<NSString *> *sites = [SFEcg12Tx sites];
    NSUInteger n = sites.count;
    _popup = [self popupFrame:CGRectMake(kEHScrX + 6 + 104, kEHScrY + 6 + 80, 440, 46 + 60 * (n + 1) + 8)
                        title:[NSString stringWithFormat:@"Trasmetti l'ECG delle %@ a…", [rec time]]];
    CGFloat y = 46;
    for (NSUInteger i = 0; i < n; i++) {
        NSString *site = sites[i];
        UIButton *b = [self menuRow:[NSString stringWithFormat:@"TX-SITE-%lu", (unsigned long)i]
                              title:[rec.sent containsObject:site] ? [@"✓︎ " stringByAppendingString:site] : site
                                  y:y width:408 in:_popup action:@selector(txSiteTapped:)];
        b.tag = (NSInteger)i; y += 60;
    }
    [self menuRow:@"TX-ANNULLA" title:@"Annulla" y:y width:408 in:_popup action:@selector(closePopup)];
    [self addSubview:_popup];
}
- (void)txSiteTapped:(UIButton *)b {
    NSArray<NSString *> *sites = [SFEcg12Tx sites];
    SFEcg12Record *rec = _txRec;
    [self closePopup];
    if (b.tag < 0 || (NSUInteger)b.tag >= sites.count || !rec) return;
    [self txStart:sites[(NSUInteger)b.tag] record:rec];
}
- (void)txStart:(NSString *)site record:(SFEcg12Record *)rec {
    if (_tx.active) return;
    __weak ExtraHView *ws = self;
    SFEcg12TxJob *job = [[SFEcg12TxJob alloc] initWithSite:site record:rec layout:@"extrah" status:^(NSString *ph) {
        ExtraHView *me = ws; if (!me) return;
        NSDictionary *t = @{@"attempt": @"Trasmissione dell'ECG: avvio", @"connecting": @"Trasmissione: connessione in corso",
                            @"connected": @"Trasmissione: connesso", @"sending": [@"Trasmissione dell'ECG a " stringByAppendingString:site],
                            @"done": [@"ECG trasmesso a " stringByAppendingString:site]};
        [me note:t[ph ?: @""] ?: @"Trasmissione annullata"];
    } done:^(BOOL ok) {
        if (!ok) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            ExtraHView *me = ws; if (me && !me->_tx.active && [me on]) [me note:[@"ECG trasmesso a " stringByAppendingString:site]];
        });
    }];
    _tx = job; [job start];
}

#pragma mark - Autotest

- (BOOL)tapKey:(NSString *)k {
    UIButton *target = _keys[k];
    if (!target) { SFLog(@"SELFTEST tasto %@ inesistente", k); return NO; }
    UIWindow *w = self.window;
    CGPoint p = [target convertPoint:CGPointMake(CGRectGetMidX(target.bounds), CGRectGetMidY(target.bounds)) toView:w];
    UIView *c = [w hitTest:p withEvent:nil]; while (c && ![c isKindOfClass:[UIControl class]]) c = c.superview;
    BOOL ok = c == target;
    if (!ok) SFLog(@"SELFTEST tasto %@ -> SBAGLIATO (%@)", k, NSStringFromClass([c class]));
    if ([c isKindOfClass:[UIControl class]]) { [(UIControl *)c sendActionsForControlEvents:UIControlEventTouchDown]; [(UIControl *)c sendActionsForControlEvents:UIControlEventTouchUpInside]; }
    _snap = [_state snapshot]; [self updateWithSnapshot:_snap];
    return ok;
}

- (void)runSelfTestWithShot:(void (^)(NSString *))shot done:(void (^)(NSInteger))done {
    __block NSInteger fails = 0;
    ExtraHView *me = self; SimulationState *st = _state;
    void (^check)(BOOL, NSString *) = ^(BOOL c, NSString *what) { if (!c) fails++; SFLog(@"SELFTEST %@ %@", c ? @"PASS" : @"FAIL", what); };
    void (^set)(NSString *, id) = ^(NSString *cmd, id v) {
        NSMutableDictionary *d = [@{@"command": cmd} mutableCopy]; if (v) d[@"value"] = v;
        if ([cmd isEqualToString:@"set_rhythm"]) d[@"onset"] = @"immediate";
        [st applyCommand:d error:NULL];
    };
    SLDefibInfo *(^D)(void) = ^SLDefibInfo *{ return [st snapshot].defib; };
    NSMutableArray *steps = [NSMutableArray array];
    void (^step)(double, dispatch_block_t) = ^(double delay, dispatch_block_t b) { [steps addObject:@[@(delay), [b copy]]]; };
    // prese: id del tasto -> sonda
    NSArray<NSArray<NSString *> *> *plugs = @[@[@"PLUG-ECG", @"ecg"], @[@"PLUG-SPO2", @"spo2"], @[@"PLUG-NIBP", @"nibp"],
                                              @[@"PLUG-CO2", @"etco2"], @[@"PLUG-TEMP", @"temp"], @[@"PLUG-PLACCHE", @"pads"]];

    // (a) a dispositivo SPENTO: MENU non fa nulla, ogni presa si collega e si stacca (CN4, BugFix #2), il dispositivo resta spento
    step(0.8, ^{ shot(@"E00-spento");
                 { __block BOOL lm = NO; void (^old)(void) = me.onLayoutMenu; me.onLayoutMenu = ^{ lm = YES; }; [me tapKey:@"MENU"];
                   check(!lm && !me->_popup, @"spento: MENU non apre nulla (i layout sono nel menu ☰)"); me.onLayoutMenu = old; }
                 BOOL plate = NO; for (UIView *v in me.subviews) if ([v.accessibilityIdentifier isEqualToString:@"LAYOUT"] && !v.hidden) plate = YES;
                 check(!plate, @"targhetta Layout non visibile (menu ☰)");
                 CGRect mf = [me menuButtonFrame]; BOOL free = mf.size.width >= 44 && mf.size.height >= 44;
                 for (NSString *k in me->_keys) if (CGRectIntersectsRect(mf, [me->_keys[k] convertRect:me->_keys[k].bounds toView:me])) { free = NO; SFLog(@"SELFTEST ☰ sopra %@", k); }
                 check(free, @"tasto ☰ in un punto libero (almeno 44 pt)");
                 for (NSArray *p in plugs) set(@"set_sensor", @{@"sensor": p[1], @"connected": @NO});
                 me->_snap = [st snapshot]; [me updateWithSnapshot:me->_snap];
                 for (NSArray *p in plugs) {
                     BOOL hit = [me tapKey:p[0]];
                     check(hit && SFSensorConnected([st snapshot], p[1]) && me->_off && !st.devicePowered,
                           [NSString stringWithFormat:@"spento: %@ tocco -> spina collegata, dispositivo spento", p[0]]);
                 } });
    step(0.5, ^{ shot(@"E00a-spento-sonde-collegate");
                 for (NSArray *p in plugs) {
                     [me tapKey:p[0]];
                     check(!SFSensorConnected([st snapshot], p[1]) && me->_off && !st.devicePowered,
                           [NSString stringWithFormat:@"spento: %@ secondo tocco -> sonda staccata", p[0]]);
                 } });
    step(0.5, ^{ shot(@"E00b-spento-sonde-staccate");
                 check([me tapKey:@"POWER"] && !me->_off && [st snapshot].devicePowered, @"accensione"); });
    step(0.4, ^{ NSInteger bad = 0;
                 for (NSString *k in me->_keys) { UIButton *t = me->_keys[k];
                     CGPoint p = [t convertPoint:CGPointMake(CGRectGetMidX(t.bounds), CGRectGetMidY(t.bounds)) toView:me.window];
                     UIView *h = [me.window hitTest:p withEvent:nil]; while (h && ![h isKindOfClass:[UIControl class]]) h = h.superview;
                     if (!t.enabled) continue;                    // i tasti di un'altra terapia sono spenti: si provano nel loro modo
                     if (h != t) { bad++; SFLog(@"SELFTEST tasto non raggiungibile: %@", k); } }
                 check(bad == 0, [NSString stringWithFormat:@"tasti attivi tutti raggiungibili (%lu in tutto)", (unsigned long)me->_keys.count]);
                 check(!me->_keys[@"CHARGE"].enabled && !me->_keys[@"PACE"].enabled && !me->_keys[@"ANALYZE"].enabled && !me->_keys[@"SHOCK"].enabled, @"solo monitoraggio: i tasti della terapia sono spenti");
                 for (NSArray *p in plugs) [me tapKey:p[0]];
                 SLSnapshot *sn = [st snapshot];
                 check(sn.ecgConnected && sn.spo2Connected && sn.nibpConnected && sn.etco2Connected && sn.tempConnected && sn.padsConnected, @"prese: tutti i sensori collegati");
                 check([me tapKey:@"LEAD"] && me->_pads, @"DERIVAZIONE: piastre"); [me tapKey:@"LEAD"]; check(!me->_pads, @"DERIVAZIONE: II");
                 [me tapKey:@"PLUG-ECG"]; check(![st snapshot].ecgConnected, @"un secondo tocco scollega");
                 [me tapKey:@"PLUG-ECG"]; check([st snapshot].ecgConnected, @"un terzo tocco ricollega");
                 check([me tapKey:@"NIBP"] && [st snapshot].nibpStatus == SLNibpMeasuring, @"AVVIA NIBP");
                 check([me tapKey:@"SILENCE"] && [st snapshot].alarmsMuted, @"SILENZIA ALLARMI"); [me tapKey:@"SILENCE"]; check(![st snapshot].alarmsMuted, @"RIATTIVA ALLARMI");
                 check([me tapKey:@"MENU"] && me->_popup && me->_keys[@"M-ECG12"] && me->_keys[@"M-TX"], @"MENU: finestra (12 derivazioni, trasmissione, volumi)");
                 { __block BOOL v = NO; void (^old)(void) = me.onVolumes; me.onVolumes = ^{ v = YES; }; [me tapKey:@"M-VOLUMI"]; check(v && !me->_popup, @"Menu › Volumi"); me.onVolumes = old; } });
    step(2.5, ^{ shot(@"E01-monitor"); });
    // manuale su FV: energia, carica, scarica
    step(0.3, ^{ set(@"set_rhythm", @"vf");
                 check([me tapKey:@"MODE-MAN"] && D().mode == SLDefibManual, @"modo MANUALE");
                 check(me->_keys[@"MODE-MAN"].layer.borderWidth == 3 && me->_keys[@"MODE-DAE"].layer.borderWidth == 1, @"modo scelto evidenziato (spia e bordo)");
                 NSInteger e0 = D().energy; [me tapKey:@"ENERGY+"]; check(D().energy > e0, [NSString stringWithFormat:@"1 energia + (%ld -> %ld J)", (long)e0, (long)D().energy]);
                 [me tapKey:@"ENERGY-"]; check(D().energy == e0, @"1 energia −");
                 while (D().energy < 200) [me tapKey:@"ENERGY+"]; check(D().energy == 200, @"energia 200 J");
                 check([me tapKey:@"CHARGE"] && D().charge == SLChargeCharging, @"2 CARICA"); });
    step(2.5, ^{ shot(@"E02-in-carica"); });
    step(4.5, ^{ check(D().charge == SLChargeReady && D().chargedEnergy == 200, @"carico a 200 J"); shot(@"E03-carico");
                 check([me tapKey:@"DISARM"] && D().charge == SLChargeNone, @"ANNULLA CARICA"); [me tapKey:@"CHARGE"]; });
    step(7.0, ^{ check([me tapKey:@"SHOCK"] && D().shockCount == 1, @"3 SCARICA erogata"); });
    step(1.5, ^{ shot(@"E04-dopo-scarica");
                 set(@"set_rhythm", @"afib"); check([me tapKey:@"SYNC"] && D().sync, @"SYNC attivo"); [me tapKey:@"SYNC"]; check(!D().sync, @"SYNC spento"); });
    // pacer su bradicardia
    step(0.3, ^{ set(@"set_rhythm", @"sinus_bradycardia"); set(@"set_heart_rate", @38);
                 check(!me->_keys[@"RATE+"].enabled, @"tasti del pacer spenti fuori dal modo PACER");
                 check([me tapKey:@"MODE-PACE"] && D().mode == SLDefibPacer, @"modo PACER");
                 NSInteger r0 = D().paceSetRate; [me tapKey:@"RATE+"]; [me tapKey:@"RATE+"]; check(D().paceSetRate == r0 + 10, @"FREQ + (5 ppm a tocco)");
                 while (D().paceOutput < 90) [me tapKey:@"MA+"]; check(D().paceOutput == 90, @"mA + fino a 90 mA");
                 BOOL dm = D().paceDemand; [me tapKey:@"DEMAND"]; check(D().paceDemand != dm, @"DEMAND / FISSO"); [me tapKey:@"DEMAND"];
                 check([me tapKey:@"PACE"] && D().paceRunning, @"AVVIA PACER"); });
    step(3.5, ^{ check(D().paceCapture, @"cattura sopra la soglia"); shot(@"E05-pacer");
                 check([me tapKey:@"PACE"] && !D().paceRunning, @"FERMA PACER");
                 check([me tapKey:@"MODE-PACE"] && D().mode == SLDefibOff, @"di nuovo PACER: terapia spenta, solo monitoraggio"); });
    // DAE su FV
    step(0.3, ^{ set(@"set_rhythm", @"vf"); check([me tapKey:@"MODE-DAE"] && D().mode == SLDefibAED && D().aedPhase == SLAedAnalyzing, @"modo DAE: analisi"); });
    step(17.0, ^{ check(D().aedPhase == SLAedReady, @"DAE: scarica consigliata, carico"); shot(@"E06-dae");
                  check([me tapKey:@"SHOCK"] && D().aedPhase == SLAedCPR && D().shockCount == 2, @"DAE: scarica, poi RCP"); });
    step(1.5, ^{ shot(@"E07-dae-rcp"); check([me tapKey:@"ANALYZE"] && D().aedPhase == SLAedAnalyzing, @"ANALIZZA: nuova analisi");
                 check([me tapKey:@"MODE-DAE"] && D().mode == SLDefibOff, @"di nuovo DAE: solo monitoraggio");
                 set(@"set_rhythm", @"sinus"); });
    // 12 derivazioni dal MENU del dispositivo e trasmissione alla Centrale Operativa
    step(0.5, ^{ [me tapKey:@"MENU"]; check([me tapKey:@"M-ECG12"] && me->_ecg12 && !me->_popup, @"MENU › ECG a 12 derivazioni: carta aperta"); });
    step(2.0, ^{ shot(@"E08-12d-aperta");
                 check(me->_keys[@"ECG12-TX"] && me->_keys[@"ECG12-CHIUDI"], @"12D: tasti Trasmetti e Chiudi");
                 check([me tapKey:@"ECG12-TX"] && !me->_ecg12 && me->_popup && me->_keys[@"TX-SITE-0"], @"12D › Trasmetti: scelta del destinatario");
                 shot(@"E09-12d-destinatario");
                 check([me tapKey:@"TX-SITE-0"] && me->_tx.active && !me->_popup, @"trasmissione avviata"); });
    step(2.5, ^{ shot(@"E10-12d-trasmissione"); check(me->_tx.phase.length > 0, [NSString stringWithFormat:@"trasmissione: fase %@", me->_tx.phase]);
                 [me tapKey:@"MENU"]; check([me tapKey:@"M-TX"] && !me->_tx.active, @"MENU › Annulla la trasmissione");
                 [me tapKey:@"MENU"]; [me tapKey:@"M-ECG12"]; });
    step(1.5, ^{ check(me->_ecg12 != nil, @"12D riaperta");
                 check([me tapKey:@"ECG12-CHIUDI"] && !me->_ecg12 && !me->_keys[@"ECG12-TX"], @"12D chiusa");
                 shot(@"E11-12d-chiusa"); });
    // malfunzionamenti: scritte di extraH nella riga degli allarmi tecnici, batteria simulata con le scariche residue
    step(0.5, ^{ set(@"set_device_fault", @{@"kind": @"pads_expired", @"on": @YES}); set(@"set_device_fault", @{@"kind": @"battery_low", @"on": @YES});
                 me->_note = nil; });
    step(1.2, ^{ SLSnapshot *sn = [st snapshot]; NSString *pe = SLDeviceFaultScreen(@"extrah", @"pads_expired");
                 check(pe.length && [[me faultAlarms:sn] containsObject:pe], [NSString stringWithFormat:@"guasto: «%@» tra gli allarmi tecnici", pe]);
                 if (me->_alarmLevel == 0) check([me->_msg.text containsString:pe], @"guasto: scritta nella riga dei messaggi");
                 check(!me->_battBolt.hidden && sn.batteryShocksLeft >= 0 && [me->_batt.text isEqualToString:[NSString stringWithFormat:@"%ld", (long)sn.batteryShocksLeft]],
                       @"batteria simulata: fulmine e scariche residue");
                 shot(@"E12-guasti");
                 set(@"clear_device_faults", nil); });
    // batteria: allarme tecnico simulato «batteria scarica», poi di nuovo la batteria del tablet
    step(0.5, ^{ check(![st snapshot].deviceFaults.count, @"guasti tolti");
                 set(@"set_technical_alarm", @{@"kind": @"low_battery", @"on": @YES}); });
    step(1.0, ^{ check([me->_batt.text isEqualToString:@"BATT."] && [me->_batt.textColor isEqual:EH_RED], @"batteria scarica simulata: BATT. in rosso");
                 shot(@"E13-batteria");
                 set(@"set_technical_alarm", @{@"kind": @"low_battery", @"on": @NO}); });
    step(1.0, ^{ check(![me->_batt.text isEqualToString:@"BATT."] && me->_battBolt.hidden, @"batteria del tablet di nuovo a schermo");
                 check([me tapKey:@"POWER"] && me->_off && D().mode == SLDefibOff, @"spegnimento");
                 set(@"set_device_fault", @{@"kind": @"service_required", @"on": @YES}); });
    // da spento: spia di prontezza con il guasto; batteria esaurita: il tasto non accende
    step(1.2, ^{ check(![me->_powerLed.backgroundColor isEqual:EH(40, 60, 44)], [NSString stringWithFormat:@"spento con guasto: spia di prontezza accesa (%@)", [st snapshot].deviceReadiness]);
                 shot(@"E14-spento-guasto");
                 set(@"clear_device_faults", nil); set(@"set_device_fault", @{@"kind": @"battery_dead", @"on": @YES});
                 [me tapKey:@"POWER"]; check(me->_off && !st.devicePowered, @"batteria esaurita: il dispositivo non si accende");
                 set(@"clear_device_faults", nil); });

    // iPAD (verifica 04/12): passi concatenati (vedi SFRunStepsChained in AltLayout.h)
    SFRunStepsChained([steps arrayByAddingObjectsFromArray:@[@[@(0.3), [^{
        SFLog(@"SELFTEST FINE EXTRAH: %ld errori", (long)fails);
        done(fails);
    } copy]]]]);
}

@end
