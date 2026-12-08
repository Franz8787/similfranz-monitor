// similFranz Controller — pannello «Funzioni avanzate» della regia. Portato da CtlMancanti.kt (Android, funzioni mancanti 22/11).
// Stesse funzioni della web regia, tutte facoltative: di serie il monitor si comporta come prima. Quattro schede in un pannello
// sopra la regia (come «Come vedi l'RCP?», CtlCprPanel):
//  - Trend: storia dei parametri a schermo del monitor (GET /api/v1/trend), grafico + tabella, passo 1/5/15 min;
//  - Linee e ventilazione: linea arteriosa (smorzamento, livello, occlusione, zero obbligatorio, Zero, lavaggio), PVC con i
//    preset e la forma, temperatura centrale (T2), ventilazione (spontaneo / ventilatore / pallone, FR, volume, scollegato,
//    via aerea avanzata, frequenza in RCP), PPV;
//  - Allarmi: profili (di serie, ICU shock, post-ROSC), limiti separati ART/NIBP, PAM, SpO₂ alta, temperatura (0 = spento),
//    ritardi per parametro, riga d'aiuto per la RCP con «Silenzia 2 min»;
//  - Distrattori ed esami: elettrodo singolo, disturbo, inversione braccia, NIBP tempo superato, contatto piastre non ottimale,
//    tecnici risolvibili dai partecipanti, esami/bilancio nel registro (set_labs).
// Regole della regia: in sola osservazione si consulta e basta (avviso breve m.onBlocked), i valori mostrati vengono dallo
// stato del monitor (un valore toccato si mostra 2,5 s in attesa della conferma), scelte = tasti con «●» pieni.
#import "CtlMancanti.h"
#import "CtlModel.h"
#import "CtlUI.h"
#import <QuartzCore/QuartzCore.h>

static NSInteger fxI(id v, NSInteger d) { return [v isKindOfClass:[NSNumber class]] ? [v integerValue] : d; }
static NSNumber *fxD(id v) { return [v isKindOfClass:[NSNumber class]] ? v : nil; }
static BOOL fxB(id v) { return [v isKindOfClass:[NSNumber class]] && [v boolValue]; }
static NSDictionary *fxM(id v) { return CtlDict(v) ?: @{}; }
// numeri all'italiana (virgola decimale)
static NSString *fxF(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);
static NSString *fxF(NSString *fmt, ...) {
    va_list a; va_start(a, fmt); NSString *s = [[NSString alloc] initWithFormat:fmt arguments:a]; va_end(a);
    return [s stringByReplacingOccurrencesOfString:@"." withString:@","];
}

typedef NSInteger (^FxGet)(void);
typedef BOOL (^FxSet)(NSInteger i);
typedef NSNumber *(^FxGetN)(void);
typedef NSString *(^FxShow)(NSInteger n);

static const CGFloat PW = 820, PH = 676;

@implementation CtlFxPanel {
    CtlModel *_m; UIView *_card; UILabel *_sub, *_msg; CtlScrollView *_body;
    NSMutableArray<CtlButton *> *_tabs; NSInteger _tab;
    NSMutableArray<dispatch_block_t> *_updaters;
    NSMutableDictionary<NSString *, NSNumber *> *_touchedAt; NSMutableDictionary<NSString *, id> *_local;
    BOOL _downOutside;
    // trend
    NSInteger _trendStep; double _trendAt;
    CtlTrendGraph *_graph; NSMutableArray<UILabel *> *_colLabels; CtlScrollView *_tableScroll;
    NSArray<NSDictionary *> *_trendRows;
    // esami (valori locali da registrare)
    NSMutableDictionary<NSString *, NSNumber *> *_labVals; NSMutableOrderedSet<NSString *> *_labSent;
}

- (instancetype)initWithFrame:(CGRect)frame model:(CtlModel *)m {
    if ((self = [super initWithFrame:frame])) {
        _m = m; _tabs = [NSMutableArray array]; _updaters = [NSMutableArray array];
        _touchedAt = [NSMutableDictionary dictionary]; _local = [NSMutableDictionary dictionary];
        _trendStep = 60; _trendAt = -100; _colLabels = [NSMutableArray array]; _trendRows = @[];
        _labVals = [NSMutableDictionary dictionary]; _labSent = [NSMutableOrderedSet orderedSet];
        self.backgroundColor = CTL_SCRIM(0.45);
        _card = CtlCard(CGRectMake(MAX(8, (frame.size.width - PW) / 2), 12, PW, PH));      // 05/12: da y 12 a 688, sopra la fascia di sola osservazione (696)
        _card.layer.borderWidth = CTL_T(1.5, 0); _card.layer.borderColor = [CTL_TINT colorWithAlphaComponent:0.55].CGColor;
        [self addSubview:_card];
        [_card addSubview:CtlLabel(CGRectMake(20, 14, PW - 180, 28), @"Funzioni avanzate", 22, YES, CTL_INK)];
        _sub = CtlLabel(CGRectMake(20, 42, PW - 180, 18), @"", 12.5, NO, CTL_INK2); _sub.adjustsFontSizeToFitWidth = YES; _sub.minimumScaleFactor = 0.8; [_card addSubview:_sub];
        CtlButton *close = [CtlButton buttonWithTitle:@"Chiudi" style:CtlButtonQuiet color:nil frame:CGRectMake(PW - 20 - 120, 16, 120, 40) target:self action:@selector(close)];
        close.accessibilityIdentifier = @"fx.close"; [_card addSubview:close];
        NSArray *names = @[@"Trend", @"Linee e ventilazione", @"Allarmi", @"Distrattori ed esami"];
        CGFloat tw = (PW - 40 - 3 * 8) / 4; __weak CtlFxPanel *me = self;
        for (NSUInteger i = 0; i < names.count; i++) {
            CtlButton *b = [CtlButton buttonWithTitle:names[i] style:CtlButtonQuiet color:nil frame:CGRectMake(20 + i * (tw + 8), 68, tw, 44) target:nil action:nil];
            b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; b.maxLines = 1; b.accessibilityIdentifier = [NSString stringWithFormat:@"fx.tab.%lu", (unsigned long)i];
            b.onTap = ^{ [me selectTab:i]; };
            [_tabs addObject:b]; [_card addSubview:b];
        }
        _msg = CtlLabel(CGRectMake(20, PH - 30, PW - 40, 20), @"", 12.5, NO, CTL_INK2); _msg.adjustsFontSizeToFitWidth = YES; _msg.minimumScaleFactor = 0.75; [_card addSubview:_msg];
        _body = [[CtlScrollView alloc] initWithFrame:CGRectMake(20, 122, PW - 40, PH - 122 - 36)]; _body.indicatorStyle = CTL_SCROLL_IND; [_card addSubview:_body];
    }
    return self;
}

