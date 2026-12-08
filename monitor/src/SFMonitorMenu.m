// similFranz Monitor — menu dell'istruttore ☰ (porting di SFMonitorMenu.kt, Android 21-25/11).
#import "SFMonitorMenu.h"
#import "SFMonitorUpdater.h"
#import "SimulationState.h"
#import "SoundEngine.h"
#import <dlfcn.h>
#import <objc/message.h>

#define MM_BG    [UIColor colorWithRed:0.075 green:0.085 blue:0.10 alpha:0.97]
#define MM_LINE  [UIColor colorWithWhite:1 alpha:0.10]
#define MM_TEXT  [UIColor colorWithWhite:0.94 alpha:1]
#define MM_SUB   [UIColor colorWithWhite:0.62 alpha:1]
#define MM_GREEN [UIColor colorWithRed:0.30 green:0.88 blue:0.42 alpha:1]
#define MM_RED   [UIColor colorWithRed:1.0 green:0.45 blue:0.40 alpha:1]

NSString *SFMonitorName(void) {
    NSString *n = [[[NSUserDefaults standardUserDefaults] stringForKey:@"sf_name"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return n.length ? n : @"similFranz Monitor 1";
}
NSString *SFVersionShown(void) { return [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @""; }


// categoria di una voce del catalogo (il catalogo iPad di prima non ha "category": i tre originali sono Default)
static NSString *SFCategoryOf(NSDictionary *m) {
    NSString *c = m[@"category"];
    if (c.length) return c;
    NSString *i = m[@"id"];
    return ([i isEqualToString:@"generic_icu"] || [i isEqualToString:@"extrah"] || [i isEqualToString:@"dae"]) ? @"default" : @"custom";
}

#pragma mark - Volume del tablet

@implementation SFTabletVolume
+ (id)player {
    static id p; static dispatch_once_t o;
    dispatch_once(&o, ^{
        dlopen("/System/Library/Frameworks/MediaPlayer.framework/MediaPlayer", RTLD_LAZY);
        Class c = NSClassFromString(@"MPMusicPlayerController");
        SEL s = NSSelectorFromString(@"applicationMusicPlayer");
        if (c && [c respondsToSelector:s]) p = ((id (*)(id, SEL))objc_msgSend)(c, s);
    });
    return p;
}
+ (NSInteger)max { return 16; }
+ (NSInteger)level {
    id p = [self player];
    float v = -1;
    if (p && [p respondsToSelector:NSSelectorFromString(@"volume")]) v = ((float (*)(id, SEL))objc_msgSend)(p, NSSelectorFromString(@"volume"));
    else v = [AVAudioSessionOutputVolume() floatValue];
    return v < 0 ? -1 : lroundf(v * [self max]);
}
static NSNumber *AVAudioSessionOutputVolume(void) {
    Class c = NSClassFromString(@"AVAudioSession");
    id s = c ? ((id (*)(id, SEL))objc_msgSend)(c, NSSelectorFromString(@"sharedInstance")) : nil;
    return s ? @(((float (*)(id, SEL))objc_msgSend)(s, NSSelectorFromString(@"outputVolume"))) : @(-1);
}
+ (void)setLevel:(NSInteger)v {
    id p = [self player];
    v = MAX(0, MIN([self max], v));
    if (p && [p respondsToSelector:NSSelectorFromString(@"setVolume:")]) ((void (*)(id, SEL, float))objc_msgSend)(p, NSSelectorFromString(@"setVolume:"), (float)v / [self max]);
}
+ (NSInteger)percent { NSInteger l = [self level]; return l < 0 ? -1 : lround(l * 100.0 / [self max]); }
+ (void)setPercent:(NSInteger)p { [self setLevel:lround(MAX(0, MIN(100, p)) * [self max] / 100.0)]; }
@end

#pragma mark - Tasto ☰

@implementation SFMenuButton
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor]; self.opaque = NO;
        self.accessibilityIdentifier = @"MONITOR-MENU";
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}
- (void)setConnected:(BOOL)c { if (_connected != c) { _connected = c; [self setNeedsDisplay]; } }
- (void)setCompact:(BOOL)c { if (_compact != c) { _compact = c; [self setNeedsDisplay]; } }
- (void)setHighlighted:(BOOL)h { BOOL ch = h != self.highlighted; [super setHighlighted:h]; if (ch) [self setNeedsDisplay]; }
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect b = self.bounds;
    CGFloat d = MIN(b.size.width, b.size.height) - (_compact ? 12 : 4);
    CGRect c = CGRectMake(CGRectGetMidX(b) - d / 2, CGRectGetMidY(b) - d / 2, d, d);
    [[UIColor colorWithWhite:0.05 alpha:self.highlighted ? 0.85 : 0.62] setFill]; CGContextFillEllipseInRect(ctx, c);
    [[UIColor colorWithWhite:1 alpha:0.28] setStroke]; CGContextSetLineWidth(ctx, 1); CGContextStrokeEllipseInRect(ctx, CGRectInset(c, 0.5, 0.5));
    // tre righe
    [[UIColor colorWithWhite:0.92 alpha:1] setStroke]; CGContextSetLineWidth(ctx, 2.2); CGContextSetLineCap(ctx, kCGLineCapRound);
    CGFloat w = d * 0.40, x0 = CGRectGetMidX(b) - w / 2;
    for (int i = -1; i <= 1; i++) { CGFloat y = CGRectGetMidY(b) + i * d * 0.15; CGContextMoveToPoint(ctx, x0, y); CGContextAddLineToPoint(ctx, x0 + w, y); CGContextStrokePath(ctx); }
    // pallino di stato del controller
    CGFloat r = _compact ? MAX(4.5, d * 0.14) : d * 0.13;
    CGRect dot = CGRectMake(CGRectGetMaxX(c) - r * 2.1, CGRectGetMinY(c) + r * 0.1, r * 2, r * 2);
    [[UIColor colorWithWhite:0.05 alpha:1] setFill]; CGContextFillEllipseInRect(ctx, CGRectInset(dot, -1.5, -1.5));
    [(_connected ? MM_GREEN : [UIColor colorWithWhite:0.45 alpha:1]) setFill]; CGContextFillEllipseInRect(ctx, dot);
}
@end

