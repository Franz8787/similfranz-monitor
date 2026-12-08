#import "CtlEcgThumb.h"
#import "CtlUI.h"

@implementation CtlEcgThumbSpec
- (instancetype)initWithImage:(UIImage *)i labels:(NSArray *)l { if ((self = [super init])) { _image = i; _labels = l; } return self; }
@end

// un battito: gaussiane (ampiezza mV, centro ms dal picco R, sigma ms) + tratto ST (livello mV fra j e fine, con i due raccordi)
typedef struct { double g[21]; int n; double st, j, end, ej, ee; } EcgBeat;
static double BeatAt(const EcgBeat *b, double t) {
    double v = 0;
    for (int i = 0; i + 2 < b->n; i += 3) { double d = (t - b->g[i + 1]) / b->g[i + 2]; if (d > -6 && d < 6) v += b->g[i] * exp(-0.5 * d * d); }
    if (b->st != 0) v += b->st * (1 / (1 + exp(-(t - b->j) / b->ej)) - 1 / (1 + exp(-(t - b->end) / b->ee)));
    return v;
}
// complesso «standard»: P, q, R, s, T; w = larghezza del QRS (1 = 90 ms circa)
typedef struct { double p, pc, q, r, s, t, tc, ts, w, st, j, end, ej, ee; double x[6]; int nx; } BP;
static EcgBeat Beat(BP a) {
    EcgBeat b = {{a.p, a.pc, 22, a.q, -24 * a.w, 7 * a.w, a.r, 0, 10 * a.w, a.s, 24 * a.w, 8 * a.w, a.t, a.tc, a.ts}, 15, a.st, a.j, a.end, a.ej, a.ee};
    for (int i = 0; i < a.nx; i++) b.g[b.n++] = a.x[i];
    return b;
}
#pragma clang diagnostic ignored "-Winitializer-overrides"
#define B(...) Beat((BP){.p = 0.12, .pc = -170, .q = -0.07, .r = 1, .s = -0.18, .t = 0.28, .tc = 250, .ts = 48, .w = 1, .st = 0, .j = 45, .end = 200, .ej = 8, .ee = 30, __VA_ARGS__})
#define X3(a, b, c) .x = {a, b, c}, .nx = 3
static EcgBeat Raw(int n, const double *g, double st, double j, double end, double ej, double ee) {
    EcgBeat b; b.n = n; for (int i = 0; i < n; i++) b.g[i] = g[i]; b.st = st; b.j = j; b.end = end; b.ej = ej; b.ee = ee; return b;
}
#define RAW(...) ({ static const double _g[] = {__VA_ARGS__}; Raw(sizeof(_g) / sizeof(double), _g, 0, 45, 200, 8, 30); })
#define RAWST(st, j, end, ej, ee, ...) ({ static const double _g[] = {__VA_ARGS__}; Raw(sizeof(_g) / sizeof(double), _g, st, j, end, ej, ee); })

