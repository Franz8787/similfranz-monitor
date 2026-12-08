// similFranz Monitor — batteria comune dei layout (porting di SFBattery.kt).
#import "SFBattery.h"
#import "SFBolt.h"
#import "SFCompat.h"
#import <QuartzCore/QuartzCore.h>

SFBatteryState SFBatteryRead(void) {
    static SFBatteryState cache = { -1, NO }; static CFTimeInterval at = -10;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - at < 2.0) return cache;
    at = now;
    UIDevice *d = [UIDevice currentDevice];
    if (!d.batteryMonitoringEnabled) d.batteryMonitoringEnabled = YES;
    cache.level = d.batteryLevel;                                   // -1 se sconosciuto
    cache.charging = d.batteryState == UIDeviceBatteryStateCharging || d.batteryState == UIDeviceBatteryStateFull;
    return cache;
}

UIColor *SFBatteryColor(float level) {
    if (level < 0) return [UIColor colorWithWhite:0.7 alpha:1];
    if (level < 0.20f) return [UIColor colorWithRed:1.0 green:0.25 blue:0.22 alpha:1];
    if (level <= 0.40f) return [UIColor colorWithRed:1.0 green:0.82 blue:0.10 alpha:1];
    return [UIColor colorWithRed:0.25 green:0.90 blue:0.35 alpha:1];
}

BOOL SFBatterySimFor(SLSnapshot *s, SFBatteryState *out) {
    if (!s) return NO;
    SFBatteryState b = { -1, NO };
    if (SFFault(s, @"battery_dead")) b.level = 0;
    else if (SFFault(s, @"battery_replace")) b.level = 0.07f;
    else if (SFFault(s, @"battery_low")) b.level = 0.28f;
    else return NO;
    if (out) *out = b;
    return YES;
}

