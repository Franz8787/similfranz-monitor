#import "GenericAedView.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import "SimulationState.h"
#import "WaveformEngine.h"
#import "SoundEngine.h"
#import "SFLog.h"
#import "SFTactile.h"
#import "SFFlatten.h"
#import "SFCompat.h"
#import "SFPlugArt.h"
#import "SFBattery.h"
#import "SFDeviceFaults.h"

// Porting di GenericAedView.kt (Android, DAE generico 21/11 + guasti 22/11 + connettori 22/11 + RCP 23/11).
// Proporzioni ricavate dai DAE pubblici più diffusi: corpo 800 punti ≈ 28 cm (1 cm ≈ 30 punti); accensione VERDE rotonda
// Ø 84 in alto; scarica ARANCIONE Ø 116 con la corona che lampeggia da carico; bambino: tastino discreto (52 punti) fuori dal
// percorso 1-2-3; presa delle placche grande sul fianco, spina grossa e afferrabile; passi 1-2-3 in COLONNA accanto allo
// schermo; spia "pronto" in alto, altoparlante a griglia, spia "non toccare" che si accende durante l'analisi.
// iPad: niente fasce laterali. Il corpo occupa x 40…840 della tela 1024×768; spina e cavo stanno a destra del corpo, dentro
// la tela, fino al bordo dello schermo. Il fondale (palco) è disegnato UNA volta in un'immagine.

static UIColor *GA(CGFloat r, CGFloat g, CGFloat b) { return [UIColor colorWithRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:1]; }
#define GA_BODY1  GA(250, 204, 30)          // paraurti giallo sicurezza
#define GA_BODY2  GA(222, 166, 6)
#define GA_FACE1  GA(50, 54, 59)            // frontale grafite
#define GA_FACE2  GA(36, 39, 43)
#define GA_PANEL  GA(28, 31, 35)            // colonna dei comandi, appena più scura
#define GA_RULE   GA(70, 76, 82)            // filetti stampati
#define GA_TEXT   GA(238, 240, 242)
#define GA_TEXT2  GA(158, 166, 172)
#define GA_POWER  GA(34, 166, 88)
#define GA_SHOCK  GA(242, 112, 26)
#define GA_LEDOFF GA(70, 76, 80)
#define GA_LEDON  GA(70, 214, 116)
#define GA_STEPOFF GA(48, 60, 54)           // lente della spia di un passo, spenta
#define PLUG_OUT  44.0                      // spina che entra nella presa: scorre da destra di tanto

static const CGFloat kBX = 40, kBY = 34, kBW = 800, kBH = 694;   // corpo (paraurti)
static const CGFloat kBump = 18;                                // spessore del paraurti
#define kLX (kBX + kBump + 20)                                  // colonna sinistra: schermo, non toccare, altoparlante, bambino
static const CGFloat kLW = 500;
static const CGFloat kCW = 200;                                 // colonna destra dei comandi 1-2-3
#define kCX (kBX + kBW - kBump - 20 - kCW)
static const CGFloat kPY = 356;                                 // asse della presa e del cavo delle placche
static const CGFloat kSpkW = 264;                               // larghezza dell'altoparlante

static inline void GASetText(UILabel *l, NSString *t) { if (!(l.text == t || [l.text isEqualToString:t])) l.text = t; }
static inline void GASetFrame(UIView *v, CGRect f) { if (!CGRectEqualToRect(v.frame, f)) v.frame = f; }
static inline void GASetColor(UILabel *l, UIColor *c) { if (![l.textColor isEqual:c]) l.textColor = c; }
static inline void GASetBg(UIView *v, UIColor *c) { if (![v.backgroundColor isEqual:c]) v.backgroundColor = c; }
static inline void GASetHidden(UIView *v, BOOL h) { if (v.hidden != h) v.hidden = h; }

#pragma mark - Pittogrammi (disegnati: al posto delle icone PNG di Android, stesse forme)

// Coordinate dei pittogrammi su una griglia 96×96 (come le icone Material usate su Android), portate nel riquadro r.
static inline CGPoint GAP(CGRect r, CGFloat x, CGFloat y) { return CGPointMake(r.origin.x + x * r.size.width / 96.0, r.origin.y + y * r.size.height / 96.0); }
static inline CGRect GAR(CGRect r, CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1) {
    CGPoint a = GAP(r, x0, y0), b = GAP(r, x1, y1); return CGRectMake(a.x, a.y, b.x - a.x, b.y - a.y);
}
static CAShapeLayer *GAShape(UIBezierPath *p, UIColor *fill, UIColor *stroke, CGFloat w, NSString *cap) {
    CAShapeLayer *l = [CAShapeLayer layer];
    l.path = p.CGPath; l.fillColor = (fill ?: [UIColor clearColor]).CGColor; l.strokeColor = (stroke ?: [UIColor clearColor]).CGColor;
    l.lineWidth = w; l.lineCap = cap ?: kCALineCapRound; l.lineJoin = kCALineJoinRound;
    return l;
}

// kind: power, shock, child, notouch, pads. bg = colore del fondo (serve allo stacco della barra di "non toccare").
static void GAIcon(NSString *kind, CGRect r, UIColor *c, UIColor *bg, CALayer *into) {
    CGFloat s = r.size.width / 96.0;
    if ([kind isEqualToString:@"power"]) {                  // simbolo IEC 60417-5009
        CGPoint m = GAP(r, 48, 50); CGFloat rr = 30 * s, w = 9 * s;
        UIBezierPath *p = [UIBezierPath bezierPathWithArcCenter:m radius:rr startAngle:-M_PI_2 + 0.66 endAngle:-M_PI_2 - 0.66 + 2 * M_PI clockwise:YES];
        [p moveToPoint:CGPointMake(m.x, m.y - rr - w * 0.4)]; [p addLineToPoint:CGPointMake(m.x, m.y - w * 0.2)];
        [into addSublayer:GAShape(p, nil, c, w, kCALineCapRound)];
    } else if ([kind isEqualToString:@"shock"]) {           // fulmine pieno
        CGFloat pts[] = {61, 8, 67, 8, 51, 39, 83, 42, 35, 88, 29.5, 88, 45.5, 57.5, 12, 53};
        UIBezierPath *p = [UIBezierPath bezierPath];
        for (int i = 0; i < 8; i++) { CGPoint q = GAP(r, pts[2 * i], pts[2 * i + 1]); if (i) [p addLineToPoint:q]; else [p moveToPoint:q]; }
        [p closePath];
        [into addSublayer:GAShape(p, c, nil, 0, nil)];
    } else if ([kind isEqualToString:@"child"]) {           // adulto e bambino per mano
        UIBezierPath *f = [UIBezierPath bezierPathWithOvalInRect:GAR(r, 18.5, 7.5, 33.5, 22.5)];
        [f appendPath:[UIBezierPath bezierPathWithRoundedRect:GAR(r, 12, 27.5, 38, 59) byRoundingCorners:UIRectCornerTopLeft | UIRectCornerTopRight cornerRadii:CGSizeMake(5 * s, 5 * s)]];
        [f appendPath:[UIBezierPath bezierPathWithRect:GAR(r, 19, 58, 34, 88)]];
        [f appendPath:[UIBezierPath bezierPathWithOvalInRect:GAR(r, 63, 34, 75, 46)]];
        [f appendPath:[UIBezierPath bezierPathWithRoundedRect:GAR(r, 58, 50, 80, 71) byRoundingCorners:UIRectCornerTopLeft | UIRectCornerTopRight cornerRadii:CGSizeMake(4 * s, 4 * s)]];
        [f appendPath:[UIBezierPath bezierPathWithRect:GAR(r, 61.5, 70, 75.5, 88)]];
        [into addSublayer:GAShape(f, c, nil, 0, nil)];
        UIBezierPath *arm = [UIBezierPath bezierPath];
        [arm moveToPoint:GAP(r, 36, 31)]; [arm addLineToPoint:GAP(r, 52, 62)]; [arm addLineToPoint:GAP(r, 60, 53)];
        [into addSublayer:GAShape(arm, nil, c, 5.5 * s, kCALineCapRound)];
    } else if ([kind isEqualToString:@"notouch"]) {         // mano aperta barrata
        UIBezierPath *h = [UIBezierPath bezierPath];
        [h moveToPoint:GAP(r, 29, 40)]; [h addLineToPoint:GAP(r, 84, 40)]; [h addLineToPoint:GAP(r, 84, 72)];
        [h addLineToPoint:GAP(r, 75, 90)]; [h addLineToPoint:GAP(r, 35, 90)]; [h addLineToPoint:GAP(r, 6, 53)];
        [h addLineToPoint:GAP(r, 10, 47)]; [h addLineToPoint:GAP(r, 17, 46)]; [h addLineToPoint:GAP(r, 29, 57)]; [h closePath];
        CGFloat fx[] = {28, 45, 61.5, 78}, fy[] = {12, 4.5, 8.5, 16};
        for (int k = 0; k < 4; k++) [h appendPath:[UIBezierPath bezierPathWithRoundedRect:GAR(r, fx[k], fy[k], fx[k] + 6, 46) cornerRadius:3 * s]];
        [into addSublayer:GAShape(h, c, nil, 0, nil)];
        UIBezierPath *sl = [UIBezierPath bezierPath]; [sl moveToPoint:GAP(r, 7, 10)]; [sl addLineToPoint:GAP(r, 87, 88)];
        [into addSublayer:GAShape(sl, nil, bg, 13 * s, kCALineCapButt)];     // stacco attorno alla barra
        [into addSublayer:GAShape(sl, nil, c, 6.5 * s, kCALineCapButt)];
    } else if ([kind isEqualToString:@"pads"]) {            // cavo con due connettori
        UIBezierPath *cab = [UIBezierPath bezierPath];
        CGPoint a = GAP(r, 24, 60); [cab moveToPoint:a];
        [cab addLineToPoint:GAP(r, 24, 26)];
        [cab addArcWithCenter:GAP(r, 36, 26) radius:12 * s startAngle:M_PI endAngle:0 clockwise:YES];
        [cab addLineToPoint:GAP(r, 48, 70)];
        [cab addArcWithCenter:GAP(r, 60, 70) radius:12 * s startAngle:M_PI endAngle:0 clockwise:NO];
        [cab addLineToPoint:GAP(r, 72, 37)];
        [into addSublayer:GAShape(cab, nil, c, 6 * s, kCALineCapButt)];
        UIBezierPath *pl = [UIBezierPath bezierPathWithRoundedRect:GAR(r, 13, 58, 35, 76) cornerRadius:2 * s];
        [pl appendPath:[UIBezierPath bezierPathWithRect:GAR(r, 17, 75, 31, 84)]];
        [pl appendPath:[UIBezierPath bezierPathWithRoundedRect:GAR(r, 61, 12, 83, 37) cornerRadius:2 * s]];
        [pl appendPath:[UIBezierPath bezierPathWithRect:GAR(r, 65, 4.5, 79, 13)]];
        [into addSublayer:GAShape(pl, c, nil, 0, nil)];
    }
}