#pragma mark - Pannello

@implementation SFMonitorMenuPanel {
    UIView *_panel; __weak id<SFMonitorMenuHost> _owner; CGFloat _pw;
    UILabel *_tabVolLabel; NSTimer *_tabVolTimer;
    NSMutableDictionary<NSString *, void (^)(void)> *_rowActions;
}

- (instancetype)initWithHost:(UIView *)host owner:(id<SFMonitorMenuHost>)owner atLayouts:(BOOL)atLayouts {
    if ((self = [super initWithFrame:host.bounds])) {
        _owner = owner; _pw = 380;
        self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
        self.tag = SF_MENU_TAG;
        UIButton *bg = [UIButton buttonWithType:UIButtonTypeCustom]; bg.frame = self.bounds;
        [bg addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside]; [self addSubview:bg];
        _panel = [[UIView alloc] initWithFrame:CGRectMake(10, 10, _pw, 100)];
        _panel.backgroundColor = MM_BG; _panel.layer.cornerRadius = 14;
        _panel.layer.borderWidth = 1; _panel.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.16].CGColor;
        [self addSubview:_panel];
        if (atLayouts) [self showLayouts]; else [self showRoot];
    }
    return self;
}
- (void)close { [_tabVolTimer invalidate]; _tabVolTimer = nil; [self removeFromSuperview]; }
- (void)removeFromSuperview { [_tabVolTimer invalidate]; _tabVolTimer = nil; [super removeFromSuperview]; }

- (void)clear { [_tabVolTimer invalidate]; _tabVolTimer = nil; _tabVolLabel = nil; for (UIView *v in [_panel.subviews copy]) [v removeFromSuperview]; _rowActions = [NSMutableDictionary dictionary]; }
- (void)fit:(CGFloat)h { _panel.frame = CGRectMake(_panel.frame.origin.x, _panel.frame.origin.y, _pw, MIN(h, self.bounds.size.height - 20)); }

- (UILabel *)lab:(CGRect)f text:(NSString *)t color:(UIColor *)c font:(UIFont *)font {
    UILabel *l = [[UILabel alloc] initWithFrame:f]; l.text = t; l.textColor = c; l.font = font; l.backgroundColor = [UIColor clearColor];
    l.userInteractionEnabled = NO; [_panel addSubview:l]; return l;
}

