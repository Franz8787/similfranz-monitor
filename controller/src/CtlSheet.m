// similFranz Controller — pannello di scelta nel tema del controller. Portato da CtlSheet.kt (Android, menu layout a tema 22/11).
//  - voce scelta / attuale: fondo azzurro + bordo 2 punti + «● ...»; voce distruttiva: testo e bordo rossi;
//    voce bloccata (sola osservazione): lucchetto ambra nell'angolo.
//  - di serie una voce chiude il pannello e poi esegue; keepOpen: il pannello resta aperto (chi lo usa lo chiude).
//  - modo «conferma» (alert): titolo, testo e tasti affiancati; il tocco fuori NON chiude.
// Il pannello si mette sopra tutto (finestra dell'app): anche sopra il piano di debriefing.
#import "CtlSheet.h"
#import "CtlUI.h"

@implementation CtlSheetItem
+ (instancetype)itemWithTitle:(NSString *)title handler:(void (^)(CtlButton *))handler {
    CtlSheetItem *it = [CtlSheetItem new]; it.title = title; it.handler = handler; it.selectedText = @"● In uso"; return it;
}
@end

@implementation CtlSheetSection
+ (instancetype)sectionWithTitle:(NSString *)title items:(NSArray<CtlSheetItem *> *)items empty:(NSString *)empty {
    CtlSheetSection *s = [CtlSheetSection new]; s.title = title; s.items = items ?: @[]; s.empty = empty; return s;
}
@end

static CtlSheet *gCurrent;

@implementation CtlSheet {
    NSMutableArray<CtlSheetSection *> *_sections; NSMutableArray<CtlSheetItem *> *_loose;
    UIView *_card; UILabel *_noteL; NSMapTable<CtlSheetItem *, CtlButton *> *_tiles; BOOL _open;
}

+ (instancetype)actions:(NSString *)title message:(NSString *)message { CtlSheet *s = [CtlSheet new]; s.title = title; s.message = message; return s; }
+ (instancetype)confirm:(NSString *)title message:(NSString *)message { CtlSheet *s = [self actions:title message:message]; s.alert = YES; s.cancelTitle = @"Annulla"; return s; }
+ (CtlSheet *)current { return gCurrent; }

- (instancetype)init {
    if ((self = [super init])) {
        _sections = [NSMutableArray array]; _loose = [NSMutableArray array];
        _cancelTitle = @"Chiudi"; _hasCancel = YES; _idPrefix = @"sheet";
        _tiles = [NSMapTable strongToStrongObjectsMapTable];
    }
    return self;
}

- (void)addItem:(CtlSheetItem *)item { [_loose addObject:item]; }
- (void)addTitle:(NSString *)title style:(CtlSheetStyle)style handler:(void (^)(void))handler {
    if (style == CtlSheetCancel) { _cancelTitle = [title copy]; _onCancel = [handler copy]; _hasCancel = YES; return; }
    CtlSheetItem *it = [CtlSheetItem itemWithTitle:title handler:^(CtlButton *b) { if (handler) handler(); }];
    it.style = style; [_loose addObject:it];
}
- (void)addSection:(CtlSheetSection *)section { [self flushLoose]; [_sections addObject:section]; }
- (void)flushLoose { if (_loose.count) { [_sections addObject:[CtlSheetSection sectionWithTitle:nil items:[_loose copy] empty:nil]]; [_loose removeAllObjects]; } }
- (BOOL)isOpen { return _open; }

#pragma mark - Costruzione