#pragma mark - Palco (fondale, piano d'appoggio, ombra di contatto): disegnato una volta

static UIImage *GAStageImage(CGSize S) {
    UIGraphicsBeginImageContextWithOptions(S, YES, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat W = S.width, H = S.height, cx = W / 2, floorY = 612;
    // fondale: luce ellittica alle spalle dell'apparecchio che sfuma verso i bordi
    {
        CGFloat comps[] = {0x34 / 255.0, 0x50 / 255.0, 0x5A / 255.0, 1,  0x1A / 255.0, 0x2C / 255.0, 0x33 / 255.0, 1,  0x07 / 255.0, 0x0D / 255.0, 0x10 / 255.0, 1};
        CGFloat locs[] = {0, 0.45, 1};
        CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 3);
        CGFloat r = W * 0.62;
        CGContextSaveGState(c);
        CGContextTranslateCTM(c, cx, 330); CGContextScaleCTM(c, r, r * 0.80);
        CGContextDrawRadialGradient(c, g, CGPointZero, 0, CGPointZero, 1, kCGGradientDrawsAfterEndLocation);
        CGContextRestoreGState(c);
        CGGradientRelease(g);
    }
    // piano d'appoggio: dall'orizzonte verso chi guarda, più chiaro al centro (riflesso della luce)
    {
        CGFloat comps[] = {0x1E / 255.0, 0x32 / 255.0, 0x39 / 255.0, 1,  0x08 / 255.0, 0x0F / 255.0, 0x12 / 255.0, 1};
        CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, NULL, 2);
        CGContextSaveGState(c); CGContextClipToRect(c, CGRectMake(0, floorY, W, H - floorY));
        CGContextDrawLinearGradient(c, g, CGPointMake(0, floorY), CGPointMake(0, H), 0);
        CGGradientRelease(g);
        CGFloat pc[] = {1, 1, 1, 0x26 / 255.0,  1, 1, 1, 0};
        CGGradientRef pg = CGGradientCreateWithColorComponents(cs, pc, NULL, 2);
        CGContextTranslateCTM(c, cx, floorY); CGContextScaleCTM(c, W * 0.42, (H - floorY) * 1.1);
        CGContextDrawRadialGradient(c, pg, CGPointZero, 0, CGPointZero, 1, 0);
        CGGradientRelease(pg);
        CGContextRestoreGState(c);
        // spigolo del piano: un filo di luce che sfuma ai lati
        CGFloat ec[] = {1, 1, 1, 0,  1, 1, 1, 0x30 / 255.0,  1, 1, 1, 0};
        CGFloat el[] = {0.05, 0.5, 0.95};
        CGGradientRef eg = CGGradientCreateWithColorComponents(cs, ec, el, 3);
        CGContextSaveGState(c); CGContextClipToRect(c, CGRectMake(0, floorY, W, 1.2));
        CGContextDrawLinearGradient(c, eg, CGPointMake(0, 0), CGPointMake(W, 0), 0);
        CGContextRestoreGState(c);
        CGGradientRelease(eg);
    }
    // ombra di contatto sotto il corpo
    {
        CGFloat sc[] = {0, 0, 0, 0xC0 / 255.0,  0, 0, 0, 0x58 / 255.0,  0, 0, 0, 0};
        CGFloat sl[] = {0, 0.6, 1};
        CGGradientRef g = CGGradientCreateWithColorComponents(cs, sc, sl, 3);
        CGContextSaveGState(c);
        CGContextTranslateCTM(c, kBX + kBW / 2, kBY + kBH + 2); CGContextScaleCTM(c, kBW * 0.56, 16);
        CGContextDrawRadialGradient(c, g, CGPointZero, 0, CGPointZero, 1, 0);
        CGContextRestoreGState(c);
        CGGradientRelease(g);
    }
    CGColorSpaceRelease(cs);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

@implementation GenericAedView {
    NSInteger _cprTotal;      // durata della RCP del ciclo in corso (letta una volta)
    SimulationState *_state; WaveformEngine *_engine; SoundEngine *_sound;
    SLSnapshot *_snap;
    BOOL _on, _child, _flattened, _plugIn;
    NSMutableDictionary<NSString *, UIButton *> *_keys;
    UIView *_shockRing, *_screen, *_offCover, *_plugClip, *_plug, *_plugNose, *_childLed, *_statusLamp, *_socketLamp, *_barTrack, *_barFill;
    UILabel *_status, *_padsState, *_hint, *_cprHint, *_cprTitle, *_cprTime, *_rate, *_depth;
    UILabel *_patient, *_elapsed, *_big, *_shocks, *_energy;
    NSArray<UIView *> *_stepLed, *_stepRims, *_cprViews, *_depthBar;
    double _jDepth, _jRate;                  // piccola oscillazione di frequenza e profondità della RCP
    NSTimeInterval _onAt, _lastSlow, _lastBatt;
    NSInteger _shockBase;                    // scariche contate da quando il DAE è stato acceso
    SFFaultBeeper *_beeper;                  // bip da spento dei malfunzionamenti simulati
    NSSet<NSString *> *_faultTexts;          // scritte dei malfunzionamenti (non si coprono con «Collegare il connettore»)
    UIView *_battPill; SFBatteryIcon *_battIcon; UILabel *_battPct;   // batteria VERA dell'iPad, fuori dal dispositivo
}

- (instancetype)initWithFrame:(CGRect)frame state:(SimulationState *)state engine:(WaveformEngine *)engine sound:(SoundEngine *)sound {
    if ((self = [super initWithFrame:frame])) {
        _state = state; _engine = engine; _sound = sound;
        _keys = [NSMutableDictionary dictionary];
        _snap = [state snapshot];
        _beeper = [SFFaultBeeper new];
        _faultTexts = SFFaultScreenTexts(@"dae") ?: [NSSet set];
        self.backgroundColor = GA(7, 13, 16);
        [self buildStage];
        [self buildBody];
        [self buildScreen];
        [self updateWithSnapshot:_snap];
    }
    return self;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window || _flattened) return;
    _flattened = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSMutableArray *keep = [NSMutableArray arrayWithObjects:self->_plugClip, self->_statusLamp, self->_status, self->_socketLamp, self->_shockRing,
                                self->_padsState, self->_hint, self->_childLed, self->_battPill, nil];
        [keep addObjectsFromArray:self->_stepRims];
        SFFlattenStatic(self, keep);
    });
}

// contratto UI §0.1: il menu ☰ in alto a destra, sul fondale libero sopra la spina (l'angolo in alto a sinistra tocca il paraurti)
- (CGRect)menuButtonFrame { return CGRectMake(self.bounds.size.width - 52, 4, 48, 48); }
- (BOOL)menuButtonCompact { return YES; }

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
- (CAShapeLayer *)shape:(UIBezierPath *)p fill:(UIColor *)f stroke:(UIColor *)st width:(CGFloat)w in:(UIView *)v {
    CAShapeLayer *l = GAShape(p, f, st, w, nil);
    [v.layer addSublayer:l];
    return l;
}
// pittogramma quadrato di lato size centrato in c (coordinate di v)
- (UIView *)icon:(NSString *)kind center:(CGPoint)c size:(CGFloat)size color:(UIColor *)col bg:(UIColor *)bg in:(UIView *)v {
    UIView *h = [[UIView alloc] initWithFrame:CGRectMake(c.x - size / 2, c.y - size / 2, size, size)];
    h.userInteractionEnabled = NO; h.backgroundColor = [UIColor clearColor];
    GAIcon(kind, h.bounds, col, bg, h.layer);
    [v addSubview:h];
    return h;
}
- (UIButton *)button:(NSString *)name frame:(CGRect)f action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = f; b.accessibilityIdentifier = name;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:b];
    _keys[name] = b;
    return b;
}
// tasto statico: una sola immagine (A5)
static void GARaster(UIView *v) { v.layer.shouldRasterize = YES; v.layer.rasterizationScale = [UIScreen mainScreen].scale; }