@implementation SFBatteryIcon { float _level; BOOL _charging; }
- (instancetype)initWithFrame:(CGRect)frame outline:(UIColor *)outline {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor]; self.opaque = NO; self.userInteractionEnabled = NO;
        _outline = outline ?: [UIColor colorWithWhite:0.85 alpha:1]; _level = -2;
    }
    return self;
}
- (void)update:(SFBatteryState)s {
    if (s.level == _level && s.charging == _charging) return;
    _level = s.level; _charging = s.charging; [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    CGFloat nub = MAX(2.0, W * 0.08);
    CGRect body = CGRectMake(1, 1, W - nub - 2, H - 2);
    CGFloat lw = MAX(1.2, H * 0.10);
    [_outline setStroke]; CGContextSetLineWidth(c, lw); CGContextStrokeRect(c, CGRectInset(body, lw / 2 - 0.5, lw / 2 - 0.5));
    [_outline setFill]; CGContextFillRect(c, CGRectMake(CGRectGetMaxX(body) + 0.5, H * 0.32, nub - 0.5, H * 0.36));
    CGFloat pad = lw + 1;
    CGRect inner = CGRectInset(body, pad, pad);
    double f = _level < 0 ? 1.0 : MAX(0.06, _level);
    [SFBatteryColor(_level) setFill]; CGContextFillRect(c, CGRectMake(inner.origin.x, inner.origin.y, inner.size.width * f, inner.size.height));
    if (_charging) {
        UIBezierPath *b = SFBoltPath(CGRectMake(body.origin.x, body.origin.y - 1, body.size.width, body.size.height + 2));
        [[UIColor colorWithWhite:0 alpha:0.85] setStroke]; b.lineWidth = 1.6; [b stroke];
        [[UIColor colorWithRed:1.0 green:0.95 blue:0.35 alpha:1] setFill]; [b fill];
    }
}
@end

@implementation SFMainsPlug
- (instancetype)initWithFrame:(CGRect)frame color:(UIColor *)color {
    if ((self = [super initWithFrame:frame])) { self.backgroundColor = [UIColor clearColor]; self.opaque = NO; self.userInteractionEnabled = NO; _color = color; }
    return self;
}
- (void)drawRect:(CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    [_color setFill];
    CGContextFillRect(c, CGRectMake(w * 0.24, 0, w * 0.14, h * 0.34)); CGContextFillRect(c, CGRectMake(w * 0.62, 0, w * 0.14, h * 0.34));   // spinotti
    CGContextFillRect(c, CGRectMake(w * 0.08, h * 0.30, w * 0.84, h * 0.30));                                                    // corpo
    CGContextFillRect(c, CGRectMake(w * 0.24, h * 0.60, w * 0.52, h * 0.14));
    CGContextFillRect(c, CGRectMake(w * 0.42, h * 0.74, w * 0.16, h * 0.26));                                                    // cavo
}
@end

@implementation SFBatteryBadge { UIColor *_textColor; SFMainsPlug *_plug; NSString *_shown; }
- (instancetype)initWithFrame:(CGRect)frame textColor:(UIColor *)tc font:(UIFont *)font iconH:(CGFloat)iconH mains:(BOOL)mains
                      stacked:(BOOL)stacked align:(NSTextAlignment)align outline:(UIColor *)outline {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor]; self.userInteractionEnabled = NO; _textColor = tc;
        CGFloat w = frame.size.width, h = frame.size.height;
        CGFloat iw = round(iconH * 2.15), pw = mains ? round(iconH * 0.80) : 0, g = 4;
        CGFloat ix, iy; CGRect lf;
        if (stacked) {
            ix = round((w - iw + (mains ? pw + 2 : 0)) / 2); iy = 0;
            lf = CGRectMake(0, iconH + 1, w, h - iconH - 1);
        } else {
            CGFloat lw = ceil(font.pointSize * 2.5), tot = (mains ? pw + 3 : 0) + iw + g + lw;
            CGFloat x0 = align == NSTextAlignmentLeft ? 0 : align == NSTextAlignmentCenter ? round((w - tot) / 2) : w - tot;
            ix = x0 + (mains ? pw + 3 : 0); iy = round((h - iconH) / 2);
            lf = CGRectMake(ix + iw + g, 0, lw, h);
        }
        _icon = [[SFBatteryIcon alloc] initWithFrame:CGRectMake(ix, iy, iw, iconH) outline:outline ?: tc];
        [self addSubview:_icon];
        _pct = [[UILabel alloc] initWithFrame:lf];
        _pct.backgroundColor = [UIColor clearColor]; _pct.font = font; _pct.textColor = tc;
        _pct.textAlignment = stacked ? NSTextAlignmentCenter : (align == NSTextAlignmentRight ? NSTextAlignmentRight : NSTextAlignmentLeft);
        _pct.adjustsFontSizeToFitWidth = YES; _pct.minimumScaleFactor = 0.6;
        [self addSubview:_pct];
        if (mains) {
            _plug = [[SFMainsPlug alloc] initWithFrame:CGRectMake(ix - pw - 3, iy + 1, pw, iconH - 2) color:outline ?: tc];
            _plug.hidden = YES; [self addSubview:_plug];
        }
    }
    return self;
}
- (void)update:(SLSnapshot *)s {
    SFBatteryState sim; BOOL isSim = SFBatterySimFor(s, &sim);
    SFBatteryState b = isSim ? sim : SFBatteryRead();
    [_icon update:b];
    NSString *t = b.level < 0 ? @"--%" : [NSString stringWithFormat:@"%ld%%", (long)lroundf(b.level * 100)];
    NSString *key = [NSString stringWithFormat:@"%@%@%@", t, isSim ? @"s" : @"", b.charging ? @"c" : @""];
    if ([key isEqualToString:_shown]) return;
    _shown = key;
    _pct.text = t;
    _pct.textColor = (isSim || (b.level >= 0 && b.level < 0.20f)) ? SFBatteryColor(b.level) : _textColor;
    if (_plug && _plug.hidden != !b.charging) _plug.hidden = !b.charging;
}
@end
