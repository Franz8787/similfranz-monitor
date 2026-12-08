// similFranz Monitor — connettori realistici (porting 1:1 di SFPlugArt.kt, Android 22/11, con Core Graphics).
#import "SFPlugArt.h"
#import "SimulationState.h"
#import "SFCompat.h"

UIColor *SFSideAccent(NSString *sensor) {
    if ([sensor isEqualToString:@"ecg"]) return [UIColor colorWithRed:0.30 green:0.85 blue:0.35 alpha:1];
    if ([sensor isEqualToString:@"spo2"]) return [UIColor colorWithRed:0.25 green:0.70 blue:1.00 alpha:1];
    if ([sensor isEqualToString:@"nibp"]) return [UIColor colorWithWhite:0.86 alpha:1];
    if ([sensor isEqualToString:@"etco2"]) return [UIColor colorWithRed:1.00 green:0.86 blue:0.25 alpha:1];
    if ([sensor isEqualToString:@"art"]) return [UIColor colorWithRed:1.00 green:0.32 blue:0.30 alpha:1];
    if ([sensor isEqualToString:@"cvp"]) return [UIColor colorWithRed:0.40 green:0.65 blue:1.00 alpha:1];
    if ([sensor isEqualToString:@"temp"] || [sensor isEqualToString:@"temp2"]) return [UIColor colorWithRed:1.00 green:0.60 blue:0.30 alpha:1];
    if ([sensor isEqualToString:@"pads"]) return [UIColor colorWithRed:1.00 green:0.45 blue:0.10 alpha:1];
    return [UIColor colorWithWhite:0.7 alpha:1];
}

#pragma mark - Colori e gradienti

typedef struct { CGFloat r, g, b, a; } RGBA;
static RGBA C(UIColor *c) { RGBA x = {0.7, 0.7, 0.7, 1}; if (![c getRed:&x.r green:&x.g blue:&x.b alpha:&x.a]) { CGFloat w; if ([c getWhite:&w alpha:&x.a]) x.r = x.g = x.b = w; } return x; }
static RGBA G(double v, double a) { v = MAX(0, MIN(1, v)); RGBA x = {v, v, v, a / 255.0}; return x; }
static RGBA RGB8(int r, int g, int b) { RGBA x = {r / 255.0, g / 255.0, b / 255.0, 1}; return x; }
static RGBA A8(int a, int r, int g, int b) { RGBA x = {r / 255.0, g / 255.0, b / 255.0, a / 255.0}; return x; }
static RGBA SH(RGBA c, double f) {   // f > 0 schiarisce verso il bianco, f < 0 scurisce
    RGBA x = c;
    if (f >= 0) { x.r = c.r + (1 - c.r) * f; x.g = c.g + (1 - c.g) * f; x.b = c.b + (1 - c.b) * f; }
    else { x.r = c.r * (1 + f); x.g = c.g * (1 + f); x.b = c.b * (1 + f); }
    x.r = MAX(0, MIN(1, x.r)); x.g = MAX(0, MIN(1, x.g)); x.b = MAX(0, MIN(1, x.b));
    return x;
}
static void setFill(CGContextRef c, RGBA x) { CGContextSetRGBFillColor(c, x.r, x.g, x.b, x.a); }
static void setStroke(CGContextRef c, RGBA x) { CGContextSetRGBStrokeColor(c, x.r, x.g, x.b, x.a); }

