// similFranz Controller — tasti fisici del volume: a quale dispositivo vanno (vedi CtlVolumeKeys.h).
#import "CtlVolumeKeys.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <QuartzCore/QuartzCore.h>
#import "CtlModel.h"
#import "CtlSheet.h"
#import "CtlUI.h"
#import "SFLog.h"

static const double kWindowS = 6.0;          // la scelta vale 6 s dall'ultima pressione
static const float kStep = 1.0f / 16.0f;     // passo del controller (quello di iOS, ≈ 6 %)
static const float kCap = 15.0f / 16.0f;     // collegati: massimo 94 %, altrimenti il tasto + a 100 % non si sente
static const NSInteger kMonStep = 6;         // passo del monitor, in punti percentuali

typedef NS_ENUM(NSInteger, VKTarget) { VKNone = 0, VKController, VKMonitor };

static void *kVKCtx = &kVKCtx;
static id gKeys;

@interface CtlVolumeKeys ()
- (instancetype)initWithModel:(CtlModel *)m;
- (void)press:(NSInteger)dir newVolume:(float)nv;
@end

@implementation CtlVolumeKeys {
    __weak CtlModel *_m;
    MPVolumeView *_vv; UISlider *_slider;
    BOOL _enabled;
    float _base;                         // volume del controller «accettato» (quello a cui si torna)
    float _expect; double _expectUntil;  // un ritorno fatto da qui: la sua notifica non è una pressione
    VKTarget _target; double _lastPress;
    __weak CtlSheet *_ask;
    NSInteger _monPct; double _monPctAt; // volume del monitor mandato da qui (lo stato arriva con un po' di ritardo)
    UIView *_hud; UILabel *_hudName, *_hudPct, *_hudMsg; UIView *_hudFill; NSInteger _hudGen;
}

+ (void)themeChanged { CtlVolumeKeys *k = gKeys; if (!k) return; [k->_hud removeFromSuperview]; k->_hud = nil; }
+ (void)installWithModel:(CtlModel *)model {
    if (gKeys || !model) return;
    gKeys = [[CtlVolumeKeys alloc] initWithModel:model];
}
+ (void)debug:(NSDictionary<NSString *, NSString *> *)q {
    CtlVolumeKeys *k = gKeys; if (!k) return;
    NSString *c = q[@"choose"];
    if (c) {               // scelta nel pannello aperto, come un tocco sulla voce
        CtlSheet *s = k->_ask; if (!s || [CtlSheet current] != s) { SFLog(@"volkey: nessun pannello aperto"); return; }
        UIView *b = nil; NSString *ident = [@"volkeys." stringByAppendingString:c];
        NSMutableArray *st = [NSMutableArray arrayWithObject:s.root];
        while (st.count && !b) { UIView *v = st.lastObject; [st removeLastObject]; if ([v.accessibilityIdentifier isEqualToString:ident]) b = v; else [st addObjectsFromArray:v.subviews]; }
        if ([b isKindOfClass:[UIControl class]]) [(UIControl *)b sendActionsForControlEvents:UIControlEventTouchUpInside];
        else SFLog(@"volkey: voce %@ non trovata", ident);
        return;
    }
    [self simulate:[q[@"dir"] isEqualToString:@"down"] ? -1 : 1];
}
+ (void)simulate:(NSInteger)dir {
    CtlVolumeKeys *k = gKeys; if (!k || !dir) return;
    float nv = MAX(0.f, MIN(1.f, k->_base + (dir > 0 ? kStep : -kStep)));
    [k updateEnabled];
    if (!k->_enabled) { SFLog(@"volkey: non collegato, nessun pannello"); return; }
    [k press:dir > 0 ? 1 : -1 newVolume:nv];
}

