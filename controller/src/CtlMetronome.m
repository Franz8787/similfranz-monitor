// similFranz Controller — metronomo RCP per l'istruttore (vedi CtlMetronome.h).
// Il monitor ha un suo metronomo solo nei DAE (fase RCP, 100–110/min) e col tasto RCP di alcuni monitor-defibrillatori: lì è per i partecipanti;
// questo resta sul controller.
#import "CtlMetronome.h"
#import "CtlModel.h"
#import "CtlUI.h"
#import "CtlSound.h"
#import "CtlSheet.h"
#import "SFLog.h"
#import <QuartzCore/QuartzCore.h>
#import <AVFoundation/AVFoundation.h>

static const NSInteger RMIN = 80, RMAX = 140;
static NSString *const kRateKey = @"metro.rate";
// periodo = numero intero di campioni a 44,1 kHz: LED e clic hanno lo stesso periodo esatto (nessuna deriva fra i due)
static double PeriodFor(NSInteger r) { return lround(44100.0 * 60.0 / r) / 44100.0; }
static BOOL RGood(NSInteger r) { return r >= 100 && r <= 120; }
static UIColor *RColor(NSInteger r) { return RGood(r) ? CTL_GREEN : CTL_ORANGE; }
static UIColor *LColor(NSInteger r) { return RGood(r) ? CTL_LED_OK : CTL_LED_WARN; }      // colore del LED (luce, non testo)
static NSString *RVerdict(NSInteger r) { return r < 100 ? @"troppo lenta" : (r > 120 ? @"troppo veloce" : @"corretta"); }
static void MAfter(double s, dispatch_block_t b) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), b); }

#pragma mark - LED tondo che si accende

@interface CtlMetroLed : UIView
- (void)setLevel:(CGFloat)l color:(UIColor *)c;
@end
// costo quasi zero: anello e alone sono immagini/strati fissi; a ogni fotogramma cambia SOLO l'opacità dello strato acceso
// (nessuna ombra calcolata, nessun layout); il colore (verde/ambra) si ridisegna solo quando cambia
@implementation CtlMetroLed { CALayer *_ring, *_lit; CGFloat _lvl; UIColor *_col; }
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.userInteractionEnabled = NO; _lvl = -1;
        _ring = [CALayer layer]; _ring.frame = self.bounds; [self.layer addSublayer:_ring];
        _lit = [CALayer layer]; _lit.frame = CGRectInset(self.bounds, -f.size.width * 0.25, -f.size.height * 0.25); [self.layer addSublayer:_lit];
        [self setLevel:0 color:CTL_LED_OK];
    }
    return self;
}
static UIImage *LedImage(CGSize sz, CGFloat d, UIColor *c, BOOL lit) {
    UIGraphicsBeginImageContextWithOptions(sz, NO, 0);
    CGContextRef g = UIGraphicsGetCurrentContext(); CGPoint m = CGPointMake(sz.width / 2, sz.height / 2); CGFloat r = d / 2, bw = MAX(1.5, d / 40);
    if (lit) {
        CGFloat cr, cg, cb, ca; [c getRed:&cr green:&cg blue:&cb alpha:&ca];
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGFloat comps[] = { cr, cg, cb, CTL_T(0.55, 0.22), cr, cg, cb, 0.0 }, locs[] = { 0, 1 };      // chiaro: alone sottile, non neon
        CGGradientRef gr = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
        CGContextDrawRadialGradient(g, gr, m, r * 0.9, m, sz.width / 2, 0); CGGradientRelease(gr); CGColorSpaceRelease(cs);
        [c setFill]; CGContextFillEllipseInRect(g, CGRectMake(m.x - r, m.y - r, d, d));
    } else {
        [[c colorWithAlphaComponent:0.16] setFill]; CGContextFillEllipseInRect(g, CGRectMake(m.x - r, m.y - r, d, d));
        [[c colorWithAlphaComponent:0.6] setStroke]; CGContextSetLineWidth(g, bw); CGContextStrokeEllipseInRect(g, CGRectMake(m.x - r + bw / 2, m.y - r + bw / 2, d - bw, d - bw));
    }
    UIImage *i = UIGraphicsGetImageFromCurrentImageContext(); UIGraphicsEndImageContext(); return i;
}
- (void)setLevel:(CGFloat)l color:(UIColor *)c {
    l = round(l * 10) / 10;
    BOOL newCol = ![c isEqual:_col];                            // CTL_GREEN/CTL_ORANGE creano ogni volta un oggetto nuovo: si confronta il colore
    if (l == _lvl && !newCol) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    if (newCol) {
        _col = c; CGFloat d = MIN(self.bounds.size.width, self.bounds.size.height);
        _ring.contents = (id)LedImage(_ring.bounds.size, d, c, NO).CGImage;
        _lit.contents = (id)LedImage(_lit.bounds.size, d, c, YES).CGImage;
    }
    _lvl = l; _lit.opacity = (float)l;
    [CATransaction commit];
}
@end

#pragma mark - Fascia del ritmo (ambra 80–100, verde 100–120, ambra 120–140) sotto il cursore

@interface CtlMetroBand : UIView
@property (nonatomic, weak) UISlider *slider;
@end
@implementation CtlMetroBand
- (CGFloat)xFor:(double)v {
    UISlider *s = self.slider; CGRect b = s.bounds, tr = [s trackRectForBounds:b];
    CGRect th = [s thumbRectForBounds:b trackRect:tr value:(float)v];
    return [s convertPoint:CGPointMake(CGRectGetMidX(th), 0) toView:self].x;
}
- (void)drawRect:(CGRect)r {
    if (!self.slider) return;
    CGFloat h = 8, y = (self.bounds.size.height - h) / 2;
    CGFloat a = [self xFor:RMIN], b = [self xFor:100], c = [self xFor:120], d = [self xFor:RMAX];
    UIColor *amb = [CTL_ORANGE colorWithAlphaComponent:0.55], *grn = CTL_GREEN;
    [amb setFill]; [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(a - 4, y, b - a + 4, h) cornerRadius:4] fill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(c, y, d - c + 4, h) cornerRadius:4] fill];
    [grn setFill]; [[UIBezierPath bezierPathWithRect:CGRectMake(b, y - 2, c - b, h + 4)] fill];
}
@end

#pragma mark - Metronomo