#pragma mark - Apertura

- (BOOL)isOpen { return !self.hidden && self.superview != nil; }
- (void)openIn:(UIView *)host tab:(NSInteger)t {
    if (self.superview != host) { [self removeFromSuperview]; [host addSubview:self]; }
    self.hidden = NO; [host bringSubviewToFront:self]; [self selectTab:t < 0 ? _tab : t];
}
- (void)close { self.hidden = YES; }
// verifica dal Mac: fxpanel?tab=N&y=Y scorre la scheda
- (void)scrollTo:(CGFloat)y { [_body setContentOffset:CGPointMake(0, MAX(0, MIN(y, _body.contentSize.height - _body.bounds.size.height))) animated:NO]; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { _downOutside = !CGRectContainsPoint(_card.frame, [touches.anyObject locationInView:self]); }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { if (_downOutside && !CGRectContainsPoint(_card.frame, [touches.anyObject locationInView:self])) [self close]; _downOutside = NO; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { _downOutside = NO; }
- (void)setMsg:(NSString *)t color:(UIColor *)c { if (!self.hidden) { _msg.text = t ?: @""; _msg.textColor = c ?: CTL_INK2; } }

- (NSDictionary *)st { return _m.state ?: @{}; }
- (BOOL)obs { return self.observing && self.observing(); }
- (BOOL)send:(NSString *)name value:(id)value ok:(NSString *)ok {
    if ([self obs]) { if (_m.onBlocked) _m.onBlocked(); return NO; }
    __weak CtlFxPanel *me = self;
    [_m command:name value:value done:^(BOOL good, NSString *e) {
        CtlFxPanel *s = me; if (!s) return;
        s->_msg.text = good ? [@"✓ " stringByAppendingString:ok ?: @"Eseguito dal monitor"] : [@"✕ Non eseguito: " stringByAppendingString:e ?: @"il monitor non risponde"];
        s->_msg.textColor = good ? CTL_GREEN : CTL_RED;
    }];
    return YES;
}
- (BOOL)send:(NSString *)name value:(id)value { return [self send:name value:value ok:nil]; }
- (BOOL)justTouched:(NSString *)k { NSNumber *t = _touchedAt[k]; return CACurrentMediaTime() - (t ? t.doubleValue : -100) < 2.5; }
- (void)touch:(NSString *)k value:(id)v { _touchedAt[k] = @(CACurrentMediaTime()); if (v) _local[k] = v; else [_local removeObjectForKey:k]; }
- (void)runUpdaters { for (dispatch_block_t u in [_updaters copy]) u(); }

- (void)selectTab:(NSInteger)i {
    _tab = MAX(0, MIN(3, i));
    for (NSUInteger k = 0; k < _tabs.count; k++) [_tabs[k] setStyle:(NSInteger)k == _tab ? CtlButtonChosen : CtlButtonQuiet color:CTL_TINT];
    for (UIView *v in [_body.subviews copy]) if (![v isKindOfClass:[UIImageView class]]) [v removeFromSuperview];   // gli indicatori di scorrimento restano
    [_updaters removeAllObjects]; _graph = nil; [_colLabels removeAllObjects]; _tableScroll = nil;
    CGFloat W = _body.bounds.size.width;
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 10)]; [_body addSubview:v];
    CGFloat h = _tab == 0 ? [self buildTrend:v] : (_tab == 1 ? [self buildLines:v] : (_tab == 2 ? [self buildAlarms:v] : [self buildDistractors:v]));
    v.frame = CGRectMake(0, 0, W, h + 8); _body.contentSize = CGSizeMake(W, h + 8); [_body setContentOffset:CGPointZero animated:NO];
    [self refresh];
}
- (void)refresh {
    if (self.hidden) return;
    BOOL o = [self obs];
    NSString *stx = o ? [NSString stringWithFormat:@"Solo osservazione: comanda %@. Qui consulti; per regolare tocca «Prendi il comando».", self.obsWho ? self.obsWho() : @""]
                      : @"Tutte facoltative: di serie il monitor si comporta come prima";
    if (![_sub.text isEqualToString:stx]) { _sub.text = stx; _sub.textColor = o ? CTL_AMBER : CTL_INK2; }
    [self runUpdaters];
    if (_tab == 0 && CACurrentMediaTime() - _trendAt > 5) [self loadTrend];
}

#pragma mark - Righe

