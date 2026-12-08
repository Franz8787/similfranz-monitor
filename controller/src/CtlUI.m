#import "CtlUI.h"
#import <QuartzCore/QuartzCore.h>
#import "SFLog.h"
BOOL CtlFitLog = NO;      // diagnosi: scrive nel log come è stato adattato il testo di ogni pulsante

BOOL CtlLight = NO;
// colore al p sul bianco, opaco: la tinta non cambia con il fondo che c'è sotto (carta o superficie incassata)
static void CtlRGBA(UIColor *c, CGFloat *r, CGFloat *g, CGFloat *b) { CGFloat a = 0; if (![c getRed:r green:g blue:b alpha:&a]) { CGFloat w = 0; [c getWhite:&w alpha:&a]; *r = *g = *b = w; } }
static double CtlCR(UIColor *a, UIColor *b) { double x = CtlLuma(a), y = CtlLuma(b); return (MAX(x, y) + 0.05) / (MIN(x, y) + 0.05); }
UIColor *CtlOver(UIColor *c, CGFloat a, UIColor *bg) { CGFloat r, g, b, R, G, B; CtlRGBA(c, &r, &g, &b); CtlRGBA(bg, &R, &G, &B); return CtlRGB(r * a + R * (1 - a), g * a + G * (1 - a), b * a + B * (1 - a)); }
UIColor *CtlReadable(UIColor *ink, UIColor *bg, CGFloat min) {
    if (!ink || !bg || CtlCR(ink, bg) >= min) return ink;
    UIColor *to = CtlLuma(bg) < 0.18 ? [UIColor whiteColor] : [UIColor blackColor];
    for (CGFloat t = 0.04; t <= 1.0; t += 0.04) { UIColor *c = CtlOver(to, t, ink); if (CtlCR(c, bg) >= min) return c; }
    return to;
}
UIColor *CtlFillForWhite(UIColor *c) {
    if (!c || CtlLight || CtlLuma(c) > 0.4) return c;
    CGFloat r, g, b; CtlRGBA(c, &r, &g, &b);
    for (CGFloat k = 1.0; k > 0.5; k -= 0.01) { UIColor *d = CtlRGB(r * k, g * k, b * k); if (CtlCR(d, [UIColor whiteColor]) >= 4.6) return d; }
    return c;
}
UIColor *CtlWash(UIColor *c, CGFloat p) { CGFloat r = 0, g = 0, b = 0, a = 0; [c getRed:&r green:&g blue:&b alpha:&a]; return CtlRGB(1 - (1 - r) * p, 1 - (1 - g) * p, 1 - (1 - b) * p); }
void CtlThemeLoad(void) { CtlLight = [[[NSUserDefaults standardUserDefaults] stringForKey:@"sf_theme"] isEqualToString:@"light"]; }

// Carta: nel tema chiaro bianca con un'ombra leggera (shadowPath aggiornato a ogni cambio di misura: niente rendering fuori schermo)
@interface CtlCardView : UIView @end
@implementation CtlCardView { CGSize _shadowFor; CGFloat _shadowR; }
- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.layer.shadowOpacity > 0 && (!CGSizeEqualToSize(_shadowFor, self.bounds.size) || _shadowR != self.layer.cornerRadius)) {
        _shadowFor = self.bounds.size; _shadowR = self.layer.cornerRadius;
        self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:self.layer.cornerRadius].CGPath;
    }
}
@end
UIView *CtlCard(CGRect frame) {
    UIView *v = [[CtlCardView alloc] initWithFrame:frame];
    v.backgroundColor = CTL_CARD; v.layer.cornerRadius = 12;
    if (CtlLight) {
        // livello 1: ombra quasi impercettibile nella tinta dei neutri, senza filo (o l'una o l'altro)
        v.layer.shadowColor = CTL_CARD_SHADOW.CGColor; v.layer.shadowOpacity = 0.07;
        v.layer.shadowRadius = 3; v.layer.shadowOffset = CGSizeMake(0, 1);
    }
    return v;
}
// Su iOS 9 UILabel ridisegna tutto il testo anche quando gli si ridà la stessa stringa: la regia riscrive decine di
// etichette (testo e colore) a ogni lettura dello stato (1-2 volte al secondo) e quasi sempre sono identici (~60 ridisegni/s
// inutili, misurati il 05/12). Questa etichetta salta il lavoro se il testo non cambia; il testo formattato (attributedText) passa sempre.
@interface CtlTextLabel : UILabel @end
@implementation CtlTextLabel { NSString *_last; BOOL _attr; }
- (void)setText:(NSString *)t {
    if (!_attr && _last && t && [t isEqualToString:_last]) return;
    [super setText:t]; _last = [t copy]; _attr = NO;
}
- (void)setTextColor:(UIColor *)c { if (!_attr && c && [c isEqual:self.textColor]) return; [super setTextColor:c]; }     // idem per il colore
- (void)setAttributedText:(NSAttributedString *)a { [super setAttributedText:a]; _attr = YES; }
@end

UILabel *CtlLabel(CGRect frame, NSString *text, CGFloat size, BOOL bold, UIColor *color) {
    UILabel *l = [[CtlTextLabel alloc] initWithFrame:frame];
    l.text = text; l.textColor = color; l.backgroundColor = [UIColor clearColor];
    l.font = bold ? [UIFont boldSystemFontOfSize:CtlFS(size)] : [UIFont systemFontOfSize:CtlFS(size)];
    return l;
}
// scala 0,88, ma nessun testo scende sotto 10 pt (didascalie leggibili a 60-80 cm): sotto quella soglia vale il più piccolo
// fra la misura scelta e 10
CGFloat CtlFS(CGFloat size) { CGFloat s = size * 0.88; if (s < 10) s = MIN(size, 10); return round(s * 2) / 2; }
UIFont *CtlDigits(CGFloat size, BOOL bold) {
    return [UIFont monospacedDigitSystemFontOfSize:CtlFS(size) weight:bold ? UIFontWeightBold : UIFontWeightRegular];
}

@implementation CtlScrollView
- (instancetype)initWithFrame:(CGRect)f { if ((self = [super initWithFrame:f])) { self.delaysContentTouches = NO; self.canCancelContentTouches = YES; } return self; }
- (BOOL)touchesShouldCancelInContentView:(UIView *)view { return ![view isKindOfClass:[UISlider class]]; }     // se il dito si muove vince lo scorrimento, anche sopra un pulsante
@end

