#import "CtlEcgMorph.h"
#import "CtlEcgThumb.h"
#import "CtlUI.h"

NSArray *CtlEcgST(void) { return @[@[@"none", @"Nessuna alterazione"], @[@"stemi_inferior", @"STEMI inferiore"], @[@"stemi_inferoposterior", @"STEMI infero-posteriore"],
    @[@"stemi_anterior", @"STEMI anteriore"], @[@"stemi_lateral", @"STEMI laterale"], @[@"stemi_posterior", @"STEMI posteriore isolato"],
    @[@"nstemi_depression", @"Sottoslivellamento ST (NSTEMI)"], @[@"left_main", @"Tronco comune (ST ↓ diffuso, ↑ aVR)"], @[@"wellens", @"Wellens"],
    @[@"de_winter", @"de Winter"], @[@"pericarditis", @"Pericardite"]]; }
NSArray *CtlEcgBBB(void) { return @[@[@"none", @"Nessuno"], @[@"rbbb", @"Blocco di branca destro"], @[@"lbbb", @"Blocco di branca sinistro"], @[@"lafb", @"Emiblocco anteriore sinistro"],
    @[@"rbbb_lafb", @"Bifascicolare (BBD + EAS)"]]; }
NSArray *CtlEcgAV(void) { return @[@[@"none", @"Conduzione normale"], @[@"first", @"BAV 1° grado"], @[@"mobitz1", @"BAV 2° Mobitz I (Wenckebach)"], @[@"mobitz2", @"BAV 2° Mobitz II"],
    @[@"2to1", @"BAV 2° 2:1"], @[@"high_grade", @"BAV avanzato (3:1)"], @[@"third", @"BAV 3° grado (completo)"]]; }
NSArray *CtlEcgExtra(void) { return @[@[@"hyperkalemia", @"Iperkaliemia"], @[@"hyperkalemia_severe", @"Iperkaliemia grave"], @[@"hypokalemia", @"Ipokaliemia"], @[@"long_qt", @"QT lungo"],
    @[@"lvh", @"Ipertrofia ventr. sinistra"], @[@"wpw", @"Preeccitazione (WPW)"], @[@"brugada", @"Brugada tipo 1"], @[@"pe", @"Embolia polmonare (S1Q3T3)"],
    @[@"hypothermia", @"Ipotermia (onde J)"], @[@"low_voltage", @"Bassi voltaggi con alternanza"]]; }
static NSDictionary *Short(void) {
    static NSDictionary *d; if (!d) d = @{@"stemi_inferior": @"STEMI inf", @"stemi_inferoposterior": @"STEMI inf-post", @"stemi_anterior": @"STEMI ant", @"stemi_lateral": @"STEMI lat",
    @"stemi_posterior": @"STEMI post", @"nstemi_depression": @"ST ↓", @"left_main": @"ST ↓ diffuso", @"wellens": @"Wellens", @"de_winter": @"de Winter", @"pericarditis": @"Pericardite",
    @"rbbb": @"BBD", @"lbbb": @"BBS", @"lafb": @"EAS", @"rbbb_lafb": @"BBD+EAS",
    @"first": @"BAV 1°", @"mobitz1": @"Mobitz I", @"mobitz2": @"Mobitz II", @"2to1": @"BAV 2:1", @"high_grade": @"BAV 3:1", @"third": @"BAV 3°",
    @"hyperkalemia": @"iper-K", @"hyperkalemia_severe": @"iper-K grave", @"hypokalemia": @"ipo-K", @"long_qt": @"QT lungo", @"lvh": @"IVS", @"wpw": @"WPW",
    @"brugada": @"Brugada", @"pe": @"EP", @"hypothermia": @"ipotermia", @"low_voltage": @"bassi voltaggi"};
    return d;
}