- (instancetype)initWithModel:(CtlModel *)m {
    if (!(self = [super init])) return nil;
    _m = m; _monPct = -1;
    AVAudioSession *s = [AVAudioSession sharedInstance];
    [s setActive:YES error:NULL];        // categoria già messa da CtlSound (Playback + mescolamento): qui solo attiva
    _base = s.outputVolume;
    [s addObserver:self forKeyPath:@"outputVolume" options:NSKeyValueObservingOptionNew context:kVKCtx];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(becameActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    // stato del collegamento: in coda all'aggiornamento della regia (solo un confronto, nessun timer)
    void (^prev)(void) = m.onUpdate;
    __weak CtlVolumeKeys *me = self;
    m.onUpdate = ^{ if (prev) prev(); [me updateEnabled]; };
    [self updateEnabled];
    return self;
}

- (void)becameActive {
    [[AVAudioSession sharedInstance] setActive:YES error:NULL];
    _base = [AVAudioSession sharedInstance].outputVolume;
    [self updateEnabled];
}

// collegati e autorizzati: MPVolumeView fuori schermo (niente riquadro di sistema) e tetto a 94 %; scollegati: tutto come sempre
- (void)updateEnabled {
    CtlModel *m = _m;
    BOOL on = m && m.stage == CtlStageReady;
    if (on == _enabled) return;
    _enabled = on;
    if (on) {
        UIWindow *w = [UIApplication sharedApplication].keyWindow ?: [UIApplication sharedApplication].windows.firstObject;
        if (!_vv) {
            _vv = [[MPVolumeView alloc] initWithFrame:CGRectMake(-2000, -2000, 120, 40)];
            _vv.showsRouteButton = NO; _vv.userInteractionEnabled = NO;
            for (UIView *v in _vv.subviews) if ([v isKindOfClass:[UISlider class]]) _slider = (UISlider *)v;
        }
        if (w && _vv.window != w) [w addSubview:_vv];
        _base = [AVAudioSession sharedInstance].outputVolume;
        if (_base > kCap + 0.001f) [self setVolume:kCap];
        SFLog(@"volkey: attivo (controller %.0f %%)", _base * 100);
    } else {
        [_vv removeFromSuperview];
        [_ask dismiss]; _ask = nil; _target = VKNone;
        SFLog(@"volkey: spento (non collegato)");
    }
}

// volume del controller impostato da qui: la notifica che ne segue va ignorata
- (void)setVolume:(float)v {
    v = MAX(0.f, MIN(1.f, v));
    _base = v;
    if (fabsf([AVAudioSession sharedInstance].outputVolume - v) < 0.001f || !_slider) return;
    _expect = v; _expectUntil = CACurrentMediaTime() + 1.5;
    _slider.value = v;
    [_slider sendActionsForControlEvents:UIControlEventValueChanged];
}

- (void)observeValueForKeyPath:(NSString *)kp ofObject:(id)o change:(NSDictionary *)ch context:(void *)ctx {
    if (ctx != kVKCtx) { [super observeValueForKeyPath:kp ofObject:o change:ch context:ctx]; return; }
    float nv = [ch[NSKeyValueChangeNewKey] floatValue];
    dispatch_async(dispatch_get_main_queue(), ^{ [self volumeChanged:nv]; });
}

- (void)volumeChanged:(float)nv {
    double now = CACurrentMediaTime();
    if (_expectUntil > now && fabsf(nv - _expect) < 0.02f) { _expectUntil = 0; _base = nv; return; }   // un nostro ritorno
    // app non in primo piano (Centro di Controllo aperto…): non è un tasto da gestire
    if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) { _base = nv; return; }
    [self updateEnabled];
    if (!_enabled) { _base = nv; return; }
    NSInteger dir = nv > _base + 0.001f ? 1 : (nv < _base - 0.001f ? -1 : 0);
    if (!dir) return;
    [self press:dir newVolume:nv];
}

- (void)press:(NSInteger)dir newVolume:(float)nv {
    double now = CACurrentMediaTime();
    // pannello aperto e si continua a premere senza scegliere: vale «Questo controller» (questo passo e i seguenti)
    if (_ask && [CtlSheet current] == _ask) {
        [_ask dismiss]; _ask = nil; _target = VKController; _lastPress = now;
        [self setVolume:MIN(nv, kCap)]; [self showHudController]; return;
    }
    _ask = nil;
    BOOL inWindow = _target != VKNone && now - _lastPress <= kWindowS;
    if (!inWindow) {
        _target = VKNone;
        if ([CtlSheet current]) {        // un altro pannello aperto: non lo si chiude, il tasto fa il controller come sempre
            [self setVolume:MIN(nv, kCap)];
            [self showHudController]; return;
        }
        [self setVolume:_base];
        [self askWithDir:dir]; return;
    }
    _lastPress = now;
    if (_target == VKController) {
        [self setVolume:MIN(nv, kCap)];
        [self showHudController];
    } else {
        [self setVolume:_base];
        [self stepMonitor:dir];
    }
}

