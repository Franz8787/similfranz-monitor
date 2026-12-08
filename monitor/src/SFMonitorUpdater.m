#import "SFMonitorUpdater.h"
#import "SFNetUpdate.h"
#import "SFUpdate.h"
#import "SFLog.h"
#import "APIController.h"

static NSString *const kHelper = @"/usr/libexec/similfranz-monitor-aggiorna";
static NSDictionary *Names(void) { return @{@"monitor": @"Monitor", @"controller": @"Controller iPad", @"pocket": @"Pocket (iPod)"}; }

@implementation SFMonitorUpdater {
    SFNetUpdater *_net;
    UIAlertController *_progressAlert, *_offerAlert;
    NSArray *_pending;               // voci proposte in attesa di «Aggiorna»
    BOOL _busy;
}

+ (instancetype)shared { static SFMonitorUpdater *u; static dispatch_once_t once; dispatch_once(&once, ^{ u = [self new]; }); return u; }

- (BOOL)isPrivate { return [_edition isEqualToString:@"privata"]; }

- (UIViewController *)top {
    UIViewController *vc = [UIApplication sharedApplication].keyWindow.rootViewController;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) vc = vc.presentedViewController;
    return vc;
}

- (void)show:(UIAlertController *)a {
    UIViewController *t = [self top];
    if ([t isKindOfClass:[UIAlertController class]]) {          // un altro avviso aperto: lo si chiude prima
        UIViewController *p = t.presentingViewController;
        [t dismissViewControllerAnimated:NO completion:^{ [p presentViewController:a animated:YES completion:nil]; }];
        return;
    }
    [t presentViewController:a animated:YES completion:nil];
}

- (void)message:(NSString *)title text:(NSString *)text {
    [self closeProgress:^{
        UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [self show:a];
    }];
}

- (void)progress:(NSString *)text {
    if (_progressAlert) { _progressAlert.message = text; return; }
    _progressAlert = [UIAlertController alertControllerWithTitle:@"Aggiornamento" message:text preferredStyle:UIAlertControllerStyleAlert];
    __weak SFMonitorUpdater *me = self;
    [_progressAlert addAction:[UIAlertAction actionWithTitle:@"Annulla" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) {
        SFMonitorUpdater *s = me; if (!s) return;
        s->_progressAlert = nil; [s->_net cancel]; s->_net = nil; s->_busy = NO;
    }]];
    [self show:_progressAlert];
}

- (void)closeProgress:(void (^)(void))then {
    UIAlertController *p = _progressAlert; _progressAlert = nil;
    if (p.presentingViewController) [p.presentingViewController dismissViewControllerAnimated:NO completion:then];
    else if (then) then();
}

#pragma mark - avvio

- (void)appStarted {
    [SFNetUpdate confirmStartupForApp:@"monitor" version:_version after:8];      // l'aiutante aspetta questo per non tornare indietro
    NSString *esito = [SFNetUpdate takeOutcomeForApp:@"monitor"];
    __weak SFMonitorUpdater *me = self;
    if (esito) {
        SFLog(@"aggiornamento, esito: %@", esito);
        BOOL ok = [esito hasPrefix:@"ok"];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [me message:ok ? @"Monitor aggiornato" : @"Aggiornamento non riuscito"
                   text:ok ? [NSString stringWithFormat:@"Ora è installata la versione %@.", me.version]
                           : [[esito componentsSeparatedByString:@": "] lastObject]];
        });
    }
    // controllo automatico 25 s dopo l'avvio e poi ogni 30 minuti finché quello del giorno non riesce (lastCheck si scrive solo se riesce)
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [me autoCheck];
        [NSTimer scheduledTimerWithTimeInterval:30 * 60 target:me selector:@selector(autoCheck) userInfo:nil repeats:YES];
    });
}

- (void)autoCheck {
    if (_busy || ![SFNetUpdate shouldAutoCheckLast:[SFNetUpdate lastCheck] now:[NSDate date] scenarioRunning:[_api scenarioRunning]]) return;
    if ([self isPrivate] && ![SFNetUpdate savedToken]) return;                 // privata senza chiave: niente controllo silenzioso
    if ([self top].presentedViewController || [[self top] isKindOfClass:[UIAlertController class]]) return;   // un avviso aperto: si riprova dopo
    [self checkInteractive:NO];
}

#pragma mark - menu

- (NSString *)menuSubtitle {
    NSDate *d = [SFNetUpdate lastCheck];
    NSString *last = @"mai controllato";
    if (d) {
        NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"d/M HH:mm";
        last = [@"ultimo controllo " stringByAppendingString:[f stringFromDate:d]];
    }
    if ([self isPrivate] && ![SFNetUpdate savedToken]) return @"edizione privata · manca la chiave";
    if ([self isPrivate]) return [@"privata · " stringByAppendingString:last];
    return [@"da GitHub · " stringByAppendingString:last];
}