@implementation CtlMetronome {
    CtlModel *_m; CGFloat _W;
    NSInteger _rate; BOOL _audioOn; AVAudioPlayer *_player, *_pending; double _t0, _period, _pT0, _pPeriod, _pendT, _audT0, _audPeriod;
    __weak UIView *_under; NSInteger _offTicks; double _corr; BOOL _corrOk; double _mUntil, _mStart; NSMutableArray<NSArray<NSNumber *> *> *_mLed; NSMutableArray<NSNumber *> *_mAud; double _mLastBeat; NSString *_mName;
    CADisplayLink *_link; NSTimer *_watch; BOOL _panelVisible;
    // striscia
    UIView *_strip; CtlMetroLed *_sLed; UILabel *_sValue; CtlButton *_sAudio, *_sOpen;
    // foglio
    UIView *_sheet; CtlMetroLed *_bLed; UILabel *_rNum, *_rUnit, *_mNum, *_mUnit, *_mVerdict, *_mDetail, *_monVal, *_msg, *_padSub, *_obsLine;
    UISlider *_slider; CtlMetroBand *_band; CtlButton *_aBtn, *_pad, *_sendBtn, *_contBtn, *_minus, *_plus;
    // misura
    NSMutableArray<NSNumber *> *_taps; NSInteger _measured, _lastMeasured, _tapsSincePush; BOOL _cont, _seriesPushed;
    NSInteger _sent; double _sentAt, _lastSendTap;
    NSString *_choiceKey; NSNumber *_choiceShow; UILabel *_monHint;     // scelta «mostra ai partecipanti» (layout|sessione)
}

- (instancetype)initWithModel:(CtlModel *)m width:(CGFloat)w {
    if ((self = [super init])) {
        _m = m; _W = w; _taps = [NSMutableArray array]; _measured = _lastMeasured = 0; _sent = -1; _sentAt = -100;
        NSInteger r = [[NSUserDefaults standardUserDefaults] integerForKey:kRateKey];
        _rate = r >= RMIN && r <= RMAX ? r : 110;
        _t0 = CACurrentMediaTime(); _period = PeriodFor(_rate); _pPeriod = 0;
        [self buildStrip];
    }
    return self;
}
- (UIView *)strip { return _strip; }
- (BOOL)obs { return self.observing && self.observing(); }
- (BOOL)active { return self.cprActive && self.cprActive(); }
- (NSDictionary *)st { return _m.state ?: @{}; }
- (CtlButton *)btn:(NSString *)t frame:(CGRect)f ident:(NSString *)ident in:(UIView *)v action:(void (^)(void))a {
    CtlButton *b = [CtlButton buttonWithTitle:t style:CtlButtonQuiet color:nil frame:f target:nil action:nil];
    b.maxLines = 1; b.accessibilityIdentifier = ident; b.onTap = a;
    b.layer.borderWidth = 1; b.layer.borderColor = CTL_LINE.CGColor; [v addSubview:b]; return b;
}

#pragma mark Costruzione

- (void)buildStrip {
    __weak CtlMetronome *me = self; CGFloat W = _W;
    _strip = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 48)];
    _strip.backgroundColor = CTL_CARD2; _strip.layer.cornerRadius = 10; _strip.accessibilityIdentifier = @"metro.strip";
    _sLed = [[CtlMetroLed alloc] initWithFrame:CGRectMake(12, 11, 26, 26)]; [_strip addSubview:_sLed];
    [_strip addSubview:CtlLabel(CGRectMake(52, 6, 230, 14), @"METRONOMO · SOLO PER TE", 11, YES, CTL_INK2)];
    _sValue = CtlLabel(CGRectMake(52, 21, 230, 22), @"", 16, YES, CTL_INK); _sValue.font = CtlDigits(16, YES); [_strip addSubview:_sValue];
    _sAudio = [self btn:@"" frame:CGRectMake(W - 4 - 196 - 8 - 132, 4, 132, 40) ident:@"metro.s.audio" in:_strip action:^{ [me toggleAudio]; }];
    _sAudio.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)];
    _sOpen = [CtlButton buttonWithTitle:@"Metronomo e misura ›" style:CtlButtonTinted color:CTL_TINT frame:CGRectMake(W - 4 - 196, 4, 196, 40) target:nil action:nil];
    _sOpen.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; _sOpen.maxLines = 1; _sOpen.accessibilityIdentifier = @"metro.open";
    _sOpen.onTap = ^{ [me openFromStrip]; }; [_strip addSubview:_sOpen];
}
- (void)openFromStrip { UIView *card = _strip.superview; if (card) [self showSheetOver:card]; }