- (CGFloat)header:(NSString *)title back:(SEL)back {
    if (back) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom]; b.frame = CGRectMake(8, 8, 110, 40);
        [b setTitle:@"‹ Indietro" forState:UIControlStateNormal]; b.titleLabel.font = [UIFont systemFontOfSize:16];
        [b setTitleColor:[UIColor colorWithRed:0.40 green:0.70 blue:1.0 alpha:1] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor colorWithRed:0.40 green:0.70 blue:1.0 alpha:0.4] forState:UIControlStateHighlighted];
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft; b.contentEdgeInsets = UIEdgeInsetsMake(0, 10, 0, 0);
        b.accessibilityIdentifier = @"MENU-INDIETRO";
        [b addTarget:self action:back forControlEvents:UIControlEventTouchUpInside]; [_panel addSubview:b];
    }
    UILabel *t = [self lab:CGRectMake(back ? 120 : 18, 12, _pw - (back ? 180 : 80), 30) text:title color:MM_TEXT font:[UIFont boldSystemFontOfSize:19]];
    t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.7;
    // chiusura: croce disegnata (niente simboli di testo)
    UIButton *x = [UIButton buttonWithType:UIButtonTypeCustom]; x.frame = CGRectMake(_pw - 52, 8, 44, 40);
    x.accessibilityIdentifier = @"MENU-CHIUDI";
    CAShapeLayer *cr = [CAShapeLayer layer]; UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(15, 13)]; [p addLineToPoint:CGPointMake(29, 27)]; [p moveToPoint:CGPointMake(29, 13)]; [p addLineToPoint:CGPointMake(15, 27)];
    cr.path = p.CGPath; cr.strokeColor = MM_SUB.CGColor; cr.lineWidth = 2.2; cr.lineCap = kCALineCapRound; [x.layer addSublayer:cr];
    [x addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside]; [_panel addSubview:x];
    return 56;
}

// riga del menu: titolo, sottotitolo, freccia disegnata se apre un sottomenu
- (CGFloat)row:(CGFloat)y title:(NSString *)title sub:(NSString *)sub color:(UIColor *)color arrow:(BOOL)arrow check:(BOOL)check ident:(NSString *)ident action:(void (^)(void))action {
    CGFloat h = sub ? 62 : 50;
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(16, y, _pw - 32, 1)]; line.backgroundColor = MM_LINE; [_panel addSubview:line];
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom]; b.frame = CGRectMake(0, y + 1, _pw, h - 1); b.accessibilityIdentifier = ident;
    [b addTarget:self action:@selector(rowDown:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [b addTarget:self action:@selector(rowUp:) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
    [b addTarget:self action:@selector(rowTap:) forControlEvents:UIControlEventTouchUpInside];
    CGFloat tx = check ? 42 : 18;
    if (check) {   // segno di spunta disegnato
        CAShapeLayer *ck = [CAShapeLayer layer]; UIBezierPath *p = [UIBezierPath bezierPath];
        CGFloat cy = (sub ? 21 : 24);
        [p moveToPoint:CGPointMake(18, cy)]; [p addLineToPoint:CGPointMake(24, cy + 6)]; [p addLineToPoint:CGPointMake(33, cy - 6)];
        ck.path = p.CGPath; ck.strokeColor = MM_GREEN.CGColor; ck.fillColor = nil; ck.lineWidth = 2.6; ck.lineCap = kCALineCapRound; ck.lineJoin = kCALineJoinRound;
        [b.layer addSublayer:ck];
    }
    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(tx, sub ? 9 : 12, _pw - 52 - tx, 24)]; t.text = title; t.textColor = color;
    t.font = [UIFont boldSystemFontOfSize:17]; t.userInteractionEnabled = NO; t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.75; [b addSubview:t];
    if (sub) {
        UILabel *s = [[UILabel alloc] initWithFrame:CGRectMake(tx, 34, _pw - 52 - tx, 20)]; s.text = sub; s.textColor = MM_SUB;
        s.font = [UIFont systemFontOfSize:14]; s.userInteractionEnabled = NO; s.lineBreakMode = NSLineBreakByTruncatingTail; [b addSubview:s];
    }
    if (arrow) {   // freccia del sottomenu disegnata (chevron)
        CAShapeLayer *a = [CAShapeLayer layer]; UIBezierPath *p = [UIBezierPath bezierPath]; CGFloat my = (h - 1) / 2;
        [p moveToPoint:CGPointMake(_pw - 32, my - 7)]; [p addLineToPoint:CGPointMake(_pw - 25, my)]; [p addLineToPoint:CGPointMake(_pw - 32, my + 7)];
        a.path = p.CGPath; a.strokeColor = MM_SUB.CGColor; a.fillColor = nil; a.lineWidth = 2.2; a.lineCap = kCALineCapRound; a.lineJoin = kCALineJoinRound;
        [b.layer addSublayer:a];
    }
    [_panel addSubview:b];
    if (ident && action) _rowActions[ident] = action;
    return y + h;
}
- (void)rowDown:(UIButton *)b { b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06]; }
- (void)rowUp:(UIButton *)b { b.backgroundColor = nil; }
- (void)rowTap:(UIButton *)b { b.backgroundColor = nil; void (^a)(void) = _rowActions[b.accessibilityIdentifier]; if (a) a(); }