@implementation CtlMorph
- (instancetype)initWithF:(NSDictionary *)f {
    if ((self = [super init])) {
        _st = [f[@"st"] copy]; _stMm = [f[@"stMm"] doubleValue]; _bbb = [f[@"bbb"] copy]; _av = [f[@"av"] copy];
        _pr = [f[@"pr"] integerValue]; _esc = [f[@"esc"] copy]; _extra = [f[@"extra"] copy]; _interp = [f[@"interp"] boolValue];
    }
    return self;
}
- (NSMutableDictionary *)fields { return [@{@"st": _st, @"stMm": @(_stMm), @"bbb": _bbb, @"av": _av, @"pr": @(_pr), @"esc": _esc, @"extra": _extra, @"interp": @(_interp)} mutableCopy]; }
+ (instancetype)normal { return [[CtlMorph alloc] initWithF:@{@"st": @"none", @"stMm": @0, @"bbb": @"none", @"av": @"none", @"pr": @0, @"esc": @"ventricular", @"extra": @[], @"interp": @YES}]; }
- (BOOL)isNormal { return [_st isEqualToString:@"none"] && [_bbb isEqualToString:@"none"] && [_av isEqualToString:@"none"] && !_extra.count; }
- (NSString *)get:(NSString *)f { return [f isEqualToString:@"st"] ? _st : ([f isEqualToString:@"bbb"] ? _bbb : ([f isEqualToString:@"av_block"] ? _av : @"")); }
- (CtlMorph *)copyWith:(void (^)(NSMutableDictionary *))change { NSMutableDictionary *f = [self fields]; change(f); return [[CtlMorph alloc] initWithF:f]; }
@end

