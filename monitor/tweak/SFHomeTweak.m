// SimilFranz — modulo di SpringBoard (Cydia Substrate) per il tasto Home del monitor (richiesta utente 04-05/12/2026).
// SOLO con l'app it.simulafranz.monitor in primo piano e schermo sbloccato:
//   pressione   -> SUBITO notifica Darwin "it.simulafranz.monitor.home.giu", al rilascio "...home.su": l'app preme e
//                  rilascia il tasto SCARICA a schermo come un dito (scarica immediata; con SYNC si tiene premuto fino all'R)
//   2ª pressione entro 0,45 s dal rilascio precedente -> avviso rosso nell'app; 3ª -> Home normale. Più lento = si riparte da 1
// In ogni altro caso SpringBoard fa quello che fa sempre. Nessun altro comportamento toccato.
// Hook con il runtime ObjC (Substrate serve solo a caricare il modulo in SpringBoard). Se una classe o un metodo
// non c'è, il modulo non fa niente.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>

static NSString *const kMonitor = @"it.simulafranz.monitor";
static const double kSerie = 0.45;
static IMP sOrigDown, sOrigUp;
static void HLog(NSString *m) {            // registro breve in Caches (SpringBoard gira come mobile)
    NSString *p = @"/var/mobile/Library/Caches/SimilFranzHome.log";
    NSString *line = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], m];
    NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:p];
    if (!h) { [line writeToFile:p atomically:NO encoding:NSUTF8StringEncoding error:NULL]; return; }
    [h seekToEndOfFile]; [h writeData:[line dataUsingEncoding:NSUTF8StringEncoding]]; [h closeFile];
}
static BOOL sSwallowing = NO;            // la pressione in corso è nostra (giù e su vanno insieme)
static NSInteger sCount = 0;
static CFAbsoluteTime sLast = 0;

static BOOL MonitorInFront(void) {
    @try {
        Class lsm = NSClassFromString(@"SBLockScreenManager");
        id m = [lsm respondsToSelector:@selector(sharedInstance)] ? [lsm performSelector:@selector(sharedInstance)] : nil;
        if (m && [m respondsToSelector:@selector(isUILocked)] && ((BOOL (*)(id, SEL))objc_msgSend)(m, @selector(isUILocked))) return NO;
        id sb = [UIApplication sharedApplication];
        SEL fs = NSSelectorFromString(@"_accessibilityFrontMostApplication");
        if (![sb respondsToSelector:fs]) return NO;
        id app = ((id (*)(id, SEL))objc_msgSend)(sb, fs);
        NSString *bid = [app respondsToSelector:@selector(bundleIdentifier)] ? [app performSelector:@selector(bundleIdentifier)] : nil;
        return [bid isEqualToString:kMonitor];
    } @catch (NSException *e) { return NO; }
}

static void GoHome(void) {
    Class c = NSClassFromString(@"SBUIController");
    id ui = [c respondsToSelector:@selector(sharedInstance)] ? [c performSelector:@selector(sharedInstance)] : nil;
    SEL s = NSSelectorFromString(@"clickedMenuButton");
    if ([ui respondsToSelector:s]) ((void (*)(id, SEL))objc_msgSend)(ui, s);
}

static BOOL sForwarded = NO;             // questa pressione è stata girata all'app (giù inviato)

static void HookDown(id self, SEL _cmd, void *event) {
    if (!MonitorInFront()) { sSwallowing = NO; ((void (*)(id, SEL, void *))sOrigDown)(self, _cmd, event); return; }
    sSwallowing = YES;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    sCount = (now - sLast <= kSerie) ? sCount + 1 : 1;
    HLog([NSString stringWithFormat:@"pressione %ld", (long)sCount]);
    sForwarded = (sCount == 1);
    if (sForwarded) notify_post("it.simulafranz.monitor.home.giu");
    else if (sCount == 2) notify_post("it.simulafranz.monitor.home.avviso");   // come Android: «Premi ancora Home per uscire»
}

static void HookUp(id self, SEL _cmd, void *event) {
    if (!sSwallowing) { ((void (*)(id, SEL, void *))sOrigUp)(self, _cmd, event); return; }
    sSwallowing = NO;
    sLast = CFAbsoluteTimeGetCurrent();
    if (sForwarded) { sForwarded = NO; notify_post("it.simulafranz.monitor.home.su"); }
    if (sCount >= 3) { sCount = 0; GoHome(); }
}

__attribute__((constructor)) static void SFHomeTweakInit(void) {
    @autoreleasepool {
        if (![[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.springboard"]) return;
        Class sb = NSClassFromString(@"SpringBoard");
        Method d = class_getInstanceMethod(sb, NSSelectorFromString(@"_menuButtonDown:"));
        Method u = class_getInstanceMethod(sb, NSSelectorFromString(@"_menuButtonUp:"));
        if (!d || !u) { HLog(@"metodi assenti, modulo inattivo"); return; }
        sOrigDown = method_setImplementation(d, (IMP)HookDown);
        sOrigUp = method_setImplementation(u, (IMP)HookUp);
        HLog(@"attivo");
    }
}