#pragma mark - Scocca

// spia a lente incassata (anello scuro, lente, riflesso). Ritorna la lente; l'anello (vista del layout) va in rims.
- (UIView *)lens:(CGPoint)c d:(CGFloat)d rims:(NSMutableArray *)rims {
    UIView *rim = [self box:CGRectMake(c.x - d / 2 - 3, c.y - d / 2 - 3, d + 6, d + 6) color:GA(14, 15, 17) radius:(d + 6) / 2 in:self];
    rim.layer.borderWidth = 1; rim.layer.borderColor = GA_RULE.CGColor;
    UIView *l = [self box:CGRectMake(3, 3, d, d) color:GA_STEPOFF radius:d / 2 in:rim];
    [self box:CGRectMake(d * 0.22, d * 0.14, d * 0.38, d * 0.26) color:[UIColor colorWithWhite:1 alpha:0.40] radius:d * 0.13 in:l];
    [rims addObject:rim];
    return l;
}

// intestazione di un passo: numero stampato nel tondo giallo, verbo in bianco, spia del passo a destra
- (UIView *)stepHeader:(NSInteger)n title:(NSString *)title y:(CGFloat)y rims:(NSMutableArray *)rims {
    UIView *nb = [self box:CGRectMake(kCX + 16, y, 32, 32) color:GA_BODY1 radius:16 in:self];
    UILabel *num = [self label:CGRectMake(0, 0, 32, 32) in:nb size:19 bold:YES color:GA(30, 30, 26) align:NSTextAlignmentCenter];
    num.text = [NSString stringWithFormat:@"%ld", (long)n];
    UILabel *t = [self label:CGRectMake(kCX + 58, y + 3, 110, 26) in:self size:19 bold:YES color:GA_TEXT align:NSTextAlignmentLeft]; t.text = title;
    return [self lens:CGPointMake(kCX + kCW - 28, y + 16) d:14 rims:rims];
}

// fondale a schermo intero (luce alle spalle, piano d'appoggio, ombra di contatto) e batteria dell'iPad in basso a destra
- (void)buildStage {
    UIView *stage = [[UIView alloc] initWithFrame:self.bounds]; stage.userInteractionEnabled = NO; stage.opaque = YES;
    UIImage *img = GAStageImage(self.bounds.size);
    stage.layer.contents = (id)img.CGImage; stage.layer.contentsScale = img.scale;
    [self addSubview:stage];
    // batteria VERA dell'iPad (per l'istruttore, mai quella simulata), sempre visibile, fuori dal dispositivo
    CGFloat bw = 96, bh = 26, m = 8;
    _battPill = [[UIView alloc] initWithFrame:CGRectMake(self.bounds.size.width - bw - m, self.bounds.size.height - bh - m, bw, bh)];
    _battPill.userInteractionEnabled = NO; _battPill.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    _battPill.layer.cornerRadius = bh / 2; _battPill.layer.borderWidth = 1; _battPill.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    _battIcon = [[SFBatteryIcon alloc] initWithFrame:CGRectMake(10, (bh - 13) / 2, 28, 13) outline:[UIColor colorWithWhite:0.88 alpha:1]];
    [_battPill addSubview:_battIcon];
    _battPct = [[UILabel alloc] initWithFrame:CGRectMake(42, 0, bw - 52, bh)];
    _battPct.backgroundColor = [UIColor clearColor]; _battPct.font = [UIFont boldSystemFontOfSize:13];
    _battPct.textColor = [UIColor colorWithWhite:0.92 alpha:1]; _battPct.textAlignment = NSTextAlignmentRight;
    [_battPill addSubview:_battPct];
    [self addSubview:_battPill];
    [self refreshBattery];
}
- (void)refreshBattery {
    SFBatteryState b = SFBatteryRead();          // sempre l'iPad: mai SFBatterySimFor (guasti simulati del DAE)
    [_battIcon update:b];
    NSString *t = b.level < 0 ? @"--%" : [NSString stringWithFormat:@"%ld%%", (long)lroundf(b.level * 100)];
    GASetText(_battPct, t);
    GASetColor(_battPct, (b.level >= 0 && b.level < 0.20f) ? SFBatteryColor(b.level) : [UIColor colorWithWhite:0.92 alpha:1]);
}