// volume di sistema dell'iPad dal menu (con il tablet nel guscio i tasti fisici non sono comodi)
- (CGFloat)tabletVolumeRow:(CGFloat)y {
    if ([SFTabletVolume level] < 0) return y;
    CGFloat h = 62;
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(16, y, _pw - 32, 1)]; line.backgroundColor = MM_LINE; [_panel addSubview:line];
    [self lab:CGRectMake(18, y + 10, _pw - 170, 24) text:@"Volume del tablet" color:MM_TEXT font:[UIFont boldSystemFontOfSize:17]];
    _tabVolLabel = [self lab:CGRectMake(18, y + 35, _pw - 170, 20) text:@"" color:MM_SUB font:[UIFont systemFontOfSize:14]];
    _tabVolLabel.accessibilityIdentifier = @"MENU-TABVOL";
    NSArray *keys = @[@[@"MENU-TABVOL-GIU", @(-1)], @[@"MENU-TABVOL-SU", @(1)]];
    for (NSUInteger i = 0; i < 2; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom]; b.frame = CGRectMake(_pw - 146 + 68 * i, y + 9, 60, 44);
        b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10]; b.layer.cornerRadius = 8; b.accessibilityIdentifier = keys[i][0]; b.tag = [keys[i][1] integerValue];
        CAShapeLayer *s = [CAShapeLayer layer]; UIBezierPath *p = [UIBezierPath bezierPath];       // − e + disegnati
        [p moveToPoint:CGPointMake(21, 22)]; [p addLineToPoint:CGPointMake(39, 22)];
        if (i == 1) { [p moveToPoint:CGPointMake(30, 13)]; [p addLineToPoint:CGPointMake(30, 31)]; }
        s.path = p.CGPath; s.strokeColor = MM_TEXT.CGColor; s.lineWidth = 3; s.lineCap = kCALineCapRound; [b.layer addSublayer:s];
        [b addTarget:self action:@selector(tabVolKey:) forControlEvents:UIControlEventTouchUpInside];
        [_panel addSubview:b];
    }
    [self showTabVol];
    _tabVolTimer = [NSTimer scheduledTimerWithTimeInterval:0.4 target:self selector:@selector(showTabVol) userInfo:nil repeats:YES];   // segue il controller e i tasti fisici
    return y + h;
}
- (void)showTabVol {
    if (!self.superview) { [_tabVolTimer invalidate]; _tabVolTimer = nil; return; }
    NSInteger v = [SFTabletVolume level], m = [SFTabletVolume max];
    if (v <= 0) { _tabVolLabel.text = @"muto"; return; }
    _tabVolLabel.text = [NSString stringWithFormat:@"%ld %%  ·  %ld di %ld", (long)lround(v * 100.0 / m), (long)v, (long)m];
}
- (void)tabVolKey:(UIButton *)b {
    [SFTabletVolume setLevel:[SFTabletVolume level] + b.tag]; [self showTabVol];
    [[_owner menuSound] txProgress];
}

- (NSString *)layoutName:(NSString *)lid {
    for (NSDictionary *m in [SimulationState layoutCatalog]) if ([m[@"id"] isEqualToString:lid]) return m[@"name"] ?: lid;
    return @"ICU";
}