- (CGFloat)header:(UIView *)v y:(CGFloat)y text:(NSString *)t { [v addSubview:CtlLabel(CGRectMake(0, y + 6, v.bounds.size.width, 16), t, 11, YES, CTL_INK2)]; return y + 26; }
- (CGFloat)note:(UIView *)v y:(CGFloat)y text:(NSString *)t color:(UIColor *)c {
    UILabel *l = CtlLabel(CGRectMake(0, y, v.bounds.size.width, 32), t, 12, NO, c ?: CTL_INK3); l.numberOfLines = 2; [v addSubview:l]; return y + 34;
}
- (CGFloat)live:(UIView *)v y:(CGFloat)y text:(NSString *(^)(void))text {
    UILabel *l = CtlLabel(CGRectMake(0, y, v.bounds.size.width, 22), @"", 13, YES, CTL_INK); l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.75; [v addSubview:l];
    [_updaters addObject:^{ NSString *t = text(); if (![l.text isEqualToString:t]) l.text = t; }];
    return y + 26;
}
// scelta fra tasti: get = indice adesso (-1 nessuno), set manda il comando
- (CGFloat)choice:(UIView *)v y:(CGFloat)y title:(NSString *)title key:(NSString *)key items:(NSArray<NSString *> *)items get:(FxGet)get set:(FxSet)set color:(UIColor *)color {
    CGFloat W = v.bounds.size.width, x0 = 0; color = color ?: CTL_TINT;
    if (title) { UILabel *t = CtlLabel(CGRectMake(0, y, 190, 44), title, 14, NO, CTL_INK); t.numberOfLines = 2; t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.75; [v addSubview:t]; x0 = 198; }
    CGFloat bw = (W - x0 - (items.count - 1) * 6) / items.count;
    NSMutableArray<CtlButton *> *bs = [NSMutableArray array]; __weak CtlFxPanel *me = self;
    for (NSUInteger i = 0; i < items.count; i++) {
        CtlButton *b = [CtlButton buttonWithTitle:items[i] style:CtlButtonQuiet color:nil frame:CGRectMake(x0 + i * (bw + 6), y, bw, 44) target:nil action:nil];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; b.maxLines = 2; b.accessibilityIdentifier = [NSString stringWithFormat:@"fx.%@.%lu", key, (unsigned long)i];
        b.onTap = ^{ CtlFxPanel *s = me; if (s && set((NSInteger)i)) { [s touch:key value:@(i)]; [s runUpdaters]; } };
        [v addSubview:b]; [bs addObject:b];
    }
    [_updaters addObject:^{
        CtlFxPanel *s = me; if (!s) return;
        NSInteger cur = [s justTouched:key] ? (CtlNum(s->_local[key]) ? [s->_local[key] integerValue] : get()) : get();
        for (NSUInteger i = 0; i < bs.count; i++) {
            BOOL on = (NSInteger)i == cur;
            [bs[i] setStyle:on ? CtlButtonChosen : CtlButtonQuiet color:i == 0 ? CTL_TINT : color];      // la scelta di serie (prima) è neutra
            NSString *t = [(on ? @"● " : @"") stringByAppendingString:items[i]];
            if (![[bs[i] titleForState:UIControlStateNormal] isEqualToString:t]) [bs[i] setTitle:t forState:UIControlStateNormal];
        }
    }];
    return y + 52;
}
- (CGFloat)choice:(UIView *)v y:(CGFloat)y title:(NSString *)title key:(NSString *)key items:(NSArray<NSString *> *)items get:(FxGet)get set:(FxSet)set {
    return [self choice:v y:y title:title key:key items:items get:get set:set color:nil];
}
// numero con − e +; off = valore che vale «spento» (sotto il minimo), show = testo del valore
- (CGFloat)stepper:(UIView *)v y:(CGFloat)y title:(NSString *)title key:(NSString *)key step:(NSInteger)step min:(NSInteger)min max:(NSInteger)max
               get:(FxGetN)get set:(FxSet)set show:(FxShow)show off:(NSNumber *)off offStart:(NSInteger)offStart {
    CGFloat W = v.bounds.size.width;
    UIView *r = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 50)]; r.backgroundColor = CTL_CARD2; r.layer.cornerRadius = 10; [v addSubview:r];
    UILabel *t = CtlLabel(CGRectMake(14, 0, W - 14 - 300, 50), title, 14, NO, CTL_INK); t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.7; [r addSubview:t];
    UILabel *vl = CtlLabel(CGRectMake(W - 238, 0, 176, 50), @"--", 17, YES, CTL_INK); vl.textAlignment = NSTextAlignmentCenter; vl.adjustsFontSizeToFitWidth = YES; vl.minimumScaleFactor = 0.6; [r addSubview:vl];
    __weak CtlFxPanel *me = self;
    for (NSInteger dir = -1; dir <= 1; dir += 2) {
        CtlButton *b = [CtlButton buttonWithTitle:dir < 0 ? @"−" : @"+" style:CtlButtonQuiet color:nil frame:CGRectMake(dir < 0 ? W - 290 : W - 54, 6, 48, 38) target:nil action:nil];
        b.backgroundColor = CTL_CARD; b.titleLabel.font = [UIFont systemFontOfSize:CtlFS(24)];
        b.accessibilityIdentifier = [NSString stringWithFormat:@"fx.%@.%@", key, dir < 0 ? @"meno" : @"piu"];
        b.onTap = ^{
            CtlFxPanel *s = me; if (!s) return;
            NSNumber *loc = [s justTouched:key] ? CtlNum(s->_local[key]) : nil;
            NSInteger cur = loc ? loc.integerValue : (get() ? get().integerValue : offStart);
            NSInteger n = (off && cur == off.integerValue) ? (dir > 0 ? offStart : off.integerValue) : cur + dir * step;
            if (off && cur != off.integerValue && n < min) n = off.integerValue;
            if (!off || n != off.integerValue) n = MAX(min, MIN(max, n));
            if (n != cur && set(n)) { [s touch:key value:@(n)]; vl.text = show(n); }
        };
        [r addSubview:b];
    }
    [_updaters addObject:^{ CtlFxPanel *s = me; if (!s || [s justTouched:key]) return; NSNumber *n = get(); NSString *x = n ? show(n.integerValue) : @"--"; if (![vl.text isEqualToString:x]) vl.text = x; }];
    return y + 56;
}
- (CGFloat)stepper:(UIView *)v y:(CGFloat)y title:(NSString *)title key:(NSString *)key step:(NSInteger)step min:(NSInteger)min max:(NSInteger)max
               get:(FxGetN)get set:(FxSet)set show:(FxShow)show {
    return [self stepper:v y:y title:title key:key step:step min:min max:max get:get set:set show:show off:nil offStart:min];
}
- (CtlButton *)action:(UIView *)v x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w title:(NSString *)title ident:(NSString *)ident color:(UIColor *)color go:(dispatch_block_t)go {
    CtlButton *b = [CtlButton buttonWithTitle:title style:CtlButtonTinted color:color ?: CTL_TINT frame:CGRectMake(x, y, w, 46) target:nil action:nil];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; b.maxLines = 2; b.accessibilityIdentifier = [@"fx." stringByAppendingString:ident]; b.onTap = go; [v addSubview:b]; return b;
}
- (NSNumber *)lim:(NSString *)k { NSNumber *n = CtlNum(fxM(self.st[@"alarm_limits"])[k]); return n ? @(n.integerValue) : nil; }

#pragma mark - Trend

