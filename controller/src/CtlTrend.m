// similFranz Controller — trend dei parametri: grafico, tabella, riepilogo degli allarmi. Portato da CtlMancanti.kt (Android).
#import "CtlTrend.h"
#import "CtlUI.h"

static NSNumber *TNum(id v) { return [v isKindOfClass:[NSNumber class]] ? v : nil; }
static NSInteger TInt(id v) { return [v isKindOfClass:[NSNumber class]] ? [v integerValue] : ([v isKindOfClass:[NSString class]] ? [v integerValue] : 0); }
static NSString *TMMSS(NSInteger s) { return [NSString stringWithFormat:@"%02ld:%02ld", (long)(s / 60), (long)(s % 60)]; }
static void TText(NSString *t, CGRect r, UIFont *f, UIColor *c, NSTextAlignment al) {
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new]; ps.alignment = al; ps.lineBreakMode = NSLineBreakByTruncatingTail;
    [t drawInRect:r withAttributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: c, NSParagraphStyleAttributeName: ps}];
}

@implementation CtlTrendGraph
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) { self.backgroundColor = CTL_CARD2; self.layer.cornerRadius = 10; self.clipsToBounds = YES; self.contentMode = UIViewContentModeRedraw; }
    return self;
}
- (void)setRows:(NSArray<NSDictionary *> *)rows { _rows = [rows copy]; [self setNeedsDisplay]; }
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, L = 44, R = W - 10;
    UIFont *f = [UIFont systemFontOfSize:CtlFS(10)];
    if (_rows.count < 2) { TText(@"Il trend parte con «Avvia»: un punto ogni 5 s di scenario.", CGRectMake(0, H / 2 - 10, W, 20), [UIFont systemFontOfSize:CtlFS(13)], CTL_INK3, NSTextAlignmentCenter); return; }
    double t0 = TNum(_rows.firstObject[@"t"]).doubleValue, t1 = MAX(t0 + 1, TNum(_rows.lastObject[@"t"]).doubleValue);
    double (^X)(double) = ^double(double t) { return L + (R - L) * (t - t0) / (t1 - t0); };
    double lo[3] = {0, 70, 0}, hi[3] = {200, 100, 60}; NSArray *names = @[@"FC · PA", @"SpO₂", @"FR · EtCO₂"];
    CGFloat bh = (H - 22) / 3;
    for (int i = 0; i < 3; i++) {
        CGFloat top = 6 + i * bh, bot = top + bh - 8;
        CGContextSetStrokeColorWithColor(ctx, CTL_LINE.CGColor); CGContextSetLineWidth(ctx, 1); CGContextStrokeRect(ctx, CGRectMake(L, top, R - L, bot - top));
        TText(names[i], CGRectMake(4, top, L - 6, 13), f, CTL_INK2, NSTextAlignmentLeft);
        TText([NSString stringWithFormat:@"%.0f", hi[i]], CGRectMake(4, top + 13, L - 6, 13), f, CTL_INK3, NSTextAlignmentLeft);
        TText([NSString stringWithFormat:@"%.0f", lo[i]], CGRectMake(4, bot - 12, L - 6, 13), f, CTL_INK3, NSTextAlignmentLeft);
        double l0 = lo[i], h0 = hi[i];
        double (^Y)(double) = ^double(double v) { double k = (v - l0) / (h0 - l0); k = MAX(0, MIN(1, k)); return bot - (bot - top) * k; };
        void (^line)(NSString *, UIColor *, CGFloat) = ^(NSString *key, UIColor *c, CGFloat w) {
            CGContextSetStrokeColorWithColor(ctx, c.CGColor); CGContextSetLineWidth(ctx, w); CGContextBeginPath(ctx); BOOL on = NO;
            for (NSDictionary *r in self->_rows) {
                NSNumber *v = TNum(r[key]), *t = TNum(r[@"t"]); if (!t) continue;
                if (!v) { on = NO; continue; }
                if (!on) CGContextMoveToPoint(ctx, X(t.doubleValue), Y(v.doubleValue)); else CGContextAddLineToPoint(ctx, X(t.doubleValue), Y(v.doubleValue));
                on = YES;
            }
            CGContextStrokePath(ctx);
        };
        if (i == 0) {
            line(@"hr", CTL_HR, 2); line(@"art_s", CTL_BP, 2); line(@"art_d", CTL_BP, 1.2); line(@"art_m", [CTL_BP colorWithAlphaComponent:0.55], 1);
            CGContextSetFillColorWithColor(ctx, CTL_NIBP.CGColor);
            for (NSDictionary *r in _rows) {
                if (![r[@"nibp_new"] isEqual:@YES]) continue; NSNumber *t = TNum(r[@"t"]); if (!t) continue;
                for (NSString *k in @[@"nibp_s", @"nibp_d"]) { NSNumber *v = TNum(r[k]); if (v) CGContextFillEllipseInRect(ctx, CGRectMake(X(t.doubleValue) - 3, Y(v.doubleValue) - 3, 6, 6)); }
            }
        } else if (i == 1) line(@"spo2", CTL_SPO2, 2);
        else { line(@"rr", CTL_INK, 2); line(@"etco2", CTL_CO2, 2); }
    }
    TText(TMMSS((NSInteger)t0), CGRectMake(L, H - 16, 60, 14), f, CTL_INK3, NSTextAlignmentLeft);
    TText(TMMSS((NSInteger)t1), CGRectMake(R - 60, H - 16, 60, 14), f, CTL_INK3, NSTextAlignmentRight);
    TText(@"FC verde · ART rossa (S/D, PAM chiara) · NIBP punti rosa · SpO₂ azzurra · FR bianca · EtCO₂ gialla", CGRectMake(L + 60, H - 16, R - L - 120, 14), f, CTL_INK3, NSTextAlignmentCenter);
}
@end