double CtlLuma(UIColor *c) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![c getRed:&r green:&g blue:&b alpha:&a]) { CGFloat w = 0; [c getWhite:&w alpha:&a]; r = g = b = w; }
    double (^ch)(double) = ^double(double v) { return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4); };
    return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b);
}
UILabel *CtlPill(NSString *text, UIColor *fill) {
    UILabel *l = CtlLabel(CGRectZero, text, 10, YES, CtlLuma(fill) > 0.4 ? CTL_ON_LIGHT : CTL_ON_DARK);
    l.backgroundColor = CtlLuma(fill) > 0.4 ? fill : CtlFillForWhite(fill);      // scuro: rosso e blu scuriti quanto basta per il bianco
    if (CtlLight) {      // tema chiaro: badge a fondo tenue (colore al 14 % sul bianco, opaco) con testo saturo scuro e filo sottile
        CGFloat r = 0, g = 0, b = 0, a = 0; [fill getRed:&r green:&g blue:&b alpha:&a];
        l.backgroundColor = CtlWash(fill, 0.14);
        l.textColor = CtlReadable(CtlRGB(r * 0.78, g * 0.78, b * 0.78), l.backgroundColor, 4.6);
        l.layer.borderWidth = 0.5; l.layer.borderColor = [fill colorWithAlphaComponent:0.45].CGColor;
    } l.textAlignment = NSTextAlignmentCenter; l.layer.cornerRadius = 4; l.clipsToBounds = YES;
    l.userInteractionEnabled = NO;
    l.frame = CGRectMake(0, 0, ceil([text sizeWithAttributes:@{NSFontAttributeName: l.font}].width) + 10, 16);
    return l;
}
NSString *CtlVersionShown(void) { return [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @""; }

@implementation CtlDashBox
- (instancetype)initWithFrame:(CGRect)f color:(UIColor *)c {
    if ((self = [super initWithFrame:f])) { _color = c; _radius = 10; self.backgroundColor = [UIColor clearColor]; self.userInteractionEnabled = NO; self.contentMode = UIViewContentModeRedraw; }
    return self;
}
- (void)setColor:(UIColor *)c { if (![c isEqual:_color]) { _color = c; [self setNeedsDisplay]; } }
- (void)drawRect:(CGRect)rect {
    UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(self.bounds, 1, 1) cornerRadius:_radius];
    CGFloat dash[] = {7, 5}; [p setLineDash:dash count:2 phase:0]; p.lineWidth = 2; [_color setStroke]; [p stroke];
}
@end

#pragma mark - Icone

UIImage *CtlIcon(NSString *name, CGFloat S, UIColor *color) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(S, S), NO, 0);
    CGContextRef g = UIGraphicsGetCurrentContext();
    [color setStroke]; [color setFill];
    CGFloat u = S / 24.0;                       // disegnate su una griglia 24x24
    CGContextSetLineWidth(g, 2 * u); CGContextSetLineCap(g, kCGLineCapRound); CGContextSetLineJoin(g, kCGLineJoinRound);
