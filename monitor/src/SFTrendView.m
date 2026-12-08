// similFranz Monitor — Trend, tocco lungo e aiuti delle funzioni cliniche (porting di SFTrendView.kt).
#import "SFTrendView.h"
#import "SimulationState.h"
#import "SFCompat.h"
#import <objc/runtime.h>

@implementation SFTrendPalette
+ (instancetype)icu {
    SFTrendPalette *p = [SFTrendPalette new];
    p.bg = [UIColor colorWithWhite:0 alpha:0.92]; p.panel = [UIColor colorWithWhite:0.07 alpha:1]; p.text = [UIColor colorWithWhite:0.92 alpha:1];
    p.sub = [UIColor colorWithWhite:0.55 alpha:1]; p.grid = [UIColor colorWithWhite:0.20 alpha:1]; p.accent = [UIColor colorWithRed:0.55 green:0.80 blue:1.0 alpha:1];
    p.hr = [UIColor colorWithRed:0.20 green:1.00 blue:0.35 alpha:1]; p.spo2 = [UIColor colorWithRed:0.20 green:0.90 blue:1.00 alpha:1];
    p.art = [UIColor colorWithRed:1.00 green:0.23 blue:0.19 alpha:1]; p.nibp = [UIColor colorWithRed:0.94 green:0.33 blue:0.48 alpha:1];
    p.co2 = [UIColor colorWithRed:1.00 green:0.88 blue:0.20 alpha:1]; p.rr = [UIColor colorWithWhite:0.92 alpha:1];
    p.temp = [UIColor colorWithRed:0.80 green:0.62 blue:1.00 alpha:1]; p.cvp = [UIColor colorWithRed:0.40 green:0.65 blue:1.00 alpha:1];
    return p;
}
@end

NSArray<NSDictionary *> *SFTrendRows(SimulationState *state, double since, NSInteger step) {
    SEL s = NSSelectorFromString(@"trendSince:step:");
    if (![state respondsToSelector:s]) return @[];
    id r = ((id (*)(id, SEL, double, NSInteger))objc_msgSend)(state, s, since, step);
    return [r isKindOfClass:[NSArray class]] ? r : @[];
}

static NSNumber *N(NSDictionary *r, NSString *k) { id v = r[k]; return [v isKindOfClass:[NSNumber class]] ? v : nil; }
static NSString *F0(NSNumber *v) { return (v && v.doubleValue >= 0) ? [NSString stringWithFormat:@"%ld", (long)lround(v.doubleValue)] : @"---"; }
static NSString *F1(NSNumber *v) { return (v && v.doubleValue >= 0) ? [[NSString stringWithFormat:@"%.1f", v.doubleValue] stringByReplacingOccurrencesOfString:@"." withString:@","] : @"---"; }
static NSString *MMSS(double t) { long s = (long)t; return [NSString stringWithFormat:@"%02ld:%02ld", s / 60, s % 60]; }

static void DrawText(NSString *t, CGRect r, UIFont *f, UIColor *c, NSTextAlignment a) {
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new]; ps.alignment = a; ps.lineBreakMode = NSLineBreakByTruncatingTail;
    [t drawInRect:r withAttributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: c, NSParagraphStyleAttributeName: ps}];
}

@implementation SFTrendView {
    __weak SimulationState *_state; SFTrendPalette *_pal; void (^_onClose)(void);
    BOOL _graph; NSInteger _step; NSArray<NSDictionary *> *_rows; NSTimer *_timer;
    NSMutableDictionary<NSString *, UIButton *> *_keys; CGRect _body; NSDateFormatter *_hm;
}