- (void)showRoot {
    [self clear];
    CGFloat y = [self header:@"similFranz Monitor" back:NULL];
    [self lab:CGRectMake(18, 40, _pw - 80, 18) text:[@"versione " stringByAppendingString:SFVersionShown()] color:MM_SUB font:[UIFont systemFontOfSize:13]];
    y += 10;
    __weak SFMonitorMenuPanel *me = self; __weak id<SFMonitorMenuHost> o = _owner;
    NSArray *peers = [_owner menuPeers];
    y = [self row:y title:@"Controller" sub:peers.count ? [@"collegato: " stringByAppendingString:[peers componentsJoinedByString:@", "]] : @"nessun controller collegato"
            color:MM_TEXT arrow:YES check:NO ident:@"MENU-CONTROLLER" action:^{ [me showController]; }];
    y = [self row:y title:@"Layout" sub:[self layoutName:[_owner menuLayoutShown]] color:MM_TEXT arrow:YES check:NO ident:@"MENU-LAYOUT" action:^{ [me showLayouts]; }];
    y = [self row:y title:@"Volumi" sub:@"allarmi, battiti, voce" color:MM_TEXT arrow:YES check:NO ident:@"MENU-VOLUMI" action:^{ [me close]; [o showVolumes]; }];
    y = [self tabletVolumeRow:y];
    y = [self row:y title:@"Informazioni e collegamenti" sub:@"regia web, PIN, rete del tablet, versione" color:MM_TEXT arrow:YES check:NO ident:@"MENU-RETI"
           action:^{ [me close]; [o showInfo]; }];
    y = [self row:y title:@"Aggiornamenti" sub:[[SFMonitorUpdater shared] menuSubtitle] color:MM_TEXT arrow:YES check:NO ident:@"MENU-AGGIORNAMENTI"
           action:^{ [me close]; [[SFMonitorUpdater shared] showMenu]; }];
    y = [self row:y title:@"Azzera lo scenario e spegni" sub:nil color:MM_RED arrow:NO check:NO ident:@"MENU-RESET" action:^{ [me close]; [o confirmResetScenario]; }];
    UILabel *v = [self lab:CGRectMake(18, y + 8, _pw - 36, 18) text:[NSString stringWithFormat:@"%@ · %@", SFMonitorName(), SFVersionShown()]
                     color:MM_SUB font:[UIFont systemFontOfSize:12]];
    v.adjustsFontSizeToFitWidth = YES; v.minimumScaleFactor = 0.7;
    [self fit:y + 36];
}

- (void)showController {
    [self clear];
    CGFloat y = [self header:@"Controller" back:@selector(showRoot)];
    NSArray *peers = [_owner menuPeers];
    UILabel *st = [self lab:CGRectMake(18, y + 4, _pw - 36, 26) text:peers.count ? [@"Collegato: " stringByAppendingString:[peers componentsJoinedByString:@", "]] : @"Nessun controller collegato"
                      color:peers.count ? MM_GREEN : MM_SUB font:[UIFont boldSystemFontOfSize:17]];
    st.adjustsFontSizeToFitWidth = YES; st.minimumScaleFactor = 0.6;
    y += 38;
    void (^info)(NSString *, NSString *, BOOL) = ^(NSString *label, NSString *value, BOOL big) {};
    NSArray *rows = @[@[@"Nome del monitor", SFMonitorName(), @NO], @[@"PIN", [_owner menuPin] ?: @"", @YES]];
    (void)info;
    for (NSArray *r in rows) {
        BOOL big = [r[2] boolValue];
        [self lab:CGRectMake(18, y, 130, 22) text:r[0] color:MM_SUB font:[UIFont systemFontOfSize:14]];
        UILabel *v = [self lab:CGRectMake(150, y - (big ? 6 : 0), _pw - 168, big ? 34 : 22) text:r[1] color:MM_TEXT
                          font:big ? ([UIFont fontWithName:@"Menlo-Bold" size:26] ?: [UIFont boldSystemFontOfSize:26]) : [UIFont boldSystemFontOfSize:15]];
        v.adjustsFontSizeToFitWidth = YES; v.minimumScaleFactor = 0.6;
        y += big ? 40 : 30;
    }
    UILabel *hint = [self lab:CGRectMake(18, y, _pw - 36, 58) text:@"Sul controller scegli questo monitor nell'elenco e inserisci il PIN. Il PIN cambia solo se lo rigeneri dal pannello completo."
                        color:MM_SUB font:[UIFont systemFontOfSize:13]];
    hint.numberOfLines = 3;
    y += 64;
    __weak SFMonitorMenuPanel *me = self; __weak id<SFMonitorMenuHost> o = _owner;
    y = [self row:y title:@"Rinomina, PIN e reti" sub:@"pannello completo dei collegamenti" color:MM_TEXT arrow:YES check:NO ident:@"MENU-PANNELLO"
           action:^{ [me close]; [o showInfo]; }];
    [self fit:y + 8];
}

