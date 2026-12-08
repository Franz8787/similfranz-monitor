// similFranz Monitor — carta del 12 derivazioni e trasmissione simulata (porting di SFEcg12View.kt + SFEcg12Tx.kt).
#import "SFEcg12View.h"
#import "SimulationState.h"
#import "WaveformEngine.h"
#import "SFCompat.h"
#import "SFLog.h"
#import <objc/message.h>

static NSArray<NSString *> *LeadNames(void) { return @[@"I", @"II", @"III", @"aVR", @"aVL", @"aVF", @"V1", @"V2", @"V3", @"V4", @"V5", @"V6"]; }

@implementation SFEcg12Record
- (instancetype)initWall:(int64_t)w hr:(NSInteger)hr interp:(NSString *)i morph:(NSString *)m electrodes:(BOOL)e {
    if ((self = [super init])) { _wallMs = w; _hr = hr; _interp = [i copy] ?: @""; _morph = [m copy] ?: @"normale"; _electrodes = e; _sent = [NSMutableArray array]; }
    return self;
}
- (NSString *)time { NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"HH:mm"; return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:_wallMs / 1000.0]]; }
@end

#pragma mark - Dati della carta

// la registrazione in forma semplice: 12 serie di float a fs Hz + misure e lettura
@interface SFEcg12Data : NSObject
@property (nonatomic) NSArray<NSData *> *leads; @property (nonatomic) double fs; @property (nonatomic) NSInteger hr;
@property (nonatomic) NSArray<NSNumber *> *paceAt; @property (nonatomic) NSDictionary *measures;
@property (nonatomic, copy) NSString *headline; @property (nonatomic) NSArray<NSString *> *lines; @property (nonatomic) BOOL electrodes;
@end
@implementation SFEcg12Data @end

static NSData *FloatsOf(id serie) {
    if ([serie isKindOfClass:[NSData class]]) return serie;
    if ([serie isKindOfClass:[NSArray class]]) {
        NSMutableData *d = [NSMutableData dataWithLength:[serie count] * sizeof(float)]; float *f = d.mutableBytes; NSUInteger i = 0;
        for (NSNumber *n in serie) f[i++] = n.floatValue;
        return d;
    }
    return nil;
}
static id KV(id o, NSString *k) { if (!o) return nil; @try { return [o valueForKey:k]; } @catch (NSException *e) { return nil; } }

static SFEcg12Data *Capture(WaveformEngine *engine, SLSnapshot *s) {
    SFEcg12Data *d = [SFEcg12Data new];
    SEL sel = NSSelectorFromString(@"capture12");
    id cap = [engine respondsToSelector:sel] ? ((id (*)(id, SEL))objc_msgSend)(engine, sel) : nil;
    if (cap) {
        NSMutableArray *L = [NSMutableArray array];
        for (id serie in (NSArray *)KV(cap, @"leads")) { NSData *f = FloatsOf(serie); if (f) [L addObject:f]; }
        if (L.count == 12) {
            d.leads = L; d.fs = [KV(cap, @"fs") doubleValue] ?: 250; d.hr = [KV(cap, @"hr") integerValue];
            d.paceAt = KV(cap, @"paceAt"); d.electrodes = KV(cap, @"electrodes") ? [KV(cap, @"electrodes") boolValue] : YES;
            id ms = KV(cap, @"measures");
            if (ms) { NSMutableDictionary *m = [NSMutableDictionary dictionary];
                for (NSString *k in @[@"prMs", @"qrsMs", @"qtMs", @"qtcMs", @"axisP", @"axisQrs", @"axisT"]) { id v = KV(ms, k); if (v) m[k] = v; }
                d.measures = m; }
            id rd = KV(cap, @"reading"); d.headline = KV(rd, @"headline"); d.lines = KV(rd, @"lines") ?: @[];
            return d;
        }
    }
    // ripiego finché il cuore non ha capture12: derivazioni periferiche da II e precordiali da V (stessi battiti del monitor)
    double fs = 250, t1 = s.clockNow, t0 = t1 - 10; NSInteger n = (NSInteger)(10 * fs);
    static const float kLimb[6] = {0.55f, 1.0f, 0.45f, -0.78f, 0.05f, 0.72f}, kPrec[6] = {-0.45f, -0.15f, 0.35f, 0.85f, 1.0f, 0.75f};
    NSMutableArray *L = [NSMutableArray array];
    NSMutableData *ii = [NSMutableData dataWithLength:n * sizeof(float)], *vv = [NSMutableData dataWithLength:n * sizeof(float)];
    float *pi = ii.mutableBytes, *pv = vv.mutableBytes;
    for (NSInteger k = 0; k < n; k++) { double t = t0 + k / fs; pi[k] = (float)[engine ecgAt:t lead:SLLeadII]; pv[k] = (float)[engine ecgAt:t lead:SLLeadV]; }
    for (int l = 0; l < 12; l++) {
        NSMutableData *x = [NSMutableData dataWithLength:n * sizeof(float)]; float *px = x.mutableBytes;
        const float *src = l < 6 ? pi : pv; float g = l < 6 ? kLimb[l] : kPrec[l - 6];
        for (NSInteger k = 0; k < n; k++) px[k] = src[k] * g;
        [L addObject:x];
    }
    d.leads = L; d.fs = fs; d.hr = s.ecgConnected ? SFInt(s, @"monDisplayedHeartRate", s.displayedHeartRate) : -1;
    d.paceAt = @[]; d.electrodes = s.ecgConnected; d.lines = @[];
    return d;
}

