#import "CtlUpdater.h"
#import "CtlModel.h"
#import "CtlSheet.h"
#import "CtlUI.h"
#import "SFLink.h"
#import "SFLog.h"
#import "SFNetUpdate.h"
#import "SFUpdate.h"
#ifdef SF_UPDATE_TEST_URL
#include <notify.h>
#endif

// -[CtlModel headers] (PIN e identità del controller per l'API del monitor) non è nell'intestazione: lo si dichiara qui
@interface CtlModel (CtlUpdaterHeaders)
- (NSDictionary *)headers;
@end

static NSString *const kDefaultRepo = @"Franz8787/similfranz-monitor";     // repository pubblica (se nessun monitor l'ha mai detta)
static NSString *MyVersion(void) { return [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"0"; }
static NSString *MyHelper(void) { return @"/usr/libexec/similfranz-controller-aggiorna"; }
static NSMutableArray *_pending;                  // voci proposte, in attesa del tocco su «Aggiorna»
static NSDictionary *Names(void) { return @{@"monitor": @"Monitor", @"controller": @"questo controller", @"pocket": @"Pocket (iPod)"}; }

// Pannello di avanzamento nel tema del controller (carta, testo, barra)
@interface CtlUpdProgress : UIView
@property (nonatomic, strong) UILabel *text;
@property (nonatomic, strong) UIProgressView *bar;
@property (nonatomic, copy) void (^onCancel)(void);
@end
@implementation CtlUpdProgress
- (instancetype)initOn:(UIView *)host {
    if ((self = [super initWithFrame:host.bounds])) {
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
        UIView *c = [[UIView alloc] initWithFrame:CGRectMake((host.bounds.size.width - 480) / 2, (host.bounds.size.height - 190) / 2, 480, 190)];
        c.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
        c.backgroundColor = CTL_CARD; c.layer.cornerRadius = 14; c.layer.borderWidth = 1; c.layer.borderColor = CTL_LINE.CGColor;
        [self addSubview:c];
        UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(24, 18, 432, 26)];
        t.text = @"Aggiornamento"; t.font = [UIFont boldSystemFontOfSize:20]; t.textColor = CTL_INK; [c addSubview:t];
        _text = [[UILabel alloc] initWithFrame:CGRectMake(24, 50, 432, 48)];
        _text.numberOfLines = 2; _text.font = [UIFont systemFontOfSize:15]; _text.textColor = CTL_INK2; [c addSubview:_text];
        _bar = [[UIProgressView alloc] initWithFrame:CGRectMake(24, 108, 432, 4)];
        _bar.progressTintColor = CTL_TINT; _bar.trackTintColor = CTL_CARD2; [c addSubview:_bar];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(480 - 24 - 120, 130, 120, 48); [b setTitle:@"Annulla" forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:17]; [b setTitleColor:CTL_TINT forState:UIControlStateNormal];
        b.accessibilityIdentifier = @"upd.annulla";
        [b addTarget:self action:@selector(cancelTap) forControlEvents:UIControlEventTouchUpInside]; [c addSubview:b];
    }
    return self;
}
- (void)cancelTap { if (self.onCancel) self.onCancel(); [self removeFromSuperview]; }
@end

@implementation CtlUpdater {
    __weak CtlModel *_model;
    SFNetUpdater *_net;
    CtlUpdProgress *_prog;
    BOOL _busy;
    NSDictionary *_mon;          // risposta di GET /api/v1/update del monitor collegato (nil = nessuno o vecchio)
}

+ (instancetype)shared { static CtlUpdater *u; static dispatch_once_t once; dispatch_once(&once, ^{ u = [self new]; }); return u; }

+ (void)load {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *n) { [[CtlUpdater shared] appStarted]; }];
}

// il controller della regia tiene il modello in _m: preso con KVC per non toccare AppDelegate
- (CtlModel *)findModel {
    if (_model) return _model;
    UIViewController *vc = [UIApplication sharedApplication].keyWindow.rootViewController;
    @try { id m = [vc valueForKey:@"m"]; if ([m isKindOfClass:[CtlModel class]]) _model = m; } @catch (NSException *e) { }
    return _model;
}