- (void)present {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ [self present]; }); return; }
    [self flushLoose];
    [gCurrent dismiss];
    UIWindow *host = [UIApplication sharedApplication].keyWindow ?: [UIApplication sharedApplication].windows.firstObject;
    if (!host) return;
    CGFloat W = host.bounds.size.width, H = host.bounds.size.height;
    _root = [[UIView alloc] initWithFrame:host.bounds]; _root.accessibilityIdentifier = [_idPrefix stringByAppendingString:@".root"];
    UIControl *dim = [[UIControl alloc] initWithFrame:_root.bounds]; dim.backgroundColor = CTL_SCRIM(0.62);
    dim.accessibilityIdentifier = [_idPrefix stringByAppendingString:@".outside"];
    [dim addTarget:self action:@selector(outside) forControlEvents:UIControlEventTouchUpInside];
    [_root addSubview:dim];
    [self buildW:W H:H];
    [_root addSubview:_card];
    [host addSubview:_root];
    _open = YES; gCurrent = self;
    _root.alpha = 0;
    [UIView animateWithDuration:0.12 animations:^{ self->_root.alpha = 1; }];
}
- (void)outside { if (!_alert) [self cancel]; }

- (void)buildW:(CGFloat)W H:(CGFloat)H {
    NSMutableArray<CtlSheetItem *> *all = [NSMutableArray array];
    for (CtlSheetSection *s in _sections) [all addObjectsFromArray:s.items];
    BOOL anyThumb = NO, anySub = NO;
    for (CtlSheetItem *it in all) { if (it.thumb) anyThumb = YES; if (it.sub) anySub = YES; }
    NSInteger cols = _alert ? 1 : (_columns > 0 ? _columns : (anyThumb ? (all.count <= 4 ? 2 : 3) : (all.count > 7 ? 2 : 1)));
    CGFloat gap = 10, pad = 20;
    CGFloat CW = _alert ? 560 : (cols == 1 ? 560 : (cols == 2 ? 760 : MIN(980, W - 48)));
    CGFloat innerW = CW - 2 * pad;
    CGFloat tileW = floor((innerW - (cols - 1) * gap) / cols);
    CGFloat tileH = anyThumb ? 88 : (anySub ? 64 : 52);
    _card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, CW, 100)]; _card.backgroundColor = CTL_CARD; _card.layer.cornerRadius = 16;
    _card.layer.borderWidth = CTL_T(1, 0); _card.layer.borderColor = CTL_HAIR(0.12).CGColor; _card.clipsToBounds = YES;      // chiaro: foglio bianco sul velo, senza filo
    CGFloat y = pad;
    if (_title.length) {
        UILabel *t = CtlLabel(CGRectMake(pad, y, innerW, 26), _title, 20, YES, CTL_INK); t.numberOfLines = 0;
        CGSize s = [t sizeThatFits:CGSizeMake(innerW, CGFLOAT_MAX)]; t.frame = CGRectMake(pad, y, innerW, MAX(26, ceil(s.height)));
        t.accessibilityIdentifier = [_idPrefix stringByAppendingString:@".title"]; [_card addSubview:t]; y += t.frame.size.height + 6;
    }
    if (_message.length) {
        UILabel *m = CtlLabel(CGRectMake(pad, y, innerW, 20), _message, _alert ? 15 : 14, NO, _alert ? CTL_INK : CTL_INK2); m.numberOfLines = 0;
        CGSize s = [m sizeThatFits:CGSizeMake(innerW, CGFLOAT_MAX)]; m.frame = CGRectMake(pad, y, innerW, ceil(s.height)); [_card addSubview:m]; y += m.frame.size.height + 6;
    }
    if (_banner) {
        y += 4;
        UIView *box = [[UIView alloc] initWithFrame:CGRectMake(pad, y, innerW, 40)]; box.backgroundColor = [CTL_AMBER colorWithAlphaComponent:0.14]; box.layer.cornerRadius = 10;
        box.layer.borderWidth = 1; box.layer.borderColor = [CTL_AMBER colorWithAlphaComponent:0.45].CGColor;
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(12, 11, 18, 18)]; iv.image = CtlIcon(@"lock", 18, CTL_AMBER); [box addSubview:iv];
        UILabel *l = CtlLabel(CGRectMake(38, 4, innerW - 50, 32), _banner, 14, YES, CTL_AMBER); l.numberOfLines = 2; l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.9;
        [box addSubview:l]; box.accessibilityIdentifier = [_idPrefix stringByAppendingString:@".banner"]; [_card addSubview:box]; y += 44;
    }
    y += 8;
    CGFloat headerH = y;
    UIView *body = [[UIView alloc] initWithFrame:CGRectMake(0, 0, CW, 10)];
    CGFloat by = 0; NSInteger n = 0;
    if (!_alert) for (NSUInteger si = 0; si < _sections.count; si++) {
        CtlSheetSection *sec = _sections[si];
        if (sec.title) {
            NSUInteger cnt = sec.items.count;
            UILabel *hl = CtlLabel(CGRectMake(pad, by, innerW, 22), cnt > 0 ? [NSString stringWithFormat:@"%@  ·  %lu", sec.title, (unsigned long)cnt] : sec.title, 14, YES, CTL_INK2);
            hl.accessibilityIdentifier = [NSString stringWithFormat:@"%@.section.%lu", _idPrefix, (unsigned long)si]; [body addSubview:hl]; by += 28;
        }
        if (!sec.items.count && sec.empty) {
            CtlDashBox *d = [[CtlDashBox alloc] initWithFrame:CGRectMake(pad, by, innerW, 52) color:CTL_INK3]; d.radius = 10; [body addSubview:d];
            UILabel *el = CtlLabel(CGRectMake(pad + 16, by, innerW - 32, 52), sec.empty, 14, NO, CTL_INK2); el.numberOfLines = 2; [body addSubview:el];
            by += 52 + 16; continue;
        }
        NSInteger c = 0;
        for (CtlSheetItem *it in sec.items) {
            CGFloat x = pad + c * (tileW + gap);
            [body addSubview:[self makeTile:it frame:CGRectMake(x, by, tileW, tileH) index:n]]; n++;
            c++; if (c == cols) { c = 0; by += tileH + gap; }
        }
        if (c != 0) by += tileH + gap;
        by += 8;
    }
    CGFloat bodyH = MAX(0, by - 8);
    CGFloat footH = 48 + pad + 12;
    CGFloat maxH = H - 48;
    CGFloat visBody = MIN(bodyH, MAX(80, maxH - headerH - footH));
    if (!_alert) {
        CtlScrollView *sc = [[CtlScrollView alloc] initWithFrame:CGRectMake(0, headerH, CW, visBody)]; sc.showsHorizontalScrollIndicator = NO;
        sc.indicatorStyle = CTL_SCROLL_IND; sc.accessibilityIdentifier = [_idPrefix stringByAppendingString:@".scroll"];
        body.frame = CGRectMake(0, 0, CW, bodyH); [sc addSubview:body]; sc.contentSize = CGSizeMake(CW, bodyH);
        [_card addSubview:sc];
        if (bodyH > visBody + 1) { UIView *ln = [[UIView alloc] initWithFrame:CGRectMake(0, headerH + visBody, CW, 1)]; ln.backgroundColor = CTL_LINE; [_card addSubview:ln]; }
    }
    CGFloat fy = (_alert ? headerH : headerH + visBody) + 12;
    if (_alert) {
        NSMutableArray<CtlSheetItem *> *btns = [NSMutableArray array];
        if (_hasCancel) { CtlSheetItem *c = [CtlSheetItem itemWithTitle:_cancelTitle handler:nil]; c.style = CtlSheetCancel; [btns addObject:c]; }
        [btns addObjectsFromArray:all];
        CGFloat bw = floor((innerW - (btns.count - 1) * gap) / btns.count), x = pad;
        for (NSUInteger i = 0; i < btns.count; i++) {
            CtlSheetItem *it = btns[i];
            CtlButtonStyle st = it.style == CtlSheetCancel ? CtlButtonQuiet : CtlButtonTinted;
            UIColor *col = it.style == CtlSheetDestructive ? CTL_RED : CTL_TINT;
            CtlButton *b = [CtlButton buttonWithTitle:it.title style:st color:st == CtlButtonQuiet ? nil : col frame:CGRectMake(x, fy, bw, 48) target:nil action:nil];
            b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(15)]; b.maxLines = 2; b.minFont = 13;
            b.accessibilityIdentifier = it.style == CtlSheetCancel ? [_idPrefix stringByAppendingString:@".close"]
                                      : (it.ident ?: [NSString stringWithFormat:@"%@.item.%ld", _idPrefix, (long)i - (_hasCancel ? 1 : 0)]);
            __weak CtlSheet *me = self; __weak CtlButton *wb = b;
            b.onTap = ^{ if (it.style == CtlSheetCancel) [me cancel]; else [me choose:it button:wb]; };
            [_card addSubview:b]; x += bw + gap;
        }
    } else {
        _noteL = CtlLabel(CGRectMake(pad, fy, innerW - 160 - 12, 48), @"", 14, YES, CTL_INK2); _noteL.numberOfLines = 2;
        _noteL.adjustsFontSizeToFitWidth = YES; _noteL.minimumScaleFactor = 0.9; _noteL.accessibilityIdentifier = [_idPrefix stringByAppendingString:@".note"]; [_card addSubview:_noteL];
        if (_hasCancel) {
            CtlButton *cb = [CtlButton buttonWithTitle:_cancelTitle style:CtlButtonQuiet color:nil frame:CGRectMake(CW - pad - 160, fy, 160, 48) target:self action:@selector(cancel)];
            cb.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(16)]; cb.maxLines = 1; cb.accessibilityIdentifier = [_idPrefix stringByAppendingString:@".close"]; [_card addSubview:cb];
        }
    }
    CGFloat CH = fy + 48 + pad;
    _card.frame = CGRectMake(floor((W - CW) / 2), floor((H - CH) / 2), CW, CH);
}