- (void)buildSheet:(CGRect)frame {
    __weak CtlMetronome *me = self;
    CGFloat PW = frame.size.width, W = PW - 40, X = 20;
    _sheet = CtlCard(frame); _sheet.layer.borderWidth = CTL_T(1.5, 0); _sheet.layer.borderColor = [CTL_ORANGE colorWithAlphaComponent:0.55].CGColor;
    _sheet.accessibilityIdentifier = @"metro.sheet";
    [_sheet addSubview:CtlLabel(CGRectMake(X, 14, W - 190, 28), @"Metronomo RCP", 22, YES, CTL_INK)];
    _obsLine = CtlLabel(CGRectMake(X, 42, W - 190, 18), @"Ritmo guida e misura della frequenza dei partecipanti", 12, NO, CTL_INK2); [_sheet addSubview:_obsLine];
    CtlButton *back = [self btn:@"‹ Torna all'RCP" frame:CGRectMake(PW - 20 - 170, 16, 170, 44) ident:@"metro.close" in:_sheet action:^{ [me hideSheet]; }];
    back.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(16)];
    UILabel *note = CtlLabel(CGRectMake(X, 66, W, 34), @"È solo per te: il monitor non lo mostra. I partecipanti hanno un metronomo solo sui DAE (nella fase di RCP) e con il tasto RCP di alcuni monitor-defibrillatori.", 12, NO, CTL_INK3);
    note.numberOfLines = 2; [_sheet addSubview:note];

    // ritmo guida: LED grande a sinistra, numero, fascia e audio a destra
    [_sheet addSubview:CtlLabel(CGRectMake(X, 106, W, 16), @"RITMO GUIDA", 11, YES, CTL_INK2)];
    _bLed = [[CtlMetroLed alloc] initWithFrame:CGRectMake(X + 30, 128, 140, 140)]; [_sheet addSubview:_bLed];
    CGFloat xr = X + 220, wr = W - 220;
    _rNum = CtlLabel(CGRectMake(xr, 118, 104, 56), @"", 46, YES, CTL_INK); _rNum.font = CtlDigits(46, YES); [_sheet addSubview:_rNum];
    _rUnit = CtlLabel(CGRectMake(xr + 108, 140, wr - 108, 24), @"", 16, YES, CTL_INK); [_sheet addSubview:_rUnit];
    _minus = [self btn:@"−" frame:CGRectMake(xr, 176, 60, 52) ident:@"metro.meno" in:_sheet action:^{ [me bump:-5]; }];
    _plus = [self btn:@"+" frame:CGRectMake(xr + wr - 60, 176, 60, 52) ident:@"metro.piu" in:_sheet action:^{ [me bump:5]; }];
    _minus.titleLabel.font = _plus.titleLabel.font = [UIFont systemFontOfSize:CtlFS(28)];
    _band = [[CtlMetroBand alloc] initWithFrame:CGRectMake(xr + 68, 180, wr - 136, 44)]; _band.backgroundColor = [UIColor clearColor]; _band.userInteractionEnabled = NO;
    [_sheet addSubview:_band];
    _slider = [[UISlider alloc] initWithFrame:CGRectMake(xr + 68, 184, wr - 136, 36)];
    _slider.minimumValue = RMIN; _slider.maximumValue = RMAX; _slider.minimumTrackTintColor = [UIColor clearColor]; _slider.maximumTrackTintColor = [UIColor clearColor];
    _slider.accessibilityIdentifier = @"metro.rate";
    [_slider addTarget:self action:@selector(slid) forControlEvents:UIControlEventValueChanged];
    [_sheet addSubview:_slider]; _band.slider = _slider; [_band setNeedsDisplay];
    for (NSNumber *v in @[@80, @100, @120, @140]) {
        CGFloat cx = [_band xFor:v.doubleValue] + _band.frame.origin.x;
        UILabel *t = CtlLabel(CGRectMake(cx - 20, 226, 40, 16), v.stringValue, 12, RGood(v.integerValue), RGood(v.integerValue) ? CTL_GREEN : CTL_INK3);
        t.font = CtlDigits(12, RGood(v.integerValue)); t.textAlignment = NSTextAlignmentCenter; [_sheet addSubview:t];
    }
    _aBtn = [self btn:@"" frame:CGRectMake(xr, 248, wr, 44) ident:@"metro.audio" in:_sheet action:^{ [me toggleAudio]; }];

    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(X, 306, W, 1)]; sep.backgroundColor = CTL_LINE; [_sheet addSubview:sep];

    // misura: «Batti il tempo» a sinistra, frequenza misurata e invio al monitor a destra
    [_sheet addSubview:CtlLabel(CGRectMake(X, 316, W, 16), @"MISURA LA FREQUENZA DEI PARTECIPANTI", 11, YES, CTL_INK2)];
    _pad = [CtlButton buttonWithTitle:@"Batti il tempo" style:CtlButtonTinted color:CTL_TINT frame:CGRectMake(X, 336, 280, 224) target:nil action:nil];
    _pad.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(22)]; _pad.maxLines = 1; _pad.accessibilityIdentifier = @"metro.pad";
    _pad.titleEdgeInsets = UIEdgeInsetsMake(0, 0, 30, 0);
    _pad.layer.borderWidth = 1.5; _pad.layer.borderColor = [CTL_TINT colorWithAlphaComponent:0.8].CGColor;
    [_pad addTarget:self action:@selector(tapped:forEvent:) forControlEvents:UIControlEventTouchDown];        // conta quando il dito si appoggia
    [_sheet addSubview:_pad];
    _padSub = CtlLabel(CGRectMake(12, 130, 256, 18), @"a ogni compressione che vedi", 12, NO, CTL_INK2); _padSub.textAlignment = NSTextAlignmentCenter; [_pad addSubview:_padSub];
    CGFloat x2 = X + 296, w2 = W - 296;
    [_sheet addSubview:CtlLabel(CGRectMake(x2, 336, w2, 16), @"FREQUENZA MISURATA", 11, YES, CTL_INK2)];
    _mNum = CtlLabel(CGRectMake(x2, 350, 104, 56), @"", 46, YES, CTL_INK); _mNum.font = CtlDigits(46, YES); [_sheet addSubview:_mNum];
    _mUnit = CtlLabel(CGRectMake(x2 + 108, 372, w2 - 108, 24), @"/min", 16, YES, CTL_INK2); [_sheet addSubview:_mUnit];
    _mVerdict = CtlLabel(CGRectMake(x2, 404, w2, 22), @"", 16, YES, CTL_INK2); [_sheet addSubview:_mVerdict];
    _mDetail = CtlLabel(CGRectMake(x2, 426, w2, 34), @"", 12, NO, CTL_INK3); _mDetail.numberOfLines = 2; [_sheet addSubview:_mDetail];
    _sendBtn = [CtlButton buttonWithTitle:@"Riporta al monitor" style:CtlButtonFilled color:CTL_TINT frame:CGRectMake(x2, 464, w2, 44) target:nil action:nil];
    _sendBtn.maxLines = 1; _sendBtn.accessibilityIdentifier = @"metro.send"; _sendBtn.onTap = ^{ [me sendMeasured]; }; [_sheet addSubview:_sendBtn];
    _contBtn = [self btn:@"" frame:CGRectMake(x2, 516, w2, 44) ident:@"metro.cont" in:_sheet action:^{ [me toggleCont]; }];
    _contBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)];

    // cosa usa il monitor adesso + avviso breve
    [_sheet addSubview:CtlLabel(CGRectMake(X, 572, 280, 16), @"IL MONITOR USA ORA", 11, YES, CTL_INK2)];
    _monVal = CtlLabel(CGRectMake(X, 590, 200, 24), @"", 16, YES, CTL_INK); _monVal.font = CtlDigits(16, YES); [_sheet addSubview:_monVal];
    _monHint = CtlLabel(CGRectMake(X + 210, 586, W - 210, 32), @"", 12, NO, CTL_INK3); _monHint.numberOfLines = 2; [_sheet addSubview:_monHint];
    _msg = CtlLabel(CGRectMake(X, 624, W, 32), @"", 12, NO, CTL_INK2); _msg.numberOfLines = 2; [_sheet addSubview:_msg];
}

#pragma mark Foglio, striscia, LED

