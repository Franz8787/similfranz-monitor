#import "SFHomeKey.h"
#import "SFLog.h"
#import "SFMonitorMenu.h"
#import <dlfcn.h>

static const NSTimeInterval kSerie = 0.45;     // ogni pressione entro 0,45 s dalla precedente (stessa regola di Android)

// La pressione arriva dal modulo di SpringBoard (tweak/SFHomeTweak.m, Cydia Substrate) con una notifica Darwin:
// SpringBoard non consegna il tasto Home alle app non di sistema (SBSSetInterceptsMenuButtonForever ignorato, provato 05/12).
static void SFHomeNotify(CFNotificationCenterRef c, void *o, CFStringRef name, const void *obj, CFDictionaryRef info) {
    BOOL down = CFStringHasSuffix(name, CFSTR(".giu")), warn = CFStringHasSuffix(name, CFSTR(".avviso"));
    dispatch_async(dispatch_get_main_queue(), ^{
        if (warn) { [SFHomeKey exitWarning]; return; }
        if (down) [SFHomeKey physicalDown]; else [SFHomeKey physicalUp];
    });
}

@implementation SFHomeKey
static NSInteger sCount = 0;
static NSTimeInterval sLast = 0;
static BOOL sActive = NO;

+ (void)activate:(BOOL)on {
    if (sActive == on) return;
    sActive = on; sCount = 0;
    static BOOL reg = NO;
    if (!reg) { reg = YES;
        for (NSString *n in @[@"it.simulafranz.monitor.home.giu", @"it.simulafranz.monitor.home.su", @"it.simulafranz.monitor.home.avviso"])
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, SFHomeNotify,
                                            (__bridge CFStringRef)n, NULL, CFNotificationSuspensionBehaviorDeliverImmediately); }
}

+ (void)pressDown { }

+ (void)pressUp {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    sCount = (now - sLast <= kSerie) ? sCount + 1 : 1;
    sLast = now;
    NSInteger n = sCount;
    SFLog(@"tasto Home: pressione %ld", (long)n);
    if (n >= 3) {                                    // tre pressioni: Home normale
        sCount = 0;
        [self activate:NO];
        UIApplication *app = [UIApplication sharedApplication];
        SEL s = NSSelectorFromString(@"suspend");
        if ([app respondsToSelector:s]) ((void (*)(id, SEL))[app methodForSelector:s])(app, s);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((kSerie + 0.02) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (sCount == 1 && n == 1) { sCount = 0; [self shock]; }   // nessun'altra pressione: SCARICA
    });
}

// Il tasto fisico «preme» il tasto SCARICA a schermo come un dito (richiesta utente 05/12): giù (evidenziato e un po'
// rimpicciolito) per 0,18 s, poi su = la scarica, con le stesse regole del layout (spento / non carico: niente).
// Layout di dispositivo: _keys[@"SHOCK"]; ICU: tasto del cassetto DEFIB se aperto.
+ (UIControl *)shockButtonIn:(UIViewController *)vc {
    @try {
        UIView *alt = [vc valueForKey:@"_alt"];
        if (alt && !alt.hidden) {
            id keys = nil; @try { keys = [alt valueForKey:@"_keys"]; } @catch (NSException *e) {}
            id b = [keys isKindOfClass:[NSDictionary class]] ? keys[@"SHOCK"] : nil;
            return [b isKindOfClass:[UIControl class]] ? b : nil;
        }
        if ([[vc valueForKey:@"_drawerOpen"] boolValue]) {
            id d = [vc valueForKey:@"_drawer"];
            UIControl *aed = nil, *man = nil;
            @try { aed = [d valueForKey:@"_aedShock"]; man = [d valueForKey:@"_shockButton"]; } @catch (NSException *e) {}
            if (aed && !aed.hidden && aed.window) return aed;
            return man;
        }
    } @catch (NSException *e) {}
    return nil;
}

// Tasto fisico giù/su = dito giù/su sul tasto SCARICA a schermo, in tempo reale (05/12): scarica immediata al rilascio come
// col dito; con SYNC il layout arma alla pressione e scarica sull'onda R finché resta premuto (rilascio prima = annulla).
static __weak UIControl *sHeld = nil;
static CGAffineTransform sHeldT;
// seconda pressione ravvicinata: avviso rosso come su Android (la terza esce)
+ (void)exitWarning {
    if (!sActive) return;
    UIView *host = [UIApplication sharedApplication].keyWindow.rootViewController.view;
    if (host) SFMenuToast(host, @"Premi ancora Home per uscire dal monitor", NO, 1.5, YES);
    SFLog(@"tasto Home: avviso uscita");
}
+ (void)physicalDown {
    if (!sActive) { SFLog(@"tasto Home: giù ignorato (monitor non attivo)"); return; }
    UIControl *b = [self shockButtonIn:[UIApplication sharedApplication].keyWindow.rootViewController];
    if (!b || b.hidden || !b.window || !b.userInteractionEnabled) { sHeld = nil; SFLog(@"tasto Home: giù, tasto SCARICA non visibile"); return; }
    sHeld = b; sHeldT = b.transform;
    b.highlighted = YES;
    [UIView animateWithDuration:0.05 animations:^{ b.transform = CGAffineTransformScale(sHeldT, 0.93, 0.93); }];
    [b sendActionsForControlEvents:UIControlEventTouchDown];
    SFLog(@"tasto Home: giù su SCARICA");
}
+ (void)physicalUp {
    UIControl *b = sHeld; sHeld = nil;
    if (!b) { if (sActive) [self shock]; return; }       // nessun tasto visibile alla pressione: il layout decide
    [UIView animateWithDuration:0.08 animations:^{ b.transform = sHeldT; }];
    b.highlighted = NO;
    [b sendActionsForControlEvents:UIControlEventTouchUpInside];
    SFLog(@"tasto Home: su (rilascio SCARICA)");
}

+ (void)shock {
    UIViewController *vc = [UIApplication sharedApplication].keyWindow.rootViewController;
    @try {
        UIView *alt = [vc valueForKey:@"_alt"];
        if (alt && !alt.hidden && [alt respondsToSelector:@selector(tapKey:)]) {
            ((BOOL (*)(id, SEL, NSString *))[alt methodForSelector:@selector(tapKey:)])(alt, @selector(tapKey:), @"SHOCK");
            SFLog(@"tasto Home: SCARICA (tasto a schermo non visibile)"); return;
        }
    } @catch (NSException *e) {}
    SFLog(@"tasto Home: nessun tasto SCARICA a schermo");
}
@end