// derivazioni affiancate: sigle in names, battiti in out; ritorna quante (0 = nessun disegno)
static int LeadsOf(NSString *key, __unsafe_unretained NSString **names, EcgBeat *out) {
#define L1(n0, b0) do { names[0] = n0; out[0] = b0; return 1; } while (0)
#define L2(n0, b0, n1, b1) do { names[0] = n0; out[0] = b0; names[1] = n1; out[1] = b1; return 2; } while (0)
    if ([key isEqualToString:@"st:none"] || [key isEqualToString:@"bbb:none"]) L1(@"II", B());
    // STEMI: sopraslivellamento convesso che si fonde con la T, onda q; speculare nelle derivazioni opposte
    if ([key isEqualToString:@"st:stemi_inferior"]) L2(@"III", B(.q = -0.2, .r = 0.5, .s = 0, .t = 0.3, .st = 0.62, .end = 225), @"aVL", B(.r = 0.45, .s = -0.1, .t = -0.15, .st = -0.32, .ee = 22));
    if ([key isEqualToString:@"st:stemi_inferoposterior"]) L2(@"III", B(.q = -0.2, .r = 0.5, .s = 0, .t = 0.3, .st = 0.62, .end = 225), @"V2", B(.q = 0, .r = 0.8, .s = -0.3, .t = 0.3, .st = -0.42, .w = 1.15, .ee = 22));
    if ([key isEqualToString:@"st:stemi_anterior"]) L2(@"V3", B(.q = -0.28, .r = 0.25, .s = 0, .t = 0.4, .st = 0.8, .end = 230), @"III", B(.r = 0.45, .t = -0.1, .st = -0.25, .ee = 22));
    if ([key isEqualToString:@"st:stemi_lateral"]) L2(@"aVL", B(.q = -0.15, .r = 0.5, .s = 0, .t = 0.25, .st = 0.5, .end = 220), @"III", B(.r = 0.4, .s = -0.3, .t = -0.12, .st = -0.32, .ee = 22));
    if ([key isEqualToString:@"st:stemi_posterior"]) L2(@"V2", B(.q = 0, .r = 0.85, .s = -0.25, .t = 0.32, .st = -0.45, .w = 1.2, .ee = 22), @"V8", B(.q = -0.1, .r = 0.3, .s = 0, .t = 0.12, .st = 0.3, .end = 215));
    if ([key isEqualToString:@"st:nstemi_depression"]) L2(@"V5", B(.r = 0.75, .t = 0.05, .st = -0.4, .ee = 18), @"V6", B(.r = 0.65, .t = -0.12, .st = -0.32, .ee = 18));
    if ([key isEqualToString:@"st:left_main"]) L2(@"aVR", B(.p = -0.08, .q = 0, .r = -0.55, .s = 0.1, .t = 0.12, .st = 0.4, .end = 215), @"V5", B(.r = 0.75, .t = 0.05, .st = -0.5, .ee = 18));
    // Wellens: ST quasi isoelettrico, T profonda e simmetrica (o bifasica) in V2-V3
    if ([key isEqualToString:@"st:wellens"]) L2(@"V2", B(.q = 0, .r = 0.5, .s = -0.7, .t = -0.12, .tc = 270, .ts = 34, X3(0.12, 205, 28)), @"V3", B(.q = 0, .r = 0.8, .s = -0.4, .t = -0.55, .tc = 265, .ts = 46));
    // de Winter: ST sottoslivellato in salita dal punto J dentro una T alta e simmetrica
    if ([key isEqualToString:@"st:de_winter"]) L1(@"V3", B(.q = 0, .r = 0.6, .s = -0.55, .t = 0.95, .tc = 235, .ts = 46, X3(-0.28, 70, 30)));
    // pericardite: ST sopraslivellato concavo («a sella») diffuso + PR sottoslivellato
    if ([key isEqualToString:@"st:pericarditis"]) L2(@"II", B(.r = 0.7, .s = -0.05, .t = 0.3, .st = 0.36, .ej = 22, .end = 195, X3(-0.12, -95, 30)), @"V5", B(.r = 0.75, .s = -0.05, .t = 0.32, .st = 0.34, .ej = 22, .end = 195, X3(-0.11, -95, 30)));
    // blocchi di branca: QRS >= 120 ms
    if ([key isEqualToString:@"bbb:rbbb"]) L2(@"V1", RAW(0.1, -170, 22, 0.28, -34, 10, -0.45, -6, 12, 0.85, 34, 20, -0.22, 260, 50), @"V6", RAW(0.12, -170, 22, -0.06, -30, 7, 0.9, -8, 11, -0.38, 40, 26, 0.25, 260, 48));
    if ([key isEqualToString:@"bbb:lbbb"]) L2(@"V1", RAWST(0.16, 70, 200, 14, 30, 0.1, -175, 22, 0.06, -52, 8, -1.15, 0, 30, 0.35, 255, 55), @"V6", RAWST(-0.1, 80, 200, 14, 30, 0.12, -175, 22, 0.75, -22, 22, 0.75, 28, 22, -0.3, 265, 55));
    // emiblocco anteriore sinistro: asse a sinistra, qR in I-aVL e rS in II-III, QRS stretto
    if ([key isEqualToString:@"bbb:lafb"]) L2(@"I", B(.q = -0.12, .r = 0.9, .s = 0), @"III", B(.q = 0, .r = 0.22, .s = -0.95, .t = 0.12, X3(0, 0, 1)));
    if ([key isEqualToString:@"bbb:rbbb_lafb"]) L2(@"V1", RAW(0.1, -170, 22, 0.28, -34, 10, -0.45, -6, 12, 0.85, 34, 20, -0.22, 260, 50), @"III", RAW(0.1, -170, 22, 0.22, -30, 9, -0.95, 4, 14, -0.25, 44, 22, 0.12, 260, 48));
    // altre alterazioni
    if ([key isEqualToString:@"extra:hyperkalemia"]) L1(@"V3", B(.p = 0.06, .q = 0, .r = 0.7, .s = -0.45, .t = 1.05, .tc = 225, .ts = 26, .w = 1.15));
    if ([key isEqualToString:@"extra:hyperkalemia_severe"]) L1(@"II", RAW(0.75, 0, 34, -0.6, 95, 48, 0.7, 250, 62));
    if ([key isEqualToString:@"extra:hypokalemia"]) L1(@"V3", B(.t = 0.08, .st = -0.1, .ee = 20, X3(0.2, 420, 45)));
    if ([key isEqualToString:@"extra:long_qt"]) L1(@"II", B(.t = 0.3, .tc = 400, .ts = 70));
    if ([key isEqualToString:@"extra:lvh"]) L2(@"V1", B(.q = 0, .r = 0.18, .s = -1.7, .t = 0.3, .st = 0.12), @"V5", B(.r = 2, .s = -0.1, .t = -0.4, .tc = 270, .ts = 46, .st = -0.22, .ee = 34));
    // WPW: PR corto, onda delta (salita «impastata» del QRS), QRS largo
    if ([key isEqualToString:@"extra:wpw"]) L1(@"II", B(.pc = -115, .q = 0, .r = 1, .s = -0.1, .t = -0.12, .w = 1.25, X3(0.34, -42, 20)));
    // Brugada tipo 1: in V1-V2 ST «a tenda» >= 2 mm che scende in una T negativa
    if ([key isEqualToString:@"extra:brugada"]) L2(@"V1", RAW(0.08, -170, 22, 0.2, -30, 9, -0.4, -4, 11, 0.7, 36, 18, 0.32, 85, 34, -0.3, 215, 44), @"V2", RAW(0.1, -170, 22, 0.25, -30, 9, -0.6, -4, 11, 0.85, 36, 18, 0.4, 88, 36, -0.35, 220, 44));
    // embolia polmonare: S in I, Q e T negativa in III
    if ([key isEqualToString:@"extra:pe"]) L2(@"I", B(.q = 0, .r = 0.6, .s = -0.5), @"III", B(.q = -0.28, .r = 0.6, .s = 0, .t = -0.22));
    // ipotermia: onda J di Osborn alla fine del QRS, bradicardia, QT lungo
    if ([key isEqualToString:@"extra:hypothermia"]) L1(@"V4", B(.p = 0.07, .s = -0.05, .t = 0.22, .tc = 380, .ts = 65, X3(0.36, 48, 15)));
    return 0;
#undef L1
#undef L2
}