- (void)showSheetOver:(UIView *)card {
    // tutto nello spazio visibile: sopra il piè e la fascia di sola osservazione (y 688)
    CGRect f = CGRectMake(card.frame.origin.x, 12, card.frame.size.width, 676);
    if (!_sheet) [self buildSheet:f];
    _sheet.frame = f;
    if (_sheet.superview != card.superview) { [_sheet removeFromSuperview]; [card.superview addSubview:_sheet]; }
    _sheet.hidden = NO; [card.superview bringSubviewToFront:_sheet];
    _under = card; card.hidden = YES;                           // la carta RCP (più alta) non spunta sotto il foglio _msg.text = @"";
    [self refreshAll]; [self runLink];
}
- (void)hideSheet { if (!_sheet || _sheet.hidden) return; _sheet.hidden = YES; _under.hidden = NO; _under = nil; [self runLink]; }
- (BOOL)sheetShown { return _sheet && !_sheet.hidden && _sheet.superview && !_sheet.superview.hidden; }

- (void)update:(BOOL)panelVisible {
    _panelVisible = panelVisible;
    BOOL a = [self active];
    _strip.hidden = !a;
    if (!panelVisible || !a) [self hideSheet];
    if (panelVisible) [self refreshAll];
    [self runLink];
}
// CADisplayLink solo se un LED è a schermo e la RCP è in corso
- (void)runLink {
    BOOL want = [self active] && ((_panelVisible && !_strip.hidden && _strip.window) || ([self sheetShown] && _sheet.window));
    if (want && !_link) {
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)];
        [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    } else if (!want && _link) { [_link invalidate]; _link = nil; [_sLed setLevel:0 color:LColor(_rate)]; [_bLed setLevel:0 color:LColor(_rate)]; }
}
// LED: si accende sul fotogramma più vicino al battito (istante in cui il fotogramma va a schermo = timestamp + durata)
- (void)frame:(CADisplayLink *)l {
    double dur = l.duration > 0 ? l.duration : 1.0 / 60, show = (l.timestamp > 0 ? l.timestamp : CACurrentMediaTime()) + dur;
    // con l'audio acceso comanda l'orologio dell'audio (il clic): la griglia del LED segue la testina del player, filtrata
    // (la testina si aggiorna a scatti; l'orologio audio e quello della CPU divergono di qualche decimo di ms al secondo)
    if (_audioOn && _player && !_pending && _player.playing) {
        double now = CACurrentMediaTime(), host = now - _player.currentTime + [AVAudioSession sharedInstance].outputLatency;
        double e = host - [self beatNear:host];
        if (!_corrOk) { _corr = e; _corrOk = YES; } else _corr += 0.03 * (e - _corr);
        if (_mUntil > 0) [_mAud addObject:@(e - _corr)];
    } else if (!_audioOn) { _corr = 0; _corrOk = NO; }
    double beat = [self beatNear:show - _corr] + _corr, d = show - beat;      // d > 0: dopo il battito
    CGFloat lv = (d > -dur / 2 && d < 0.09 + dur / 2) ? 1.0 : (d >= 0.09 ? MAX(0.0, 1.0 - (d - 0.09) / 0.16) : 0.0);
    UIColor *c = LColor(_rate);
    [_sLed setLevel:lv color:c]; if ([self sheetShown]) [_bLed setLevel:lv color:c];
    if (_mUntil > 0) [self measureFrame:show dur:dur beat:beat];
}

- (void)refreshAll {
    UIColor *c = RColor(_rate);
    _sValue.text = [NSString stringWithFormat:@"%ld/min · %@", (long)_rate, _audioOn ? @"clic acceso" : @"senza audio"];
    _sValue.textColor = c;
    [self paintAudio:_sAudio title:_audioOn ? @"Audio sì" : @"Audio no"];
    if (!_sheet) return;
    _rNum.text = [NSString stringWithFormat:@"%ld", (long)_rate]; _rNum.textColor = c;
    _rUnit.text = [NSString stringWithFormat:@"/min · %@", RGood(_rate) ? @"nella fascia" : RVerdict(_rate)]; _rUnit.textColor = c; [self unit:_rUnit after:_rNum];
    if (!_slider.tracking) _slider.value = _rate;
    [self paintAudio:_aBtn title:_audioOn ? @"Audio acceso: clic dall'altoparlante del controller" : @"Audio spento · tocca per il clic"];
    BOOL obs = [self obs];
    _obsLine.text = obs ? @"Solo osservazione: misuri, ma al monitor non parte niente" : @"Ritmo guida e misura della frequenza dei partecipanti";
    _obsLine.textColor = obs ? CTL_ORANGE : CTL_INK2;
    [self refreshTap];
}
// unità subito dopo il numero grande (le cifre cambiano larghezza: «96», «110»)
- (void)unit:(UILabel *)u after:(UILabel *)n {
    CGFloat w = ceil([n.text sizeWithAttributes:@{NSFontAttributeName: n.font}].width);
    CGRect f = u.frame, nf = n.frame; CGFloat right = CGRectGetMaxX(f);
    f.origin.x = nf.origin.x + MIN(nf.size.width, w) + 6; f.size.width = right - f.origin.x; u.frame = f;
}
- (void)paintAudio:(CtlButton *)b title:(NSString *)t {
    [b setStyle:_audioOn ? CtlButtonChosen : CtlButtonQuiet color:CTL_GREEN];
    [b setTitleColor:_audioOn ? CTL_ON_GREEN : CTL_INK forState:UIControlStateNormal];
    b.layer.borderWidth = _audioOn ? 0 : 1;
    if (![[b titleForState:UIControlStateNormal] isEqualToString:t]) [b setTitle:t forState:UIControlStateNormal];
}

#pragma mark Ritmo e audio: UNA griglia sull'orologio assoluto (battito k = t0 + k·periodo, niente intervalli sommati)

// periodo = numero intero di campioni a 44,1 kHz: LED e clic hanno lo stesso periodo esatto (nessuna deriva fra i due)
// prima di _t0 vale la griglia vecchia (un cambio di frequenza agisce dal battito successivo, _t0 è un battito di entrambe)
- (double)beatOnOrBefore:(double)t {
    double g = _t0, p = _period;
    if (t < _t0 && _pPeriod > 0) { g = _pT0; p = _pPeriod; }
    return g + floor((t - g) / p) * p;
}
- (double)beatNear:(double)t {
    double b = [self beatOnOrBefore:t], p = (t < _t0 && _pPeriod > 0) ? _pPeriod : _period, n = MIN(b + p, t < _t0 ? _t0 : b + p);
    return (n - t < t - b) ? n : b;
}
- (double)beatAfter:(double)t { double b = [self beatOnOrBefore:t]; double p = (t < _t0 && _pPeriod > 0) ? _pPeriod : _period; double n = b + p; return (t < _t0 && n > _t0) ? _t0 : n; }

