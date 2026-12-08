// similFranz Controller — «Come vedi l'RCP?». Portato da CtlCprPanel.kt (Android, pannello RCP 22/11).
// Il tocco su «Avvia la RCP» fa partire SUBITO la RCP e apre questo pannello con tutto «corretto» (di base l'RCP è fatta bene:
// l'istruttore cambia solo ciò che vede fare male). Con la RCP in corso lo stesso tasto riapre il pannello; si ferma solo con
// il grande «Interrompi RCP».
//  - a ogni avvio la qualità torna corretta con UN solo set_cpr_quality {rate_cpm 110, depth/recoil/hands ok}, mandato solo se
//    qualcosa nello stato era scorretto;
//  - frequenza: cursore 60–160/min (sull'iPad il cursore semplice, niente righello) inviato dopo 350 ms di quiete; invii al più
//    ogni 1,2 s. «Batti il tempo» (dal 05/12) è uno solo, nel metronomo (CtlMetronome, striscia in fondo al pannello);
//  - profondità / rilascio / mani: un set_cpr_quality con la sola voce cambiata; «Cambio operatore» = cpr_rescuer_change;
//  - «Torna al modello» (EtCO₂ impostata a mano) = rimandare le qualità vere di adesso;
//  - «VENTILAZIONI IN ARRESTO (EtCO₂)»: set_ventilation {etco2_cpr_display: auto | 30_2 | realistic | always};
//  - in sola osservazione il pannello si consulta, i controlli non mandano niente e mostrano l'avviso breve;
//  - se la RCP si ferma per altra via a pannello aperto, «Interrompi RCP» diventa «Riprendi la RCP».
// I valori mostrati vengono sempre dallo stato del monitor (un valore toccato qui si mostra per 2,5 s in attesa della conferma).
#import "CtlCprPanel.h"
#import "CtlModel.h"
#import "CtlUI.h"
#import "SFLog.h"
#import "CtlMetronome.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat PW = 640, PH = 676;      // 05/12: da y 12 a 688, sempre sopra il piè e la fascia di sola osservazione
static NSArray *VentModes(void) { return @[@"auto", @"30_2", @"realistic", @"always"]; }
static NSInteger cpI(id v, NSInteger d) { return [v isKindOfClass:[NSNumber class]] ? [v integerValue] : d; }
static double cpD(id v, double d) { return [v isKindOfClass:[NSNumber class]] ? [v doubleValue] : d; }
static BOOL cpB(id v) { return [v isKindOfClass:[NSNumber class]] && [v boolValue]; }
static NSString *cpRateCat(NSInteger cpm) { return cpm < 100 ? @"slow" : (cpm > 120 ? @"fast" : @"ok"); }
static NSString *cpRateName(NSInteger cpm) { NSString *c = cpRateCat(cpm); return [c isEqualToString:@"slow"] ? @"lenta" : ([c isEqualToString:@"fast"] ? @"veloce" : @"corretta"); }
static void After(double s, dispatch_block_t b) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), b); }

@implementation CtlCprPanel {
    CtlModel *_m; UIView *_card;
    UILabel *_sub, *_effect, *_manualText, *_hint, *_rateValue, *_fatText, *_msg;
    UIView *_manual, *_fatBar, *_fatFill;
    UISlider *_slider; CtlButton *_rMinus, *_rPlus, *_changeBtn, *_stopBtn;
    NSMutableArray<CtlButton *> *_ventBtns, *_depthBtns, *_recoilBtns, *_handsBtns;
    BOOL _downOutside;
    NSMutableDictionary<NSString *, NSArray *> *_local;      // chiave -> @[valore, istante]
    NSInteger _localRate; double _localRateAt;
    NSMutableArray<NSNumber *> *_taps;
    NSInteger _sliderSeq, _rateSent; double _rateSentAt; BOOL _ratePushWaiting;
    double _stopAt, _changeAt, _modelAt, _startedAt, _stoppedAt; NSMutableDictionary<NSString *, NSNumber *> *_qAt;
    NSString *_styleKey;
    CtlMetronome *_metro;                                    // metronomo per l'istruttore (CtlMetronome.m)
}