- (CGFloat)buildTrend:(UIView *)v {
    CGFloat y = 0; __weak CtlFxPanel *me = self; NSArray *steps = @[@60, @300, @900];
    y = [self choice:v y:y title:@"Passo della tabella e del grafico" key:@"trend.step" items:@[@"1 min", @"5 min", @"15 min"]
                 get:^NSInteger{ CtlFxPanel *s = me; return s ? (NSInteger)[steps indexOfObject:@(s->_trendStep)] : -1; }
                 set:^BOOL(NSInteger i) { CtlFxPanel *s = me; if (!s) return NO; s->_trendStep = [steps[i] integerValue]; s->_trendAt = -100; [s loadTrend]; return YES; }];
    CtlTrendGraph *g = [[CtlTrendGraph alloc] initWithFrame:CGRectMake(0, y, v.bounds.size.width, 250)]; [v addSubview:g]; _graph = g; y += 258;
    CGFloat W = v.bounds.size.width; double fr[] = {0.09, 0.07, 0.07, 0.19, 0.18, 0.07, 0.08, 0.08, 0.07};
    NSArray<NSString *> *cols = CtlTrendCols(); NSUInteger nc = MIN(cols.count, (NSUInteger)9);
    CGFloat x = 0;
    for (NSUInteger i = 0; i < nc; i++) { [v addSubview:CtlLabel(CGRectMake(x, y, fr[i] * W, 16), [cols[i] uppercaseStringWithLocale:[NSLocale localeWithLocaleIdentifier:@"it_IT"]], 10.5, YES, CTL_INK2)]; x += fr[i] * W; }
    y += 18;
    CtlScrollView *ts = [[CtlScrollView alloc] initWithFrame:CGRectMake(0, y, W, 156)]; ts.backgroundColor = CTL_CARD2; ts.layer.cornerRadius = 8; [v addSubview:ts]; _tableScroll = ts;
    x = 0;
    for (NSUInteger i = 0; i < nc; i++) {
        UILabel *l = CtlLabel(CGRectMake(x + 4, 4, fr[i] * W - 4, 10), @"", 13, i == 0, CTL_INK); l.font = CtlDigits(13, i == 0); l.numberOfLines = 0;
        [ts addSubview:l]; [_colLabels addObject:l]; x += fr[i] * W;
    }
    y += 162;
    y = [self note:v y:y text:@"Numeri come li mostra il monitor ai partecipanti (— = «---» o sensore non collegato); NIBP tra parentesi = ultima misura, senza parentesi = misura nuova. Si aggiorna da solo." color:nil];
    [self showTrend];
    return y;
}
- (void)loadTrend {
    _trendAt = CACurrentMediaTime(); __weak CtlFxPanel *me = self;
    [_m api:@"GET" path:[NSString stringWithFormat:@"/api/v1/trend?since=0&step=%ld", (long)_trendStep] body:nil done:^(NSInteger status, NSDictionary *b) {
        CtlFxPanel *s = me; if (!s) return;
        if (status != 200 || !b) { if (s->_tab == 0) { s->_msg.text = @"Trend non disponibile: il monitor non risponde o va aggiornato"; s->_msg.textColor = CTL_INK3; } return; }
        s->_trendRows = CtlArr(b[@"samples"]) ?: @[];
        [s showTrend];
    }];
}
- (void)showTrend {
    _graph.rows = _trendRows;
    NSArray<NSString *> *lines = CtlTrendTableText(_trendRows);
    NSMutableArray<NSArray<NSString *> *> *split = [NSMutableArray array];
    for (NSString *ln in lines) [split addObject:[ln componentsSeparatedByString:@"\t"]];
    CGFloat maxH = 10;
    for (NSUInteger i = 0; i < _colLabels.count; i++) {
        UILabel *l = _colLabels[i]; NSMutableArray *col = [NSMutableArray array];
        for (NSArray *p in split) [col addObject:i < p.count ? p[i] : @""];
        NSString *t = [col componentsJoinedByString:@"\n"];
        if (![l.text isEqualToString:t]) {
            CGFloat w = l.frame.size.width; l.text = t;
            CGSize sz = [l sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)];
            l.frame = CGRectMake(l.frame.origin.x, 4, w, MAX(10, sz.height));
        }
        maxH = MAX(maxH, l.frame.size.height);
    }
    CtlScrollView *ts = _tableScroll; if (!ts) return;
    CGFloat h = maxH + 8;
    ts.contentSize = CGSizeMake(ts.bounds.size.width, h);
    if (!ts.dragging) [ts setContentOffset:CGPointMake(0, MAX(0, h - ts.bounds.size.height)) animated:NO];
}

#pragma mark - Linee e ventilazione