static NSString *S(NSDictionary *m, NSString *k, NSString *d) { id v = m[k]; return [v isKindOfClass:[NSString class]] && [v length] ? v : d; }
CtlMorph *CtlEcgOf(NSDictionary *state) { return CtlEcgParse(state[@"ecg_morphology"]); }
CtlMorph *CtlEcgParse(id v) {
    if (![v isKindOfClass:[NSDictionary class]]) return [CtlMorph normal];
    NSDictionary *m = v; NSMutableArray *ex = [NSMutableArray array];
    if ([m[@"extra"] isKindOfClass:[NSArray class]]) for (id x in m[@"extra"]) if ([x isKindOfClass:[NSString class]]) [ex addObject:x];
    return [[CtlMorph alloc] initWithF:@{@"st": S(m, @"st", @"none"), @"stMm": [m[@"st_mm"] isKindOfClass:[NSNumber class]] ? m[@"st_mm"] : @0,
        @"bbb": S(m, @"bbb", @"none"), @"av": S(m, @"av_block", @"none"), @"pr": [m[@"pr_ms"] isKindOfClass:[NSNumber class]] ? m[@"pr_ms"] : @0,
        @"esc": S(m, @"escape", @"ventricular"), @"extra": ex, @"interp": @((BOOL)![m[@"interpretation"] isEqual:@NO])}];
}
CtlMorph *CtlEcgMerge(CtlMorph *base, id p) {
    if ([p isEqual:@"normal"]) return [[CtlMorph normal] copyWith:^(NSMutableDictionary *f) { f[@"interp"] = @(base.interp); }];
    if (![p isKindOfClass:[NSDictionary class]]) return base;
    NSDictionary *m = p;
    CtlMorph *r = [base copyWith:^(NSMutableDictionary *f) {
        id v;
        if ((v = m[@"st"])) { NSString *s = [v isKindOfClass:[NSString class]] ? v : @"none"; f[@"st"] = s; if (![s isEqualToString:base.st]) f[@"stMm"] = @0; }
        if ((v = m[@"st_mm"])) f[@"stMm"] = [v isKindOfClass:[NSNumber class]] ? v : @0;
        if ((v = m[@"bbb"])) f[@"bbb"] = [v isKindOfClass:[NSString class]] ? v : @"none";
        if ((v = m[@"av_block"])) f[@"av"] = [v isKindOfClass:[NSString class]] ? v : @"none";
        if ((v = m[@"pr_ms"])) f[@"pr"] = [v isKindOfClass:[NSNumber class]] ? v : @0;
        if ((v = m[@"escape"])) f[@"esc"] = [v isKindOfClass:[NSString class]] ? v : @"ventricular";
        if ((v = m[@"extra"])) {
            NSArray *want = [v isKindOfClass:[NSArray class]] ? v : @[]; NSMutableArray *ex = [NSMutableArray array];
            for (NSArray *o in CtlEcgExtra()) if ([want containsObject:o[0]]) [ex addObject:o[0]];
            f[@"extra"] = ex;
        }
        if ((v = m[@"interpretation"])) f[@"interp"] = @((BOOL)![v isEqual:@NO]);
        if (![f[@"av"] isEqualToString:@"first"]) f[@"pr"] = @0;
    }];
    return r;
}
id CtlEcgPayload(CtlMorph *m) {
    if (m.isNormal) return @"normal";
    NSMutableDictionary *o = [@{@"st": m.st, @"bbb": m.bbb, @"av_block": m.av, @"extra": m.extra ?: @[]} mutableCopy];
    if (m.stMm > 0) o[@"st_mm"] = @(m.stMm);
    if ([m.av isEqualToString:@"first"] && m.pr > 0) o[@"pr_ms"] = @(m.pr);
    if ([m.av isEqualToString:@"third"]) o[@"escape"] = m.esc;
    return o;
}
NSString *CtlEcgName(NSArray *list, NSString *v) { for (NSArray *o in list) if ([o[0] isEqualToString:v]) return o[1]; return v; }
NSString *CtlEcgTrimNum(double v) { return v == floor(v) ? [NSString stringWithFormat:@"%lld", (long long)v] : [[NSString stringWithFormat:@"%.1f", v] stringByReplacingOccurrencesOfString:@"." withString:@","]; }
NSString *CtlEcgShort(CtlMorph *m, BOOL mm) {
    if (m.isNormal) return @"normale";
    NSDictionary *sh = Short(); NSMutableArray *p = [NSMutableArray array];
    if (![m.st isEqualToString:@"none"]) [p addObject:[NSString stringWithFormat:@"%@%@", sh[m.st] ?: m.st, (mm && m.stMm > 0) ? [NSString stringWithFormat:@" %@ mm", CtlEcgTrimNum(m.stMm)] : @""]];
    if (![m.bbb isEqualToString:@"none"]) [p addObject:sh[m.bbb] ?: m.bbb];
    if (![m.av isEqualToString:@"none"]) [p addObject:sh[m.av] ?: m.av];
    for (NSString *x in m.extra) [p addObject:sh[x] ?: x];
    if (p.count > 3) return [NSString stringWithFormat:@"%@ +%lu", [[p subarrayWithRange:NSMakeRange(0, 3)] componentsJoinedByString:@" · "], (unsigned long)(p.count - 3)];
    return [p componentsJoinedByString:@" · "];
}
NSString *CtlEcgShortOf(id v) { return [v isEqual:@"normal"] ? @"ECG normale" : CtlEcgShort(CtlEcgParse(v), YES); }
NSString *CtlEcgWhy(CtlMorph *m, NSString *f, NSString *v) {
    NSArray *ex = m.extra;
    if ([f isEqualToString:@"bbb"] && ![v isEqualToString:@"none"] && [ex containsObject:@"wpw"]) return @"con la preeccitazione (WPW) niente blocchi di branca";
    if ([f isEqualToString:@"av_block"] && ![v isEqualToString:@"none"] && [ex containsObject:@"wpw"]) return @"con la preeccitazione (WPW) niente blocchi AV";
    if ([f isEqualToString:@"extra"] && ![ex containsObject:v]) {
        if ([v isEqualToString:@"wpw"] && ![m.bbb isEqualToString:@"none"]) return @"la preeccitazione (WPW) non si combina con un blocco di branca";
        if ([v isEqualToString:@"wpw"] && ![m.av isEqualToString:@"none"]) return @"la preeccitazione (WPW) non si combina con un blocco AV";
        if ([v isEqualToString:@"hyperkalemia"] && [ex containsObject:@"hyperkalemia_severe"]) return @"c'è già l'iperkaliemia grave";
        if ([v isEqualToString:@"hyperkalemia_severe"] && [ex containsObject:@"hyperkalemia"]) return @"c'è già l'iperkaliemia";
        if ([v isEqualToString:@"hypokalemia"] && ([ex containsObject:@"hyperkalemia"] || [ex containsObject:@"hyperkalemia_severe"])) return @"ipo- e iperkaliemia non stanno insieme";
        if (([v isEqualToString:@"hyperkalemia"] || [v isEqualToString:@"hyperkalemia_severe"]) && [ex containsObject:@"hypokalemia"]) return @"ipo- e iperkaliemia non stanno insieme";
    }
    return nil;
}
NSString *CtlEcgErrIt(NSString *t) {
    if (!t) return @"comando non eseguito";
    if ([t containsString:@"wpw cannot be combined with a bundle"]) return @"la preeccitazione (WPW) non si combina con un blocco di branca";
    if ([t containsString:@"wpw cannot be combined with an AV"]) return @"la preeccitazione (WPW) non si combina con un blocco AV";
    if ([t containsString:@"hyperkalemia or hyperkalemia_severe"]) return @"scegli iperkaliemia oppure iperkaliemia grave";
    if ([t containsString:@"mutually exclusive"]) return @"ipo- e iperkaliemia non stanno insieme";
    return [t stringByReplacingOccurrencesOfString:@"Non eseguito: " withString:@""];
}