- (void)showMenu {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Aggiornamenti"
        message:[NSString stringWithFormat:@"similFranz Monitor %@, edizione %@.\nFonte: %@%@", _version, _edition, _repo.length ? _repo : @"non indicata",
                 [SFNetUpdate isTestBuild] ? @"\nBUILD DI PROVA (server finto)" : @""]
        preferredStyle:UIAlertControllerStyleAlert];
    __weak SFMonitorUpdater *me = self;
    [a addAction:[UIAlertAction actionWithTitle:@"Controlla aggiornamenti" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [me checkInteractive:YES]; }]];
    if ([self isPrivate])
        [a addAction:[UIAlertAction actionWithTitle:[SFNetUpdate savedToken] ? @"Cambia la chiave della repository" : @"Inserisci la chiave della repository"
                                              style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [me askToken]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Chiudi" style:UIAlertActionStyleCancel handler:nil]];
    [self show:a];
}

- (void)askToken {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Chiave della repository privata"
        message:[NSString stringWithFormat:@"Token GitHub di SOLA LETTURA (Contents: Read-only) per %@. Resta solo su questo iPad. Vuoto = cancella.", _repo]
        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t) {
        t.placeholder = @"github_pat_…"; t.secureTextEntry = YES;
        t.autocorrectionType = UITextAutocorrectionTypeNo; t.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    __weak SFMonitorUpdater *me = self; __weak UIAlertController *wa = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Annulla" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Salva e controlla" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [SFNetUpdate saveToken:wa.textFields.firstObject.text];
        if ([SFNetUpdate savedToken]) [me checkInteractive:YES];
    }]];
    [self show:a];
}

#pragma mark - controllo e installazione

- (void)checkInteractive:(BOOL)interactive {
    if (_busy) return;
    if ([_api scenarioRunning]) {
        if (interactive) [self message:@"Aggiornamento rimandato" text:@"C'è uno scenario avviato. Finisci o azzera lo scenario, poi controlla di nuovo."];
        return;
    }
    if (![SFUpdate installerAvailable:kHelper]) {
        if (interactive) [self message:@"Aggiornamenti" text:@"Questa installazione non ha l'aiutante di installazione: aggiorna una volta dal computer."];
        return;
    }
    _busy = YES;
    if (interactive) [self progress:@"Controllo su GitHub…"];
    _net = [[SFNetUpdater alloc] initWithRepo:_repo edition:_edition token:[SFNetUpdate savedToken]];
    __weak SFMonitorUpdater *me = self;
    [_net fetchManifest:^(NSDictionary *m, NSString *err) {
        SFMonitorUpdater *s = me; if (!s || !s->_busy) return;
        if (!m) {
            SFLog(@"aggiornamenti: controllo non riuscito: %@", err);
            s->_busy = NO; [s->_net cancel]; s->_net = nil;
            // controllo automatico: MAI avvisi a schermo, solo il registro; si riprova al giro successivo (fra 30 min)
            if (interactive) [s message:@"Aggiornamenti" text:err]; else [s closeProgress:nil];
            return;
        }
        [SFNetUpdate setLastCheck:[NSDate date]];
        NSMutableArray *todo = [NSMutableArray array]; NSString *why = nil;
        NSDictionary *stored = [s.api storedPackages];
        for (NSString *app in @[@"controller", @"pocket", @"monitor"]) {      // il monitor per ultimo: si riavvia
            NSString *have = [app isEqualToString:@"monitor"] ? s.version : stored[[SFNetUpdate packageForApp:app]];
            NSDictionary *e = [SFNetUpdate offerIn:m app:app edition:s.edition installed:have ios:[SFNetUpdate iosVersion] reason:&why];
            if (e) [todo addObject:@{@"app": app, @"entry": e, @"have": have ?: @""}];
        }
        SFLog(@"aggiornamenti: %@ -> %lu da scaricare", m[@"release"], (unsigned long)todo.count);
        if (!todo.count) {
            s->_busy = NO; [s->_net cancel]; s->_net = nil;
            if (interactive) [s message:@"Tutto aggiornato" text:[NSString stringWithFormat:@"Monitor %@: è l'ultima versione pubblicata (%@).", s.version, m[@"release"] ?: @"?"]];
            return;
        }
        [s offer:todo release:m[@"release"]];
    }];
}