// striscia di ritmo: istanti (ms) delle P e dei QRS (con ampiezza), tipo di QRS
typedef struct { double p[16]; int np; double r[16], ra[16]; int nr; BOOL wide; } EcgStrip;
static const double kStripDur = 3600;
static int Every(double t0, double step, double *out) { int n = 0; for (double t = t0; t < kStripDur && n < 16; t += step) out[n++] = t; return n; }
static BOOL StripOf(NSString *key, EcgStrip *s) {
    memset(s, 0, sizeof(*s));
    int mode = -1; NSArray *keys = @[@"av_block:none", @"av_block:first", @"av_block:mobitz1", @"av_block:mobitz2", @"av_block:2to1", @"av_block:high_grade", @"av_block:third", @"extra:low_voltage"];
    mode = (int)[keys indexOfObject:key]; if (mode < 0 || mode >= (int)keys.count) return NO;
    double t0[] = {150, 120, 120, 120, 100, 100, 60, 100}, st[] = {800, 800, 720, 720, 600, 520, 640, 560};
    s->np = Every(t0[mode], st[mode], s->p);
    if (mode == 6) {          // BAV completo: P regolari e QRS lenti e larghi, indipendenti
        s->nr = Every(520, 1650, s->r); for (int i = 0; i < s->nr; i++) s->ra[i] = 1; s->wide = YES; return YES;
    }
    for (int i = 0; i < s->np; i++) {
        double t = s->p[i], d = -1, a = 1;
        switch (mode) {
            case 0: d = 165; break;
            case 1: d = 320; break;
            case 2: d = (double[]){170, 260, 350, -1}[i % 4]; break;      // Wenckebach: PR che si allunga finché una P non passa
            case 3: d = i == 2 ? -1 : 180; break;                         // Mobitz II: PR costante, una P bloccata all'improvviso
            case 4: d = i % 2 == 0 ? 180 : -1; break;
            case 5: d = i % 3 == 0 ? 180 : -1; break;
            case 7: d = 160; a = i % 2 == 0 ? 0.42 : 0.24; break;         // bassi voltaggi con alternanza elettrica
        }
        if (d >= 0) { s->r[s->nr] = t + d; s->ra[s->nr] = a; s->nr++; }
    }
    return YES;
}

