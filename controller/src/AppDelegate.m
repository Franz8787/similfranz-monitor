// similFranz Controller — avvio dell'app e comandi di verifica via URL (simulafranz-controller://...).
#import "AppDelegate.h"
#import "CtlModel.h"
#import "CtlViewController.h"
#import "SFLog.h"
#import "CtlSound.h"
#import "CtlVolumeKeys.h"
#import "CtlUI.h"

@implementation AppDelegate { CtlModel *_model; CtlViewController *_vc; }

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    SFLog(@"avvio similFranz Controller %@", [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"]);
    application.idleTimerDisabled = YES;             // lo schermo resta acceso durante lo scenario
    [CtlSound prepare];                              // suono della scarica precaricato
    CtlThemeLoad();                                  // tema scuro (di serie) o chiaro, scelto dal menu ☰
    _model = [CtlModel new];
    _vc = [[CtlViewController alloc] initWithModel:_model];
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = CTL_BG;
    self.window.tintColor = CTL_TINT;
    self.window.rootViewController = _vc;
    [self.window makeKeyAndVisible];
    [_model start];
    [CtlVolumeKeys installWithModel:_model];        // tasti del volume: controller o monitor?
    return YES;
}
// cambio di tema dal menu ☰: si salva la scelta e la regia si ricostruisce subito con i colori nuovi (nessun riavvio).
// Lo stato del paziente sta nel modello (che resta); la nuova regia eredita dalla vecchia pannello aperto e modifiche in attesa.
- (void)applyTheme:(BOOL)light {
    if (light == CtlLight) return;
    CtlLight = light;
    [[NSUserDefaults standardUserDefaults] setObject:light ? @"light" : @"dark" forKey:@"sf_theme"];
    CtlViewController *old = _vc;
    [old retire];
    _vc = [[CtlViewController alloc] initWithModel:_model from:old];
    self.window.backgroundColor = CTL_BG; self.window.tintColor = CTL_TINT;
    [UIView transitionWithView:self.window duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowAnimatedContent
                    animations:^{ BOOL was = [UIView areAnimationsEnabled]; [UIView setAnimationsEnabled:NO]; self.window.rootViewController = self->_vc; [UIView setAnimationsEnabled:was]; }
                    completion:nil];
    [CtlVolumeKeys themeChanged];
    SFLog(@"tema %@", light ? @"chiaro" : @"scuro");
}
- (void)applicationDidEnterBackground:(UIApplication *)application { [_model suspend]; }
- (void)applicationDidBecomeActive:(UIApplication *)application { application.idleTimerDisabled = YES; [_model start]; }

- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url sourceApplication:(NSString *)src annotation:(id)ann {
    NSMutableDictionary *q = [NSMutableDictionary dictionary];
    for (NSString *kv in [url.query componentsSeparatedByString:@"&"]) {
        NSRange r = [kv rangeOfString:@"="];
        if (r.location != NSNotFound) q[[kv substringToIndex:r.location]] = [[kv substringFromIndex:r.location + 1] stringByRemovingPercentEncoding] ?: @"";
    }
    if ([url.host isEqualToString:@"volkey"]) { [CtlVolumeKeys debug:q]; return YES; }
    if (url.host.length) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self->_vc debug:url.host query:q]; });
    return YES;
}
@end

void CtlThemeSet(BOOL light) { [(AppDelegate *)[UIApplication sharedApplication].delegate applyTheme:light]; }