- (void)appStarted {
    [SFNetUpdate confirmStartupForApp:@"controller" version:MyVersion() after:8];
    NSString *esito = [SFNetUpdate takeOutcomeForApp:@"controller"];
    __weak CtlUpdater *me = self;
    if (esito) {
        SFLog(@"aggiornamento, esito: %@", esito);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            BOOL ok = [esito hasPrefix:@"ok"];
            [me message:ok ? @"Controller aggiornato" : @"Aggiornamento non riuscito"
                   text:ok ? [NSString stringWithFormat:@"Ora è installata la versione %@.", MyVersion()] : [[esito componentsSeparatedByString:@": "] lastObject]];
        });
    }
    // controllo automatico 30 s dopo l'avvio, poi ogni 30 minuti finché quello del giorno non riesce (lastCheck solo se riesce)
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [me autoCheck];
        [NSTimer scheduledTimerWithTimeInterval:30 * 60 target:me selector:@selector(autoCheck) userInfo:nil repeats:YES];
    });
#ifdef SF_UPDATE_TEST_URL
    // build di prova: «controlla adesso» da Mac (notifyutil -p / tests) senza toccare lo schermo
    int tok; notify_register_dispatch("it.simulafranz.controller.controlla-aggiornamenti", &tok, dispatch_get_main_queue(), ^(int t) {
        CtlUpdater *s = me; [s checkWithModel:[s findModel] interactive:YES];
    });
    notify_register_dispatch("it.simulafranz.controller.aggiorna", &tok, dispatch_get_main_queue(), ^(int t) {
        [[CtlSheet current] dismiss]; [me runPending];         // come il tocco su «Aggiorna»
    });
#endif
}

- (void)autoCheck {
    CtlModel *m = [self findModel];
    if (_busy || [CtlSheet current] || ![SFNetUpdate shouldAutoCheckLast:[SFNetUpdate lastCheck] now:[NSDate date] scenarioRunning:[self scenarioRunning:m]]) return;
    [self checkWithModel:m interactive:NO];
}

#pragma mark - stato

- (BOOL)scenarioRunning:(CtlModel *)m {
    if ([_mon[@"scenario_running"] boolValue]) return YES;
    NSDictionary *st = m.state;
    return [st[@"scenario_started"] boolValue] && ![st[@"scenario_ended"] boolValue];
}
- (BOOL)connected:(CtlModel *)m { return m.link.state == SFLinkConnected && m.stage == CtlStageReady; }

- (NSString *)edition { return [[NSUserDefaults standardUserDefaults] stringForKey:@"CtlUpdEdition"] ?: @"pubblica"; }
- (NSString *)repo {
    NSString *r = [[NSUserDefaults standardUserDefaults] stringForKey:@"CtlUpdRepo"];
    return r ?: [[NSBundle mainBundle] objectForInfoDictionaryKey:@"SFUpdateRepo"] ?: kDefaultRepo;
}

// chiede al monitor collegato versione, edizione e repository; done sul main thread (b = nil: nessun monitor o vecchio)
- (void)askMonitor:(CtlModel *)m done:(void (^)(NSDictionary *b))done {
    if (![self connected:m]) { done(nil); return; }
    [m.link request:@"GET" path:@"/api/v1/update" headers:[m headers] body:nil completion:^(NSInteger status, NSDictionary *b) {
        if (status != 200 || ![b isKindOfClass:[NSDictionary class]]) { done(nil); return; }
        NSString *ed = b[@"edition"], *repo = b[@"repo"];
        if ([@[@"pubblica", @"privata"] containsObject:ed ?: @""] && [SFNetUpdate validRepo:repo]) {
            NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
            [d setObject:ed forKey:@"CtlUpdEdition"]; [d setObject:repo forKey:@"CtlUpdRepo"];
        }
        done(b);
    }];
}

#pragma mark - interfaccia

- (void)message:(NSString *)title text:(NSString *)text {
    [_prog removeFromSuperview]; _prog = nil;
    CtlSheet *a = [CtlSheet confirm:title message:text];
    a.hasCancel = NO;
    [a addTitle:@"OK" style:CtlSheetNormal handler:nil];
    [a present];
}

- (void)progress:(NSString *)text fraction:(double)f {
    if (!_prog) {
        UIView *host = [UIApplication sharedApplication].keyWindow;
        _prog = [[CtlUpdProgress alloc] initOn:host];
        __weak CtlUpdater *me = self;
        _prog.onCancel = ^{ CtlUpdater *s = me; if (s) { s->_prog = nil; [s stop]; } };
        [host addSubview:_prog];
    }
    _prog.text.text = text; _prog.bar.hidden = f < 0; _prog.bar.progress = (float)MAX(0, f);
}

