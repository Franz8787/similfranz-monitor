// Icone e immagine di avvio di similFranz Controller (AppKit, su Mac): fondo scuro, tre cursori di regolazione.
#import <AppKit/AppKit.h>
static void Save(NSBitmapImageRep *rep, NSString *path) { [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES]; }
static NSBitmapImageRep *Canvas(int w, int h) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    return rep;
}
// Icona 05/12 (richiesta utente: «molto più moderna e fica»): fondo blu notte con alone, anello di regolazione a gradiente
// (verde → azzurro, come una manopola di regia) con il cursore bianco, e dentro un battito ECG luminoso.
static NSColor *C(double r, double g, double b, double a) { return [NSColor colorWithCalibratedRed:r green:g blue:b alpha:a]; }
static void Icon(int s, NSString *path) {
    NSBitmapImageRep *rep = Canvas(s, s); CGFloat k = s / 1024.0;
    CGContextRef cg = [[NSGraphicsContext currentContext] CGContext];
    // fondo: diagonale blu notte → petrolio, con alone centrale
    [[[NSGradient alloc] initWithStartingColor:C(.07, .10, .22, 1) endingColor:C(.02, .16, .20, 1)] drawInRect:NSMakeRect(0, 0, s, s) angle:-45];
    [[[NSGradient alloc] initWithStartingColor:C(.20, .85, .80, .30) endingColor:C(.20, .85, .80, 0)]
        drawFromCenter:NSMakePoint(512 * k, 520 * k) radius:0 toCenter:NSMakePoint(512 * k, 520 * k) radius:470 * k options:0];
    NSPoint c = NSMakePoint(512 * k, 512 * k); CGFloat R = 330 * k, W = 64 * k;
    // binario dell'anello (270°, apertura in basso)
    NSBezierPath *track = [NSBezierPath bezierPath];
    [track appendBezierPathWithArcWithCenter:c radius:R startAngle:-45 endAngle:225];
    track.lineWidth = W; track.lineCapStyle = NSLineCapStyleRound;
    [C(1, 1, 1, .10) setStroke]; [track stroke];
    // arco pieno a gradiente: da 225° (in basso a sinistra) in senso orario fino a ~20°
    CGFloat a0 = 225, a1 = 18;
    NSBezierPath *arc = [NSBezierPath bezierPath];
    [arc appendBezierPathWithArcWithCenter:c radius:R startAngle:a0 endAngle:a1 clockwise:YES];
    arc.lineWidth = W; arc.lineCapStyle = NSLineCapStyleRound;
    CGContextSaveGState(cg);
    CGContextSetShadowWithColor(cg, CGSizeZero, 40 * k, C(.25, 1, .75, .55).CGColor);
    CGContextAddPath(cg, ({ CGMutablePathRef mp = CGPathCreateMutable();
        CGPathAddArc(mp, NULL, c.x, c.y, R, a0 * M_PI / 180, a1 * M_PI / 180, true); mp; }));
    CGContextSetLineWidth(cg, W); CGContextSetLineCap(cg, kCGLineCapRound);
    CGContextReplacePathWithStrokedPath(cg); CGContextClip(cg);
    [[[NSGradient alloc] initWithColors:@[C(.20, .95, .45, 1), C(.15, .85, .95, 1), C(.40, .55, 1, 1)]] drawInRect:NSMakeRect(0, 0, s, s) angle:30];
    CGContextRestoreGState(cg);
    // cursore bianco alla fine dell'arco
    CGFloat ar = a1 * M_PI / 180; NSPoint kp = NSMakePoint(c.x + R * cos(ar), c.y + R * sin(ar)); CGFloat kr = 56 * k;
    CGContextSaveGState(cg);
    CGContextSetShadowWithColor(cg, CGSizeMake(0, -6 * k), 24 * k, C(0, 0, 0, .45).CGColor);
    [C(1, 1, 1, 1) setFill]; [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(kp.x - kr, kp.y - kr, 2 * kr, 2 * kr)] fill];
    CGContextRestoreGState(cg);
    [C(.15, .85, .95, 1) setFill]; [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(kp.x - 20 * k, kp.y - 20 * k, 40 * k, 40 * k)] fill];
    // battito ECG al centro, bianco con bagliore verde
    CGFloat y0 = 500 * k;
    NSPoint pts[] = {{272, 0}, {380, 0}, {420, 40}, {455, 0}, {490, 0}, {520, -70}, {565, 230}, {610, -160}, {645, 0}, {700, 0}, {730, 55}, {768, 0}};
    NSBezierPath *ecg = [NSBezierPath bezierPath];
    for (int i = 0; i < (int)(sizeof pts / sizeof pts[0]); i++) {
        NSPoint q = NSMakePoint(pts[i].x * k, y0 + pts[i].y * k);
        if (i == 0) [ecg moveToPoint:q]; else [ecg lineToPoint:q];
    }
    ecg.lineWidth = 34 * k; ecg.lineCapStyle = NSLineCapStyleRound; ecg.lineJoinStyle = NSLineJoinStyleRound;
    CGContextSaveGState(cg);
    CGContextSetShadowWithColor(cg, CGSizeZero, 46 * k, C(.25, 1, .55, .95).CGColor);
    [C(.92, 1, .95, 1) setStroke]; [ecg stroke];
    CGContextRestoreGState(cg);
    Save(rep, path);
}
static void Launch(int w, int h, NSString *path) {
    // NO_LAUNCH_OVERWRITE 05/12: rigenerata fuori dalla sessione grafica esce nera; le launch image buone sono nel repo, non sovrascriverle
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) return;
    NSBitmapImageRep *rep = Canvas(w, h);
    [[NSColor colorWithRed:.035 green:.045 blue:.06 alpha:1] setFill]; NSRectFill(NSMakeRect(0, 0, w, h));
    Save(rep, path);
}
int main(int argc, const char *argv[]) { @autoreleasepool {
    NSString *o = @(argv[1]);
    Icon(76, [o stringByAppendingPathComponent:@"AppIcon76x76.png"]); Icon(152, [o stringByAppendingPathComponent:@"AppIcon76x76@2x.png"]);
    Icon(40, [o stringByAppendingPathComponent:@"AppIcon40x40.png"]); Icon(80, [o stringByAppendingPathComponent:@"AppIcon40x40@2x.png"]);
    Icon(29, [o stringByAppendingPathComponent:@"AppIcon29x29.png"]); Icon(58, [o stringByAppendingPathComponent:@"AppIcon29x29@2x.png"]);
    Icon(1024, [o stringByAppendingPathComponent:@"../build/icona_1024.png"]);
    Launch(1024, 768, [o stringByAppendingPathComponent:@"LaunchImage-Landscape~ipad.png"]); Launch(2048, 1536, [o stringByAppendingPathComponent:@"LaunchImage-Landscape@2x~ipad.png"]);
} return 0; }