- (instancetype)initWithFrame:(CGRect)frame model:(CtlModel *)m {
    if ((self = [super initWithFrame:frame])) {
        _m = m;
        _ventBtns = [NSMutableArray array]; _depthBtns = [NSMutableArray array]; _recoilBtns = [NSMutableArray array]; _handsBtns = [NSMutableArray array];
        _local = [NSMutableDictionary dictionary]; _taps = [NSMutableArray array]; _qAt = [NSMutableDictionary dictionary];
        _localRate = 110; _localRateAt = -100; _rateSentAt = -100; _rateSent = -1;
        _stopAt = _changeAt = _modelAt = _startedAt = _stoppedAt = -100; _styleKey = @"";
        self.backgroundColor = CTL_SCRIM(0.45);
        CGFloat cx = MAX(8, MIN(frame.size.width - PW - 8, (frame.size.width - PW) / 2));
        _card = CtlCard(CGRectMake(cx, 12, PW, PH));
        _card.layer.borderWidth = CTL_T(1.5, 0); _card.layer.borderColor = [CTL_ORANGE colorWithAlphaComponent:0.55].CGColor;
        [self addSubview:_card];
        [self build];
    }
    return self;
}
- (BOOL)obs { return self.observing && self.observing(); }
- (void)blocked { if (_m.onBlocked) _m.onBlocked(); }
- (void)say:(NSString *)t { if (self.flash) self.flash(t); }

#pragma mark - Costruzione