- (NSArray<NSDictionary *> *)layoutsIn:(NSString *)cat {
    NSMutableArray *a = [NSMutableArray array];
    for (NSDictionary *m in [SimulationState layoutCatalog]) if ([SFCategoryOf(m) isEqualToString:cat]) [a addObject:m];
    return a;
}

- (void)showLayouts {
    [self clear];
    CGFloat y = [self header:@"Layout" back:@selector(showRoot)];
    NSString *cur = [_owner menuLayoutShown] ?: @"generic_icu";
    __weak SFMonitorMenuPanel *me = self;
    for (NSArray *ct in SFLayoutCategories()) {
        NSString *cat = ct[0], *title = ct[1];
        NSArray *list = [self layoutsIn:cat];
        NSDictionary *c = nil; for (NSDictionary *m in list) if ([m[@"id"] isEqualToString:cur]) c = m;
        NSString *sub;
        if (c) sub = [@"in uso: " stringByAppendingString:c[@"name"] ?: cur];
        else if (!list.count) sub = @"nessun layout";
        else { NSMutableArray *n = [NSMutableArray array]; for (NSDictionary *m in list) [n addObject:m[@"name"] ?: @""]; sub = [n componentsJoinedByString:@", "]; }
        y = [self row:y title:title sub:sub color:c ? MM_GREEN : MM_TEXT arrow:YES check:c != nil ident:[@"MENU-LC-" stringByAppendingString:cat]
               action:^{ [me showCategory:cat title:title]; }];
    }
    [self fit:y + 10];
}

- (void)showCategory:(NSString *)cat title:(NSString *)title {
    [self clear];
    CGFloat y = [self header:title back:@selector(showLayouts)];
    NSArray *list = [self layoutsIn:cat];
    if (!list.count) {
        UILabel *l = [self lab:CGRectMake(18, y + 6, _pw - 36, 48) text:SFLayoutCustomEmptyText color:MM_SUB font:[UIFont systemFontOfSize:15]];
        l.numberOfLines = 2; y += 62;
    }
    NSString *cur = [_owner menuLayoutShown] ?: @"generic_icu";
    __weak SFMonitorMenuPanel *me = self; __weak id<SFMonitorMenuHost> o = _owner;
    for (NSDictionary *m in list) {
        NSString *lid = m[@"id"]; BOOL isCur = [lid isEqualToString:cur];
        y = [self row:y title:m[@"name"] ?: lid sub:nil color:isCur ? MM_GREEN : MM_TEXT arrow:NO check:isCur ident:[@"MENU-L-" stringByAppendingString:lid]
               action:^{ [me close]; [o menuChooseLayout:lid]; }];
    }
    [self fit:y + 10];
}

// prove da Mac: tocco di una riga per identificativo (MENU-LAYOUT, MENU-LC-default, MENU-L-extrah, …)
- (BOOL)tapIdent:(NSString *)ident { void (^a)(void) = _rowActions[ident]; if (a) { a(); return YES; } return NO; }
@end

#pragma mark - Avvisi