#pragma mark - Pannello

@implementation CtlEcgPanel {
    UIView *_v; CGFloat _W; CtlMorph *(^_now)(void); CtlMorph *(^_eff)(void); void (^_pick)(id, NSString *, CtlButton *); BOOL _showInterp; void (^_onInterp)(BOOL);
    NSMutableArray<NSArray *> *_opt;          // @[gruppo, valore, tasto]
    UIView *_mmRow, *_prRow, *_escRow; UILabel *_mmLabel, *_prLabel, *_whyL;
    CtlButton *_mmMinus, *_mmPlus, *_prMinus, *_prPlus; NSMutableDictionary<NSString *, CtlButton *> *_escBtns;
}
- (instancetype)initWithView:(UIView *)v width:(CGFloat)W now:(CtlMorph *(^)(void))now eff:(CtlMorph *(^)(void))eff
                        pick:(void (^)(id, NSString *, CtlButton *))pick showInterp:(BOOL)showInterp onInterp:(void (^)(BOOL))onInterp {
    if ((self = [super init])) {
        _v = v; _W = W; _now = [now copy]; _eff = [eff copy]; _pick = [pick copy]; _showInterp = showInterp; _onInterp = [onInterp copy];
        _buttons = [NSMutableArray array]; _opt = [NSMutableArray array]; _escBtns = [NSMutableDictionary dictionary];
    }
    return self;
}
static NSString *EscName(NSString *k) { return [k isEqualToString:@"ventricular"] ? @"Ventricolare · 35/min" : @"Giunzionale · 45/min"; }
- (CGFloat)build:(CGFloat)y0 {
    CGFloat y = y0, W = _W; __weak CtlEcgPanel *me = self;
    y = [self group:y title:@"TRATTO ST (territorio)" field:@"st" list:CtlEcgST() cols:3];
    {   // ampiezza nella derivazione più alterata (0 = di serie del quadro)
        UIView *r = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 48)]; [_v addSubview:r]; _mmRow = r;
        UILabel *t = CtlLabel(CGRectMake(0, 0, W - 250, 48), @"Ampiezza nella derivazione più alterata", 14, NO, CTL_INK2); t.numberOfLines = 2; t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.8; [r addSubview:t];
        _mmLabel = CtlLabel(CGRectMake(W - 186, 0, 122, 48), @"", 17, YES, CTL_INK); _mmLabel.textAlignment = NSTextAlignmentCenter; _mmLabel.adjustsFontSizeToFitWidth = YES; _mmLabel.minimumScaleFactor = 0.7; [r addSubview:_mmLabel];
        _mmMinus = [self stepBtn:r frame:CGRectMake(W - 244, 2, 56, 44) title:@"−" ident:@"ecg.mm.meno" action:^{ [me step:@"mm" dir:-1]; }];
        _mmPlus = [self stepBtn:r frame:CGRectMake(W - 56, 2, 56, 44) title:@"+" ident:@"ecg.mm.piu" action:^{ [me step:@"mm" dir:1]; }];
        y += 56;
    }
    y = [self group:y title:@"BLOCCHI DI BRANCA ED EMIBLOCCHI" field:@"bbb" list:CtlEcgBBB() cols:3];
    y = [self group:y title:@"BLOCCHI ATRIOVENTRICOLARI (la FC impostata resta quella dei ventricoli)" field:@"av_block" list:CtlEcgAV() cols:3];
    {   // PR del BAV 1°
        UIView *r = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 48)]; [_v addSubview:r]; _prRow = r;
        [r addSubview:CtlLabel(CGRectMake(0, 0, W - 250, 48), @"PR del BAV 1° grado", 14, NO, CTL_INK2)];
        _prLabel = CtlLabel(CGRectMake(W - 186, 0, 122, 48), @"", 17, YES, CTL_INK); _prLabel.textAlignment = NSTextAlignmentCenter; _prLabel.adjustsFontSizeToFitWidth = YES; _prLabel.minimumScaleFactor = 0.7; [r addSubview:_prLabel];
        _prMinus = [self stepBtn:r frame:CGRectMake(W - 244, 2, 56, 44) title:@"−" ident:@"ecg.pr.meno" action:^{ [me step:@"pr" dir:-1]; }];
        _prPlus = [self stepBtn:r frame:CGRectMake(W - 56, 2, 56, 44) title:@"+" ident:@"ecg.pr.piu" action:^{ [me step:@"pr" dir:1]; }];
    }
    {   // scappamento del BAV 3° (stessa riga del PR: le due righe non si vedono mai insieme)
        UIView *r = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 48)]; [_v addSubview:r]; _escRow = r;
        [r addSubview:CtlLabel(CGRectMake(0, 0, 110, 48), @"Scappamento", 14, NO, CTL_INK2)];
        CGFloat bw = (W - 118 - 8) / 2;
        NSArray *ks = @[@"ventricular", @"junctional"];
        for (NSUInteger i = 0; i < 2; i++) {
            NSString *k = ks[i];
            CtlButton *b = [CtlButton buttonWithTitle:EscName(k) style:CtlButtonQuiet color:nil frame:CGRectMake(118 + i * (bw + 8), 0, bw, 48) target:nil action:nil];
            b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; b.maxLines = 1; b.accessibilityIdentifier = [@"ecg.escape." stringByAppendingString:k];
            __weak CtlButton *wb = b;
            b.onTap = ^{ CtlEcgPanel *s = me; if (s && ![s->_eff().esc isEqualToString:k]) s->_pick(@{@"escape": k}, [@"esc_" stringByAppendingString:k], wb); };
            [r addSubview:b]; _escBtns[k] = b; [_buttons addObject:b];
        }
        y += 56;
    }
    y = [self group:y title:@"ALTRE ALTERAZIONI (anche più di una)" field:@"extra" list:CtlEcgExtra() cols:3];
    _whyL = CtlLabel(CGRectMake(0, y, W, 34), @"", 12, NO, CTL_INK2); _whyL.numberOfLines = 2; _whyL.adjustsFontSizeToFitWidth = YES; _whyL.minimumScaleFactor = 0.8;
    [_v addSubview:_whyL]; y += 38;
    if (_showInterp) {
        UIView *r = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 56)]; r.backgroundColor = CTL_CARD2; r.layer.cornerRadius = 10; [_v addSubview:r];
        [r addSubview:CtlLabel(CGRectMake(14, 6, W - 100, 22), @"Interpretazione automatica sul 12D", 15, NO, CTL_INK)];
        UILabel *d = CtlLabel(CGRectMake(14, 28, W - 100, 20), @"il referto stampato sulla carta a 12 derivazioni", 11.5, NO, CTL_INK3);
        d.adjustsFontSizeToFitWidth = YES; d.minimumScaleFactor = 0.8; [r addSubview:d];
        UISwitch *s = [[UISwitch alloc] initWithFrame:CGRectMake(W - 65, 12, 51, 31)]; s.onTintColor = CTL_TINT; s.accessibilityIdentifier = @"ecg.interp"; [r addSubview:s]; _interpSw = s;
        [s addTarget:self action:@selector(interpChanged:) forControlEvents:UIControlEventValueChanged];
        y += 64;
    }
    _height = y - y0;
    return y;
}
- (void)interpChanged:(UISwitch *)s { if (_onInterp) _onInterp(s.on); }
- (CtlButton *)stepBtn:(UIView *)r frame:(CGRect)f title:(NSString *)t ident:(NSString *)ident action:(void (^)(void))a {
    CtlButton *b = [CtlButton buttonWithTitle:t style:CtlButtonQuiet color:nil frame:f target:nil action:nil]; b.titleLabel.font = [UIFont systemFontOfSize:CtlFS(24)]; b.maxLines = 1;
    b.accessibilityIdentifier = ident; b.onTap = a; [r addSubview:b]; [_buttons addObject:b]; return b;
}
- (void)step:(NSString *)k dir:(int)dir {
    CtlMorph *e = _eff();
    if ([k isEqualToString:@"mm"]) {
        static const double vals[] = {0, 0.5, 1, 1.5, 2, 2.5, 3, 4, 5, 6, 8}; const int nv = 11;
        int i = 0; for (int j = 0; j < nv; j++) if (fabs(vals[j] - e.stMm) < 0.01) { i = j; break; }
        int n = MAX(0, MIN(nv - 1, i + dir)); if (n == i) return;
        _pick(@{@"st_mm": vals[n] > 0 ? @(vals[n]) : [NSNull null]}, @"mm", dir < 0 ? _mmMinus : _mmPlus);
    } else {
        NSInteger cur = e.pr > 0 ? e.pr : 280;
        NSInteger n = MAX(210, MIN(400, cur + dir * 10)); if (n == cur && e.pr > 0) return;
        _pick(@{@"pr_ms": @(n)}, @"pr", dir < 0 ? _prMinus : _prPlus);
    }
}
- (CGFloat)group:(CGFloat)y0 title:(NSString *)title field:(NSString *)f list:(NSArray *)list cols:(NSInteger)cols {
    CGFloat y = y0, W = _W;
    UILabel *t = CtlLabel(CGRectMake(0, y, W, 16), title, 11, YES, CTL_INK2); t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.8; [_v addSubview:t]; y += 20;
    // ogni voce ha la sua miniatura (derivazione tipica o striscia di ritmo): tasti alti 88 con il nome sotto
    CGFloat bw = (W - (cols - 1) * 8) / cols, th = 40, bh = 88;
    __weak CtlEcgPanel *me = self;
    for (NSUInteger i = 0; i < list.count; i++) {
        NSString *val = list[i][0];
        CtlButton *b = [CtlButton buttonWithTitle:list[i][1] style:CtlButtonQuiet color:nil frame:CGRectMake((i % cols) * (bw + 8), y + (i / cols) * (bh + 6), bw, bh) target:nil action:nil];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; b.minFont = 10; b.accessibilityIdentifier = [NSString stringWithFormat:@"ecg.%@.%@", f, val];
        CtlEcgThumbSpec *sp = CtlEcgThumb(f, val, bw - 10, th);
        if (sp) {
            UIImageView *iv = [b setThumb:sp.image height:th];
            for (NSArray *lb in sp.labels) { UILabel *ll = CtlLabel(CGRectMake([lb[1] doubleValue] * (bw - 10), 1, 30, 12), lb[0], 9, YES, CTL_THUMB_LABEL); ll.tag = 4243; [iv addSubview:ll]; }      // 4243: testo sulla miniatura (l'audit non ne vede il fondo)
        }
        __weak CtlButton *wb = b;
        b.onTap = ^{ [me tapped:f value:val button:wb]; };
        [_v addSubview:b]; [_opt addObject:@[f, val, b]]; [_buttons addObject:b];
    }
    return y + ((list.count + cols - 1) / cols) * (bh + 6) + 8;
}
- (void)tapped:(NSString *)f value:(NSString *)value button:(CtlButton *)b {
    CtlMorph *e = _eff();
    if (CtlEcgWhy(e, f, value)) return;
    if ([f isEqualToString:@"extra"]) {
        NSMutableArray *ex = [e.extra mutableCopy]; if ([ex containsObject:value]) [ex removeObject:value]; else [ex addObject:value];
        NSMutableArray *ord = [NSMutableArray array]; for (NSArray *o in CtlEcgExtra()) if ([ex containsObject:o[0]]) [ord addObject:o[0]];
        _pick(@{@"extra": ord}, [@"extra_" stringByAppendingString:value], b);
    } else {
        if ([[e get:f] isEqualToString:value]) return;
        _pick(@{f: value}, [NSString stringWithFormat:@"%@_%@", f, value], b);
    }
}
- (void)refresh:(BOOL)locked {
    CtlMorph *n = _now(), *e = _eff();
    NSMutableArray *whys = [NSMutableArray array];
    for (NSArray *o in _opt) {
        NSString *f = o[0], *value = o[1]; CtlButton *b = o[2];
        BOOL isEx = [f isEqualToString:@"extra"];
        BOOL cur = isEx ? [n.extra containsObject:value] : [[n get:f] isEqualToString:value];
        BOOL want = isEx ? [e.extra containsObject:value] : [[e get:f] isEqualToString:value];
        NSString *why = CtlEcgWhy(e, f, value);
        if (why && ![whys containsObject:why]) [whys addObject:why];
        b.enabled = why == nil;
        [b setStyle:cur ? CtlButtonChosen : CtlButtonQuiet color:CTL_TINT];
        BOOL pend = want != cur;
        b.layer.borderWidth = pend ? 2 : (cur ? CTL_T(0, 1.5) : CTL_T(1, 0));      // chiaro: filo solo sulla scelta e sull'attesa
        b.layer.borderColor = (pend ? CTL_YELLOW_FILL : (cur && CtlLight ? [CTL_TINT colorWithAlphaComponent:0.7] : CTL_HAIR(0.08))).CGColor;
        NSArray *list = [f isEqualToString:@"st"] ? CtlEcgST() : ([f isEqualToString:@"bbb"] ? CtlEcgBBB() : ([f isEqualToString:@"av_block"] ? CtlEcgAV() : CtlEcgExtra()));
        NSString *tt = [NSString stringWithFormat:@"%@%@", cur ? (isEx ? @"✓ " : @"● ") : @"", CtlEcgName(list, value)];
        if (![[b titleForState:UIControlStateNormal] isEqualToString:tt]) [b setTitle:tt forState:UIControlStateNormal];
        if (locked) [b setTag:nil fill:CTL_AMBER icon:@"lock"]; else if (pend) [b setTag:want ? @"IN ATTESA" : @"TOLTA" fill:CTL_YELLOW icon:nil]; else [b setTag:nil fill:nil icon:nil];
    }
    BOOL noSt = [e.st isEqualToString:@"none"];
    _mmRow.alpha = noSt ? 0.4 : 1; _mmRow.userInteractionEnabled = !noSt;
    _mmLabel.text = noSt ? @"—" : (e.stMm > 0 ? [CtlEcgTrimNum(e.stMm) stringByAppendingString:@" mm"] : @"di serie");
    _prRow.hidden = ![e.av isEqualToString:@"first"]; _escRow.hidden = ![e.av isEqualToString:@"third"];
    _prLabel.text = [NSString stringWithFormat:@"%ld ms%@", (long)(e.pr > 0 ? e.pr : 280), e.pr > 0 ? @"" : @" (serie)"];
    for (NSString *k in _escBtns) {
        CtlButton *b = _escBtns[k];
        BOOL on = [e.esc isEqualToString:k], curOn = [n.av isEqualToString:@"third"] && [n.esc isEqualToString:k];
        [b setStyle:curOn ? CtlButtonChosen : CtlButtonQuiet color:CTL_TINT];
        b.layer.borderWidth = on != curOn ? 2 : (curOn ? 1.5 : CTL_T(1, 0)); b.layer.borderColor = (on != curOn ? CTL_YELLOW_FILL : (curOn && CtlLight ? [CTL_TINT colorWithAlphaComponent:0.7] : CTL_HAIR(0.08))).CGColor;
        NSString *tt = [NSString stringWithFormat:@"%@%@", curOn ? @"● " : @"", EscName(k)];
        if (![[b titleForState:UIControlStateNormal] isEqualToString:tt]) [b setTitle:tt forState:UIControlStateNormal];
        if (locked) [b setTag:nil fill:CTL_AMBER icon:@"lock"]; else [b setTag:nil fill:nil icon:nil];
    }
    for (CtlButton *b in @[_mmMinus, _mmPlus, _prMinus, _prPlus]) { if (locked) [b setTag:nil fill:CTL_AMBER icon:@"lock"]; else [b setTag:nil fill:nil icon:nil]; }
    _whyL.text = whys.count ? [NSString stringWithFormat:@"Spente: %@.", [whys componentsJoinedByString:@"; "]] : @"";
    if (_interpSw && _interpSw.on != n.interp) [_interpSw setOn:n.interp animated:NO];
}
@end