#define PT(x, y) CGPointMake((x) * u, (y) * u)
    UIBezierPath *p = [UIBezierPath bezierPath]; p.lineWidth = 2 * u; p.lineCapStyle = kCGLineCapRound; p.lineJoinStyle = kCGLineJoinRound;
    if ([name isEqualToString:@"pause"]) {
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(6 * u, 5 * u, 4 * u, 14 * u) cornerRadius:1.2 * u] fill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(14 * u, 5 * u, 4 * u, 14 * u) cornerRadius:1.2 * u] fill];
    } else if ([name isEqualToString:@"play"] || [name isEqualToString:@"next"]) {
        [p moveToPoint:PT(7, 5)]; [p addLineToPoint:PT(19, 12)]; [p addLineToPoint:PT(7, 19)]; [p closePath]; [p fill]; [p stroke];
    } else if ([name isEqualToString:@"stop"]) {
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(6 * u, 6 * u, 12 * u, 12 * u) cornerRadius:2 * u] fill];
    } else if ([name hasPrefix:@"bell"]) {
        [p moveToPoint:PT(5, 17)]; [p addCurveToPoint:PT(7, 10) controlPoint1:PT(7, 15.5) controlPoint2:PT(7, 13)];
        [p addCurveToPoint:PT(12, 5) controlPoint1:PT(7, 7) controlPoint2:PT(9.2, 5)];
        [p addCurveToPoint:PT(17, 10) controlPoint1:PT(14.8, 5) controlPoint2:PT(17, 7)];
        [p addCurveToPoint:PT(19, 17) controlPoint1:PT(17, 13) controlPoint2:PT(17, 15.5)]; [p closePath]; [p stroke];
        UIBezierPath *c = [UIBezierPath bezierPath]; c.lineWidth = 2 * u; c.lineCapStyle = kCGLineCapRound;
        [c moveToPoint:PT(10.3, 20)]; [c addQuadCurveToPoint:PT(13.7, 20) controlPoint:PT(12, 21.6)]; [c stroke];
        if ([name hasSuffix:@"slash"]) { UIBezierPath *l = [UIBezierPath bezierPath]; l.lineWidth = 2 * u; l.lineCapStyle = kCGLineCapRound; [l moveToPoint:PT(4.5, 4.5)]; [l addLineToPoint:PT(19.5, 20.5)]; [l stroke]; }
    } else if ([name isEqualToString:@"gauge"]) {            // manometro: misura della pressione
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(4 * u, 4 * u, 16 * u, 16 * u)] stroke];
        [p moveToPoint:PT(12, 12)]; [p addLineToPoint:PT(16, 8.5)]; [p stroke];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(10.6 * u, 10.6 * u, 2.8 * u, 2.8 * u)] fill];
        for (int k = 0; k < 5; k++) { double a = M_PI * (1.0 + k / 4.0); UIBezierPath *t = [UIBezierPath bezierPath]; t.lineWidth = 1.4 * u; t.lineCapStyle = kCGLineCapRound;
            [t moveToPoint:PT(12 + 6.2 * cos(a), 12 + 6.2 * sin(a))]; [t addLineToPoint:PT(12 + 5 * cos(a), 12 + 5 * sin(a))]; [t stroke]; }
    } else if ([name isEqualToString:@"cpr"]) {              // cuore con le compressioni
        [p moveToPoint:PT(12, 20)]; [p addCurveToPoint:PT(4, 10.5) controlPoint1:PT(8, 17) controlPoint2:PT(4, 14)];
        [p addCurveToPoint:PT(12, 8.5) controlPoint1:PT(4, 6.2) controlPoint2:PT(10, 5.2)];
        [p addCurveToPoint:PT(20, 10.5) controlPoint1:PT(14, 5.2) controlPoint2:PT(20, 6.2)];
        [p addCurveToPoint:PT(12, 20) controlPoint1:PT(20, 14) controlPoint2:PT(16, 17)]; [p closePath]; [p stroke];
        UIBezierPath *e = [UIBezierPath bezierPath]; e.lineWidth = 1.6 * u; e.lineCapStyle = kCGLineCapRound; e.lineJoinStyle = kCGLineJoinRound;
        [e moveToPoint:PT(7, 12.5)]; [e addLineToPoint:PT(10, 12.5)]; [e addLineToPoint:PT(11.2, 10.2)]; [e addLineToPoint:PT(12.8, 15)]; [e addLineToPoint:PT(14, 12.5)]; [e addLineToPoint:PT(17, 12.5)]; [e stroke];
    } else if ([name isEqualToString:@"tap"]) {              // tocco: punto con due onde
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(9.5 * u, 9.5 * u, 5 * u, 5 * u)] fill];
        UIBezierPath *r1 = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(6 * u, 6 * u, 12 * u, 12 * u)]; r1.lineWidth = 1.6 * u; [r1 stroke];
        CGContextSetAlpha(g, 0.5);
        UIBezierPath *r2 = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(2.6 * u, 2.6 * u, 18.8 * u, 18.8 * u)]; r2.lineWidth = 1.4 * u; [r2 stroke];
    } else if ([name isEqualToString:@"monitor"]) {          // schermo con una traccia
        UIBezierPath *r = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3 * u, 5 * u, 18 * u, 13 * u) cornerRadius:2.4 * u]; r.lineWidth = 2 * u; [r stroke];
        UIBezierPath *e = [UIBezierPath bezierPath]; e.lineWidth = 1.5 * u; e.lineCapStyle = kCGLineCapRound; e.lineJoinStyle = kCGLineJoinRound;
        [e moveToPoint:PT(6, 12)]; [e addLineToPoint:PT(9.5, 12)]; [e addLineToPoint:PT(11, 8.5)]; [e addLineToPoint:PT(13, 15)]; [e addLineToPoint:PT(14.3, 12)]; [e addLineToPoint:PT(18, 12)]; [e stroke];
    } else if ([name isEqualToString:@"lungs"]) {            // polmoni: trachea e due lobi
        [p moveToPoint:PT(12, 4)]; [p addLineToPoint:PT(12, 11)]; [p moveToPoint:PT(12, 10)]; [p addLineToPoint:PT(9.5, 12.5)]; [p moveToPoint:PT(12, 10)]; [p addLineToPoint:PT(14.5, 12.5)]; [p stroke];
        UIBezierPath *l = [UIBezierPath bezierPath]; l.lineWidth = 1.8 * u; l.lineJoinStyle = kCGLineJoinRound;
        [l moveToPoint:PT(9.5, 8)]; [l addCurveToPoint:PT(4, 19) controlPoint1:PT(6, 9) controlPoint2:PT(3.5, 14)];
        [l addCurveToPoint:PT(9.5, 18) controlPoint1:PT(5, 20.5) controlPoint2:PT(8, 20)]; [l closePath]; [l stroke];
        UIBezierPath *r = [UIBezierPath bezierPath]; r.lineWidth = 1.8 * u; r.lineJoinStyle = kCGLineJoinRound;
        [r moveToPoint:PT(14.5, 8)]; [r addCurveToPoint:PT(20, 19) controlPoint1:PT(18, 9) controlPoint2:PT(20.5, 14)];
        [r addCurveToPoint:PT(14.5, 18) controlPoint1:PT(19, 20.5) controlPoint2:PT(16, 20)]; [r closePath]; [r stroke];
    } else if ([name isEqualToString:@"plus"]) {
        [p moveToPoint:PT(12, 5)]; [p addLineToPoint:PT(12, 19)]; [p moveToPoint:PT(5, 12)]; [p addLineToPoint:PT(19, 12)]; [p stroke];
    } else if ([name isEqualToString:@"trash"]) {
        [p moveToPoint:PT(5, 7)]; [p addLineToPoint:PT(19, 7)]; [p moveToPoint:PT(9.5, 7)]; [p addLineToPoint:PT(10.3, 4.5)]; [p addLineToPoint:PT(13.7, 4.5)]; [p addLineToPoint:PT(14.5, 7)];
        [p moveToPoint:PT(7, 7)]; [p addLineToPoint:PT(8, 20)]; [p addLineToPoint:PT(16, 20)]; [p addLineToPoint:PT(17, 7)]; [p stroke];
    } else if ([name isEqualToString:@"ecg"]) {              // elettrodi ECG: tre bottoni e una traccia
        CGFloat cs[3][2] = {{5, 6}, {19, 6}, {12, 19.5}};
        for (int i = 0; i < 3; i++) [[UIBezierPath bezierPathWithOvalInRect:CGRectMake((cs[i][0] - 2.3) * u, (cs[i][1] - 2.3) * u, 4.6 * u, 4.6 * u)] fill];
        UIBezierPath *e = [UIBezierPath bezierPath]; e.lineWidth = 1.6 * u; e.lineCapStyle = kCGLineCapRound; e.lineJoinStyle = kCGLineJoinRound;
        [e moveToPoint:PT(3, 13)]; [e addLineToPoint:PT(8, 13)]; [e addLineToPoint:PT(10, 9)]; [e addLineToPoint:PT(12.5, 16)]; [e addLineToPoint:PT(14.5, 13)]; [e addLineToPoint:PT(21, 13)]; [e stroke];
    } else if ([name isEqualToString:@"pads"]) {             // piastre: due placche con il fulmine
        UIBezierPath *a = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(2.5 * u, 4 * u, 8 * u, 11 * u) cornerRadius:2 * u]; a.lineWidth = 1.8 * u; [a stroke];
        UIBezierPath *b = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(13.5 * u, 9 * u, 8 * u, 11 * u) cornerRadius:2 * u]; b.lineWidth = 1.8 * u; [b stroke];
        [p moveToPoint:PT(13, 2.5)]; [p addLineToPoint:PT(10.5, 7.5)]; [p addLineToPoint:PT(13.5, 7.5)]; [p addLineToPoint:PT(11, 12.5)]; [p stroke];
    } else if ([name isEqualToString:@"finger"]) {           // sonda SpO₂: dito nella pinza
        UIBezierPath *f = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(8 * u, 2.5 * u, 8 * u, 19 * u) cornerRadius:4 * u]; f.lineWidth = 1.8 * u; [f stroke];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(5 * u, 9 * u, 14 * u, 7 * u) cornerRadius:2 * u] fill];
    } else if ([name isEqualToString:@"artline"]) {          // linea arteriosa: curva con l'incisura
        [p moveToPoint:PT(2.5, 17)]; [p addCurveToPoint:PT(7.5, 7) controlPoint1:PT(5, 16) controlPoint2:PT(6, 7)];
        [p addCurveToPoint:PT(10.5, 12) controlPoint1:PT(9, 7) controlPoint2:PT(9.5, 10.5)]; [p addLineToPoint:PT(11.5, 11)]; [p addCurveToPoint:PT(14, 17) controlPoint1:PT(12.5, 13) controlPoint2:PT(13, 17)];
        [p addCurveToPoint:PT(18, 7) controlPoint1:PT(15.5, 16) controlPoint2:PT(16.5, 7)]; [p addCurveToPoint:PT(21.5, 14) controlPoint1:PT(19.5, 7) controlPoint2:PT(20.5, 11)]; [p stroke];
    } else if ([name isEqualToString:@"co2"]) {              // capnografia: onda quadra della CO₂
        [p moveToPoint:PT(2.5, 18)]; [p addLineToPoint:PT(5, 18)]; [p addLineToPoint:PT(6.5, 8)]; [p addLineToPoint:PT(10.5, 7)]; [p addLineToPoint:PT(11.5, 18)];
        [p addLineToPoint:PT(13.5, 18)]; [p addLineToPoint:PT(15, 8)]; [p addLineToPoint:PT(19, 7)]; [p addLineToPoint:PT(20, 18)]; [p addLineToPoint:PT(21.5, 18)]; [p stroke];
    } else if ([name isEqualToString:@"thermo"]) {           // termometro
        UIBezierPath *t = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(9.5 * u, 2.5 * u, 5 * u, 13 * u) cornerRadius:2.5 * u]; t.lineWidth = 1.8 * u; [t stroke];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(7.5 * u, 14 * u, 9 * u, 8 * u)] fill];
        [p moveToPoint:PT(12, 8)]; [p addLineToPoint:PT(12, 15)]; [p stroke];
    } else if ([name isEqualToString:@"cuff"]) {             // bracciale NIBP: fascia con il tubo e la pompetta
        UIBezierPath *c = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3 * u, 4 * u, 12 * u, 9 * u) cornerRadius:2 * u]; c.lineWidth = 1.8 * u; [c stroke];
        [p moveToPoint:PT(9, 13)]; [p addCurveToPoint:PT(15, 19) controlPoint1:PT(9, 17) controlPoint2:PT(11, 19)]; [p stroke];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(15 * u, 15.5 * u, 6.5 * u, 6.5 * u)] fill];
    } else if ([name isEqualToString:@"power"]) {            // simbolo di accensione
        [p moveToPoint:PT(12, 3.5)]; [p addLineToPoint:PT(12, 11.5)]; [p stroke];
        UIBezierPath *a = [UIBezierPath bezierPath]; a.lineWidth = 2 * u; a.lineCapStyle = kCGLineCapRound;
        [a addArcWithCenter:PT(12, 13) radius:7.5 * u startAngle:-M_PI / 2 + 0.75 endAngle:-M_PI / 2 - 0.75 + 2 * M_PI clockwise:YES]; [a stroke];
    } else if ([name isEqualToString:@"bolt"]) {             // terapia elettrica: fulmine
        [p moveToPoint:PT(13.5, 2.5)]; [p addLineToPoint:PT(6, 13.5)]; [p addLineToPoint:PT(11.5, 13.5)]; [p addLineToPoint:PT(10.5, 21.5)]; [p addLineToPoint:PT(18, 10.5)]; [p addLineToPoint:PT(12.5, 10.5)]; [p closePath]; [p fill]; [p stroke];
    } else if ([name isEqualToString:@"camera"]) {           // videocamera (pannello «Sala»)
        UIBezierPath *r = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(2.5 * u, 6.5 * u, 13 * u, 11 * u) cornerRadius:2.2 * u]; r.lineWidth = 2 * u; [r stroke];
        [p moveToPoint:PT(15.5, 10.5)]; [p addLineToPoint:PT(21.5, 7.5)]; [p addLineToPoint:PT(21.5, 16.5)]; [p addLineToPoint:PT(15.5, 13.5)]; [p closePath]; [p stroke];
    } else if ([name isEqualToString:@"lock"]) {             // lucchetto (sola osservazione)
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(5 * u, 10.5 * u, 14 * u, 10.5 * u) cornerRadius:2 * u] fill];
        [p moveToPoint:PT(8, 10.5)]; [p addLineToPoint:PT(8, 8)]; [p addCurveToPoint:PT(16, 8) controlPoint1:PT(8, 2.5) controlPoint2:PT(16, 2.5)]; [p addLineToPoint:PT(16, 10.5)]; [p stroke];
    } else if ([name isEqualToString:@"info"]) {             // «i» cerchiata disegnata
        UIBezierPath *c = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(3 * u, 3 * u, 18 * u, 18 * u)]; c.lineWidth = 1.8 * u; [c stroke];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(10.8 * u, 6.6 * u, 2.4 * u, 2.4 * u)] fill];
        [p moveToPoint:PT(12, 11)]; [p addLineToPoint:PT(12, 17)]; [p stroke];
    } else if ([name isEqualToString:@"more"]) {             // tre puntini: menu di regia
        for (int i = 0; i < 3; i++) [[UIBezierPath bezierPathWithOvalInRect:CGRectMake((6 + 6 * i - 1.8) * u, 10.2 * u, 3.6 * u, 3.6 * u)] fill];
    } else if ([name hasPrefix:@"signal"]) {                  // tacche del segnale (signal.0…3)
        int n = [[name substringFromIndex:name.length - 1] intValue];
        for (int i = 0; i < 3; i++) {
            CGFloat h = 6 + i * 5;
            UIBezierPath *b = [UIBezierPath bezierPathWithRoundedRect:CGRectMake((4 + i * 6) * u, (20 - h) * u, 4 * u, h * u) cornerRadius:1 * u];
            if (i < n) [b fill]; else { b.lineWidth = 1.2 * u; [b stroke]; }
        }
    } else if ([name isEqualToString:@"tablet"]) {           // tablet (dispositivo)
        UIBezierPath *r = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(5 * u, 2.5 * u, 14 * u, 19 * u) cornerRadius:2.2 * u]; r.lineWidth = 1.8 * u; [r stroke];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(11 * u, 17.6 * u, 2 * u, 2 * u)] fill];
    } else if ([name isEqualToString:@"share"]) {            // condividi: riquadro con la freccia in su
        [p moveToPoint:PT(12, 3)]; [p addLineToPoint:PT(12, 14)]; [p moveToPoint:PT(8, 7)]; [p addLineToPoint:PT(12, 3)]; [p addLineToPoint:PT(16, 7)];
        [p moveToPoint:PT(8.5, 10)]; [p addLineToPoint:PT(5, 10)]; [p addLineToPoint:PT(5, 21)]; [p addLineToPoint:PT(19, 21)]; [p addLineToPoint:PT(19, 10)]; [p addLineToPoint:PT(15.5, 10)]; [p stroke];
    } else if ([name isEqualToString:@"doc"]) {              // documento (PDF)
        [p moveToPoint:PT(6, 2.5)]; [p addLineToPoint:PT(14, 2.5)]; [p addLineToPoint:PT(19, 7.5)]; [p addLineToPoint:PT(19, 21.5)]; [p addLineToPoint:PT(6, 21.5)]; [p closePath];
        [p moveToPoint:PT(14, 2.5)]; [p addLineToPoint:PT(14, 7.5)]; [p addLineToPoint:PT(19, 7.5)];
        [p moveToPoint:PT(9, 12)]; [p addLineToPoint:PT(16, 12)]; [p moveToPoint:PT(9, 16)]; [p addLineToPoint:PT(16, 16)]; [p stroke];
    }
    // altoparlante con 0, 1 o 2 onde ("speaker.0/1/2") oppure barrato ("speaker.slash"): il volume, mai come una batteria
    if ([name hasPrefix:@"speaker"]) {
        UIBezierPath *sp = [UIBezierPath bezierPath]; sp.lineWidth = 1.6 * u; sp.lineJoinStyle = kCGLineJoinRound;
        [sp moveToPoint:PT(3, 9.5)]; [sp addLineToPoint:PT(7, 9.5)]; [sp addLineToPoint:PT(11.5, 5.5)]; [sp addLineToPoint:PT(11.5, 18.5)];
        [sp addLineToPoint:PT(7, 14.5)]; [sp addLineToPoint:PT(3, 14.5)]; [sp closePath]; [sp fill]; [sp stroke];
        UIBezierPath *w = [UIBezierPath bezierPath]; w.lineWidth = 1.9 * u; w.lineCapStyle = kCGLineCapRound;
        if ([name isEqualToString:@"speaker.slash"]) {
            [w moveToPoint:PT(15, 9)]; [w addLineToPoint:PT(21, 15)]; [w moveToPoint:PT(21, 9)]; [w addLineToPoint:PT(15, 15)]; [w stroke];
        } else {
            if (![name isEqualToString:@"speaker.0"]) { [w moveToPoint:PT(14.8, 9.2)]; [w addCurveToPoint:PT(14.8, 14.8) controlPoint1:PT(16.9, 10.6) controlPoint2:PT(16.9, 13.4)]; }
            if ([name isEqualToString:@"speaker.2"]) { [w moveToPoint:PT(17.6, 6.4)]; [w addCurveToPoint:PT(17.6, 17.6) controlPoint1:PT(21.6, 9.4) controlPoint2:PT(21.6, 14.6)]; }
            [w stroke];
        }
    }