- (void)buildBody {
    CGRect body = CGRectMake(kBX, kBY, kBW, kBH);
    // paraurti giallo sicurezza con ombra corta e filo di luce in alto
    UIView *sh = [self box:CGRectOffset(body, 0, 3) color:[UIColor blackColor] radius:46 in:self];
    sh.layer.shadowColor = [UIColor blackColor].CGColor; sh.layer.shadowOpacity = 0.55; sh.layer.shadowRadius = 8; sh.layer.shadowOffset = CGSizeMake(0, 4);
    sh.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:sh.bounds cornerRadius:46].CGPath;
    CAGradientLayer *bg = [self gradient:body colors:@[GA(255, 220, 70), GA_BODY1, GA_BODY2] radius:46 in:self];
    bg.borderWidth = 1; bg.borderColor = GA(255, 236, 150).CGColor;
    // frontale grafite incassato nel paraurti (bordo scuro = la fessura tra le due plastiche)
    CGRect face = CGRectMake(kBX + kBump, kBY + kBump, kBW - 2 * kBump, kBH - 2 * kBump);
    CAGradientLayer *fg = [self gradient:face colors:@[GA_FACE1, GA_FACE2] radius:30 in:self];
    fg.borderWidth = 2; fg.borderColor = GA(120, 92, 8).CGColor;
    NSMutableArray *rims = [NSMutableArray array];

    // ── colonna sinistra ──
    UILabel *t1 = [self label:CGRectMake(kLX + 2, 72, 360, 26) in:self size:19 bold:YES color:GA_TEXT align:NSTextAlignmentLeft];
    t1.text = @"DEFIBRILLATORE SEMIAUTOMATICO";
    UILabel *t2 = [self label:CGRectMake(kLX + 2, 98, 360, 18) in:self size:12.5 bold:NO color:GA_TEXT2 align:NSTextAlignmentLeft];
    t2.text = @"DAE · per adulti e bambini";
    // spia di prontezza (autoverifica superata), come le finestrelle "pronto" dei DAE veri
    CGFloat wx = kLX + kLW - 136;
    UIView *win = [self box:CGRectMake(wx, 76, 136, 40) color:GA(16, 18, 21) radius:20 in:self];
    win.layer.borderWidth = 1; win.layer.borderColor = GA_RULE.CGColor;
    _statusLamp = [self box:CGRectMake(wx + 16, 89, 14, 14) color:GA_LEDON radius:7 in:self];
    _status = [self label:CGRectMake(wx + 40, 80, 88, 32) in:self size:16 bold:YES color:GA(200, 240, 214) align:NSTextAlignmentLeft];
    _status.text = @"PRONTO";

    // schermo: cornice nera incassata (lo schermo vero lo crea buildScreen)
    UIView *bez = [self box:CGRectMake(kLX, 132, kLW, 316) color:GA(12, 13, 15) radius:16 in:self];
    bez.layer.borderWidth = 1.5; bez.layer.borderColor = GA(96, 102, 108).CGColor;

    // spia "non toccare": si accende ambra durante l'analisi e la carica
    UIView *nt = [self box:CGRectMake(kLX, 464, kLW, 76) color:GA_PANEL radius:14 in:self];
    nt.layer.borderWidth = 1; nt.layer.borderColor = GA_RULE.CGColor;
    [self icon:@"notouch" center:CGPointMake(kLX + 46, 502) size:50 color:GA(255, 196, 92) bg:GA_PANEL in:self];
    UILabel *n1 = [self label:CGRectMake(kLX + 88, 474, 360, 28) in:self size:20 bold:YES color:GA_TEXT align:NSTextAlignmentLeft]; n1.text = @"NON TOCCARE IL PAZIENTE";
    UILabel *n2 = [self label:CGRectMake(kLX + 88, 504, 360, 20) in:self size:12.5 bold:NO color:GA_TEXT2 align:NSTextAlignmentLeft]; n2.text = @"durante l'analisi e la scarica";
    UIView *ntLed = [self lens:CGPointMake(kLX + kLW - 36, 502) d:22 rims:rims];

    // altoparlante: griglia di fori in un campo arrotondato
    UIView *spk = [self box:CGRectMake(kLX, 556, kSpkW, 134) color:GA_PANEL radius:20 in:self];
    spk.layer.borderWidth = 1; spk.layer.borderColor = GA_RULE.CGColor;
    UIBezierPath *holes = [UIBezierPath bezierPath];
    CGFloat hp = 14.4, hd = 7;                                   // passo e diametro dei fori, griglia centrata
    NSInteger nc = (NSInteger)((kSpkW - 30 - hd) / hp) + 1;
    CGFloat hx0 = (kSpkW - ((nc - 1) * hp + hd)) / 2, hy0 = (134 - (7 * hp + hd)) / 2;
    for (NSInteger r = 0; r < 8; r++) for (NSInteger k = 0; k < nc; k++)
        [holes appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(hx0 + k * hp, hy0 + r * hp, hd, hd)]];
    [self shape:holes fill:GA(8, 9, 10) stroke:nil width:0 in:spk];

    // bambino: tastino discreto fuori dal percorso 1-2-3 (come il tasto pediatrico dei DAE), con la sua spia
    CGFloat cbx = kLX + kSpkW + 16, cbw = kLW - kSpkW - 16;
    UIView *cbk = [self box:CGRectMake(cbx, 556, cbw, 134) color:GA_PANEL radius:20 in:self];
    cbk.layer.borderWidth = 1; cbk.layer.borderColor = GA_RULE.CGColor;
    UIButton *ch = [self button:@"CHILD" frame:CGRectMake(cbx + 18, 597, 52, 52) action:@selector(kChild)];
    ch.backgroundColor = GA(204, 208, 210); ch.layer.cornerRadius = 13; ch.layer.borderWidth = 1; ch.layer.borderColor = GA(120, 126, 130).CGColor;
    GAIcon(@"child", CGRectMake(8, 8, 36, 36), GA(34, 38, 42), nil, ch.layer);
    [SFTactile applyToButton:ch];
    GARaster(ch);
    UILabel *kl = [self label:CGRectMake(cbx + 82, 598, cbw - 82 - 34, 24) in:self size:17 bold:YES color:GA_TEXT align:NSTextAlignmentLeft]; kl.text = @"BAMBINO";
    UILabel *ks = [self label:CGRectMake(cbx + 82, 624, cbw - 82 - 12, 18) in:self size:11.5 bold:NO color:GA_TEXT2 align:NSTextAlignmentLeft]; ks.text = @"sotto 8 anni o 25 kg";
    _childLed = [self box:CGRectMake(cbx + cbw - 28, 604, 12, 12) color:GA_LEDOFF radius:6 in:self];
    _childLed.layer.borderWidth = 1; _childLed.layer.borderColor = GA(20, 22, 24).CGColor;

    // ── colonna destra: i tre passi con i loro comandi ──
    UIView *pnl = [self box:CGRectMake(kCX, 72, kCW, 618) color:GA_PANEL radius:20 in:self];
    pnl.layer.borderWidth = 1; pnl.layer.borderColor = GA_RULE.CGColor;
    for (NSNumber *y in @[@252, @462]) [self box:CGRectMake(kCX + 16, y.doubleValue, kCW - 32, 1.5) color:GA_RULE radius:0.75 in:self];
    CGFloat cx = kCX + kCW / 2;

    // 1 ACCENDI: tasto verde rotondo Ø 84 in una corona scura
    UIView *led0 = [self stepHeader:1 title:@"ACCENDI" y:86 rims:rims];
    UIView *pr = [self box:CGRectMake(cx - 54, 134, 108, 108) color:GA(16, 18, 21) radius:54 in:self];
    pr.layer.borderWidth = 1; pr.layer.borderColor = GA_RULE.CGColor;
    UIButton *pw = [self button:@"POWER" frame:CGRectMake(cx - 42, 146, 84, 84) action:@selector(kPower)];
    pw.backgroundColor = GA_POWER; pw.layer.cornerRadius = 42; pw.layer.borderWidth = 1.5; pw.layer.borderColor = GA(16, 104, 52).CGColor;
    GAIcon(@"power", CGRectMake(18, 18, 48, 48), [UIColor whiteColor], nil, pw.layer);
    [SFTactile applyToFace:pw control:pw radius:42 strength:1];
    GARaster(pw);

    // 2 COLLEGA: targa stampata "PLACCHE ▶" che indica la presa sul fianco destro, spia e stato sotto
    UIView *led1 = [self stepHeader:2 title:@"COLLEGA" y:266 rims:rims];
    UIView *pl = [self box:CGRectMake(kCX + 14, kPY - 34, kCW - 28, 68) color:GA(16, 18, 21) radius:12 in:self];
    pl.layer.borderWidth = 1; pl.layer.borderColor = GA_RULE.CGColor;
    [self icon:@"pads" center:CGPointMake(kCX + 44, kPY) size:40 color:GA(220, 224, 228) bg:nil in:self];
    UILabel *sl = [self label:CGRectMake(kCX + 70, kPY - 24, 90, 24) in:self size:17 bold:YES color:GA_TEXT align:NSTextAlignmentLeft]; sl.text = @"PLACCHE";
    UILabel *s2 = [self label:CGRectMake(kCX + 70, kPY + 1, 90, 18) in:self size:11 bold:NO color:GA_TEXT2 align:NSTextAlignmentLeft]; s2.text = @"presa sul fianco";
    UIBezierPath *ar = [UIBezierPath bezierPath];                // freccia gialla verso la presa
    [ar moveToPoint:CGPointMake(kCX + kCW - 36, kPY - 11)]; [ar addLineToPoint:CGPointMake(kCX + kCW - 22, kPY)]; [ar addLineToPoint:CGPointMake(kCX + kCW - 36, kPY + 11)]; [ar closePath];
    UIView *arv = [[UIView alloc] initWithFrame:self.bounds]; arv.userInteractionEnabled = NO; [self addSubview:arv];
    [self shape:ar fill:GA_BODY1 stroke:nil width:0 in:arv];
    _socketLamp = [self box:CGRectMake(kCX + 22, kPY + 54, 12, 12) color:GA_LEDOFF radius:6 in:self];
    _socketLamp.layer.borderWidth = 1; _socketLamp.layer.borderColor = GA(20, 22, 24).CGColor;
    _padsState = [self label:CGRectMake(kCX + 44, kPY + 44, kCW - 58, 34) in:self size:12.5 bold:YES color:GA(110, 226, 150) align:NSTextAlignmentLeft];
    _padsState.numberOfLines = 2;
    _hint = [self label:CGRectMake(kCX + 44, kPY + 44, kCW - 58, 34) in:self size:11 bold:NO color:GA_TEXT2 align:NSTextAlignmentLeft];
    _hint.numberOfLines = 2;
    // presa sul fianco: apertura scura incassata nel paraurti, all'altezza della freccia
    CGFloat sx = kBX + kBW - 16;
    UIView *sock = [self box:CGRectMake(sx, kPY - 34, 16, 68) color:GA(10, 11, 12) radius:5 in:self];
    sock.layer.borderWidth = 1.5; sock.layer.borderColor = GA(150, 112, 6).CGColor;
    [self box:CGRectMake(5, 10, 3, 48) color:GA(60, 64, 68) radius:1.5 in:sock];                 // contatti in fondo alla presa

    // 3 SCARICA: tasto arancione Ø 116 con il fulmine; la corona attorno lampeggia quando è carico
    UIView *led3 = [self stepHeader:3 title:@"SCARICA" y:476 rims:rims];
    _shockRing = [self box:CGRectMake(cx - 74, 516, 148, 148) color:GA(56, 46, 40) radius:74 in:self];
    _shockRing.layer.borderWidth = 1; _shockRing.layer.borderColor = GA(96, 84, 76).CGColor;
    UIButton *shk = [self button:@"SHOCK" frame:CGRectMake(cx - 58, 532, 116, 116) action:@selector(kShock)];
    shk.backgroundColor = GA_SHOCK; shk.layer.cornerRadius = 58; shk.layer.borderWidth = 1.5; shk.layer.borderColor = GA(160, 64, 8).CGColor;
    GAIcon(@"shock", CGRectMake(23, 23, 70, 70), [UIColor whiteColor], nil, shk.layer);
    [SFTactile applyToFace:shk control:shk radius:58 strength:1];
    GARaster(shk);
    UILabel *sc = [self label:CGRectMake(kCX + 10, 666, kCW - 20, 18) in:self size:11 bold:NO color:GA_TEXT2 align:NSTextAlignmentCenter];
    sc.text = @"lampeggia quando è carico";
    _stepLed = @[led0, led1, ntLed, led3];
    _stepRims = rims;

    // spina sul cavo, tutta FUORI dal corpo: inserita, il naso sparisce nella presa del fianco e l'impugnatura appoggia
    // al paraurti; il cavo prosegue fino al bordo destro dello schermo. Staccata: spina e cavo spariscono (contratto UI §0.4).
    CGFloat ox = kBX + kBW;
    _plugClip = [[UIView alloc] initWithFrame:CGRectMake(ox, kPY - 50, self.bounds.size.width - ox, 100)];
    _plugClip.userInteractionEnabled = NO; _plugClip.clipsToBounds = YES; [self addSubview:_plugClip];
    _plug = [[UIView alloc] initWithFrame:CGRectMake(-30, 0, 500, 100)]; _plug.userInteractionEnabled = NO; [_plugClip addSubview:_plug];
    UIView *cab = [self box:CGRectMake(140, 44, 360, 12) color:GA(42, 45, 49) radius:0 in:_plug];          // cavo
    [self box:CGRectMake(0, 2, 360, 1.6) color:[UIColor colorWithWhite:1 alpha:0.18] radius:0 in:cab];
    [self box:CGRectMake(116, 34, 30, 32) color:GA(46, 50, 54) radius:8 in:_plug];                         // pressacavo
    _plugNose = [self box:CGRectMake(0, 36, 30, 28) color:GA(176, 180, 182) radius:3 in:_plug];            // naso metallico
    UIView *ph = [self box:CGRectMake(28, 16, 92, 68) color:GA(66, 70, 76) radius:12 in:_plug];            // impugnatura
    ph.layer.borderWidth = 1; ph.layer.borderColor = GA(28, 30, 33).CGColor;
    [self box:CGRectMake(14, 5, 70, 3) color:GA(122, 128, 134) radius:1.5 in:ph];                         // riflesso
    for (int k = 0; k < 6; k++) [self box:CGRectMake(24 + k * 9, 18, 3.5, 34) color:GA(48, 52, 56) radius:1.75 in:ph];   // zigrinatura
    _plug.layer.shouldRasterize = YES; _plug.layer.rasterizationScale = [UIScreen mainScreen].scale;
    _plug.hidden = YES;

    // la sezione 2 del frontale è il tasto che COLLEGA (un tocco distratto sul frontale non stacca le placche)
    [self button:@"PADS" frame:CGRectMake(kCX, 254, sx - kCX, 206) action:@selector(kPads)];
    // presa e spina sul fianco: un tocco collega, un secondo stacca, anche a DAE spento (contratto UI §0.4, CN4/CN5)
    UIButton *pp = [self button:@"PLUG-PADS" frame:CGRectMake(sx, kPY - 50, self.bounds.size.width - sx, 100) action:@selector(kPadsPlug)];
    _keys[@"PADS-PLUG"] = pp;                                    // nome di Android, per le prove da Mac
}