- (void)slid { [self setRate:lround(_slider.value) final:NO]; }
- (void)bump:(NSInteger)d { [self setRate:_rate + d final:YES]; }
- (void)setRate:(NSInteger)r final:(BOOL)final {
    r = MAX(RMIN, MIN(RMAX, r));
    if (r == _rate) { if (final) [self refreshAll]; return; }
    double now = CACurrentMediaTime();
    if (now >= _t0) { _pT0 = _t0; _pPeriod = _period; _t0 = [self beatAfter:now + 0.06]; }   // il nuovo ritmo parte dal prossimo battito
    // (se un cambio è già in attesa del suo battito, si cambia solo il periodo che partirà da lì)
    _rate = r; _period = PeriodFor(r);
    [[NSUserDefaults standardUserDefaults] setInteger:r forKey:kRateKey];
    if (_audioOn) [self scheduleAudioAt:_t0];
    [self refreshAll];
}
- (void)retire { [_player stop]; _player = nil; [_pending stop]; _pending = nil; [_watch invalidate]; _watch = nil; _audioOn = NO; [_link invalidate]; _link = nil; }
- (void)toggleAudio { [self setAudio:!_audioOn why:nil]; }
- (void)setAudio:(BOOL)on why:(NSString *)why {
    if (on && ![self active]) return;
    if (on == _audioOn) return;
    _audioOn = on;
    if (on) {
        [self scheduleAudioAt:[self beatAfter:CACurrentMediaTime() + 0.08]];
        if (!_watch) _watch = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(watch) userInfo:nil repeats:YES];
    } else {
        [_player stop]; _player = nil; [_pending stop]; _pending = nil; [_watch invalidate]; _watch = nil;
    }
    SFLog(@"metronomo: audio %@ a %ld/min%@", on ? @"acceso" : @"spento", (long)_rate, why ? [@" · " stringByAppendingString:why] : @"");
    [self refreshAll];
}
// il clic si spegne quando la RCP è ferma da 2 s (uno stato perso o in ritardo non lo interrompe)
- (void)watch { if (!_audioOn) return; if ([self active]) { _offTicks = 0; return; } if (++_offTicks >= 2) [self setAudio:NO why:@"RCP ferma"]; }
// un battito intero (clic + silenzio) in PCM 16 bit mono 44,1 kHz, ripetuto all'infinito dal suo orologio di campionamento
- (NSData *)beatWav {
    const int sr = 44100; int n = (int)lround(sr * _period), nc = (int)(sr * 0.030);
    NSMutableData *d = [NSMutableData dataWithLength:44 + n * 2];
    uint8_t *h = d.mutableBytes; int16_t *s = (int16_t *)(h + 44);
    for (int i = 0; i < nc && i < n; i++) {
        double t = (double)i / sr;
        double v = 0.75 * sin(2 * M_PI * 2000 * t) * exp(-t / 0.005) + 0.35 * sin(2 * M_PI * 1000 * t) * exp(-t / 0.009);
        if (i < 22) v *= i / 22.0;                              // niente scatto all'attacco
        s[i] = (int16_t)lround(MAX(-1, MIN(1, v)) * 30000);
    }
    uint32_t dl = (uint32_t)(n * 2), rl = 36 + dl, srv = sr, br = sr * 2, fl = 16; uint16_t fmt = 1, ch = 1, ba = 2, bits = 16;
    memcpy(h, "RIFF", 4); memcpy(h + 4, &rl, 4); memcpy(h + 8, "WAVEfmt ", 8); memcpy(h + 16, &fl, 4); memcpy(h + 20, &fmt, 2); memcpy(h + 22, &ch, 2);
    memcpy(h + 24, &srv, 4); memcpy(h + 28, &br, 4); memcpy(h + 32, &ba, 2); memcpy(h + 34, &bits, 2); memcpy(h + 36, "data", 4); memcpy(h + 40, &dl, 4);
    return d;
}
// il loop parte con playAtTime: ESATTAMENTE sul battito tb della griglia (orologio del dispositivo audio, anticipato della
// latenza d'uscita); il player vecchio si ferma a metà del battito successivo. Nessun timer per i clic.
- (void)scheduleAudioAt:(double)tb {
    [CtlSound prepare];                                         // stessa sessione «Playback» con mescolamento (la Sala non si ferma)
    [_pending stop]; _pending = nil;
    NSError *e = nil;
    AVAudioPlayer *p = [[AVAudioPlayer alloc] initWithData:[self beatWav] error:&e];
    if (!p) { SFLog(@"metronomo: audio non creato: %@", e.localizedDescription); _audioOn = NO; return; }
    p.numberOfLoops = -1; [p prepareToPlay];
    double lat = [AVAudioSession sharedInstance].outputLatency;
    double dct = p.deviceCurrentTime, now = CACurrentMediaTime();
    double at = dct + (tb - now) - lat;
    if (![p playAtTime:at]) { SFLog(@"metronomo: playAtTime rifiutato"); [p play]; }
    _pending = p; _pendT = tb; _audT0 = tb; _audPeriod = _period;
    __weak CtlMetronome *me = self; AVAudioPlayer *old = _player;
    double swap = tb - now + MIN(_period, _pPeriod > 0 ? _pPeriod : _period) / 2;
    MAfter(MAX(0, swap), ^{ CtlMetronome *s = me; if (!s || s->_pending != p) return; if (old && old != p) [old stop]; s->_player = p; s->_pending = nil; s->_corrOk = NO; });
}

#pragma mark Batti il tempo