#undef PT
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext(); UIGraphicsEndImageContext();
    return img;
}

#pragma mark - Pulsante

@implementation CtlTabs { NSMutableArray<UILabel *> *_labels; UIView *_sel, *_line; }
- (instancetype)initWithFrame:(CGRect)f titles:(NSArray<NSString *> *)titles {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = CTL_CARD; self.layer.cornerRadius = 12; self.layer.borderWidth = 1; self.layer.borderColor = CTL_LINE.CGColor; self.clipsToBounds = YES;
        _sel = [[UIView alloc] init]; _sel.backgroundColor = CTL_CARD2; _sel.userInteractionEnabled = NO; [self addSubview:_sel];
        if (CtlLight) {      // tema chiaro: come UISegmentedControl, binario grigio tenue e pastiglia bianca con un'ombra sottilissima
            self.backgroundColor = CTL_CARD2; self.layer.borderWidth = 0; self.clipsToBounds = NO;
            _sel.backgroundColor = CTL_CARD; _sel.layer.cornerRadius = 9;
            _sel.layer.shadowColor = CTL_CARD_SHADOW.CGColor; _sel.layer.shadowOpacity = 0.14; _sel.layer.shadowRadius = 2.5; _sel.layer.shadowOffset = CGSizeMake(0, 1);
        }
        _line = [[UIView alloc] init]; _line.backgroundColor = CTL_TINT; _line.userInteractionEnabled = NO; [self addSubview:_line];
        _labels = [NSMutableArray array];
        CGFloat w = f.size.width / titles.count;
        for (NSUInteger i = 0; i < titles.count; i++) {
            if (i) { UIView *d = [[UIView alloc] initWithFrame:CGRectMake(floor(i * w), 10, 1, f.size.height - 20)]; d.backgroundColor = CTL_HAIR(0.10); d.userInteractionEnabled = NO; d.hidden = CtlLight; [self addSubview:d]; }
            UILabel *l = CtlLabel(CGRectMake(i * w + 3, 0, w - 6, f.size.height - 2), titles[i], 13, YES, CTL_INK2);
            l.textAlignment = NSTextAlignmentCenter; l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.85; l.userInteractionEnabled = NO;
            [self addSubview:l]; [_labels addObject:l];
        }
        _selectedSegmentIndex = -1; self.selectedSegmentIndex = 0;
    }
    return self;
}
- (void)setSelectedSegmentIndex:(NSInteger)i {
    _selectedSegmentIndex = i;
    CGFloat w = self.bounds.size.width / MAX(1, _labels.count), h = self.bounds.size.height;
    _sel.frame = CGRectMake(i * w, 0, w, h); _line.frame = CGRectMake(i * w, h - 3, w, 3);
    if (CtlLight) { _sel.frame = CGRectInset(_sel.frame, 3, 3); _sel.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_sel.bounds cornerRadius:9].CGPath; _line.hidden = YES; }
    for (NSUInteger k = 0; k < _labels.count; k++) _labels[k].textColor = (NSInteger)k == i ? CTL_INK : CTL_INK2;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    [super touchesEnded:touches withEvent:e];
    CGPoint p = [[touches anyObject] locationInView:self];
    if (!CGRectContainsPoint(self.bounds, p) || !_labels.count) return;
    NSInteger i = MIN((NSInteger)_labels.count - 1, (NSInteger)(p.x / (self.bounds.size.width / _labels.count)));
    if (i == _selectedSegmentIndex) return;
    self.selectedSegmentIndex = i;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}