- (CGFloat)buildLines:(UIView *)v {
    CGFloat y = 0; __weak CtlFxPanel *me = self;
    NSDictionary *(^al)(void) = ^NSDictionary *{ return fxM(me.st[@"art_line"]); };
    y = [self header:v y:y text:@"LINEA ARTERIOSA (si collega dalla tessera ART delle sonde)"];
    y = [self live:v y:y text:^NSString *{
        NSDictionary *a = al(), *s = me.st;
        if (!fxB(fxM(s[@"sensors"])[@"art"])) return @"Linea arteriosa non collegata";
        if (fxB(a[@"zeroing"])) return @"Azzeramento in corso…";
        if (fxB(a[@"needs_zero"])) return @"Da azzerare: il monitor mostra «---» finché non si preme Zero";
        double off = fxD(a[@"offset_mmhg"]).doubleValue;
        NSString *z = a[@"zeroed_at"] && a[@"zeroed_at"] != [NSNull null] ? [NSString stringWithFormat:@" · azzerata alle %@", a[@"zeroed_at"]] : @"";
        return [NSString stringWithFormat:@"Collegata%@%@", z, off != 0 ? fxF(@" · errore di livello %+.0f mmHg", off) : @""];
    }];
    NSArray *damp = @[@"optimal", @"over", @"under"];
    y = [self choice:v y:y title:@"Smorzamento" key:@"art.damp" items:@[@"Ottimale", @"Sovrasmorzata (bolla, coagulo)", @"Sottosmorzata (tubi lunghi)"]
                 get:^NSInteger{ NSUInteger i = [damp indexOfObject:CtlStr(al()[@"damping"]) ?: @"optimal"]; return i == NSNotFound ? -1 : (NSInteger)i; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_art_line" value:@{@"damping": damp[i]}]; } color:CTL_ORANGE];
    y = [self stepper:v y:y title:@"Livello del trasduttore rispetto all'asse flebostatico" key:@"art.level" step:5 min:-30 max:30
                  get:^NSNumber *{ return @(fxI(al()[@"level_cm"], 0)); } set:^BOOL(NSInteger n) { return [me send:@"set_art_line" value:@{@"level_cm": @(n)}]; }
                 show:^NSString *(NSInteger n) { return n == 0 ? @"all'asse" : fxF(@"%+ld cm (%+.0f mmHg)", (long)n, -0.74 * n); }];
    y = [self choice:v y:y title:@"Linea occlusa (non pulsatile)" key:@"art.occl" items:@[@"No", @"Sì"] get:^NSInteger{ return fxB(al()[@"occluded"]) ? 1 : 0; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_art_line" value:@{@"occluded": @((BOOL)(i == 1))}]; } color:CTL_ORANGE];
    y = [self choice:v y:y title:@"Zero obbligatorio dopo il collegamento" key:@"art.zreq" items:@[@"No (di serie)", @"Sì, come i monitor"] get:^NSInteger{ return fxB(al()[@"zero_required"]) ? 1 : 0; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_art_line" value:@{@"zero_required": @((BOOL)(i == 1))}]; }];
    CGFloat bw = (v.bounds.size.width - 8) / 2;
    [self action:v x:0 y:y w:bw title:@"Zero (lo fanno i partecipanti)" ident:@"art.zero" color:nil go:^{ [me send:@"art_zero" value:nil ok:@"Azzeramento avviato sul monitor (3 s)"]; }];
    [self action:v x:bw + 8 y:y w:bw title:@"Prova di lavaggio rapido" ident:@"art.flush" color:nil go:^{ [me send:@"art_flush" value:nil ok:@"Lavaggio: onda quadra sul monitor"]; }];
    y += 54;
    y = [self header:v y:y text:@"PRESSIONE VENOSA CENTRALE (PVC)"];
    y = [self choice:v y:y title:@"Trasduttore PVC" key:@"cvp.on" items:@[@"Non collegato", @"Collegato"] get:^NSInteger{ return fxB(fxM(me.st[@"sensors"])[@"cvp"]) ? 1 : 0; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_sensor" value:@{@"sensor": @"cvp", @"connected": @((BOOL)(i == 1))}]; } color:CTL_GREEN];
    y = [self live:v y:y text:^NSString *{
        NSDictionary *s = me.st; id d = fxM(s[@"monitor_numerics"])[@"cvp_mmhg"];
        return [NSString stringWithFormat:@"PVC impostata %ld mmHg · sul monitor %@", (long)fxI(s[@"cvp_mmhg"], 6), d && d != [NSNull null] ? [d description] : @"---"];
    }];
    NSArray *pn = @[@"Ipovolemia", @"Normale", @"Insuff. destra", @"Tamponamento"], *pv = @[@2, @6, @16, @18], *pw = @[@"normal", @"normal", @"large_v", @"tamponade"];
    CGFloat pW = (v.bounds.size.width - 3 * 6) / 4;
    for (NSUInteger i = 0; i < 4; i++) {
        NSString *name = pn[i], *wave = pw[i]; NSNumber *mm = pv[i];
        [self action:v x:i * (pW + 6) y:y w:pW title:[NSString stringWithFormat:@"%@ · %@", name, mm] ident:[NSString stringWithFormat:@"cvp.preset.%lu", (unsigned long)i] color:CTL_TINT go:^{
            [me send:@"set_cvp" value:@{@"mmhg": mm, @"waveform": wave} ok:[NSString stringWithFormat:@"PVC %@ mmHg (%@)", mm, [name lowercaseStringWithLocale:[NSLocale localeWithLocaleIdentifier:@"it_IT"]]]];
        }];
    }
    y += 54;
    y = [self stepper:v y:y title:@"PVC" key:@"cvp.v" step:1 min:0 max:40 get:^NSNumber *{ return @(fxI(me.st[@"cvp_mmhg"], 6)); }
                  set:^BOOL(NSInteger n) { return [me send:@"set_cvp" value:@(n)]; } show:^NSString *(NSInteger n) { return [NSString stringWithFormat:@"%ld mmHg", (long)n]; }];
    NSArray *waves = @[@"normal", @"large_v", @"tamponade"];
    y = [self choice:v y:y title:@"Forma dell'onda" key:@"cvp.wave" items:@[@"Normale (a, c, v)", @"Onde v grandi", @"Tamponamento (y smussata)"]
                 get:^NSInteger{ NSUInteger i = [waves indexOfObject:CtlStr(me.st[@"cvp_waveform"]) ?: @"normal"]; return i == NSNotFound ? -1 : (NSInteger)i; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_cvp_waveform" value:waves[i]]; }];
    y = [self header:v y:y text:@"TEMPERATURA CENTRALE (T2)"];
    y = [self choice:v y:y title:@"Sonda esofagea/vescicale" key:@"t2.on" items:@[@"Non collegata", @"Collegata"] get:^NSInteger{ return fxB(fxM(me.st[@"sensors"])[@"temp2"]) ? 1 : 0; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_sensor" value:@{@"sensor": @"temp2", @"connected": @((BOOL)(i == 1))}]; } color:CTL_GREEN];
    y = [self stepper:v y:y title:@"T2 (centrale)" key:@"t2.v" step:1 min:300 max:420
                  get:^NSNumber *{ NSNumber *t = fxD(me.st[@"temperature2_c"]); return t ? @(lround(t.doubleValue * 10)) : nil; }
                  set:^BOOL(NSInteger n) { return [me send:@"set_temperature2" value:@(n / 10.0)]; } show:^NSString *(NSInteger n) { return fxF(@"%.1f °C", n / 10.0); }];
    y = [self header:v y:y text:@"VENTILAZIONE"];
    NSDictionary *(^ve)(void) = ^NSDictionary *{ return fxM(me.st[@"ventilation"]); };
    y = [self live:v y:y text:^NSString *{
        NSDictionary *w = ve(); id ppv = fxM(me.st[@"monitor_numerics"])[@"ppv_percent"]; NSString *mode = CtlStr(w[@"mode"]);
        if ([mode isEqualToString:@"ventilator"])
            return fxB(w[@"disconnected"]) ? @"Ventilatore SCOLLEGATO: il monitor dà APNEA dopo il ritardo"
                 : [NSString stringWithFormat:@"Ventilatore %ld/min, %ld ml%@", (long)fxI(w[@"rate_rpm"], 12), (long)fxI(w[@"tidal_ml"], 450), ppv && ppv != [NSNull null] ? [NSString stringWithFormat:@" · PPV %@ %%", ppv] : @""];
        if ([mode isEqualToString:@"bag"]) return [@"Pallone: «Ventila» sempre attivo, FR = insufflazioni" stringByAppendingString:fxB(w[@"advanced_airway"]) ? @" · via aerea avanzata (in RCP 10/min da sole)" : @""];
        return @"Respiro spontaneo (come prima)";
    }];
    NSArray *modes = @[@"spontaneous", @"ventilator", @"bag"];
    y = [self choice:v y:y title:@"Modo" key:@"vent.mode" items:@[@"Respiro spontaneo", @"Ventilatore", @"Pallone"]
                 get:^NSInteger{ NSUInteger i = [modes indexOfObject:CtlStr(ve()[@"mode"]) ?: @"spontaneous"]; return i == NSNotFound ? -1 : (NSInteger)i; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_ventilation" value:@{@"mode": modes[i]}]; }];
    y = [self stepper:v y:y title:@"Frequenza del ventilatore" key:@"vent.rate" step:1 min:4 max:40 get:^NSNumber *{ return @(fxI(ve()[@"rate_rpm"], 12)); }
                  set:^BOOL(NSInteger n) { return [me send:@"set_ventilation" value:@{@"rate_rpm": @(n)}]; } show:^NSString *(NSInteger n) { return [NSString stringWithFormat:@"%ld/min", (long)n]; }];
    y = [self stepper:v y:y title:@"Volume corrente" key:@"vent.tidal" step:50 min:200 max:1000 get:^NSNumber *{ return @(fxI(ve()[@"tidal_ml"], 450)); }
                  set:^BOOL(NSInteger n) { return [me send:@"set_ventilation" value:@{@"tidal_ml": @(n)}]; } show:^NSString *(NSInteger n) { return [NSString stringWithFormat:@"%ld ml", (long)n]; }];
    y = [self stepper:v y:y title:@"Frequenza in RCP (ERC 10/min)" key:@"vent.arrest" step:1 min:6 max:30 get:^NSNumber *{ return @(fxI(ve()[@"arrest_rate_rpm"], 10)); }
                  set:^BOOL(NSInteger n) { return [me send:@"set_ventilation" value:@{@"arrest_rate_rpm": @(n)}]; }
                 show:^NSString *(NSInteger n) { return n == 0 ? @"lascia quella impostata" : [NSString stringWithFormat:@"%ld/min", (long)n]; } off:@0 offStart:10];
    y = [self choice:v y:y title:@"Ventilatore scollegato (guasto)" key:@"vent.disc" items:@[@"Collegato", @"Scollegato"] get:^NSInteger{ return fxB(ve()[@"disconnected"]) ? 1 : 0; }
                 set:^BOOL(NSInteger i) {
                     CtlFxPanel *s = me; if (!s) return NO;
                     if (![ve()[@"mode"] isEqual:@"ventilator"]) { s->_msg.text = @"ⓘ Prima scegli «Ventilatore»"; s->_msg.textColor = CTL_YELLOW; return NO; }
                     return [s send:@"set_ventilation" value:@{@"disconnected": @((BOOL)(i == 1))}];
                 } color:CTL_ORANGE];
    y = [self choice:v y:y title:@"Via aerea avanzata (pallone)" key:@"vent.aw" items:@[@"No", @"Sì"] get:^NSInteger{ return fxB(ve()[@"advanced_airway"]) ? 1 : 0; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_ventilation" value:@{@"advanced_airway": @((BOOL)(i == 1))}]; }];
    NSArray *pp = @[@5, @10, @15, @20];
    y = [self choice:v y:y title:@"PPV (variazione respiratoria della pressione)" key:@"vent.ppv" items:@[@"Automatica", @"5 %", @"10 %", @"15 %", @"20 %"]
                 get:^NSInteger{ NSDictionary *w = ve(); if (![w[@"ppv_mode"] isEqual:@"instructor"]) return 0; NSUInteger i = [pp indexOfObject:@(fxI(w[@"ppv_percent"], 0))]; return i == NSNotFound ? 0 : (NSInteger)i + 1; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_ppv" value:i == 0 ? @"auto" : pp[i - 1]]; }];
    y = [self note:v y:y text:@"Automatica: cresce con l'ipovolemia (FC alta, PA bassa). Si vede solo col ventilatore e la linea arteriosa." color:nil];
    return y;
}

#pragma mark - Allarmi

- (CGFloat)buildAlarms:(UIView *)v {
    CGFloat y = 0; __weak CtlFxPanel *me = self;
    y = [self header:v y:y text:@"PROFILI RAPIDI"];
    CGFloat bw = (v.bounds.size.width - 2 * 8) / 3;
    [self action:v x:0 y:y w:bw title:@"Di serie" ident:@"lim.prof.0" color:nil go:^{ [me send:@"reset_alarm_limits" value:nil ok:@"Limiti di serie"]; }];
    [self action:v x:bw + 8 y:y w:bw title:@"ICU shock (PAM < 65)" ident:@"lim.prof.1" color:CTL_ORANGE go:^{ [me send:@"set_alarm_limits" value:@{@"art_map_low": @65, @"nibp_map_low": @65} ok:@"Profilo ICU shock: PAM < 65"]; }];
    [self action:v x:2 * (bw + 8) y:y w:bw title:@"Post-ROSC" ident:@"lim.prof.2" color:CTL_ORANGE go:^{
        [me send:@"set_alarm_limits" value:@{@"spo2_low": @94, @"spo2_high": @98, @"art_map_low": @65, @"nibp_map_low": @65, @"temp_low": @360, @"temp_high": @375} ok:@"Profilo post-ROSC: SpO₂ 94–98, PAM ≥ 65, T 36–37,5"];
    }];
    y += 54;
    y = [self note:v y:y text:@"Post-ROSC (ERC-ESICM 2021): SpO₂ 94–98 %, PAM ≥ 65, temperatura 36–37,5 °C. Le modifiche finiscono nel registro." color:nil];
    y = [self header:v y:y text:@"LIMITI SEPARATI (0 = spento)"];
    NSArray *rows = @[@[@"art_sys_high", @"ART sistolica alta", @5, @50, @300, @NO], @[@"art_sys_low", @"ART sistolica bassa", @5, @30, @250, @NO],
                      @[@"nibp_sys_high", @"NIBP sistolica alta", @5, @50, @300, @NO], @[@"nibp_sys_low", @"NIBP sistolica bassa", @5, @30, @250, @NO],
                      @[@"art_map_low", @"ART PAM bassa", @5, @30, @150, @YES], @[@"art_map_high", @"ART PAM alta", @5, @40, @200, @YES],
                      @[@"nibp_map_low", @"NIBP PAM bassa", @5, @30, @150, @YES], @[@"nibp_map_high", @"NIBP PAM alta", @5, @40, @200, @YES],
                      @[@"spo2_high", @"SpO₂ alta (iperossia)", @1, @80, @100, @YES], @[@"temp_high", @"Temperatura alta", @1, @340, @420, @YES], @[@"temp_low", @"Temperatura bassa", @1, @300, @380, @YES]];
    NSDictionary *starts = @{@"art_map_low": @65, @"nibp_map_low": @65, @"art_map_high": @110, @"nibp_map_high": @110, @"spo2_high": @98, @"temp_high": @380, @"temp_low": @360};
    for (NSArray *r in rows) {
        NSString *k = r[0]; BOOL offOk = [r[5] boolValue];
        NSInteger start = starts[k] ? [starts[k] integerValue] : [r[3] integerValue];
        y = [self stepper:v y:y title:r[1] key:[@"lim." stringByAppendingString:k] step:[r[2] integerValue] min:[r[3] integerValue] max:[r[4] integerValue]
                      get:^NSNumber *{ return [me lim:k]; } set:^BOOL(NSInteger n) { return [me send:@"set_alarm_limits" value:@{k: @(n)}]; }
                     show:^NSString *(NSInteger n) {
                         if (n == 0 && offOk) return @"spento";
                         if ([k hasPrefix:@"temp"]) return fxF(@"%.1f °C", n / 10.0);
                         if ([k hasPrefix:@"spo2"]) return [NSString stringWithFormat:@"%ld %%", (long)n];
                         return [NSString stringWithFormat:@"%ld mmHg", (long)n];
                     } off:offOk ? @0 : nil offStart:start];
    }
    y = [self header:v y:y text:@"RITARDI D'ALLARME (secondi: la condizione deve durare tanto)"];
    NSArray *dk = @[@"apnea", @"spo2", @"hr", @"rr", @"etco2", @"art", @"temp"], *dn = @[@"Apnea", @"SpO₂", @"FC", @"FR", @"EtCO₂", @"ART", @"Temperatura"];
    for (NSUInteger i = 0; i < dk.count; i++) {
        NSString *k = dk[i];
        y = [self stepper:v y:y title:dn[i] key:[@"dl." stringByAppendingString:k] step:[k isEqualToString:@"apnea"] ? 5 : 1 min:0 max:60
                      get:^NSNumber *{ NSNumber *n = CtlNum(fxM(me.st[@"alarm_delays"])[k]); return n ? @(n.integerValue) : nil; }
                      set:^BOOL(NSInteger n) { return [me send:@"set_alarm_delays" value:@{k: @(n)}]; }
                     show:^NSString *(NSInteger n) { return n == 0 ? @"subito" : [NSString stringWithFormat:@"%ld s", (long)n]; }];
    }
    y = [self note:v y:y text:@"Ritardo 0 = allarme immediato: utile per far vedere quanti allarmi in più suonano. FV, TV e asistolia sono sempre immediati." color:nil];
    y = [self header:v y:y text:@"DURANTE L'RCP"];
    y = [self note:v y:y text:@"Con l'RCP in corso i monitor veri continuano a suonare per FR, EtCO₂ e SpO₂ con i limiti dell'adulto: è normale, non è un errore." color:CTL_INK2];
    [self action:v x:0 y:y w:v.bounds.size.width title:@"Silenzia gli allarmi 2 min" ident:@"mute120" color:CTL_ORANGE go:^{ [me send:@"mute_alarms" value:@120 ok:@"Allarmi silenziati 2 min"]; }];
    y += 54;
    return y;
}

#pragma mark - Distrattori ed esami

static NSArray<NSString *> *LabKeys(void) { return @[@"ph", @"pao2_mmhg", @"paco2_mmhg", @"hco3_mmol", @"be_mmol", @"lactate_mmol", @"glucose_mgdl", @"potassium_mmol", @"hb_gdl", @"urine_ml_h", @"balance_ml"]; }
static NSString *LabName(NSString *k) {
    NSDictionary *n = @{@"ph": @"pH", @"pao2_mmhg": @"PaO₂", @"paco2_mmhg": @"PaCO₂", @"hco3_mmol": @"HCO₃⁻", @"be_mmol": @"BE", @"lactate_mmol": @"Lattati",
                        @"glucose_mgdl": @"Glicemia", @"potassium_mmol": @"K⁺", @"hb_gdl": @"Hb", @"urine_ml_h": @"Diuresi", @"balance_ml": @"Bilancio"};
    return n[k] ?: k;
}
static NSString *LabFmt(NSString *k, double v) {
    if ([k isEqualToString:@"ph"]) return fxF(@"%.2f", v);
    if ([k isEqualToString:@"pao2_mmhg"] || [k isEqualToString:@"paco2_mmhg"]) return fxF(@"%.0f mmHg", v);
    if ([k isEqualToString:@"glucose_mgdl"]) return fxF(@"%.0f mg/dl", v);
    if ([k isEqualToString:@"urine_ml_h"]) return fxF(@"%.0f ml/h", v);
    if ([k isEqualToString:@"balance_ml"]) return fxF(@"%+.0f ml", v);
    if ([k isEqualToString:@"hb_gdl"]) return fxF(@"%.1f g/dl", v);
    return fxF(@"%.1f mmol/l", v);
}

- (CGFloat)buildDistractors:(UIView *)v {
    CGFloat y = 0; __weak CtlFxPanel *me = self;
    y = [self header:v y:y text:@"ELETTRODI ECG"];
    NSArray *el = @[@"none", @"ra", @"la", @"ll", @"v"];
    y = [self choice:v y:y title:@"Un elettrodo staccato" key:@"el.off" items:@[@"Tutti attaccati", @"RA", @"LA", @"LL", @"V"]
                 get:^NSInteger{ NSString *e = CtlStr(me.st[@"ecg_electrode_off"]); if (!e) return 0; NSUInteger i = [el indexOfObject:e]; return i == NSNotFound || i == 0 ? -1 : (NSInteger)i; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_ecg_electrode" value:el[i]]; } color:CTL_ORANGE];
    y = [self choice:v y:y title:@"Tracciato disturbato (gel secco, 50 Hz)" key:@"el.noise" items:@[@"No", @"Disturbo", @"Forte"] get:^NSInteger{ return fxI(me.st[@"ecg_noise"], 0); }
                 set:^BOOL(NSInteger i) { return [me send:@"set_ecg_noise" value:@(i)]; } color:CTL_ORANGE];
    y = [self choice:v y:y title:@"Cavi delle braccia invertiti" key:@"el.rev" items:@[@"No", @"Sì (DI negativa)"] get:^NSInteger{ return fxB(me.st[@"limb_reversal"]) ? 1 : 0; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_limb_reversal" value:@((BOOL)(i == 1))]; } color:CTL_ORANGE];
    y = [self header:v y:y text:@"ALTRI DISTRATTORI"];
    BOOL (^techOn)(NSString *) = ^BOOL(NSString *k) {
        for (id it in CtlArr(me.st[@"technical_alarms"]) ?: @[]) if ([it isEqual:k] || [CtlDict(it)[@"kind"] isEqual:k]) return YES;
        return NO;
    };
    y = [self choice:v y:y title:@"NIBP: tempo di misura superato" key:@"nibp.to" items:@[@"No", @"Sì"] get:^NSInteger{ return techOn(@"nibp_timeout") ? 1 : 0; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_technical_alarm" value:@{@"kind": @"nibp_timeout", @"on": @((BOOL)(i == 1))}]; } color:CTL_ORANGE];
    NSArray *pc = @[@"good", @"marginal", @"poor"];
    y = [self choice:v y:y title:@"Contatto delle piastre" key:@"pads.c" items:@[@"Buono", @"Non ottimale (scarica con impedenza alta)", @"Scarso (shock non erogato)"]
                 get:^NSInteger{
                     CtlFxPanel *s = me; if (!s) return 0;
                     NSString *p = CtlStr(s.st[@"pads_contact"]);
                     if (p) { NSUInteger i = [pc indexOfObject:p]; return i == NSNotFound ? -1 : (NSInteger)i; }
                     if (fxB(fxM(s.st[@"defib"])[@"pads_poor_contact"])) return 2;
                     return CtlNum(s->_local[@"pads.c.sent"]) ? [s->_local[@"pads.c.sent"] integerValue] : 0;
                 }
                 set:^BOOL(NSInteger i) { CtlFxPanel *s = me; if (!s) return NO; s->_local[@"pads.c.sent"] = @(i); return [s send:@"set_pads_contact" value:pc[i]]; } color:CTL_ORANGE];
    y = [self choice:v y:y title:@"I partecipanti risolvono i tecnici col gesto" key:@"tech.res" items:@[@"No (di serie)", @"Sì, tocco lungo sulla traccia"] get:^NSInteger{ return fxB(me.st[@"tech_resolvable"]) ? 1 : 0; }
                 set:^BOOL(NSInteger i) { return [me send:@"set_tech_resolvable" value:@((BOOL)(i == 1))]; }];
    y = [self note:v y:y text:@"Con «Sì» un tocco lungo sulla traccia del sensore spegne il distrattore; il registro scrive il gesto e dopo quanto è arrivato." color:nil];
    y = [self header:v y:y text:@"ESAMI E BILANCIO (nel registro, non sul monitor)"];
    y = [self live:v y:y text:^NSString *{
        NSDictionary *l = fxM(me.st[@"labs"]); if (!l.count) return @"Nessun esame registrato";
        NSMutableArray *p = [NSMutableArray array];
        NSMutableArray *keys = [NSMutableArray array];
        for (NSString *k in LabKeys()) if (l[k]) [keys addObject:k];
        for (NSString *k in l) if (![keys containsObject:k]) [keys addObject:k];
        for (NSString *k in keys) [p addObject:[NSString stringWithFormat:@"%@ %@", LabName(k), LabFmt(k, fxD(l[k]).doubleValue)]];
        return [@"Ultimi: " stringByAppendingString:[p componentsJoinedByString:@" · "]];
    }];
    NSDictionary *defs = @{@"ph": @[@7.40, @0.01, @6.8, @7.8], @"pao2_mmhg": @[@90.0, @5.0, @20.0, @600.0], @"paco2_mmhg": @[@40.0, @1.0, @10.0, @150.0],
                           @"hco3_mmol": @[@24.0, @0.5, @2.0, @50.0], @"be_mmol": @[@0.0, @0.5, @-30.0, @30.0], @"lactate_mmol": @[@1.0, @0.5, @0.2, @25.0],
                           @"glucose_mgdl": @[@100.0, @10.0, @10.0, @900.0], @"potassium_mmol": @[@4.0, @0.1, @1.0, @10.0], @"hb_gdl": @[@13.0, @0.5, @2.0, @22.0],
                           @"urine_ml_h": @[@60.0, @5.0, @0.0, @1000.0], @"balance_ml": @[@0.0, @100.0, @-20000.0, @20000.0]};
    CGFloat W = v.bounds.size.width;
    for (NSString *k in LabKeys()) {
        NSArray *d = defs[k]; double stp = [d[1] doubleValue], lo = [d[2] doubleValue], hi = [d[3] doubleValue];
        if (!_labVals[k]) _labVals[k] = fxD(fxM(self.st[@"labs"])[k]) ?: d[0];
        UIView *r = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 46)]; r.backgroundColor = CTL_CARD2; r.layer.cornerRadius = 10; [v addSubview:r];
        UILabel *chk = CtlLabel(CGRectMake(14, 0, 30, 46), [_labSent containsObject:k] ? @"●" : @"", 16, YES, CTL_GREEN); [r addSubview:chk];
        [r addSubview:CtlLabel(CGRectMake(40, 0, W - 330, 46), LabName(k), 14, NO, CTL_INK)];
        UILabel *vl = CtlLabel(CGRectMake(W - 234, 0, 172, 46), LabFmt(k, _labVals[k].doubleValue), 16, YES, CTL_INK); vl.textAlignment = NSTextAlignmentCenter; [r addSubview:vl];
        for (NSInteger dir = -1; dir <= 1; dir += 2) {
            CtlButton *b = [CtlButton buttonWithTitle:dir < 0 ? @"−" : @"+" style:CtlButtonQuiet color:nil frame:CGRectMake(dir < 0 ? W - 286 : W - 54, 4, 48, 38) target:nil action:nil];
            b.backgroundColor = CTL_CARD; b.titleLabel.font = [UIFont systemFontOfSize:CtlFS(24)];
            b.accessibilityIdentifier = [NSString stringWithFormat:@"fx.lab.%@.%@", k, dir < 0 ? @"meno" : @"piu"];
            b.onTap = ^{
                CtlFxPanel *s = me; if (!s) return;
                double n = round(MAX(lo, MIN(hi, s->_labVals[k].doubleValue + dir * stp)) * 100) / 100.0;
                s->_labVals[k] = @(n); [s->_labSent addObject:k]; vl.text = LabFmt(k, n); chk.text = @"●";
            };
            [r addSubview:b];
        }
        y += 52;
    }
    [self action:v x:0 y:y w:W title:@"Registra gli esami toccati" ident:@"lab.send" color:CTL_GREEN go:^{
        CtlFxPanel *s = me; if (!s) return;
        if (!s->_labSent.count) { s->_msg.text = @"ⓘ Tocca − o + sui valori da registrare (●)"; s->_msg.textColor = CTL_YELLOW; return; }
        NSMutableDictionary *body = [NSMutableDictionary dictionary]; for (NSString *k in s->_labSent) body[k] = s->_labVals[k];
        if ([s send:@"set_labs" value:body ok:@"Esami nel registro"]) { [s->_labSent removeAllObjects]; [s selectTab:3]; }
    }];
    y += 54;
    return y;
}
@end