- (instancetype)initWithFrame:(CGRect)frame state:(SimulationState *)state palette:(SFTrendPalette *)pal onClose:(void (^)(void))onClose {
    if ((self = [super initWithFrame:frame])) {
        _state = state; _pal = pal ?: [SFTrendPalette icu]; _onClose = [onClose copy]; _step = 300; _rows = @[];
        _keys = [NSMutableDictionary dictionary];
        _hm = [NSDateFormatter new]; _hm.dateFormat = @"HH:mm";
        _body = CGRectMake(14, 64, frame.size.width - 28, frame.size.height - 78);
        self.backgroundColor = _pal.bg; self.opaque = NO;
        self.layer.cornerRadius = 6; self.layer.borderWidth = 1.5; self.layer.borderColor = _pal.grid.CGColor;
        self.contentMode = UIViewContentModeRedraw;
        UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(16, 12, 110, 36)]; t.text = @"Trend"; t.font = [UIFont boldSystemFontOfSize:24];
        t.textColor = _pal.text; t.backgroundColor = [UIColor clearColor]; [self addSubview:t];
        CGFloat x = 130;
        for (NSArray *k in @[@[@"T-TAB", @"Tabella"], @[@"T-GRA", @"Grafico"], @[@"T-1", @"1 min"], @[@"T-5", @"5 min"], @[@"T-15", @"15 min"]]) {
            BOOL wide = [k[0] isEqualToString:@"T-TAB"] || [k[0] isEqualToString:@"T-GRA"];
            UIButton *b = [self key:k[0] title:k[1] frame:CGRectMake(x, 10, wide ? 110 : 84, 42)];
            x += b.frame.size.width + 8; if ([k[0] isEqualToString:@"T-GRA"]) x += 16;
        }
        [self key:@"T-CHIUDI" title:@"Chiudi" frame:CGRectMake(frame.size.width - 136, 10, 120, 42)];
        [self refresh];
        _timer = [NSTimer scheduledTimerWithTimeInterval:5.0 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
    }
    return self;
}
- (UIButton *)key:(NSString *)name title:(NSString *)title frame:(CGRect)f {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = f; [b setTitle:title forState:UIControlStateNormal]; [b setTitleColor:_pal.text forState:UIControlStateNormal];
    [b setTitleColor:_pal.sub forState:UIControlStateHighlighted];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:17]; b.accessibilityIdentifier = name;
    b.layer.cornerRadius = 5; b.layer.borderWidth = 1.2; b.layer.borderColor = _pal.sub.CGColor;
    [b addTarget:self action:@selector(keyTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:b]; _keys[name] = b;
    return b;
}
- (void)keyTapped:(UIButton *)b { [self tap:b.accessibilityIdentifier]; }
- (void)markKeys {
    for (NSString *k in _keys) {
        UIButton *b = _keys[k];
        BOOL sel = ([k isEqualToString:@"T-TAB"] && !_graph) || ([k isEqualToString:@"T-GRA"] && _graph) || ([k isEqualToString:@"T-1"] && _step == 60)
                || ([k isEqualToString:@"T-5"] && _step == 300) || ([k isEqualToString:@"T-15"] && _step == 900);
        b.layer.backgroundColor = (sel ? [_pal.accent colorWithAlphaComponent:0.30] : [UIColor clearColor]).CGColor;
        b.layer.borderColor = (sel ? _pal.accent : _pal.sub).CGColor;
    }
}
- (void)tap:(NSString *)k {
    if ([k isEqualToString:@"T-TAB"]) _graph = NO; else if ([k isEqualToString:@"T-GRA"]) _graph = YES;
    else if ([k isEqualToString:@"T-1"]) _step = 60; else if ([k isEqualToString:@"T-5"]) _step = 300; else if ([k isEqualToString:@"T-15"]) _step = 900;
    else if ([k isEqualToString:@"T-CHIUDI"]) { [self close]; return; }
    [self refresh];
}
- (void)close { [_timer invalidate]; _timer = nil; [self removeFromSuperview]; if (_onClose) _onClose(); _onClose = nil; }
- (void)refresh {
    if (!self.superview && _rows.count) { [_timer invalidate]; _timer = nil; return; }
    SimulationState *st = _state; if (!st) return;
    double now = [st snapshot].scenarioTime;
    if (_graph) _rows = SFTrendRows(st, MAX(0, now - _step * 24.0), _step >= 300 ? _step / 30 : 0);
    else {
        NSMutableArray *t = [SFTrendRows(st, 0, _step) mutableCopy];
        NSDictionary *last = SFTrendRows(st, MAX(0, now - 10), 0).lastObject;          // + la riga di adesso
        if (last && ![t.lastObject[@"t"] isEqual:last[@"t"]]) [t addObject:last];
        _rows = t;
    }
    [self markKeys]; [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    [_pal.panel setFill]; CGContextFillRect(c, _body);
    if (!_rows.count) {
        NSString *msg = [_state respondsToSelector:NSSelectorFromString(@"trendSince:step:")]
            ? @"Nessun dato: il trend si registra a scenario avviato (un campione ogni 5 s)." : @"Trend non disponibile in questa versione del monitor.";
        DrawText(msg, CGRectMake(_body.origin.x, CGRectGetMidY(_body) - 14, _body.size.width, 28), [UIFont systemFontOfSize:18], _pal.sub, NSTextAlignmentCenter);
        return;
    }
    if (_graph) [self drawGraph:c]; else [self drawTable:c];
}

- (void)drawTable:(CGContextRef)c {
    NSArray *cols = @[@[@"Ora", @96, _pal.text], @[@"FC", @64, _pal.hr], @[@"SpO2", @64, _pal.spo2], @[@"ART S/D (M)", @150, _pal.art],
                      @[@"NIBP S/D (M)", @150, _pal.nibp], @[@"FR", @56, _pal.rr], @[@"EtCO2", @70, _pal.co2], @[@"T1", @64, _pal.temp],
                      @[@"T2", @64, _pal.temp], @[@"PVC", @60, _pal.cvp]];
    NSDictionary *needKey = @{@"ART S/D (M)": @"art_s", @"NIBP S/D (M)": @"nibp_s", @"T1": @"temp", @"T2": @"temp2", @"PVC": @"cvp"};
    NSMutableArray *used = [NSMutableArray array];
    for (NSArray *col in cols) {
        NSString *k = needKey[col[0]];
        if (!k) { [used addObject:col]; continue; }
        for (NSDictionary *r in _rows) if (N(r, k)) { [used addObject:col]; break; }
    }
    CGFloat totW = 0; for (NSArray *u in used) totW += [u[1] doubleValue];
    CGFloat k = MIN(1.6, (_body.size.width - 12) / totW);
    UIFont *fH = [UIFont boldSystemFontOfSize:15], *fV = [UIFont systemFontOfSize:18], *fT = [UIFont systemFontOfSize:14];
    CGFloat x = _body.origin.x + 6, y0 = _body.origin.y + 6;
    for (NSArray *u in used) { DrawText(u[0], CGRectMake(x, y0, [u[1] doubleValue] * k, 22), fH, u[2], NSTextAlignmentCenter); x += [u[1] doubleValue] * k; }
    [_pal.grid setFill]; CGContextFillRect(c, CGRectMake(_body.origin.x + 4, y0 + 26, _body.size.width - 8, 1));
    CGFloat rh = 27; NSInteger maxRows = (NSInteger)floor((_body.size.height - 40 - 22) / rh);
    CGFloat y = y0 + 32;
    NSInteger shown = 0;
    for (NSDictionary *r in [_rows reverseObjectEnumerator]) {                       // la più recente in alto
        if (shown++ >= maxRows) break;
        x = _body.origin.x + 6;
        for (NSArray *u in used) {
            NSString *h = u[0], *t = @"";
            if ([h isEqualToString:@"Ora"]) { NSNumber *w = N(r, @"w"); t = [MMSS(N(r, @"t").doubleValue) stringByAppendingFormat:@"  %@", w ? [_hm stringFromDate:[NSDate dateWithTimeIntervalSince1970:w.doubleValue]] : @""]; }
            else if ([h isEqualToString:@"FC"]) t = F0(N(r, @"hr")); else if ([h isEqualToString:@"SpO2"]) t = F0(N(r, @"spo2"));
            else if ([h isEqualToString:@"FR"]) t = F0(N(r, @"rr")); else if ([h isEqualToString:@"EtCO2"]) t = F0(N(r, @"etco2")); else if ([h isEqualToString:@"PVC"]) t = F0(N(r, @"cvp"));
            else if ([h hasPrefix:@"ART"]) t = N(r, @"art_s") ? [NSString stringWithFormat:@"%@/%@ (%@)", F0(N(r, @"art_s")), F0(N(r, @"art_d")), F0(N(r, @"art_m"))] : @"---";
            else if ([h hasPrefix:@"NIBP"]) t = N(r, @"nibp_s") ? [NSString stringWithFormat:@"%@/%@ (%@)", F0(N(r, @"nibp_s")), F0(N(r, @"nibp_d")), F0(N(r, @"nibp_m"))] : @"---";
            else if ([h isEqualToString:@"T1"]) t = F1(N(r, @"temp")); else if ([h isEqualToString:@"T2"]) t = F1(N(r, @"temp2"));
            BOOL ora = [h isEqualToString:@"Ora"];
            DrawText(t, CGRectMake(x, y + (ora ? 3 : 0), [u[1] doubleValue] * k, rh - 4), ora ? fT : fV, ora ? _pal.sub : u[2], NSTextAlignmentCenter);
            x += [u[1] doubleValue] * k;
        }
        y += rh;
    }
    DrawText([NSString stringWithFormat:@"Una riga ogni %ld min · la più recente in alto · tempo di scenario e ora", (long)(_step / 60)],
             CGRectMake(_body.origin.x, CGRectGetMaxY(_body) - 22, _body.size.width - 8, 18), [UIFont systemFontOfSize:12], _pal.sub, NSTextAlignmentRight);
}

- (void)drawGraph:(CGContextRef)c {
    double span = _step * 24.0;
    double tEnd = MAX(span, N(_rows.lastObject, @"t").doubleValue), tStart = tEnd - span;
    // strisce: titolo, minimo, massimo, serie [chiave, colore, punti]
    NSMutableArray *strips = [NSMutableArray arrayWithArray:@[
        @[@"FC 1/min", @0, @200, @[@[@"hr", _pal.hr, @NO]]],
        @[@"SpO2 %", @60, @100, @[@[@"spo2", _pal.spo2, @NO]]],
        @[@"PA mmHg", @0, @200, @[@[@"art_s", _pal.art, @NO], @[@"art_m", _pal.art, @NO], @[@"art_d", _pal.art, @NO], @[@"nibp_s", _pal.nibp, @YES], @[@"nibp_d", _pal.nibp, @YES]]],
        @[@"FR · EtCO2", @0, @60, @[@[@"rr", _pal.rr, @NO], @[@"etco2", _pal.co2, @NO]]]]];
    BOOL anyT = NO, anyC = NO; for (NSDictionary *r in _rows) { if (N(r, @"temp") || N(r, @"temp2")) anyT = YES; if (N(r, @"cvp")) anyC = YES; }
    if (anyT) [strips addObject:@[@"T °C", @34, @41, @[@[@"temp", _pal.temp, @NO], @[@"temp2", _pal.cvp, @NO]]]];
    if (anyC) [strips addObject:@[@"PVC mmHg", @0, @30, @[@[@"cvp", _pal.cvp, @NO]]]];
    CGFloat axisW = 96, gx = _body.origin.x + axisW, gw = _body.size.width - axisW - 10;
    CGFloat sh = (_body.size.height - 30) / strips.count;
    UIFont *fT = [UIFont boldSystemFontOfSize:14], *fS = [UIFont systemFontOfSize:11];
    NSDictionary *last = _rows.lastObject;
    for (NSUInteger i = 0; i < strips.count; i++) {
        NSArray *st = strips[i]; double lo = [st[1] doubleValue], hi = [st[2] doubleValue]; NSArray *series = st[3];
        CGFloat y = _body.origin.y + i * sh + 4, h = sh - 10;
        DrawText(st[0], CGRectMake(_body.origin.x + 6, y, axisW - 10, 18), fT, series[0][1], NSTextAlignmentLeft);
        DrawText(F0(st[2]), CGRectMake(_body.origin.x + 6, y + 18, axisW - 14, 14), fS, _pal.sub, NSTextAlignmentRight);
        DrawText(F0(st[1]), CGRectMake(_body.origin.x + 6, y + h - 14, axisW - 14, 14), fS, _pal.sub, NSTextAlignmentRight);
        [_pal.grid setStroke]; CGContextSetLineWidth(c, 1); CGContextStrokeRect(c, CGRectMake(gx, y, gw, h));
        NSMutableArray *lt = [NSMutableArray array];
        for (NSArray *se in series) if (![se[2] boolValue] && N(last, se[0])) [lt addObject:[se[0] hasPrefix:@"temp"] ? F1(N(last, se[0])) : F0(N(last, se[0]))];
        if (lt.count) DrawText([lt componentsJoinedByString:@" / "], CGRectMake(_body.origin.x + 6, y + h / 2 - 9, axisW - 14, 18), [UIFont boldSystemFontOfSize:15], _pal.text, NSTextAlignmentRight);
        for (NSArray *se in series) {
            UIColor *col = se[1]; BOOL dots = [se[2] boolValue];
            [col setStroke]; [col setFill]; CGContextSetLineWidth(c, [se[0] isEqualToString:@"art_m"] ? 1.2 : 2.0);
            BOOL pen = NO;
            for (NSDictionary *r in _rows) {
                NSNumber *v = N(r, se[0]); NSNumber *tn = N(r, @"t"); if (!tn) continue;
                double t = tn.doubleValue;
                CGFloat px = gx + (t - tStart) / span * gw;
                if (dots) {
                    if (v && [r[@"nibp_new"] boolValue]) { CGFloat py = y + h - (MIN(hi, MAX(lo, v.doubleValue)) - lo) / (hi - lo) * h; CGContextFillEllipseInRect(c, CGRectMake(px - 3.5, py - 3.5, 7, 7)); }
                    continue;
                }
                if (!v || t < tStart) { pen = NO; continue; }
                CGFloat py = y + h - (MIN(hi, MAX(lo, v.doubleValue)) - lo) / (hi - lo) * h;
                if (pen) CGContextAddLineToPoint(c, px, py); else CGContextMoveToPoint(c, px, py);
                pen = YES;
            }
            if (!dots) CGContextStrokePath(c);
        }
    }
    CGFloat ay = CGRectGetMaxY(_body) - 22;
    for (int k = 0; k <= 4; k++) { double t = tStart + span * k / 4; DrawText(t < 0 ? @"" : MMSS(t), CGRectMake(gx + gw * k / 4 - 40, ay, 80, 18), fS, _pal.sub, NSTextAlignmentCenter); }
    DrawText([NSString stringWithFormat:@"ultimi %ld min", (long)(span / 60)], CGRectMake(_body.origin.x + 4, ay, axisW, 18), fS, _pal.sub, NSTextAlignmentLeft);
}
@end

SFTrendView *SFTrendToggle(UIView *host, CGRect frame, SimulationState *state, SFTrendPalette *pal, SFTrendView *current, void (^onClose)(void)) {
    if (current) { [current close]; return nil; }
    SFTrendView *v = [[SFTrendView alloc] initWithFrame:frame state:state palette:pal onClose:onClose];
    [host addSubview:v];
    return v;
}

NSString *SFTechKindFor(NSString *param, SLSnapshot *s) {
    if ([param isEqualToString:@"spo2"]) return SFTech(s, @"spo2_probe_off") ? @"spo2_probe_off" : (SFBool(s, @"spo2SignalPoorSet", NO) ? @"spo2_signal" : nil);
    if ([param isEqualToString:@"ecg"] || [param isEqualToString:@"hr"] || [param isEqualToString:@"rr"])
        return SFTech(s, @"ecg_leads_off") ? @"ecg_leads_off" : (SFObj(s, @"ecgElectrodeOff") ? @"ecg_electrode" : (SFInt(s, @"ecgNoise", 0) > 0 ? @"ecg_noise" : nil));
    if ([param isEqualToString:@"nibp"]) return SFTech(s, @"nibp_cuff_error") ? @"nibp_cuff_error" : (SFTech(s, @"nibp_timeout") ? @"nibp_timeout" : nil);
    if ([param isEqualToString:@"etco2"] || [param isEqualToString:@"co2"]) return SFTech(s, @"etco2_occlusion") ? @"etco2_occlusion" : nil;
    if ([param isEqualToString:@"art"]) return (SFInt(s, @"artDamping", 0) != 0 || SFBool(s, @"artOccluded", NO)) ? @"art_line" : nil;
    return nil;
}
BOOL SFTryResolveTech(SimulationState *state, NSString *param) {
    NSString *k = SFTechKindFor(param, [state snapshot]);
    if (!k) return NO;
    return [state applyCommand:@{@"command": @"resolve_technical", @"value": @{@"kind": k}} error:NULL];
}
NSString *SFArtLineStatus(SLSnapshot *s) {
    if (!s.artConnected) return nil;
    if (SFBool(s, @"artZeroing", NO)) return @"ZERO IN CORSO";
    if (SFBool(s, @"artNeedsZero", NO)) return @"AZZERARE";
    if (SFBool(s, @"artOccluded", NO)) return @"VERIFICARE LINEA";
    return nil;
}

#pragma mark - Tocco lungo

@interface SFLongPressHelper : NSObject
@property (nonatomic, copy) void (^action)(void);
@property (nonatomic) NSTimeInterval seconds;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic) BOOL fired;
@end
@implementation SFLongPressHelper
- (void)down { [_timer invalidate]; _fired = NO; _timer = [NSTimer scheduledTimerWithTimeInterval:_seconds target:self selector:@selector(fire) userInfo:nil repeats:NO]; }
- (void)up { [_timer invalidate]; _timer = nil; }
- (void)fire { _timer = nil; _fired = YES; if (_action) _action(); }
@end
static char kSFLongKey;
void SFLongPressAttach(UIButton *b, NSTimeInterval seconds, void (^action)(void)) {
    SFLongPressHelper *h = [SFLongPressHelper new]; h.action = action; h.seconds = seconds > 0 ? seconds : 2.5;
    objc_setAssociatedObject(b, &kSFLongKey, h, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [b addTarget:h action:@selector(down) forControlEvents:UIControlEventTouchDown];
    [b addTarget:h action:@selector(up) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
}
BOOL SFLongPressFired(UIButton *b) {
    SFLongPressHelper *h = objc_getAssociatedObject(b, &kSFLongKey);
    BOOL f = h.fired; h.fired = NO; return f;
}
