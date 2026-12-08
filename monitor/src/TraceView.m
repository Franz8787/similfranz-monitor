#import "TraceView.h"
#import "SFSweep.h"
#import "SFPerfProbe.h"

static const int kSubsamples = 3;     // sottocampioni per pixel (non perdere i picchi QRS)
static const int kEraseGap   = 14;    // pixel cancellati davanti al cursore
int gSFTraceViewsAlive;               // AUDIT (05/12): tracce vive (sonda PERF: le viste dei layout chiusi devono sparire)

@implementation TraceView {
    float *_values;          // un valore per colonna (NAN = vuoto)
    uint8_t *_marks;         // marcatori per colonna
    uint8_t *_dash;          // colonna disegnata tratteggiata (sensore staccato quando il cursore ci è passato)
    NSTimeInterval _edgeT;   // istante dell'ultimo stacco / riattacco
    int _edgeKind;           // 0 nessuno, 1 stacco, 2 riattacco
    uint32_t _rng;
    int _width;
    int _cursor;
    NSTimeInterval _lastT;
    NSTimeInterval _lastScaleCheck;
    BOOL _hasTime;
    // ANDROID (sincronia polso 22/11): orologio ASSOLUTO del tracciato (SFSweep): colonna = istante, uguale per tutte le
    // tracce con la stessa velocità e larghezza; epoch = origine comune (accensione, cambio di layout, ripresa)
    SFSweep *_sweep; double _epochSeen;
    BOOL _hasInk;            // AUDIT (05/12): qualcosa da cancellare dall'ultimo azzeramento (a monitor spento il reset è per frame)
    double _co2Base; NSTimeInterval _co2LowSince;          // ANDROID (OP-01): autoScale = 4 (capnogramma)
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.opaque = YES;
        self.backgroundColor = [UIColor blackColor];
        self.contentMode = UIViewContentModeRedraw;
        _traceColor = [UIColor greenColor];
        _minValue = -1; _maxValue = 1; _sweepSpeed = 100;
        _sweep = [[SFSweep alloc] initWithSpeed:100]; _epochSeen = [SFSweep epoch];
        gSFTraceViewsAlive++;
    }
    return self;
}

- (void)dealloc { free(_values); free(_marks); free(_dash); gSFTraceViewsAlive--; }
- (double)noise { _rng = _rng * 1664525u + 1013904223u; return ((_rng >> 8) / 8388608.0) - 1.0; }

- (void)ensureBuffer {
    int w = (int)floor(self.bounds.size.width);
    if (w == _width && _values) return;
    free(_values); free(_marks); free(_dash);
    _width = MAX(w, 1);
    _values = malloc(sizeof(float) * (size_t)_width);
    _marks = calloc((size_t)_width, 1);
    _dash = calloc((size_t)_width, 1);
    for (int i = 0; i < _width; i++) _values[i] = NAN;
    _hasInk = NO;
    _cursor = _sweep.lastPix == SFSweepNoPix ? 0 : (int)[SFSweep colOf:_sweep.lastPix + 1 w:_width];
}

- (void)setSweepSpeed:(double)v { if (v > 0 && v != _sweepSpeed) { _sweepSpeed = v; [_sweep setSpeed:v]; } }

- (void)layoutSubviews { [super layoutSubviews]; [self ensureBuffer]; }

- (void)resetAtTime:(NSTimeInterval)t {
    [self ensureBuffer];
    // AUDIT PRESTAZIONI (05/12): a monitor spento o in pausa i layout azzerano le tracce a OGNI frame: se la traccia è già
    // vuota non si cancella né si ridisegna di nuovo (prima: tutte le tracce ridisegnate per intero 30 volte al secondo)
    BOOL ink = _hasInk;
    if (ink) for (int i = 0; i < _width; i++) { _values[i] = NAN; _marks[i] = 0; _dash[i] = 0; }
    _hasInk = NO;
    // ANDROID (sincronia polso 22/11): il cursore resta alla colonna dell'istante t (non torna a sinistra): un tracciato
    // azzerato da solo (cambio di derivazione, piastre) resta allineato agli altri
    _epochSeen = [SFSweep epoch];
    [_sweep reset:t]; _cursor = (int)[SFSweep colOf:_sweep.lastPix + 1 w:_width];
    _lastT = t; _hasTime = YES; _edgeKind = 0;
    if (ink) [self setNeedsDisplay];
}