@end

// 05/12: il bordo di un CALayer si disegna SOPRA i sottolivelli: sui tasti con la linguetta a cavallo del bordo superiore
// (IN ARRIVO, SUBITO, IN ATTESA, ✓) la linea passava sopra il testo della linguetta. Il bordo del tasto ora è un anello sotto
// ai sottolivelli (titolo e linguette coprono la linea); chi scrive layer.borderWidth / borderColor non cambia. Niente getter
// riscritti: Core Animation legge il bordo dai getter e lo ridisegnerebbe sopra (letti danno 0 / nil: nessuno li legge).
@interface CtlRingLayer : CALayer
@end
@implementation CtlRingLayer { CALayer *_ring; CGFloat _rw; }
- (CALayer *)ring {
    if (!_ring) {
        _ring = [CALayer layer];
        NSNull *n = [NSNull null];
        _ring.actions = @{@"borderColor": n, @"borderWidth": n, @"bounds": n, @"position": n, @"cornerRadius": n, @"hidden": n};
    }
    return _ring;
}
- (void)setBorderWidth:(CGFloat)w { _rw = w; [super setBorderWidth:0]; [self ring].borderWidth = w; [self setNeedsLayout]; }
- (void)setBorderColor:(CGColorRef)c { [self ring].borderColor = c; }
- (void)setCornerRadius:(CGFloat)r { [super setCornerRadius:r]; [self ring].cornerRadius = r; }
- (void)layoutSublayers {
    [super layoutSublayers];
    CALayer *r = [self ring];
    if (r.superlayer != self || self.sublayers.firstObject != r) [self insertSublayer:r atIndex:0];
    r.frame = self.bounds; r.cornerRadius = self.cornerRadius; r.hidden = _rw <= 0;
}
@end

