// Genera icone e launch image di SimulaFranz_Monitor con AppKit/Core Graphics (macOS).
// Uso: scripts/make-assets.sh  (compila ed esegue questo file, output in assets/)
#import <AppKit/AppKit.h>

static NSColor *RGB(int r, int g, int b, CGFloat a) { return [NSColor colorWithSRGBRed:r/255.0 green:g/255.0 blue:b/255.0 alpha:a]; }

static void SavePNG(NSBitmapImageRep *rep, NSString *path) {
    NSData *d = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    [d writeToFile:path atomically:YES];
    printf("  %s (%ldx%ld)\n", path.lastPathComponent.UTF8String, (long)rep.pixelsWide, (long)rep.pixelsHigh);
}

static NSBitmapImageRep *Canvas(NSInteger w, NSInteger h) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    rep.size = NSMakeSize(w, h);
    return rep;
}

// Complesso PQRST armonico: somma di gaussiane (P, Q, R, S, T) campionata finemente -> curva continua e morbida
static CGFloat PQRST(CGFloat x) {   // x in 0..1 dentro il battito, risultato circa -0.4..1
    #define G(mu, sg, a) ((a) * exp(-0.5 * pow((x - (mu)) / (sg), 2)))
    return G(.18, .028, .13) + G(.345, .010, -.13) + G(.38, .012, 1.0) + G(.415, .011, -.30) + G(.62, .055, .30);
    #undef G
}
static NSBezierPath *ECGPath(NSRect r, int beats) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    int n = 900 * beats;
    for (int i = 0; i <= n; i++) {
        CGFloat x = (CGFloat)i / n, ph = fmod(x * beats, 1.0);
        NSPoint q = NSMakePoint(r.origin.x + x * r.size.width, NSMidY(r) + PQRST(ph) * r.size.height / 2);
        if (i == 0) [p moveToPoint:q]; else [p lineToPoint:q];
    }
    p.lineJoinStyle = NSLineJoinStyleRound; p.lineCapStyle = NSLineCapStyleRound;
    return p;
}

static NSBezierPath *PlethPath(NSRect r, int beats) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    int n = 200;
    for (int i = 0; i <= n; i++) {
        CGFloat x = (CGFloat)i / n, ph = fmod(x * beats, 1.0);
        CGFloat y = ph < .25 ? sin(ph / .25 * M_PI / 2) : exp(-(ph - .25) / .30) * (1 + .12 * exp(-pow((ph - .45) / .05, 2)));
        NSPoint q = NSMakePoint(r.origin.x + x * r.size.width, r.origin.y + y * r.size.height);
        if (i == 0) [p moveToPoint:q]; else [p lineToPoint:q];
    }
    p.lineJoinStyle = NSLineJoinStyleRound; p.lineCapStyle = NSLineCapStyleRound;
    return p;
}

static void Glow(NSBezierPath *p, NSColor *c, CGFloat width, CGFloat blur) {
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [NSShadow new]; sh.shadowColor = [c colorWithAlphaComponent:.9]; sh.shadowBlurRadius = blur; sh.shadowOffset = NSZeroSize;
    [sh set];
    [c setStroke]; p.lineWidth = width; [p stroke];
    [NSGraphicsContext restoreGraphicsState];
    [[NSColor colorWithWhite:1 alpha:.35] setStroke]; p.lineWidth = MAX(1, width * .28); [p stroke];   // anima chiara della traccia
}

static void Grid(NSRect r, CGFloat step, NSColor *c) {
    [c setStroke];
    NSBezierPath *g = [NSBezierPath bezierPath]; g.lineWidth = 1;
    for (CGFloat x = r.origin.x; x <= NSMaxX(r); x += step) { [g moveToPoint:NSMakePoint(x, r.origin.y)]; [g lineToPoint:NSMakePoint(x, NSMaxY(r))]; }
    for (CGFloat y = r.origin.y; y <= NSMaxY(r); y += step) { [g moveToPoint:NSMakePoint(r.origin.x, y)]; [g lineToPoint:NSMakePoint(NSMaxX(r), y)]; }
    [g stroke];
}