- (void)setDisconnected:(BOOL)d {
    if (d == _disconnected) return;
    _disconnected = d;
    [self ensureBuffer];
    // come un monitor vero: niente cancellazione, il cursore prosegue e sovrascrive (onda vecchia visibile a destra)
    _edgeT = _lastT; _edgeKind = self.edgeArtifacts ? (d ? 1 : 2) : 0;
    if (!_rng) _rng = (uint32_t)(arc4random() | 1);
    [self setNeedsDisplay];
}

- (BOOL)advanceTo:(NSTimeInterval)t {
    [self ensureBuffer];
    // ANDROID (onde 22/11): origine comune cambiata (accensione, cambio di layout, ripresa): la traccia riparte pulita
    if (_hasTime && _epochSeen != [SFSweep epoch]) { [self resetAtTime:t]; return YES; }
    if (!_hasTime) { _epochSeen = [SFSweep epoch]; [_sweep reset:t]; _cursor = (int)[SFSweep colOf:_sweep.lastPix + 1 w:_width]; _lastT = t; _hasTime = YES; return NO; }
    // pixel nuovi dall'orologio assoluto (dopo una pausa lunga solo l'ultimo secondo; le colonne saltate si svuotano)
    int n = (int)[_sweep advance:t];
    if (n <= 0) return NO;
    _hasInk = YES;
    int64_t p0 = _sweep.lastPix - n + 1;
    if (_sweep.skipped > 0) {
        int k = (int)MIN(_sweep.skipped, (int64_t)_width);
        for (int g = 0; g < k; g++) { int j = (int)[SFSweep colOf:p0 - 1 - g w:_width]; _values[j] = NAN; _marks[j] = 0; _dash[j] = 0; }
        if (k >= _width) [self setNeedsDisplay];
    }
    _cursor = (int)[SFSweep colOf:p0 w:_width];
    double secPerPx = 1.0 / self.sweepSpeed;
    NSTimeInterval tPix = [_sweep timeOf:p0];
    int startCursor = _cursor;
    for (int i = 0; i < n; i++) {
        // tra i sottocampioni tengo quello più lontano dalla linea di base (picchi visibili)
        double best = 0; double bestAbs = -1;
        for (int k = 1; k <= kSubsamples; k++) {
            double v = self.sampler ? self.sampler(tPix + secPerPx * k / kSubsamples) : 0;
            if (fabs(v) > bestAbs) { bestAbs = fabs(v); best = v; }
        }
        _marks[_cursor] = (self.markerSampler && !_disconnected) ? (uint8_t)self.markerSampler(tPix, tPix + secPerPx) : 0;
        tPix += secPerPx;
        double range = self.maxValue - self.minValue, de = tPix - _edgeT;
        BOOL dash = NO;
        if (_disconnected) {
            if (_edgeKind == 1 && de < 0.45) {          // elettrodo che si stacca: scatto al bordo, poi ricade
                double a = de < 0.10 ? 1.0 : exp(-(de - 0.10) / 0.07);
                best = self.baselineValue + range * 0.92 * a + range * 0.03 * [self noise];
            } else { best = self.baselineValue; dash = YES; }
        } else if (_edgeKind == 2 && de < 1.8) {        // riattacco: linea di base che oscilla e si assesta
            best += range * (-0.45 * exp(-de / 0.35) * cos(de * 5.0)) + range * 0.06 * exp(-de / 0.6) * [self noise];
        }
        _values[_cursor] = (float)best;
        _dash[_cursor] = dash;
        _cursor = (_cursor + 1) % _width;
        for (int g = 0; g < kEraseGap; g++) { _values[(_cursor + g) % _width] = NAN; _marks[(_cursor + g) % _width] = 0; _dash[(_cursor + g) % _width] = 0; }
    }
    _lastT = tPix;
    if (self.autoScale && !_disconnected && t - _lastScaleCheck > 0.5) { _lastScaleCheck = t; [self rescaleIfNeeded]; }
    // Ridisegno PARZIALE: solo le colonne cambiate (nuovi campioni + fascia cancellata).
    // Il backing store del layer conserva il resto: ~95% di pixel in meno per frame (A5).
    int count = MIN(_width, n + kEraseGap + 2);
    int from = (startCursor - 1 + _width) % _width;
    [self invalidateColumnsFrom:from count:count];
    return YES;
}