@implementation CtlButton { CtlButtonStyle _style; UIColor *_color; UIFont *_base, *_applied; NSString *_icon; BOOL _iconAbove, _styled; UIImageView *_iconView; UIColor *_iconInk;
    UILabel *_fbL, *_tagL; UIImageView *_tagIcon; NSString *_tagKey; NSInteger _fbSeq; UIImageView *_thumbView; CGFloat _thumbH; }

+ (Class)layerClass { return [CtlRingLayer class]; }
+ (instancetype)buttonWithTitle:(NSString *)title style:(CtlButtonStyle)style color:(UIColor *)color frame:(CGRect)frame target:(id)target action:(SEL)action {
    CtlButton *b = [CtlButton buttonWithType:UIButtonTypeCustom];
    b.frame = frame;
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(16)];
    b.maxLines = 2; b.minFont = 13; b.titleLabel.textAlignment = NSTextAlignmentCenter; b.titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
    b.layer.cornerRadius = 10;
    [b setStyle:style color:color];
    if (target && action) [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [b addTarget:b action:@selector(fire) forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (void)fire { if (self.onTap) self.onTap(); }
// su un fondo pieno chiaro (verde, giallo, arancione, ambra) il testo è scuro; sui pieni scuri (blu, rosso) resta bianco
- (BOOL)paintsFilled { return _style == CtlButtonFilled || (_style == CtlButtonChosen && !CtlLight); }
- (UIColor *)fillColor {      // pieno davvero dipinto: nel chiaro l'IN ATTESA è l'ambra di sistema, nello scuro i pieni sotto il bianco sono scuriti
    UIColor *c = _color ?: CTL_TINT;
    if (CtlLight) return [c isEqual:CTL_YELLOW] ? CTL_YELLOW_FILL : c;
    return CtlFillForWhite(c);
}
- (UIColor *)inkColor {
    if ([self paintsFilled]) return CtlLuma([self fillColor]) > 0.4 ? CTL_ON_LIGHT : CTL_ON_DARK;
    if (_style == CtlButtonTinted || _style == CtlButtonChosen) return CtlReadable(_color, CtlLight ? CtlWash(_color, _style == CtlButtonChosen ? 0.13 : 0.12) : CtlOver(_color, 0.18, CTL_CARD2), 4.6);      // scuro: fondo peggiore (tinta sulle superfici in rilievo)
    return CTL_INK;
}
// scelta nel tema chiaro: il colore del testo è sempre quello della scelta (chi chiama può aver chiesto il testo scuro dei pieni)
- (void)setTitleColor:(UIColor *)c forState:(UIControlState)s { if (CtlLight && _style == CtlButtonChosen && s == UIControlStateNormal) c = [self inkColor]; [super setTitleColor:c forState:s]; }
- (void)setStyle:(CtlButtonStyle)style color:(UIColor *)color {
    UIColor *c = color ?: CTL_TINT;
    if (_styled && style == _style && [c isEqual:_color]) return;       // chiamato a ogni aggiornamento: niente lavoro se non cambia nulla
    _styled = YES;
    _style = style; _color = c;
    switch (style) {
        case CtlButtonFilled: self.backgroundColor = [self fillColor]; break;
        case CtlButtonChosen: self.backgroundColor = CtlLight ? CtlWash(_color, 0.13) : [self fillColor]; break;
        case CtlButtonTinted: self.backgroundColor = CtlLight ? CtlWash(_color, 0.12) : [_color colorWithAlphaComponent:0.18]; break;
        case CtlButtonQuiet:  self.backgroundColor = CTL_CARD2; break;
    }
    // superfici con un bordo di 1 punto a bassa opacità (rilievo sobrio, niente ombre)
    self.layer.borderWidth = 1;
    // tema chiaro: niente bordi sui tasti (fondo pieno grigio, tinto o pieno), solo la scelta ha il filo del suo colore
    if (CtlLight) { self.layer.borderWidth = style == CtlButtonChosen ? 1.5 : 0; self.layer.borderColor = (style == CtlButtonChosen ? [c colorWithAlphaComponent:0.7] : [UIColor clearColor]).CGColor; }
    else self.layer.borderColor = ([self paintsFilled] ? [UIColor clearColor] : (style == CtlButtonTinted ? [c colorWithAlphaComponent:0.35] : CTL_HAIR(0.08))).CGColor;
    [self setTitleColor:[self inkColor] forState:UIControlStateNormal];
    [self setTitleColor:CTL_INK3 forState:UIControlStateDisabled];
    if (_icon) [self setIcon:_icon above:_iconAbove];       // l'icona segue il colore del testo
}
- (void)setIcon:(NSString *)name above:(BOOL)above {
    UIColor *ink = [self inkColor];
    if (_iconView && [name isEqualToString:_icon] && above == _iconAbove && [ink isEqual:_iconInk]) return;
    _iconInk = ink;
    _icon = [name copy]; _iconAbove = above;
    if (!_iconView) { _iconView = [[UIImageView alloc] init]; _iconView.userInteractionEnabled = NO; [self addSubview:_iconView]; }
    _iconView.image = name ? CtlIcon(name, above ? 24 : 20, [self inkColor]) : nil;
    _iconView.hidden = name == nil;
    [self setNeedsLayout];
}
- (void)setTitle:(NSString *)t forState:(UIControlState)s { [super setTitle:t forState:s]; _applied = nil; [self setNeedsLayout]; }

// Il testo deve stare nel pulsante SENZA puntini e SENZA parole spezzate o lettere orfane:
// si riduce il carattere finché ogni riga (o ogni parola, se va a capo) entra nello spazio disponibile.
- (void)layoutSubviews {
    [super layoutSubviews];
    UILabel *l = self.titleLabel; NSString *t = [self titleForState:UIControlStateNormal] ?: @"";
    if (!_applied || ![l.font isEqual:_applied]) _base = l.font;            // carattere scelto da chi ha creato il pulsante
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    BOOL icon = _icon != nil;
    CGFloat isz = _iconAbove ? 24 : 20;
    CGRect area = CGRectInset(self.bounds, 8, 4);
    if (_padLeft > 0) { area.origin.x += _padLeft; area.size.width -= _padLeft; }
    if (icon && _iconAbove) area = CGRectMake(6, 6 + isz + 2, W - 12, H - 12 - isz - 2);
    else if (icon) area = CGRectMake(10 + isz + 6, 4, W - 10 - isz - 6 - 8, H - 8);
    if (_thumbH > 0 && !icon) { area = CGRectMake(6, 5 + _thumbH + 1, W - 12, H - 9 - _thumbH - 1); _thumbView.frame = CGRectMake(5, 5, W - 10, _thumbH); }
    // con un'etichetta visibile in alto a sinistra (SUBITO, IN ATTESA) il testo scende sotto di lei
    // (05/12) le etichette SUBITO / IN ATTESA / IN ARRIVO stanno a cavallo del bordo superiore: il testo non si sposta e non rimpicciolisce
    NSInteger maxLines = (icon && _iconAbove) ? 1 : MAX(1, self.maxLines);     // (UIButton su iOS 9 riporta a 1 il numberOfLines dell'etichetta: si tiene qui)
    l.numberOfLines = maxLines; l.lineBreakMode = NSLineBreakByWordWrapping;
    NSArray<NSString *> *explicit = [t componentsSeparatedByString:@"\n"];
    UIFont *f = _base; CGFloat size = _base.pointSize;
    CGFloat minF = self.minFont > 0 ? CtlFS(self.minFont) : 8.5;
    for (; size >= minF; size -= 0.5) {
        f = [_base fontWithSize:size];
        NSDictionary *at = @{NSFontAttributeName: f};
        BOOL ok = YES;
        if (explicit.count > 1 || maxLines == 1) {           // righe decise da chi scrive: ognuna deve stare su una riga
            for (NSString *line in explicit) if (ceil([line sizeWithAttributes:at].width) > area.size.width) ok = NO;
            if (explicit.count * f.lineHeight > area.size.height + 1) ok = NO;
        } else {                                              // a capo libero: nessuna parola più larga del pulsante, al massimo maxLines righe
            for (NSString *w in [t componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]) if (ceil([w sizeWithAttributes:at].width) > area.size.width) ok = NO;
            CGRect r = [t boundingRectWithSize:CGSizeMake(area.size.width, 1000) options:NSStringDrawingUsesLineFragmentOrigin attributes:at context:nil];
            if (lround(r.size.height / f.lineHeight) > maxLines || ceil(r.size.height) > area.size.height) ok = NO;
        }
        if (ok || size - 0.5 < minF) break;
    }
    if (CtlFitLog) SFLog(@"FIT «%@» base %.1f -> %.1f area %.0fx%.0f maxLines %ld", t, _base.pointSize, size, area.size.width, area.size.height, (long)maxLines);
    if (![l.font isEqual:f]) l.font = f;
    _applied = f;
    l.frame = area;
    if (icon) {
        CGSize ts = [t boundingRectWithSize:CGSizeMake(area.size.width, 1000) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName: f} context:nil].size;
        if (_iconAbove) {
            CGFloat total = isz + 3 + ceil(ts.height), y0 = floor((H - total) / 2);
            _iconView.frame = CGRectMake(floor((W - isz) / 2), y0, isz, isz);
            l.frame = CGRectMake(6, y0 + isz + 3, W - 12, ceil(ts.height));
        } else {
            CGFloat total = isz + 6 + ceil(ts.width), x0 = MAX(8, floor((W - total) / 2));
            _iconView.frame = CGRectMake(x0, floor((H - isz) / 2), isz, isz);
            l.frame = CGRectMake(x0 + isz + 6, 4, MIN(area.size.width, ceil(ts.width) + 2), H - 8);
        }
    }
    [self layoutMarks];
}
// pillole sul tasto: etichetta fissa in alto a sinistra, esito in alto a destra
- (void)layoutMarks {
    CGFloat W = self.bounds.size.width;
    if (_fbL) { _fbL.frame = CGRectMake(W - _fbL.frame.size.width - 10, -8, _fbL.frame.size.width, 16); [self bringSubviewToFront:_fbL]; }
    if (_tagL) {
        CGFloat iw = (_tagIcon && !_tagIcon.hidden) ? 14 : 0;
        if (_tagIcon) { _tagIcon.frame = CGRectMake(6, 5, 12, 12); [self bringSubviewToFront:_tagIcon]; }
        _tagL.frame = CGRectMake(10 + iw, -8, _tagL.frame.size.width, 16);      // linguetta a cavallo del bordo superiore [self bringSubviewToFront:_tagL];
    }
}
- (void)setTag:(NSString *)text fill:(UIColor *)fill icon:(NSString *)icon {
    NSString *key = [NSString stringWithFormat:@"%@|%@|%@|%ld", text ?: @"", fill ?: @"", icon ?: @"", (long)_style];
    if ([key isEqualToString:_tagKey]) return;
    _tagKey = key;
    [_tagL removeFromSuperview]; _tagL = nil; [_tagIcon removeFromSuperview]; _tagIcon = nil;
    if (icon) { _tagIcon = [[UIImageView alloc] initWithFrame:CGRectMake(6, 5, 12, 12)]; _tagIcon.image = CtlIcon(icon, 12, [self paintsFilled] ? [self inkColor] : (fill ?: CTL_INK2)); _tagIcon.userInteractionEnabled = NO; [self addSubview:_tagIcon]; }
    if (text) { _tagL = CtlPill(text, fill ?: CTL_RED); [self addSubview:_tagL]; }
    else if (icon) { _tagL = [[UILabel alloc] initWithFrame:CGRectZero]; _tagL.hidden = YES; [self addSubview:_tagL]; }
    _applied = nil; [self setNeedsLayout];
}
- (UIImageView *)setThumb:(UIImage *)img height:(CGFloat)h {
    if (!img) { _thumbView.hidden = YES; _thumbH = 0; [self setNeedsLayout]; return nil; }
    if (!_thumbView) { _thumbView = [[UIImageView alloc] init]; _thumbView.userInteractionEnabled = NO; [self addSubview:_thumbView]; }
    _thumbView.image = img; _thumbView.hidden = NO; _thumbH = h; _applied = nil; [self setNeedsLayout];
    return _thumbView;
}
- (void)showFb:(NSString *)t fill:(UIColor *)fill {
    [_fbL removeFromSuperview]; _fbL = nil;
    if (!t || !fill) return;
    _fbL = CtlPill(t, fill); [self addSubview:_fbL]; [self layoutMarks];
}
- (void)fbSending { _fbSeq++; [self showFb:@"…" fill:CTL_TINT]; }
- (void)fbDone:(BOOL)ok {
    NSInteger seq = ++_fbSeq;
    if (ok) {
        [self showFb:@"✓" fill:CTL_GREEN];
        __weak CtlButton *me = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ CtlButton *b = me; if (b && b->_fbSeq == seq) [b showFb:nil fill:nil]; });
    } else [self showFb:@"✕" fill:CTL_RED];
}
- (void)fbClear { _fbSeq++; [self showFb:nil fill:nil]; }
- (void)setHighlighted:(BOOL)h {
    BOOL was = self.highlighted;
    [super setHighlighted:h];
    if (h == was) return;
    if (h && [_fbL.text isEqualToString:@"✕"]) [self fbClear];      // un ✕ rimasto si toglie al tocco nuovo
    [UIView animateWithDuration:h ? 0.05 : 0.12 animations:^{ self.alpha = h ? 0.6 : (self.enabled ? 1 : 0.45); self.transform = h ? CGAffineTransformMakeScale(0.97, 0.97) : CGAffineTransformIdentity; }];
    // con un tocco rapidissimo l'animazione «premuto» poteva finire DOPO quella di rilascio: a rilascio avvenuto si fissa lo stato finale
    if (!h) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (!self.highlighted) { self.alpha = self.enabled ? 1 : 0.45; self.transform = CGAffineTransformIdentity; } });
}
- (void)setEnabled:(BOOL)e { [super setEnabled:e]; self.alpha = e ? 1 : 0.45; }
@end