#pragma mark - Carta

#define HEAD 84.0
@implementation SFEcg12View {
    CGRect _paper; double _mmPt; UIImageView *_img; BOOL _closed; NSTimer *_front;
    void (^_onClose)(void); void (^_onTransmit)(void); SFEcg12Data *_d; SFEcg12Style _style; int64_t _wall;
}
- (instancetype)initWithFrame:(CGRect)frame data:(SFEcg12Data *)d style:(SFEcg12Style)style wall:(int64_t)wall
                      onClose:(void (^)(void))onClose onTransmit:(void (^)(void))onTransmit {
    if ((self = [super initWithFrame:frame])) {
        _d = d; _style = style; _wall = wall; _onClose = [onClose copy]; _onTransmit = [onTransmit copy];
        _mmPt = MIN((frame.size.height - 38 - HEAD - 18) / 150.0, (frame.size.width - 24 - 16) / 262.0);
        _paper = CGRectMake(floor((frame.size.width - (262 * _mmPt + 16)) / 2), 6, floor(262 * _mmPt + 16), ceil(HEAD + 150 * _mmPt + 18));
        self.backgroundColor = [UIColor colorWithWhite:0.06 alpha:1];
        UIView *wait = [[UIView alloc] initWithFrame:_paper]; wait.backgroundColor = [UIColor colorWithWhite:0.99 alpha:1]; [self addSubview:wait];
        UILabel *wl = [[UILabel alloc] initWithFrame:CGRectMake(0, _paper.size.height / 2 - 20, _paper.size.width, 40)];
        wl.text = @"Acquisizione 12 derivazioni…"; wl.textAlignment = NSTextAlignmentCenter; wl.font = [UIFont boldSystemFontOfSize:20];
        wl.textColor = [UIColor colorWithWhite:0.3 alpha:1]; [wait addSubview:wl];
        _img = [[UIImageView alloc] initWithFrame:_paper]; [self addSubview:_img];
        UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(_paper.origin.x, CGRectGetMaxY(_paper) + 4, _paper.size.width, 26)];
        hint.text = @"Tocca fuori dalla carta per chiudere"; hint.textAlignment = NSTextAlignmentCenter; hint.font = [UIFont systemFontOfSize:16];
        hint.textColor = [UIColor colorWithWhite:0.8 alpha:1]; hint.backgroundColor = [UIColor clearColor]; [self addSubview:hint];
        UIButton *b = [self bigButton:@"Chiudi" frame:CGRectMake(CGRectGetMaxX(_paper) - 166, _paper.origin.y + 10, 156, 50)
                                color:[UIColor colorWithRed:0.80 green:0.12 blue:0.10 alpha:1] ident:@"ECG12-CHIUDI"];
        [b addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
        if (_onTransmit) {
            _txButton = [self bigButton:@"Trasmetti" frame:CGRectMake(CGRectGetMaxX(_paper) - 166 - 12 - 176, _paper.origin.y + 10, 176, 50)
                                  color:style == SFEcg12StyleB ? [UIColor colorWithRed:0.10 green:0.45 blue:0.20 alpha:1] : [UIColor colorWithRed:0.10 green:0.32 blue:0.70 alpha:1]
                                  ident:@"ECG12-TX"];
            [_txButton addTarget:self action:@selector(transmit) forControlEvents:UIControlEventTouchUpInside];
        }
        CGFloat sc = MAX(1, [UIScreen mainScreen].scale);
        __weak SFEcg12View *me = self;
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            SFEcg12View *s1 = me; if (!s1) return;
            UIImage *im = [s1 render:sc];
            dispatch_async(dispatch_get_main_queue(), ^{ SFEcg12View *s2 = me; if (s2 && !s2->_closed && im) { s2->_img.image = im; [wait removeFromSuperview]; } });
        });
        _front = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(toFront) userInfo:nil repeats:YES];
    }
    return self;
}
- (void)toFront { if (self.superview) [self.superview bringSubviewToFront:self]; else { [_front invalidate]; _front = nil; } }
- (UIButton *)bigButton:(NSString *)t frame:(CGRect)f color:(UIColor *)c ident:(NSString *)ident {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom]; b.frame = f; b.backgroundColor = c;
    b.layer.cornerRadius = 8; b.layer.borderWidth = 2; b.layer.borderColor = [UIColor whiteColor].CGColor;
    [b setTitle:t forState:UIControlStateNormal]; [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [b setTitleColor:[UIColor colorWithWhite:1 alpha:0.5] forState:UIControlStateHighlighted];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:21]; b.accessibilityIdentifier = ident; [self addSubview:b];
    return b;
}
- (void)transmit { void (^t)(void) = _onTransmit; [self close]; if (t) t(); }
- (void)close {
    if (_closed) return; _closed = YES; [_front invalidate]; _front = nil; [self removeFromSuperview];
    void (^c)(void) = _onClose; _onClose = nil; _onTransmit = nil; if (c) c();
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CGPoint p = [[touches anyObject] locationInView:self];
    if (!CGRectContainsPoint(_paper, p)) [self close];
}