- (void)offer:(NSArray *)todo release:(NSString *)release {
    NSMutableString *t = [NSMutableString string];
    NSDictionary *mon = nil;
    for (NSDictionary *it in todo) if ([it[@"app"] isEqualToString:@"monitor"]) mon = it[@"entry"];
    if (mon[@"notes"]) [t appendFormat:@"%@\n\n", mon[@"notes"]];
    for (NSDictionary *it in todo)
        [t appendFormat:@"• %@ %@%@\n", Names()[it[@"app"]], it[@"entry"][@"version"],
            [it[@"app"] isEqualToString:@"monitor"] ? [NSString stringWithFormat:@" (ora %@)", _version]
                                                    : @" — per i controller collegati («Installa ora»)"];
    if (mon) [t appendString:@"\nIl monitor si chiude e si riapre da solo (circa un minuto)."];
    __weak SFMonitorUpdater *me = self;
    [self closeProgress:^{
        UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Aggiornamento disponibile %@", mon[@"version"] ?: release ?: @""]
                                                                   message:t preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Più tardi" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) {
            SFMonitorUpdater *s = me; if (s) { s->_busy = NO; [s->_net cancel]; s->_net = nil; } }]];
        [a addAction:[UIAlertAction actionWithTitle:@"Aggiorna" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [me run:[todo mutableCopy]]; }]];
        SFMonitorUpdater *s = me; if (s) { s->_pending = todo; s->_offerAlert = a; }
        [me show:a];
    }];
}

// solo prove (build con SF_UPDATE_TEST_URL, simulafranz-monitor://aggiorna-ora): come il tocco su «Aggiorna»
- (void)runPendingForTest {
    NSArray *todo = _pending; _pending = nil;
    if (!todo || !_busy) return;
    UIAlertController *a = _offerAlert; _offerAlert = nil;
    __weak SFMonitorUpdater *me = self;
    [a.presentingViewController dismissViewControllerAnimated:NO completion:^{ [me run:[todo mutableCopy]]; }];
}

- (void)run:(NSMutableArray *)todo {
    _pending = nil; _offerAlert = nil;
    if (!_busy) return;
    NSDictionary *it = todo.firstObject;
    if (!it) {
        _busy = NO; [_net cancel]; _net = nil;
        [self message:@"Fatto" text:@"I controller collegati vedono l'aggiornamento al prossimo collegamento («Installa ora»)."];
        return;
    }
    [todo removeObjectAtIndex:0];
    NSString *name = Names()[it[@"app"]], *ver = it[@"entry"][@"version"];
    BOOL isMonitor = [it[@"app"] isEqualToString:@"monitor"];
    if (isMonitor && [_api scenarioRunning]) {
        _busy = NO; [self message:@"Aggiornamento rimandato" text:@"C'è uno scenario avviato: il monitor si aggiornerà dopo. Finisci o azzera lo scenario e riprova."];
        return;
    }
    [self progress:[NSString stringWithFormat:@"Scarico %@ %@…", name, ver]];
    __weak SFMonitorUpdater *me = self;
    __block NSInteger lastPct = -1;
    [_net download:it[@"entry"] installed:it[@"have"] progress:^(double f) {
        SFMonitorUpdater *s = me; NSInteger pct = (NSInteger)(f * 100);
        if (s && pct != lastPct) { lastPct = pct; [s progress:[NSString stringWithFormat:@"Scarico %@ %@: %ld%%", name, ver, (long)pct]]; }
    } done:^(NSData *deb, NSString *err) {
        SFMonitorUpdater *s = me; if (!s || !s->_busy) return;
        if (!deb) {
            SFLog(@"aggiornamenti: %@ %@ NON scaricato: %@", name, ver, err);
            s->_busy = NO; [s->_net cancel]; s->_net = nil;
            [s message:@"Aggiornamento non riuscito" text:[NSString stringWithFormat:@"%@ %@: %@", name, ver, err]];
            return;
        }
        SFLog(@"aggiornamenti: %@ %@ scaricato e controllato (SHA-256 %@)", name, ver, it[@"entry"][@"sha256"]);
        if (isMonitor) [s progress:@"Installazione: il monitor si chiude e si riapre da solo…"];
        SLHTTPResponse *r = [s.api acceptPackage:deb];
        NSDictionary *j = r.body.length ? [NSJSONSerialization JSONObjectWithData:r.body options:0 error:NULL] : nil;
        if (r.status != 200 && r.status != 202) {
            s->_busy = NO; [s->_net cancel]; s->_net = nil;
            [s message:@"Aggiornamento non riuscito" text:[NSString stringWithFormat:@"%@ %@: %@", name, ver, j[@"error"] ?: @"errore"]];
            return;
        }
        if (r.status == 202) return;            // l'aiutante chiude e riapre il monitor
        [s run:todo];
    }];
}
@end