void SFMenuToast(UIView *host, NSString *text, BOOL ok, double seconds, BOOL alert) {
    if (!host || !text.length) return;
    UIFont *f = [UIFont boldSystemFontOfSize:17];
    CGFloat w = MIN(MAX(520, host.bounds.size.width - 240), 60 + [text sizeWithAttributes:@{NSFontAttributeName: f}].width);
    if (alert) for (UIView *v in [host.subviews copy]) if (v.tag == SF_TOAST_TAG + 1) [v removeFromSuperview];
    NSInteger busy = 0; for (UIView *v in host.subviews) if (v.tag == SF_TOAST_TAG) busy++;
    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(floor((host.bounds.size.width - w) / 2), 10 + 48 * busy, w, 40)];
    t.tag = alert ? SF_TOAST_TAG + 1 : SF_TOAST_TAG;
    t.text = text; t.textAlignment = NSTextAlignmentCenter; t.font = f; t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.7;
    t.textColor = ok ? MM_GREEN : MM_TEXT;
    t.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.90]; t.layer.cornerRadius = 20; t.clipsToBounds = YES;
    t.layer.borderWidth = 1; t.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    if (alert) { t.textColor = [UIColor whiteColor]; t.backgroundColor = [UIColor colorWithRed:0.78 green:0.10 blue:0.10 alpha:0.96];
                 t.layer.borderColor = [UIColor colorWithRed:1.0 green:0.55 blue:0.55 alpha:0.9].CGColor; t.layer.borderWidth = 2; }
    t.alpha = alert ? 1 : 0; t.userInteractionEnabled = NO;
    [host addSubview:t];
    if (!alert) [UIView animateWithDuration:0.25 animations:^{ t.alpha = 1; }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.4 animations:^{ t.alpha = 0; } completion:^(BOOL d) { [t removeFromSuperview]; }];
    });
}