- (void)stop { _busy = NO; [_net cancel]; _net = nil; _pending = nil; [_prog removeFromSuperview]; _prog = nil; }

- (void)showMenuWithModel:(CtlModel *)model {
    _model = model;
    __weak CtlUpdater *me = self;
    [self askMonitor:model done:^(NSDictionary *b) {
        CtlUpdater *s = me; if (!s) return;
        s->_mon = b;
        BOOL priv = [[s edition] isEqualToString:@"privata"];
        NSDate *d = [SFNetUpdate lastCheck]; NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"d/M HH:mm";
        NSString *msg = [NSString stringWithFormat:@"Controller %@%@. Fonte: %@ (edizione %@ del monitor). %@%@",
            MyVersion(), b ? [NSString stringWithFormat:@" · monitor %@", b[@"version"]] : @"", [s repo], [s edition],
            d ? [@"Ultimo controllo " stringByAppendingString:[f stringFromDate:d]] : @"Mai controllato",
            [SFNetUpdate isTestBuild] ? @" · BUILD DI PROVA (server finto)" : @""];
        CtlSheet *a = [CtlSheet actions:@"Aggiornamenti" message:msg];
        [a addTitle:@"Controlla aggiornamenti" style:CtlSheetNormal handler:^{ [me checkWithModel:model interactive:YES]; }];
        if (priv) [a addTitle:[SFNetUpdate savedToken] ? @"Cambia la chiave della repository privata" : @"Inserisci la chiave della repository privata"
                        style:CtlSheetNormal handler:^{ [me askToken:model]; }];
        a.cancelTitle = @"Chiudi";
        [a present];
    }];
}

- (void)askToken:(CtlModel *)model {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Chiave della repository privata"
        message:[NSString stringWithFormat:@"Token GitHub di SOLA LETTURA (Contents: Read-only) per %@. Resta solo su questo iPad. Vuoto = cancella.", [self repo]]
        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t) {
        t.placeholder = @"github_pat_…"; t.secureTextEntry = YES;
        t.autocorrectionType = UITextAutocorrectionTypeNo; t.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    __weak CtlUpdater *me = self; __weak UIAlertController *wa = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Annulla" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Salva e controlla" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [SFNetUpdate saveToken:wa.textFields.firstObject.text];
        if ([SFNetUpdate savedToken]) [me checkWithModel:model interactive:YES];
    }]];
    UIViewController *top = [UIApplication sharedApplication].keyWindow.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    [top presentViewController:a animated:YES completion:nil];
}

#pragma mark - controllo

- (void)checkWithModel:(CtlModel *)model interactive:(BOOL)interactive {
    if (_busy) return;
    if (model) _model = model;
    if (![SFUpdate installerAvailable:MyHelper()]) {
        if (interactive) [self message:@"Aggiornamenti" text:@"Questa installazione non ha l'aiutante di installazione: aggiorna una volta dal computer."];
        return;
    }
    _busy = YES;
    if (interactive) [self progress:@"Controllo su GitHub…" fraction:-1];
    __weak CtlUpdater *me = self;
    [self askMonitor:_model done:^(NSDictionary *b) {
        CtlUpdater *s = me; if (!s || !s->_busy) return;
        s->_mon = b;
        if ([s scenarioRunning:s->_model]) {
            [s stop];
            if (interactive) [s message:@"Aggiornamento rimandato" text:@"C'è uno scenario avviato. Finisci o azzera lo scenario, poi controlla di nuovo."];
            return;
        }
        if ([[s edition] isEqualToString:@"privata"] && ![SFNetUpdate savedToken] && !interactive) { [s stop]; return; }
        s->_net = [[SFNetUpdater alloc] initWithRepo:[s repo] edition:[s edition] token:[SFNetUpdate savedToken]];
        [s->_net fetchManifest:^(NSDictionary *m, NSString *err) {
            CtlUpdater *t = me; if (!t || !t->_busy) return;
            if (!m) {
                SFLog(@"aggiornamenti: controllo non riuscito: %@", err);
                [t stop];
                if (interactive) [t message:@"Aggiornamenti" text:err];      // automatico: MAI avvisi, solo il registro; si riprova fra 30 min
                return;
            }
            [SFNetUpdate setLastCheck:[NSDate date]];
            [t offerFrom:m interactive:interactive];
        }];
    }];
}