@implementation CtlParamRow {
    UILabel *_title, *_valueLabel, *_unit, *_note;
    UISlider *_slider; CtlButton *_minus, *_plus;
    double _min, _max, _step; NSInteger _dec; UIColor *_color;
    NSTimer *_repeat; double _repeatDir; int _holdTicks;
}

- (instancetype)initWithFrame:(CGRect)f title:(NSString *)title unit:(NSString *)unit color:(UIColor *)color
                          min:(double)min max:(double)max step:(double)step decimals:(NSInteger)decimals {
    if ((self = [super initWithFrame:f])) {
        _min = min; _max = max; _step = step; _dec = decimals; _color = color;
        CGFloat W = f.size.width;
        _title = CtlLabel(CGRectMake(0, 0, W - 190, 24), title, 17, YES, CTL_INK); [self addSubview:_title];
        _note = CtlLabel(CGRectMake(0, 24, W - 190, 18), @"", 13, NO, CTL_INK3); [self addSubview:_note];
        _valueLabel = CtlLabel(CGRectMake(W - 250, 0, 180, 50), @"--", 46, YES, color);
        _valueLabel.font = CtlDigits(46, YES); _valueLabel.textAlignment = NSTextAlignmentRight;
        _valueLabel.adjustsFontSizeToFitWidth = YES; _valueLabel.minimumScaleFactor = 0.6;
        [self addSubview:_valueLabel];
        _unit = CtlLabel(CGRectMake(W - 64, 25, 64, 20), unit, 13, NO, CTL_INK2); [self addSubview:_unit];      // 05/12: y 25 = sulla linea di base del valore
        // − / + 60×52 (comandi della regia, anche con i guanti); il cursore sta fra i due con 12 pt di margine
        _minus = [CtlButton buttonWithTitle:@"−" style:CtlButtonQuiet color:nil frame:CGRectMake(0, 54, 60, 52) target:nil action:NULL];
        _plus  = [CtlButton buttonWithTitle:@"+" style:CtlButtonQuiet color:nil frame:CGRectMake(W - 60, 54, 60, 52) target:nil action:NULL];
        for (CtlButton *b in @[_minus, _plus]) {
            b.titleLabel.font = [UIFont systemFontOfSize:CtlFS(28)];
            [b addTarget:self action:@selector(stepDown:) forControlEvents:UIControlEventTouchDown];
            [b addTarget:self action:@selector(stepUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
            [self addSubview:b];
        }
        _slider = [[UISlider alloc] initWithFrame:CGRectMake(72, 62, W - 144, 36)];
        _slider.minimumValue = (float)min; _slider.maximumValue = (float)max;
        _slider.minimumTrackTintColor = color; _slider.maximumTrackTintColor = CTL_TRACK;
        [_slider addTarget:self action:@selector(slid) forControlEvents:UIControlEventValueChanged];
        [_slider addTarget:self action:@selector(slideEnd) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [self addSubview:_slider];
        _value = min;
    }
    return self;
}

- (void)setAccessibilityIdentifier:(NSString *)i {
    [super setAccessibilityIdentifier:i];
    _minus.accessibilityIdentifier = [i stringByAppendingString:@".meno"]; _plus.accessibilityIdentifier = [i stringByAppendingString:@".piu"];
}

- (double)snap:(double)v { v = round(v / _step) * _step; return MAX(_min, MIN(_max, v)); }
- (void)render:(BOOL)pending {
    _valueLabel.text = _dec > 0 ? [[NSString stringWithFormat:@"%.*f", (int)_dec, _value] stringByReplacingOccurrencesOfString:@"." withString:@","]
                                : [NSString stringWithFormat:@"%ld", (long)lround(_value)];
    _valueLabel.textColor = pending ? CTL_YELLOW : _color;
}
- (void)showValue:(double)v pending:(BOOL)pending {
    if (_dragging || _repeat) return;
    _value = [self snap:v]; _slider.value = (float)_value; [self render:pending];
}
- (void)setNote:(NSString *)note { _note.text = note ?: @""; }
- (void)setTitle:(NSString *)title { if (![_title.text isEqualToString:title]) _title.text = title; }

- (void)slid { _dragging = YES; _value = [self snap:_slider.value]; [self render:YES]; if (self.onChange) self.onChange(_value, NO); }
- (void)slideEnd { _value = [self snap:_slider.value]; _slider.value = (float)_value; _dragging = NO; [self render:YES]; if (self.onChange) self.onChange(_value, YES); }

// − / +: un tocco = un passo; tenendo premuto i passi si ripetono (dopo mezzo secondo, poi più in fretta);
// al rilascio il valore diventa definitivo
- (void)stepDown:(UIButton *)b {
    _repeatDir = b == _minus ? -1 : 1; _holdTicks = 0;
    [self bump:1];
    [_repeat invalidate];
    _repeat = [NSTimer scheduledTimerWithTimeInterval:0.12 target:self selector:@selector(repeatTick) userInfo:nil repeats:YES];
}
- (void)repeatTick {
    _holdTicks++;
    if (_holdTicks > 4) [self bump:_holdTicks > 20 ? 5 : 1];
}
- (void)bump:(int)steps {
    _value = [self snap:_value + _repeatDir * _step * steps]; _slider.value = (float)_value; [self render:YES];
    if (self.onChange) self.onChange(_value, NO);
}
- (void)stepUp:(UIButton *)b {
    if (!_repeat) return;
    [_repeat invalidate]; _repeat = nil;
    [self render:YES];
    if (self.onChange) self.onChange(_value, YES);
}
// riga ricostruita mentre il dito tiene premuto: ferma la ripetizione e rende definitivo il valore
- (void)willMoveToWindow:(UIWindow *)w { if (!w && _repeat) [self stepUp:nil]; }
- (void)debugSet:(double)v { _value = [self snap:v]; _slider.value = (float)_value; [self render:YES]; if (self.onChange) self.onChange(_value, YES); }
@end