static void Icon(NSInteger S, NSString *path) {
    NSBitmapImageRep *rep = Canvas(S, S);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    NSRect R = NSMakeRect(0, 0, S, S);
    NSGradient *bg = [[NSGradient alloc] initWithColors:@[RGB(22, 58, 82, 1), RGB(8, 20, 32, 1), RGB(3, 7, 12, 1)]];
    [bg drawInRect:R relativeCenterPosition:NSMakePoint(0, .35)];
    if (S >= 58) Grid(R, S / 8.0, RGB(40, 90, 120, .22));
    // traccia ECG (2 battiti) e pletismografia
    Glow(ECGPath(NSMakeRect(-S * .02, S * .36, S * 1.04, S * .50), 2), RGB(60, 255, 110, 1), S * .052, S * .07);
    if (S >= 40) Glow(PlethPath(NSMakeRect(-S * .02, S * .10, S * 1.04, S * .15), 2), RGB(60, 220, 255, 1), S * .030, S * .04);
    [NSGraphicsContext restoreGraphicsState];
    SavePNG(rep, path);
}

static void Launch(NSInteger W, NSInteger H, NSString *path) {
    // NO_LAUNCH_OVERWRITE 05/12: rigenerata fuori dalla sessione grafica esce nera; le launch image buone sono nel repo, non sovrascriverle
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) return;
    CGFloat k = W / 1024.0;
    NSBitmapImageRep *rep = Canvas(W, H);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    NSRect R = NSMakeRect(0, 0, W, H);
    NSGradient *bg = [[NSGradient alloc] initWithColors:@[RGB(14, 34, 50, 1), RGB(4, 10, 16, 1), RGB(0, 0, 0, 1)]];
    [bg drawInRect:R relativeCenterPosition:NSMakePoint(0, .15)];
    Grid(R, 32 * k, RGB(40, 90, 120, .10));

    // traccia ECG che attraversa lo schermo
    Glow(ECGPath(NSMakeRect(-20 * k, H * .50, W + 40 * k, 190 * k), 4), RGB(60, 255, 110, 1), 4.5 * k, 14 * k);

    // titolo
    NSShadow *ts = [NSShadow new]; ts.shadowColor = [NSColor colorWithWhite:0 alpha:.8]; ts.shadowBlurRadius = 10 * k; ts.shadowOffset = NSZeroSize;
    NSMutableAttributedString *title = [[NSMutableAttributedString alloc] initWithString:@"SimulaFranz"
        attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:66 * k weight:NSFontWeightLight], NSForegroundColorAttributeName: [NSColor whiteColor], NSShadowAttributeName: ts}];
    [title appendAttributedString:[[NSAttributedString alloc] initWithString:@"_Monitor"
        attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:66 * k weight:NSFontWeightSemibold], NSForegroundColorAttributeName: RGB(60, 255, 110, 1), NSShadowAttributeName: ts}]];
    NSSize ts1 = title.size;
    [title drawAtPoint:NSMakePoint((W - ts1.width) / 2, H * .25)];

    NSDictionary *sub = @{NSFontAttributeName: [NSFont systemFontOfSize:19 * k weight:NSFontWeightRegular], NSForegroundColorAttributeName: RGB(150, 170, 185, 1)};
    NSString *s1 = @"Monitor multiparametrico per la simulazione sanitaria";
    NSSize ss = [s1 sizeWithAttributes:sub];
    [s1 drawAtPoint:NSMakePoint((W - ss.width) / 2, H * .25 - 34 * k) withAttributes:sub];

    NSDictionary *warn = @{NSFontAttributeName: [NSFont systemFontOfSize:14 * k weight:NSFontWeightBold], NSForegroundColorAttributeName: RGB(255, 158, 26, 1),
                           NSKernAttributeName: @(1.5 * k)};
    NSString *s2 = @"SIMULAZIONE — NON PER USO CLINICO";
    NSSize ws = [s2 sizeWithAttributes:warn];
    [s2 drawAtPoint:NSMakePoint((W - ws.width) / 2, 34 * k) withAttributes:warn];
    [NSGraphicsContext restoreGraphicsState];
    SavePNG(rep, path);
}