static void Trace(CGContextRef g, CGFloat h, double x0, double x1, double t0, double t1, double (^f)(double)) {
    int n = MAX(40, (int)((x1 - x0) * 2));
    double ys[n + 1], lo = 1e9, hi = -1e9;
    for (int i = 0; i <= n; i++) { ys[i] = f(t0 + (t1 - t0) * i / n); lo = MIN(lo, ys[i]); hi = MAX(hi, ys[i]); }
    if (hi - lo < 1.25) { double add = 1.25 - (hi - lo); hi += add * 0.75; lo -= add * 0.25; }      // i bassi voltaggi restano bassi
    double pad = 4, sc = (h - 2 * pad) / (hi - lo), yb = pad + hi * sc;
    // linea di base tratteggiata molto tenue: serve a leggere sopra/sottoslivellamenti
    UIBezierPath *bl = [UIBezierPath bezierPath]; bl.lineWidth = 1;
    for (double x = x0 + 2; x < x1 - 2; x += 7) { [bl moveToPoint:CGPointMake(x, yb)]; [bl addLineToPoint:CGPointMake(MIN(x + 3, x1 - 2), yb)]; }
    [CTL_THUMB_GRID(0.16) setStroke]; [bl stroke];
    UIBezierPath *p = [UIBezierPath bezierPath]; p.lineWidth = 1.7; p.lineCapStyle = kCGLineCapRound; p.lineJoinStyle = kCGLineJoinRound;
    for (int i = 0; i <= n; i++) { CGPoint pt = CGPointMake(x0 + (x1 - x0) * i / n, yb - ys[i] * sc); if (i == 0) [p moveToPoint:pt]; else [p addLineToPoint:pt]; }
    [CTL_THUMB_INK setStroke]; [p stroke];
}

