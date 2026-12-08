#import "SFCprRateBadge.h"
#import "SimulationState.h"
#import "SFLayoutCatalog.h"
#import "SFJitter.h"

@implementation SFCprRateBadge { UILabel *_num; UIView *_bar, *_mark; NSInteger _shown; }
static const CGFloat BW = 190, BH = 62;
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:CGRectMake(f.origin.x, f.origin.y, BW, BH)])) {
        self.userInteractionEnabled = NO; self.hidden = YES; _shown = -1;
        self.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.88]; self.layer.cornerRadius = 8;
        self.layer.borderWidth = 1; self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
        UILabel *cap = [[UILabel alloc] initWithFrame:CGRectMake(10, 6, 60, 16)];
        cap.text = @"RCP"; cap.font = [UIFont boldSystemFontOfSize:13]; cap.textColor = [UIColor colorWithWhite:0.75 alpha:1]; [self addSubview:cap];
        UILabel *u = [[UILabel alloc] initWithFrame:CGRectMake(10, 22, 60, 16)];
        u.text = @"/min"; u.font = [UIFont systemFontOfSize:12]; u.textColor = [UIColor colorWithWhite:0.75 alpha:1]; [self addSubview:u];
        _num = [[UILabel alloc] initWithFrame:CGRectMake(60, 2, BW - 70, 40)];
        _num.font = [UIFont monospacedDigitSystemFontOfSize:34 weight:UIFontWeightBold]; _num.textAlignment = NSTextAlignmentRight; [self addSubview:_num];
        // barra 80–140 con la fascia 100–120
        _bar = [[UIView alloc] initWithFrame:CGRectMake(10, 46, BW - 20, 8)]; _bar.backgroundColor = [UIColor colorWithWhite:1 alpha:0.18]; _bar.layer.cornerRadius = 4; [self addSubview:_bar];
        CGFloat w = _bar.bounds.size.width;
        UIView *g = [[UIView alloc] initWithFrame:CGRectMake(w * 20 / 60, 0, w * 20 / 60, 8)]; g.backgroundColor = [UIColor colorWithRed:0.2 green:0.85 blue:0.35 alpha:0.75]; [_bar addSubview:g];
        _mark = [[UIView alloc] initWithFrame:CGRectMake(0, -3, 4, 14)]; _mark.backgroundColor = [UIColor whiteColor]; _mark.layer.cornerRadius = 2; [_bar addSubview:_mark];
    }
    return self;
}
- (void)updateWithSnapshot:(SLSnapshot *)s {
    BOOL show = s.cprActive && s.cprRateDisplay && SFLayoutCprFeedback(s.layout) == nil;
    if (self.hidden != !show) self.hidden = !show;
    if (!show) { _shown = -1; return; }
    NSInteger r = SFJ(@"cprbadge", (NSInteger)lround(s.cprCompressionRate), 2);
    if (r == _shown) return;
    _shown = r;
    BOOL ok = r >= 100 && r <= 120;
    _num.text = [NSString stringWithFormat:@"%ld", (long)r];
    _num.textColor = ok ? [UIColor colorWithRed:0.3 green:0.95 blue:0.45 alpha:1] : [UIColor colorWithRed:1 green:0.75 blue:0.2 alpha:1];
    CGFloat w = _bar.bounds.size.width, x = w * (MAX(80, MIN(140, r)) - 80) / 60.0;
    _mark.frame = CGRectMake(x - 2, -3, 4, 14);
}
@end