- (void)section:(NSString *)t x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w { [_card addSubview:CtlLabel(CGRectMake(x, y, w, 16), t, 10.5, YES, CTL_INK2)]; }
- (CtlButton *)btn:(NSString *)t frame:(CGRect)f ident:(NSString *)ident action:(void (^)(void))a {
    CtlButton *b = [CtlButton buttonWithTitle:t style:CtlButtonQuiet color:nil frame:f target:nil action:nil];
    b.maxLines = 1; b.accessibilityIdentifier = ident; b.onTap = a; [_card addSubview:b]; return b;
}
- (void)build {
    CGFloat W = PW - 40, X = 20; __weak CtlCprPanel *me = self;
    [_card addSubview:CtlLabel(CGRectMake(X, 14, W - 140, 28), @"Come vedi l'RCP?", 22, YES, CTL_INK)];
    _sub = CtlLabel(CGRectMake(X, 42, W - 140, 18), @"Di base è corretta: cambia solo ciò che vedi fare male", 12.5, NO, CTL_INK2);
    _sub.adjustsFontSizeToFitWidth = YES; _sub.minimumScaleFactor = 0.8; [_card addSubview:_sub];
    CtlButton *close = [CtlButton buttonWithTitle:@"Chiudi" style:CtlButtonQuiet color:nil frame:CGRectMake(PW - 20 - 120, 16, 120, 40) target:self action:@selector(close)];
    close.accessibilityIdentifier = @"cpr.close"; [_card addSubview:close];

    // effetto atteso (riga in parole semplici) + EtCO2 impostata a mano
    UIView *eb = [[UIView alloc] initWithFrame:CGRectMake(X, 66, W, 48)]; eb.backgroundColor = CTL_CARD2; eb.layer.cornerRadius = 9; [_card addSubview:eb];
    _effect = CtlLabel(CGRectMake(12, 2, W - 24, 44), @"", 14, YES, CTL_INK); _effect.numberOfLines = 2;
    _effect.adjustsFontSizeToFitWidth = YES; _effect.minimumScaleFactor = 0.8; [eb addSubview:_effect];
    _hint = CtlLabel(CGRectMake(X + 4, 118, W - 8, 32), @"Stima a regime: sul monitor si vede in 20–30 s. L'EtCO₂ compare solo con le ventilazioni.", 12, NO, CTL_INK3);
    _hint.numberOfLines = 2; _hint.adjustsFontSizeToFitWidth = YES; _hint.minimumScaleFactor = 0.8; [_card addSubview:_hint];
    _manual = [[UIView alloc] initWithFrame:CGRectMake(X, 118, W, 36)]; _manual.backgroundColor = CTL_WARN_BG; _manual.layer.cornerRadius = 9;
    _manual.layer.borderWidth = 1; _manual.layer.borderColor = [CTL_YELLOW colorWithAlphaComponent:0.7].CGColor; [_card addSubview:_manual];
    _manualText = CtlLabel(CGRectMake(12, 0, W - 24 - 180, 36), @"", 13, YES, CTL_WARN_INK); _manualText.adjustsFontSizeToFitWidth = YES; _manualText.minimumScaleFactor = 0.75;
    [_manual addSubview:_manualText];
    CtlButton *back = [CtlButton buttonWithTitle:@"Torna al modello" style:CtlButtonFilled color:CTL_YELLOW frame:CGRectMake(W - 6 - 170, 2, 170, 32) target:self action:@selector(backToModel)];
    back.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; back.maxLines = 1;
    back.accessibilityIdentifier = @"cpr.model"; [_manual addSubview:back];

    // chi ventila durante l'arresto (decide quando compare l'EtCO2)
    [self section:@"VENTILAZIONI IN ARRESTO (EtCO₂)" x:X y:156 w:W];
    CGFloat vw = (W - 3 * 8) / 4;
    NSArray *vt = @[@"Automatiche", @"30:2", @"A mano", @"Sempre visibile"];
    for (NSUInteger i = 0; i < 4; i++) {
        NSString *mode = VentModes()[i];
        [_ventBtns addObject:[self btn:vt[i] frame:CGRectMake(X + i * (vw + 8), 174, vw, 44) ident:[NSString stringWithFormat:@"cpr.vent.%lu", (unsigned long)i] action:^{ [me ventMode:mode]; }]];
    }

    // frequenza: cursore a tutta larghezza (05/12: «Batti il tempo» è uno solo, nel metronomo: striscia in fondo)
    CGFloat y0 = 226, SW = W;
    [self section:@"FREQUENZA" x:X y:y0 w:SW];
    _rateValue = CtlLabel(CGRectMake(X, y0 + 16, SW, 30), @"", 22, YES, CTL_INK); _rateValue.font = CtlDigits(22, YES); [_card addSubview:_rateValue];
    _rMinus = [self btn:@"−" frame:CGRectMake(X, y0 + 48, 60, 48) ident:@"cpr.rate.meno" action:^{ [me bumpRate:-5]; }]; _rMinus.titleLabel.font = [UIFont systemFontOfSize:CtlFS(28)];
    _rPlus = [self btn:@"+" frame:CGRectMake(X + SW - 60, y0 + 48, 60, 48) ident:@"cpr.rate.piu" action:^{ [me bumpRate:5]; }]; _rPlus.titleLabel.font = [UIFont systemFontOfSize:CtlFS(28)];
    _slider = [[UISlider alloc] initWithFrame:CGRectMake(X + 72, y0 + 54, SW - 144, 36)];
    _slider.minimumValue = 60; _slider.maximumValue = 160; _slider.minimumTrackTintColor = CTL_GREEN; _slider.maximumTrackTintColor = CTL_TRACK;
    _slider.accessibilityIdentifier = @"cpr.rate";
    [_slider addTarget:self action:@selector(slid) forControlEvents:UIControlEventValueChanged];
    [_slider addTarget:self action:@selector(slideEnd) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [_card addSubview:_slider];

    // profondità
    CGFloat y = y0 + 102;
    [self section:@"PROFONDITÀ" x:X y:y w:W];
    CGFloat dw = (W - 16) / 3;
    NSArray *dt = @[@"Superficiale", @"Corretta", @"Troppo profonda"], *dv = @[@"shallow", @"ok", @"deep"];
    for (NSUInteger i = 0; i < 3; i++) { NSString *v = dv[i]; [_depthBtns addObject:[self btn:dt[i] frame:CGRectMake(X + i * (dw + 8), y + 18, dw, 46) ident:[NSString stringWithFormat:@"cpr.depth.%lu", (unsigned long)i] action:^{ [me quality:@"depth" value:v]; }]]; }
    // rilascio e mani, affiancati
    y += 72;
    CGFloat hw = (W - 16) / 2, bw = (hw - 8) / 2;
    [self section:@"RILASCIO DEL TORACE" x:X y:y w:hw]; [self section:@"POSIZIONE DELLE MANI" x:X + hw + 16 y:y w:hw];
    NSArray *rt = @[@"Completo", @"Incompleto"], *rv = @[@"ok", @"incomplete"], *ht = @[@"Corrette", @"Scorrette"], *hv = @[@"ok", @"wrong"];
    for (NSUInteger i = 0; i < 2; i++) {
        NSString *v = rv[i], *w = hv[i];
        [_recoilBtns addObject:[self btn:rt[i] frame:CGRectMake(X + i * (bw + 8), y + 18, bw, 46) ident:[NSString stringWithFormat:@"cpr.recoil.%lu", (unsigned long)i] action:^{ [me quality:@"recoil" value:v]; }]];
        [_handsBtns addObject:[self btn:ht[i] frame:CGRectMake(X + hw + 16 + i * (bw + 8), y + 18, bw, 46) ident:[NSString stringWithFormat:@"cpr.hands.%lu", (unsigned long)i] action:^{ [me quality:@"hands" value:w]; }]];
    }
    // stanchezza e cambio dell'operatore
    y += 72;
    [self section:@"STANCHEZZA DI CHI COMPRIME" x:X y:y w:W - 220];
    _fatBar = [[UIView alloc] initWithFrame:CGRectMake(X, y + 22, W - 220, 12)]; _fatBar.backgroundColor = CTL_CARD2; _fatBar.layer.cornerRadius = 6; _fatBar.clipsToBounds = YES; [_card addSubview:_fatBar];
    _fatFill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 12)]; _fatFill.backgroundColor = CTL_GREEN; [_fatBar addSubview:_fatFill];
    _fatText = CtlLabel(CGRectMake(X, y + 38, W - 220, 18), @"", 12.5, NO, CTL_INK2); _fatText.adjustsFontSizeToFitWidth = YES; _fatText.minimumScaleFactor = 0.8; [_card addSubview:_fatText];
    _changeBtn = [self btn:@"Cambio operatore" frame:CGRectMake(X + W - 204, y + 8, 204, 48) ident:@"cpr.change" action:^{ [me rescuerChange]; }];
    _changeBtn.layer.borderWidth = 1.5;
    // avviso breve (lo stesso della regia, che qui sotto è coperta) e il grande tasto rosso
    y += 58;
    _msg = CtlLabel(CGRectMake(X, y, W, 20), @"", 13, NO, CTL_INK2); _msg.adjustsFontSizeToFitWidth = YES; _msg.minimumScaleFactor = 0.75; [_card addSubview:_msg];
    // metronomo dell'istruttore (solo con la RCP in corso)
    _metro = [[CtlMetronome alloc] initWithModel:_m width:W];
    _metro.observing = ^BOOL { return [me obs]; }; _metro.cprActive = ^BOOL { return [me cprActive]; };
    _metro.strip.frame = CGRectMake(X, y + 22, W, 48); [_card addSubview:_metro.strip];
    _stopBtn = [CtlButton buttonWithTitle:@"Interrompi RCP" style:CtlButtonFilled color:CTL_RED frame:CGRectMake(X, PH - 16 - 56, W, 56) target:self action:@selector(stopOrResume)];
    _stopBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(22)]; _stopBtn.maxLines = 1; _stopBtn.accessibilityIdentifier = @"cpr.stop"; [_card addSubview:_stopBtn];
}