#pragma mark - Schermo

- (void)buildScreen {
    CGRect sf = CGRectMake(kLX + 10, 142, kLW - 20, 296);
    _screen = [[UIView alloc] initWithFrame:sf];
    _screen.backgroundColor = GA(10, 12, 14); _screen.opaque = YES; _screen.layer.cornerRadius = 6; _screen.userInteractionEnabled = NO;
    [self addSubview:_screen];
    CGFloat W = sf.size.width, H = sf.size.height;
    [self box:CGRectMake(0, 0, W, 28) color:GA(30, 34, 38) radius:0 in:_screen];
    _patient = [self label:CGRectMake(14, 3, 200, 22) in:_screen size:14 bold:YES color:GA(210, 216, 222) align:NSTextAlignmentLeft];
    _elapsed = [self label:CGRectMake(W - 150, 3, 136, 22) in:_screen size:14 bold:NO color:GA(210, 216, 222) align:NSTextAlignmentRight];
    _elapsed.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];
    _big = [self label:CGRectMake(18, 36, W - 36, 206) in:_screen size:28 bold:NO color:[UIColor whiteColor] align:NSTextAlignmentCenter];
    _big.font = [UIFont systemFontOfSize:28 weight:UIFontWeightMedium]; _big.numberOfLines = 3;
    // RCP: sotto il messaggio tre riquadri FREQUENZA · PROFONDITÀ · TEMPO, poi la barra del ciclo di RCP
    CGFloat cw = (W - 36 - 2 * 10) / 3, cy = 86, chh = 118;
    NSMutableArray *cv = [NSMutableArray array], *vals = [NSMutableArray array];
    NSArray *titles = @[@"FREQUENZA", @"PROFONDITÀ", @"TEMPO RCP"], *units = @[@"compressioni/min", @"cm", @"rimanente"];
    for (NSInteger i = 0; i < 3; i++) {
        CGFloat x = 18 + i * (cw + 10);
        UIView *c = [self box:CGRectMake(x, cy, cw, chh) color:GA(24, 28, 32) radius:10 in:_screen]; [cv addObject:c];
        UILabel *tl = [self label:CGRectMake(10, 8, cw - 20, 16) in:c size:11.5 bold:YES color:GA(150, 158, 164) align:NSTextAlignmentCenter]; tl.text = titles[(NSUInteger)i];
        UILabel *v = [self label:CGRectMake(6, 26, cw - 12, 54) in:c size:46 bold:NO color:GA(240, 242, 244) align:NSTextAlignmentCenter];
        v.font = [UIFont monospacedDigitSystemFontOfSize:46 weight:UIFontWeightMedium]; [vals addObject:v];
        UILabel *u = [self label:CGRectMake(10, 80, cw - 20, 16) in:c size:11.5 bold:NO color:GA(150, 158, 164) align:NSTextAlignmentCenter]; u.text = units[(NSUInteger)i];
    }
    _rate = vals[0]; _depth = vals[1]; _cprTime = vals[2];
    // barra della profondità: 5 tacche (1 tacca = 1 cm, verde da 5 cm)
    NSMutableArray *bars = [NSMutableArray array];
    CGFloat bw2 = (cw - 40 - 4 * 4) / 5;
    for (NSInteger i = 0; i < 5; i++) [bars addObject:[self box:CGRectMake(20 + i * (bw2 + 4), chh - 16, bw2, 6) color:(i < 4 ? GA(230, 190, 80) : GA(110, 226, 150)) radius:2 in:cv[1]]];
    _depthBar = bars;
    _cprTitle = [self label:CGRectMake(18, cy + chh + 8, 160, 14) in:_screen size:10.5 bold:YES color:GA(150, 158, 164) align:NSTextAlignmentLeft];
    _cprTitle.text = @"CICLO DI RCP";
    _cprHint = [self label:CGRectMake(W - 260, cy + chh + 8, 242, 14) in:_screen size:10.5 bold:NO color:GA(150, 158, 164) align:NSTextAlignmentRight];
    _cprHint.text = @"segui il ritmo del metronomo";
    _barTrack = [self box:CGRectMake(18, cy + chh + 26, W - 36, 6) color:GA(46, 52, 56) radius:3 in:_screen];
    _barFill = [self box:CGRectMake(0, 0, 0, 6) color:GA(150, 158, 164) radius:3 in:_barTrack];
    _cprViews = cv;
    for (UIView *v in @[cv[0], cv[1], cv[2], _cprTitle, _cprHint, _barTrack]) v.hidden = YES;
    [self box:CGRectMake(0, H - 40, W, 1) color:GA(46, 52, 56) radius:0 in:_screen];
    _shocks = [self label:CGRectMake(14, H - 34, W - 222 - 14 - 8, 24) in:_screen size:14 bold:NO color:GA(190, 196, 202) align:NSTextAlignmentLeft];
    _energy = [self label:CGRectMake(W - 222, H - 34, 208, 24) in:_screen size:14 bold:NO color:GA(190, 196, 202) align:NSTextAlignmentRight];
    _offCover = [[UIView alloc] initWithFrame:_screen.bounds]; _offCover.backgroundColor = GA(10, 11, 12); _offCover.layer.cornerRadius = 6;
    [_screen addSubview:_offCover];
}

#pragma mark - Stato

- (void)setAlarmText:(NSString *)text level:(NSInteger)level severity:(NSDictionary *)severity muted:(BOOL)muted remaining:(NSInteger)rem {}
// un DAE pubblico non ha allarmi da monitor né bip del battito: per il monitor è sempre "spento"
- (BOOL)poweredOff { return YES; }
- (void)setDevicePowered:(BOOL)on { if (on != _on) [self kPower]; }
- (void)resetTracesAt:(NSTimeInterval)t {}

// energia crescente con le scariche: adulto 150 · 200 · 200 J, bambino 50 · 50 · 70 J. La scala per adulti va in aed_energy_j,
// quella pediatrica in aed_ped_energy_j: il cuore carica quella giusta (set_aed_child_mode) e la dice in aedEffectiveEnergy.
static NSArray<NSNumber *> *GAEnergies(BOOL child) { return child ? @[@50, @50, @70] : @[@150, @200, @200]; }

// finestrella di prontezza secondo deviceReadiness (di serie: PRONTO verde; acceso: IN USO)
- (NSString *)statusText {
    SLSnapshot *s = _snap; NSString *r = s.deviceReadiness ?: @"ready";
    if (_on) return [r isEqualToString:@"fault"] ? @"GUASTO" : @"IN USO";
    if (s.deviceSelfTest) return @"AUTOTEST";
    if ([r isEqualToString:@"attention"]) return @"ATTENZIONE";
    if ([r isEqualToString:@"fault"]) return @"GUASTO";
    if ([r isEqualToString:@"dark"]) return @"";
    return @"PRONTO";
}
// ambra lampeggiante = attenzione, rossa fissa = guasto, spenta = batteria esaurita, ambra fissa = autotest; acceso: fissa
- (UIColor *)statusLamp:(NSTimeInterval)now snapshot:(SLSnapshot *)s {
    UIColor *amber = GA(255, 176, 40), *red = GA(240, 56, 46);
    NSString *r = s.deviceReadiness ?: @"ready";
    if (_on) return [r isEqualToString:@"attention"] ? amber : ([r isEqualToString:@"fault"] ? red : GA_LEDON);
    if (s.deviceSelfTest) return amber;
    if ([r isEqualToString:@"attention"]) return fmod(now, 1.0) < 0.5 ? amber : GA(80, 56, 20);
    if ([r isEqualToString:@"fault"]) return red;
    if ([r isEqualToString:@"dark"]) return GA_LEDOFF;
    return fmod(now, 2.0) < 0.4 ? GA_LEDON : GA(40, 80, 54);
}