- (void)offerFrom:(NSDictionary *)m interactive:(BOOL)interactive {
    NSMutableArray *todo = [NSMutableArray array]; NSString *why = nil;
    NSDictionary *mon = _mon;
    BOOL canCarry = mon && [mon[@"upload"] boolValue];
    NSString *ios = [SFNetUpdate iosVersion];
    // ordine: Pocket e monitor (portati sul collegamento), poi questo controller (che si riavvia)
    if (canCarry) {
        NSString *pv = mon[@"packages"][@"it.simulafranz.pocket"];
        NSDictionary *e = [SFNetUpdate offerIn:m app:@"pocket" edition:[self edition] installed:pv ios:nil reason:&why];
        if (e) [todo addObject:@{@"app": @"pocket", @"entry": e, @"have": pv ?: @""}];
        if ([mon[@"installer"] boolValue] && [mon[@"edition"] isEqualToString:[self edition]]) {
            e = [SFNetUpdate offerIn:m app:@"monitor" edition:[self edition] installed:mon[@"version"] ios:nil reason:&why];
            if (e) [todo addObject:@{@"app": @"monitor", @"entry": e, @"have": mon[@"version"] ?: @""}];
        }
    }
    NSDictionary *mine = [SFNetUpdate offerIn:m app:@"controller" edition:[self edition] installed:MyVersion() ios:ios reason:&why];
    if (mine) [todo addObject:@{@"app": @"controller", @"entry": mine, @"have": MyVersion()}];
    SFLog(@"aggiornamenti: %@ -> %lu da scaricare (monitor %@)", m[@"release"], (unsigned long)todo.count, mon ? @"collegato" : @"assente");
    if (!todo.count) {
        [self stop];
        if (interactive) [self message:@"Tutto aggiornato" text:[NSString stringWithFormat:@"Controller %@%@: è l'ultima versione pubblicata (%@).",
                                                                  MyVersion(), mon ? [NSString stringWithFormat:@", monitor %@", mon[@"version"]] : @"", m[@"release"] ?: @"?"]];
        return;
    }
    [_prog removeFromSuperview]; _prog = nil;
    NSMutableString *t = [NSMutableString string];
    NSDictionary *first = mine ?: [todo.lastObject objectForKey:@"entry"];
    if ([first[@"notes"] length]) [t appendFormat:@"%@\n\n", first[@"notes"]];
    for (NSDictionary *it in todo)
        [t appendFormat:@"• %@: %@ → %@\n", Names()[it[@"app"]], [it[@"have"] length] ? it[@"have"] : @"—", it[@"entry"][@"version"]];
    if (!canCarry) [t appendString:@"\n(Il monitor non è collegato: lo aggiorna lui stesso, o questo controller al prossimo collegamento.)"];
    [t appendString:@"\nIl monitor e il controller si chiudono e si riaprono da soli."];
    _pending = todo;
    CtlSheet *a = [CtlSheet confirm:[NSString stringWithFormat:@"Aggiornamento disponibile %@", first[@"version"] ?: m[@"release"]] message:t];
    a.cancelTitle = @"Più tardi";
    __weak CtlUpdater *me = self;
    a.onCancel = ^{ [me stop]; };
    a.idPrefix = @"upd";
    [a addTitle:@"Aggiorna" style:CtlSheetNormal handler:^{ [me runPending]; }];
    [a present];
}

#pragma mark - scaricamento, trasporto, installazione

- (void)runPending {
    NSMutableArray *todo = [_pending mutableCopy]; _pending = nil;
    if (todo.count && _busy) [self run:todo];
}