static CGGradientRef MakeGrad(const RGBA *cols, const CGFloat *locs, int n) {
    CGFloat comp[40]; CGFloat dl[10];
    for (int i = 0; i < n && i < 10; i++) { comp[i * 4] = cols[i].r; comp[i * 4 + 1] = cols[i].g; comp[i * 4 + 2] = cols[i].b; comp[i * 4 + 3] = cols[i].a; dl[i] = n > 1 ? (CGFloat)i / (n - 1) : 0; }
    CGColorSpaceRef sp = CGColorSpaceCreateDeviceRGB();
    CGGradientRef g = CGGradientCreateWithColorComponents(sp, comp, locs ?: dl, (size_t)n);
    CGColorSpaceRelease(sp);
    return g;
}
// riempie il percorso con un gradiente lineare (x0,y0)->(x1,y1)
static void FillLinear(CGContextRef c, CGPathRef p, CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, const RGBA *cols, const CGFloat *locs, int n) {
    CGGradientRef g = MakeGrad(cols, locs, n);
    CGContextSaveGState(c); CGContextAddPath(c, p); CGContextClip(c);
    CGContextDrawLinearGradient(c, g, CGPointMake(x0, y0), CGPointMake(x1, y1), kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(c); CGGradientRelease(g);
}
// traccia il contorno del percorso con un gradiente lineare
static void StrokeLinear(CGContextRef c, CGPathRef p, CGFloat lw, CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, const RGBA *cols, const CGFloat *locs, int n) {
    CGGradientRef g = MakeGrad(cols, locs, n);
    CGContextSaveGState(c); CGContextAddPath(c, p); CGContextSetLineWidth(c, lw); CGContextReplacePathWithStrokedPath(c); CGContextClip(c);
    CGContextDrawLinearGradient(c, g, CGPointMake(x0, y0), CGPointMake(x1, y1), kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(c); CGGradientRelease(g);
}
static CGPathRef Circle(CGFloat x, CGFloat y, CGFloat r) { return CGPathCreateWithEllipseInRect(CGRectMake(x - r, y - r, 2 * r, 2 * r), NULL); }
static CGPathRef RRect(CGRect f, CGFloat r) {
    r = MIN(r, MIN(f.size.width, f.size.height) / 2);
    return CGPathCreateWithRoundedRect(f, MAX(0, r), MAX(0, r), NULL);
}
static void FillCircle(CGContextRef c, CGFloat x, CGFloat y, CGFloat r, RGBA col) { setFill(c, col); CGContextFillEllipseInRect(c, CGRectMake(x - r, y - r, 2 * r, 2 * r)); }
static void StrokeCircle(CGContextRef c, CGFloat x, CGFloat y, CGFloat r, CGFloat lw, RGBA col) { setStroke(c, col); CGContextSetLineWidth(c, lw); CGContextStrokeEllipseInRect(c, CGRectMake(x - r, y - r, 2 * r, 2 * r)); }
static void Line(CGContextRef c, CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, CGFloat lw, RGBA col) {
    setStroke(c, col); CGContextSetLineWidth(c, lw); CGContextMoveToPoint(c, x0, y0); CGContextAddLineToPoint(c, x1, y1); CGContextStrokePath(c);
}
static void FillRectC(CGContextRef c, CGFloat l, CGFloat t, CGFloat r, CGFloat b, RGBA col) { setFill(c, col); CGContextFillRect(c, CGRectMake(l, t, r - l, b - t)); }

#pragma mark - SFPlugArt

@implementation SFPlugArt {
    NSString *_sensor; RGBA _accent, _cable, _face; CGFloat _cx, _d; BOOL _light, _female, _right;
    CGFloat _scale; BOOL _mirror;
}

+ (NSCache *)cache { static NSCache *c; static dispatch_once_t o; dispatch_once(&o, ^{ c = [NSCache new]; c.totalCostLimit = 6 * 1024 * 1024; }); return c; }

- (instancetype)initWithFrame:(CGRect)frame sensor:(NSString *)sensor accent:(UIColor *)accent cx:(CGFloat)cx d:(CGFloat)d
                    lightBody:(BOOL)lightBody cableTone:(UIColor *)cable female:(BOOL)female faceTone:(UIColor *)face cableRight:(BOOL)cableRight {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO; self.backgroundColor = [UIColor clearColor]; self.opaque = NO;
        _sensor = [sensor copy] ?: @""; _accent = C(accent ?: SFSideAccent(sensor)); _cable = C(cable ?: [UIColor colorWithWhite:0.18 alpha:1]);
        _face = C(face ?: [UIColor colorWithWhite:0.15 alpha:1]); _cx = cx; _d = d; _light = lightBody; _female = female; _right = cableRight;
        _scale = [UIScreen mainScreen].scale;
        NSString *key = [NSString stringWithFormat:@"%d|%@|%.3f,%.3f,%.3f|%.3f,%.3f,%.3f|%.3f|%d|%.1fx%.1f|%.1f|%.1f|%d|%.0f",
                         female, _sensor, _accent.r, _accent.g, _accent.b, _cable.r, _cable.g, _cable.b, _face.r, lightBody,
                         frame.size.width, frame.size.height, cx, d, cableRight, _scale];
        UIImage *img = [[SFPlugArt cache] objectForKey:key];
        if (!img && frame.size.width > 0 && frame.size.height > 0) {
            UIGraphicsBeginImageContextWithOptions(frame.size, NO, _scale);
            CGContextRef c = UIGraphicsGetCurrentContext();
            if (cableRight) { _mirror = YES; CGContextTranslateCTM(c, frame.size.width, 0); CGContextScaleCTM(c, -1, 1); _cx = frame.size.width - cx; }
            [self render:c w:frame.size.width h:frame.size.height];
            img = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
            if (img) [[SFPlugArt cache] setObject:img forKey:key cost:(NSUInteger)(frame.size.width * frame.size.height * _scale * _scale * 4)];
        }
        self.layer.contents = (__bridge id)img.CGImage;
        self.layer.contentsScale = _scale;
    }
    return self;
}

// ombra portata morbida: la forma si disegna fuori dalla tela e solo la sua ombra cade al posto giusto (luce dall'alto)
- (void)shadow:(CGContextRef)c path:(CGPathRef)p dx:(CGFloat)dx dy:(CGFloat)dy blur:(CGFloat)blur alpha:(int)alpha stroke:(CGFloat)lw {
    CGFloat T = 3000;
    CGContextSaveGState(c);
    CGFloat devShift = _mirror ? -T : T;                       // spostamento in pixel dello spazio di base (la x è specchiata)
    CGFloat ddx = _mirror ? -dx : dx;
    CGContextSetShadowWithColor(c, CGSizeMake((-devShift + ddx) * _scale, dy * _scale), blur * 1.7 * _scale,
                                [UIColor colorWithWhite:0 alpha:alpha / 255.0].CGColor);
    CGContextTranslateCTM(c, T, 0);
    CGContextAddPath(c, p);
    CGContextSetRGBFillColor(c, 0, 0, 0, 1); CGContextSetRGBStrokeColor(c, 0, 0, 0, 1);
    if (lw > 0) { CGContextSetLineWidth(c, lw); CGContextStrokePath(c); } else CGContextFillPath(c);
    CGContextRestoreGState(c);
}

// colore della sonda smorzato (collarino sobrio come sui connettori veri, non fluo)
- (RGBA)probe {
    CGFloat l = 0.3 * _accent.r + 0.59 * _accent.g + 0.11 * _accent.b;
    RGBA x; x.a = 1;
    x.r = MAX(0, MIN(1, (_accent.r * 0.62 + l * 0.38) * 0.80)); x.g = MAX(0, MIN(1, (_accent.g * 0.62 + l * 0.38) * 0.80)); x.b = MAX(0, MIN(1, (_accent.b * 0.62 + l * 0.38) * 0.80));
    return x;
}
// cilindro orizzontale: chiaro poco sopra il centro, scuro ai bordi
static void Cylinder(CGContextRef c, CGPathRef p, CGFloat top, CGFloat bot, RGBA base, double gloss) {
    RGBA cols[5] = { SH(base, -0.35), SH(base, 0.10 + gloss), SH(base, 0.03), SH(base, -0.22), SH(base, -0.55) };
    CGFloat locs[5] = { 0, 0.30, 0.50, 0.80, 1 };
    FillLinear(c, p, 0, top, 0, bot, cols, locs, 5);
}

- (NSString *)kind {
    if ([_sensor isEqualToString:@"ecg"]) return @"ecg";
    if ([_sensor isEqualToString:@"pads"]) return @"pads";
    if ([_sensor isEqualToString:@"nibp"]) return @"nibp";
    if ([_sensor isEqualToString:@"etco2"]) return @"co2";
    return @"circ";
}

- (void)render:(CGContextRef)c w:(CGFloat)w h:(CGFloat)h {
    if (_female) { [self renderSocket:c w:w h:h]; return; }
    CGFloat cy = h / 2, X = _cx, D = _d;
    RGBA shellBase = _light ? G(0.33, 255) : G(0.25, 255);
    int shAlpha = _light ? 95 : 150;
    NSString *kind = [self kind];
    RGBA probe = [self probe];
    BOOL ecg = [kind isEqualToString:@"ecg"], pads = [kind isEqualToString:@"pads"], nibp = [kind isEqualToString:@"nibp"], co2 = [kind isEqualToString:@"co2"];

    CGFloat capR = D / 2 - 4, capW, capH;
    if (ecg) { capW = D - 4; capH = D * 0.70; }
    else if (pads) { capW = D + 4; capH = D * 0.80; }
    else if (nibp) { capW = D * 0.66; capH = capW; }
    else if (co2) { capW = D * 0.56; capH = capW; }
    else { capW = 2 * capR; capH = capW; }
    CGFloat capL = X - capW / 2;
    CGFloat bodyH = pads ? D * 0.52 : ecg ? D * 0.46 : nibp ? D * 0.34 : co2 ? D * 0.26 : D * 0.42;
    CGFloat cableT = pads ? 11 : ecg ? 9.5 : nibp ? 8.5 : co2 ? 4.5 : ([_sensor hasPrefix:@"temp"] ? 6 : 7.5);
    CGFloat bodyR = capL + 6, bodyL = capL - (co2 ? 4 : 7);
    CGFloat bootL = MAX(6, bodyL - ((co2 || nibp) ? 9 : 15));
    CGFloat sag = 5, cableEnd = cy + sag;

    // ombra portata di tutto il connettore
    CGMutablePathRef sh = CGPathCreateMutable();
    CGPathAddRoundedRect(sh, NULL, CGRectMake(bootL, cy - bodyH / 2, bodyR - bootL, bodyH), MIN(bodyH / 2, (bodyR - bootL) / 2), bodyH / 2);
    if (ecg || pads) CGPathAddRoundedRect(sh, NULL, CGRectMake(capL, cy - capH / 2, capW, capH), 7, 7);
    else CGPathAddEllipseInRect(sh, NULL, CGRectMake(X - capW / 2, cy - capW / 2, capW, capW));
    [self shadow:c path:sh dx:1.2 dy:3.2 blur:3.2 alpha:shAlpha stroke:0];
    CGPathRelease(sh);
    CGMutablePathRef cablePath = CGPathCreateMutable();
    CGPathMoveToPoint(cablePath, NULL, bootL + 2, cy);
    CGPathAddCurveToPoint(cablePath, NULL, bootL * 0.55, cy, bootL * 0.35, cableEnd, -3, cableEnd);
    CGContextSetLineCap(c, kCGLineCapButt);
    [self shadow:c path:cablePath dx:0.8 dy:3.4 blur:2.6 alpha:shAlpha stroke:cableT];

    // cavo (o tubo)
    [self cable:c path:cablePath t:cableT co2:co2 nibp:nibp];
    CGPathRelease(cablePath);

    // pressacavo in gomma con anelli (rastremato verso il cavo)
    RGBA bootBase = co2 ? G(0.86, 255) : nibp ? SH(_cable, 0.05) : SH(shellBase, -0.30);
    CGFloat bTopR = bodyH * 0.40, bTopL = cableT * 0.62;
    CGMutablePathRef boot = CGPathCreateMutable();
    CGPathMoveToPoint(boot, NULL, bodyL + 1, cy - bTopR); CGPathAddLineToPoint(boot, NULL, bootL, cy - bTopL);
    CGPathAddLineToPoint(boot, NULL, bootL, cy + bTopL); CGPathAddLineToPoint(boot, NULL, bodyL + 1, cy + bTopR); CGPathCloseSubpath(boot);
    Cylinder(c, boot, cy - bTopR, cy + bTopR, bootBase, 0.04);
    CGPathRelease(boot);
    if (!co2) {
        int n = nibp ? 2 : 4;
        for (int i = 1; i <= n; i++) {
            CGFloat t = i / (n + 1.0), x = bodyL + 1 - (bodyL + 1 - bootL) * t, hh = bTopR + (bTopL - bTopR) * t;
            Line(c, x, cy - hh + 0.6, x, cy + hh - 0.6, 1.1, A8(150, 0, 0, 0));
            Line(c, x + 1.0, cy - hh + 1, x + 1.0, cy + hh * 0.2, 0.7, A8(45, 255, 255, 255));
        }
    }

    // corpo a gomito con il collarino colorato
    CGRect body = CGRectMake(bodyL, cy - bodyH / 2, bodyR - bodyL, bodyH);
    RGBA bodyCol = nibp ? G(0.62, 255) : co2 ? G(0.90, 255) : shellBase;
    CGPathRef bp = RRect(body, bodyH * 0.22);
    Cylinder(c, bp, CGRectGetMinY(body), CGRectGetMaxY(body), bodyCol, nibp ? 0.30 : 0.10);
    CGPathRelease(bp);
    CGFloat colW = co2 ? 3.5 : 5.5, colL = bodyL + 1.5;
    CGPathRef colp = CGPathCreateWithRect(CGRectMake(colL, CGRectGetMinY(body) + 0.3, colW, bodyH - 0.6), NULL);
    Cylinder(c, colp, CGRectGetMinY(body) + 0.3, CGRectGetMaxY(body) - 0.3, co2 ? RGB8(196, 168, 52) : probe, 0.08);
    CGPathRelease(colp);
    Line(c, colL, CGRectGetMinY(body) + 0.6, colL, CGRectGetMaxY(body) - 0.6, 0.7, A8(110, 0, 0, 0));
    Line(c, colL + colW, CGRectGetMinY(body) + 0.6, colL + colW, CGRectGetMaxY(body) - 0.6, 0.7, A8(110, 0, 0, 0));
    if (!co2) {   // linea di giunzione delle due metà del guscio
        Line(c, colL + colW + 1, cy + 0.4, bodyR - 2, cy + 0.4, 0.7, A8(120, 0, 0, 0));
        Line(c, colL + colW + 1, cy + 1.2, bodyR - 2, cy + 1.2, 0.7, A8(30, 255, 255, 255));
    }

    // testa sulla presa
    if (ecg) [self rectHead:c l:capL t:cy - capH / 2 w:capW h:capH base:shellBase probe:probe text:@"ECG" pads:NO];
    else if (pads) [self rectHead:c l:capL t:cy - capH / 2 w:capW h:capH base:SH(shellBase, -0.08) probe:probe text:nil pads:YES];
    else if (nibp) [self nibpHead:c x:X y:cy r:capW / 2];
    else if (co2) [self luerHead:c x:X y:cy r:capW / 2];
    else {
        NSString *t = [_sensor isEqualToString:@"spo2"] ? @"SpO2" : [_sensor isEqualToString:@"art"] ? @"IBP" : [_sensor isEqualToString:@"cvp"] ? @"PVC"
                    : [_sensor isEqualToString:@"temp2"] ? @"T2" : [_sensor isEqualToString:@"temp"] ? @"TEMP" : @"";
        [self roundHead:c x:X y:cy r:capW / 2 base:shellBase text:t];
    }
}

- (void)cable:(CGContextRef)c path:(CGPathRef)path t:(CGFloat)t co2:(BOOL)co2 nibp:(BOOL)nibp {
    CGContextSetLineCap(c, kCGLineCapButt);
    void (^stroke)(CGFloat, RGBA, CGFloat) = ^(CGFloat lw, RGBA col, CGFloat dy) {
        CGContextSaveGState(c); CGContextTranslateCTM(c, 0, dy); CGContextAddPath(c, path);
        setStroke(c, col); CGContextSetLineWidth(c, lw); CGContextStrokePath(c); CGContextRestoreGState(c);
    };
    if (co2) {   // tubicino trasparente: bordi grigi, interno chiaro, riflesso netto
        stroke(t, G(0.62, 235), 0); stroke(t * 0.55, G(0.90, 230), 0); stroke(t * 0.22, A8(220, 255, 255, 255), -t * 0.18);
        return;
    }
    RGBA base = nibp ? SH(_cable, 0.10) : _cable;
    stroke(t, SH(base, -0.55), 0);
    stroke(t * 0.78, base, -t * 0.04);
    stroke(t * 0.42, SH(base, 0.16), -t * 0.12);
    stroke(MAX(0.8, t * 0.12), A8(nibp ? 90 : 60, 255, 255, 255), -t * 0.20);
}

// testa circolare: zigrinatura sul bordo, faccia incassata con scritta incisa e indice rosso
- (void)roundHead:(CGContextRef)c x:(CGFloat)x y:(CGFloat)y r:(CGFloat)r base:(RGBA)base text:(NSString *)text {
    CGPathRef cp = Circle(x, y, r);
    RGBA rc[3] = { SH(base, 0.30), SH(base, 0.02), SH(base, -0.45) }; CGFloat rl[3] = { 0, 0.45, 1 };
    CGGradientRef g = MakeGrad(rc, rl, 3);
    CGContextSaveGState(c); CGContextAddPath(c, cp); CGContextClip(c);
    CGContextDrawRadialGradient(c, g, CGPointMake(x - r * 0.30, y - r * 0.45), 0, CGPointMake(x - r * 0.30, y - r * 0.45), r * 1.55, kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(c); CGGradientRelease(g); CGPathRelease(cp);
    int n = 40; CGFloat r0 = r - 5.5, r1 = r - 0.8;
    for (int i = 0; i < n; i++) {
        double a = i * 2 * M_PI / n; CGFloat ca = cos(a), sa = sin(a);
        CGFloat lit = (-sa * 0.7 - ca * 0.3);
        Line(c, x + ca * r0, y + sa * r0, x + ca * r1, y + sa * r1, 1.1, A8(120, 0, 0, 0));
        double a2 = a + 0.045; CGFloat c2 = cos(a2), s2 = sin(a2);
        Line(c, x + c2 * r0, y + s2 * r0, x + c2 * r1, y + s2 * r1, 1.1, A8((int)(28 + 40 * MAX(0, lit)), 255, 255, 255));
    }
    CGPathRef rim = Circle(x, y, r - 0.5);
    RGBA ec[3] = { A8(90, 255, 255, 255), A8(0, 255, 255, 255), A8(140, 0, 0, 0) }; CGFloat el[3] = { 0, 0.5, 1 };
    StrokeLinear(c, rim, 1, 0, y - r, 0, y + r, ec, el, 3); CGPathRelease(rim);
    CGFloat fr = r - 6.5;
    CGPathRef fp = Circle(x, y, fr);
    RGBA fc[3] = { SH(base, -0.28), SH(base, 0.0), SH(base, 0.10) };
    FillLinear(c, fp, 0, y - fr, 0, y + fr, fc, NULL, 3);
    RGBA fe[3] = { A8(150, 0, 0, 0), A8(40, 0, 0, 0), A8(70, 255, 255, 255) }; CGFloat fl[3] = { 0, 0.55, 1 };
    StrokeLinear(c, fp, 0.9, 0, y - fr, 0, y + fr, fe, fl, 3); CGPathRelease(fp);
    FillCircle(c, x, y - fr + 3.6, 1.7, RGB8(170, 40, 34));
    FillCircle(c, x - 0.5, y - fr + 3.1, 0.6, A8(110, 255, 255, 255));
    [self engrave:c text:text x:x baseline:y + 3.2 size:MIN(8.5, fr * 0.50)];
}

// spina rettangolare: ECG multipolare (zigrinatura sui fianchi, etichetta colorata) o placche (grossa, con levetta)
- (void)rectHead:(CGContextRef)c l:(CGFloat)l t:(CGFloat)t w:(CGFloat)w h:(CGFloat)h base:(RGBA)base probe:(RGBA)probe text:(NSString *)text pads:(BOOL)pads {
    CGFloat r = pads ? 8 : 7;
    CGPathRef rr = RRect(CGRectMake(l, t, w, h), r);
    RGBA c1[4] = { SH(base, 0.26), SH(base, 0.06), SH(base, -0.06), SH(base, -0.42) }; CGFloat l1[4] = { 0, 0.30, 0.70, 1 };
    FillLinear(c, rr, 0, t, 0, t + h, c1, l1, 4); CGPathRelease(rr);
    CGPathRef hi = RRect(CGRectMake(l + 2, t + 1.2, w - 4, h * 0.45 - 1.2), r - 1.5);
    RGBA c2[2] = { A8(55, 255, 255, 255), A8(0, 255, 255, 255) };
    FillLinear(c, hi, 0, t, 0, t + h * 0.45, c2, NULL, 2); CGPathRelease(hi);
    CGPathRef ed = RRect(CGRectMake(l + 0.5, t + 0.5, w - 1, h - 1), r);
    RGBA c3[3] = { A8(80, 255, 255, 255), A8(0, 0, 0, 0), A8(160, 0, 0, 0) }; CGFloat l3[3] = { 0, 0.5, 1 };
    StrokeLinear(c, ed, 1, 0, t, 0, t + h, c3, l3, 3); CGPathRelease(ed);
    CGFloat gw = pads ? 9 : 7; int n = pads ? 9 : 7;
    for (int side = 0; side <= 1; side++) {
        CGFloat gx = side == 0 ? l + 3 : l + w - 3 - gw;
        for (int i = 0; i < n; i++) {
            CGFloat gy = t + h * 0.18 + (h * 0.64) * i / (n - 1);
            FillRectC(c, gx, gy - 0.6, gx + gw, gy + 0.5, A8(140, 0, 0, 0));
            FillRectC(c, gx, gy + 0.5, gx + gw, gy + 1.2, A8(38, 255, 255, 255));
        }
    }
    CGFloat fl = l + gw + 5, fr = l + w - gw - 5;
    FillRectC(c, fl, t + 3, fl + 0.7, t + h - 3, A8(110, 0, 0, 0)); FillRectC(c, fr - 0.7, t + 3, fr, t + h - 3, A8(110, 0, 0, 0));
    FillRectC(c, fl + 0.7, t + 3, fl + 1.4, t + h - 3, A8(30, 255, 255, 255));
    if (pads) {
        CGFloat lw = (fr - fl) * 0.62, lx = (fl + fr) / 2 - lw / 2;
        CGRect lever = CGRectMake(lx, t + 3.5, lw, h * 0.22);
        CGPathRef lp = RRect(lever, 2.5);
        RGBA lc[2] = { SH(base, 0.32), SH(base, -0.20) };
        FillLinear(c, lp, 0, CGRectGetMinY(lever), 0, CGRectGetMaxY(lever), lc, NULL, 2); CGPathRelease(lp);
        FillRectC(c, CGRectGetMinX(lever) + 1, CGRectGetMaxY(lever), CGRectGetMaxX(lever) - 1, CGRectGetMaxY(lever) + 1, A8(150, 0, 0, 0));
        for (int i = 0; i < 4; i++) { CGFloat gx = CGRectGetMinX(lever) + lw * (0.2 + 0.2 * i); FillRectC(c, gx, CGRectGetMinY(lever) + 2, gx + 0.8, CGRectGetMaxY(lever) - 2, A8(90, 0, 0, 0)); }
        CGFloat cx0 = (fl + fr) / 2, cy0 = t + h * 0.54, s = h * 0.15;
        CGMutablePathRef bolt = CGPathCreateMutable();
        CGPathMoveToPoint(bolt, NULL, cx0 + s * 0.25, cy0 - s); CGPathAddLineToPoint(bolt, NULL, cx0 - s * 0.55, cy0 + s * 0.12);
        CGPathAddLineToPoint(bolt, NULL, cx0 - s * 0.02, cy0 + s * 0.12); CGPathAddLineToPoint(bolt, NULL, cx0 - s * 0.25, cy0 + s);
        CGPathAddLineToPoint(bolt, NULL, cx0 + s * 0.55, cy0 - s * 0.12); CGPathAddLineToPoint(bolt, NULL, cx0 + s * 0.02, cy0 - s * 0.12); CGPathCloseSubpath(bolt);
        CGContextSaveGState(c); CGContextTranslateCTM(c, 0, 0.7); CGContextAddPath(c, bolt); setFill(c, A8(55, 255, 255, 255)); CGContextFillPath(c); CGContextRestoreGState(c);
        CGContextAddPath(c, bolt); setFill(c, A8(170, 0, 0, 0)); CGContextFillPath(c); CGPathRelease(bolt);
        CGRect tag = CGRectMake(fl + 3, t + h - 3.5 - h * 0.13, fr - fl - 6, h * 0.13);
        CGPathRef tp = RRect(tag, 1.5);
        RGBA tc[2] = { SH(probe, 0.10), SH(probe, -0.20) };
        FillLinear(c, tp, 0, CGRectGetMinY(tag), 0, CGRectGetMaxY(tag), tc, NULL, 2); CGPathRelease(tp);
    } else {
        CGRect tag = CGRectMake(fl + 3, t + h * 0.30, fr - fl - 6, h * 0.40);
        CGPathRef tp = RRect(tag, 2);
        RGBA tc[2] = { SH(probe, 0.10), SH(probe, -0.22) };
        FillLinear(c, tp, 0, CGRectGetMinY(tag), 0, CGRectGetMaxY(tag), tc, NULL, 2);
        CGContextAddPath(c, tp); setStroke(c, A8(120, 0, 0, 0)); CGContextSetLineWidth(c, 0.7); CGContextStrokePath(c); CGPathRelease(tp);
        if (text) [self engrave:c text:text x:CGRectGetMidX(tag) baseline:CGRectGetMidY(tag) + 3 size:MIN(9, tag.size.height * 0.62)];
    }
}

// raccordo NIBP: ghiera metallica zigrinata con il tubo che entra al centro
- (void)nibpHead:(CGContextRef)c x:(CGFloat)x y:(CGFloat)y r:(CGFloat)r {
    CGPathRef cp = Circle(x, y, r);
    RGBA g1[3] = { G(0.92, 255), G(0.66, 255), G(0.36, 255) }; CGFloat l1[3] = { 0, 0.5, 1 };
    CGGradientRef g = MakeGrad(g1, l1, 3);
    CGContextSaveGState(c); CGContextAddPath(c, cp); CGContextClip(c);
    CGContextDrawRadialGradient(c, g, CGPointMake(x - r * 0.35, y - r * 0.45), 0, CGPointMake(x - r * 0.35, y - r * 0.45), r * 1.6, kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(c); CGGradientRelease(g); CGPathRelease(cp);
    int n = 28; CGFloat r0 = r - 3.5, r1 = r - 0.6;
    for (int i = 0; i < n; i++) { double a = i * 2 * M_PI / n; Line(c, x + cos(a) * r0, y + sin(a) * r0, x + cos(a) * r1, y + sin(a) * r1, 1, A8(90, 0, 0, 0)); }
    StrokeCircle(c, x, y, r - 0.5, 1, A8(140, 0, 0, 0));
    CGFloat tr = r * 0.50;
    CGPathRef tp = Circle(x, y, tr);
    RGBA g2[3] = { SH(_cable, 0.35), SH(_cable, 0.05), SH(_cable, -0.45) };
    CGGradientRef gg = MakeGrad(g2, NULL, 3);
    CGContextSaveGState(c); CGContextAddPath(c, tp); CGContextClip(c);
    CGContextDrawRadialGradient(c, gg, CGPointMake(x - tr * 0.3, y - tr * 0.4), 0, CGPointMake(x - tr * 0.3, y - tr * 0.4), tr * 1.5, kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(c); CGGradientRelease(gg); CGPathRelease(tp);
    FillCircle(c, x, y, tr * 0.38, A8(160, 0, 0, 0));
    StrokeCircle(c, x, y + tr * 0.10, tr * 0.38, 0.6, A8(60, 255, 255, 255));
}

// linea CO2: ghiera luer in plastica bianca con alette, tubicino trasparente
- (void)luerHead:(CGContextRef)c x:(CGFloat)x y:(CGFloat)y r:(CGFloat)r {
    CGPathRef ear = RRect(CGRectMake(x - r * 1.18, y - r * 0.32, r * 2.36, r * 0.64), r * 0.3);
    RGBA e[3] = { G(0.97, 255), G(0.86, 255), G(0.62, 255) };
    FillLinear(c, ear, 0, y - r * 0.32, 0, y + r * 0.32, e, NULL, 3); CGPathRelease(ear);
    CGPathRef cp = Circle(x, y, r);
    RGBA g1[3] = { G(1.0, 255), G(0.88, 255), G(0.60, 255) }; CGFloat l1[3] = { 0, 0.5, 1 };
    CGGradientRef g = MakeGrad(g1, l1, 3);
    CGContextSaveGState(c); CGContextAddPath(c, cp); CGContextClip(c);
    CGContextDrawRadialGradient(c, g, CGPointMake(x - r * 0.3, y - r * 0.45), 0, CGPointMake(x - r * 0.3, y - r * 0.45), r * 1.6, kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(c); CGGradientRelease(g); CGPathRelease(cp);
    StrokeCircle(c, x, y, r - 0.5, 0.9, A8(120, 0, 0, 0));
    StrokeCircle(c, x, y, r * 0.62, 0.9, A8(70, 0, 0, 0));
    FillCircle(c, x, y, r * 0.40, RGB8(196, 168, 52));
    FillCircle(c, x, y, r * 0.18, A8(170, 40, 40, 40));
}

#pragma mark - presa libera

- (void)renderSocket:(CGContextRef)c w:(CGFloat)w h:(CGFloat)h {
    CGFloat x = _cx, y = h / 2, R = _d / 2;
    NSString *kind = [self kind];
    // sede incassata nella scocca: ombra interna in alto e filo di luce in basso
    CGPathRef seat = Circle(x, y, R + 0.6);
    RGBA s1[3] = { A8(_light ? 120 : 200, 0, 0, 0), A8(40, 0, 0, 0), A8(_light ? 200 : 55, 255, 255, 255) }; CGFloat sl[3] = { 0, 0.55, 1 };
    StrokeLinear(c, seat, 2.2, 0, y - R - 1.5, 0, y + R + 1.5, s1, sl, 3); CGPathRelease(seat);
    // ghiera colorata con volume
    CGPathRef ring = Circle(x, y, R - 0.2);
    RGBA rc[4] = { SH(_accent, 0.22), _accent, SH(_accent, -0.30), SH(_accent, -0.48) }; CGFloat rl[4] = { 0, 0.35, 0.8, 1 };
    rc[1].a = 1;
    FillLinear(c, ring, 0, y - R, 0, y + R, rc, rl, 4); CGPathRelease(ring);
    // fondo concavo in plastica scura
    CGFloat fr = R - 3.4;
    CGPathRef fp = Circle(x, y, fr);
    RGBA fc[3] = { SH(_face, -0.55), SH(_face, -0.10), SH(_face, 0.14) }; CGFloat fl[3] = { 0, 0.45, 1 };
    FillLinear(c, fp, 0, y - fr, 0, y + fr, fc, fl, 3); CGPathRelease(fp);
    CGPathRef fe = Circle(x, y, fr - 0.4);
    RGBA ec[3] = { A8(170, 0, 0, 0), A8(0, 0, 0, 0), A8(60, 255, 255, 255) }; CGFloat el[3] = { 0, 0.5, 1 };
    StrokeLinear(c, fe, 1, 0, y - fr, 0, y + fr, ec, el, 3); CGPathRelease(fe);
    if ([kind isEqualToString:@"circ"]) [self portCirc:c x:x y:y fr:fr];
    else if ([kind isEqualToString:@"ecg"]) [self portRect:c x:x y:y w:fr * 1.30 h:fr * 0.78 rows:2 cols:6 pads:NO];
    else if ([kind isEqualToString:@"pads"]) [self portRect:c x:x y:y w:fr * 1.42 h:fr * 0.92 rows:1 cols:3 pads:YES];
    else if ([kind isEqualToString:@"nibp"]) [self portNibp:c x:x y:y fr:fr];
    else [self portLuer:c x:x y:y fr:fr];
}

static void Hole(CGContextRef c, CGFloat x, CGFloat y, CGFloat r) {
    CGPathRef p = Circle(x, y, r);
    RGBA g[3] = { RGB8(120, 98, 44), RGB8(222, 190, 104), RGB8(150, 120, 52) };
    FillLinear(c, p, 0, y - r, 0, y + r, g, NULL, 3); CGPathRelease(p);
    FillCircle(c, x, y + 0.15, r * 0.55, RGB8(8, 8, 8));
}

- (void)portCirc:(CGContextRef)c x:(CGFloat)x y:(CGFloat)y fr:(CGFloat)fr {
    CGFloat mr = fr * 0.80;
    CGPathRef mp = Circle(x, y, mr);
    RGBA m[4] = { G(0.30, 255), G(0.78, 255), G(0.52, 255), G(0.86, 255) }; CGFloat ml[4] = { 0, 0.25, 0.7, 1 };
    FillLinear(c, mp, 0, y - mr, 0, y + mr, m, ml, 4); CGPathRelease(mp);
    CGFloat ir = mr - 2.4;
    CGPathRef ip = Circle(x, y, ir);
    RGBA ic[2] = { G(0.02, 255), G(0.10, 255) };
    FillLinear(c, ip, 0, y - ir, 0, y + ir, ic, NULL, 2); CGPathRelease(ip);
    FillRectC(c, x - 1.6, y - mr - 0.2, x + 1.6, y - ir + 2.2, G(0.48, 255));
    FillRectC(c, x - 1.0, y - ir - 0.4, x + 1.0, y - ir + 2.0, G(0.04, 255));
    BOOL temp = [_sensor hasPrefix:@"temp"];
    int n = temp ? 4 : 6;
    CGFloat pr = ir * 0.56, hr = MIN(1.9, ir * 0.16);
    for (int i = 0; i < n; i++) { double a = -M_PI / 2 + M_PI / n + i * 2 * M_PI / n; Hole(c, x + pr * cos(a), y + pr * sin(a), hr); }
    if (!temp) Hole(c, x, y, hr);
}

- (void)portRect:(CGContextRef)c x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w h:(CGFloat)h rows:(int)rows cols:(int)cols pads:(BOOL)pads {
    CGFloat l = x - w / 2, t = y - h / 2;
    CGPathRef fr = RRect(CGRectMake(l - 2, t - 2, w + 4, h + 4), 5);
    RGBA f[4] = { G(0.20, 255), G(pads ? 0.42 : 0.62, 255), G(0.36, 255), G(0.70, 255) }; CGFloat fl[4] = { 0, 0.2, 0.75, 1 };
    FillLinear(c, fr, 0, t - 2, 0, t + h + 2, f, fl, 4); CGPathRelease(fr);
    CGPathRef in = RRect(CGRectMake(l, t, w, h), 3.5);
    RGBA ic[2] = { G(0.01, 255), G(0.09, 255) };
    FillLinear(c, in, 0, t, 0, t + h, ic, NULL, 2); CGPathRelease(in);
    CGFloat ch = h * 0.28;
    setFill(c, G(0.30, 255));
    CGContextMoveToPoint(c, l, t + h - ch); CGContextAddLineToPoint(c, l + ch, t + h); CGContextAddLineToPoint(c, l, t + h); CGContextClosePath(c); CGContextFillPath(c);
    CGContextMoveToPoint(c, l + w, t + h - ch); CGContextAddLineToPoint(c, l + w - ch, t + h); CGContextAddLineToPoint(c, l + w, t + h); CGContextClosePath(c); CGContextFillPath(c);
    if (pads) {
        for (int i = 0; i < cols; i++) Hole(c, l + w * (0.22 + 0.28 * i), y + 0.5, MIN(3.6, h * 0.20));
        CGPathRef gp = RRect(CGRectMake(l + w * 0.30, t + 1.6, w * 0.40, 2.4), 1);
        CGContextAddPath(c, gp); setFill(c, G(0.34, 255)); CGContextFillPath(c); CGPathRelease(gp);
    } else {
        CGFloat hr = MIN(1.6, w / (cols * 4.2)), pitch = w * 0.72 / (cols - 1);
        for (int r = 0; r < rows; r++) {
            int n = r == 0 ? cols : cols - 1;
            CGFloat x0 = l + w * 0.14 + (r == 0 ? 0 : pitch / 2);
            CGFloat py = t + h * (rows == 1 ? 0.5 : (0.34 + 0.34 * r));
            for (int i = 0; i < n; i++) Hole(c, x0 + pitch * i, py, hr);
        }
    }
}

- (void)portNibp:(CGContextRef)c x:(CGFloat)x y:(CGFloat)y fr:(CGFloat)fr {
    CGFloat hr = fr * 0.74;
    CGMutablePathRef hex = CGPathCreateMutable();
    for (int i = 0; i < 6; i++) { double a = M_PI / 6 + i * M_PI / 3; CGFloat px = x + hr * cos(a), py = y + hr * sin(a); if (i == 0) CGPathMoveToPoint(hex, NULL, px, py); else CGPathAddLineToPoint(hex, NULL, px, py); }
    CGPathCloseSubpath(hex);
    RGBA h[3] = { G(0.86, 255), G(0.58, 255), G(0.38, 255) };
    FillLinear(c, hex, 0, y - hr, 0, y + hr, h, NULL, 3);
    CGContextAddPath(c, hex); setStroke(c, A8(140, 0, 0, 0)); CGContextSetLineWidth(c, 0.8); CGContextStrokePath(c); CGPathRelease(hex);
    CGFloat nr = hr * 0.62;
    CGPathRef np = Circle(x, y, nr);
    RGBA g1[3] = { G(0.97, 255), G(0.70, 255), G(0.40, 255) }; CGFloat l1[3] = { 0, 0.5, 1 };
    CGGradientRef g = MakeGrad(g1, l1, 3);
    CGContextSaveGState(c); CGContextAddPath(c, np); CGContextClip(c);
    CGContextDrawRadialGradient(c, g, CGPointMake(x - nr * 0.3, y - nr * 0.4), 0, CGPointMake(x - nr * 0.3, y - nr * 0.4), nr * 1.5, kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(c); CGGradientRelease(g); CGPathRelease(np);
    StrokeCircle(c, x, y, nr * 0.70, 0.8, A8(90, 0, 0, 0));
    FillCircle(c, x, y, nr * 0.34, G(0.06, 255));
}

- (void)portLuer:(CGContextRef)c x:(CGFloat)x y:(CGFloat)y fr:(CGFloat)fr {
    CGFloat r = fr * 0.62;
    CGPathRef p = Circle(x, y, r);
    RGBA g1[3] = { G(0.92, 255), G(0.74, 255), G(0.44, 255) }; CGFloat l1[3] = { 0, 0.5, 1 };
    CGGradientRef g = MakeGrad(g1, l1, 3);
    CGContextSaveGState(c); CGContextAddPath(c, p); CGContextClip(c);
    CGContextDrawRadialGradient(c, g, CGPointMake(x - r * 0.3, y - r * 0.4), 0, CGPointMake(x - r * 0.3, y - r * 0.4), r * 1.6, kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(c); CGGradientRelease(g); CGPathRelease(p);
    for (int i = 1; i <= 2; i++) StrokeCircle(c, x, y, r * (1 - 0.18 * i), 0.8, A8(80, 0, 0, 0));
    FillCircle(c, x, y, r * 0.30, G(0.05, 255));
}

// scritta incisa nella plastica: scura, con il filo di luce sotto (mai specchiata, anche con il cavo a destra)
- (void)engrave:(CGContextRef)c text:(NSString *)text x:(CGFloat)x baseline:(CGFloat)baseline size:(CGFloat)size {
    if (!text.length || size < 4) return;
    UIFont *f = [UIFont fontWithName:@"HelveticaNeue-CondensedBold" size:size] ?: [UIFont boldSystemFontOfSize:size];
    CGSize sz = [text sizeWithAttributes:@{NSFontAttributeName: f}];
    CGFloat top = baseline - f.ascender;
    CGContextSaveGState(c);
    if (_mirror) { CGContextTranslateCTM(c, x, 0); CGContextScaleCTM(c, -1, 1); CGContextTranslateCTM(c, -x, 0); }
    [text drawAtPoint:CGPointMake(x - sz.width / 2, top + 0.7) withAttributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:60 / 255.0]}];
    [text drawAtPoint:CGPointMake(x - sz.width / 2, top) withAttributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: [UIColor colorWithWhite:0 alpha:185 / 255.0]}];
    CGContextRestoreGState(c);
}

@end

#pragma mark - SFSocketPanel

@interface SFSockEntry : NSObject
@property (nonatomic, copy) NSString *sensor, *label;
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, strong) SFPlugArt *port, *plug;
@property (nonatomic, strong) UIColor *accent;
@property (nonatomic, strong) UILabel *tag;
@property (nonatomic) BOOL apart, on;
@end
@implementation SFSockEntry
@end

@implementation SFSocketPanel {
    NSMutableArray<SFSockEntry *> *_socks;
    UIColor *_labelColor, *_face, *_cable; BOOL _light;
}

- (instancetype)initWithFrame:(CGRect)frame labelColor:(UIColor *)label socketFace:(UIColor *)face cable:(UIColor *)cable lightBody:(BOOL)lightBody {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        _socks = [NSMutableArray array]; _labelColor = label; _face = face; _cable = cable; _light = lightBody;
        _axisFraction = 0.56; _topInset = 22; _bottomInset = 8; _maxDiameter = 54;
        _labelFont = [UIFont boldSystemFontOfSize:11];
    }
    return self;
}

- (UIButton *)addSocket:(NSString *)sensor label:(NSString *)label accent:(UIColor *)accent apart:(BOOL)apart {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    NSString *id_ = [[label stringByReplacingOccurrencesOfString:@"₂" withString:@"2"] uppercaseString];
    b.accessibilityIdentifier = [@"PLUG-" stringByAppendingString:id_];
    UILabel *t = [[UILabel alloc] init];
    t.textAlignment = NSTextAlignmentCenter; t.font = _labelFont; t.textColor = _labelColor; t.text = label;
    t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.6; t.backgroundColor = [UIColor clearColor]; t.userInteractionEnabled = NO;
    [b addSubview:t];
    [self addSubview:b];
    SFSockEntry *e = [SFSockEntry new];
    e.sensor = sensor; e.label = label; e.button = b; e.accent = accent ?: SFSideAccent(sensor); e.tag = t; e.apart = apart;
    [_socks addObject:e];
    [self relayout];
    return b;
}

- (UIButton *)buttonForSensor:(NSString *)sensor {
    for (SFSockEntry *e in _socks) if ([e.sensor isEqualToString:sensor]) return e.button;
    return nil;
}

- (void)relayout {
    NSUInteger n = _socks.count; CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    if (!n || W <= 0) return;
    if (_horizontal) { [self relayoutRow]; return; }
    CGFloat top = _topInset, bottom = H - _bottomInset, gapApart = 30;
    NSUInteger nApart = 0; for (SFSockEntry *e in _socks) if (e.apart) nApart++;
    CGFloat row = MIN(104, (bottom - top - gapApart * nApart) / n);
    CGFloat groupH = row * n + gapApart * nApart;
    CGFloat yAcc = nApart > 0 ? bottom - groupH : top + ((bottom - top) - groupH) / 2;
    // iPAD (verifica 04/12): nelle strisce strette (60-70 pt, 4:3 senza fasce) la ghiera era larga solo W-34 = 26 pt, spine
    // minuscole rispetto ad Android; il cavo esce comunque a sinistra fuori dallo schermo: basta un margine di 8 pt per lato
    CGFloat d = MIN(_maxDiameter, MIN(W - 16, row - 26));
    CGFloat cx = round(W * (_cableRight ? 1 - _axisFraction : _axisFraction));
    for (SFSockEntry *s in _socks) {
        if (s.apart) yAcc += gapApart;
        CGFloat y = yAcc; yAcc += row;
        s.button.frame = CGRectMake(0, round(y), W, round(row));            // tutta la riga è toccabile
        CGFloat cy = 6 + d / 2, ah = d + 24;
        CGRect af = CGRectMake(0, round(cy - ah / 2), W, ah);
        [s.port removeFromSuperview]; [s.plug removeFromSuperview];
        SFPlugArt *port = [[SFPlugArt alloc] initWithFrame:af sensor:s.sensor accent:s.accent cx:cx d:d lightBody:_light cableTone:_cable female:YES faceTone:_face cableRight:_cableRight];
        [s.button insertSubview:port atIndex:0];
        SFPlugArt *art = [[SFPlugArt alloc] initWithFrame:af sensor:s.sensor accent:s.accent cx:cx d:d lightBody:_light cableTone:_cable female:NO faceTone:_face cableRight:_cableRight];
        art.hidden = !s.on;
        [s.button insertSubview:art aboveSubview:port];
        s.port = port; s.plug = art;
        CGFloat lw = 2 * MIN(cx - 2, W - 2 - cx);                          // scritta centrata sull'asse della presa (BugFix #12/#14)
        s.tag.frame = CGRectMake(cx - lw / 2, round(cy + d / 2 + 3), lw, 15);
    }
}

// fila orizzontale: [etichetta][presa] per cella; la spina inserita è ruotata di 90° e il cavo scende fuori dallo schermo
- (void)relayoutRow {
    NSUInteger n = _socks.count; CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    CGFloat cell = floor(W / n), lw = _labelWidth > 0 ? _labelWidth : 26;
    CGFloat d = MIN(_maxDiameter, MIN(H - 8, cell - lw - 6));
    CGFloat down = MAX(H, 30);                                         // lunghezza del cavo verso il basso
    for (NSUInteger i = 0; i < n; i++) {
        SFSockEntry *s = _socks[i];
        s.button.frame = CGRectMake(i * cell, 0, cell, H);
        s.button.clipsToBounds = NO;
        CGFloat capX = lw + 3 + d / 2, capY = H / 2;
        [s.port removeFromSuperview]; [s.plug removeFromSuperview];
        CGFloat ah = d + 24;
        SFPlugArt *port = [[SFPlugArt alloc] initWithFrame:CGRectMake(capX - ah / 2, capY - ah / 2, ah, ah) sensor:s.sensor accent:s.accent cx:ah / 2 d:d
                                                 lightBody:_light cableTone:_cable female:YES faceTone:_face cableRight:NO];
        [s.button insertSubview:port atIndex:0];
        CGFloat cx = down, Wa = cx + d / 2 + 8;
        SFPlugArt *art = [[SFPlugArt alloc] initWithFrame:CGRectMake(0, 0, Wa, ah) sensor:s.sensor accent:s.accent cx:cx d:d
                                                lightBody:_light cableTone:_cable female:NO faceTone:_face cableRight:NO];
        art.transform = CGAffineTransformMakeRotation(-M_PI_2);         // cavo verso il basso
        art.center = CGPointMake(capX, capY - (Wa / 2 - cx));
        art.hidden = !s.on;
        [s.button insertSubview:art aboveSubview:port];
        s.port = port; s.plug = art;
        s.tag.frame = CGRectMake(0, 0, lw, H);
        s.tag.textAlignment = NSTextAlignmentRight;
    }
}

- (void)layoutSubviews { [super layoutSubviews]; }

- (void)setConnected:(BOOL)on sensor:(NSString *)sensor {
    for (SFSockEntry *s in _socks) if ([s.sensor isEqualToString:sensor] && s.on != on) { s.on = on; s.plug.hidden = !on; }
}

- (void)syncWithSnapshot:(SLSnapshot *)s {
    for (SFSockEntry *e in _socks) [self setConnected:SFSensorConnected(s, e.sensor) sensor:e.sensor];
}

- (void)setCableRight:(BOOL)cableRight { if (_cableRight != cableRight) { _cableRight = cableRight; [self relayout]; } }
- (void)setHorizontal:(BOOL)h { if (_horizontal != h) { _horizontal = h; [self relayout]; } }
- (void)setAxisFraction:(CGFloat)a { if (_axisFraction != a) { _axisFraction = a; [self relayout]; } }

@end

BOOL SFSensorConnected(SLSnapshot *s, NSString *k) {
    if (!s || !k) return NO;
    if ([k isEqualToString:@"ecg"]) return s.ecgConnected;
    if ([k isEqualToString:@"spo2"]) return s.spo2Connected;
    if ([k isEqualToString:@"nibp"]) return s.nibpConnected;
    if ([k isEqualToString:@"etco2"]) return s.etco2Connected;
    if ([k isEqualToString:@"art"]) return s.artConnected;
    if ([k isEqualToString:@"temp"]) return s.tempConnected;
    if ([k isEqualToString:@"pads"]) return s.padsConnected;
    if ([k isEqualToString:@"cvp"]) return SFBool(s, @"cvpConnected", NO);
    if ([k isEqualToString:@"temp2"]) return SFBool(s, @"temp2Connected", NO);
    return SFBool(s, [k stringByAppendingString:@"Connected"], NO);
}

BOOL SFPlugToggle(SimulationState *state, NSString *sensor) {
    BOOL on = SFSensorConnected([state snapshot], sensor);
    [state applyCommand:@{@"command": @"set_sensor", @"value": @{@"sensor": sensor, @"connected": @((BOOL)!on)}} error:NULL];
    return SFSensorConnected([state snapshot], sensor);
}