- (void)invalidateColumnsFrom:(int)from count:(int)count {
    CGFloat h = self.bounds.size.height, pad = 7;   // margine: i triangoli sync sono larghi 10 px
    if (from + count <= _width) {
        [self setNeedsDisplayInRect:CGRectMake(from - pad, 0, count + 2 * pad, h)];
    } else {
        int first = _width - from;
        [self setNeedsDisplayInRect:CGRectMake(from - pad, 0, first + 2 * pad, h)];
        [self setNeedsDisplayInRect:CGRectMake(-pad, 0, count - first + 2 * pad, h)];
    }
}

// Riadatta la scala ai valori visibili (ultimo giro di sweep) quando escono dalla scala
// o la occupano troppo poco: i valori sono memorizzati grezzi, quindi basta ridisegnare.
- (void)rescaleIfNeeded {
    double mn = INFINITY, mx = -INFINITY;
    for (int i = 0; i < _width; i++) { float v = _values[i]; if (!isnan(v) && !_dash[i]) { mn = MIN(mn, v); mx = MAX(mx, v); } }
    if (!isfinite(mn) || !isfinite(mx)) return;
    if (self.autoScale == 3) {
        double lo = floor((mn - 12) / 10.0) * 10.0, hi = ceil((mx + 12) / 10.0) * 10.0;
        lo = MAX(0, lo); if (hi - lo < 40) hi = lo + 40;
        // cambia scala solo se serve davvero (onda fuori scala o troppo schiacciata): niente "saltellamenti"
        BOOL out = mx > self.maxValue || mn < self.minValue;
        BOOL loose = (mx - mn) < (self.maxValue - self.minValue) * 0.45;
        if (out || loose || self.minValue == 0) {
            if (lo != _minValue || hi != _maxValue) { _minValue = lo; _maxValue = hi; [self setNeedsDisplay]; }
        }
        return;
    }
    if (self.autoScale == 4) {
        // ANDROID (OP-01): capnogramma: scala del layout e, se serve, 75/100/150 come i capnografi veri (mai una curva
        // tagliata in silenzio): sale appena il picco supera il 92% della scala, torna giù dopo 10 s sotto il 40% della scala inferiore
        if (_co2Base <= 0) _co2Base = _maxValue;
        double steps[4]; int ns = 0; steps[ns++] = _co2Base;
        for (int i = 0; i < 3; i++) { double v = (double[]){75, 100, 150}[i]; if (v > _co2Base) steps[ns++] = v; }
        double top = steps[ns - 1];
        for (int i = 0; i < ns; i++) if (mx <= steps[i] * 0.92) { top = steps[i]; break; }
        NSTimeInterval now = CACurrentMediaTime();
        if (top > _maxValue) { _maxValue = top; _co2LowSince = 0; [self setNeedsDisplay]; }
        else if (top < _maxValue) {
            double lower = _co2Base; for (int i = 0; i < ns; i++) if (steps[i] < _maxValue) lower = steps[i];
            if (mx < lower * 0.40 || top <= lower) {
                if (_co2LowSince <= 0) _co2LowSince = now;
                else if (now - _co2LowSince > 10) { _maxValue = top; _co2LowSince = 0; [self setNeedsDisplay]; }
            } else _co2LowSince = 0;
        } else _co2LowSince = 0;
        return;
    }
    if (self.autoScale == 2) {
        static const double scales[] = {100, 150, 200, 250, 300};
        double top = 300;
        for (int i = 0; i < 5; i++) if (mx <= scales[i] * 0.92) { top = scales[i]; break; }
        if (top != self.maxValue || self.minValue != 0) { _minValue = 0; self.maxValue = top; [self setNeedsDisplay]; }
        return;
    }
    double span = MAX(mx - mn, self.minSpan > 0 ? self.minSpan : 0.1);
    double cur = self.maxValue - self.minValue;
    BOOL outOfRange = mx > self.maxValue || mn < self.minValue;
    BOOL tooSmall = span < cur * 0.55;                       // tracciato troppo schiacciato
    if (outOfRange || tooSmall) {
        double pad = span * 0.12;
        _minValue = mn - pad; _maxValue = mn - pad + span + 2 * pad;
        [self setNeedsDisplay];
    }
}

// AUDIT (05/12): etichetta, colore e scala cambiati = ridisegno completo (prima li ridisegnava il reset per frame a monitor spento)
- (void)setLabel:(NSString *)l { if ((l == nil && _label == nil) || [l isEqualToString:_label]) return; _label = [l copy]; [self setNeedsDisplay]; }
- (void)setTraceColor:(UIColor *)c { if (c == _traceColor || [c isEqual:_traceColor]) return; _traceColor = c; [self setNeedsDisplay]; }
- (void)setMinValue:(double)v { if (v != _minValue) { _minValue = v; [self setNeedsDisplay]; } }
- (void)setShowScaleLabels:(BOOL)v { if (v != _showScaleLabels) { _showScaleLabels = v; [self setNeedsDisplay]; } }
- (void)setFilled:(BOOL)v { if (v != _filled) { _filled = v; [self setNeedsDisplay]; } }