- (void)updateWithSnapshot:(SLSnapshot *)s {
    _snap = s;
    SLDefibInfo *d = s.defib;
    _child = d.aedChildMode;                                     // la modalità bambino sta nel cuore (anche dal controller)
    if (_on && d.mode != SLDefibAED) { _on = NO; _state.devicePowered = NO; }           // spento da un comando esterno
    if (!_on && d.mode == SLDefibAED) { _state.devicePowered = YES; _on = YES; _onAt = CACurrentMediaTime(); _shockBase = d.shockCount; }   // acceso dal controller
    GASetHidden(_offCover, _on);
    // spina: compare e scorre dentro la presa quando la si collega; staccata sparisce con il suo cavo
    BOOL conn = s.padsConnected;
    if (conn != _plugIn) {
        _plugIn = conn;
        [_plug.layer removeAllAnimations];
        if (conn) {
            _plugNose.hidden = NO; _plug.hidden = NO;
            if (self.window && !self.hidden) {
                _plug.transform = CGAffineTransformMakeTranslation(PLUG_OUT, 0); _plug.alpha = 0;
                [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionCurveEaseOut
                                 animations:^{ self->_plug.transform = CGAffineTransformIdentity; self->_plug.alpha = 1; }
                                 completion:^(BOOL f) { self->_plugNose.hidden = self->_plugIn; }];
            } else { _plug.transform = CGAffineTransformIdentity; _plug.alpha = 1; _plugNose.hidden = YES; }
        } else { _plug.hidden = YES; _plug.transform = CGAffineTransformIdentity; _plug.alpha = 1; }
    }
    GASetText(_padsState, conn ? (d.padsPediatric ? @"PLACCHE PEDIATRICHE\nCOLLEGATE" : @"PLACCHE COLLEGATE\nE APPLICATE") : @"");
    GASetText(_hint, conn ? @"" : ((d.padsApplied && !d.padsCable) ? @"Cavo staccato: tocca la presa\nper ricollegarlo" : @"Tocca la presa sul fianco\nper collegare le placche"));
    GASetBg(_childLed, (_on && _child) ? GA_LEDON : GA_LEDOFF);
    GASetText(_patient, _child ? @"BAMBINO" : @"ADULTO");
    GASetText(_shocks, [NSString stringWithFormat:@"Scariche erogate: %ld", (long)MAX(0, d.shockCount - _shockBase)]);
    GASetText(_energy, [NSString stringWithFormat:@"Energia: %ld J", (long)(d.aedEffectiveEnergy > 0 ? d.aedEffectiveEnergy : d.energy)]);
    GASetText(_status, [self statusText]);
    if (_on && d.charge == SLChargeNone) {
        NSUInteger i = (NSUInteger)MIN(2, MAX(0, d.shockCount - _shockBase));   // scariche di questa accensione
        NSInteger want = [GAEnergies(NO)[i] integerValue];
        if (d.energy != want) [_state applyCommand:@{@"command": @"set_defib_config", @"value": @{@"aed_energy_j": @(want)}} error:NULL];
        NSInteger ped = [GAEnergies(YES)[i] integerValue];
        if ((_child || d.padsPediatric) && d.aedEffectiveEnergy != ped) [_state applyCommand:@{@"command": @"set_defib_config", @"value": @{@"aed_ped_energy_j": @(ped)}} error:NULL];
    }
    // spia del passo in corso: 2 placche, "non toccare" (analisi), 3 scarica; "non toccare" ambra, le altre verdi
    NSInteger stepOn = !_on ? -1 : ((d.aedPhase == SLAedPads || !conn) ? 1 : ((d.aedPhase == SLAedAnalyzing || d.aedPhase == SLAedCharging) ? 2 : (d.aedPhase == SLAedReady ? 3 : -1)));
    for (NSInteger i = 0; i < 4; i++) GASetBg(_stepLed[(NSUInteger)i], i == stepOn ? (i == 2 ? GA(255, 186, 60) : GA(110, 255, 150)) : GA_STEPOFF);
}