// sola osservazione (comanda un altro): chi comanda, altrimenti nil
- (NSString *)obsWho {
    CtlModel *m = _m;
    if (!(m.observing && m.observing())) return nil;
    NSDictionary *c = m.controller;
    NSString *n = CtlTrue(c[@"active"]) && !CtlTrue(c[@"mine"]) ? CtlStr(c[@"name"]) : nil;
    return n.length ? [NSString stringWithFormat:@"«%@»", n] : @"un altro dispositivo";
}
- (NSString *)obsText:(NSString *)who { return [NSString stringWithFormat:@"Comanda %@: tocca «Prendi il comando»", who]; }

- (NSString *)monitorTitle { NSString *n = _m.monitorName; return n.length ? [NSString stringWithFormat:@"Monitor (%@)", n] : @"Monitor"; }

- (NSInteger)monitorPct {
    if (_monPct >= 0 && CACurrentMediaTime() - _monPctAt < kWindowS + 4) return _monPct;
    NSNumber *sv = CtlNum(_m.state[@"tablet_volume_percent"]);
    if (sv && sv.integerValue >= 0) return MIN(100, sv.integerValue);
    NSNumber *tv = CtlNum(_m.monitorTablet[@"volume"]);
    return tv ? MAX(0, MIN(100, tv.integerValue)) : -1;
}

- (void)askWithDir:(NSInteger)dir {
    NSInteger cp = lroundf(_base * 100), mp = [self monitorPct];
    CtlSheet *s = [CtlSheet actions:@"Di quale dispositivo vuoi variare il volume?"
                            message:@"Continua a premere per regolare questo controller."];
    s.columns = 2; s.cancelTitle = @"Annulla"; s.idPrefix = @"volkeys";
    __weak CtlVolumeKeys *me = self;
    CtlSheetItem *c = [CtlSheetItem itemWithTitle:@"Questo controller" handler:^(CtlButton *b) { [me choose:VKController dir:dir]; }];
    c.sub = [NSString stringWithFormat:@"Volume di questo iPad: %ld%%", (long)cp]; c.icon = @"speaker.1"; c.ident = @"volkeys.controller";
    CtlSheetItem *mo = [CtlSheetItem itemWithTitle:[self monitorTitle] handler:^(CtlButton *b) { [me choose:VKMonitor dir:dir]; }];
    mo.sub = mp >= 0 ? [NSString stringWithFormat:@"Volume del tablet monitor: %ld%%", (long)mp] : @"Volume del tablet monitor"; mo.icon = @"monitor"; mo.ident = @"volkeys.monitor";
    NSString *who = [self obsWho];
    if (who) {             // sola osservazione: la voce Monitor resta visibile ma bloccata, con il motivo
        mo.locked = YES; mo.keepOpen = YES;
        mo.sub = [NSString stringWithFormat:@"Non disponibile: comanda %@", who];
        __weak CtlSheet *ws = s; NSString *t = [self obsText:who];
        mo.handler = ^(CtlButton *b) { [ws note:t color:CTL_AMBER sec:4]; };
    }
    [s addItem:c]; [s addItem:mo];
    [s present];
    _ask = s;
}

- (void)choose:(VKTarget)t dir:(NSInteger)dir {
    _ask = nil; _target = t; _lastPress = CACurrentMediaTime();
    [self updateEnabled];
    if (!_enabled) return;
    if (t == VKController) { [self setVolume:MIN(kCap, _base + (dir > 0 ? kStep : -kStep))]; [self showHudController]; }
    else [self stepMonitor:dir];
}

- (void)stepMonitor:(NSInteger)dir {
    NSInteger cur = [self monitorPct]; if (cur < 0) cur = 50;
    NSInteger n = MAX(0, MIN(100, cur + (dir > 0 ? kMonStep : -kMonStep)));
    NSString *who = [self obsWho];
    if (who) { [self showHud:[self monitorTitle] pct:-1 error:[@"Volume del monitor non cambiato. " stringByAppendingString:[self obsText:who]]]; return; }
    NSInteger prev = _monPct; double prevAt = _monPctAt;
    _monPct = n; _monPctAt = CACurrentMediaTime();
    [self showHud:[self monitorTitle] pct:n error:nil];
    if (n == cur) return;
    __weak CtlVolumeKeys *me = self;
    [_m command:@"set_tablet_volume" value:@(n) done:^(BOOL ok, NSString *e) {
        CtlVolumeKeys *k = me; if (!k || ok) return;
        if (!e) { if ([k obsWho]) [k showHud:[k monitorTitle] pct:-1 error:[@"Volume del monitor non cambiato. " stringByAppendingString:[k obsText:[k obsWho]]]]; return; }   // sostituito da uno più nuovo
        if (k->_monPct == n) { k->_monPct = prev; k->_monPctAt = prevAt; }
        SFLog(@"volkey: set_tablet_volume %ld non eseguito: %@", (long)n, e);
        [k showHud:[k monitorTitle] pct:-1 error:[@"Volume del monitor non cambiato: " stringByAppendingString:e]];
    }];
}