- (CtlButton *)makeTile:(CtlSheetItem *)it frame:(CGRect)f index:(NSInteger)n {
    CtlButton *b = [CtlButton buttonWithTitle:nil style:CtlButtonQuiet color:nil frame:f target:nil action:nil];
    b.layer.cornerRadius = 12;
    b.accessibilityIdentifier = it.ident ?: [NSString stringWithFormat:@"%@.item.%ld", _idPrefix, (long)n];
    __weak CtlSheet *me = self; __weak CtlButton *wb = b;
    b.onTap = ^{ [me choose:it button:wb]; };
    CGFloat thumbW = 64, thumbH = 46, tx = 16;
    if (it.thumb) {
        CtlLayoutThumb *th = [[CtlLayoutThumb alloc] initWithFrame:CGRectMake(14, floor((f.size.height - thumbH) / 2), thumbW, thumbH) kind:it.thumb]; [b addSubview:th]; tx = 14 + thumbW + 14;
    } else if (it.icon) {
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(14, floor((f.size.height - 22) / 2), 22, 22)]; iv.userInteractionEnabled = NO; iv.tag = 9101; [b addSubview:iv]; tx = 14 + 22 + 12;
    }
    CGFloat tw = f.size.width - tx - 12;
    NSInteger lines = 1 + (it.sub ? 1 : 0) + (it.thumb ? 1 : 0);
    CGFloat blockH = 22 + (lines - 1) * 20;
    CGFloat ly = floor((f.size.height - blockH) / 2);
    UILabel *tl = CtlLabel(CGRectMake(tx, ly, tw, 22), it.title, it.thumb ? 17 : 16, YES, CTL_INK);
    tl.adjustsFontSizeToFitWidth = YES; tl.minimumScaleFactor = 0.82; tl.userInteractionEnabled = NO; tl.tag = 9102; [b addSubview:tl]; ly += 22;
    if (!it.sub && !it.thumb) { tl.frame = CGRectMake(tx, 4, tw, f.size.height - 8); tl.numberOfLines = 2; tl.adjustsFontSizeToFitWidth = NO; }      // voci lunghe: due righe
    if (it.sub) { UILabel *sl = CtlLabel(CGRectMake(tx, ly, tw, 20), it.sub, 14, NO, CTL_INK2); sl.adjustsFontSizeToFitWidth = YES; sl.minimumScaleFactor = 0.85; sl.userInteractionEnabled = NO; sl.tag = 9103; [b addSubview:sl]; ly += 20; }
    if (it.thumb) { UILabel *ul = CtlLabel(CGRectMake(tx, ly, tw, 20), @"", 14, YES, CTL_INK); ul.userInteractionEnabled = NO; ul.tag = 9104; [b addSubview:ul]; }
    [_tiles setObject:b forKey:it];
    [self paint:it button:b];
    if (it.locked) [b setTag:nil fill:CTL_AMBER icon:@"lock"];
    return b;
}