// Cambio di scala (es. ART): ridisegno completo, solo se il valore cambia davvero.
- (void)setMaxValue:(double)v { if (v != _maxValue) { _maxValue = v; [self setNeedsDisplay]; } }

// Le scritte sovrapposte cambiano raramente: in quel caso ridisegno tutto.
- (void)setFlatWhenNoSignal:(BOOL)v { if (v != _flatWhenNoSignal) { _flatWhenNoSignal = v; [self setNeedsDisplay]; } }
- (void)setNoSignalText:(NSString *)t {
    if ((t == nil && _noSignalText == nil) || [t isEqualToString:_noSignalText]) return;
    _noSignalText = [t copy]; [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    [SFPerfProbe countDraw:0 columns:rect.size.width];
    CFTimeInterval perfT0 = [SFPerfProbe enabled] ? CACurrentMediaTime() : 0;
    [self drawTraceInRect:rect];
    if (perfT0 > 0) [SFPerfProbe drawCost:CACurrentMediaTime() - perfT0];
}

- (void)drawTraceInRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect b = self.bounds;
    [[UIColor blackColor] setFill];
    CGContextFillRect(ctx, rect);

    // etichetta del canale (solo se l'area da ridisegnare la tocca)
    if (self.label.length && CGRectIntersectsRect(rect, CGRectMake(0, 0, 140, 20))) {
        [self.label drawAtPoint:CGPointMake(6, 2)
                 withAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:13],
                                  NSForegroundColorAttributeName: self.traceColor}];
    }
    if (!_values) return;

    double range = self.maxValue - self.minValue;
    if (range <= 0) range = 1;
    CGFloat top = 18, h = b.size.height - top - 4;

    // riempimento sotto la curva: una colonna verticale per pixel, dalla linea di base al valore
    if (self.filled && !_disconnected) {
        CGFloat yBase = top + h * (CGFloat)(1.0 - MAX(-0.05, MIN(1.05, (self.baselineValue - self.minValue) / range)));
        CGContextSetStrokeColorWithColor(ctx, [self.traceColor colorWithAlphaComponent:0.45].CGColor);
        CGContextSetLineWidth(ctx, 1.0);
        int fx0 = MAX(0, (int)floor(CGRectGetMinX(rect)) - 2), fx1 = MIN(_width, (int)ceil(CGRectGetMaxX(rect)) + 2);
        for (int x = fx0; x < fx1; x++) {
            float v = _values[x];
            if (isnan(v) || _dash[x]) continue;
            CGFloat yv = MAX(top, top + h * (CGFloat)(1.0 - MAX(-0.05, MIN(1.05, (v - self.minValue) / range))));
            if (yBase - yv < 1) continue;
            CGContextMoveToPoint(ctx, x + 0.5, yBase); CGContextAddLineToPoint(ctx, x + 0.5, yv);
        }
        CGContextStrokePath(ctx);
    }

    CGContextSetStrokeColorWithColor(ctx, self.traceColor.CGColor);
    CGContextSetLineWidth(ctx, 2.0);
    int xs0 = MAX(0, (int)floor(CGRectGetMinX(rect)) - 2);
    // sensore scollegato: il tracciato continua a scorrere ma TRATTEGGIATO (9 px pieni, 7 vuoti),
    // con i tratti ancorati alla x assoluta: allineati anche nei ridisegni parziali
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    BOOL penDown = NO;
    int x0 = xs0;
    int x1 = MIN(_width, (int)ceil(CGRectGetMaxX(rect)) + 2);
    for (int x = x0; x < x1; x++) {
        float v = _values[x];
        if (isnan(v) || (_dash[x] && (x % 16) >= 9)) { penDown = NO; continue; }
        if (x > 0 && _dash[x] != _dash[x - 1]) penDown = NO;
        double norm = (v - self.minValue) / range;
        norm = MAX(-0.05, MIN(1.05, norm));
        // iPAD (verifica 05/12, «l'onda ECG arriva troppo in cima»): la curva resta nel suo canale — mai sopra il margine
        // dell'etichetta (top) né oltre il fondo, dove comincia il canale successivo
        CGFloat y = MAX(top, MIN(b.size.height - 2, top + h * (CGFloat)(1.0 - norm)));
        if (!penDown) { CGContextMoveToPoint(ctx, x, y); penDown = YES; }
        else CGContextAddLineToPoint(ctx, x, y);
    }
    CGContextStrokePath(ctx);

    // marcatori: spike del pacemaker (linea verticale) e sync (triangolo bianco sopra l'onda R)
    if (_marks) {
        for (int x = x0; x < x1; x++) {
            uint8_t m = _marks[x];
            if (!m) continue;
            if (m & 2) {
                CGContextSetStrokeColorWithColor(ctx, [UIColor whiteColor].CGColor);
                CGContextSetLineWidth(ctx, 1.5);
                CGContextMoveToPoint(ctx, x + 0.5, top + h * 0.25); CGContextAddLineToPoint(ctx, x + 0.5, top + h * 0.80);
                CGContextStrokePath(ctx);
            }
            if (m & 1) {
                [[UIColor whiteColor] setFill];
                CGFloat my = top + self.markerYOffset;
                CGContextMoveToPoint(ctx, x - 5, my - 14); CGContextAddLineToPoint(ctx, x + 5, my - 14);
                CGContextAddLineToPoint(ctx, x, my - 5); CGContextClosePath(ctx); CGContextFillPath(ctx);
            }
        }
    }

    if (self.showScaleLabels && !_disconnected) {
        NSDictionary *a = @{NSFontAttributeName: [UIFont systemFontOfSize:11], NSForegroundColorAttributeName: [self.traceColor colorWithAlphaComponent:0.7]};
        // il margine sotto lo zero (es. -1 per staccare la linea di base dal bordo) si scrive come 0
        double loV = (self.minValue < 0 && self.minValue > -5) ? 0 : self.minValue;
        NSString *hiS = [NSString stringWithFormat:@"%.0f", self.maxValue], *loS = [NSString stringWithFormat:@"%.0f", loV];
        CGFloat yHi = top, yLo = top + h;
        CGRect rHi = CGRectMake(b.size.width - 34, yHi - 1, 32, 13), rLo = CGRectMake(b.size.width - 34, yLo - 13, 32, 13);
        // linee tratteggiate sottili ai bordi della scala
        CGFloat d[] = {3, 5};
        CGContextSetStrokeColorWithColor(ctx, [self.traceColor colorWithAlphaComponent:0.25].CGColor);
        CGContextSetLineWidth(ctx, 1); CGContextSetLineDash(ctx, 0, d, 2);
        CGContextMoveToPoint(ctx, MAX(x0, 0), yHi); CGContextAddLineToPoint(ctx, MIN(x1, b.size.width - 38), yHi);
        CGContextMoveToPoint(ctx, MAX(x0, 0), yLo); CGContextAddLineToPoint(ctx, MIN(x1, b.size.width - 38), yLo);
        CGContextStrokePath(ctx); CGContextSetLineDash(ctx, 0, NULL, 0);
        if (CGRectIntersectsRect(rect, rHi)) [hiS drawInRect:rHi withAttributes:a];
        if (CGRectIntersectsRect(rect, rLo)) [loS drawInRect:rLo withAttributes:a];
    }

    if (_disconnected && self.noSignalText.length) {
        NSDictionary *a = @{NSFontAttributeName: [UIFont boldSystemFontOfSize:15], NSForegroundColorAttributeName: self.traceColor};
        CGSize sz = [self.noSignalText sizeWithAttributes:a];
        CGRect tr = CGRectMake((b.size.width - sz.width) / 2, top + 4, sz.width, sz.height);
        if (CGRectIntersectsRect(rect, CGRectInset(tr, -10, -4))) {
            [[UIColor blackColor] setFill];
            CGContextFillRect(ctx, CGRectInset(tr, -8, -2));
            [self.noSignalText drawAtPoint:tr.origin withAttributes:a];
        }
        return;
    }

    if (self.flatWhenNoSignal && self.noSignalText.length) {
        NSDictionary *a = @{NSFontAttributeName: [UIFont boldSystemFontOfSize:16],
                            NSForegroundColorAttributeName: self.traceColor};
        CGSize s = [self.noSignalText sizeWithAttributes:a];
        [self.noSignalText drawAtPoint:CGPointMake((b.size.width - s.width) / 2, top + 8) withAttributes:a];
    }
}
@end