- (void)showHudController { [self showHud:@"Questo controller" pct:lroundf(_base * 100) error:nil]; }

// indicatore a tema: carta in alto al centro, nome + barra + %; sparisce da solo dopo 1,6 s.
// error: al posto della barra il motivo in ambra (comando non eseguito), resta 4 s
- (void)showHud:(NSString *)name pct:(NSInteger)pct error:(NSString *)error {
    UIWindow *w = [UIApplication sharedApplication].keyWindow; if (!w) return;
    CGFloat W = 340, H = 74;
    if (!_hud) {
        _hud = CtlCard(CGRectMake(0, 0, W, H)); _hud.userInteractionEnabled = NO; _hud.accessibilityIdentifier = @"volkeys.hud";
        _hud.layer.shadowColor = [UIColor blackColor].CGColor; _hud.layer.shadowOpacity = CTL_T(0.5, 0.18); _hud.layer.shadowRadius = 12; _hud.layer.shadowOffset = CGSizeMake(0, 4);
        _hudName = CtlLabel(CGRectMake(16, 10, W - 100, 24), @"", 16, YES, CTL_INK); _hudName.adjustsFontSizeToFitWidth = YES; _hudName.minimumScaleFactor = 0.75; [_hud addSubview:_hudName];
        _hudPct = CtlLabel(CGRectMake(W - 84, 10, 68, 24), @"", 16, YES, CTL_INK); _hudPct.font = CtlDigits(18, YES); _hudPct.textAlignment = NSTextAlignmentRight; [_hud addSubview:_hudPct];
        UIView *track = [[UIView alloc] initWithFrame:CGRectMake(16, 46, W - 32, 10)]; track.backgroundColor = CTL_TRACK; track.layer.cornerRadius = 5; track.clipsToBounds = YES; track.tag = 1; [_hud addSubview:track];
        _hudFill = [[UIView alloc] initWithFrame:CGRectZero]; _hudFill.backgroundColor = CTL_TINT; [track addSubview:_hudFill];
        _hudMsg = CtlLabel(CGRectMake(16, 34, W - 32, 36), @"", 13, YES, CTL_AMBER); _hudMsg.numberOfLines = 2; _hudMsg.adjustsFontSizeToFitWidth = YES; _hudMsg.minimumScaleFactor = 0.8; [_hud addSubview:_hudMsg];
    }
    _hud.frame = CGRectMake(floor((w.bounds.size.width - W) / 2), 64, W, H);
    if (_hud.superview != w) [w addSubview:_hud];
    [w bringSubviewToFront:_hud];
    _hudName.text = name;
    _hudPct.text = error ? @"✕" : (pct == 0 ? @"Muto" : [NSString stringWithFormat:@"%ld%%", (long)pct]);
    _hudPct.textColor = error ? CTL_AMBER : (pct == 0 ? CTL_RED : CTL_INK);
    UIView *track = [_hud viewWithTag:1];
    track.hidden = error != nil; _hudMsg.hidden = error == nil; _hudMsg.text = error;
    _hudFill.frame = CGRectMake(0, 0, track.bounds.size.width * MAX(0, MIN(100, pct)) / 100.0, track.bounds.size.height);
    _hud.alpha = 1;
    NSInteger g = ++_hudGen;
    __weak CtlVolumeKeys *me = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((error ? 4.0 : 1.6) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        CtlVolumeKeys *k = me; if (!k || k->_hudGen != g) return;
        UIView *h = k->_hud;
        [UIView animateWithDuration:0.25 animations:^{ h.alpha = 0; } completion:^(BOOL f) { if (k->_hudGen == g) [h removeFromSuperview]; }];
    });
}
@end