static void T(NSString *s, CGFloat x, CGFloat y, UIFont *f, UIColor *c) { [s drawAtPoint:CGPointMake(x, y - f.ascender) withAttributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: c}]; }
static NSString *Clip(NSString *s, UIFont *f, CGFloat w) {
    if ([s sizeWithAttributes:@{NSFontAttributeName: f}].width <= w) return s;
    NSString *t = s;
    while (t.length > 4 && [[t stringByAppendingString:@"…"] sizeWithAttributes:@{NSFontAttributeName: f}].width > w) t = [t substringToIndex:t.length - 1];
    return [t stringByAppendingString:@"…"];
}

- (UIImage *)render:(CGFloat)scale {
    CGSize S = _paper.size; double mm = _mmPt, gx = 8, gw = 262 * mm, gy = HEAD, gh = 150 * mm;
    UIGraphicsBeginImageContextWithOptions(S, YES, scale);
    CGContextRef c = UIGraphicsGetCurrentContext();
    [[UIColor colorWithRed:1 green:253 / 255.0 blue:252 / 255.0 alpha:1] setFill]; CGContextFillRect(c, CGRectMake(0, 0, S.width, S.height));
    // griglia: due passate (quadretti da 1 mm, poi da 5 mm sopra)
    CGContextSetLineWidth(c, MAX(1 / scale, 0.5)); CGContextSetRGBStrokeColor(c, 246 / 255.0, 200 / 255.0, 200 / 255.0, 1);
    for (int i = 0; i <= 262; i++) if (i % 5) { CGContextMoveToPoint(c, gx + i * mm, gy); CGContextAddLineToPoint(c, gx + i * mm, gy + gh); }
    for (int i = 0; i <= 150; i++) if (i % 5) { CGContextMoveToPoint(c, gx, gy + i * mm); CGContextAddLineToPoint(c, gx + gw, gy + i * mm); }
    CGContextStrokePath(c);
    CGContextSetLineWidth(c, MAX(1.4 / scale, 0.9)); CGContextSetRGBStrokeColor(c, 226 / 255.0, 120 / 255.0, 120 / 255.0, 1);
    for (int i = 0; i <= 262; i += 5) { CGContextMoveToPoint(c, gx + i * mm, gy); CGContextAddLineToPoint(c, gx + i * mm, gy + gh); }
    for (int i = 0; i <= 150; i += 5) { CGContextMoveToPoint(c, gx, gy + i * mm); CGContextAddLineToPoint(c, gx + gw, gy + i * mm); }
    CGContextStrokePath(c);

    UIColor *ink = [UIColor colorWithRed:20 / 255.0 green:20 / 255.0 blue:24 / 255.0 alpha:1];
    UIFont *txt = [UIFont systemFontOfSize:10.5], *bold = [UIFont boldSystemFontOfSize:10.5], *big = [UIFont boldSystemFontOfSize:14], *small = [UIFont systemFontOfSize:9.5];
    [ink setStroke]; CGContextSetLineWidth(c, 0.95); CGContextSetLineJoin(c, kCGLineJoinRound); CGContextSetLineCap(c, kCGLineCapRound);
    double fs = _d.fs; NSInteger n = (NSInteger)(_d.leads[0].length / sizeof(float));
    double x0 = gx + 6 * mm;
    void (^cal)(double) = ^(double base) {
        CGContextMoveToPoint(c, gx + 0.5 * mm, base); CGContextAddLineToPoint(c, gx + 1.5 * mm, base); CGContextAddLineToPoint(c, gx + 1.5 * mm, base - 10 * mm);
        CGContextAddLineToPoint(c, gx + 5 * mm, base - 10 * mm); CGContextAddLineToPoint(c, gx + 5 * mm, base); CGContextAddLineToPoint(c, x0, base); CGContextStrokePath(c);
    };
    NSArray *pace = _d.paceAt;
    void (^trace)(NSInteger, NSInteger, NSInteger, double, double) = ^(NSInteger lead, NSInteger s0, NSInteger s1, double xs, double base) {
        const float *v = _d.leads[lead].bytes;
        for (NSInteger k = s0; k < s1 && k < n; k++) {
            double x = xs + (k - s0) / fs * 25 * mm, y = base - v[k] * 10 * mm;
            if (k == s0) CGContextMoveToPoint(c, x, y); else CGContextAddLineToPoint(c, x, y);
        }
        CGContextStrokePath(c);
        for (NSNumber *pt in pace) {
            NSInteger k = (NSInteger)(pt.doubleValue * fs); if (k < s0 || k >= s1) continue;
            double x = xs + (pt.doubleValue - s0 / fs) * 25 * mm; CGContextMoveToPoint(c, x, base); CGContextAddLineToPoint(c, x, base - 7 * mm); CGContextStrokePath(c);
        }
    };
    static const int order[3][4] = {{0, 3, 6, 9}, {1, 4, 7, 10}, {2, 5, 8, 11}};
    NSInteger q = n / 4;
    CGContextSaveGState(c); CGContextClipToRect(c, CGRectMake(gx, gy, gw, gh));
    for (int r = 0; r < 3; r++) {
        double base = gy + (19 + r * 37.5) * mm; cal(base);
        for (int col = 0; col < 4; col++) {
            double xs = x0 + col * 62.5 * mm;
            trace(order[r][col], col * q, (col + 1) * q, xs, base);
            if (col > 0) { CGContextMoveToPoint(c, xs, base - 3 * mm); CGContextAddLineToPoint(c, xs, base + 3 * mm); CGContextStrokePath(c); }
            T(LeadNames()[order[r][col]], xs + 3 * mm, base - 11 * mm, bold, ink);
        }
    }
    double rb = gy + 131.5 * mm; cal(rb); trace(1, 0, n, x0, rb); T(@"II", x0 + 2 * mm, rb - 11 * mm, bold, ink);
    CGContextRestoreGState(c);

    NSDateFormatter *df = [NSDateFormatter new]; df.dateFormat = @"dd/MM/yyyy  HH:mm:ss";
    NSString *date = [df stringFromDate:[NSDate dateWithTimeIntervalSince1970:_wall / 1000.0]];
    NSDictionary *ms = _d.measures;
    NSString *(^f)(NSString *) = ^NSString *(NSString *k) { id v = ms[k]; return v ? [v description] : @"---"; };
    NSString *hrT = _d.hr < 0 ? @"---" : [NSString stringWithFormat:@"%ld", (long)_d.hr];
    NSString *axes = ms ? [NSString stringWithFormat:@"%@  %@  %@", f(@"axisP"), f(@"axisQrs"), f(@"axisT")] : @"---";
    NSString *qt = ms ? [NSString stringWithFormat:@"%@/%@", f(@"qtMs"), f(@"qtcMs")] : @"---";
    NSString *head = _d.headline; NSArray *lines = _d.lines ?: @[];
    NSInteger maxL = head ? 5 : 6;
    CGFloat tx = _style == SFEcg12StyleB ? 420 : 440;
    if (_style == SFEcg12StyleB) {
        T(@"ECG A 12 DERIVAZIONI", 12, 20, big, ink);
        T(@"Nome: —", 12, 38, txt, ink); T(@"ID paziente: —", 12, 52, txt, ink); T(@"Età: —   Sesso: —", 12, 66, txt, ink);
        T(date, 190, 20, txt, ink);
        NSArray *m = @[[@"FC          " stringByAppendingFormat:@"%@ /min", hrT], [NSString stringWithFormat:@"PR          %@ ms", f(@"prMs")],
                       [NSString stringWithFormat:@"QRSd      %@ ms", f(@"qrsMs")], [NSString stringWithFormat:@"QT/QTc    %@ ms", qt], [@"P-QRS-T  " stringByAppendingString:axes]];
        for (NSUInteger i = 0; i < m.count; i++) T(m[i], 190, 34 + 11.5 * i, txt, ink);
    } else {
        T(@"12 DERIVAZIONI", 12, 20, big, ink); T(date, 150, 20, txt, ink);
        T(@"Paziente: —     ID: —     Età: —     Sesso: —", 12, 40, txt, ink);
        T([NSString stringWithFormat:@"FC %@ bpm    PR %@ ms    QRS %@ ms", hrT, f(@"prMs"), f(@"qrsMs")], 12, 58, bold, ink);
        T([NSString stringWithFormat:@"QT/QTc %@ ms    Assi P-QRS-T %@", qt, axes], 12, 74, txt, ink);
    }
    double yy = _style == SFEcg12StyleB ? 20 : 18;
    if (head) { T(head, tx, yy, big, ink); yy += 15; }
    // 08/12: accanto ai tasti Trasmetti/Chiudi (alti fino a y 60 della carta) la riga è più corta: va a capo invece di finirci sotto
    CGFloat (^wAt)(double) = ^CGFloat(double y) { return S.width - tx - (y < 66 ? 362 : 12); };
    (void)maxL;
    for (NSInteger i = 0; i < (NSInteger)lines.count && yy <= HEAD - 2.5; i++) {
        NSString *rest = lines[i];
        while (rest.length && yy <= HEAD - 2.5) {
            CGFloat w = wAt(yy); NSString *part = rest;
            if ([rest sizeWithAttributes:@{NSFontAttributeName: txt}].width > w) {
                NSRange cut = NSMakeRange(NSNotFound, 0);
                for (NSUInteger k = rest.length; k > 1; k--) {
                    unichar ch = [rest characterAtIndex:k - 1];
                    if ((ch == ' ' || ch == ';' || ch == ',') && [[rest substringToIndex:k] sizeWithAttributes:@{NSFontAttributeName: txt}].width <= w) { cut = NSMakeRange(k, 0); break; }
                }
                part = cut.location == NSNotFound ? Clip(rest, txt, w) : [[rest substringToIndex:cut.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                rest = cut.location == NSNotFound ? @"" : [[rest substringFromIndex:cut.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            } else rest = @"";
            T(part, tx, yy, txt, ink); yy += 11.5;
        }
    }
    T(@"25 mm/s    10 mm/mV    0,05-150 Hz    50 Hz ~", gx, gy + gh + 11, small, ink);
    NSString *sim = @"Simulazione similFranz"; CGFloat sw = [sim sizeWithAttributes:@{NSFontAttributeName: small}].width;
    T(sim, gx + gw - sw, gy + gh + 11, small, ink);
    UIImage *im = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return im;
}
@end

#pragma mark - Trasmissione

static BOOL (^sLog)(NSString *, NSString *, NSString *);
static NSArray<NSDictionary *> *(^sEntries)(NSInteger);
static NSInteger (^sNext)(void);
static void (^sSound)(NSString *);
static NSString *(^sLayout)(void);
static NSMutableArray<SFEcg12Record *> *sRecords;
static NSInteger sRxSeen = -1;
static NSString *sLastTxLayout;
static BOOL (^sLogTx)(NSString *, NSDictionary *);
static NSMutableArray<NSString *> *sRxHeld;      // risposte arrivate mentre era a schermo un altro layout

@implementation SFEcg12Tx
+ (BOOL (^)(NSString *, NSString *, NSString *))log { return sLog; }
+ (void)setLog:(BOOL (^)(NSString *, NSString *, NSString *))b { sLog = [b copy]; }
+ (BOOL (^)(NSString *, NSDictionary *))logTx { return sLogTx; }
+ (void)setLogTx:(BOOL (^)(NSString *, NSDictionary *))b { sLogTx = [b copy]; }
+ (NSArray<NSDictionary *> *(^)(NSInteger))entriesSince { return sEntries; }
+ (void)setEntriesSince:(NSArray<NSDictionary *> *(^)(NSInteger))b { sEntries = [b copy]; }
+ (NSInteger (^)(void))nextIndex { return sNext; }
+ (void)setNextIndex:(NSInteger (^)(void))b { sNext = [b copy]; }
+ (void (^)(NSString *))sound { return sSound; }
+ (void)setSound:(void (^)(NSString *))b { sSound = [b copy]; }
+ (NSString *(^)(void))currentLayout { return sLayout; }
+ (void)setCurrentLayout:(NSString *(^)(void))b { sLayout = [b copy]; }
+ (NSArray<NSString *> *)sites { return @[@"Centrale Operativa"]; }
+ (void)add:(SFEcg12Record *)r { @synchronized (self) { if (!sRecords) sRecords = [NSMutableArray array]; [sRecords addObject:r]; while (sRecords.count > 8) [sRecords removeObjectAtIndex:0]; } }
+ (NSArray<SFEcg12Record *> *)list:(SimulationState *)state {
    @synchronized (self) {
        if (![state stateDictionary][@"ecg12_last"]) [sRecords removeAllObjects];
        return [[sRecords reverseObjectEnumerator] allObjects] ?: @[];
    }
}
+ (NSArray<NSString *> *)newReplies {
    if (!sNext) return @[];
    NSInteger nx = sNext();
    if (sRxSeen < 0 || nx < sRxSeen) { sRxSeen = nx; [sRxHeld removeAllObjects]; return @[]; }
    BOOL here = sLastTxLayout && [(sLayout ? sLayout() : nil) isEqualToString:sLastTxLayout];
    if (nx == sRxSeen) {
        // 05/12: la risposta arrivata su un altro layout si mostra al ritorno sul layout che ha trasmesso (prima andava persa)
        if (!here || !sRxHeld.count) return @[];
        NSArray *h = [sRxHeld copy]; [sRxHeld removeAllObjects]; return h;
    }
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *e in (sEntries ? sEntries(sRxSeen) : @[])) {
        if (![e[@"tag"] isEqual:@"ecg12_rx"]) continue;
        NSString *t = [e[@"text"] isKindOfClass:[NSString class]] ? e[@"text"] : @"";
        NSRange r = [t rangeOfString:@"): "]; if (r.location != NSNotFound) t = [t substringFromIndex:NSMaxRange(r)];
        t = [t stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (t.length) [out addObject:t];
    }
    sRxSeen = nx;
    if (!sLastTxLayout) return @[];
    if (!sRxHeld) sRxHeld = [NSMutableArray array];
    [sRxHeld addObjectsFromArray:out];
    while (sRxHeld.count > 1) [sRxHeld removeObjectAtIndex:0];      // conta solo l'ultima risposta
    if (!here) return @[];
    NSArray *h = [sRxHeld copy]; [sRxHeld removeAllObjects];
    return h;
}
+ (NSString *)logSent:(NSString *)site record:(SFEcg12Record *)r layout:(NSString *)layout {
    NSString *fc = !r.electrodes ? @"elettrodi non collegati" : (r.hr < 0 ? @"FC ---" : [NSString stringWithFormat:@"FC %ld", (long)r.hr]);
    NSString *interp = !r.interp.length ? @"nessuna" : (r.interp.length > 110 ? [[r.interp substringToIndex:109] stringByAppendingString:@"…"] : r.interp);
    NSString *t = [NSString stringWithFormat:@"12 derivazioni trasmesso a %@ (%@, interpretazione: %@; ECG: %@; 12D delle %@)", site, fc, interp, r.morph, [r time]];
    BOOL ok = sLogTx ? sLogTx(t, r.snap) : (sLog ? sLog(@"action", t, @"ecg12_tx") : NO);
    sLastTxLayout = (sLayout ? sLayout() : nil) ?: layout;
    SFLog(@"12D trasmesso (%@) a %@: %@", layout, site, ok ? @"nel registro" : @"registro non scritto (scenario non avviato)");
    return t;
}
@end

@implementation SFEcg12TxJob {
    void (^_status)(NSString *); void (^_done)(BOOL); NSString *_layout; NSTimer *_timer; BOOL _live;
}
- (instancetype)initWithSite:(NSString *)site record:(SFEcg12Record *)r layout:(NSString *)layout status:(void (^)(NSString *))status done:(void (^)(BOOL))done {
    if ((self = [super init])) { _site = [site copy]; _record = r; _layout = [layout copy]; _status = [status copy]; _done = [done copy]; _phase = @"attempt"; _live = YES; }
    return self;
}
- (BOOL)active { return _live; }
static double Rnd(void) { return arc4random_uniform(10000) / 10000.0; }
- (void)start {
    if (_status) _status(_phase); if (sSound) sSound(_phase);
    NSArray *steps = @[@[@"connecting", @1.4], @[@"connected", @(2.5 + Rnd() * 2.5)], @[@"sending", @1.2], @[@"done", @(_record ? 7.0 + Rnd() * 6.0 : 4.0 + Rnd() * 3)]];
    double at = 0;
    __weak SFEcg12TxJob *me = self;
    for (NSArray *st in steps) {
        at += [st[1] doubleValue]; NSString *ph = st[0];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(at * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [me step:ph]; });
    }
    _timer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(repeatPhase) userInfo:nil repeats:YES];
}
- (void)repeatPhase { if (_live) { if (_status) _status(_phase); if (sSound) sSound(_phase); } }
- (void)step:(NSString *)ph {
    if (!_live) return;
    _phase = ph; if (_status) _status(ph);
    if (![ph isEqualToString:@"done"]) return;
    if (sSound) sSound(ph);
    _live = NO; [_timer invalidate]; _timer = nil;
    if (_record) { [_record.sent addObject:_site]; [SFEcg12Tx logSent:_site record:_record layout:_layout]; }
    else if (sLog) sLog(@"action", [@"Riepilogo degli eventi trasmesso a " stringByAppendingString:_site], nil);
    if (_done) _done(YES);
}
- (void)cancel {
    if (!_live) return;
    _live = NO; [_timer invalidate]; _timer = nil; _phase = @"cancelled"; if (_status) _status(_phase); if (_done) _done(NO);
    SFLog(@"12D: trasmissione a %@ annullata (%@)", _site, _layout);
}
@end

SFEcg12View *SFEcg12Show(UIView *host, SimulationState *state, WaveformEngine *engine, SFEcg12Style style, NSString *layout,
                         void (^onTransmit)(SFEcg12Record *r), void (^onClose)(void)) {
    SLSnapshot *s = [state snapshot];
    SFEcg12Data *d = Capture(engine, s);
    NSMutableArray *il = [NSMutableArray array];
    if (d.headline) [il addObject:d.headline];
    for (NSString *l in d.lines) if (![l isEqualToString:@"Referto non confermato"] && ![l isEqualToString:@"ECG anormale"]) [il addObject:l];
    NSString *interp = [[il subarrayWithRange:NSMakeRange(0, MIN(4, il.count))] componentsJoinedByString:@"; "];
    int64_t wall = [state respondsToSelector:@selector(wallNowMs)] ? [state wallNowMs] : (int64_t)([[NSDate date] timeIntervalSince1970] * 1000);
    UIView *top = host.window ?: host;
    __block SFEcg12Record *rec = nil;
    SFEcg12View *v = [[SFEcg12View alloc] initWithFrame:top.bounds data:d style:style wall:wall onClose:onClose
                                             onTransmit:onTransmit ? ^{ if (rec) onTransmit(rec); } : nil];
    [top addSubview:v]; [top bringSubviewToFront:v];
    [state applyCommand:@{@"command": @"ecg12_acquired", @"value": @{@"layout": layout ?: @"", @"interpretation": interp}} error:NULL];
    id last = [state stateDictionary][@"ecg12_last"];
    NSString *morph = [last isKindOfClass:[NSDictionary class]] && [last[@"ecg_morphology"] isKindOfClass:[NSString class]] ? last[@"ecg_morphology"] : @"normale";
    rec = [[SFEcg12Record alloc] initWall:wall hr:d.hr interp:interp morph:morph electrodes:d.electrodes];
    {   // 05/12: istantanea della carta per l'analisi della centrale in regia (voce ecg12_tx, campo "snap")
        NSDictionary *sd = [state stateDictionary]; NSMutableDictionary *sn = [NSMutableDictionary dictionary];
        for (NSString *k in @[@"rhythm", @"pulse_present", @"atrial_rate_bpm", @"flutter_conduction", @"av_block_active", @"ecg_morphology", @"temperature_c"])
            if (sd[k] && sd[k] != [NSNull null]) sn[k] = sd[k];
        sn[@"heart_rate_bpm"] = @(d.hr); sn[@"electrodes"] = @(d.electrodes); sn[@"layout"] = layout ?: @"";
        if (d.measures.count) sn[@"measures"] = d.measures;
        if (d.headline) sn[@"headline"] = d.headline;
        if (d.lines.count) sn[@"lines"] = [d.lines subarrayWithRange:NSMakeRange(0, MIN(8, d.lines.count))];
        sn[@"w"] = @(wall / 1000);
        rec.snap = [NSJSONSerialization isValidJSONObject:sn] ? sn : nil;
    }
    [SFEcg12Tx add:rec];
    [v setValue:rec forKey:@"record"];
    SFLog(@"12D aperto (%@): FC %ld, %@", layout, (long)d.hr, interp);
    return v;
}