// Icona 05/12 (stesso stile della nuova icona del controller, richiesta utente): fondo blu notte con alone, schermo di vetro
// con bordo a gradiente, ECG verde luminoso e pletismografia azzurra, cuoricino rosso che pulsa in alto a destra.
static NSColor *CC(double r, double g, double b, double a) { return [NSColor colorWithCalibratedRed:r green:g blue:b alpha:a]; }
static void IconNew(NSInteger S, NSString *path) {
    NSBitmapImageRep *rep = Canvas(S, S);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    CGContextRef cg = [[NSGraphicsContext currentContext] CGContext]; CGFloat k = S / 1024.0;
    [[[NSGradient alloc] initWithStartingColor:CC(.07, .10, .22, 1) endingColor:CC(.02, .16, .20, 1)] drawInRect:NSMakeRect(0, 0, S, S) angle:-45];
    [[[NSGradient alloc] initWithStartingColor:CC(.20, .85, .80, .28) endingColor:CC(.20, .85, .80, 0)]
        drawFromCenter:NSMakePoint(512 * k, 500 * k) radius:0 toCenter:NSMakePoint(512 * k, 500 * k) radius:480 * k options:0];
    // schermo: vetro scuro con bordo a gradiente verde → azzurro
    NSRect scr = NSMakeRect(150 * k, 230 * k, 724 * k, 564 * k); CGFloat rr = 96 * k, bw = 30 * k;
    NSBezierPath *body = [NSBezierPath bezierPathWithRoundedRect:scr xRadius:rr yRadius:rr];
    CGContextSaveGState(cg);
    CGContextSetShadowWithColor(cg, CGSizeMake(0, -14 * k), 50 * k, CC(0, 0, 0, .5).CGColor);
    [CC(.03, .06, .09, .92) setFill]; [body fill];
    CGContextRestoreGState(cg);
    NSBezierPath *rim = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(scr, bw / 2, bw / 2) xRadius:rr - bw / 2 yRadius:rr - bw / 2];
    CGContextSaveGState(cg);
    CGContextAddPath(cg, rim.CGPath); CGContextSetLineWidth(cg, bw); CGContextReplacePathWithStrokedPath(cg); CGContextClip(cg);
    [[[NSGradient alloc] initWithColors:@[CC(.20, .95, .45, 1), CC(.15, .85, .95, 1), CC(.40, .55, 1, 1)]] drawInRect:NSMakeRect(0, 0, S, S) angle:30];
    CGContextRestoreGState(cg);
    // piedino del monitor
    NSBezierPath *st = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(422 * k, 150 * k, 180 * k, 44 * k) xRadius:22 * k yRadius:22 * k];
    [CC(1, 1, 1, .16) setFill]; [st fill];
    // ECG (verde) e pletismografia (azzurra)
    void (^trace)(NSPoint *, int, CGFloat, NSColor *, NSColor *) = ^(NSPoint *pts, int n, CGFloat lw, NSColor *line, NSColor *glow) {
        NSBezierPath *b = [NSBezierPath bezierPath];
        for (int i = 0; i < n; i++) { NSPoint q = NSMakePoint(pts[i].x * k, pts[i].y * k); if (i == 0) [b moveToPoint:q]; else [b lineToPoint:q]; }
        b.lineWidth = lw * k; b.lineCapStyle = NSLineCapStyleRound; b.lineJoinStyle = NSLineJoinStyleRound;
        CGContextSaveGState(cg); CGContextSetShadowWithColor(cg, CGSizeZero, 40 * k, glow.CGColor); [line setStroke]; [b stroke]; CGContextRestoreGState(cg);
    };
    NSPoint ecg[] = {{232, 560}, {330, 560}, {362, 592}, {392, 560}, {430, 560}, {458, 520}, {500, 720}, {542, 450}, {572, 560}, {640, 560}, {686, 610}, {730, 560}, {792, 560}};
    trace(ecg, 13, 30, CC(.85, 1, .90, 1), CC(.25, 1, .55, .95));
    NSPoint pl[140]; for (int i = 0; i < 140; i++) {          // pletismografia: due onde morbide
        double x = 232 + i * (560.0 / 139), ph = fmod((x - 232) / 280.0, 1.0);
        double y = ph < .30 ? sin(ph / .30 * M_PI_2) : (ph < .45 ? 1 - (ph - .30) / .15 * .45 + .12 * sin((ph - .30) / .15 * M_PI) : .55 * (1 - (ph - .45) / .55));
        pl[i] = NSMakePoint(x, 330 + 95 * y);
    }
    NSBezierPath *pp = [NSBezierPath bezierPath];
    for (int i = 0; i < 140; i++) { NSPoint q = NSMakePoint(pl[i].x * k, pl[i].y * k); if (i == 0) [pp moveToPoint:q]; else [pp lineToPoint:q]; }
    pp.lineWidth = 22 * k; pp.lineCapStyle = NSLineCapStyleRound; pp.lineJoinStyle = NSLineJoinStyleRound;
    CGContextSaveGState(cg); CGContextSetShadowWithColor(cg, CGSizeZero, 36 * k, CC(.15, .85, 1, .9).CGColor); [CC(.35, .9, 1, 1) setStroke]; [pp stroke]; CGContextRestoreGState(cg);
    // cuoricino rosso in alto a destra
    CGFloat hx = 770 * k, hy = 690 * k, hs = 30 * k;
    NSBezierPath *h = [NSBezierPath bezierPath];
    [h moveToPoint:NSMakePoint(hx, hy - 1.6 * hs)];
    [h curveToPoint:NSMakePoint(hx - 1.6 * hs, hy + .3 * hs) controlPoint1:NSMakePoint(hx - .6 * hs, hy - .9 * hs) controlPoint2:NSMakePoint(hx - 1.6 * hs, hy - .5 * hs)];
    [h curveToPoint:NSMakePoint(hx, hy + .5 * hs) controlPoint1:NSMakePoint(hx - 1.6 * hs, hy + 1.3 * hs) controlPoint2:NSMakePoint(hx - .4 * hs, hy + 1.4 * hs)];
    [h curveToPoint:NSMakePoint(hx + 1.6 * hs, hy + .3 * hs) controlPoint1:NSMakePoint(hx + .4 * hs, hy + 1.4 * hs) controlPoint2:NSMakePoint(hx + 1.6 * hs, hy + 1.3 * hs)];
    [h curveToPoint:NSMakePoint(hx, hy - 1.6 * hs) controlPoint1:NSMakePoint(hx + 1.6 * hs, hy - .5 * hs) controlPoint2:NSMakePoint(hx + .6 * hs, hy - .9 * hs)];
    CGContextSaveGState(cg); CGContextSetShadowWithColor(cg, CGSizeZero, 30 * k, CC(1, .25, .3, .9).CGColor); [CC(1, .32, .36, 1) setFill]; [h fill]; CGContextRestoreGState(cg);
    [NSGraphicsContext restoreGraphicsState];
    SavePNG(rep, path);
}