// messaggio del cuore come si legge sullo schermo del DAE: maiuscolo, una frase per riga, «SCARICA», «PLACCHE»
- (NSString *)screenText:(SLSnapshot *)s cpr:(BOOL)cpr good:(BOOL)good {
    SLDefibInfo *d = s.defib;
    NSString *raw = d.message ?: @"";
    NSLocale *it = [NSLocale localeWithLocaleIdentifier:@"it_IT"];
    NSString *m = raw;
    NSString *up = [m uppercaseStringWithLocale:it];
    if (![m isEqualToString:up]) {         // frasi («Shock non erogato. Iniziare la RCP.») → maiuscolo, una per riga, senza punto
        m = [m stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([m hasSuffix:@"."]) m = [m substringToIndex:m.length - 1];
        m = [[m stringByReplacingOccurrencesOfString:@". " withString:@"\n"] uppercaseStringWithLocale:it];
    }
    for (NSArray *r in @[@[@"SHOCK NON CONSIGLIATO", @"SCARICA NON CONSIGLIATA"], @[@"SHOCK ANNULLATO", @"SCARICA ANNULLATA"],
                         @[@"SHOCK NON EROGATO", @"SCARICA NON EROGATA"], @[@"SHOCK CONSIGLIATO", @"SCARICA CONSIGLIATA"],
                         @[@"SHOCK EROGATO", @"SCARICA EROGATA"], @[@"PREMERE SHOCK", @"PREMERE IL TASTO SCARICA"], @[@"SHOCK", @"SCARICA"]])
        m = [m stringByReplacingOccurrencesOfString:r[0] withString:r[1]];      // il tasto si chiama SCARICA
    m = [m stringByReplacingOccurrencesOfString:@" — " withString:@"\n"];        // una frase per riga
    m = [m stringByReplacingOccurrencesOfString:@"PIASTRE" withString:@"PLACCHE"];
    if (d.aedPhase == SLAedPads && _child) m = @"APPLICARE LE PLACCHE\nPEDIATRICHE";
    // le scritte dei malfunzionamenti (unità guasta, batteria…) non si coprono con «Collegare il connettore»
    if (!s.padsConnected && ![_faultTexts containsObject:raw])
        m = _child ? @"COLLEGARE IL CONNETTORE\nDELLE PLACCHE PEDIATRICHE" : @"COLLEGARE IL CONNETTORE\nDELLE PLACCHE";
    if (good) m = @"BUONE COMPRESSIONI";
    if (!_on) m = @"";
    return m;
}

- (void)tick:(NSTimeInterval)now snapshot:(SLSnapshot *)s {
    _snap = s;
    [_beeper tick:now snapshot:s sound:_sound];                   // bip da spento dei malfunzionamenti
    if (now - _lastSlow < 0.2) return;
    _lastSlow = now;
    if (now - _lastBatt >= 2.0) { _lastBatt = now; [self refreshBattery]; }
    SLDefibInfo *d = s.defib;
    BOOL blink = fmod(now, 0.5) < 0.25;
    NSInteger el = _on ? (NSInteger)(now - _onAt) : 0;
    GASetText(_elapsed, [NSString stringWithFormat:@"%02ld:%02ld", (long)(el / 60), (long)el % 60]);
    BOOL cpr = _on && d.aedPhase == SLAedCPR;
    for (UIView *v in @[_cprTitle, _cprHint, _barTrack, _cprViews[2]]) GASetHidden(v, !cpr);
    // frequenza e profondità solo con le compressioni in corso (cpr_active); nel periodo RCP senza compressioni restano il
    // tempo del ciclo, la scritta «INIZIARE LA RCP» e il metronomo
    BOOL live = cpr && s.cprActive;
    GASetHidden(_cprViews[0], !live); GASetHidden(_cprViews[1], !live);
    if (!cpr) _cprTotal = 0;
    BOOL good = cpr && s.cprActive && [d.message isEqualToString:@"RCP IN CORSO"];   // come il riscontro RCP dei DAE con sensore
    GASetText(_big, [self screenText:s cpr:cpr good:good]);
    GASetFrame(_big, cpr ? CGRectMake(18, 32, _screen.bounds.size.width - 36, 50) : CGRectMake(18, 36, _screen.bounds.size.width - 36, 206));
    // spia della presa: lampeggia finché il connettore non è inserito
    GASetBg(_socketLamp, (_on && !s.padsConnected) ? (blink ? GA(250, 190, 70) : GA_LEDOFF) : ((s.padsConnected && _on) ? GA_LEDON : GA_LEDOFF));
    GASetBg(_statusLamp, [self statusLamp:now snapshot:s]);
    GASetText(_status, [self statusText]);
    NSString *rd = s.deviceReadiness ?: @"ready";
    GASetColor(_status, (!_on && s.deviceSelfTest) ? GA(255, 214, 140) : ([rd isEqualToString:@"fault"] ? GA(255, 150, 140)
                        : ((!_on && [rd isEqualToString:@"attention"]) ? GA(255, 214, 140) : GA(200, 240, 214))));
    GASetColor(_big, d.aedPhase == SLAedReady ? GA(255, 196, 176) : (good ? GA(120, 230, 150) : ((cpr && s.cprActive) ? GA(255, 200, 100) : [UIColor whiteColor])));
    if (cpr) {
        if (!_cprTotal) _cprTotal = MAX(1, [[_state stateDictionary][@"defib"][@"config"][@"aed_cpr_s"] integerValue]);   // una volta per ciclo
        NSInteger total = _cprTotal;
        GASetText(_cprTime, [NSString stringWithFormat:@"%ld:%02ld", (long)d.aedRemaining / 60, (long)d.aedRemaining % 60]);
        GASetFrame(_barFill, CGRectMake(0, 0, _barTrack.bounds.size.width * MAX(0, MIN(1, 1.0 - (double)d.aedRemaining / total)), 6));
        // frequenza e profondità secondo la qualità scelta dall'istruttore (corretta 5–6 cm e 100–120/min), con una piccola
        // oscillazione; bambino: niente profondità
        if (fmod(now, 2.0) < 0.21) {
            _jDepth = MAX(-0.4, MIN(0.4, _jDepth * 0.7 + (arc4random_uniform(100) / 100.0 - 0.5) * 0.3));
            _jRate = MAX(-6.0, MIN(6.0, _jRate * 0.7 + (arc4random_uniform(100) / 100.0 - 0.5) * 4));
        }
        NSString *dq = s.cprDepthQuality ?: @"ok", *rq = s.cprRateQuality ?: @"ok";
        double dC = ([dq isEqualToString:@"shallow"] ? 3.6 : ([dq isEqualToString:@"deep"] ? 6.9 : 5.3)) + _jDepth;
        double rC = s.cprCompressionRate + _jRate; (void)rq;          // 05/12: la frequenza vera (rate_cpm)
        GASetText(_rate, s.cprActive ? [NSString stringWithFormat:@"%ld", lround(rC)] : @"--");
        GASetText(_depth, (s.cprActive && !_child) ? [NSString stringWithFormat:@"%.1f", dC] : @"--");
        NSInteger n = (s.cprActive && !_child) ? MAX(1, MIN(5, lround(dC - 0.6))) : 0;
        for (NSInteger i = 0; i < 5; i++) { CGFloat a = i < n ? 1 : 0.15; if (_depthBar[(NSUInteger)i].alpha != a) _depthBar[(NSUInteger)i].alpha = a; }
    }
    BOOL ready = _on && d.charge == SLChargeReady;
    GASetBg(_shockRing, ready ? (blink ? GA(255, 214, 120) : GA(150, 80, 36)) : GA(56, 46, 40));     // lampeggia la corona, non il tasto
}

#pragma mark - Azioni

- (void)cmd:(NSString *)name value:(id)value {
    NSMutableDictionary *c = [@{@"command": name} mutableCopy];
    if (value) c[@"value"] = value;
    BOOL ok = [_state applyCommand:c error:NULL];
    if ([name hasPrefix:@"defib_"]) SFLog(@"GenericAedView: %@ %@ -> %@", name, value ?: @"", ok ? @"ok" : @"rifiutato");
    _snap = [_state snapshot]; [self updateWithSnapshot:_snap];
}
- (void)kPower {
    _on = !_on;
    _state.devicePowered = _on;
    if (_on) { _onAt = CACurrentMediaTime(); _shockBase = [_state snapshot].defib.shockCount; [self cmd:@"defib_mode" value:@"aed"]; }
    else [self cmd:@"defib_mode" value:@"off"];
    [self updateWithSnapshot:[_state snapshot]];
}
// frontale (sezione 2): un tocco collega; non scollega mai
- (void)kPads {
    SLDefibInfo *d = _snap.defib;
    if (d.padsApplied && !d.padsCable) { [self cmd:@"set_pads_cable" value:@"connected"]; return; }
    if (!_snap.padsConnected) [self cmd:@"set_sensor" value:@{@"sensor": @"pads", @"connected": @YES}];
}
// presa/spina sul fianco: collega o stacca, anche a DAE spento; con le placche sul paziente e il cavo staccato lo ricollega
- (void)kPadsPlug {
    SLDefibInfo *d = _snap.defib;
    if (d.padsApplied && !d.padsCable) [_state applyCommand:@{@"command": @"set_pads_cable", @"value": @"connected"} error:NULL];
    else SFPlugToggle(_state, @"pads");
    _snap = [_state snapshot]; [self updateWithSnapshot:_snap];
}
- (void)kShock { if (_on) [self cmd:@"defib_shock" value:nil]; }
- (void)kChild {
    if (!_on) return;
    [self cmd:@"set_aed_child_mode" value:@((BOOL)!_child)];           // il cuore registra «DAE: modalità bambino/adulto»
}

#pragma mark - Autotest

- (BOOL)tapKey:(NSString *)k {
    UIButton *target = _keys[k];
    if (!target) { SFLog(@"SELFTEST tasto %@ inesistente", k); return NO; }
    CGPoint p = [target convertPoint:CGPointMake(CGRectGetMidX(target.bounds), CGRectGetMidY(target.bounds)) toView:self.window];
    UIView *c = [self.window hitTest:p withEvent:nil]; while (c && ![c isKindOfClass:[UIControl class]]) c = c.superview;
    if ([c isKindOfClass:[UIControl class]]) { [(UIControl *)c sendActionsForControlEvents:UIControlEventTouchDown]; [(UIControl *)c sendActionsForControlEvents:UIControlEventTouchUpInside]; }
    _snap = [_state snapshot]; [self updateWithSnapshot:_snap];
    return c == target;
}
- (BOOL)debugTap:(NSString *)key { return [self tapKey:key]; }
- (BOOL)reachable:(NSString *)k {
    UIButton *target = _keys[k];
    CGPoint p = [target convertPoint:CGPointMake(CGRectGetMidX(target.bounds), CGRectGetMidY(target.bounds)) toView:self.window];
    UIView *c = [self.window hitTest:p withEvent:nil]; while (c && ![c isKindOfClass:[UIControl class]]) c = c.superview;
    return c == target;
}
// malfunzionamento simulato: comando set_device_fault {kind, on}; se il cuore non lo accetta ancora, -setDeviceFault:on:
static BOOL GAFault(SimulationState *st, NSString *kind, BOOL on) {
    if ([st applyCommand:@{@"command": @"set_device_fault", @"value": @{@"kind": kind, @"on": @(on)}} error:NULL]) return YES;
    SEL sel = NSSelectorFromString(@"setDeviceFault:on:");
    if (![st respondsToSelector:sel]) return NO;
    ((void (*)(id, SEL, NSString *, BOOL))objc_msgSend)(st, sel, kind, on);
    return YES;
}
// la targhetta «similFranz Monitor / Layout» non c'è più (contratto UI §0.1): nessuna vista visibile con quell'id
static BOOL GALayoutPlateVisible(UIView *v) {
    if (!v.hidden && [v.accessibilityIdentifier isEqualToString:@"LAYOUT"]) return YES;
    for (UIView *s in v.subviews) if (GALayoutPlateVisible(s)) return YES;
    return NO;
}

- (void)runSelfTestWithShot:(void (^)(NSString *))shot done:(void (^)(NSInteger))done {
    __block NSInteger fails = 0;
    __block NSInteger base = 0;
    __block BOOL faultsOk = NO;
    GenericAedView *me = self; SimulationState *st = _state;
    void (^check)(BOOL, NSString *) = ^(BOOL c, NSString *what) { if (!c) fails++; SFLog(@"SELFTEST %@ %@", c ? @"PASS" : @"FAIL", what); };
    void (^set)(NSString *, id) = ^(NSString *cmd, id v) {
        NSMutableDictionary *d = [@{@"command": cmd} mutableCopy]; if (v) d[@"value"] = v; if ([cmd isEqualToString:@"set_rhythm"]) d[@"onset"] = @"immediate";
        [st applyCommand:d error:NULL];
    };
    SLDefibInfo *(^D)(void) = ^SLDefibInfo *{ return [st snapshot].defib; };
    void (^refresh)(void) = ^{ me->_lastSlow = 0; [me updateWithSnapshot:[st snapshot]]; [me tick:CACurrentMediaTime() snapshot:[st snapshot]]; };
    BOOL (^plugShown)(void) = ^BOOL { return !me->_plug.hidden && me->_plug.alpha > 0.01; };
    NSMutableArray *steps = [NSMutableArray array];
    void (^step)(double, dispatch_block_t) = ^(double delay, dispatch_block_t b) { [steps addObject:@[@(delay), [b copy]]]; };

    // ── a dispositivo SPENTO: tasti, targhetta, presa delle placche (tocco → spina, secondo tocco → via) ──
    step(0.8, ^{ if (me->_on) [me kPower];
                 set(@"set_aed_child_mode", @NO); [st applyCommand:@{@"command": @"clear_device_faults"} error:NULL];
                 if ([st snapshot].padsConnected) SFPlugToggle(st, @"pads");
                 [me updateWithSnapshot:[st snapshot]]; refresh(); shot(@"G00-spento");
                 BOOL all = YES; for (NSString *k in me->_keys) if (![me reachable:k]) { all = NO; SFLog(@"SELFTEST tasto non raggiungibile: %@", k); }
                 check(all, [NSString stringWithFormat:@"tasti tutti raggiungibili (%lu)", (unsigned long)me->_keys.count]);
                 check(!GALayoutPlateVisible(me), @"targhetta Layout assente (menu ☰ di MonitorViewController)");
                 CGRect mb = [me menuButtonFrame];
                 BOOL free = YES; for (NSString *k in me->_keys) if (CGRectIntersectsRect(mb, me->_keys[k].frame)) free = NO;
                 check(free && CGRectContainsRect(me.bounds, mb), @"angolo del menu ☰ libero da tasti");
                 SFLog(@"SELFTEST NOTA il layout non chiama shockSound né errorBuzz (li suona MonitorViewController)");
                 check(!plugShown() && ![st snapshot].padsConnected, @"spento: presa libera, nessuna spina");
                 check([me tapKey:@"PLUG-PADS"] && [st snapshot].padsConnected && plugShown() && D().mode == SLDefibOff && !me->_on,
                       @"spento: tocco sulla presa → spina inserita, placche collegate, DAE ancora spento"); });
    step(0.6, ^{ shot(@"G00a-spento-spina-inserita");
                 check(CGAffineTransformIsIdentity(me->_plug.transform) && me->_plugNose.hidden, @"spento: spina dentro la presa (naso nascosto)");
                 check([me tapKey:@"PLUG-PADS"] && ![st snapshot].padsConnected && !plugShown() && D().mode == SLDefibOff,
                       @"spento: secondo tocco → spina e cavo spariscono, placche staccate");
                 check([me tapKey:@"PADS-PLUG"] && [st snapshot].padsConnected, @"spento: alias PADS-PLUG collega");
                 [me tapKey:@"PADS-PLUG"]; check(![st snapshot].padsConnected && !me->_on, @"spento: alias PADS-PLUG stacca"); });
    step(0.4, ^{ shot(@"G00b-spento-spina-tolta");
                 // malfunzionamenti a DAE spento: spia e finestrella di prontezza
                 faultsOk = GAFault(st, @"service_required", YES);
                 if (!faultsOk) { SFLog(@"SELFTEST NOTA set_device_fault non disponibile nel cuore: controlli dei guasti saltati"); return; }
                 [me updateWithSnapshot:[st snapshot]]; refresh();
                 check([me->_status.text isEqualToString:@"GUASTO"] && [me->_statusLamp.backgroundColor isEqual:GA(240, 56, 46)],
                       [NSString stringWithFormat:@"guasto: finestrella GUASTO e spia rossa (%@)", me->_status.text]); });
    step(0.5, ^{ if (!faultsOk) return;
                 shot(@"G00c-guasto");
                 GAFault(st, @"service_required", NO); GAFault(st, @"battery_low", YES);
                 [me updateWithSnapshot:[st snapshot]]; refresh();
                 check([me->_status.text isEqualToString:@"ATTENZIONE"], [NSString stringWithFormat:@"batteria scarica: finestrella ATTENZIONE (%@)", me->_status.text]); });
    step(0.5, ^{ if (faultsOk) { shot(@"G00d-attenzione"); GAFault(st, @"battery_low", NO); }
                 [st applyCommand:@{@"command": @"clear_device_faults"} error:NULL];
                 [me updateWithSnapshot:[st snapshot]]; refresh();
                 // tolti i guasti il cuore ripete l'autotest del dispositivo (deviceSelfTest): AUTOTEST e poi PRONTO sono entrambi corretti
                 check([me->_status.text isEqualToString:@"PRONTO"] || [me->_status.text isEqualToString:@"AUTOTEST"], [NSString stringWithFormat:@"senza guasti: PRONTO/AUTOTEST (%@)", me->_status.text]); });

    // ── flusso DAE completo ──
    step(0.4, ^{ set(@"set_rhythm", @"vf");
                 NSInteger n0 = D().shockCount; [me tapKey:@"SHOCK"]; check(D().shockCount == n0 && D().mode == SLDefibOff, @"spento: SCARICA non fa nulla");
                 check([me tapKey:@"POWER"] && D().mode == SLDefibAED && D().aedPhase == SLAedPads, @"accensione: applicare le placche");
                 base = D().shockCount; });
    step(1.0, ^{ refresh();
                 check([me->_big.text hasPrefix:@"COLLEGARE IL CONNETTORE"], @"schermo: collegare il connettore delle placche"); shot(@"G01-placche");
                 check([me tapKey:@"PADS"] && [st snapshot].padsConnected && D().aedPhase == SLAedAnalyzing, @"placche collegate dal frontale: analisi");
                 [me tapKey:@"PADS"]; check([st snapshot].padsConnected, @"un secondo tocco sul frontale non scollega le placche"); });
    step(2.0, ^{ refresh(); shot(@"G02-analisi");
                 check(plugShown() && CGAffineTransformIsIdentity(me->_plug.transform), @"spina inserita nella presa");
                 check([me->_stepLed[2].backgroundColor isEqual:GA(255, 186, 60)], @"spia «non toccare» ambra durante l'analisi");
                 [st applyCommand:@{@"command": @"patient_touch", @"value": @8} error:NULL]; });
    // il cuore ignora il movimento nei primi 6 s dell'analisi (kAedStopGraceS, Android 25/11): controllo dopo la grazia
    step(5.0, ^{ check(D().aedPhase == SLAedAnalyzing && [D().message containsString:@"FERMARE IL MOVIMENTO"], @"movimento: analisi interrotta"); });
    step(22.5, ^{ check(D().aedPhase == SLAedReady && D().chargedEnergy == 150, [NSString stringWithFormat:@"scarica consigliata, carico a 150 J (%ld)", (long)D().chargedEnergy]);
                  refresh();
                  check([me->_big.text containsString:@"SCARICA"] && ![me->_big.text containsString:@"SHOCK"], [NSString stringWithFormat:@"schermo: «SCARICA», mai «SHOCK» (%@)", me->_big.text]);
                  shot(@"G03-pronto");
                  check([me tapKey:@"SHOCK"] && D().aedPhase == SLAedCPR && D().shockCount - base == 1, @"SCARICA: poi RCP"); });
    step(1.0, ^{ refresh();
                 check(!me->_cprViews[2].hidden && me->_cprViews[0].hidden, @"periodo RCP senza compressioni: solo il tempo del ciclo");
                 check([me->_shocks.text hasSuffix:@": 1"], [NSString stringWithFormat:@"contatore delle scariche di questa accensione (%@)", me->_shocks.text]);
                 set(@"set_cpr", @YES); });
    step(2.0, ^{ refresh(); shot(@"G04-rcp");
                 check(!me->_cprViews[0].hidden && !me->_cprViews[1].hidden, @"RCP in corso: frequenza e profondità");
                 check(D().energy == 200, [NSString stringWithFormat:@"energia successiva 200 J (%ld)", (long)D().energy]);
                 check([me tapKey:@"CHILD"] && me->_child, @"tasto bambino");
                 check(D().aedChildMode && D().aedEffectiveEnergy == 50 && D().energy == 200, [NSString stringWithFormat:@"bambino: 50 J (%ld)", (long)D().aedEffectiveEnergy]);
                 refresh();
                 check([me->_depth.text isEqualToString:@"--"], @"bambino: niente profondità");
                 [me tapKey:@"CHILD"]; check(!D().aedChildMode, @"tasto bambino: di nuovo adulto");
                 set(@"set_cpr", @NO);
                 // acceso: la spina si stacca toccandola e lo schermo chiede il connettore; un altro tocco la reinserisce
                 check([me tapKey:@"PLUG-PADS"] && ![st snapshot].padsConnected && !plugShown(), @"acceso: tocco sulla spina → staccata"); });
    step(0.6, ^{ refresh(); shot(@"G05-placche-staccate");
                 check([me->_big.text hasPrefix:@"COLLEGARE IL CONNETTORE"], @"acceso, spina staccata: collegare il connettore");
                 check([me tapKey:@"PLUG-PADS"] && [st snapshot].padsConnected && plugShown(), @"acceso: secondo tocco → spina reinserita"); });
    step(0.6, ^{ check([me tapKey:@"POWER"] && D().mode == SLDefibOff && !me->_offCover.hidden, @"spegnimento: schermo nero");
                 refresh(); shot(@"G06-spento-collegato");
                 check([st snapshot].padsConnected && plugShown(), @"spento: le placche restano collegate");
                 SFPlugToggle(st, @"pads"); [me updateWithSnapshot:[st snapshot]]; });
    // iPAD (verifica 04/12): passi concatenati (vedi SFRunStepsChained in AltLayout.h)
    SFRunStepsChained([steps arrayByAddingObjectsFromArray:@[@[@(0.3), [^{
        SFLog(@"SELFTEST FINE DAE: %ld errori", (long)fails);
        done(fails);
    } copy]]]]);
}

@end