// colori della tessera secondo lo stato (scelta / distruttiva / normale)
- (void)paint:(CtlSheetItem *)it button:(CtlButton *)b {
    BOOL sel = it.selected;
    UIColor *ink = it.style == CtlSheetDestructive ? CTL_RED : CTL_INK;
    b.backgroundColor = sel ? [CTL_TINT colorWithAlphaComponent:CTL_T(0.26, 0.10)] : CTL_CARD2;
    b.layer.borderWidth = sel ? CTL_T(2, 1.5) : (CtlLight && it.style != CtlSheetDestructive ? 0 : 1);      // chiaro: tessere senza filo, la scelta con il filo dell'accento
    b.layer.borderColor = (sel ? CTL_TINT : (it.style == CtlSheetDestructive ? [CTL_RED colorWithAlphaComponent:0.4] : CTL_HAIR(0.08))).CGColor;
    for (UIView *v in b.subviews) {
        if ([v isKindOfClass:[UILabel class]] && v.tag == 9102) { ((UILabel *)v).textColor = ink; ((UILabel *)v).text = (sel && !it.thumb) ? [@"● " stringByAppendingString:it.title ?: @""] : it.title; }
        if ([v isKindOfClass:[UILabel class]] && v.tag == 9104) { ((UILabel *)v).text = sel ? it.selectedText : @""; ((UILabel *)v).textColor = CTL_T(CTL_ON_DARK, CTL_TINT); }
        if ([v isKindOfClass:[UIImageView class]] && v.tag == 9101 && it.icon) ((UIImageView *)v).image = CtlIcon(it.icon, 22, ink);
    }
}