- (void)tapped:(UIButton *)b forEvent:(UIEvent *)ev {
    double now = CACurrentMediaTime();
    // istante del dito (UITouch.timestamp, stesso orologio di CACurrentMediaTime), non l'ora di elaborazione
    UITouch *tc = [ev touchesForView:b].anyObject ?: ev.allTouches.anyObject;
    double ts = tc ? tc.timestamp : ev.timestamp;
    [self tapAt:(ts > 0 && now - ts >= 0 && now - ts < 0.5) ? ts : now];
}
- (void)tapAt:(double)t {
    if (_taps.count && t - _taps.lastObject.doubleValue > 2.0) [self endSeries];
    [_taps addObject:@(t)]; while (_taps.count > 9) [_taps removeObjectAtIndex:0];
    _measured = 0;
    if (_taps.count >= 5) {
        NSInteger n = MIN(8, (NSInteger)_taps.count - 1);
        double mean = (_taps.lastObject.doubleValue - _taps[_taps.count - 1 - n].doubleValue) / n;
        if (mean > 0) { _measured = MAX(30, MIN(220, lround(60.0 / mean))); _lastMeasured = _measured; }
    }
    _tapsSincePush++;
    if (_cont && _measured && _tapsSincePush >= 4 && t - _lastSendTap >= 2.0) [self push:_measured log:NO];
    [self refreshTap];
    NSUInteger cnt = _taps.count;
    MAfter(2.05, ^{ if (self->_taps.count == cnt && CACurrentMediaTime() - self->_taps.lastObject.doubleValue > 2.0) { [self endSeries]; [self refreshTap]; } });
}
// fine di una serie (2 s senza tocchi): con «aggiorna di continuo» la misura finale va nel registro
- (void)endSeries {
    if (!_taps.count) return;
    if (_seriesPushed && _lastMeasured) [self logRate:_lastMeasured how:@"aggiornata di continuo sul monitor"];
    [_taps removeAllObjects]; _measured = 0; _seriesPushed = NO; _tapsSincePush = 0;
}
- (void)refreshTap {
    if (!_sheet) return;
    BOOL live = _measured > 0, any = _taps.count > 0;
    NSInteger v = live ? _measured : _lastMeasured;
    _mNum.text = v ? [NSString stringWithFormat:@"%ld", (long)v] : @"—";
    _mNum.textColor = !v ? CTL_INK3 : (live ? RColor(v) : [RColor(v) colorWithAlphaComponent:0.7]);
    _mUnit.textColor = v ? _mNum.textColor : CTL_INK3; [self unit:_mUnit after:_mNum];
    _mVerdict.text = v ? (RGood(v) ? @"corretta (100–120)" : RVerdict(v)) : @"nessuna misura";
    _mVerdict.textColor = v ? RColor(v) : CTL_INK3;
    if (any && !live) _mDetail.text = [NSString stringWithFormat:@"ancora %ld tocchi per la prima misura…", (long)(5 - _taps.count)];
    else if (live) _mDetail.text = [NSString stringWithFormat:@"media degli ultimi %ld intervalli · dopo 2 s senza tocchi riparte", (long)MIN(8, (NSInteger)_taps.count - 1)];
    else _mDetail.text = v ? @"ultima misura · tocca di nuovo per misurare" : @"tocca il riquadro a ogni compressione: dal 5° tocco la media";
    _padSub.text = any ? [NSString stringWithFormat:@"%ld tocchi", (long)_taps.count] : @"a ogni compressione che vedi";
    BOOL obs = [self obs];
    NSString *st = v ? [NSString stringWithFormat:@"Riporta al monitor: %ld/min", (long)v] : @"Riporta al monitor";
    if (![[_sendBtn titleForState:UIControlStateNormal] isEqualToString:st]) [_sendBtn setTitle:st forState:UIControlStateNormal];
    _sendBtn.enabled = v > 0; _sendBtn.alpha = v > 0 ? 1 : 0.45;
    [_contBtn setStyle:_cont ? CtlButtonChosen : CtlButtonQuiet color:CTL_TINT];
    [_contBtn setTitleColor:_cont ? CTL_ON_DARK : CTL_INK forState:UIControlStateNormal];
    NSString *ct = _cont ? @"● Aggiorna di continuo (ogni 4 battiti)" : @"Aggiorna di continuo: no";
    if (![[_contBtn titleForState:UIControlStateNormal] isEqualToString:ct]) [_contBtn setTitle:ct forState:UIControlStateNormal];
    for (CtlButton *b in @[_sendBtn, _contBtn]) { if (obs) [b setTag:nil fill:CTL_AMBER icon:@"lock"]; else [b setTag:nil fill:nil icon:nil]; }
    NSInteger mr = CACurrentMediaTime() - _sentAt < 2.5 && _sent > 0 ? _sent : ([self.st[@"cpr_rate_cpm"] isKindOfClass:[NSNumber class]] ? [self.st[@"cpr_rate_cpm"] integerValue] : 110);
    _monVal.text = [NSString stringWithFormat:@"%ld/min · %@", (long)mr, RVerdict(mr)]; _monVal.textColor = RColor(mr);
    NSString *fb = [self fbName];
    _monHint.text = fb ? [NSString stringWithFormat:@"ART ed EtCO₂ la seguono · i partecipanti la vedono sul feedback %@", fb]
                       : ([self.st[@"cpr_rate_display"] isEqual:@YES] ? @"ART ed EtCO₂ la seguono · indicatore RCP visibile ai partecipanti"
                                                                       : @"pressione arteriosa ed EtCO₂ seguono questa frequenza");
}

#pragma mark Al monitor e al registro
// Regola dell'utente: la frequenza rilevata va sempre al monitor (modello di ART ed EtCO₂). Se il dispositivo del layout ha un
// feedback RCP (stato cpr_feedback) è quello a mostrarla ai partecipanti; altrimenti un popup chiede UNA volta (per layout e
// scenario) se mostrare l'indicatore RCP generico (rate_display) o mandarla solo al modello.