// 05/12 (rev. 2): la risposta resta finché non la si chiude: tasto «Ricevuto», da sola dopo 20 s, oppure toccando un punto
// qualsiasi del monitor. Quel tocco chiude SOLO l'avviso (un velo trasparente lo prende): non preme per sbaglio i tasti sotto.
@interface SFCentraleCatcher : UIView
@property (nonatomic, copy) void (^onTouch)(void);
@end
@implementation SFCentraleCatcher
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { if (self.onTouch) self.onTouch(); }
@end
@interface SFCentraleBox : UIView
@property (nonatomic, weak) UIView *catcher;
- (void)dismiss;
@end
@implementation SFCentraleBox
- (void)dismiss {
    UIView *c = self.catcher; [c removeFromSuperview];
    if (!self.superview || self.tag != SF_CENTRALE_TAG) return;
    self.tag = 0;            // già in chiusura: un secondo tocco non riparte
    [UIView animateWithDuration:0.25 animations:^{ self.alpha = 0; } completion:^(BOOL d) { [self removeFromSuperview]; }];
}
- (void)ricevuto { [self dismiss]; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { }      // un tocco sul testo non passa ai tasti sotto
@end

void SFCentraleDismiss(UIView *host) {
    for (UIView *v in [host.subviews copy]) if (v.tag == SF_CENTRALE_TAG) { if ([v isKindOfClass:[SFCentraleBox class]]) [(SFCentraleBox *)v dismiss]; else [v removeFromSuperview]; }
}
void SFCentraleTapOutside(UIView *host) { for (UIView *v in [host.subviews copy]) if ([v isKindOfClass:[SFCentraleCatcher class]]) { void (^t)(void) = ((SFCentraleCatcher *)v).onTouch; if (t) t(); } }
BOOL SFCentraleShown(UIView *host) { for (UIView *v in host.subviews) if ([v isKindOfClass:[SFCentraleBox class]] && v.tag == SF_CENTRALE_TAG) return YES; return NO; }

void SFCentraleBanner(UIView *host, NSString *reply) {
    if (!host) return;
    for (UIView *v in [host.subviews copy]) if (v.tag == SF_CENTRALE_TAG) [v removeFromSuperview];
    // 05/12: «decisione — indicazione libera»: la decisione grande, l'indicazione sotto (fino a 3 righe, mai troncata)
    NSString *note = nil; NSRange sep = [reply rangeOfString:@" — "];
    if (sep.location != NSNotFound) { note = [reply substringFromIndex:NSMaxRange(sep)]; reply = [reply substringToIndex:sep.location]; }
    CGFloat w = MIN(host.bounds.size.width - 120, 780), bw = 150, tw = w - 20 - bw - 20 - 16;
    UILabel *c = nil; CGFloat noteH = 0;
    if (note.length) {
        c = [[UILabel alloc] init]; c.text = note; c.numberOfLines = 0;
        c.textColor = [UIColor colorWithRed:0.86 green:1.0 blue:0.90 alpha:1]; c.textAlignment = NSTextAlignmentCenter; c.backgroundColor = [UIColor clearColor];
        for (CGFloat fs = 20; fs >= 14; fs -= 1) {          // più corto il testo, più grande: al massimo 3 righe
            c.font = [UIFont systemFontOfSize:fs];
            noteH = ceil([note boundingRectWithSize:CGSizeMake(tw, 1000) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName: c.font} context:nil].size.height);
            if (noteH <= ceil(c.font.lineHeight * 3) + 1) break;
        }
    }
    CGFloat h = note.length ? 92 + noteH + 12 : 92;
    SFCentraleCatcher *cat = [[SFCentraleCatcher alloc] initWithFrame:host.bounds];
    cat.tag = SF_CENTRALE_TAG; cat.backgroundColor = [UIColor clearColor]; cat.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    cat.accessibilityIdentifier = @"CENTRALE-FUORI";
    SFCentraleBox *box = [[SFCentraleBox alloc] initWithFrame:CGRectMake(floor((host.bounds.size.width - w) / 2), 14, w, h)];
    box.tag = SF_CENTRALE_TAG; box.catcher = cat; box.accessibilityIdentifier = @"CENTRALE";
    __weak SFCentraleBox *wb = box;
    cat.onTouch = ^{ [wb dismiss]; };
    box.backgroundColor = [UIColor colorWithRed:0.04 green:0.30 blue:0.16 alpha:0.97]; box.layer.cornerRadius = 16; box.clipsToBounds = YES;
    box.layer.borderWidth = 3; box.layer.borderColor = [UIColor colorWithRed:0.45 green:1.0 blue:0.65 alpha:1].CGColor;
    UILabel *a = [[UILabel alloc] initWithFrame:CGRectMake(20, 10, tw, 22)]; a.text = @"RISPOSTA DELLA CENTRALE OPERATIVA"; a.font = [UIFont boldSystemFontOfSize:15];
    a.textColor = [UIColor colorWithRed:0.62 green:1.0 blue:0.76 alpha:1]; a.textAlignment = NSTextAlignmentCenter; a.backgroundColor = [UIColor clearColor];
    a.adjustsFontSizeToFitWidth = YES; a.minimumScaleFactor = 0.8;
    UILabel *b = [[UILabel alloc] initWithFrame:CGRectMake(20, 34, tw, 48)]; b.text = reply; b.font = [UIFont boldSystemFontOfSize:30]; b.textColor = [UIColor whiteColor];
    b.textAlignment = NSTextAlignmentCenter; b.adjustsFontSizeToFitWidth = YES; b.minimumScaleFactor = 0.6; b.backgroundColor = [UIColor clearColor];
    [box addSubview:a]; [box addSubview:b];
    if (c) { c.frame = CGRectMake(20, 86, tw, noteH); [box addSubview:c]; }
    UIButton *ok = [UIButton buttonWithType:UIButtonTypeCustom];
    ok.frame = CGRectMake(w - 20 - bw, floor((h - 56) / 2), bw, 56); ok.accessibilityIdentifier = @"CENTRALE-RICEVUTO";
    [ok setTitle:@"Ricevuto" forState:UIControlStateNormal]; ok.titleLabel.font = [UIFont boldSystemFontOfSize:22];
    [ok setTitleColor:[UIColor colorWithRed:0.03 green:0.22 blue:0.11 alpha:1] forState:UIControlStateNormal];
    ok.backgroundColor = [UIColor colorWithRed:0.62 green:1.0 blue:0.76 alpha:1]; ok.layer.cornerRadius = 12;
    [ok addTarget:box action:@selector(ricevuto) forControlEvents:UIControlEventTouchUpInside];
    [box addSubview:ok];
    [host addSubview:cat]; [host addSubview:box];
    for (int k = 0; k < 3; k++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((0.5 * k + 0.25) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (wb.tag == SF_CENTRALE_TAG) wb.alpha = 0.35; });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((0.5 * k + 0.5) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (wb.tag == SF_CENTRALE_TAG) wb.alpha = 1; });
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [wb dismiss]; });
}