// cambia la voce scelta (es. dopo il ✓ del monitor) senza ricostruire il pannello
- (void)markSelected:(CtlSheetItem *)item {
    for (CtlSheetItem *it in _tiles) { BOOL s = it == item; if (it.selected != s) { it.selected = s; [self paint:it button:[_tiles objectForKey:it]]; } }
}

// riga breve nel piede del pannello
- (void)note:(NSString *)text color:(UIColor *)color sec:(double)sec {
    UILabel *l = _noteL; if (!l) return;
    l.text = text ?: @""; l.textColor = color ?: CTL_INK2;
    if (text) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((sec > 0 ? sec : 4) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if ([l.text isEqualToString:text]) l.text = @""; });
}

- (void)choose:(CtlSheetItem *)it button:(CtlButton *)b {
    if (!_open) return;
    if (it.keepOpen) { if (it.handler) it.handler(b); return; }
    [self dismiss];
    if (it.handler) it.handler(b);
}
- (void)cancel { if (!_open) return; [self dismiss]; if (_onCancel) _onCancel(); }
- (void)dismiss {
    if (!_open) return;
    _open = NO;
    if (gCurrent == self) gCurrent = nil;
    UIView *r = _root;
    r.userInteractionEnabled = NO;
    [UIView animateWithDuration:0.1 animations:^{ r.alpha = 0; } completion:^(BOOL f) { [r removeFromSuperview]; }];
}
@end