- (NSString *)fbName { id f = self.st[@"cpr_feedback"]; return [f isKindOfClass:[NSString class]] ? f : nil; }
- (BOOL)fbKnown { return self.st[@"cpr_feedback"] != nil; }                 // monitor vecchio: campo assente, niente popup
- (NSString *)choiceKey { return [NSString stringWithFormat:@"%@|%ld", CtlStr(self.st[@"layout"]) ?: @"", (long)_m.logSession]; }
- (NSNumber *)choice { return [_choiceKey isEqualToString:[self choiceKey]] ? _choiceShow : nil; }
// esegue go appena si sa se mostrare (subito, o dopo il popup)
- (void)withChoice:(void (^)(void))go {
    if (![self fbKnown] || [self fbName] || [self choice]) { go(); return; }
    if ([CtlSheet current]) return;
    __weak CtlMetronome *me = self; NSString *key = [self choiceKey];
    CtlSheet *a = [CtlSheet confirm:@"Questo dispositivo non ha il feedback RCP" message:@"Mostrare comunque la frequenza ai partecipanti? La scelta vale fino al cambio di layout o di scenario."];
    a.hasCancel = NO; a.idPrefix = @"metro.fb";
    [a addTitle:@"No, solo al monitor" style:CtlSheetNormal handler:^{ CtlMetronome *s = me; if (!s) return; s->_choiceKey = key; s->_choiceShow = @NO; go(); }];
    [a addTitle:@"Sì, mostra" style:CtlSheetNormal handler:^{ CtlMetronome *s = me; if (!s) return; s->_choiceKey = key; s->_choiceShow = @YES; go(); }];
    [a present];
}
- (void)toggleCont {
    if ([self obs]) { if (_m.onBlocked) _m.onBlocked(); return; }
    if (_cont) { _cont = NO; [self say:@"Aggiornamento continuo spento: usa «Riporta al monitor»." color:CTL_INK2]; [self refreshTap]; return; }
    __weak CtlMetronome *me = self;
    [self withChoice:^{ CtlMetronome *s = me; if (!s) return;
        s->_cont = YES; s->_tapsSincePush = 0;
        [s say:[@"Mentre batti il tempo la frequenza va al monitor ogni 4 battiti (al più ogni 2 s). " stringByAppendingString:[s visibleNote]] color:CTL_INK2];
        [s refreshTap]; }];
}
- (void)sendMeasured {
    NSInteger v = _measured ?: _lastMeasured;
    if (!v) return;
    if ([self obs]) { if (_m.onBlocked) _m.onBlocked(); return; }
    __weak CtlMetronome *me = self;
    [self withChoice:^{ [me push:v log:YES]; }];
}
- (NSString *)visibleNote {
    NSString *fb = [self fbName];
    if (fb) return [NSString stringWithFormat:@"Feedback del %@ attivo per i partecipanti.", fb];
    if (![self fbKnown]) return @"";
    return [self choice].boolValue ? @"Indicatore RCP sul monitor per i partecipanti." : @"Solo al modello (ART ed EtCO₂): i partecipanti non la vedono.";
}
- (void)push:(NSInteger)v log:(BOOL)log {
    NSInteger cpm = MAX(40, MIN(200, v));
    double now = CACurrentMediaTime();
    NSNumber *truth = [self.st[@"cpr_rate_cpm"] isKindOfClass:[NSNumber class]] ? self.st[@"cpr_rate_cpm"] : nil;
    BOOL show = [self fbKnown] && ![self fbName] && [self choice].boolValue;
    BOOL showNow = [self.st[@"cpr_rate_display"] isEqual:@YES];
    if (!log && show == showNow && ((truth && truth.integerValue == cpm) || (cpm == _sent && now - _sentAt < 3))) { _tapsSincePush = 0; return; }
    NSMutableDictionary *val = [@{@"rate_cpm": @(cpm)} mutableCopy];
    if ([self fbKnown] && ![self fbName] && show != showNow) val[@"rate_display"] = @(show);
    [_m command:@"set_cpr_quality" value:val];
    _sent = cpm; _sentAt = now; _tapsSincePush = 0; _lastSendTap = _taps.count ? _taps.lastObject.doubleValue : now;
    if (_taps.count) _seriesPushed = YES;
    SFLog(@"metronomo: frequenza misurata %ld/min inviata al monitor (%@)%@", (long)cpm, log ? @"riporta" : @"continuo", val[@"rate_display"] ? [NSString stringWithFormat:@" · indicatore %@", show ? @"sì" : @"no"] : @"");
    if (log) { [self logRate:v how:@"riportata al monitor"]; if (_taps.count) _seriesPushed = NO; }
    [self say:[NSString stringWithFormat:@"Inviata al monitor: %ld/min (%@). %@", (long)cpm, RVerdict(cpm), [self visibleNote]] color:CTL_INK2];
    [self refreshTap];
}
- (void)logRate:(NSInteger)v how:(NSString *)how {
    if (!_m.logAvailable) return;
    NSInteger t = [self.st[@"scenario_time_s"] isKindOfClass:[NSNumber class]] ? [self.st[@"scenario_time_s"] integerValue] : -1;
    [_m logAdd:@"note" text:[NSString stringWithFormat:@"RCP: frequenza dei partecipanti misurata %ld/min (%@), %@", (long)v, RVerdict(v), how]
           tag:@"cpr_rate_measured" tapClock:t done:nil];
}
- (void)say:(NSString *)t color:(UIColor *)c { _msg.text = t; _msg.textColor = c; }

#pragma mark Misura della precisione (verifica: metro?measure=60[&name=x]) — istanti reali dei flash e della testina audio

- (void)measureFrame:(double)show dur:(double)dur beat:(double)beat {
    double d = show - beat;
    if (beat != _mLastBeat && d >= -dur / 2 && d < dur / 2 + 0.0005) { _mLastBeat = beat; [_mLed addObject:@[@(beat), @(show)]]; }
    if (CACurrentMediaTime() >= _mUntil) { _mUntil = 0; [self measureReport]; }
}
static void MStat(NSArray<NSNumber *> *a, double *mean, double *sd) {
    double m = 0, v = 0; for (NSNumber *x in a) m += x.doubleValue; m /= MAX(1, (double)a.count);
    for (NSNumber *x in a) v += (x.doubleValue - m) * (x.doubleValue - m); *mean = m; *sd = sqrt(v / MAX(1, (double)a.count - 1));
}
- (void)measureReport {
    NSUInteger n = _mLed.count;
    if (n < 20) { SFLog(@"METRO-MISURA %@: troppo pochi flash (%lu): LED non a schermo?", _mName, (unsigned long)n); return; }
    // frequenza dai flash: retta dei minimi quadrati istante ~ indice del battito
    double b0 = _mLed[0][0].doubleValue, sx = 0, sy = 0, sxx = 0, sxy = 0; NSMutableArray *err = [NSMutableArray array];
    for (NSArray *r in _mLed) {
        double k = round(([r[0] doubleValue] - b0) / _period), y = [r[1] doubleValue] - b0;
        sx += k; sy += y; sxx += k * k; sxy += k * y; [err addObject:@(([r[1] doubleValue] - [r[0] doubleValue]) * 1000)];
    }
    double slope = (n * sxy - sx * sy) / (n * sxx - sx * sx), mean, sd, m1, s1, m2, s2;
    MStat(err, &mean, &sd);
    MStat([err subarrayWithRange:NSMakeRange(0, 10)], &m1, &s1); MStat([err subarrayWithRange:NSMakeRange(n - 10, 10)], &m2, &s2);
    SFLog(@"METRO-MISURA %@ LED: %lu flash in %.1f s, frequenza %.3f/min (scelta %ld, griglia %.3f), scarto medio %+.2f ms, jitter (ds) %.2f ms, deriva %+.2f ms",
          _mName, (unsigned long)n, [_mLed.lastObject[1] doubleValue] - [_mLed[0][1] doubleValue], 60.0 / slope, (long)_rate, 60.0 / _period, mean, sd, m2 - m1);
    NSUInteger na = _mAud.count;
    if (na >= 120) {
        NSMutableArray *ms = [NSMutableArray array]; for (NSNumber *x in _mAud) [ms addObject:@(x.doubleValue * 1000)];
        MStat(ms, &mean, &sd); MStat([ms subarrayWithRange:NSMakeRange(0, 60)], &m1, &s1); MStat([ms subarrayWithRange:NSMakeRange(na - 60, 60)], &m2, &s2);
        SFLog(@"METRO-MISURA %@ AUDIO: %lu letture della testina, scarto clic-LED medio %+.2f ms, ds %.2f ms, deriva %+.2f ms (latenza d'uscita %.1f ms; orologio audio rispetto alla CPU: %+.1f ms)",
              _mName, (unsigned long)na, mean, sd, m2 - m1, [AVAudioSession sharedInstance].outputLatency * 1000, _corr * 1000);
    } else SFLog(@"METRO-MISURA %@ AUDIO: spento", _mName);
}