#pragma mark - Finestra della fase

@implementation CtlEcgPicker { CtlMorph *_mm, *_current; CtlEcgPanel *_panel; UILabel *_sumL; }
- (instancetype)initWithInitial:(id)initial current:(CtlMorph *)current {
    if ((self = [super init])) { _mm = CtlEcgParse(initial); _current = current ?: [CtlMorph normal]; }
    return self;
}
- (BOOL)prefersStatusBarHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = CTL_BG;
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    if (W < H) { CGFloat t = W; W = H; H = t; }
    CtlButton *cancel = [CtlButton buttonWithTitle:@"Annulla" style:CtlButtonQuiet color:nil frame:CGRectMake(16, 12, 120, 48) target:self action:@selector(cancelTapped)];
    cancel.accessibilityIdentifier = @"edecg.cancel"; [self.view addSubview:cancel];
    UILabel *tl = CtlLabel(CGRectMake(152, 12, W - 152 - 380, 48), @"Morfologia ECG della fase", 22, YES, CTL_INK); tl.adjustsFontSizeToFitWidth = YES; tl.minimumScaleFactor = 0.75; [self.view addSubview:tl];
    CtlButton *snap = [CtlButton buttonWithTitle:@"Come il paziente adesso" style:CtlButtonTinted color:CTL_GREEN frame:CGRectMake(W - 16 - 170 - 12 - 220, 12, 220, 48) target:self action:@selector(snapTapped)];
    snap.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; snap.accessibilityIdentifier = @"edecg.snap"; [self.view addSubview:snap];
    CtlButton *done = [CtlButton buttonWithTitle:@"Fatto" style:CtlButtonFilled color:CTL_TINT frame:CGRectMake(W - 16 - 170, 12, 170, 48) target:self action:@selector(doneTapped)];
    done.accessibilityIdentifier = @"edecg.done"; [self.view addSubview:done];
    _sumL = CtlLabel(CGRectMake(16, 66, W - 32, 22), @"", 15, YES, CTL_INK2); _sumL.adjustsFontSizeToFitWidth = YES; _sumL.minimumScaleFactor = 0.8; [self.view addSubview:_sumL];
    UIView *card = CtlCard(CGRectMake(16, 94, W - 32, H - 94 - 12)); card.clipsToBounds = YES; [self.view addSubview:card];
    CtlScrollView *sc = [[CtlScrollView alloc] initWithFrame:CGRectMake(16, 12, W - 64, H - 94 - 12 - 24)]; sc.indicatorStyle = CTL_SCROLL_IND; [card addSubview:sc];
    CGFloat pw = W - 64 - 8;
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, pw, 10)]; [sc addSubview:v];
    __weak CtlEcgPicker *me = self;
    _panel = [[CtlEcgPanel alloc] initWithView:v width:pw now:^CtlMorph *{ CtlEcgPicker *s = me; return s ? s->_mm : [CtlMorph normal]; } eff:^CtlMorph *{ CtlEcgPicker *s = me; return s ? s->_mm : [CtlMorph normal]; }
                                          pick:^(id part, NSString *key, CtlButton *b) { CtlEcgPicker *s = me; if (!s) return; s->_mm = CtlEcgMerge(s->_mm, part); [s refresh]; }
                                    showInterp:NO onInterp:nil];
    CGFloat y = [_panel build:0];
    v.frame = CGRectMake(0, 0, pw, y + 8); sc.contentSize = CGSizeMake(sc.bounds.size.width, y + 8);
    [self refresh];
}
- (void)cancelTapped { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)snapTapped { _mm = [_current copyWith:^(NSMutableDictionary *f) { f[@"interp"] = @YES; }]; [self refresh]; }
- (void)doneTapped { if (self.onDone) self.onDone(CtlEcgPayload(_mm)); [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)refresh {
    [_panel refresh:NO];
    _sumL.text = [@"In questa fase l'ECG diventa: " stringByAppendingString:_mm.isNormal ? @"normale" : CtlEcgShort(_mm, YES)];
}
@end