NSString *CtlLayoutKindName(NSString *kind) {
    NSDictionary *d = @{@"icu": @"Terapia intensiva", @"ward": @"Reparto", @"defib": @"Defibrillatore", @"aed": @"DAE"};
    return d[kind ?: @""] ?: @"Monitor";
}

// Miniatura stilizzata di un tipo di layout, disegnata a vettori (niente loghi né marchi)
@implementation CtlLayoutThumb { NSString *_kind; }
- (instancetype)initWithFrame:(CGRect)frame kind:(NSString *)kind {
    if ((self = [super initWithFrame:frame])) { _kind = [kind copy]; self.backgroundColor = [UIColor clearColor]; self.userInteractionEnabled = NO; }
    return self;
}
static void TLine(UIColor *c, CGFloat lw, NSInteger n, const CGFloat *p) {
    UIBezierPath *b = [UIBezierPath bezierPath]; b.lineWidth = lw; b.lineCapStyle = kCGLineCapRound; b.lineJoinStyle = kCGLineJoinRound;
    [b moveToPoint:CGPointMake(p[0], p[1])]; for (NSInteger i = 2; i + 1 < n; i += 2) [b addLineToPoint:CGPointMake(p[i], p[i + 1])];
    [c setStroke]; [b stroke];
}
#define LINE(c, lw, ...) do { CGFloat _p[] = {__VA_ARGS__}; TLine(c, lw, sizeof(_p) / sizeof(CGFloat), _p); } while (0)
static void TBox(CGRect r, CGFloat rad, UIColor *fill, UIColor *stroke, CGFloat lw) {
    UIBezierPath *b = [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:rad];
    if (fill) { [fill setFill]; [b fill]; }
    if (stroke) { b.lineWidth = lw; [stroke setStroke]; [b stroke]; }
}
static UIBezierPath *Bolt(CGFloat cx, CGFloat cy, CGFloat s) {
    UIBezierPath *bolt = [UIBezierPath bezierPath];
    [bolt moveToPoint:CGPointMake(cx + 1.2 * s, cy - 5 * s)]; [bolt addLineToPoint:CGPointMake(cx - 2.5 * s, cy + 0.8 * s)]; [bolt addLineToPoint:CGPointMake(cx, cy + 0.8 * s)];
    [bolt addLineToPoint:CGPointMake(cx - 1.2 * s, cy + 5 * s)]; [bolt addLineToPoint:CGPointMake(cx + 2.5 * s, cy - 0.8 * s)]; [bolt addLineToPoint:CGPointMake(cx, cy - 0.8 * s)]; [bolt closePath];
    return bolt;
}
- (void)drawRect:(CGRect)rect {
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    UIColor *frameC = CTL_INK2, *screen = CTL_SCREEN;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if ([_kind isEqualToString:@"icu"]) {
        TBox(CGRectMake(1.5, 1.5, w - 3, h - 3), 5, screen, frameC, 1.5);
        CGFloat r = w - 20, y = 13;
        LINE(CTL_SCR_HR, 1.4, 6, y, 12, y, 14, y - 6, 16.5, y + 3, 18, y, 26, y, 28, y - 6, 30.5, y + 3, 32, y, r - 4, y);
        LINE(CTL_SCR_SPO2, 1.4, 6, 26, 10, 21, 14, 25, 16, 24, 20, 27, 24, 21, 28, 25, 30, 24, 34, 27, r - 4, 26);
        LINE(CTL_SCR_CO2, 1.4, 6, 38, 9, 38, 11, 33, 19, 32.5, 21, 38, 25, 38, 27, 33, 35, 32.5, 37, 38, r - 4, 38);
        [CTL_SCR_HR setFill]; CGContextFillRect(ctx, CGRectMake(r, 8, 12, 7));
        [CTL_SCR_SPO2 setFill]; CGContextFillRect(ctx, CGRectMake(r, 21, 12, 7));
        [CTL_SCR_CO2 setFill]; CGContextFillRect(ctx, CGRectMake(r, 33, 12, 7));
    } else if ([_kind isEqualToString:@"ward"]) {
        CGFloat sw = w * 0.70, sx = (w - sw) / 2;
        TBox(CGRectMake(sx, 1.5, sw, h * 0.66), 4, screen, frameC, 1.5);
        LINE(CTL_SCR_HR, 1.4, sx + 4, 12, sx + 9, 12, sx + 11, 6, sx + 13.5, 15, sx + 15, 12, sx + sw - 4, 12);
        [CTL_SCR_HR setFill]; CGContextFillRect(ctx, CGRectMake(sx + 5, 19, 13, 8));
        [CTL_SCR_SPO2 setFill]; CGContextFillRect(ctx, CGRectMake(sx + sw - 18, 19, 13, 8));
        LINE(frameC, 2, w / 2, h * 0.66 + 2, w / 2, h - 4);
        LINE(frameC, 2, w / 2 - 10, h - 2, w / 2 + 10, h - 2);
    } else if ([_kind isEqualToString:@"defib"]) {
        LINE(frameC, 2, w * 0.30, 8, w * 0.30, 3, w * 0.70, 3, w * 0.70, 8);       // maniglia
        TBox(CGRectMake(1.5, 8, w - 3, h - 9.5), 5, CTL_SCREEN_IN, frameC, 1.5);
        TBox(CGRectMake(6, 13, w * 0.58, h - 20), 2.5, screen, nil, 1.5);
        LINE(CTL_SCR_HR, 1.4, 9, 26, 14, 26, 16, 19, 18.5, 31, 20, 26, w * 0.58 + 3, 26);
        CGFloat cx = w * 0.82, cy = 25;
        [CTL_ORANGE setFill]; CGContextFillEllipseInRect(ctx, CGRectMake(cx - 7.5, cy - 7.5, 15, 15));
        [CTL_ON_FILL setFill]; [Bolt(cx, cy, 1) fill];
    } else if ([_kind isEqualToString:@"aed"]) {
        CGFloat bw = w * 0.66, bx = (w - bw) / 2;
        TBox(CGRectMake(bx, 1.5, bw, h - 3), 9, [CTL_GREEN colorWithAlphaComponent:0.22], CTL_GREEN, 1.8);
        CGFloat cx = w / 2, cy = 17;
        UIBezierPath *heart = [UIBezierPath bezierPath];
        [heart moveToPoint:CGPointMake(cx, cy + 9)];
        [heart addCurveToPoint:CGPointMake(cx - 10, cy - 2) controlPoint1:CGPointMake(cx - 5, cy + 5) controlPoint2:CGPointMake(cx - 10, cy + 2)];
        [heart addCurveToPoint:CGPointMake(cx, cy - 4) controlPoint1:CGPointMake(cx - 10, cy - 9) controlPoint2:CGPointMake(cx - 2, cy - 9)];
        [heart addCurveToPoint:CGPointMake(cx + 10, cy - 2) controlPoint1:CGPointMake(cx + 2, cy - 9) controlPoint2:CGPointMake(cx + 10, cy - 9)];
        [heart addCurveToPoint:CGPointMake(cx, cy + 9) controlPoint1:CGPointMake(cx + 10, cy + 2) controlPoint2:CGPointMake(cx + 5, cy + 5)];
        [heart closePath]; [CTL_GREEN setFill]; [heart fill];
        [CTL_ON_FILL setFill]; [Bolt(cx, cy, 1.2) fill];
        [CTL_ORANGE setFill]; CGContextFillEllipseInRect(ctx, CGRectMake(cx - 5, h - 14, 10, 10));
    } else {
        TBox(CGRectMake(1.5, 1.5, w - 3, h - 3), 5, screen, frameC, 1.5);
        LINE(CTL_SCR_HR, 1.4, 6, h / 2, 16, h / 2, 18, h / 2 - 7, 21, h / 2 + 4, 23, h / 2, w - 6, h / 2);
    }
}
@end