// Icone 05/12 v3 (l'utente non ha gradito lo schermo col piedino): due proposte nello stile del controller.
static void Bg(NSInteger S, CGFloat k) {
    [[[NSGradient alloc] initWithStartingColor:CC(.07, .10, .22, 1) endingColor:CC(.02, .16, .20, 1)] drawInRect:NSMakeRect(0, 0, S, S) angle:-45];
    [[[NSGradient alloc] initWithStartingColor:CC(.20, .85, .80, .26) endingColor:CC(.20, .85, .80, 0)]
        drawFromCenter:NSMakePoint(512 * k, 520 * k) radius:0 toCenter:NSMakePoint(512 * k, 520 * k) radius:470 * k options:0];
}
static void GradStroke(CGContextRef cg, NSBezierPath *p, CGFloat w, NSArray *cols, CGFloat angle, NSInteger S, CGFloat glowBlur, NSColor *glow) {
    if (glowBlur > 0) { CGContextSaveGState(cg); CGContextSetShadowWithColor(cg, CGSizeZero, glowBlur, glow.CGColor);
        [[glow colorWithAlphaComponent:.55] setStroke]; p.lineWidth = w; [p stroke]; CGContextRestoreGState(cg); }
    CGContextSaveGState(cg);
    CGContextAddPath(cg, p.CGPath); CGContextSetLineWidth(cg, w); CGContextSetLineCap(cg, kCGLineCapRound); CGContextSetLineJoin(cg, kCGLineJoinRound);
    CGContextReplacePathWithStrokedPath(cg); CGContextClip(cg);
    [[[NSGradient alloc] initWithColors:cols] drawInRect:NSMakeRect(0, 0, S, S) angle:angle];
    CGContextRestoreGState(cg);
}
static NSBezierPath *Poly(NSPoint *pts, int n, CGFloat k) {
    NSBezierPath *b = [NSBezierPath bezierPath];
    for (int i = 0; i < n; i++) { NSPoint q = NSMakePoint(pts[i].x * k, pts[i].y * k); if (i == 0) [b moveToPoint:q]; else [b lineToPoint:q]; }
    b.lineCapStyle = NSLineCapStyleRound; b.lineJoinStyle = NSLineJoinStyleRound; return b;
}
// A: cuore disegnato da un tratto a gradiente (verde → azzurro → blu, come l'anello del controller), attraversato dall'ECG luminoso
static void IconHeart(NSInteger S, NSString *path) {
    NSBitmapImageRep *rep = Canvas(S, S);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    CGContextRef cg = [[NSGraphicsContext currentContext] CGContext]; CGFloat k = S / 1024.0;
    Bg(S, k);
    NSBezierPath *h = [NSBezierPath bezierPath]; CGFloat s = 18.5;
    for (int i = 0; i <= 400; i++) {
        double t = M_PI * 2 * i / 400.0;
        double x = 16 * pow(sin(t), 3), y = 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t);
        NSPoint q = NSMakePoint((512 + s * x) * k, (512 + s * (y + 2.6)) * k);
        if (i == 0) [h moveToPoint:q]; else [h lineToPoint:q];
    }
    [h closePath];
    GradStroke(cg, h, 58 * k, @[CC(.20, .95, .45, 1), CC(.15, .85, .95, 1), CC(.40, .50, 1, 1)], -60, S, 60 * k, CC(.15, .85, .95, 1));
    NSPoint ecg[] = {{130, 500}, {300, 500}, {340, 540}, {380, 500}, {440, 500}, {470, 450}, {512, 720}, {556, 360}, {590, 500}, {650, 500}, {700, 560}, {750, 500}, {894, 500}};
    NSBezierPath *e = Poly(ecg, 13, k);
    // taglio scuro intorno alla traccia, così l'ECG «passa sopra» il cuore
    CGContextSaveGState(cg); CGContextSetBlendMode(cg, kCGBlendModeNormal);
    [CC(.04, .12, .19, 1) setStroke]; e.lineWidth = 74 * k; [e stroke]; CGContextRestoreGState(cg);
    CGContextSaveGState(cg); CGContextSetShadowWithColor(cg, CGSizeZero, 46 * k, CC(.25, 1, .55, .95).CGColor);
    [CC(.85, 1, .90, 1) setStroke]; e.lineWidth = 32 * k; [e stroke]; CGContextRestoreGState(cg);
    [NSGraphicsContext restoreGraphicsState];
    SavePNG(rep, path);
}
// B: lastra di vetro senza piedino con le tre tracce colorate del monitor (ECG verde, SpO₂ azzurra, CO₂ gialla)
static void IconWaves(NSInteger S, NSString *path) {
    NSBitmapImageRep *rep = Canvas(S, S);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    CGContextRef cg = [[NSGraphicsContext currentContext] CGContext]; CGFloat k = S / 1024.0;
    Bg(S, k);
    NSRect scr = NSMakeRect(170 * k, 170 * k, 684 * k, 684 * k); CGFloat rr = 150 * k;
    NSBezierPath *body = [NSBezierPath bezierPathWithRoundedRect:scr xRadius:rr yRadius:rr];
    CGContextSaveGState(cg); CGContextSetShadowWithColor(cg, CGSizeMake(0, -16 * k), 60 * k, CC(0, 0, 0, .55).CGColor);
    [CC(.03, .06, .09, .9) setFill]; [body fill]; CGContextRestoreGState(cg);
    GradStroke(cg, [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(scr, 12 * k, 12 * k) xRadius:rr - 12 * k yRadius:rr - 12 * k], 24 * k,
               @[CC(.20, .95, .45, 1), CC(.15, .85, .95, 1), CC(.40, .50, 1, 1)], 30, S, 0, nil);
    void (^glowLine)(NSBezierPath *, CGFloat, NSColor *, NSColor *) = ^(NSBezierPath *b, CGFloat lw, NSColor *line, NSColor *glow) {
        CGContextSaveGState(cg); CGContextSetShadowWithColor(cg, CGSizeZero, 34 * k, glow.CGColor); [line setStroke]; b.lineWidth = lw * k; [b stroke]; CGContextRestoreGState(cg);
    };
    NSPoint ecg[] = {{250, 640}, {330, 640}, {356, 664}, {382, 640}, {420, 640}, {444, 606}, {478, 770}, {514, 560}, {540, 640}, {600, 640}, {636, 676}, {672, 640}, {774, 640}};
    glowLine(Poly(ecg, 13, k), 28, CC(.85, 1, .90, 1), CC(.25, 1, .55, .95));
    NSPoint pl[120]; for (int i = 0; i < 120; i++) {
        double x = 250 + i * (524.0 / 119), ph = fmod((x - 250) / 262.0 + .1, 1.0);
        double y = ph < .28 ? sin(ph / .28 * M_PI_2) : (ph < .42 ? 1 - (ph - .28) / .14 * .42 + .10 * sin((ph - .28) / .14 * M_PI) : .58 * pow(1 - (ph - .42) / .58, 1.4));
        pl[i] = NSMakePoint(x, 430 + 80 * y);
    }
    glowLine(Poly(pl, 120, k), 22, CC(.45, .92, 1, 1), CC(.15, .80, 1, .9));
    NSPoint co[] = {{250, 270}, {296, 270}, {312, 352}, {420, 366}, {436, 270}, {512, 270}, {528, 352}, {636, 366}, {652, 270}, {774, 270}};
    glowLine(Poly(co, 10, k), 22, CC(1, .90, .45, 1), CC(1, .78, .15, .9));
    [NSGraphicsContext restoreGraphicsState];
    SavePNG(rep, path);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *out = argc > 1 ? @(argv[1]) : @"assets";
        printf("Asset SimulaFranz_Monitor -> %s\n", out.UTF8String);
        if (argc > 2) {   // anteprime: make-assets <out> anteprime
            IconHeart(1024, [out stringByAppendingPathComponent:@"../build/icona_A_cuore.png"]);
            IconWaves(1024, [out stringByAppendingPathComponent:@"../build/icona_B_tracce.png"]);
            return 0;
        }
        IconHeart(1024, [out stringByAppendingPathComponent:@"../build/icona_1024.png"]);
        IconHeart(76,  [out stringByAppendingPathComponent:@"AppIcon76x76.png"]);
        IconHeart(152, [out stringByAppendingPathComponent:@"AppIcon76x76@2x.png"]);
        IconHeart(40,  [out stringByAppendingPathComponent:@"AppIcon40x40.png"]);       // Spotlight
        IconHeart(80,  [out stringByAppendingPathComponent:@"AppIcon40x40@2x.png"]);
        IconHeart(29,  [out stringByAppendingPathComponent:@"AppIcon29x29.png"]);       // Impostazioni
        IconHeart(58,  [out stringByAppendingPathComponent:@"AppIcon29x29@2x.png"]);
        Launch(1024, 768,  [out stringByAppendingPathComponent:@"LaunchImage-Landscape~ipad.png"]);
        Launch(2048, 1536, [out stringByAppendingPathComponent:@"LaunchImage-Landscape@2x~ipad.png"]);   // iPad mini 2 (retina)
    }
    return 0;
}