#pragma mark - Apertura e chiusura (toccare fuori chiude)

- (BOOL)isOpen { return !self.hidden && self.superview != nil; }
- (void)openIn:(UIView *)host {
    if (self.superview != host) { [self removeFromSuperview]; [host addSubview:self]; }
    self.hidden = NO; [host bringSubviewToFront:self]; _styleKey = @""; _msg.text = @""; [self refresh];
}
- (void)close { if (self.hidden) return; self.hidden = YES; [_taps removeAllObjects]; [_metro update:NO]; if (self.onClose) self.onClose(); }
- (void)debugMetro:(NSDictionary *)q { [_metro debug:q]; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { _downOutside = !CGRectContainsPoint(_card.frame, [touches.anyObject locationInView:self]); }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { if (_downOutside && !CGRectContainsPoint(_card.frame, [touches.anyObject locationInView:self])) [self close]; _downOutside = NO; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { _downOutside = NO; }
- (void)setMsg:(NSString *)t color:(UIColor *)c { if (!self.hidden) { _msg.text = t ?: @""; _msg.textColor = c ?: CTL_INK2; } }

#pragma mark - Avvio (lo chiama anche la regia dal tasto «Avvia la RCP»)

- (NSDictionary *)st { return _m.state ?: @{}; }
static BOOL NotOk(id v) { return v && ![v isEqual:@"ok"]; }
// RCP in corso secondo il monitor (subito dopo un nostro avvio o stop: quello che abbiamo chiesto, per 2,5 s)
- (BOOL)cprActive {
    double now = CACurrentMediaTime();
    if (now - _startedAt < 2.5 && _startedAt > _stoppedAt) return YES;
    if (now - _stoppedAt < 2.5 && _stoppedAt > _startedAt) return NO;
    return cpB(self.st[@"cpr_active"]);
}
- (void)startCpr {
    if ([self obs]) { [self blocked]; return; }
    NSDictionary *s = self.st;
    [_m command:@"set_cpr" value:@YES];
    _startedAt = CACurrentMediaTime();
    // di base l'RCP è fatta bene: se nello stato è rimasto qualcosa di scorretto, UN solo comando rimette tutto a posto
    BOOL wrong = NotOk(s[@"cpr_rate_quality"]) || NotOk(s[@"cpr_depth_quality"]) || NotOk(s[@"cpr_recoil_quality"]) || NotOk(s[@"cpr_hands_quality"]);
    if (wrong) {
        [_m command:@"set_cpr_quality" value:@{@"rate_cpm": @110, @"depth": @"ok", @"recoil": @"ok", @"hands": @"ok"}];
        double t = CACurrentMediaTime();
        _local[@"depth"] = @[@"ok", @(t)]; _local[@"recoil"] = @[@"ok", @(t)]; _local[@"hands"] = @[@"ok", @(t)];
        _localRate = 110; _localRateAt = t; _rateSent = 110; _rateSentAt = t;
    }
    [self refresh];
}
- (void)stopOrResume {
    double now = CACurrentMediaTime();
    if (now - _stopAt < 0.9) return;                       // un tocco doppio = un comando solo
    _stopAt = now;
    if (![self cprActive]) { [self startCpr]; [self say:@"RCP ripresa: qualità corretta"]; return; }
    if ([self obs]) { [self blocked]; return; }
    [_m command:@"set_cpr" value:@NO];
    _stoppedAt = now; [self say:@"RCP interrotta"];
    _stopBtn.enabled = NO; [self refresh];
    // il pannello si chiude poco dopo: il secondo tocco di un doppio tocco cade ancora sul tasto spento, non sulla regia
    After(0.45, ^{ self->_stopBtn.enabled = YES; [self close]; });
}

#pragma mark - Frequenza

- (NSInteger)shownRate {
    double now = CACurrentMediaTime();
    return (now - _localRateAt < 2.5 || _slider.tracking) ? _localRate : cpI(self.st[@"cpr_rate_cpm"], 110);
}
- (void)slid { [self sliderMoved:_slider.value final:NO]; }
- (void)slideEnd { [self sliderMoved:_slider.value final:YES]; }
- (void)bumpRate:(NSInteger)d { [self sliderMoved:MAX(60, MIN(160, [self shownRate] + d)) final:YES]; }
- (void)sliderMoved:(double)v final:(BOOL)final {
    if ([self obs]) { if (final) { [self blocked]; After(0.05, ^{ self->_slider.value = MAX(60, MIN(160, cpI(self.st[@"cpr_rate_cpm"], 110))); }); } return; }
    _localRate = lround(v); _localRateAt = CACurrentMediaTime(); [_taps removeAllObjects];
    NSInteger seq = ++_sliderSeq;
    After(0.35, ^{ if (seq == self->_sliderSeq && !self->_slider.tracking) [self pushRate]; else if (seq == self->_sliderSeq) [self waitRelease:seq]; });
    [self refreshRate];
}
- (void)waitRelease:(NSInteger)seq { After(0.15, ^{ if (seq != self->_sliderSeq) return; if (self->_slider.tracking) [self waitRelease:seq]; else [self pushRate]; }); }
// manda la frequenza voluta: al più ogni 1,2 s e solo se diversa da quella vera (o dall'ultima mandata)
- (void)pushRate {
    NSInteger v = _localRate;
    double now = CACurrentMediaTime();
    NSInteger truth = cpI(self.st[@"cpr_rate_cpm"], 110);
    if (v == truth && (_rateSent == v || now - _rateSentAt > 3)) return;
    if (v == _rateSent && now - _rateSentAt < 3) return;
    double wait = _rateSentAt + 1.2 - now;
    if (wait > 0) { if (!_ratePushWaiting) { _ratePushWaiting = YES; After(wait + 0.02, ^{ self->_ratePushWaiting = NO; [self pushRate]; }); } return; }
    [_m command:@"set_cpr_quality" value:@{@"rate_cpm": @(v)}];
    SFLog(@"RCP: frequenza %ld/min inviata (%@)", (long)v, _taps.count >= 5 ? @"batti il tempo" : @"cursore");
    _rateSent = v; _rateSentAt = now;
}

#pragma mark - Qualità, cambio operatore, modello

- (BOOL)debounce:(NSString *)key sec:(double)s { double now = CACurrentMediaTime(); if (now - (_qAt[key] ? _qAt[key].doubleValue : -100) < s) return YES; _qAt[key] = @(now); return NO; }
- (void)quality:(NSString *)key value:(NSString *)v {
    if ([self debounce:key sec:0.5]) return;
    if ([self obs]) { [self blocked]; return; }
    if ([[self shownQ:key] isEqualToString:v]) return;
    [_m command:@"set_cpr_quality" value:@{key: v}];
    _local[key] = @[v, @(CACurrentMediaTime())]; _styleKey = @""; [self refresh];
}
- (id)localFresh:(NSString *)key { NSArray *l = _local[key]; return (l && CACurrentMediaTime() - [l[1] doubleValue] < 2.5) ? l[0] : nil; }
- (NSString *)shownQ:(NSString *)key {
    NSString *l = [self localFresh:key]; if (l) return l;
    return CtlStr(self.st[[NSString stringWithFormat:@"cpr_%@_quality", key]]) ?: @"ok";
}
- (void)rescuerChange {
    double now = CACurrentMediaTime();
    if (now - _changeAt < 1.0) return;
    _changeAt = now;
    if ([self obs]) { [self blocked]; return; }
    [_m command:@"cpr_rescuer_change" value:nil];
    _local[@"fatigue"] = @[@0, @(now)]; [self say:@"Cambio dell'operatore: la stanchezza riparte da zero"]; [self refresh];
}
- (void)ventMode:(NSString *)v {
    if ([self debounce:@"vent" sec:0.5]) return;
    if ([self obs]) { [self blocked]; return; }
    if ([[self shownVent] isEqualToString:v]) return;
    [_m command:@"set_ventilation" value:@{@"etco2_cpr_display": v}];
    _local[@"vent"] = @[v, @(CACurrentMediaTime())]; [self say:[self ventHint:v]]; [self refresh];
}
- (NSString *)shownVent {
    NSString *l = [self localFresh:@"vent"]; if (l) return l;
    return CtlStr(CtlDict(self.st[@"ventilation"])[@"etco2_cpr_display"]) ?: @"auto";
}
- (NSString *)ventHint:(NSString *)v {
    if ([v isEqualToString:@"30_2"]) return @"Il monitor mostra 2 espirazioni ogni 30 compressioni, anche con la via aerea avanzata.";
    if ([v isEqualToString:@"realistic"]) return @"L'EtCO₂ compare solo quando premi «Ventila» (o col ventilatore/pallone automatico).";
    if ([v isEqualToString:@"always"]) return @"EtCO₂ sempre a schermo in arresto; un valore impostato a mano resta fisso.";
    return @"Il monitor ventila da solo con l'RCP: 30:2 con la maschera, 10/min con la via aerea avanzata.";
}
- (void)backToModel {
    double now = CACurrentMediaTime();
    if (now - _modelAt < 1.0) return;
    _modelAt = now;
    if ([self obs]) { [self blocked]; return; }
    NSDictionary *s = self.st;
    // nel cuore è set_cpr_quality che rimette l'EtCO2 al modello: si rimandano le qualità VERE di adesso (niente cambia)
    [_m command:@"set_cpr_quality" value:@{@"rate_cpm": @(cpI(s[@"cpr_rate_cpm"], 110)), @"depth": CtlStr(s[@"cpr_depth_quality"]) ?: @"ok",
                                           @"recoil": CtlStr(s[@"cpr_recoil_quality"]) ?: @"ok", @"hands": CtlStr(s[@"cpr_hands_quality"]) ?: @"ok"}];
    _local[@"model"] = @[@YES, @(now)]; [self say:@"EtCO₂: di nuovo il modello (segue la qualità della RCP)"]; [self refresh];
}

#pragma mark - Aggiornamento (a ogni stato del monitor)

- (void)paint:(CtlButton *)b on:(BOOL)on good:(BOOL)good {
    UIColor *c = good ? CTL_GREEN : CTL_ORANGE;
    [b setStyle:on ? CtlButtonChosen : CtlButtonQuiet color:c];
    [b setTitleColor:on ? CTL_ON_GREEN : CTL_INK forState:UIControlStateNormal];
    b.layer.borderWidth = CtlLight ? (on ? 1.5 : 0) : (on ? 0 : 1.5);
    b.layer.borderColor = [c colorWithAlphaComponent:on ? 0.8 : 0.45].CGColor;
}
- (void)refreshRate {
    NSInteger r = [self shownRate];
    _rateValue.text = [NSString stringWithFormat:@"%ld/min · %@", (long)r, cpRateName(r)];
    _rateValue.textColor = [cpRateCat(r) isEqualToString:@"ok"] ? CTL_GREEN : CTL_ORANGE;
    if (!_slider.tracking) _slider.value = MAX(60, MIN(160, r));
    BOOL lock = [self obs];
    for (CtlButton *b in @[_rMinus, _rPlus]) { if (lock) [b setTag:nil fill:CTL_AMBER icon:@"lock"]; else [b setTag:nil fill:nil icon:nil]; }
}
- (void)refresh {
    if (self.hidden) return;
    NSDictionary *s = self.st;
    BOOL obs = [self obs];
    _sub.text = obs ? [NSString stringWithFormat:@"Solo osservazione: comanda %@ · i comandi da qui non partono", self.obsWho ? self.obsWho() : @"un altro"] : @"Di base è corretta: cambia solo ciò che vedi fare male";
    _sub.textColor = obs ? CTL_ORANGE : CTL_INK2;
    [self refreshRate];
    NSString *d = [self shownQ:@"depth"], *rc = [self shownQ:@"recoil"], *h = [self shownQ:@"hands"];
    NSArray *dv = @[@"shallow", @"ok", @"deep"];
    for (NSUInteger i = 0; i < _depthBtns.count; i++) [self paint:_depthBtns[i] on:[dv[i] isEqualToString:d] good:i == 1];
    NSString *vm = [self shownVent];
    for (NSUInteger i = 0; i < _ventBtns.count; i++) [self paint:_ventBtns[i] on:[VentModes()[i] isEqualToString:vm] good:i == 0];
    _hint.text = [@"Stima a regime (sul monitor in 20–30 s). " stringByAppendingString:[self ventHint:vm]];
    NSArray *rv = @[@"ok", @"incomplete"], *hv = @[@"ok", @"wrong"];
    for (NSUInteger i = 0; i < 2; i++) { [self paint:_recoilBtns[i] on:[rv[i] isEqualToString:rc] good:i == 0]; [self paint:_handsBtns[i] on:[hv[i] isEqualToString:h] good:i == 0]; }
    // stanchezza (cpr_fatigue 0..1, piena a 2 min di compressioni): al 100 % «Cambio consigliato»
    double fat = [self localFresh:@"fatigue"] ? 0 : MAX(0, MIN(1, cpD(s[@"cpr_fatigue"], 0)));
    _fatFill.frame = CGRectMake(0, 0, _fatBar.bounds.size.width * fat, 12);
    _fatFill.backgroundColor = fat > 0.8 ? CTL_ORANGE : (fat > 0.5 ? CTL_YELLOW : CTL_GREEN);
    BOOL adv = fat >= 0.99;
    _fatText.text = adv ? [NSString stringWithFormat:@"%ld%% · Cambio consigliato (ogni 2 minuti)", lround(fat * 100)] : [NSString stringWithFormat:@"%ld%% · si cambia ogni 2 minuti", lround(fat * 100)];
    _fatText.textColor = adv ? CTL_ORANGE : CTL_INK2; _fatText.font = adv ? [UIFont boldSystemFontOfSize:CtlFS(12.5)] : [UIFont systemFontOfSize:CtlFS(12.5)];
    [_changeBtn setStyle:adv ? CtlButtonFilled : CtlButtonQuiet color:CTL_ORANGE];
    [_changeBtn setTitleColor:adv ? CTL_ON_ORANGE : CTL_INK forState:UIControlStateNormal];
    _changeBtn.layer.borderWidth = adv || CtlLight ? 0 : 1.5; _changeBtn.layer.borderColor = [CTL_ORANGE colorWithAlphaComponent:0.6].CGColor;
    for (CtlButton *b in [[[_depthBtns arrayByAddingObjectsFromArray:_recoilBtns] arrayByAddingObjectsFromArray:_handsBtns] arrayByAddingObjectsFromArray:[_ventBtns arrayByAddingObjectsFromArray:@[_changeBtn]]]) {
        if (obs) [b setTag:nil fill:CTL_AMBER icon:@"lock"]; else [b setTag:nil fill:nil icon:nil];
    }
    // effetto atteso e EtCO2 a mano
    BOOL active = [self cprActive];
    _effect.text = [self expected:s active:active rate:[self shownRate] depth:d recoil:rc hands:h fat:fat];
    BOOL manualOn = [s[@"etco2_cpr_mode"] isEqual:@"instructor"] && ![self localFresh:@"model"];
    _manual.hidden = !manualOn; _hint.hidden = manualOn;
    if (manualOn) _manualText.text = [vm isEqualToString:@"always"] ? [NSString stringWithFormat:@"EtCO₂ impostata a mano (%ld mmHg): resta fissa", (long)cpI(s[@"etco2_mmhg"], 0)]
                                                                     : [NSString stringWithFormat:@"EtCO₂ a mano (%ld mmHg): col massaggio buono sale un po', fatto male scende", (long)cpI(s[@"etco2_mmhg"], 0)];
    // il grande tasto in fondo: rosso «Interrompi RCP»; se la RCP si è fermata per altra via, verde «Riprendi la RCP»
    NSString *key = active ? @"stop" : @"go";
    if (![key isEqualToString:_styleKey]) {
        _styleKey = key;
        if (active) { [_stopBtn setStyle:CtlButtonFilled color:CTL_RED]; [_stopBtn setTitleColor:CTL_ON_DARK forState:UIControlStateNormal]; [_stopBtn setTitle:@"Interrompi RCP" forState:UIControlStateNormal]; }
        else { [_stopBtn setStyle:CtlButtonFilled color:CTL_GREEN]; [_stopBtn setTitleColor:CTL_ON_GREEN forState:UIControlStateNormal]; [_stopBtn setTitle:@"Riprendi la RCP" forState:UIControlStateNormal]; }
    }
    [_metro update:YES];
}

// Riga di effetto atteso: stessi fattori del modello del cuore, con la stanchezza vera ma senza adrenalina e iperventilazione:
// è una stima a regime (si vede in ~20–30 s).
static double RF(NSInteger rate, double lo, double hi, double min) { double r = rate; double f = r < 100 ? 1.0 - lo * (100 - r) : (r > 120 ? 1.0 - hi * (r - 120) : 1.0); return MAX(min, f); }
- (NSString *)expected:(NSDictionary *)s active:(BOOL)active rate:(NSInteger)rate depth:(NSString *)d recoil:(NSString *)rc hands:(NSString *)h fat:(double)fat {
    if (cpB(s[@"pulse_present"])) return @"Il paziente ha polso: le compressioni non cambiano EtCO₂ e pressione (la RCP serve in arresto).";
    if (!active) return @"RCP ferma: ogni ventilazione abbassa l'EtCO₂ (~10% ad atto), l'arteriosa resta piatta (~15 mmHg).";
    double ff = 1.0 - 0.20 * fat;
    BOOL sh = [d isEqualToString:@"shallow"], dp = [d isEqualToString:@"deep"], wrongH = [h isEqualToString:@"wrong"], inc = [rc isEqualToString:@"incomplete"];
    double co2 = MAX(3.0, 19.0 * (sh ? 0.55 : (dp ? 0.92 : 1.0)) * RF(rate, 0.0233, 0.009, 0.30) * (wrongH ? 0.75 : 1.0) * (inc ? 0.85 : 1.0) * ff);
    double peak = 80.0 * (sh ? 0.56 : (dp ? 1.15 : 1.0)) * RF(rate, 0.004, 0.0075, 0.55) * (wrongH ? 0.78 : 1.0) * (inc ? 0.88 : 1.0) * ff;
    double dia = 28.0 * (sh ? 0.60 : (dp ? 1.04 : 1.0)) * RF(rate, 0.0187, 0.005, 0.40) * (wrongH ? 0.82 : 1.0) * ff;
    if (inc) dia += 4.0;
    dia = MAX(17.0, dia);
    BOOL autoP = ![s[@"auto_physiology"] isEqual:@NO];
    NSString *co2t = !autoP ? [NSString stringWithFormat:@"EtCO₂ come impostata (%ld)", (long)cpI(s[@"etco2_mmhg"], 0)]
                   : ([s[@"etco2_cpr_mode"] isEqual:@"instructor"] ? [NSString stringWithFormat:@"EtCO₂ a mano (%ld)", (long)cpI(s[@"etco2_mmhg"], 0)] : [NSString stringWithFormat:@"EtCO₂ ~%ld", lround(co2)]);
    BOOL good = co2 >= 15 && dia >= 25;
    return [NSString stringWithFormat:@"%@: %@, arteriosa ~%ld/%ld%@.", good ? @"RCP efficace" : @"RCP poco efficace", co2t, lround(peak), lround(dia), dia < 25 ? @" · diastolica sotto 25" : @""];
}
- (void)retire { [_metro retire]; }
@end