#pragma mark Sonda di reattività (verifica: metro?lag=8[&name=x]): ritardo del thread principale e fotogrammi persi

static NSMutableArray *gLagPings; static NSInteger gLagFrames, gLagSlow; static double gLagLast, gLagMaxGap;
- (void)lagFrame:(CADisplayLink *)l { double t = l.timestamp; if (gLagLast > 0) { double g = t - gLagLast; if (g > 0.025) gLagSlow++; gLagMaxGap = MAX(gLagMaxGap, g); } gLagLast = t; gLagFrames++; }
- (void)lagProbe:(double)sec name:(NSString *)name {
    gLagPings = [NSMutableArray array]; gLagFrames = 0; gLagSlow = 0; gLagLast = 0; gLagMaxGap = 0;
    CADisplayLink *dl = [CADisplayLink displayLinkWithTarget:self selector:@selector(lagFrame:)]; [dl addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    double end = CACurrentMediaTime() + sec;
    __block void (^ping)(void);
    ping = ^{
        double t = CACurrentMediaTime();
        dispatch_async(dispatch_get_main_queue(), ^{ [gLagPings addObject:@(CACurrentMediaTime() - t)]; });
        if (t < end) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_global_queue(0, 0), ping);
        else dispatch_async(dispatch_get_main_queue(), ^{
            [dl invalidate]; ping = nil;
            double mx = 0, sum = 0; for (NSNumber *x in gLagPings) { mx = MAX(mx, x.doubleValue); sum += x.doubleValue; }
            SFLog(@"METRO-LAG %@: thread principale ritardo medio %.1f ms, max %.0f ms; %ld fotogrammi in %.0f s (%.1f fps), %ld lenti, buco max %.0f ms; LED %@, audio %@",
                  name, sum / MAX(1, gLagPings.count) * 1000, mx * 1000, (long)gLagFrames, sec, gLagFrames / sec, (long)gLagSlow, gLagMaxGap * 1000, self->_link ? @"sì" : @"no", self->_audioOn ? @"sì" : @"no");
        });
    };
    dispatch_async(dispatch_get_global_queue(0, 0), ping);
}

// tempo di un cambio di pannello: azione del tasto (thread principale), primo fotogramma dopo, commit sul render server
static UIView *MFind(UIView *r, NSString *i) { if ([r.accessibilityIdentifier isEqualToString:i] && !r.hidden) return r; for (UIView *v in r.subviews) { if (v.hidden) continue; UIView *f = MFind(v, i); if (f) return f; } return nil; }
static double gSw0, gSw1; static NSString *gSwName; static CADisplayLink *gSwLink;
- (void)swFrame:(CADisplayLink *)l {
    [gSwLink invalidate]; gSwLink = nil;
    SFLog(@"METRO-SWITCH %@: azione %.0f ms, primo fotogramma dopo %.0f ms", gSwName, (gSw1 - gSw0) * 1000, (CACurrentMediaTime() - gSw0) * 1000);
}
- (void)switchProbe:(NSString *)ident name:(NSString *)name {
    UIView *v = MFind([UIApplication sharedApplication].keyWindow, ident);
    if (![v isKindOfClass:[UIControl class]]) { SFLog(@"METRO-SWITCH %@: %@ non trovato", name, ident); return; }
    gSwName = name; gSw0 = CACurrentMediaTime();
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{ SFLog(@"METRO-SWITCH %@: a schermo (commit completato) dopo %.0f ms", name, (CACurrentMediaTime() - gSw0) * 1000); }];
    [(UIControl *)v sendActionsForControlEvents:UIControlEventTouchUpInside];
    [v.window layoutIfNeeded];
    [CATransaction commit];
    gSw1 = CACurrentMediaTime();
    gSwLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(swFrame:)]; [gSwLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

#pragma mark Verifica da Mac: metro?open | off | rate=N | audio=0/1 | taps=N[&n=8] | cont=0/1 | send

- (void)debug:(NSDictionary<NSString *, NSString *> *)q {
    if (q[@"open"]) [self openFromStrip];
    if (q[@"off"]) [self hideSheet];
    if (q[@"rate"]) [self setRate:q[@"rate"].integerValue final:YES];
    if (q[@"audio"]) [self setAudio:q[@"audio"].boolValue why:@"verifica"];
    if (q[@"cont"] && (BOOL)q[@"cont"].boolValue != _cont) [self toggleCont];
    if (q[@"taps"]) {
        double per = 60.0 / MAX(30, q[@"taps"].doubleValue), now = CACurrentMediaTime(); NSInteger n = q[@"n"] ? q[@"n"].integerValue : 8;
        [_taps removeAllObjects];
        for (NSInteger i = n - 1; i >= 0; i--) [self tapAt:now - i * per];
    }
    if (q[@"send"]) [self sendMeasured];
    if (q[@"lag"]) [self lagProbe:q[@"lag"].doubleValue name:q[@"name"] ?: @""];
    if (q[@"switch"]) [self switchProbe:q[@"switch"] name:q[@"name"] ?: @""];
    if (q[@"measure"]) {
        _mLed = [NSMutableArray array]; _mAud = [NSMutableArray array]; _mLastBeat = -1; _mName = q[@"name"] ?: @"";
        _mStart = CACurrentMediaTime(); _mUntil = _mStart + MAX(10, q[@"measure"].doubleValue);
        double until = _mUntil; __weak CtlMetronome *me = self;
        MAfter(until - _mStart + 1.0, ^{ CtlMetronome *s = me; if (s && s->_mUntil == until) { s->_mUntil = 0; [s measureReport]; } });   // anche se il LED si è fermato
        SFLog(@"METRO-MISURA %@: inizio (%ld/min, audio %@, LED %@)", _mName, (long)_rate, _audioOn ? @"sì" : @"no", _link ? @"a schermo" : @"NON a schermo");
    }
}
@end