CtlEcgThumbSpec *CtlEcgThumb(NSString *group, NSString *value, CGFloat w, CGFloat h) {
    static NSMutableDictionary *cache; if (!cache) cache = [NSMutableDictionary dictionary];
    NSString *ck = [NSString stringWithFormat:@"%@:%@:%.0fx%.0f:%d", group, value, w, h, (int)CtlLight];      // tema nella chiave
    id hit = cache[ck]; if (hit) return hit == [NSNull null] ? nil : hit;
    NSString *key = [NSString stringWithFormat:@"%@:%@", group, value];
    __unsafe_unretained NSString *names[2]; EcgBeat beats[2];
    int nl = LeadsOf(key, names, beats);
    EcgStrip strip; BOOL hasStrip = nl == 0 && StripOf(key, &strip);
    if (!nl && !hasStrip) { cache[ck] = [NSNull null]; return nil; }
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(w, h), NO, 0);
    CGContextRef g = UIGraphicsGetCurrentContext();
    [CTL_THUMB_BG setFill]; [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, w, h) cornerRadius:6] fill];
    if (CtlLight) {      // tema chiaro: carta ECG rosata con il reticolo rosso dei 5 mm, appena accennato
        UIBezierPath *gp = [UIBezierPath bezierPath]; gp.lineWidth = 0.5;
        for (CGFloat x = 6; x < w; x += 6) { [gp moveToPoint:CGPointMake(x, 1)]; [gp addLineToPoint:CGPointMake(x, h - 1)]; }
        for (CGFloat y = 6; y < h; y += 6) { [gp moveToPoint:CGPointMake(1, y)]; [gp addLineToPoint:CGPointMake(w - 1, y)]; }
        [CTL_THUMB_GRID(0.05) setStroke]; [gp stroke];
        [CTL_HAIR(0.06) setStroke]; [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0.25, 0.25, w - 0.5, h - 0.5) cornerRadius:6] stroke];
    }
    NSMutableArray *labels = [NSMutableArray array];
    if (nl) {
        double cw = w / nl;
        for (int i = 0; i < nl; i++) {
            EcgBeat b = beats[i];
            Trace(g, h, i * cw + 3, (i + 1) * cw - 3, -330, 560, ^double(double t) { return BeatAt(&b, t); });
            [labels addObject:@[names[i], @((i * cw + 5) / w)]];
            if (i > 0) { UIBezierPath *s = [UIBezierPath bezierPath]; s.lineWidth = 1; [s moveToPoint:CGPointMake(i * cw, 4)]; [s addLineToPoint:CGPointMake(i * cw, h - 4)]; [CTL_THUMB_GRID(0.10) setStroke]; [s stroke]; }
        }
    } else {
        static const EcgBeat PW = {{0.13, 0, 24}, 3, 0, 45, 200, 8, 30};
        static const EcgBeat QN = {{-0.07, -24, 7, 1, 0, 10, -0.18, 24, 8, 0.26, 250, 46}, 12, 0, 45, 200, 8, 30};
        static const EcgBeat QW = {{-0.25, -30, 12, 0.95, 4, 24, -0.45, 62, 26, -0.3, 290, 60}, 12, 0, 45, 200, 8, 30};      // scappamento ventricolare: QRS largo
        EcgStrip s = strip; const EcgBeat *q = s.wide ? &QW : &QN;
        Trace(g, h, 3, w - 3, 0, kStripDur, ^double(double t) {
            double v = 0;
            for (int i = 0; i < s.np; i++) if (fabs(t - s.p[i]) < 150) v += BeatAt(&PW, t - s.p[i]);
            for (int i = 0; i < s.nr; i++) if (t - s.r[i] > -120 && t - s.r[i] < 520) v += s.ra[i] * BeatAt(q, t - s.r[i]);
            return v;
        });
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext(); UIGraphicsEndImageContext();
    CtlEcgThumbSpec *spec = [[CtlEcgThumbSpec alloc] initWithImage:img labels:labels];
    cache[ck] = spec;
    return spec;
}