- (void)run:(NSMutableArray *)todo {
    if (!_busy) return;
    NSDictionary *it = todo.firstObject;
    if (!it) { [self stop]; [self message:@"Fatto" text:@"Aggiornamento completato."]; return; }
    [todo removeObjectAtIndex:0];
    NSString *app = it[@"app"], *name = Names()[app], *ver = it[@"entry"][@"version"];
    __weak CtlUpdater *me = self;
    __block NSInteger lastPct = -1;
    [self progress:[NSString stringWithFormat:@"Scarico %@ %@…", name, ver] fraction:0];
    [_net download:it[@"entry"] installed:it[@"have"] progress:^(double f) {
        CtlUpdater *s = me; NSInteger pct = (NSInteger)(f * 100);
        if (s && pct != lastPct) { lastPct = pct; [s progress:[NSString stringWithFormat:@"Scarico %@ %@ da GitHub: %ld%%", name, ver, (long)pct] fraction:f * 0.5]; }
    } done:^(NSData *deb, NSString *err) {
        CtlUpdater *s = me; if (!s || !s->_busy) return;
        if (!deb) { SFLog(@"aggiornamenti: %@ %@ NON scaricato: %@", name, ver, err); [s stop]; [s message:@"Aggiornamento non riuscito" text:[NSString stringWithFormat:@"%@ %@: %@", name, ver, err]]; return; }
        SFLog(@"aggiornamenti: %@ %@ scaricato e controllato", name, ver);
        if ([app isEqualToString:@"controller"]) {
            [s progress:@"Installazione: il controller si chiude e si riapre da solo…" fraction:1];
            NSString *e2 = nil;
            NSString *v = [SFUpdate installDeb:deb package:@"it.simulafranz.controller" debPath:@"/var/mobile/Library/Caches/similfranz-aggiornamento-controller.deb"
                                        helper:MyHelper() error:&e2];
            if (!v) { [s stop]; [s message:@"Aggiornamento non riuscito" text:e2]; }
            return;
        }
        [s carry:deb package:it[@"entry"][@"package"] name:name version:ver then:^(NSString *e3) {
            CtlUpdater *t = me; if (!t || !t->_busy) return;
            if (e3) { [t stop]; [t message:@"Aggiornamento non riuscito" text:[NSString stringWithFormat:@"%@ %@: %@", name, ver, e3]]; return; }
            [t run:todo];
        }];
    }];
}

// porta il pacchetto al monitor sul collegamento diretto, a pezzi di 32 KB
- (void)carry:(NSData *)deb package:(NSString *)pkg name:(NSString *)name version:(NSString *)ver then:(void (^)(NSString *err))then {
    CtlModel *m = _model;
    if (![self connected:m]) { then(@"il monitor non è più collegato"); return; }
    NSString *sha = [SFNetUpdate sha256Hex:deb];
    __weak CtlUpdater *me = self;
    __block void (^next)(NSUInteger);
    __block NSInteger tries = 0;
    void (^step)(NSUInteger) = ^(NSUInteger off) {
        CtlUpdater *s = me; if (!s || !s->_busy) { next = nil; return; }
        NSUInteger len = MIN((NSUInteger)32768, deb.length - off);
        NSDictionary *body = @{@"package": pkg, @"size": @(deb.length), @"sha256": sha, @"offset": @(off),
                               @"data": [[deb subdataWithRange:NSMakeRange(off, len)] base64EncodedStringWithOptions:0]};
        [m.link request:@"POST" path:@"/api/v1/update/upload" headers:[m headers] body:body completion:^(NSInteger status, NSDictionary *b) {
            CtlUpdater *t = me; if (!t || !t->_busy) { next = nil; return; }
            if (status == 202) { next = nil; [t progress:[NSString stringWithFormat:@"Il monitor si sta aggiornando alla %@ e si riapre da solo…", ver] fraction:1];
                                 dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ then(nil); }); return; }
            if (status == 200 && off + len >= deb.length) { next = nil; then(nil); return; }   // Pocket conservato sul monitor
            if (status == 200) { tries = 0; [t progress:[NSString stringWithFormat:@"Passo %@ %@ al monitor: %lu%%", name, ver, (unsigned long)((off + len) * 100 / deb.length)]
                                                fraction:0.5 + 0.5 * (double)(off + len) / deb.length];
                                 next(off + len); return; }
            if (status == 409 && b[@"expected"] && tries < 3) { tries++; next((NSUInteger)[b[@"expected"] unsignedLongLongValue]); return; }
            if (status == 0 && tries < 3) { tries++; next(off); return; }
            next = nil;
            then(b[@"error"] ?: (status == 0 ? @"il monitor non risponde" : [NSString stringWithFormat:@"errore %ld", (long)status]));
        }];
    };
    next = step;
    step(0);
}
@end