NSArray<NSString *> *CtlTrendCols(void) { return @[@"Tempo", @"FC", @"SpO₂", @"ART S/D (PAM)", @"NIBP", @"FR", @"EtCO₂", @"T °C", @"PVC"]; }

static NSString *TN(id v) {
    if (!v || v == [NSNull null]) return @"—";
    if ([v isKindOfClass:[NSNumber class]]) { double d = [v doubleValue]; return d == floor(d) ? [NSString stringWithFormat:@"%lld", (long long)d] : [NSString stringWithFormat:@"%.1f", d]; }
    return [v description];
}
static BOOL THas(id v) { return v && v != [NSNull null]; }
static NSString *TPA(NSDictionary *r, NSString *p) {
    NSString *s = [p stringByAppendingString:@"_s"], *d = [p stringByAppendingString:@"_d"], *m = [p stringByAppendingString:@"_m"];
    return THas(r[s]) ? [NSString stringWithFormat:@"%@/%@ (%@)", TN(r[s]), TN(r[d]), TN(r[m])] : @"—";
}
NSArray<NSString *> *CtlTrendTableText(NSArray<NSDictionary *> *rows) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *r in rows) {
        if (![r isKindOfClass:[NSDictionary class]]) continue;
        NSString *nibp = [r[@"nibp_new"] isEqual:@YES] ? TPA(r, @"nibp") : (THas(r[@"nibp_s"]) ? [NSString stringWithFormat:@"(%@/%@)", TN(r[@"nibp_s"]), TN(r[@"nibp_d"])] : @"—");
        [out addObject:[@[TMMSS(TInt(r[@"t"])), TN(r[@"hr"]), TN(r[@"spo2"]), TPA(r, @"art"), nibp, TN(r[@"rr"]), TN(r[@"etco2"]), TN(r[@"temp"]), TN(r[@"cvp"])] componentsJoinedByString:@"\t"]];
    }
    return out;
}
NSString *CtlAlarmSummaryText(NSDictionary *al) {
    NSMutableArray *p = [NSMutableArray array];
    [p addObject:[NSString stringWithFormat:@"%ld alti · %ld medi · %ld tecnici", (long)TInt(al[@"high"]), (long)TInt(al[@"medium"]), (long)TInt(al[@"technical"])]];
    [p addObject:TInt(al[@"silenced"]) > 0 ? [NSString stringWithFormat:@"silenziati %ld volte, in media dopo %@ s (max %@ s)", (long)TInt(al[@"silenced"]), TN(al[@"mean_silence_s"]), TN(al[@"max_silence_s"])] : @"mai silenziati"];
    if (TInt(al[@"unanswered"]) > 0) [p addObject:[NSString stringWithFormat:@"%ld durati oltre 30 s senza risposta", (long)TInt(al[@"unanswered"])]];
    if (TInt(al[@"limits_changed"]) > 0) [p addObject:[NSString stringWithFormat:@"limiti cambiati %ld volte", (long)TInt(al[@"limits_changed"])]];
    if (TInt(al[@"alarms_disabled"]) > 0) [p addObject:[NSString stringWithFormat:@"%ld allarmi spenti", (long)TInt(al[@"alarms_disabled"])]];
    if (TInt(al[@"tech_resolved"]) > 0) [p addObject:[NSString stringWithFormat:@"%ld tecnici risolti col gesto", (long)TInt(al[@"tech_resolved"])]];
    if (TNum(al[@"first_high_at_s"])) [p addObject:[@"primo allarme alto a " stringByAppendingString:TMMSS(TInt(al[@"first_high_at_s"]))]];
    return [p componentsJoinedByString:@" · "];
}
