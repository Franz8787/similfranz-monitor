#import "MonitorViewController.h"
#import "AltLayout.h"
#import "SFLayoutCatalog.h"
#import <QuartzCore/QuartzCore.h>
#import "SimulationState.h"
#import "WaveformEngine.h"
#import "TraceView.h"
#import "AlarmManager.h"
#import "SoundEngine.h"
#import "NetworkInfo.h"
#import "SFBolt.h"
#import <AVFoundation/AVFoundation.h>
#import "SFLog.h"
#import "SFJitter.h"
#import "SFConnectPanel.h"
#import "SFSplashView.h"
#import "SFWifi.h"
#import "DefibDrawerView.h"
#import "ExtraHView.h"
#import "GenericAedView.h"
// ANDROID (porting UI 04/12): helper condivisi (CONTRATTO_UI.md)
#import "SFCompat.h"
#import "SFMonitorMenu.h"
#import "SFPlugArt.h"
#import "SFBattery.h"
#import "SFTraceSpeed.h"
#import "SFEndJingle.h"
#import "SFTrendView.h"
#import "SFEcg12View.h"
#import "SFWallClock.h"
#import "SFPerfProbe.h"
#import "SFSweep.h"
#import "SFSessionLog.h"
#import <objc/message.h>
#import "SFCprRateBadge.h"                    // indicatore RCP generico: anche nella versione pubblica

// Palette clinica (sfondo nero, colori per parametro)
#define SL_GREEN  [UIColor colorWithRed:0.20 green:1.00 blue:0.35 alpha:1]
#define SL_CYAN   [UIColor colorWithRed:0.20 green:0.90 blue:1.00 alpha:1]
#define SL_YELLOW [UIColor colorWithRed:1.00 green:0.88 blue:0.20 alpha:1]
#define SL_NIBP   [UIColor colorWithRed:0.94 green:0.33 blue:0.48 alpha:1]   // rosso-lampone (diverso dall'ART)
#define SL_RED    [UIColor colorWithRed:1.00 green:0.23 blue:0.19 alpha:1]   // rosso arterioso
#define SL_WHITE  [UIColor colorWithWhite:0.92 alpha:1]
#define SL_GREY   [UIColor colorWithWhite:0.45 alpha:1]
#define SL_AMBER  [UIColor colorWithRed:1.00 green:0.62 blue:0.10 alpha:1]
#define SL_ALARM  [UIColor colorWithRed:0.95 green:0.15 blue:0.15 alpha:1]
#define SL_LINE   [UIColor colorWithWhite:0.18 alpha:1]
#define SL_TEMP   [UIColor colorWithRed:0.80 green:0.62 blue:1.00 alpha:1]   // lilla (temperatura)

@interface MonitorViewController () <SFMonitorMenuHost>
@end

@implementation MonitorViewController {
    SimulationState *_state;
    WaveformEngine *_engine;
    SoundEngine *_sound;
    CADisplayLink *_link;
    NSUInteger _lastRevision;
    SLSnapshot *_snap;

    TraceView *_ecg2, *_ecgV, *_pleth, *_art, *_capno;
    UILabel *_hrValue, *_hrHeart, *_hrLimits, *_spo2Value, *_spo2Limits, *_prValue;
    UILabel *_artValue, *_artMap, *_artLimits, *_etco2Value, *_etco2Limits, *_rrValue, *_rrLabel, *_rrLimits;
    UILabel *_nibpValue, *_nibpMap, *_nibpStatus, *_nibpLimits;
    UILabel *_banner, *_clock, *_netLabel, *_titleLabel;
    UIButton *_muteButton, *_nibpButton, *_infoButton;
    UIView *_infoPanel; SFConnectPanel *_connect;      // _infoPanel = _connect (pannello Collegamento)

    NSTimeInterval _lastSlowTick, _lastNetCheck, _infoShownAt;
    NSTimeInterval _lastBeepBeat;
    SLNibpPhase _lastNibpPhase; NSInteger _lastNibpStep;
    NSString *_ip;
    BOOL _flashOn;
    int _tick;
    SLAlarmResult *_alarmResult;
    NSDateFormatter *_clockFmt, *_nibpFmt;
    double _frameCostAvg;
    NSInteger _frameInterval;
    NSMutableDictionary<NSString *, UIView *> *_alarmBoxes;   // celle dei parametri che lampeggiano in allarme
    NSMutableDictionary<NSString *, NSValue *> *_cellRects;    // area di ogni cella numerica (GENERIC ICU)
    NSMutableDictionary<NSString *, NSArray *> *_cellLabels;   // etichette contenute in ogni cella, con il colore normale
    UIButton *_altFooter; UILabel *_altFooterText;
    UIView *_volPanel;                                       // pannello dei volumi per canale
    NSTimeInterval _volAlarmPreviewUntil;
    UIView *_battBody, *_battFill; UILabel *_battPct; CAShapeLayer *_battBolt;   // batteria dell'iPad nella barra inferiore            // piè di pagina dei layout dei dispositivi: indirizzo + (i)
    // menu parametro (tocco sul valore)
    UIView *_menuDim, *_menuPanel;
    NSString *_menuParam;
    NSMutableDictionary<NSString *, UIStepper *> *_menuSteppers;
    NSMutableDictionary<NSString *, UILabel *> *_menuValues;
    UISwitch *_menuSwitch; UILabel *_menuSwitchText, *_menuError;
    UISegmentedControl *_menuInterval;
    // variabilità fisiologica dei numeri mostrati (deriva lenta, aggiornata ogni ~2 s)
    double _jHR, _jSpO2, _jSys, _jDia; NSTimeInterval _lastJitter;
    NSTimeInterval _lowPerfSince;      // inizio della bassa perfusione (ciclo del "?" SpO2)
    // NIBP automatica
    UILabel *_nibpAutoLabel; UIView *_nibpBarTrack, *_nibpBarFill;
    // temperatura e refill capillare
    UILabel *_tempValue, *_crtValue;
    NSInteger _crtShown; NSTimeInterval _crtAssessAt; NSInteger _crtSeqSeen;   // refill: valore "valutato" e inizio della valutazione
    UILabel *_crtTitle; UIView *_crtLine; UIButton *_crtHit;
    // layout del monitor
    SFCprRateBadge *_cprBadge;                                                 // 05/12 indicatore RCP generico
    UIView<SFAltLayout> *_alt; NSString *_layoutShown; UIView *_layoutMenu;   // _alt = layout alternativo attivo
    NSString *_altKind;
    UIView *_pauseCover;                                       // "Scenario in PAUSA" a tutto schermo
    NSMutableArray<UIView *> *_icuHidden;                     // viste ICU nascoste sotto un layout di dispositivo
    UIView *_standby; BOOL _powerPushed;                       // GENERIC ICU in standby + ultimo stato di accensione inviato al layout attivo
    // cassetto del defibrillatore
    DefibDrawerView *_drawer; UIButton *_drawerTab; BOOL _drawerOpen; CGFloat _drawerY;
    // ANDROID (porting UI 04/12): menu ☰, allarmi tecnici, PVC/PPV/T2, trend, prese, suoni di stato
    SFMenuButton *_menuButton; NSSet<NSString *> *_menuLastPeers;
    UILabel *_inopField;
    TraceView *_cvpTrace; UILabel *_cvpValue, *_ppvLabel, *_temp2Label; CGRect _artRow; BOOL _cvpShown;
    UIButton *_trendButton; SFTrendView *_trendView;
    SFSocketPanel *_icuSockets;
    NSInteger _lastChargeRefused, _lastShockHeard, _lastTabVolSeq; NSTimeInterval _lastTabVolRead;
    float _battLvl; BOOL _battChg;
    BOOL _sweepWasOn; NSString *_sweepLayout;
    id _pauseGuard; NSTimeInterval _endSince;
    NSMutableDictionary<NSString *, NSNumber *> *_menuOffAt;
}

// Configurazione del menu di ciascun parametro: titolo, colore, limiti (chiave, etichetta, passo, min, max)
// ANDROID (IN-09): 6° elemento = valore dello stepper che vuol dire «spento» (0 per il cuore); temperatura in decimi.
// ART e NIBP hanno limiti propri, più la PAM (spenta di serie)
static NSDictionary *SFMenuConfig(void) {
    return @{
      @"hr":    @{@"title": @"FC", @"limits": @[@[@"hr_high", @"Limite alto", @5, @20, @300], @[@"hr_low", @"Limite basso", @5, @15, @250]]},
      @"spo2":  @{@"title": @"SpO₂", @"limits": @[@[@"spo2_high", @"Limite alto", @1, @80, @101, @101], @[@"spo2_low", @"Limite basso", @1, @50, @99]]},
      @"art":   @{@"title": @"ART", @"limits": @[@[@"art_sys_high", @"Sistolica alta", @5, @50, @300], @[@"art_sys_low", @"Sistolica bassa", @5, @30, @250],
                                                   @[@"art_map_high", @"PAM alta", @5, @40, @205, @205], @[@"art_map_low", @"PAM bassa", @5, @25, @150, @25]]},
      @"nibp":  @{@"title": @"NIBP", @"limits": @[@[@"nibp_sys_high", @"Sistolica alta", @5, @50, @300], @[@"nibp_sys_low", @"Sistolica bassa", @5, @30, @250],
                                                    @[@"nibp_map_high", @"PAM alta", @5, @40, @205, @205], @[@"nibp_map_low", @"PAM bassa", @5, @25, @150, @25]]},
      @"temp":  @{@"title": @"Temperatura", @"limits": @[@[@"temp_high", @"Limite alto", @1, @340, @421, @421], @[@"temp_low", @"Limite basso", @1, @299, @380, @299]]},
      @"etco2": @{@"title": @"EtCO₂", @"limits": @[@[@"etco2_high", @"Limite alto", @1, @10, @150], @[@"etco2_low", @"Limite basso", @1, @1, @90]]},
      @"rr":    @{@"title": @"FR", @"limits": @[@[@"rr_high", @"Limite alto", @1, @5, @60], @[@"rr_low", @"Limite basso", @1, @1, @50]]},
    };
}
static NSString *SFMenuLimitText(NSString *k, NSInteger v, NSDictionary *offAt) {
    if (v == 0 && offAt[k]) return @"OFF";
    if ([k hasPrefix:@"temp"]) return [[NSString stringWithFormat:@"%.1f", v / 10.0] stringByReplacingOccurrencesOfString:@"." withString:@","];
    return [NSString stringWithFormat:@"%ld", (long)v];
}

static SFAlarmSound gSFAlarmPreview = SFAlarmSoundMedium;   // ALLARMI (05/12): melodia della prova dei suoni
// ANDROID (ICU 21/11): testi tecnici di AlarmManager (sensore staccato, segnale scarso, errore della misura): il resto è clinico
static BOOL SFIsTechnicalAlarmText(NSString *m) {
    static NSArray *pre;
    if (!pre) pre = @[@"ECG ELETTRODI", @"SpO2 SONDA", @"SpO2: NIBP", @"SpO2 SEGNALE", @"SpO2 BASSA", @"ART SMORZATA", @"NIBP BRACCIALE",
                      @"NIBP ARTEFATTO", @"NIBP NESSUN POLSO", @"ART TRASDUTTORE", @"SpO2 ARTEFATTO", @"ART NON PULSATILE", @"ART AZZERAMENTO",
                      @"ART: ", @"PVC", @"ECG RA ", @"ECG LA ", @"ECG LL ", @"ECG V ", @"ECG DISTURBO", @"SpO2 RICERCA", @"NIBP TEMPO"];
    for (NSString *p in pre) if ([m hasPrefix:p]) return YES;
    return NO;
}
// allarmi tecnici simulati che AlarmManager non mostra già: linea CO2 occlusa, batteria scarica, guasti della batteria
static NSArray<NSString *> *SFExtraTechnicalAlarms(SLSnapshot *s) {
    if (!s.simulationRunning) return @[];
    NSMutableOrderedSet *o = [NSMutableOrderedSet orderedSet];
    for (NSString *k in s.technicalAlarms) if ([k isEqualToString:@"etco2_occlusion"] || [k isEqualToString:@"low_battery"]) [o addObject:SLTechnicalAlarmText(k)];
    if ([s fault:@"battery_replace"]) [o addObject:SLDeviceFaultScreen(@"generic_icu", @"battery_replace")];
    else if ([s fault:@"battery_low"]) [o addObject:SLDeviceFaultScreen(@"generic_icu", @"battery_low")];
    return o.array;
}

- (instancetype)initWithState:(SimulationState *)state {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _state = state;
        _engine = [[WaveformEngine alloc] initWithSeed:(unsigned int)time(NULL)];
        _sound = [SoundEngine new];
        _clockFmt = [NSDateFormatter new]; _clockFmt.dateFormat = @"HH:mm:ss";
        _nibpFmt = [NSDateFormatter new]; _nibpFmt.dateFormat = @"HH:mm";
        _serverPort = 8080;
        _frameInterval = 2;   // 60/2 = 30 fps
        _lastNibpStep = -1;
        _crtShown = -1;
        _lastChargeRefused = _lastShockHeard = _lastTabVolSeq = -1; _battLvl = -2;
        _menuOffAt = [NSMutableDictionary dictionary];
        Class pg = NSClassFromString(@"SLAlarmPauseGuard");             // ANDROID (IN-04), dal cuore se c'è
        if (pg) _pauseGuard = [pg new];
    }
    return self;
}

#pragma mark - Orientamento / schermo intero

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)shouldAutorotate { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }

#pragma mark - Costruzione UI

- (UILabel *)label:(CGRect)f size:(CGFloat)size bold:(BOOL)bold color:(UIColor *)c align:(NSTextAlignment)a {
    UILabel *l = [[UILabel alloc] initWithFrame:f];
    l.backgroundColor = [UIColor clearColor];
    l.textColor = c;
    l.font = bold ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size];
    l.textAlignment = a;
    l.adjustsFontSizeToFitWidth = YES;
    l.minimumScaleFactor = 0.5;
    [self.view addSubview:l];
    return l;
}

- (UILabel *)limits:(CGRect)f color:(UIColor *)c {
    UILabel *l = [self label:f size:12 bold:NO color:c align:NSTextAlignmentRight];
    l.numberOfLines = 2; l.alpha = 0.8;
    return l;
}

- (void)line:(CGRect)f {
    UIView *v = [[UIView alloc] initWithFrame:f];
    v.backgroundColor = SL_LINE;
    [self.view addSubview:v];
}

- (UIButton *)button:(NSString *)title frame:(CGRect)f color:(UIColor *)c action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = f;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:c forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateHighlighted];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.layer.borderColor = c.CGColor; b.layer.borderWidth = 1.5; b.layer.cornerRadius = 6;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:b];
    return b;
}

- (TraceView *)trace:(CGRect)f color:(UIColor *)c label:(NSString *)label min:(double)mn max:(double)mx speed:(double)sp
             sampler:(double (^)(NSTimeInterval))sampler {
    TraceView *t = [[TraceView alloc] initWithFrame:f];
    t.traceColor = c; t.label = label; t.minValue = mn; t.maxValue = mx; t.sweepSpeed = sp; t.sampler = sampler;
    [self.view addSubview:t];
    return t;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (_ecg2) return;          // layout fisso landscape, costruito una volta
    [self buildUI];
}

- (void)buildUI {
    CGFloat W = MAX(self.view.bounds.size.width, self.view.bounds.size.height);   // 1024
    CGFloat H = MIN(self.view.bounds.size.width, self.view.bounds.size.height);   // 768
    CGFloat top = 56, bottom = H - 34;               // intestazione più alta: SILENZIA e DEFIB a portata di mano
    CGFloat traceW = round(W * 0.684);                // ~700
    CGFloat numX = traceW + 4, numW = W - numX - 6;
    // righe: ECG II, ECG V, Pleth, ART, CO2, NIBP
    CGFloat yII = top, hII = 118, yV = yII + hII, hV = 100, yPl = yV + hV, hPl = 104;
    CGFloat yArt = yPl + hPl, hArt = 118, yCO2 = yArt + hArt, hCO2 = 98;
    CGFloat yNibp = yCO2 + hCO2, hNibp = bottom - yNibp;

    // --- barra superiore ---
    // ANDROID (ICU 21/11): da sinistra ☰ dell'istruttore (48×48) · «ICU» · campo allarmi clinici · campo allarmi tecnici ·
    // SILENZIA · DEFIB · orologio; tutti alti 44 e allineati sulla stessa riga. Nome, versione e codice sono nel menu ☰.
    _titleLabel = [self label:CGRectMake(58, 6, 64, 44) size:17 bold:YES color:SL_GREY align:NSTextAlignmentLeft];
    _titleLabel.numberOfLines = 1;
    _titleLabel.text = @"ICU";
    CGFloat clockW = 84, defW = 140, muteW = 160;
    CGFloat defX = W - 6 - clockW - 8 - defW, muteX = defX - 8 - muteW;
    CGFloat alX = 124, alW = muteX - 10 - alX, clinW = floor(alW * 0.58);
    _banner = [self label:CGRectMake(alX, 6, clinW, 44) size:21 bold:YES color:[UIColor blackColor] align:NSTextAlignmentCenter];
    _banner.layer.cornerRadius = 6; _banner.hidden = YES;   // sfondo sul layer: arrotondato senza ritaglio
    _banner.adjustsFontSizeToFitWidth = YES; _banner.minimumScaleFactor = 0.6;
    _inopField = [self label:CGRectMake(alX + clinW + 8, 6, alW - clinW - 8, 44) size:17 bold:YES color:[UIColor blackColor] align:NSTextAlignmentCenter];
    _inopField.layer.cornerRadius = 6; _inopField.layer.backgroundColor = SL_CYAN.CGColor; _inopField.hidden = YES;
    _inopField.numberOfLines = 1; _inopField.adjustsFontSizeToFitWidth = YES; _inopField.minimumScaleFactor = 0.55;
    _muteButton = [self button:@"SILENZIA" frame:CGRectMake(muteX, 6, muteW, 44) color:SL_AMBER action:@selector(toggleMute)];
    _drawerTab = [self button:@"DEFIB  \u25B2\uFE0E" frame:CGRectMake(defX, 6, defW, 44) color:[UIColor colorWithRed:1.00 green:0.45 blue:0.05 alpha:1]
                       action:@selector(toggleDrawer)];
    _clock = [self label:CGRectMake(W - 6 - clockW, 6, clockW, 44) size:19 bold:NO color:SL_WHITE align:NSTextAlignmentRight];
    [self line:CGRectMake(0, top - 1, W, 1)];

    // --- tracciati ---
    __weak WaveformEngine *eng = _engine;
    // ANDROID (22/11): velocità come sul dispositivo vero: 25 mm/s veri sul vetro per ECG, Pleth, ART e PVC, 6,25 mm/s per la CO2
    double v25 = SFSpeedLife(25), v6 = SFSpeedLife(6.25);
    _ecg2  = [self trace:CGRectMake(0, yII, traceW, hII) color:SL_GREEN label:@"II" min:-0.7 max:1.5 speed:v25
                 sampler:^double(NSTimeInterval t) { return [eng ecgAt:t lead:SLLeadII]; }];
    _ecgV  = [self trace:CGRectMake(0, yV, traceW, hV) color:SL_GREEN label:@"V5" min:-0.6 max:1.9 speed:v25
                 sampler:^double(NSTimeInterval t) { return [eng ecgAt:t lead:SLLeadV]; }];
    NSInteger (^spikes)(NSTimeInterval, NSTimeInterval) = ^NSInteger(NSTimeInterval t0, NSTimeInterval t1) {
        return [eng markersFrom:t0 to:t1 sync:NO];
    };
    _ecg2.markerSampler = spikes; _ecgV.markerSampler = spikes;
    _pleth = [self trace:CGRectMake(0, yPl, traceW, hPl) color:SL_CYAN label:@"Pleth" min:-0.05 max:1.05 speed:v25
                 sampler:^double(NSTimeInterval t) { return [eng plethAt:t]; }];
    _pleth.autoScale = 1; _pleth.minSpan = 0.6;            // ANDROID (perfusione 22/11): onde piccole restano piccole
    _art   = [self trace:CGRectMake(0, yArt, traceW, hArt) color:SL_RED label:@"ART  mmHg" min:0 max:160 speed:v25
                 sampler:^double(NSTimeInterval t) { return [eng artAt:t]; }];
    _art.autoScale = 3; _art.showScaleLabels = YES;         // scala "ottimale" attorno alla pressione, come in TI
    // ANDROID (IN-13): PVC nella parte bassa della riga ART, solo con il trasduttore PVC collegato (scala fissa 0-20)
    _artRow = CGRectMake(0, yArt, traceW, hArt);
    _cvpTrace = [self trace:CGRectMake(0, yArt + 74, traceW, hArt - 74) color:[UIColor colorWithRed:0.40 green:0.65 blue:1.00 alpha:1] label:@"PVC  mmHg"
                        min:-2 max:22 speed:v25 sampler:^double(NSTimeInterval t) { return [eng cvpAt:t]; }];
    _cvpTrace.showScaleLabels = YES; _cvpTrace.hidden = YES;
    _capno = [self trace:CGRectMake(0, yCO2, traceW, hCO2) color:SL_WHITE label:@"CO2  mmHg" min:-2 max:60 speed:v6
                 sampler:^double(NSTimeInterval t) { return [eng capnoAt:t]; }];
    _capno.filled = YES;                                     // capnogramma pieno (area sotto la curva)
    _capno.autoScale = 4; _capno.showScaleLabels = YES;      // ANDROID (OP-01): scala 60/75/100/150 mmHg, mai tagliata
    [self line:CGRectMake(0, yV, traceW, 1)];      // tra II e V: solo sui tracciati (il valore FC occupa entrambe le righe)
    for (NSNumber *y in @[@(yPl), @(yArt), @(yCO2), @(yNibp)]) [self line:CGRectMake(0, y.doubleValue, W, 1)];
    [self line:CGRectMake(traceW + 1, top, 1, yNibp - top)];

    // --- numerici: FC (sulle due derivazioni ECG) ---
    CGFloat limW = 52;
    [self label:CGRectMake(numX + 6, yII + 4, 120, 20) size:15 bold:YES color:SL_GREEN align:NSTextAlignmentLeft].text = @"FC  bpm";
    _hrHeart = [self label:CGRectMake(numX + 110, yII + 2, 30, 26) size:22 bold:YES color:SL_GREEN align:NSTextAlignmentLeft];
    _hrHeart.text = @""; _hrHeart.alpha = 0.15;
    CAShapeLayer *hl = [CAShapeLayer layer];                   // cuore disegnato, verde come il numero (niente emoji)
    UIBezierPath *hp = [UIBezierPath bezierPath];
    CGFloat hw = 20, hx = 4, hy = 5;
    [hp moveToPoint:CGPointMake(hx + hw / 2, hy + hw * 0.9)];
    [hp addCurveToPoint:CGPointMake(hx, hy + hw * 0.3) controlPoint1:CGPointMake(hx + hw * 0.2, hy + hw * 0.7) controlPoint2:CGPointMake(hx, hy + hw * 0.5)];
    [hp addArcWithCenter:CGPointMake(hx + hw * 0.25, hy + hw * 0.27) radius:hw * 0.25 startAngle:M_PI endAngle:0 clockwise:YES];
    [hp addArcWithCenter:CGPointMake(hx + hw * 0.75, hy + hw * 0.27) radius:hw * 0.25 startAngle:M_PI endAngle:0 clockwise:YES];
    [hp addCurveToPoint:CGPointMake(hx + hw / 2, hy + hw * 0.9) controlPoint1:CGPointMake(hx + hw, hy + hw * 0.5) controlPoint2:CGPointMake(hx + hw * 0.8, hy + hw * 0.7)];
    [hp closePath];
    hl.path = hp.CGPath; hl.fillColor = SL_GREEN.CGColor;
    [_hrHeart.layer addSublayer:hl];
    _hrLimits = [self limits:CGRectMake(numX + numW - limW - 4, yII + 6, limW, 34) color:SL_GREEN];
    _hrValue = [self label:CGRectMake(numX, yII + 30, numW, hII + hV - 40) size:130 bold:YES color:SL_GREEN align:NSTextAlignmentCenter];

    // SpO2 + PR
    [self label:CGRectMake(numX + 6, yPl + 4, 120, 20) size:15 bold:YES color:SL_CYAN align:NSTextAlignmentLeft].text = @"SpO2  %";
    _spo2Limits = [self limits:CGRectMake(numX + numW * 0.66 - limW - 6, yPl + 6, limW, 18) color:SL_CYAN];
    _spo2Value = [self label:CGRectMake(numX, yPl + 20, numW * 0.66, hPl - 24) size:76 bold:YES color:SL_CYAN align:NSTextAlignmentCenter];
    [self label:CGRectMake(numX + numW * 0.66, yPl + 22, numW * 0.34, 18) size:13 bold:YES color:SL_CYAN align:NSTextAlignmentCenter].text = @"FC  bpm";
    _prValue = [self label:CGRectMake(numX + numW * 0.66, yPl + 40, numW * 0.34, 50) size:36 bold:YES color:SL_CYAN align:NSTextAlignmentCenter];

    // ART
    [self label:CGRectMake(numX + 6, yArt + 4, 120, 20) size:15 bold:YES color:SL_RED align:NSTextAlignmentLeft].text = @"ART  mmHg";
    _artLimits = [self limits:CGRectMake(numX + numW - limW - 4, yArt + 6, limW, 34) color:SL_RED];
    _artValue = [self label:CGRectMake(numX + 4, yArt + 26, numW * 0.72, hArt - 34) size:56 bold:YES color:SL_RED align:NSTextAlignmentCenter];
    _artMap = [self label:CGRectMake(numX + numW * 0.72, yArt + 50, numW * 0.28, 44) size:30 bold:YES color:SL_RED align:NSTextAlignmentCenter];
    // ANDROID (OP-05 / IN-13): PPV col ventilatore (o stato della linea) accanto al titolo e PVC sotto la media, solo se presenti
    _ppvLabel = [self label:CGRectMake(numX + 130, yArt + 4, numW - 130 - 60, 20) size:15 bold:YES color:SL_RED align:NSTextAlignmentLeft];
    _ppvLabel.adjustsFontSizeToFitWidth = YES; _ppvLabel.minimumScaleFactor = 0.7;
    _cvpValue = [self label:CGRectMake(numX + numW * 0.52, yArt + 92, numW * 0.48 - 6, 24) size:18 bold:YES
                      color:[UIColor colorWithRed:0.40 green:0.65 blue:1.00 alpha:1] align:NSTextAlignmentRight];

    // EtCO2 + FR
    [self label:CGRectMake(numX + 6, yCO2 + 4, 130, 20) size:15 bold:YES color:SL_WHITE align:NSTextAlignmentLeft].text = @"EtCO2  mmHg";
    _etco2Limits = [self limits:CGRectMake(numX + numW * 0.55 - limW - 4, yCO2 + 6, limW, 34) color:SL_WHITE];
    _etco2Value = [self label:CGRectMake(numX, yCO2 + 24, numW * 0.55, hCO2 - 28) size:60 bold:YES color:SL_WHITE align:NSTextAlignmentCenter];
    _rrLabel = [self label:CGRectMake(numX + numW * 0.57, yCO2 + 4, 90, 20) size:15 bold:YES color:SL_WHITE align:NSTextAlignmentLeft];
    _rrLimits = [self limits:CGRectMake(numX + numW - limW - 4, yCO2 + 6, limW, 34) color:SL_WHITE];
    _rrValue = [self label:CGRectMake(numX + numW * 0.55, yCO2 + 24, numW * 0.45, hCO2 - 28) size:48 bold:YES color:SL_WHITE align:NSTextAlignmentCenter];

    // celle numeriche: in allarme lampeggia l'intera cella (sfondo), non solo il numero
    _cellRects = [@{ @"hr": [NSValue valueWithCGRect:CGRectMake(numX - 1, yII + 1, numW + 6, hII + hV - 1)],
                     @"spo2": [NSValue valueWithCGRect:CGRectMake(numX - 1, yPl + 1, numW * 0.66 + 1, hPl - 1)],   // senza la FC del saturimetro
                     @"art": [NSValue valueWithCGRect:CGRectMake(numX - 1, yArt + 1, numW + 6, hArt - 1)],
                     @"etco2": [NSValue valueWithCGRect:CGRectMake(numX - 1, yCO2 + 1, numW * 0.56, hCO2 - 1)],
                     @"rr": [NSValue valueWithCGRect:CGRectMake(numX + numW * 0.56, yCO2 + 1, numW * 0.44 + 6, hCO2 - 1)],
                     @"nibp": [NSValue valueWithCGRect:CGRectMake(124, yNibp + 1, traceW - 124, hNibp - 1)] } mutableCopy];

    // --- NIBP + pulsanti ---
    // AVVIA NIBP a sinistra del valore; poi valore, PAM, stato del bracciale
    CGFloat nx = 128;
    [self label:CGRectMake(nx, yNibp + 6, 200, 20) size:15 bold:YES color:SL_NIBP align:NSTextAlignmentLeft].text = @"NIBP  mmHg";
    _nibpLimits = [self limits:CGRectMake(nx + 200, yNibp + 6, limW, 34) color:SL_NIBP];
    _nibpValue = [self label:CGRectMake(nx, yNibp + 24, 255, hNibp - 30) size:66 bold:YES color:SL_NIBP align:NSTextAlignmentLeft];
    _nibpMap = [self label:CGRectMake(nx + 258, yNibp + 34, 96, 46) size:32 bold:YES color:SL_NIBP align:NSTextAlignmentLeft];
    CGFloat sx = nx + 358, sw = traceW - sx - 8;
    _nibpStatus = [self label:CGRectMake(sx, yNibp + 84, sw, 24) size:16 bold:NO color:SL_NIBP align:NSTextAlignmentLeft];

    // NIBP automatica: etichetta + barra che si accorcia fino alla prossima misura
    _nibpAutoLabel = [self label:CGRectMake(sx, yNibp + 8, sw, 20) size:14 bold:YES color:SL_NIBP align:NSTextAlignmentLeft];
    _nibpAutoLabel.numberOfLines = 2; _nibpAutoLabel.frame = CGRectMake(sx, yNibp + 6, sw, 40);
    _nibpBarTrack = [[UIView alloc] initWithFrame:CGRectMake(sx, yNibp + hNibp - 12, sw, 5)];
    _nibpBarTrack.backgroundColor = [SL_NIBP colorWithAlphaComponent:0.2]; _nibpBarTrack.hidden = YES;
    _nibpBarFill = [[UIView alloc] initWithFrame:_nibpBarTrack.bounds];
    _nibpBarFill.backgroundColor = SL_NIBP;
    [_nibpBarTrack addSubview:_nibpBarFill]; [self.view addSubview:_nibpBarTrack];

    // aree toccabili sui valori: aprono il menu del parametro
    NSDictionary *hits = @{ @"hr": [NSValue valueWithCGRect:CGRectMake(numX, yII, numW, hII + hV)],
                            @"spo2": [NSValue valueWithCGRect:CGRectMake(numX, yPl, numW, hPl)],
                            @"art": [NSValue valueWithCGRect:CGRectMake(numX, yArt, numW, hArt)],
                            @"etco2": [NSValue valueWithCGRect:CGRectMake(numX, yCO2, numW * 0.55, hCO2)],
                            @"rr": [NSValue valueWithCGRect:CGRectMake(numX + numW * 0.55, yCO2, numW * 0.45, hCO2)],
                            @"nibp": [NSValue valueWithCGRect:CGRectMake(nx, yNibp, sx - nx, hNibp)] };   // solo valore + PAM
    NSArray *order = @[@"hr", @"spo2", @"art", @"etco2", @"rr", @"nibp"];
    for (NSUInteger i = 0; i < order.count; i++) {
        UIButton *hb = [UIButton buttonWithType:UIButtonTypeCustom];
        hb.frame = [hits[order[i]] CGRectValue]; hb.tag = (NSInteger)i;
        [hb addTarget:self action:@selector(hitParam:) forControlEvents:UIControlEventTouchUpInside];
        NSString *pk = order[i];
        __weak MonitorViewController *wl = self;
        SFLongPressAttach(hb, 2.5, ^{ [wl resolveTechFromMonitor:([pk isEqualToString:@"hr"] || [pk isEqualToString:@"rr"]) ? @"ecg" : pk]; });   // ANDROID (IN-12)
        [self.view addSubview:hb];
    }

    // tocco sulle tracce = collegare il sensore al paziente (solo collegare: un nuovo tocco non scollega)
    NSArray *traceHits = @[ @[_ecg2, @"ecg"], @[_ecgV, @"ecg"], @[_pleth, @"spo2"], @[_art, @"art"], @[_capno, @"etco2"] ];
    for (NSArray *th in traceHits) {
        UIButton *tb = [UIButton buttonWithType:UIButtonTypeCustom];
        tb.frame = [th[0] frame];
        tb.accessibilityIdentifier = th[1];
        [tb addTarget:self action:@selector(connectSensor:) forControlEvents:UIControlEventTouchUpInside];
        NSString *sk = th[1]; __weak MonitorViewController *wl = self;
        SFLongPressAttach(tb, 2.5, ^{ [wl resolveTechFromMonitor:sk]; });                                   // ANDROID (IN-12)
        [self.view addSubview:tb];
    }
    // bracciale: si mette toccando la colonna delle scritte di stato della NIBP (non apre mai il menu allarmi)
    UIButton *cuff = [UIButton buttonWithType:UIButtonTypeCustom];
    cuff.frame = CGRectMake(sx, yNibp, sw + 4, hNibp);                       // accostato (non sovrapposto) all'area del valore
    cuff.accessibilityIdentifier = @"nibp";
    [cuff addTarget:self action:@selector(connectSensor:) forControlEvents:UIControlEventTouchUpInside];
    { __weak MonitorViewController *wl = self; SFLongPressAttach(cuff, 2.5, ^{ [wl resolveTechFromMonitor:@"nibp"]; }); }   // ANDROID (IN-12)
    [self.view addSubview:cuff];

    // temperatura e refill capillare (sopra i pulsanti)
    [self label:CGRectMake(numX + 6, yNibp + 6, 130, 18) size:15 bold:YES color:SL_TEMP align:NSTextAlignmentLeft].text = @"TEMP  °C";
    _tempValue = [self label:CGRectMake(numX, yNibp + 28, numW * 0.5, hNibp - 36) size:56 bold:YES color:SL_TEMP align:NSTextAlignmentCenter];
    _temp2Label = [self label:CGRectMake(numX + numW * 0.5 - 104, yNibp + 6, 100, 18) size:15 bold:YES color:SL_TEMP align:NSTextAlignmentRight];   // ANDROID (IN-13): T2
    _crtTitle = [self label:CGRectMake(numX + numW * 0.5 + 6, yNibp + 6, 140, 18) size:15 bold:YES color:SL_WHITE align:NSTextAlignmentLeft];
    _crtTitle.text = @"REFILL  s";
    _crtValue = [self label:CGRectMake(numX + numW * 0.5, yNibp + 28, numW * 0.5, hNibp - 36) size:56 bold:YES color:SL_WHITE align:NSTextAlignmentCenter];
    _crtLine = [[UIView alloc] initWithFrame:CGRectMake(numX + numW * 0.5, yNibp + 8, 1, hNibp - 16)];
    _crtLine.backgroundColor = SL_LINE; [self.view addSubview:_crtLine];
    // refill: è un esame clinico, non una misura del monitor -> si vede solo dopo averlo "eseguito" (tocco sul valore)
    UIButton *crtHit = [UIButton buttonWithType:UIButtonTypeCustom];
    crtHit.frame = CGRectMake(numX + numW * 0.5, yNibp, numW * 0.5, hNibp);
    [crtHit addTarget:self action:@selector(assessCrt) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:crtHit]; _crtHit = crtHit;
    // ANDROID (audit 21/11): il titolo «ICU» non apre più nulla: il layout si sceglie SOLO dal menu ☰ dell'istruttore
    UIButton *tempHit = [UIButton buttonWithType:UIButtonTypeCustom];      // sonda: si collega toccando il valore
    tempHit.frame = CGRectMake(numX, yNibp, numW * 0.5, hNibp); tempHit.accessibilityIdentifier = @"temp";
    [tempHit addTarget:self action:@selector(tempTapped:) forControlEvents:UIControlEventTouchUpInside];   // ANDROID (IN-09): menu T
    [self.view addSubview:tempHit];
    _nibpButton = [self button:@"AVVIA\nNIBP" frame:CGRectMake(8, yNibp + 14, nx - 18, hNibp - 26) color:SL_NIBP action:@selector(startNibp)];
    _nibpButton.titleLabel.numberOfLines = 2; _nibpButton.titleLabel.textAlignment = NSTextAlignmentCenter;
    _nibpButton.titleLabel.font = [UIFont boldSystemFontOfSize:20];

    // --- barra inferiore ---
    [self line:CGRectMake(0, bottom, W, 1)];
    UILabel *sim = [self label:CGRectMake(10, bottom + 5, 320, 24) size:16 bold:YES color:SL_AMBER align:NSTextAlignmentLeft];
    sim.text = @"SIMULAZIONE — NON PER USO CLINICO"; sim.adjustsFontSizeToFitWidth = YES; sim.minimumScaleFactor = 0.8;
    // batteria (vera, dell'iPad, o simulata): icona che si riempie col livello, percentuale, fulmine se in carica
    [UIDevice currentDevice].batteryMonitoringEnabled = YES;
    CGFloat bx = 340, by = bottom + 9;
    _battBody = [[UIView alloc] initWithFrame:CGRectMake(bx, by, 38, 17)];
    _battBody.layer.borderWidth = 1.5; _battBody.layer.borderColor = SL_GREY.CGColor; _battBody.layer.cornerRadius = 3;
    [self.view addSubview:_battBody];
    UIView *nub = [[UIView alloc] initWithFrame:CGRectMake(bx + 38, by + 5, 3, 7)]; nub.backgroundColor = SL_GREY; [self.view addSubview:nub];
    _battFill = [[UIView alloc] initWithFrame:CGRectMake(2.5, 2.5, 33, 12)]; _battFill.layer.cornerRadius = 1.5;
    [_battBody addSubview:_battFill];
    _battBolt = [CAShapeLayer layer];
    _battBolt.path = SFBoltPath(CGRectMake(0, 0, 14, 20)).CGPath; _battBolt.frame = CGRectMake(bx + 46, by - 2, 14, 20);
    _battBolt.fillColor = SL_YELLOW.CGColor; _battBolt.hidden = YES;
    [self.view.layer addSublayer:_battBolt];
    _battPct = [self label:CGRectMake(bx + 64, bottom + 5, 70, 24) size:16 bold:YES color:SL_WHITE align:NSTextAlignmentLeft];
    // ANDROID (IN-14): tasto discreto «TREND» nella barra inferiore (apre la finestra dei trend, di nuovo = chiude)
    _trendButton = [self button:@"TREND" frame:CGRectMake(484, bottom + 3, 92, 28) color:SL_GREY action:@selector(toggleTrend)];
    _trendButton.titleLabel.font = [UIFont boldSystemFontOfSize:14]; _trendButton.accessibilityIdentifier = @"TREND";
    // ICU come Android: NESSUNA presa a schermo. Le sonde si collegano toccando la traccia vuota o il riquadro del parametro
    // (bracciale: colonna di stato NIBP; T: valore). Le prese nella barra inferiore (porting 04/12) sono state tolte il 05/12
    // su richiesta dell'utente. _icuSockets resta nil.
    _netLabel = [self label:CGRectMake(W - 380, bottom + 6, 330, 22) size:13 bold:NO color:SL_GREY align:NSTextAlignmentRight];
    _infoButton = [UIButton buttonWithType:UIButtonTypeInfoLight];
    _infoButton.tintColor = SL_GREY;
    _infoButton.frame = CGRectMake(W - 44, bottom + 1, 40, 32);
    [_infoButton addTarget:self action:@selector(toggleInfo) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_infoButton];
    _infoButton.hidden = YES;               // ANDROID (menu ☰ 21/11): la (i) è nel menu ☰ («Informazioni e collegamenti»)
    // piè di pagina dei layout dei dispositivi (in basso a sinistra, zona libera in tutti i modelli): indirizzo + (i)
    _altFooter = [UIButton buttonWithType:UIButtonTypeCustom];
    _altFooter.frame = CGRectMake(4, H - 46, 116, 42);
    _altFooter.layer.backgroundColor = [UIColor colorWithRed:0.08 green:0.09 blue:0.11 alpha:0.88].CGColor;
    _altFooter.layer.cornerRadius = 8; _altFooter.layer.borderWidth = 1; _altFooter.layer.borderColor = [UIColor colorWithWhite:0.45 alpha:1].CGColor;
    _altFooter.accessibilityIdentifier = @"FOOTER-INFO"; _altFooter.hidden = YES;
    [_altFooter addTarget:self action:@selector(toggleInfo) forControlEvents:UIControlEventTouchUpInside];
    UIButton *fi = [UIButton buttonWithType:UIButtonTypeInfoLight];
    fi.tintColor = [UIColor colorWithWhite:0.85 alpha:1]; fi.userInteractionEnabled = NO;
    fi.frame = CGRectMake(2, 9, 24, 24);
    [_altFooter addSubview:fi];
    _altFooterText = [[UILabel alloc] initWithFrame:CGRectMake(27, 3, 86, 36)];
    _altFooterText.numberOfLines = 2; _altFooterText.font = [UIFont boldSystemFontOfSize:10.5];
    _altFooterText.textColor = [UIColor colorWithWhite:0.92 alpha:1]; _altFooterText.adjustsFontSizeToFitWidth = YES; _altFooterText.minimumScaleFactor = 0.6;
    _altFooterText.userInteractionEnabled = NO;
    [_altFooter addSubview:_altFooterText];
    [self.view addSubview:_altFooter];

    // pannello "Collegamento del controller" (tasto (i) di ogni layout): rete Wi-Fi / diretto, PIN, reti, volumi
    _connect = [[SFConnectPanel alloc] initWithFrame:CGRectMake(0, 0, W, H)];
    _infoPanel = _connect;
    _infoPanel.hidden = YES;
    __weak MonitorViewController *weakPanel = self;
    _connect.info = ^NSDictionary *{ return [weakPanel connectInfo]; };
    _connect.onClose = ^{ MonitorViewController *m = weakPanel; if (m) m->_infoPanel.hidden = YES; };
    _connect.onVolumes = ^{ [weakPanel showVolumes]; };
    [self.view addSubview:_infoPanel];

    // cassetto del defibrillatore: pulsante DEFIB nell'intestazione, si apre sopra Pleth/ART/CO2/NIBP
    _drawerTab.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    _muteButton.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    _drawerY = yPl;
    _drawer = [[DefibDrawerView alloc] initWithFrame:CGRectMake(0, H, W, bottom - yPl) state:_state engine:_engine sound:_sound];
    _drawer.hidden = YES;
    __weak MonitorViewController *weakSelf = self;
    _drawer.onClose = ^{ [weakSelf toggleDrawer]; };
    [self.view addSubview:_drawer];

    // i limiti di allarme stanno SOPRA i riquadri colorati dei valori in allarme
    for (UILabel *l in @[_hrLimits, _spo2Limits, _artLimits, _etco2Limits, _rrLimits, _nibpLimits]) [self.view bringSubviewToFront:l];
    [self.view bringSubviewToFront:_drawer];
    [self.view bringSubviewToFront:_drawerTab];
    [self.view bringSubviewToFront:_infoPanel];

    NSTimeInterval now = CACurrentMediaTime();
    for (TraceView *t in [self traces]) [t resetAtTime:now];
    _snap = [_state snapshot];
    [_engine updateWithSnapshot:_snap];
    _lastRevision = _snap.revision;
    [_drawer updateWithSnapshot:_snap];
    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:@"sf_layout"];
    if (saved && ![saved isEqualToString:_snap.layout]) [_state applyCommand:@{@"command": @"set_layout", @"value": saved} error:NULL];
    _layoutShown = @"generic_icu";

    // All'avvio dello scenario il monitor è SPENTO: GENERIC ICU mostra lo standby,
    // un tocco accende il monitoraggio. Lo stato di accensione è condiviso tra i layout.
    _standby = [[UIView alloc] initWithFrame:self.view.bounds];
    _standby.backgroundColor = [UIColor blackColor];
    UIButton *sbHit = [UIButton buttonWithType:UIButtonTypeCustom];
    sbHit.frame = _standby.bounds; sbHit.accessibilityIdentifier = @"STANDBY";
    [sbHit addTarget:self action:@selector(standbyTapped) forControlEvents:UIControlEventTouchUpInside];
    [_standby addSubview:sbHit];
    UILabel *sbT = [[UILabel alloc] initWithFrame:CGRectMake(0, H / 2 - 76, W, 64)];
    sbT.text = @"Standby"; sbT.font = [UIFont boldSystemFontOfSize:54];
    sbT.textColor = [UIColor colorWithWhite:0.85 alpha:1]; sbT.textAlignment = NSTextAlignmentCenter;
    sbT.userInteractionEnabled = NO; [_standby addSubview:sbT];
    UILabel *sbS = [[UILabel alloc] initWithFrame:CGRectMake(0, H / 2 + 2, W, 30)];
    sbS.text = @"tocca per iniziare il monitoraggio"; sbS.font = [UIFont systemFontOfSize:21];
    sbS.textColor = [UIColor colorWithWhite:0.52 alpha:1]; sbS.textAlignment = NSTextAlignmentCenter;
    sbS.userInteractionEnabled = NO; [_standby addSubview:sbS];
    // ANDROID (menu ☰ 21/11): anche in standby tutto passa dal menu ☰ (niente targhetta né (i)); le prese restano toccabili
    _standby.hidden = _state.devicePowered;
    [self.view addSubview:_standby];
    [self.view bringSubviewToFront:_icuSockets];
    [self.view bringSubviewToFront:_infoPanel];
    [self wireEcg12Tx];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(showCentraleReplies) name:SFSessionLogReplyNotification object:nil];
    [self placeMenuButton];

    [self showSplash:NO];

    [self refreshNetwork];
    [self updateNumerics];
    [self slowTick:now];
}

- (NSArray<TraceView *> *)traces { return @[_ecg2, _ecgV, _pleth, _art, _capno]; }

#pragma mark - Ciclo di rendering

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self startRendering];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopRendering];
}

- (void)startRendering {
    if (!_sound.running && ![_sound start]) SFLog(@"audio non disponibile: %@", _sound.lastError);
    if (_link) return;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)];
    _link.frameInterval = _frameInterval;      // API iOS 3.1+ (preferredFramesPerSecond è iOS 10)
    [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)stopRendering {
    [_link invalidate]; _link = nil;
    [_sound setPumpRunning:NO pressure:0];
    [_sound setAlarm:SFAlarmSoundNone];
}

- (void)frame:(CADisplayLink *)link {
    // AUDIT FLUIDITÀ (05/12): l'orologio del frame è l'istante del vsync (link.timestamp, regolare) e non l'ora del
    // callback (che varia di qualche ms): ogni frame le tracce avanzano dello stesso numero di pixel, niente scatti
    NSTimeInterval t0 = CACurrentMediaTime();
    NSTimeInterval now = (link.timestamp > 0 && t0 - link.timestamp < 0.1) ? link.timestamp : t0;
    [SFPerfProbe frameBegin:link now:t0];
    [_state tickAtTime:t0];   // il cuore segue l'orologio dei comandi (mai indietro rispetto a un comando appena arrivato)
    SLSnapshot *s = [_state snapshot];
    _snap = s;
    [SFPerfProbe section:0 since:t0];
    CFTimeInterval pt = CACurrentMediaTime();
    if (s.revision != _lastRevision) {
        _lastRevision = s.revision;
        [_engine updateWithSnapshot:s];
        [self updateNumerics];
        [_drawer updateWithSnapshot:s];
        if (![s.layout isEqualToString:_layoutShown]) {
            [self applyLayout:s.layout];
            s = _snap;                    // ANDROID (BugFix #1b): il nuovo layout riceve lo stato aggiornato (DAE/carica/pacing chiusi)
        }
        if (_alt && !_alt.hidden) [_alt updateWithSnapshot:s];
        // 05/12 metronomo del docente: indicatore RCP generico (solo layout senza feedback e se richiesto), in alto al centro
        if (s.cprRateDisplay && !_cprBadge) { _cprBadge = [[SFCprRateBadge alloc] initWithFrame:CGRectZero]; [self.view addSubview:_cprBadge]; }
        if (_cprBadge) {
            CGFloat bx = floor((self.view.bounds.size.width - _cprBadge.bounds.size.width) / 2);
            if (_cprBadge.frame.origin.x != bx) _cprBadge.frame = CGRectMake(bx, 30, _cprBadge.bounds.size.width, _cprBadge.bounds.size.height);
            BOOL was = _cprBadge.hidden; [_cprBadge updateWithSnapshot:s];
            if (was && !_cprBadge.hidden) [self.view bringSubviewToFront:_cprBadge];      // sopra il layout quando compare (i menu aperti dopo restano sopra)
        }
        [_icuSockets syncWithSnapshot:s];
        [SFPerfProbe section:1 since:pt];
    }
    pt = CACurrentMediaTime();
    // ANDROID (onde 22/11): all'accensione, alla ripresa e al cambio di layout le onde ripartono TUTTE dal bordo sinistro
    {
        BOOL altNow = _alt && !_alt.hidden;
        BOOL onNow = s.simulationRunning && (altNow ? (![_alt poweredOff] || _state.devicePowered) : _state.devicePowered);
        if ((onNow && !_sweepWasOn) || ![_sweepLayout isEqualToString:_layoutShown]) [SFSweep setEpoch:now];
        _sweepWasOn = onNow; _sweepLayout = _layoutShown;
    }
    [_drawer tick:now snapshot:s visible:_drawerOpen];
    BOOL lp = _alt && !_alt.hidden;
    if (lp && _state.devicePowered != _powerPushed) [_alt setDevicePowered:_state.devicePowered];   // reset o comando esterno
    _powerPushed = _state.devicePowered;
    if (_standby) _standby.hidden = lp || _state.devicePowered;
    if (lp) [_alt tick:now snapshot:s];
    [SFPerfProbe section:2 since:pt]; pt = CACurrentMediaTime();
    if (lp) {
        if (![_alt poweredOff]) [self beatSoundsAt:now snapshot:s];   // le tracce GENERIC ICU sono nascoste: non si disegnano
    } else if (s.simulationRunning && _state.devicePowered) {
        for (TraceView *t in [self traces]) [t advanceTo:now];
        [self beatSoundsAt:now snapshot:s];
    } else {
        for (TraceView *t in [self traces]) [t resetAtTime:now];
    }
    [SFPerfProbe section:3 since:pt]; pt = CACurrentMediaTime();
    [self nibpSoundsAt:now snapshot:s];
    // ANDROID (suoni 25/11): CARICA premuto senza piastre o senza cavo: suono di errore, su qualsiasi layout
    { NSInteger q = s.defib.chargeRefusedSeq; if (_lastChargeRefused >= 0 && q > _lastChargeRefused) [_sound errorBuzz]; _lastChargeRefused = q; }
    // ANDROID (guscio 25/11): scarica erogata, su qualsiasi layout e modo: «cia-clack» del relè (i layout non lo suonano più)
    { NSInteger q = s.defib.shockCount; if (_lastShockHeard >= 0 && q > _lastShockHeard) [_sound shockSound]; _lastShockHeard = q; }
    // ANDROID (guscio 25/11): volume di sistema del tablet comandato dal controller; ogni secondo si rilegge quello vero
    {
        NSInteger q = s.tabletVolumeSeq;
        if (_lastTabVolSeq >= 0 && q > _lastTabVolSeq && s.tabletVolume >= 0) { [SFTabletVolume setPercent:s.tabletVolume]; [_sound txProgress]; _lastTabVolRead = 0; }
        _lastTabVolSeq = q;
        if (now - _lastTabVolRead >= 1.0) { _lastTabVolRead = now; NSInteger pc = [SFTabletVolume percent]; if (pc >= 0 && pc != s.tabletVolume) [_state reportTabletVolume:pc]; }
    }
    [SFPerfProbe section:4 since:pt]; pt = CACurrentMediaTime();
    if (now - _lastSlowTick >= 0.25) { [self slowTick:now]; [SFPerfProbe section:5 since:pt]; }

    double cost = CACurrentMediaTime() - t0;
    [SFPerfProbe frameCallbackEnd:t0 + cost];
    _frameCostAvg = _frameCostAvg * 0.95 + cost * 0.05;
    // AUDIT BATTERIA (05/12): dispositivo SPENTO (niente tracce, bip né metronomo) = 10 fps; spie e scritte vanno a 4 Hz
    // (slowTick) e restano uguali. All'accensione si torna subito a 30 fps (al massimo 100 ms dopo il comando)
    // (i DAE rispondono sempre poweredOff = YES: per loro conta devicePowered, come per l'origine del tracciato sopra)
    BOOL idleOff = (lp ? ([_alt poweredOff] && !_state.devicePowered) : !_state.devicePowered) && !_drawerOpen;
    if (!idleOff) {
        if (_frameInterval == 2 && _frameCostAvg > 0.024) {
            _frameInterval = 3;
            SFLog(@"rendering ridotto a 20 fps (costo medio frame %.1f ms)", _frameCostAvg * 1000);
        } else if (_frameInterval == 3 && _frameCostAvg < 0.014) {      // carico passato: si torna a 30 fps
            _frameInterval = 2;
            SFLog(@"rendering di nuovo a 30 fps (costo medio frame %.1f ms)", _frameCostAvg * 1000);
        }
    }
    NSInteger want = idleOff ? 6 : _frameInterval;
    if (link.frameInterval != want) link.frameInterval = want;
}

#pragma mark - Suoni sincronizzati

// Bip a ogni battito: sorgente ECG (QRS) se gli elettrodi sono collegati, altrimenti polso SpO2.
// Tono legato alla SpO2 quando è misurabile, fisso altrimenti (come i monitor reali).
- (void)beatSoundsAt:(NSTimeInterval)now snapshot:(SLSnapshot *)s {
    NSTimeInterval beat = -1;
    // il bip parte con un piccolo anticipo pari alla latenza dell'audio, così si sente quando il QRS compare sullo schermo
    const NSTimeInterval kAudioLead = 0.04;
    if (s.ecgConnected && s.ecgOrganized) {
        beat = [_engine lastBeatAtOrBefore:now + kAudioLead];
    } else if (s.spo2Displayable) {
        NSTimeInterval b = [_engine lastPerfusedBeatAtOrBefore:now + kAudioLead - 0.22];   // arrivo del polso al dito
        beat = b >= 0 ? b + 0.22 : -1;
    }
    BOOL isNew = beat > 0 && beat > _lastBeepBeat + 0.05;
    if (isNew) {
        _lastBeepBeat = beat;
        _hrHeart.alpha = 1.0;
        if (s.qrsBeepEnabled && now - beat < 0.2) {
            // ALLARMI (05/12): tono del profilo del layout (segue la SpO2 se misurabile, come il dispositivo)
            [_sound beatBeepFromECG:(s.ecgConnected && s.ecgOrganized) spo2:s.monSpo2 valid:(s.spo2Displayable && s.monSpo2 >= 0)];   // ANDROID: tono dalla SpO2 a schermo (monSpo2)
        }
    } else if (now - _lastBeepBeat > 0.15) {
        _hrHeart.alpha = 0.15;
    }
}

- (void)nibpSoundsAt:(NSTimeInterval)now snapshot:(SLSnapshot *)s {
    double p = 0; NSInteger step = -1;
    SLNibpPhase ph = [s nibpPhaseAt:now pressure:&p step:&step];
    [_sound setPumpRunning:(ph == SLNibpPhaseInflating) pressure:p];
    if (ph == SLNibpPhaseDeflating && step != _lastNibpStep) [_sound valveStep];
    if (ph == SLNibpPhaseDumping && _lastNibpPhase != SLNibpPhaseDumping) [_sound valveDump];
    _lastNibpPhase = ph; _lastNibpStep = (ph == SLNibpPhaseDeflating) ? step : -1;
}

#pragma mark - Aggiornamenti

static NSString *SLLim(NSInteger hi, NSInteger lo) {
    if (hi >= 0 && lo >= 0) return [NSString stringWithFormat:@"%ld\n%ld", (long)hi, (long)lo];
    return [NSString stringWithFormat:@"%ld", (long)(hi >= 0 ? hi : lo)];
}

- (void)updateNumerics {
    SLSnapshot *s = _snap;
    _sound.volume = s.volume / 100.0;

    // ECG (ANDROID: numeri «misurati» del cuore, campi mon…)
    NSInteger hr = s.monDisplayedHeartRate;
    // ritmi di arresto riconosciuti dall'ECG: sigla al posto del numero
    NSString *code = nil;
    if (s.ecgConnected) {
        if ([s.rhythm isEqualToString:SLRhythmVentricularTachy] || [s.rhythm isEqualToString:SLRhythmVentricularTachyPulse]) code = @"TV";
        else if ([s.rhythm isEqualToString:SLRhythmVentricularFib]) code = @"FV";
        else if ([s.rhythm isEqualToString:SLRhythmAsystole] && !s.defib.paceCapture) code = @"Asy";
    }
    if (hr > 0 && !code) hr = MAX(1, hr + lround(_jHR * ([s.rhythm isEqualToString:SLRhythmAtrialFibrillation] ? 2.5 : 1.0)));
    _hrValue.text = code ?: (hr < 0 ? @"---" : [NSString stringWithFormat:@"%ld", (long)hr]);
    _hrLimits.text = [s alarmOn:@"hr"] ? SLLim([s limit:@"hr_high"], [s limit:@"hr_low"]) : @"OFF";
    // ANDROID (IN-01): «SCOLLEGATI» solo se gli elettrodi erano in uso; mai collegati = «NON COLLEGATI»
    NSString *leadsOff = s.ecgConnected ? nil : (s.ecgLeadsOffAlarm ? @"ELETTRODI SCOLLEGATI" : @"ELETTRODI NON COLLEGATI");
    _ecg2.noSignalText = leadsOff; _ecg2.disconnected = !s.ecgConnected;
    _ecgV.noSignalText = leadsOff; _ecgV.disconnected = !s.ecgConnected;

    // SpO2
    BOOL spo2ok = s.spo2Displayable;
    _spo2Value.text = [self spo2TextAt:CACurrentMediaTime() snapshot:s];
    _prValue.text = spo2ok ? (s.monPulseRate < 0 ? @"--" : [NSString stringWithFormat:@"%ld", (long)MAX(1, s.monPulseRate + lround(_jHR))]) : @"--";
    _spo2Limits.text = [s alarmOn:@"spo2"] ? SLLim([s limit:@"spo2_high"] > 0 ? [s limit:@"spo2_high"] : -1, [s limit:@"spo2_low"]) : @"OFF";   // ANDROID (IN-09)
    _pleth.disconnected = !s.spo2Connected;
    _pleth.flatWhenNoSignal = s.spo2Connected && (!s.pulsePresent || s.spo2Searching);   // collegata ma senza polso: linea piatta
    _pleth.noSignalText = !s.spo2Connected ? (s.spo2ProbeOffAlarm ? @"SONDA SpO2 SCOLLEGATA" : @"SONDA SpO2 NON COLLEGATA")
                        : (s.spo2Searching ? @"RICERCA POLSO…" : (!s.pulsePresent ? @"NESSUN POLSO" : nil));

    // ART
    if (s.artConnected && (s.artNoNumbers || s.monArtSystolic < 0)) {          // ANDROID (IN-03): zero in corso / da azzerare
        _artValue.text = @"---/---"; _artMap.text = @"(---)";
    } else if (s.artConnected) {
        NSInteger as = s.monArtSystolic, ad = s.monArtDiastolic;
        if (s.pulsePresent && !s.artOccluded) { as = MAX(1, as + lround(_jSys)); ad = MAX(0, MIN(as - 5, ad + lround(_jDia))); }
        _artValue.text = [NSString stringWithFormat:@"%ld/%ld", (long)as, (long)ad];
        _artMap.text = [NSString stringWithFormat:@"(%ld)", (long)((as + 2 * ad) / 3)];
    } else { _artValue.text = @"--/--"; _artMap.text = @""; }
    _artLimits.text = [s alarmOn:@"art"] ? SLLim([s limit:@"art_sys_high"], [s limit:@"art_sys_low"]) : @"OFF";   // ANDROID (IN-09)
    _ppvLabel.text = s.ppvShown >= 0 ? [NSString stringWithFormat:@"PPV %ld %%", (long)s.ppvShown] : (SFArtLineStatus(s) ?: @"");
    // ANDROID (IN-13): PVC nella riga ART (traccia sotto, numero sotto la media) solo col trasduttore collegato
    if (!_icuHidden && s.cvpConnected != _cvpShown) {
        _cvpShown = s.cvpConnected;
        NSTimeInterval tn = CACurrentMediaTime();
        _art.frame = _cvpShown ? CGRectMake(_artRow.origin.x, _artRow.origin.y, _artRow.size.width, 74) : _artRow;
        _cvpTrace.hidden = !_cvpShown; [_cvpTrace resetAtTime:tn]; [_art resetAtTime:tn];
    }
    _cvpValue.text = !s.cvpConnected ? @"" : (s.cvpNeedsZero ? @"PVC  AZZERARE" : (s.monCvp < 0 ? @"PVC  ---" : [NSString stringWithFormat:@"PVC  %ld", (long)s.monCvp]));
    _art.noSignalText = s.artConnected ? nil : (s.artLineOffAlarm ? @"TRASDUTTORE ART SCOLLEGATO" : @"TRASDUTTORE ART NON COLLEGATO"); _art.disconnected = !s.artConnected;

    // CO2 / FR (FR da capnografia; se CO2 assente, da impedenza toracica ECG)
    _etco2Value.text = (s.etco2Connected && s.monRespRate > 0) ? SFNumStr(s.monEtco2, @"--") : @"--";
    _etco2Limits.text = [s alarmOn:@"etco2"] ? SLLim([s limit:@"etco2_high"], [s limit:@"etco2_low"]) : @"OFF";
    _rrLabel.text = @"FR  atti/min";   // misurata: da capnografia oppure, senza CO2, dall'impedenza toracica degli elettrodi ECG
    _rrValue.text = (s.etco2Connected || s.ecgConnected) ? SFNumStr(s.monRespRate, @"--") : @"--";
    _rrLimits.text = [s alarmOn:@"rr"] ? SLLim([s limit:@"rr_high"], [s limit:@"rr_low"]) : @"OFF";
    // ANDROID (ICU 21/11): con la linea occlusa (distrattore) il sensore è collegato: la traccia dice l'occlusione
    _capno.noSignalText = s.etco2Connected ? nil : ([s.technicalAlarms containsObject:@"etco2_occlusion"] ? @"CO2 LINEA OCCLUSA" : @"SENSORE CO2 NON COLLEGATO");
    _capno.disconnected = !s.etco2Connected;

    // NIBP
    if (s.nibpLastSystolic >= 0) {
        _nibpValue.text = [NSString stringWithFormat:@"%ld/%ld", (long)s.nibpLastSystolic, (long)s.nibpLastDiastolic];
        _nibpMap.text = [NSString stringWithFormat:@"(%ld)", (long)s.meanArterialPressure];
    } else if (s.nibpStatus == SLNibpError && [s.nibpError isEqualToString:@"no_pulse"]) {
        _nibpValue.text = @"?/?"; _nibpMap.text = @"";             // misura fallita: nessun polso rilevato
    } else { _nibpValue.text = @"---/---"; _nibpMap.text = @""; }
    _nibpLimits.text = [s alarmOn:@"nibp"] ? SLLim([s limit:@"nibp_sys_high"], [s limit:@"nibp_sys_low"]) : @"OFF";   // ANDROID (IN-09)

    // temperatura (solo con la sonda) e refill capillare (valutazione clinica impostata dall'istruttore)
    _tempValue.text = s.tempConnected ? SFNumTenths(s.monTemperatureTenths, @"--") : @"--.-";
    _temp2Label.text = s.temp2Connected ? [@"T2  " stringByAppendingString:SFNumTenths(s.monTemperature2Tenths, @"--.-")] : @"";   // ANDROID (IN-13)
    [self updateCrt];
    if (_menuPanel && !_menuDim.hidden) [self refreshMenu];

}

- (void)slowTick:(NSTimeInterval)now {
    [_sound idleTick:now];   // AUDIT BATTERIA (05/12): coda audio in pausa nel silenzio
    [self updateBattery];
    _lastSlowTick = now;
    _tick++;
    if (_tick % 2 == 0) _flashOn = !_flashOn;       // lampeggio a 1 Hz
    _clock.text = [_clockFmt stringFromDate:[SFWallClock now]];   // ANDROID (ora 22/11): ora sincronizzata con il controller

    // stato NIBP con pressione del bracciale in tempo reale
    SLSnapshot *s = _snap;
    double p = 0; NSInteger step = -1;
    SLNibpPhase ph = [s nibpPhaseAt:now pressure:&p step:&step];
    if (s.nibpStatus == SLNibpMeasuring) {
        NSString *what = ph == SLNibpPhaseInflating ? @"Gonfiaggio" : ph == SLNibpPhaseDumping ? @"Sgonfiaggio" : @"Misurazione";
        _nibpStatus.text = [NSString stringWithFormat:@"%@…  bracciale %ld mmHg", what, (long)lround(p)];
    } else if (s.nibpStatus == SLNibpError) {
        _nibpStatus.text = [s.nibpError isEqualToString:@"cuff"] ? @"Errore: bracciale non collegato / perdita"
                         : [s.nibpError isEqualToString:@"timeout"] ? @"Tempo di misura superato"          // ANDROID (IN-18)
                         : ([s.nibpError isEqualToString:@"motion"] ? @"Artefatto da movimento: misura non riuscita" : @"Nessun polso rilevato");
    } else if (s.nibpStatus == SLNibpComplete && s.nibpMeasuredAt) {
        _nibpStatus.text = [NSString stringWithFormat:@"Ultima misura %@", [_nibpFmt stringFromDate:s.nibpMeasuredAt]];
    } else {
        _nibpStatus.text = s.nibpConnected ? @"Nessuna misura" : @"Bracciale non collegato";
    }

    // SpO2 in bassa perfusione: il "?" SOSTITUISCE il valore a intermittenza (come i monitor reali)
    // ciclo di 3 s: "?" per 2 s, valore per 1 s
    // variabilità fisiologica: piccola deriva casuale limitata, aggiornata ogni ~2 s (come i numerici dei monitor reali)
    if (now - _lastJitter >= 2.0) {
        _lastJitter = now;
        double (^walk)(double, double) = ^double(double v, double lim) {
            v += ((double)arc4random_uniform(1001) / 1000.0 - 0.5) * lim * 0.9;
            return MAX(-lim, MIN(lim, v * 0.85));
        };
        _jHR = walk(_jHR, 2.0); _jSpO2 = walk(_jSpO2, 1.0); _jSys = walk(_jSys, 3.0); _jDia = walk(_jDia, 2.0);
        [self updateNumerics];
        if (_alt && !_alt.hidden) { _snap = [_state snapshot]; [_alt updateWithSnapshot:_snap]; }   // anche i dispositivi: valori non fissi (stato attuale, mai una copia vecchia)
    }
    _spo2Value.text = [self spo2TextAt:now snapshot:s];
    if (_crtAssessAt > 0) [self updateCrt];

    // NIBP automatica: etichetta e barra che si accorcia
    if (s.nibpIntervalMin > 0) {
        double rem = MAX(0, s.nibpNextAt - now), tot = s.nibpIntervalMin * 60.0;
        _nibpAutoLabel.text = [NSString stringWithFormat:@"AUTO ogni %ld min\nprossima tra %ld:%02ld",
                               (long)s.nibpIntervalMin, (long)rem / 60, (long)rem % 60];
        _nibpBarTrack.hidden = NO;
        CGRect f = _nibpBarTrack.bounds; f.size.width = f.size.width * MIN(1.0, rem / tot);
        _nibpBarFill.frame = f;
    } else {
        _nibpAutoLabel.text = @""; _nibpBarTrack.hidden = YES;
    }

    // allarmi
    _alarmResult = [AlarmManager evaluate:s];
    // ALLARMI (05/12): profilo del layout (SFAlarmProfiles): melodie, durata della pausa audio, nuovo allarme in pausa
    [_sound setLayoutProfile:s.layout];
    SFSoundProfile prof = [_sound profile];
    if (fabs(_state.muteDuration - prof.pauseSec) > 0.5) _state.muteDuration = prof.pauseSec;   // anche «Silenzia» dal controller
    if (_pauseGuard) [_pauseGuard setValue:@(prof.pauseBreak) forKey:@"breakMode"];
    // ANDROID (IN-04): un NUOVO allarme alto letale durante la pausa audio la interrompe (guardia del cuore, se c'è)
    SEL gsel = NSSelectorFromString(@"update:result:");
    if (_pauseGuard && [_pauseGuard respondsToSelector:gsel]
        && ((BOOL (*)(id, SEL, BOOL, id))objc_msgSend)(_pauseGuard, gsel, s.alarmsMuted && s.simulationRunning, _alarmResult)) {
        [_state applyCommand:@{@"command": @"mute_alarms", @"value": @NO} error:NULL];
        _snap = [_state snapshot];
    }
    SFAlarmSound snd = SFAlarmSoundNone;
    if (!s.alarmsMuted) {
        if (_alarmResult.level == SLAlarmHigh) snd = SFAlarmSoundHigh;
        else if (_alarmResult.level == SLAlarmMedium) snd = SFAlarmSoundMedium;
        else if (_alarmResult.level == SLAlarmTechnical) snd = SFAlarmSoundLow;
    }
    if (snd == SFAlarmSoundNone && !s.alarmsMuted && SFExtraTechnicalAlarms(s).count) snd = SFAlarmSoundLow;   // ANDROID (ICU 21/11): CO2 occlusa, batteria
    // ALLARMI (05/12): allarmi memorizzati (latched) che continuano a suonare fino alla conferma, dove il dispositivo lo fa
    SEL lsel = NSSelectorFromString(@"latchedAlarmLevel");
    if (!s.alarmsMuted && prof.latchAudible && _alt && !_alt.hidden && [_alt respondsToSelector:lsel]) {
        NSInteger ll = ((NSInteger (*)(id, SEL))objc_msgSend)(_alt, lsel);
        if (ll >= prof.latchAudible) { SFAlarmSound ls = ll >= SLAlarmHigh ? SFAlarmSoundHigh : SFAlarmSoundMedium; if (ls > snd) snd = ls; }
    }
    // profili con la melodia più grave solo per FV/TV (gli altri allarmi = melodia media) e FV/TV che suona anche silenziato (non in carica/pacing)
    BOOL vfvt = [_alarmResult.messages containsObject:@"FIBRILLAZIONE VENTRICOLARE"] || [_alarmResult.messages containsObject:@"TACHICARDIA VENTRICOLARE"];
    if (prof.highOnlyVfVt && snd == SFAlarmSoundHigh && !vfvt) snd = SFAlarmSoundMedium;
    if (prof.vfvtIgnoresPause && s.alarmsMuted && vfvt && s.defib.charge == SLChargeNone && !s.defib.paceRunning) snd = SFAlarmSoundHigh;
    if (!prof.monitorAlarms) snd = SFAlarmSoundNone;            // DAE: nessun allarme fisiologico (solo voce e toni del DAE)
    BOOL altOff = (_alt && !_alt.hidden) ? [_alt poweredOff] : !_state.devicePowered;
    if (altOff) snd = SFAlarmSoundNone;                         // dispositivo spento o in standby: nessun allarme sonoro
    if (CACurrentMediaTime() < _volAlarmPreviewUntil && snd == SFAlarmSoundNone) snd = gSFAlarmPreview;   // prova del volume allarmi / dei suoni
    [_sound setAlarm:snd];
    [self updatePauseCover:s];
    [SFEndJingle updateEnded:s.scenarioEnded volume:_sound.volume];   // ANDROID (storia sim 22/11): jingle una volta a end_scenario
    if (_alt && !_alt.hidden) {
        // ALLARMI (05/12): più messaggi della stessa priorità si alternano (ogni cycleSec del profilo), sempre il più grave prima
        NSString *msg = SFProfileCycledMessage(&prof, _alarmResult.messages, _alarmResult.levels, CACurrentMediaTime());
        msg = SFAlarmText(s.layout, msg);                            // testi nello stile del dispositivo
        [_alt setAlarmText:msg level:_alarmResult.level severity:_alarmResult.severity muted:s.alarmsMuted remaining:s.alarmsMutedRemaining];
    }
    [_muteButton setTitle:s.alarmsMuted ? [NSString stringWithFormat:@"SILENZIATO %ld:%02ld", (long)s.alarmsMutedRemaining / 60, (long)s.alarmsMutedRemaining % 60]
                                        : [NSString stringWithFormat:@"SILENZIA %ld:%02ld", (long)lround(prof.pauseSec) / 60, (long)lround(prof.pauseSec) % 60]
                 forState:UIControlStateNormal];
    [self updateIcuAlarmFields:_alarmResult snapshot:s];
    // valori in allarme: lampeggia TUTTA la cella del parametro (titolo, limiti e valori)
    //   medio  -> cella GIALLA con testi NERI, alternata all'aspetto normale (1 Hz)
    //   alto   -> cella ROSSA con testi BIANCHI, alternata all'aspetto normale (2 Hz)
    NSDictionary *sev = _alarmResult.severity;
    if (!_alarmBoxes) _alarmBoxes = [NSMutableDictionary dictionary];
    if (!_cellLabels) _cellLabels = [NSMutableDictionary dictionary];
    for (NSString *k in @[@"hr", @"spo2", @"art", @"etco2", @"rr", @"nibp"]) {
        CGRect cell = [_cellRects[k] CGRectValue];
        UIView *box = _alarmBoxes[k];
        if (!box) {
            box = [[UIView alloc] initWithFrame:cell];
            box.hidden = YES; box.userInteractionEnabled = NO;
            [self.view insertSubview:box atIndex:0];                // dietro a tutto il contenuto della cella
            _alarmBoxes[k] = box;
            NSMutableArray *ls = [NSMutableArray array];            // etichette della cella e loro colore normale
            for (UIView *v in self.view.subviews)
                if ([v isKindOfClass:[UILabel class]] && CGRectContainsPoint(cell, CGPointMake(CGRectGetMidX(v.frame), CGRectGetMidY(v.frame))))
                    [ls addObject:@[v, ((UILabel *)v).textColor ?: SL_WHITE]];
            _cellLabels[k] = ls;
        }
        if (_icuHidden) { box.hidden = YES; continue; }              // sotto un layout di dispositivo: niente lampeggi invisibili
        NSInteger lvl = [sev[k] integerValue];
        BOOL on = lvl == SLAlarmHigh ? (_tick % 2 == 0) : (lvl == SLAlarmMedium ? _flashOn : NO);
        box.hidden = !on;
        if (on) box.backgroundColor = lvl == SLAlarmHigh ? SL_ALARM : SL_YELLOW;
        UIColor *ink = lvl == SLAlarmHigh ? [UIColor whiteColor] : [UIColor blackColor];
        for (NSArray *pair in _cellLabels[k]) { UILabel *l = pair[0]; l.backgroundColor = [UIColor clearColor]; l.textColor = on ? ink : pair[1]; }
        if ([k isEqualToString:@"hr"]) {                          // anche il cuore cambia colore con la cella
            CAShapeLayer *heart = (CAShapeLayer *)_hrHeart.layer.sublayers.firstObject;
            if ([heart isKindOfClass:[CAShapeLayer class]]) { CGColorRef hc = (on ? ink : SL_GREEN).CGColor; if (!CGColorEqualToColor(heart.fillColor, hc)) heart.fillColor = hc; }
        }
    }

    if (now - _lastNetCheck >= 3.0) [self refreshNetwork];
    if (!_infoPanel.hidden) {
        [self updateInfoText];
        if (!_connect.busy && now - MAX(_infoShownAt, _connect.lastInteraction) > 45) _infoPanel.hidden = YES;   // il PIN non resta in vista
    }
}


// Testo SpO2 (unico punto di decisione, niente sfarfallii):
// bassa perfusione -> "?" per 4 s e valore per 2 s, ciclo che parte sempre dal "?"
- (NSString *)spo2TextAt:(NSTimeInterval)now snapshot:(SLSnapshot *)s {
    if (!s.spo2Displayable) { _lowPerfSince = 0; return @"--"; }
    NSInteger sp = [self shownSpO2:s];
    if (sp < 0) { _lowPerfSince = 0; return @"--"; }                       // nessuna misura ancora: trattino, mai -1
    NSString *val = [NSString stringWithFormat:@"%ld", (long)sp];
    if (!s.lowPerfusion) { _lowPerfSince = 0; return val; }
    if (_lowPerfSince == 0) _lowPerfSince = now;
    return fmod(now - _lowPerfSince, 6.0) < 4.0 ? @"?" : val;
}

// SpO2 mostrata: ANDROID — la SpO2 MISURATA dal monitor (monSpo2: media e ritardo, niente scatti) ± 1, mai oltre 100; -1 = nessuna misura
- (NSInteger)shownSpO2:(SLSnapshot *)s {
    if (s.monSpo2 < 0) return -1;
    return MAX(0, MIN(100, s.monSpo2 + lround(_jSpO2)));
}

- (void)updateBattery {
    // ANDROID (audit 21/11): lettura comune SFBatteryRead (al più ogni 2 s) e colore comune SFBatteryColor
    SFBatteryState bs = SFBatteryRead(), sim;
    SLSnapshot *s = _snap;
    BOOL simLow = s && s.simulationRunning && [s.technicalAlarms containsObject:@"low_battery"];   // distrattore: 5 % in rosso
    BOOL hasSim = s && SFBatterySimFor(s, &sim);                                                  // guasti battery_low / battery_replace
    float lvl = hasSim ? sim.level : (simLow ? 0.05f : bs.level);
    BOOL chg = (simLow || hasSim) ? NO : bs.charging;
    if (lvl == _battLvl && chg == _battChg) return;                  // niente di cambiato: non si ridisegna
    _battLvl = lvl; _battChg = chg;
    double f = lvl < 0 ? 1.0 : MAX(0.04, lvl);
    UIColor *c = SFBatteryColor(lvl);
    _battFill.frame = CGRectMake(2.5, 2.5, 33 * f, 12); _battFill.backgroundColor = c;
    _battPct.text = lvl < 0 ? @"--%" : [NSString stringWithFormat:@"%ld%%", (long)lroundf(lvl * 100)];
    _battPct.textColor = (lvl < 0 || lvl > 0.40f) ? SL_WHITE : c;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _battBolt.hidden = !chg;
    [CATransaction commit];
}

- (void)refreshNetwork {
    _lastNetCheck = CACurrentMediaTime();
    _ip = [NetworkInfo wifiIPv4Address];
    _netLabel.text = _ip ? [NSString stringWithFormat:@"http://%@:%u", _ip, self.serverPort]
                         : @"Nessuna rete — collegamento diretto disponibile";
    _altFooterText.text = _ip ? [NSString stringWithFormat:@"Controller\n%@:%u", _ip, self.serverPort] : @"Controller\nsenza rete";
    [self refreshMenuStatus];                                    // ANDROID: pallino del tasto ☰ e avvisi di collegamento
}

// dati del pannello "Collegamento": quelli dell'app (server, canale diretto, controller attivo) + rete e audio
- (NSDictionary *)connectInfo {
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:self.linkInfo ? self.linkInfo() : @{}];
    if (_ip) d[@"ip"] = _ip;
    d[@"port"] = @(self.serverPort);
    d[@"pin"] = self.pinProvider ? self.pinProvider() : @"?";
    d[@"serverStatus"] = self.serverStatus ?: @"?";
    d[@"audio"] = _sound.running ? @"attivo" : (_sound.lastError ?: @"non attivo");
    d[@"deviceId"] = _state.deviceId;
    return d;
}

- (void)updateInfoText { [_connect refresh]; }

#pragma mark - Menu del parametro

- (void)connectSensor:(UIButton *)b {
    NSString *k = b.accessibilityIdentifier;
    NSDictionary *on = @{ @"ecg": @(_snap.ecgConnected), @"spo2": @(_snap.spo2Connected), @"art": @(_snap.artConnected),
                          @"etco2": @(_snap.etco2Connected), @"nibp": @(_snap.nibpConnected), @"temp": @(_snap.tempConnected) };
    if (SFLongPressFired(b)) return;
    if ([on[k] boolValue]) return;                                    // mai scollegare con un tocco (si stacca dalla presa)
    [_state applyCommand:@{@"command": @"set_sensor", @"value": @{@"sensor": k, @"connected": @YES}} error:NULL];
}

- (void)hitParam:(UIButton *)b {
    if (SFLongPressFired(b)) return;                                  // il tocco lungo ha già risolto il guasto
    NSArray *order = @[@"hr", @"spo2", @"art", @"etco2", @"rr", @"nibp"];
    [self openMenu:order[(NSUInteger)b.tag]];
}

- (UIColor *)colorFor:(NSString *)k {
    NSDictionary *c = @{ @"hr": SL_GREEN, @"spo2": SL_CYAN, @"art": SL_RED, @"nibp": SL_NIBP, @"etco2": SL_WHITE, @"rr": SL_WHITE, @"temp": SL_TEMP };
    return c[k] ?: SL_WHITE;
}

// velo a tutto schermo con un tasto trasparente che chiude (ANDROID audit 21/11: pannelli su velo)
- (UIView *)fullScreenScrim:(CGFloat)alpha action:(SEL)sel {
    UIView *v = [[UIView alloc] initWithFrame:self.view.bounds];
    v.backgroundColor = [UIColor colorWithWhite:0 alpha:alpha];
    UIButton *bg = [UIButton buttonWithType:UIButtonTypeCustom]; bg.frame = v.bounds;
    [bg addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:bg];
    return v;
}

- (UIButton *)menuAction:(NSString *)title frame:(CGRect)f color:(UIColor *)col ident:(NSString *)ident action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = f; [b setTitle:title forState:UIControlStateNormal]; b.accessibilityIdentifier = ident;
    b.tintColor = col; b.titleLabel.font = [UIFont boldSystemFontOfSize:17]; b.titleLabel.adjustsFontSizeToFitWidth = YES; b.titleLabel.minimumScaleFactor = 0.75;
    b.layer.borderColor = col.CGColor; b.layer.borderWidth = 1.5; b.layer.cornerRadius = 6;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [_menuPanel addSubview:b];
    return b;
}

- (void)openMenu:(NSString *)param {
    [_menuDim removeFromSuperview];
    _menuParam = param;
    NSDictionary *cfg = SFMenuConfig()[param];
    if (!cfg) return;
    NSArray *limits = cfg[@"limits"];
    UIColor *col = [self colorFor:param];
    BOOL nibp = [param isEqualToString:@"nibp"], art = [param isEqualToString:@"art"], temp = [param isEqualToString:@"temp"], spo2 = [param isEqualToString:@"spo2"];

    _menuDim = [self fullScreenScrim:0.45 action:@selector(closeMenu)];
    CGFloat extra = (art || temp) ? 56 : 0;                                // ANDROID (IN-03/IN-13): Zero, PVC, T2
    CGFloat note = (art || nibp || temp || spo2) ? 10 : 0;
    CGFloat W = 420, rowH = 52, H = 70 + rowH * (limits.count + 1) + (nibp ? 120 : 0) + 70 + extra + note;
    _menuPanel = [[UIView alloc] initWithFrame:CGRectMake(floor((_menuDim.bounds.size.width - W) / 2), floor((_menuDim.bounds.size.height - H) / 2), W, H)];
    _menuPanel.backgroundColor = [UIColor colorWithWhite:0.09 alpha:0.98];
    _menuPanel.layer.cornerRadius = 10; _menuPanel.layer.borderWidth = 2; _menuPanel.layer.borderColor = col.CGColor;
    [_menuDim addSubview:_menuPanel];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 14, W - 40, 30)];
    title.text = [NSString stringWithFormat:@"%@ \u2014 allarmi", cfg[@"title"]];
    title.textColor = col; title.font = [UIFont boldSystemFontOfSize:22];
    [_menuPanel addSubview:title];

    CGFloat y = 60;
    UILabel *swl = [[UILabel alloc] initWithFrame:CGRectMake(20, y, 200, 30)];
    swl.text = @"Allarme"; swl.textColor = SL_WHITE; swl.font = [UIFont systemFontOfSize:18];
    [_menuPanel addSubview:swl];
    _menuSwitch = [[UISwitch alloc] init];
    _menuSwitch.frame = CGRectMake(W - 20 - _menuSwitch.bounds.size.width, y, _menuSwitch.bounds.size.width, _menuSwitch.bounds.size.height);
    _menuSwitch.onTintColor = col;
    [_menuSwitch addTarget:self action:@selector(menuSwitchChanged) forControlEvents:UIControlEventValueChanged];
    [_menuPanel addSubview:_menuSwitch];
    _menuSwitchText = [[UILabel alloc] initWithFrame:CGRectMake(20, y + 28, W - 40, 18)];
    _menuSwitchText.textColor = SL_GREY; _menuSwitchText.font = [UIFont systemFontOfSize:12];
    [_menuPanel addSubview:_menuSwitchText];
    y += rowH + 4;

    _menuSteppers = [NSMutableDictionary dictionary]; _menuValues = [NSMutableDictionary dictionary];
    for (NSArray *l in limits) {
        UILabel *n = [[UILabel alloc] initWithFrame:CGRectMake(20, y, 160, 30)];
        n.text = l[1]; n.textColor = SL_WHITE; n.font = [UIFont systemFontOfSize:18];
        [_menuPanel addSubview:n];
        UILabel *v = [[UILabel alloc] initWithFrame:CGRectMake(180, y - 4, 80, 38)];
        v.textColor = col; v.font = [UIFont boldSystemFontOfSize:28]; v.textAlignment = NSTextAlignmentRight;
        v.adjustsFontSizeToFitWidth = YES; v.minimumScaleFactor = 0.7;
        [_menuPanel addSubview:v];
        UIStepper *st = [[UIStepper alloc] init];
        st.frame = CGRectMake(W - 20 - st.bounds.size.width, y, st.bounds.size.width, st.bounds.size.height);
        st.stepValue = [l[2] doubleValue]; st.minimumValue = [l[3] doubleValue]; st.maximumValue = [l[4] doubleValue];
        if (l.count > 5) _menuOffAt[l[0]] = l[5];
        st.tintColor = col; st.accessibilityIdentifier = l[0];
        [st addTarget:self action:@selector(menuStepperChanged:) forControlEvents:UIControlEventValueChanged];
        [_menuPanel addSubview:st];
        _menuSteppers[l[0]] = st; _menuValues[l[0]] = v;
        y += rowH;
    }
    if (note > 0) {
        UILabel *nl = [[UILabel alloc] initWithFrame:CGRectMake(20, y - 10, W - 40, 16)];
        nl.text = temp ? @"Valgono per T1 e T2 \u00B7 OFF = limite spento" : (spo2 ? @"Limite alto OFF di serie (post-ROSC: 98)"
                                                                                : @"Limiti propri (ART e NIBP separati) \u00B7 PAM OFF = spenta");
        nl.textColor = SL_GREY; nl.font = [UIFont systemFontOfSize:12];
        [_menuPanel addSubview:nl]; y += 10;
    }
    // ANDROID (funzioni mancanti 22/11): ART: Zero e trasduttore PVC; temperatura: sonda centrale T2
    if (art) {
        CGFloat bw = floor((W - 40 - 10) / 2);
        [self menuAction:@"Zero (all'aria)" frame:CGRectMake(20, y, bw, 42) color:col ident:@"MENU-ZERO" action:@selector(menuZero)];
        [self menuAction:_snap.cvpConnected ? @"Scollega PVC" : @"Collega PVC" frame:CGRectMake(30 + bw, y, bw, 42) color:col ident:@"MENU-SENS-1" action:@selector(menuSensorCvp)];
        y += 56;
    } else if (temp) {
        [self menuAction:_snap.temp2Connected ? @"Scollega T2" : @"Collega T2 (centrale)" frame:CGRectMake(20, y, W - 40, 42) color:col ident:@"MENU-SENS-0" action:@selector(menuSensorT2)];
        y += 56;
    }

    _menuInterval = nil;
    if (nibp) {
        UILabel *ni = [[UILabel alloc] initWithFrame:CGRectMake(20, y, W - 40, 26)];
        ni.text = @"Misura automatica ogni (minuti)"; ni.textColor = SL_WHITE; ni.font = [UIFont systemFontOfSize:18];
        [_menuPanel addSubview:ni];
        NSMutableArray *items = [NSMutableArray array];
        for (NSNumber *m in [SimulationState nibpIntervals]) [items addObject:m.integerValue ? m.stringValue : @"Off"];
        _menuInterval = [[UISegmentedControl alloc] initWithItems:items];
        _menuInterval.frame = CGRectMake(20, y + 32, W - 40, 34);
        _menuInterval.tintColor = col;
        [_menuInterval addTarget:self action:@selector(menuIntervalChanged) forControlEvents:UIControlEventValueChanged];
        [_menuPanel addSubview:_menuInterval];
        UIButton *now = [self menuAction:@"Avvia misura adesso" frame:CGRectMake(20, y + 74, W - 40, 36) color:col ident:@"MENU-NIBP-ORA" action:@selector(startNibp)];
        now.layer.cornerRadius = 6;
        y += 120;
    }

    _menuError = [[UILabel alloc] initWithFrame:CGRectMake(20, y, W - 40, 18)];
    _menuError.textColor = SL_AMBER; _menuError.font = [UIFont systemFontOfSize:13];
    _menuError.adjustsFontSizeToFitWidth = YES; _menuError.minimumScaleFactor = 0.7;
    [_menuPanel addSubview:_menuError];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(W - 140, H - 52, 120, 38);
    [close setTitle:@"Chiudi" forState:UIControlStateNormal];
    close.tintColor = SL_WHITE; close.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    close.layer.borderColor = SL_GREY.CGColor; close.layer.borderWidth = 1; close.layer.cornerRadius = 6;
    [close addTarget:self action:@selector(closeMenu) forControlEvents:UIControlEventTouchUpInside];
    [_menuPanel addSubview:close];

    [self.view addSubview:_menuDim];
    [self keepMenuButtonOnTop];
    [self refreshMenu];
}

- (void)refreshMenu {
    if (!_menuParam) return;
    SLSnapshot *s = _snap;
    BOOL on = [s alarmOn:_menuParam];
    if (_menuSwitch.on != on) _menuSwitch.on = on;
    _menuSwitchText.text = on ? @"attivo" : ([_menuParam isEqualToString:@"hr"]
        ? @"DISATTIVATO \u2014 FV, TV e asistolia danno comunque allarme" : @"DISATTIVATO finch\u00E9 non lo riattivi");
    for (NSString *k in _menuSteppers) {
        NSInteger v = [s limit:k]; NSNumber *off = _menuOffAt[k];
        double sv = (v == 0 && off) ? off.doubleValue : v;
        if (_menuSteppers[k].value != sv) _menuSteppers[k].value = sv;
        _menuValues[k].text = SFMenuLimitText(k, v, _menuOffAt);
    }
    if (_menuInterval) {
        NSUInteger idx = [[SimulationState nibpIntervals] indexOfObject:@(s.nibpIntervalMin)];
        NSInteger si = idx == NSNotFound ? 0 : (NSInteger)idx;
        if (_menuInterval.selectedSegmentIndex != si) _menuInterval.selectedSegmentIndex = si;
    }
}

- (void)menuSwitchChanged {
    [_state applyCommand:@{@"command": @"set_alarm_enabled", @"value": @{@"param": _menuParam, @"enabled": @(_menuSwitch.on)}} error:NULL];
}

- (void)menuStepperChanged:(UIStepper *)st {
    NSString *k = st.accessibilityIdentifier ?: @"";
    NSNumber *off = _menuOffAt[k];
    NSInteger v = (off && (NSInteger)st.value == off.integerValue) ? 0 : (NSInteger)st.value;   // ANDROID (IN-09): valore «spento» = 0
    NSString *err = nil;
    if (![_state applyCommand:@{@"command": @"set_alarm_limits", @"value": @{k: @(v)}} error:&err]) {
        _menuError.text = ([err containsString:@"lower"] || [err containsString:@"higher"]) ? @"Il limite basso deve restare sotto quello alto" : err;
        NSInteger cur = [_snap limit:k]; st.value = (cur == 0 && off) ? off.doubleValue : cur;
    } else {
        _menuError.text = @"";
        _menuValues[k].text = SFMenuLimitText(k, v, _menuOffAt);
    }
}

// ANDROID (IN-03): Zero dal menu ART (azzera ART e PVC collegate)
- (void)menuZero {
    BOOL ok = [_state applyCommand:@{@"command": @"art_zero"} error:NULL];
    _menuError.text = ok ? @"Zero in corso: 3 s con il trasduttore aperto all'aria" : @"Nessun trasduttore di pressione collegato";
}
// ANDROID (IN-13): collega/scollega PVC o T2 dal menu del parametro
- (void)menuSensor:(NSString *)k {
    BOOL on = [k isEqualToString:@"cvp"] ? _snap.cvpConnected : _snap.temp2Connected;
    [_state applyCommand:@{@"command": @"set_sensor", @"value": @{@"sensor": k, @"connected": @((BOOL)!on)}} error:NULL];
    NSString *p = _menuParam; _snap = [_state snapshot]; if (p) [self openMenu:p];
}
- (void)menuSensorCvp { [self menuSensor:@"cvp"]; }
- (void)menuSensorT2 { [self menuSensor:@"temp2"]; }

- (void)menuIntervalChanged {
    NSNumber *m = [SimulationState nibpIntervals][(NSUInteger)_menuInterval.selectedSegmentIndex];
    [_state applyCommand:@{@"command": @"set_nibp_interval", @"value": m} error:NULL];
}

- (void)closeMenu {
    [_menuDim removeFromSuperview]; _menuDim = nil; _menuPanel = nil; _menuParam = nil;
}

// ANDROID (IN-09): tocco sulla temperatura: menu T con la sonda collegata, altrimenti collega la sonda
- (void)tempTapped:(UIButton *)b { if (_snap.tempConnected) [self openMenu:@"temp"]; else [self connectSensor:b]; }

// iPad: presa della barra inferiore dell'ICU: un tocco collega, un altro stacca (anche in standby)
- (void)icuPlugTapped:(UIButton *)b {
    NSString *k = nil;
    for (NSString *c in @[@"ecg", @"spo2", @"nibp", @"art", @"etco2", @"temp"]) if ([_icuSockets buttonForSensor:c] == b) k = c;
    if (!k) return;
    SFPlugToggle(_state, k);
    _snap = [_state snapshot];
    [_icuSockets syncWithSnapshot:_snap];
}

// ANDROID (IN-12): tocco lungo = «controllo e sistemo» il sensore con il tecnico attivo (se la regia lo permette)
- (void)resolveTechFromMonitor:(NSString *)param {
    NSString *k = SFTechKindFor(param, [_state snapshot]);
    if (!k) return;
    if (!SFTryResolveTech(_state, param)) return;
    NSString *t = ([k isEqualToString:@"spo2_probe_off"] || [k isEqualToString:@"spo2_signal"]) ? @"Sonda SpO2 controllata"
                : ([k isEqualToString:@"nibp_cuff_error"] || [k isEqualToString:@"nibp_timeout"]) ? @"Bracciale controllato"
                : [k isEqualToString:@"etco2_occlusion"] ? @"Linea CO2 sostituita" : [k isEqualToString:@"art_line"] ? @"Linea arteriosa controllata"
                : @"Elettrodi ECG controllati";
    SFMenuToast(self.view, t, YES, 3, NO);
}

// ANDROID (IN-14): finestra Trend sopra tracce e numeri (il tasto TREND la apre e la chiude)
- (void)toggleTrend {
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    __weak MonitorViewController *me = self;
    _trendView = SFTrendToggle(self.view, CGRectMake(6, 60, W - 12, H - 100), _state, [SFTrendPalette icu], _trendView, ^{ MonitorViewController *m = me; if (m) m->_trendView = nil; });
    [self.view bringSubviewToFront:_drawerTab];
    [self keepMenuButtonOnTop];
}

// ANDROID (ICU 21/11): allarmi clinici (rosso/giallo, lampeggianti) e tecnici (ciano fisso, testo nero) in due campi, a rotazione
- (void)updateIcuAlarmFields:(SLAlarmResult *)r snapshot:(SLSnapshot *)s {
    if (_icuHidden) return;                                      // sotto un layout di dispositivo: niente campi invisibili
    NSTimeInterval now = CACurrentMediaTime();
    NSMutableArray *clinical = [NSMutableArray array], *tech = [NSMutableArray array];
    for (NSString *m in r.messages) [(SFIsTechnicalAlarmText(m) ? tech : clinical) addObject:m];
    for (NSString *t in SFExtraTechnicalAlarms(s)) if (![tech containsObject:t]) [tech addObject:t];
    NSInteger lvl = r.level >= SLAlarmMedium ? r.level : SLAlarmNone;
    if (lvl == SLAlarmNone || !clinical.count) _banner.hidden = YES;
    else {
        _banner.hidden = NO;
        NSUInteger n = clinical.count, idx = n > 1 ? (NSUInteger)floor(now / 5.0) % n : 0;
        NSString *msg = clinical[idx];
        if (n > 1) msg = [msg stringByAppendingFormat:@"   %lu/%lu", (unsigned long)idx + 1, (unsigned long)n];
        if (![_banner.text isEqualToString:msg]) _banner.text = msg;
        NSInteger ml = [r.levels[clinical[idx]] integerValue]; if (ml >= SLAlarmMedium) lvl = ml;   // ALLARMI (05/12): colore del messaggio mostrato
        UIColor *c = lvl == SLAlarmHigh ? SL_ALARM : SL_YELLOW;
        BOOL on = lvl == SLAlarmHigh ? (_tick % 2 == 0) : _flashOn;     // rosso lampeggia a 2 Hz, giallo a 1 Hz
        _banner.layer.backgroundColor = (on ? c : [UIColor colorWithWhite:0.15 alpha:1]).CGColor;
        _banner.textColor = on ? [UIColor blackColor] : c;
    }
    if (!tech.count) _inopField.hidden = YES;
    else {
        _inopField.hidden = NO;
        NSUInteger n = tech.count, idx = n > 1 ? (NSUInteger)floor(now / 4.0) % n : 0;
        NSString *msg = tech[idx];
        if (n > 1) msg = [msg stringByAppendingFormat:@"  %lu/%lu", (unsigned long)idx + 1, (unsigned long)n];
        if (![_inopField.text isEqualToString:msg]) _inopField.text = msg;
    }
}

#pragma mark - Azioni locali

- (void)toggleMute {
    BOOL muted = _snap.alarmsMuted;   // durata: quella del profilo del layout (state.muteDuration, impostata a ogni giro)
    [_state applyCommand:@{@"command": @"mute_alarms", @"value": @((BOOL)!muted)} error:NULL];
}

- (void)startNibp {
    [_state startNibpMeasurementError:NULL];
}

// Refill capillare: "--" finché non lo si valuta; tocco = pressione sul letto ungueale (~3 s), poi il tempo.
// Se l'istruttore cambia il valore, va rivalutato.
- (void)assessCrt { _crtAssessAt = CACurrentMediaTime(); [self updateCrt]; }
- (void)updateCrt {
    SLSnapshot *s = _snap;
    if (s.crtAssessSeq != _crtSeqSeen) {                       // valutazione chiesta dall'istruttore dal controller
        _crtSeqSeen = s.crtAssessSeq; if (s.crtAssessSeq > 0) _crtAssessAt = CACurrentMediaTime();
    }
    BOOL on = s.crtEnabled;                                    // disattivabile dall'istruttore
    _crtTitle.hidden = !on; _crtValue.hidden = !on; _crtLine.hidden = !on; _crtHit.hidden = !on;
    if (!on) return;
    NSTimeInterval now = CACurrentMediaTime();
    if (_crtAssessAt > 0 && now - _crtAssessAt >= 3.0) { _crtShown = s.crtTenths; _crtAssessAt = 0; }
    if (_crtAssessAt > 0) { _crtValue.text = @"…"; return; }
    if (_crtShown != s.crtTenths) { _crtShown = -1; _crtValue.text = @"--"; return; }
    _crtValue.text = (s.crtTenths % 10) ? [NSString stringWithFormat:@"%.1f", s.crtTenths / 10.0]
                                        : [NSString stringWithFormat:@"%ld", (long)(s.crtTenths / 10)];
}

#pragma mark - Layout del monitor

// classe della vista di un layout di dispositivo (nil = layout ICU o layout non disponibile in questa versione)
- (Class)classForLayout:(NSString *)layout {
    if ([layout isEqualToString:@"extrah"]) return [ExtraHView class];
    if ([layout isEqualToString:@"dae"]) return [GenericAedView class];
    return Nil;
}

- (void)applyLayout:(NSString *)layout {
    if (![layout isEqualToString:@"generic_icu"] && ![self classForLayout:layout]) layout = @"generic_icu";   // layout non disponibile: si torna a ICU
    // ANDROID (BugFix #1, #1b): cambiando layout il dispositivo riparte sempre in monitoraggio e nessun metronomo resta acceso
    NSString *prev = _layoutShown;
    if (prev && ![prev isEqualToString:layout]) [self resetDeviceForLayoutChangeFrom:prev to:layout];
    // ANDROID (audit 21/11): il menu allarmi e il trend sono dell'ICU: non restano aperti su un altro layout
    if (![prev isEqualToString:layout]) { [self closeMenu]; if (_trendView) { [_trendView close]; _trendView = nil; } }
    _layoutShown = [layout copy];
    [[NSUserDefaults standardUserDefaults] setObject:layout forKey:@"sf_layout"];
    BOOL lp = ![layout isEqualToString:@"generic_icu"];
    if (lp && ![_altKind isEqualToString:layout]) {             // crea la vista del layout richiesto (una alla volta)
        [_alt removeFromSuperview];
        Class cls = [self classForLayout:layout];
        _alt = [[cls alloc] initWithFrame:self.view.bounds state:_state engine:_engine sound:_sound];
        _altKind = [layout copy];
        __weak MonitorViewController *me = self;
        _alt.onLayoutMenu = ^{ [me showLayoutMenu]; };
        _alt.onInfo = ^{ [me showInfo]; };
        _alt.onVolumes = ^{ [me showVolumes]; };
        [self.view addSubview:_alt];
    }
    if (lp && _drawerOpen) [self toggleDrawer];
    _alt.hidden = !lp;
    NSTimeInterval now = CACurrentMediaTime();
    if (lp) { [_alt setDevicePowered:_state.devicePowered]; _powerPushed = _state.devicePowered;
              [_alt resetTracesAt:now]; [_alt updateWithSnapshot:_snap]; [self.view bringSubviewToFront:_alt];
              UIView *sp = [self.view viewWithTag:7777]; if (sp) [self.view bringSubviewToFront:sp]; }
    else for (TraceView *t in [self traces]) [t resetAtTime:now];
    if (_standby) _standby.hidden = lp || _state.devicePowered;
    _altFooter.hidden = YES;             // ANDROID: sostituito dal tasto ☰ del menu dell'istruttore
    [self.view bringSubviewToFront:_infoPanel];
    [self hideIcuUnder:lp];
    [self placeMenuButton];
    SFLog(@"layout: %@", layout);
}

// Con un layout di dispositivo a schermo, la schermata ICU sotto non si vede ma continuava ad aggiornarsi (allarmi
// che lampeggiano, valori): il compositore di sistema la ricomponeva lo stesso a ogni fotogramma. Ora le sue viste
// vengono nascoste finché è attivo il dispositivo, e ripristinate esattamente com'erano quando si torna a ICU.
- (void)hideIcuUnder:(BOOL)hide {
    if (hide) {
        if (_icuHidden) return;
        _icuHidden = [NSMutableArray array];
        NSArray *keep = @[_alt ?: [NSNull null], _altFooter ?: [NSNull null], _infoPanel ?: [NSNull null], _menuButton ?: [NSNull null]];
        for (UIView *v in self.view.subviews) {
            if ([keep containsObject:v] || v.hidden || v == _volPanel || v == _layoutMenu || v == _pauseCover || v == _drawer || v.tag == 7777
                || v.tag == SF_MENU_TAG || v.tag == SF_TOAST_TAG || v.tag == SF_TOAST_TAG + 1 || v.tag == SF_CENTRALE_TAG || [v isKindOfClass:[SFEcg12View class]]) continue;
            v.hidden = YES; [_icuHidden addObject:v];
        }
    } else {
        for (UIView *v in _icuHidden) v.hidden = NO;
        _icuHidden = nil;
    }
}

// ANDROID (menu ☰ 21/11): il layout si sceglie SOLO dal menu ☰ dell'istruttore (sottomenu Layout)
- (void)showLayoutMenu { [self closeLayoutMenu]; [self openMonitorMenu:YES]; }

// ANDROID (BugFix #1, #1b): al cambio di layout la terapia elettrica si chiude (pacing fermato, modo «off» = monitoraggio),
// la vista del dispositivo precedente si elimina (si ricrea pulita), voce del DAE e toni di carica si zittiscono subito
- (void)resetDeviceForLayoutChangeFrom:(NSString *)from to:(NSString *)to {
    SLDefibInfo *d = [_state snapshot].defib;
    BOOL therapy = d.mode != SLDefibOff || d.paceRunning;
    if (d.paceRunning) [_state applyCommand:@{@"command": @"defib_pacer", @"value": @{@"running": @NO}} error:NULL];
    if (d.mode != SLDefibOff) [_state applyCommand:@{@"command": @"defib_mode", @"value": @"off"} error:NULL];
    if (_alt) { [_alt removeFromSuperview]; _alt = nil; _altKind = nil; }
    Class voice = NSClassFromString(@"SFVoice");
    if ([voice respondsToSelector:NSSelectorFromString(@"stop")]) ((void (*)(id, SEL))objc_msgSend)(voice, NSSelectorFromString(@"stop"));
    [_sound setDefibTone:0 progress:0];
    _snap = [_state snapshot];
    if (therapy) SFLog(@"cambio layout %@ -> %@: terapia elettrica chiusa, dispositivo in monitoraggio", from, to);
}

#pragma mark - Menu ☰ dell'istruttore (SFMonitorMenu)

- (void)placeMenuButton {
    if (!_menuButton) {
        _menuButton = [[SFMenuButton alloc] initWithFrame:CGRectMake(4, 4, 48, 48)];
        [_menuButton addTarget:self action:@selector(menuButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    }
    BOOL lp = _alt && !_alt.hidden;
    CGRect f = CGRectMake(4, 4, 48, 48); BOOL compact = YES;
    if (lp && [_alt respondsToSelector:@selector(menuButtonFrame)]) {
        f = [_alt convertRect:[_alt menuButtonFrame] toView:self.view];
        compact = [_alt respondsToSelector:@selector(menuButtonCompact)] ? [_alt menuButtonCompact] : NO;
    }
    if (!CGRectEqualToRect(_menuButton.frame, f)) _menuButton.frame = f;
    _menuButton.compact = compact;
    if (_menuButton.superview != self.view) [self.view addSubview:_menuButton];
    _menuButton.hidden = NO;
    [self keepMenuButtonOnTop];
    __weak MonitorViewController *me = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [me keepMenuButtonOnTop]; });
}
- (void)menuButtonTapped { [self openMonitorMenu:NO]; }
// ☰ sopra pausa e layout, ma sotto la splash e sotto i pannelli aperti dopo
- (void)keepMenuButtonOnTop {
    if (!_menuButton.superview) return;
    [self.view bringSubviewToFront:_menuButton];
    for (UIView *v in [self.view.subviews copy]) if (v.tag == SF_MENU_TAG || v.tag == 7777 || [v isKindOfClass:[SFEcg12View class]]) [self.view bringSubviewToFront:v];
}
- (void)openMonitorMenu:(BOOL)atLayouts {
    [self closeMonitorMenu];
    [self.view addSubview:[[SFMonitorMenuPanel alloc] initWithHost:self.view owner:self atLayouts:atLayouts]];
}
- (void)closeMonitorMenu { for (UIView *v in [self.view.subviews copy]) if (v.tag == SF_MENU_TAG) [v removeFromSuperview]; }
- (SFMonitorMenuPanel *)openMenuPanel { for (UIView *v in self.view.subviews) if (v.tag == SF_MENU_TAG && [v isKindOfClass:[SFMonitorMenuPanel class]]) return (SFMonitorMenuPanel *)v; return nil; }

// SFMonitorMenuHost
- (NSArray<NSString *> *)menuPeers {
    NSDictionary *d = self.linkInfo ? self.linkInfo() : @{};
    NSMutableOrderedSet *o = [NSMutableOrderedSet orderedSetWithArray:[d[@"peers"] isKindOfClass:[NSArray class]] ? d[@"peers"] : @[]];
    NSDictionary *c = [d[@"controller"] isKindOfClass:[NSDictionary class]] ? d[@"controller"] : nil;
    NSString *cn = [c[@"name"] isKindOfClass:[NSString class]] ? c[@"name"] : nil;
    if (cn.length) [o addObject:cn];
    return o.array;
}
- (NSString *)menuPin {
    NSString *p = self.pinProvider ? self.pinProvider() : @"";
    if (p.length == 6) p = [NSString stringWithFormat:@"%@ %@", [p substringToIndex:3], [p substringFromIndex:3]];
    return p;
}
- (NSString *)menuLayoutShown { return _layoutShown; }
- (void)menuChooseLayout:(NSString *)layoutId { [_state applyCommand:@{@"command": @"set_layout", @"value": layoutId} error:NULL]; }
- (SoundEngine *)menuSound { return _sound; }

// Ogni 3 s (refreshNetwork): pallino del tasto e avviso quando un controller arriva o se ne va; risposte della Centrale
- (void)refreshMenuStatus {
    NSSet *now = [NSSet setWithArray:[self menuPeers]];
    _menuButton.connected = now.count > 0;
    if (_menuLastPeers) {
        for (NSString *n in now) if (![_menuLastPeers containsObject:n]) SFMenuToast(self.view, [@"Controller collegato: " stringByAppendingString:n], YES, 3, NO);
        for (NSString *n in _menuLastPeers) if (![now containsObject:n]) SFMenuToast(self.view, [@"Controller scollegato: " stringByAppendingString:n], NO, 3, NO);
    }
    _menuLastPeers = now;
    [self showCentraleReplies];
}
// risposte della centrale al 12D: subito all'arrivo della voce (05/12; prima solo al giro dei 3 s: fino a 3 s di ritardo)
- (void)showCentraleReplies {
    // 05/12: con la carta 12D ancora aperta (sta nella finestra) la fascia va sopra la carta, non sotto
    UIView *host = self.view;
    for (UIView *v in self.view.window.subviews) if ([v isKindOfClass:[SFEcg12View class]] && !v.hidden) host = self.view.window;
    for (NSString *r in [SFEcg12Tx newReplies]) { SFCentraleBanner(host, r); [_sound rxChime]; SFLog(@"CENTRALE risposta mostrata: %@", r); }
}

// SFEcg12Tx: registro della sessione (proprietà del controller API dell'AppDelegate, letta senza dipendere dalla sua classe)
- (id)sessionLogObject {
    if (self.sessionLog) return self.sessionLog;
    id app = [UIApplication sharedApplication].delegate;
    @try { return [app valueForKeyPath:@"api.sessionLog"]; } @catch (NSException *e) { return nil; }
}
- (void)wireEcg12Tx {
    __weak MonitorViewController *me = self;
    SFEcg12Tx.log = ^BOOL(NSString *kind, NSString *text, NSString *tag) {
        SFSessionLog *l = [me sessionLogObject];
        if (![l isKindOfClass:[SFSessionLog class]]) return NO;
        return [l add:kind text:text tag:tag by:@"monitor"] != nil;
    };
    SFEcg12Tx.logTx = ^BOOL(NSString *text, NSDictionary *snap) {      // 05/12: la voce porta l'istantanea della carta
        SFSessionLog *l = [me sessionLogObject];
        if (![l isKindOfClass:[SFSessionLog class]]) return NO;
        NSMutableDictionary *d = (NSMutableDictionary *)[l add:@"action" text:text tag:@"ecg12_tx" by:@"monitor"];
        if (d && snap) @synchronized (l) { d[@"snap"] = snap; }
        return d != nil;
    };
    SFEcg12Tx.entriesSince = ^NSArray *(NSInteger i) { SFSessionLog *l = [me sessionLogObject]; return [l isKindOfClass:[SFSessionLog class]] ? [l entriesSince:i] : @[]; };
    SFEcg12Tx.nextIndex = ^NSInteger { SFSessionLog *l = [me sessionLogObject]; return [l isKindOfClass:[SFSessionLog class]] ? [l nextIndex] : 0; };
    SFEcg12Tx.sound = ^(NSString *ph) {
        MonitorViewController *m = me; if (!m) return;
        if ([ph isEqualToString:@"done"]) [m->_sound txDone]; else if (![ph isEqualToString:@"cancelled"]) [m->_sound txProgress];
    };
    SFEcg12Tx.currentLayout = ^NSString * { MonitorViewController *m = me; return m ? m->_layoutShown : nil; };
}

- (void)closeLayoutMenu { [_layoutMenu removeFromSuperview]; _layoutMenu = nil; }
- (void)standbyTapped {
    _state.devicePowered = YES;
    _standby.hidden = YES;
}
// Azzera contatori, stati e sonde e spegne il monitor (stessa azione del "Reset scenario" della web app).
- (void)confirmResetScenario {
    [self closeLayoutMenu];
    SimulationState *st = _state;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Azzerare lo scenario?"
        message:@"Il paziente torna alle condizioni iniziali, le sonde vengono staccate, contatori e registro si azzerano e il monitor si spegne."
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Annulla" style:UIAlertActionStyleCancel handler:nil]];
    void (^onReset)(void) = self.onResetScenario;
    [a addAction:[UIAlertAction actionWithTitle:@"Azzera e spegni" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        if (onReset) onReset(); else [st applyCommand:@{@"command": @"reset_scenario"} error:NULL];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)layoutChosen:(UIButton *)b {
    [_state applyCommand:@{@"command": @"set_layout", @"value": b.accessibilityIdentifier} error:NULL];
    [self closeLayoutMenu];
}


#pragma mark - Audit di sovrapposizioni (pulsanti, etichette, testi tagliati)

static BOOL SFVisible(UIView *v) {
    for (UIView *c = v; c; c = c.superview) if (c.hidden || c.alpha < 0.05) return NO;
    return YES;
}
static NSString *SFName(UIView *v) {
    if ([v isKindOfClass:[UIButton class]]) {
        UIButton *b = (UIButton *)v;
        NSString *t = b.currentAttributedTitle.string ?: b.currentTitle;
        if (t.length) return [NSString stringWithFormat:@"tasto '%@'", [t stringByReplacingOccurrencesOfString:@"\n" withString:@" "]];
        return b.accessibilityIdentifier.length ? [NSString stringWithFormat:@"tasto %@", b.accessibilityIdentifier] : @"tasto (senza testo)";
    }
    if ([v isKindOfClass:[UILabel class]]) return [NSString stringWithFormat:@"etichetta '%@'", [[(UILabel *)v text] stringByReplacingOccurrencesOfString:@"\n" withString:@" "]];
    return NSStringFromClass([v class]);
}
- (void)collect:(UIView *)v into:(NSMutableArray *)out {
    if (!SFVisible(v)) return;
    if (v.tag == SF_TOAST_TAG || v.tag == SF_TOAST_TAG + 1) return;              // avvisi passeggeri sopra a tutto (voluti)
    if ([v isKindOfClass:[UIButton class]] && !([(UIButton *)v currentTitle].length) && v.bounds.size.width * v.bounds.size.height > 0.8 * 1024 * 768) return;   // sfondo che chiude un menu
    if ([v isKindOfClass:[UIButton class]]) {
        UIButton *b = (UIButton *)v;
        BOOL hasText = (b.currentAttributedTitle.string.length || b.currentTitle.length);
        if (hasText || b.allTargets.count) [out addObject:v];
        return;                                      // il titleLabel interno non conta a parte
    }
    if ([v isKindOfClass:[UILabel class]] && [(UILabel *)v text].length) [out addObject:v];
    for (UIView *c in v.subviews) [self collect:c into:out];
}
// rettangolo dove il testo è DISEGNATO davvero (allineamento, centratura verticale di UILabel), in coordinate di `to`:
// le cornici delle etichette sono spesso larghe quanto la cella (titolo a sinistra, unità a destra) senza che i testi si tocchino
static CGRect SFInkRect(UIView *v, UIView *to) {
    UILabel *l = [v isKindOfClass:[UIButton class]] ? [(UIButton *)v titleLabel] : ([v isKindOfClass:[UILabel class]] ? (UILabel *)v : nil);
    if (!l || !l.text.length) return [v convertRect:v.bounds toView:to];
    if ([v isKindOfClass:[UIButton class]]) return [l convertRect:l.bounds toView:to];      // il titleLabel è già grande quanto il testo
    CGRect b = l.bounds;
    CGSize t = [l textRectForBounds:b limitedToNumberOfLines:l.numberOfLines].size;
    t.width = MIN(t.width, b.size.width); t.height = MIN(t.height, b.size.height);
    CGFloat x = b.origin.x;
    if (l.textAlignment == NSTextAlignmentCenter) x += (b.size.width - t.width) / 2;
    else if (l.textAlignment == NSTextAlignmentRight) x += b.size.width - t.width;
    CGRect r = CGRectMake(x, b.origin.y + (b.size.height - t.height) / 2, t.width, t.height);
    return [l convertRect:r toView:to];
}
- (NSInteger)auditOverlapsIn:(UIView *)root name:(NSString *)name {
    NSMutableArray *els = [NSMutableArray array];
    [self collect:root into:els];
    NSInteger issues = 0;
    CGRect screen = self.view.bounds;
    NSMutableArray *frames = [NSMutableArray array];
    for (UIView *v in els) [frames addObject:[NSValue valueWithCGRect:[v convertRect:v.bounds toView:self.view]]];
    for (NSUInteger i = 0; i < els.count; i++) {
        UIView *a = els[i]; CGRect fa = [frames[i] CGRectValue];
        if (!CGRectContainsRect(CGRectInset(screen, -1, -1), fa)) { issues++; SFLog(@"AUDIT %@ fuori schermo: %@ %@", name, SFName(a), NSStringFromCGRect(fa)); }
        // testo che non ci sta
        UILabel *l = [a isKindOfClass:[UIButton class]] ? [(UIButton *)a titleLabel] : (UILabel *)a;
        if (l.text.length && !l.adjustsFontSizeToFitWidth) {
            CGSize avail = [a isKindOfClass:[UIButton class]] ? UIEdgeInsetsInsetRect(a.bounds, [(UIButton *)a titleEdgeInsets]).size : a.bounds.size;
            CGRect need = [(l.attributedText ?: [[NSAttributedString alloc] initWithString:l.text attributes:@{NSFontAttributeName: l.font}])
                           boundingRectWithSize:CGSizeMake(l.numberOfLines == 1 ? CGFLOAT_MAX : avail.width, CGFLOAT_MAX)
                           options:NSStringDrawingUsesLineFragmentOrigin context:nil];
            if (need.size.width > avail.width + 1.5 || (l.numberOfLines != 1 && need.size.height > avail.height + 2))
                { issues++; SFLog(@"AUDIT %@ testo tagliato: %@ serve %.0fx%.0f, ha %.0fx%.0f", name, SFName(a), need.size.width, need.size.height, avail.width, avail.height); }
        }
        for (NSUInteger j = i + 1; j < els.count; j++) {
            UIView *b = els[j]; CGRect fb = [frames[j] CGRectValue];
            if ([a isDescendantOfView:b] || [b isDescendantOfView:a]) continue;
            CGRect x = CGRectIntersection(CGRectInset(fa, 1, 1), CGRectInset(fb, 1, 1));
            if (CGRectIsNull(x) || x.size.width < 2 || x.size.height < 2) continue;
            BOOL bothButtons = [a isKindOfClass:[UIButton class]] && [b isKindOfClass:[UIButton class]];
            BOOL bothLabels = [a isKindOfClass:[UILabel class]] && [b isKindOfClass:[UILabel class]];
            // fra testi conta l'inchiostro, non la cornice; stesso testo spostato di un punto = rilievo voluto (es. scritta in rilievo)
            if (!bothButtons) {
                if (bothLabels && [[(UILabel *)a text] isEqualToString:[(UILabel *)b text]] && fabs(fa.origin.x - fb.origin.x) < 3 && fabs(fa.origin.y - fb.origin.y) < 3) continue;
                CGRect ia = SFInkRect(a, self.view), ib = SFInkRect(b, self.view);
                if (bothLabels || [a isKindOfClass:[UIButton class]] != [b isKindOfClass:[UIButton class]]) {
                    CGRect xi = CGRectIntersection(CGRectInset(ia, 2, 2), CGRectInset(ib, 2, 2));   // 2 pt: interlinea del font, non inchiostro
                    if (CGRectIsNull(xi) || xi.size.width < 1 || xi.size.height < 1) continue;
                }
            }
            // etichetta sopra un tasto senza testo = scritta del tasto (voluta); tasto invisibile su testo = area di tocco (voluta)
            if (!bothButtons && !bothLabels) {
                UIButton *btn = (UIButton *)([a isKindOfClass:[UIButton class]] ? a : b);
                BOOL titled = btn.currentAttributedTitle.string.length || btn.currentTitle.length;
                if (!titled) continue;
            }
            if (bothButtons) {
                UIButton *ba = (UIButton *)a, *bb = (UIButton *)b;
                BOOL ta = ba.currentAttributedTitle.string.length || ba.currentTitle.length, tb = bb.currentAttributedTitle.string.length || bb.currentTitle.length;
                if (!ta && !tb && CGRectEqualToRect(fa, fb)) continue;
            }
            issues++;
            SFLog(@"AUDIT %@ sovrapposti: %@ %@ / %@ %@", name, SFName(a), NSStringFromCGRect(fa), SFName(b), NSStringFromCGRect(fb));
        }
    }
    SFLog(@"AUDIT %@: %ld elementi, %ld segnalazioni", name, (long)els.count, (long)issues);
    return issues;
}
- (UIButton *)findButton:(NSString *)ident in:(UIView *)root {
    NSMutableArray *st = [NSMutableArray arrayWithObject:root ?: self.view];
    while (st.count) { UIView *v = st.lastObject; [st removeLastObject];
        if ([v isKindOfClass:[UIButton class]] && [v.accessibilityIdentifier isEqualToString:ident]) return (UIButton *)v;
        [st addObjectsFromArray:v.subviews]; }
    return nil;
}
- (BOOL)reachable:(UIView *)k {
    if (!k || k.hidden || !k.window) return NO;
    CGPoint p = [k convertPoint:CGPointMake(CGRectGetMidX(k.bounds), CGRectGetMidY(k.bounds)) toView:self.view.window];
    UIView *h = [self.view.window hitTest:p withEvent:nil]; while (h && ![h isKindOfClass:[UIControl class]]) h = h.superview;
    return h == k;
}
// ANDROID (menu ☰ 21/11): la targhetta del layout non si vede più e il ☰ è raggiungibile sopra il layout
- (void)checkLayoutKeyNamed:(NSString *)name {
    [self placeMenuButton];
    UIButton *k = [self findButton:@"LAYOUT" in:_alt ?: self.view];
    SFLog(@"SELFTEST %@ targhetta del layout nascosta (%@)", (!k || k.hidden) ? @"PASS" : @"FAIL", name);
    SFLog(@"SELFTEST %@ tasto ☰ raggiungibile (%@)", [self reachable:_menuButton] ? @"PASS" : @"FAIL", name);
    [self auditOverlapsIn:_alt ?: self.view name:name];
}

// Requisito dell'utente (04/12): le sonde si collegano e si staccano anche a dispositivo SPENTO. Per ogni presa PLUG-*:
// tocco -> una sonda in più collegata, secondo tocco -> si torna come prima; il dispositivo resta spento.
static NSDictionary *SFSensorStates(SLSnapshot *s) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *k in @[@"ecg", @"spo2", @"nibp", @"etco2", @"art", @"temp", @"pads", @"cvp", @"temp2"]) d[k] = @(SFSensorConnected(s, k));
    return d;
}
- (NSInteger)checkPlugsOffIn:(UIView *)root name:(NSString *)name {
    BOOL lp = root == _alt;
    _state.devicePowered = NO;
    if (lp) [_alt setDevicePowered:NO]; else _standby.hidden = NO;
    _powerPushed = NO;
    NSMutableArray<UIButton *> *plugs = [NSMutableArray array];
    NSMutableArray *st = [NSMutableArray arrayWithObject:root];
    while (st.count) { UIView *v = st.lastObject; [st removeLastObject];
        if (v.hidden) continue;                                     // niente prese di viste nascoste (layout sotto)
        if ([v isKindOfClass:[UIButton class]] && [v.accessibilityIdentifier hasPrefix:@"PLUG-"]) [plugs addObject:(UIButton *)v];
        [st addObjectsFromArray:v.subviews]; }
    NSInteger fails = 0;
    if (!plugs.count) {
        // monitor da letto senza defibrillatore (alcuni dispositivi, alcuni dispositivi, alcuni dispositivi): come su Android non hanno prese a schermo (sonde dal controller)
        if (SFLayoutIsBedsideNoDefib(name)) { SFLog(@"SELFTEST NOTA prese a dispositivo spento (%@): monitor da letto senza prese a schermo", name); return 0; }
        SFLog(@"SELFTEST FAIL prese a dispositivo spento (%@): nessuna presa PLUG-*", name); return 1;
    }
    for (UIButton *b in plugs) {
        NSDictionary *before = SFSensorStates([_state snapshot]);
        [b sendActionsForControlEvents:UIControlEventTouchUpInside];
        NSDictionary *mid = SFSensorStates([_state snapshot]);
        NSInteger changed = 0; for (NSString *k in before) if (![before[k] isEqual:mid[k]]) changed++;
        BOOL off1 = lp ? [_alt poweredOff] : !_state.devicePowered;
        [b sendActionsForControlEvents:UIControlEventTouchUpInside];
        NSDictionary *after = SFSensorStates([_state snapshot]);
        BOOL ok = changed == 1 && [after isEqual:before] && off1;
        if (!ok) fails++;
        SFLog(@"SELFTEST %@ presa %@ a dispositivo spento (%@): tocco cambia %ld sonde, secondo tocco %@", ok ? @"PASS" : @"FAIL",
              b.accessibilityIdentifier, name, (long)changed, [after isEqual:before] ? @"ripristina" : @"NON ripristina");
    }
    for (UIButton *b in plugs) [b sendActionsForControlEvents:UIControlEventTouchUpInside];        // tutte collegate per la foto
    _snap = [_state snapshot]; if (lp) [_alt updateWithSnapshot:_snap]; [_icuSockets syncWithSnapshot:_snap];
    [self saveShot:[name stringByAppendingString:@"-prese-spento"]];
    for (UIButton *b in plugs) [b sendActionsForControlEvents:UIControlEventTouchUpInside];
    _snap = [_state snapshot]; if (lp) [_alt updateWithSnapshot:_snap]; [_icuSockets syncWithSnapshot:_snap];
    SFLog(@"SELFTEST %@ prese a dispositivo spento (%@): %lu prese, %ld errori", fails ? @"FAIL" : @"PASS", name, (unsigned long)plugs.count, (long)fails);
    return fails;
}

// autotest di un layout di dispositivo: stesso schema per tutti (azzeramento, layout, esito "decide l'istruttore", voce spenta)
- (void)runDeviceSelfTest:(NSString *)layout title:(NSString *)title after:(NSDictionary *)restore {
    [[self.view viewWithTag:7777] removeFromSuperview];
    SFLog(@"SELFTEST inizio %@", title);
    [_state resetScenario];
    [_state applyCommand:@{@"command": @"set_layout", @"value": layout} error:NULL];
    [_state applyCommand:@{@"command": @"set_defib_config", @"value": @{@"outcome_mode": @"instructor", @"voice_prompts": @NO}} error:NULL];
    [self applyLayout:layout];
    [self checkLayoutKeyNamed:layout];
    [self checkPlugsOffIn:_alt name:layout];
    __weak MonitorViewController *me = self;
    [_alt runSelfTestWithShot:^(NSString *name) { [me saveShot:name]; } done:^(NSInteger fails) {
        MonitorViewController *m = me; if (!m) return;
        NSMutableDictionary *cfg = [@{@"outcome_mode": @"instructor", @"voice_prompts": @YES} mutableCopy]; [cfg addEntriesFromDictionary:restore ?: @{}];
        [m->_state applyCommand:@{@"command": @"set_defib_config", @"value": cfg} error:NULL];
        [m->_state resetScenario];
    }];
}
- (void)runSelfTestExtraH { [self runDeviceSelfTest:@"extrah" title:@"EXTRAH" after:nil]; }
- (void)runSelfTestDae { [self runDeviceSelfTest:@"dae" title:@"DAE" after:@{@"aed_energy_j": @150}]; }


// Schermata di avvio: montata PRIMA del primo frame (stesso disegno dell'immagine di avvio, quindi il passaggio non si vede).
// La barra segue il caricamento vero: ogni fase prepara ciò che al primo uso è lento sull'A5.
- (void)showSplash:(BOOL)staticOnly {
    [[self.view viewWithTag:7777] removeFromSuperview];
    SFSplashView *sp = [[SFSplashView alloc] initWithFrame:self.view.bounds
                                                   version:[[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"]];
    sp.tag = 7777;
    [self.view addSubview:sp];
    if (staticOnly) { [sp makeStatic]; return; }
    __weak MonitorViewController *me = self;
    [sp runStages:@[
        @[@"Tracciati e parametri vitali", ^{ MonitorViewController *m = me; if (!m) return;
            m->_snap = [m->_state snapshot]; [m->_engine updateWithSnapshot:m->_snap]; [m updateNumerics]; }],
        @[@"Audio e istruzioni vocali", ^{ (void)[AVSpeechSynthesisVoice voiceWithLanguage:@"it-IT"]; }],
        @[@"Rete Wi-Fi", ^{ (void)[[SFWifi shared] currentSSID]; [me refreshNetwork]; }],
        @[@"Collegamento del controller", ^{ MonitorViewController *m = me; if (m) [m->_connect refresh]; }],   // aggiorna rete, indirizzo e PIN
    ] minStage:1.25 completion:nil];
}
// verifica da Mac: splash?static=1 (fotogramma fisso per l'immagine di avvio), splash?off=1, splash (animazione completa)
- (void)debugSplash:(NSString *)query {
    if ([query containsString:@"off=1"]) { [[self.view viewWithTag:7777] removeFromSuperview]; return; }
    [self showSplash:[query containsString:@"static=1"]];
}

- (void)saveShot:(NSString *)name {
    UIWindow *w = self.view.window;
    UIGraphicsBeginImageContextWithOptions(w.bounds.size, YES, 1.0);
    [w drawViewHierarchyInRect:w.bounds afterScreenUpdates:YES];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    NSString *dir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"selftest"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    [UIImagePNGRepresentation(img) writeToFile:[dir stringByAppendingFormat:@"/%@.png", name] atomically:YES];
}

- (void)runSelfTest {
    [[self.view viewWithTag:7777] removeFromSuperview];          // niente splash durante l'autotest
    SFLog(@"SELFTEST inizio");
    [_state resetScenario];
    [_state applyCommand:@{@"command": @"set_layout", @"value": @"generic_icu"} error:NULL];
    [self applyLayout:@"generic_icu"];
    [self standbyTapped];                                         // il reset spegne il monitor: l'autotest lavora a monitor acceso
    [self auditOverlapsIn:self.view name:@"generic_icu"];
    for (NSString *k in @[@"ecg", @"spo2", @"nibp"]) [_state applyCommand:@{@"command": @"set_sensor", @"value": @{@"sensor": k, @"connected": @YES}} error:NULL];
    [_state applyCommand:@{@"command": @"set_defib_config", @"value": @{@"outcome_mode": @"instructor", @"voice_prompts": @NO}} error:NULL];
    for (UIButton *b in @[_muteButton, _drawerTab]) {
        CGPoint p = [b convertPoint:CGPointMake(CGRectGetMidX(b.bounds), CGRectGetMidY(b.bounds)) toView:self.view.window];
        UIView *hit = [self.view.window hitTest:p withEvent:nil];
        SFLog(@"SELFTEST %@ pulsante intestazione %@", hit == b ? @"PASS" : @"FAIL", [b titleForState:UIControlStateNormal]);
    }
    [self toggleMute];
    SFLog(@"SELFTEST %@ SILENZIA dall'intestazione", _state.snapshot.alarmsMuted ? @"PASS" : @"FAIL");
    [self toggleMute];
    [self runSelfTestIcuExtras];
    [self standbyTapped];
    if (!_drawerOpen) [self toggleDrawer];
    __weak MonitorViewController *me = self;
    [_drawer runSelfTestWithShot:^(NSString *name) { [me saveShot:name]; } done:^(NSInteger fails) {
        [me toggleDrawer];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [me saveShot:@"09-monitor"];
            MonitorViewController *mm = me;
            if (mm) { [mm assessCrt]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [mm updateCrt]; SFLog(@"SELFTEST %@ refill dopo la valutazione: %@", [mm->_crtValue.text isEqualToString:@"2"] ? @"PASS" : @"FAIL", mm->_crtValue.text);
                [mm saveShot:@"10-refill"]; }); }
            MonitorViewController *m = me; if (!m) return;
            // ANDROID (fine scenario 22/11): schermata «Scenario terminato» con la barra del debriefing
            [m->_state applyCommand:@{@"command": @"end_scenario"} error:NULL];
            m->_snap = [m->_state snapshot]; [m updatePauseCover:m->_snap];
            SFLog(@"SELFTEST %@ schermata di fine scenario", (!m->_pauseCover.hidden && [((UILabel *)[m->_pauseCover viewWithTag:7801]).text hasPrefix:@"Scenario\nterminato"]) ? @"PASS" : @"FAIL");
            [m saveShot:@"17-fine-scenario"];
            [m->_state applyCommand:@{@"command": @"set_defib_config", @"value": @{@"outcome_mode": @"instructor", @"voice_prompts": @YES}} error:NULL];
            [m->_state resetScenario];
        });
    }];
}

// ANDROID (porting UI 04/12): prove dell'ICU sulle funzioni nuove (prese a monitor spento, menu ☰, avvisi, menu dei
// parametri, trend). Sincrone: ogni schermata si salva subito (saveShot ridisegna la finestra).
- (void)runSelfTestIcuExtras {
    [self standbyTapped];
    // ICU come Android: nessuna presa; tocco sulla traccia vuota (o sul riquadro) = sonda collegata, mai scollegata
    {
        NSInteger bad = 0;
        for (UIView *v in self.view.subviews) if ([v isKindOfClass:[UIButton class]] && [v.accessibilityIdentifier hasPrefix:@"PLUG-"] && SFVisible(v)) bad++;
        SFLog(@"SELFTEST %@ ICU senza prese a schermo (%ld)", bad == 0 ? @"PASS" : @"FAIL", (long)bad);
        for (NSString *k in @[@"ecg", @"spo2", @"art", @"etco2", @"nibp", @"temp"]) {
            [_state applyCommand:@{@"command": @"set_sensor", @"value": @{@"sensor": k, @"connected": @NO}} error:NULL];
            _snap = [_state snapshot];
            UIButton *hit = nil;
            for (UIView *v in self.view.subviews) if ([v isKindOfClass:[UIButton class]] && [v.accessibilityIdentifier isEqualToString:k] && SFVisible(v)) { hit = (UIButton *)v; break; }
            [hit sendActionsForControlEvents:UIControlEventTouchUpInside];
            NSDictionary *st = SFSensorStates([_state snapshot]);
            BOOL on = [st[k] boolValue];
            if (![k isEqualToString:@"temp"]) [hit sendActionsForControlEvents:UIControlEventTouchUpInside];   // T collegata: il tocco apre il menu T
            _snap = [_state snapshot];
            BOOL still = [SFSensorStates(_snap)[k] boolValue];
            SFLog(@"SELFTEST %@ ICU tocco su traccia/riquadro %@: collega%@", (hit && on && still) ? @"PASS" : @"FAIL", k, still ? @", un secondo tocco non stacca" : @"");
        }
    }
    SFLog(@"SELFTEST %@ tasto ☰ raggiungibile (ICU)", [self reachable:_menuButton] ? @"PASS" : @"FAIL");
    SFLog(@"SELFTEST %@ niente (i) né targhetta nell'ICU", (_infoButton.hidden && _altFooter.hidden) ? @"PASS" : @"FAIL");
    [self openMonitorMenu:NO];
    SFLog(@"SELFTEST %@ menu ☰ aperto", [self openMenuPanel] ? @"PASS" : @"FAIL");
    [self saveShot:@"11-menu"];
    [[self openMenuPanel] tapIdent:@"MENU-CONTROLLER"]; [self saveShot:@"12-menu-controller"];
    [[self openMenuPanel] showRoot];
    [[self openMenuPanel] tapIdent:@"MENU-LAYOUT"]; [self saveShot:@"13-menu-layout"];
    BOOL cat = [[self openMenuPanel] tapIdent:@"MENU-LC-default"]; [self saveShot:@"13b-menu-layout-default"];
    SFLog(@"SELFTEST %@ menu ☰ › Layout › Default", cat ? @"PASS" : @"FAIL");
    [self closeMonitorMenu];
    SFMenuToast(self.view, @"Controller collegato: prova", YES, 3, NO);
    SFCentraleBanner(self.view, @"Centralizzare il paziente");
    [self saveShot:@"14-avvisi"];
    for (UIView *v in [self.view.subviews copy]) if (v.tag == SF_TOAST_TAG || v.tag == SF_CENTRALE_TAG) [v removeFromSuperview];
    for (NSString *p in @[@"art", @"nibp", @"spo2", @"temp"]) {
        if ([p isEqualToString:@"temp"]) [_state applyCommand:@{@"command": @"set_sensor", @"value": @{@"sensor": @"temp", @"connected": @YES}} error:NULL];
        _snap = [_state snapshot];
        [self openMenu:p];
        SFLog(@"SELFTEST %@ menu allarmi %@", _menuPanel ? @"PASS" : @"FAIL", p);
        [self saveShot:[@"15-menu-" stringByAppendingString:p]];
        [self closeMenu];
    }
    [self toggleTrend];
    SFLog(@"SELFTEST %@ finestra Trend", _trendView ? @"PASS" : @"FAIL");
    [self saveShot:@"16-trend-tabella"];
    [_trendView tap:@"T-GRA"]; [self saveShot:@"16b-trend-grafico"];
    [_trendView tap:@"T-CHIUDI"];
    SFLog(@"SELFTEST %@ Trend chiuso", _trendView ? @"FAIL" : @"PASS");
}

// Pausa dal controller: schermata a tutto schermo sopra qualsiasi layout. ANDROID (fine scenario 22/11): end_scenario = la
// stessa copertura con «Scenario terminato» e, per 3 minuti, «Lasciate tutto com'è e andate in sala debriefing» con una barra
// che si svuota, poi «Debriefing in corso». Il ☰ dell'istruttore resta sopra, toccabile.
static const NSTimeInterval kEndSubSeconds = 180;
- (void)updatePauseCover:(SLSnapshot *)s {
    BOOL paused = !s.simulationRunning;
    if (paused && !_pauseCover) {
        _pauseCover = [[UIView alloc] initWithFrame:self.view.bounds];
        _pauseCover.backgroundColor = [UIColor colorWithWhite:0 alpha:0.86];
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectInset(_pauseCover.bounds, 40, 200)];
        l.numberOfLines = 2; l.textAlignment = NSTextAlignmentCenter; l.textColor = [UIColor whiteColor];
        l.font = [UIFont boldSystemFontOfSize:88]; l.adjustsFontSizeToFitWidth = YES;
        l.text = @"Scenario in\nPAUSA"; l.tag = 7801;
        [_pauseCover addSubview:l];
        UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(20, _pauseCover.bounds.size.height - 150, _pauseCover.bounds.size.width - 40, 40)];
        sub.textAlignment = NSTextAlignmentCenter; sub.textColor = [UIColor colorWithWhite:0.7 alpha:1]; sub.font = [UIFont systemFontOfSize:22];
        sub.adjustsFontSizeToFitWidth = YES; sub.minimumScaleFactor = 0.7;
        sub.text = @"La simulazione riprende dal controller"; sub.tag = 7802;
        [_pauseCover addSubview:sub];
        CGFloat tw = 520;
        UIView *track = [[UIView alloc] initWithFrame:CGRectMake((_pauseCover.bounds.size.width - tw) / 2, _pauseCover.bounds.size.height - 98, tw, 8)];
        track.tag = 7803; track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.15]; track.layer.cornerRadius = 4; track.clipsToBounds = YES; track.hidden = YES;
        UIView *fill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tw, 8)]; fill.tag = 7804; fill.backgroundColor = [UIColor colorWithWhite:1 alpha:0.85]; fill.layer.cornerRadius = 4;
        [track addSubview:fill]; [_pauseCover addSubview:track];
        _pauseCover.hidden = YES;
        [self.view addSubview:_pauseCover];
    }
    UIView *c = _pauseCover; if (!c) return;
    BOOL ended = paused && s.scenarioEnded;
    NSString *title = ended ? @"Scenario\nterminato" : @"Scenario in\nPAUSA";
    UILabel *tl = (UILabel *)[c viewWithTag:7801];
    if (![tl.text isEqualToString:title]) { tl.text = title; c.backgroundColor = [UIColor colorWithWhite:0 alpha:ended ? 0.96 : 0.86]; }
    if (!ended) _endSince = 0; else if (_endSince == 0) _endSince = CACurrentMediaTime();
    double left = ended ? kEndSubSeconds - (CACurrentMediaTime() - _endSince) : 0;
    NSString *subText = !ended ? @"La simulazione riprende dal controller" : (left > 0 ? @"Lasciate tutto com'\u00E8 e andate in sala debriefing" : @"Debriefing in corso");
    UILabel *sl = (UILabel *)[c viewWithTag:7802];
    if (![sl.text isEqualToString:subText]) {
        sl.text = subText;
        sl.font = (ended && left > 0) ? [UIFont boldSystemFontOfSize:28] : [UIFont systemFontOfSize:22];
        sl.textColor = [UIColor colorWithWhite:(ended && left > 0) ? 0.95 : 0.7 alpha:1];
    }
    UIView *track = [c viewWithTag:7803];
    BOOL showBar = ended && left > 0;
    if (track.hidden == showBar) track.hidden = !showBar;
    if (showBar) {
        UIView *f = [track viewWithTag:7804];
        CGFloat w = round(track.bounds.size.width * MAX(0, MIN(1, left / kEndSubSeconds)));
        if (f.frame.size.width != w) f.frame = CGRectMake(0, 0, w, 8);
    }
    if (paused && c.hidden) { c.hidden = NO; [self.view bringSubviewToFront:c]; [self keepMenuButtonOnTop]; }
    else if (!paused && !c.hidden) c.hidden = YES;
}

- (void)debugTap:(NSString *)k {
    if ([k isEqualToString:@"VOLUMI"]) { [self showVolumes]; return; }          // verifica da Mac: pannello volumi
    if ([k isEqualToString:@"INFO"]) { [self toggleInfo]; return; }
    if ([k isEqualToString:@"WIFI"]) { if (_infoPanel.hidden) [self toggleInfo]; [_connect showWifi]; return; }     // pagina Reti Wi-Fi
    if ([k hasPrefix:@"JOIN:"]) {                                                                                   // JOIN:nome[:password]
        NSArray<NSString *> *a = [[k substringFromIndex:5] componentsSeparatedByString:@":"];
        [_connect debugJoin:a[0] password:a.count > 1 ? a[1] : nil]; return;
    }
    if ([k isEqualToString:@"STANDBY"]) { [self standbyTapped]; return; }
    // AUDIT PRESTAZIONI (05/12): sonda di rendering nel registro (fps, lavoro del main per frame, salti), PERF-TAG:nome = etichetta
    if ([k isEqualToString:@"PERF"]) { [SFPerfProbe toggleWithTag:_layoutShown]; return; }
    if ([k hasPrefix:@"PERF-FI:"]) { _frameInterval = MAX(1, MIN(3, [k substringFromIndex:8].integerValue)); _link.frameInterval = _frameInterval; return; }   // prova 60/30/20 fps
    if ([k hasPrefix:@"PERF-TAG:"]) { [SFPerfProbe setTag:[k substringFromIndex:9]]; return; }
    if ([k hasPrefix:@"CMD:"]) {   // comando del cuore in JSON (misure da Mac via SSH: cambio layout, accensione, RCP)
        id j = [NSJSONSerialization JSONObjectWithData:[[k substringFromIndex:4] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
        NSString *e = nil;
        if ([j isKindOfClass:[NSDictionary class]] && ![_state applyCommand:j error:&e]) SFLog(@"tap CMD: %@", e);
        return;
    }
    if ([k isEqualToString:@"AUDIT"]) {   // verifica da Mac sullo stato attuale: il menu ☰ se aperto, altrimenti il layout (senza l'ICU coperta)
        UIView *menu = (UIView *)[self openMenuPanel];
        UIView *root = menu ?: ((_alt && !_alt.hidden) ? _alt : self.view);
        [self auditOverlapsIn:root name:[_state.snapshot.layout stringByAppendingString:menu ? @" (menu ☰)" : @" (a richiesta)"]];
        return;
    }       // verifica da Mac: accende dallo standby
    // ANDROID (audit 21/11): verifica da Mac delle schermate sovrapposte (pausa, menu ☰, avviso, menu allarmi ICU, trend)
    if ([k isEqualToString:@"PAUSA"]) { [_state applyCommand:@{@"command": @"set_simulation_running", @"value": @((BOOL)!_state.snapshot.simulationRunning)} error:NULL]; return; }
    if ([k isEqualToString:@"FINE"]) { [_state applyCommand:@{@"command": @"end_scenario"} error:NULL]; return; }
    if ([k isEqualToString:@"MENU-ISTR"]) { [self openMonitorMenu:NO]; return; }
    if ([k hasPrefix:@"MENU-"] && [self openMenuPanel] && [[self openMenuPanel] tapIdent:k]) return;     // righe del menu ☰
    if ([k isEqualToString:@"MENU-CHIUDI"]) { [self closeMonitorMenu]; [self hideVolumes]; _infoPanel.hidden = YES; [self closeMenu]; return; }
    if ([k isEqualToString:@"TOAST"]) { SFMenuToast(self.view, @"Controller collegato: prova", YES, 3, NO); SFMenuToast(self.view, @"Controller scollegato: prova", NO, 3, NO); return; }
    if ([k isEqualToString:@"CENTRALE"]) { SFCentraleBanner(self.view, @"Centralizzare il paziente"); [_sound rxChime]; return; }
    // 05/12 verifiche dell'avviso della centrale: tasto «Ricevuto», tocco fuori, chi riceve il tocco in x,y (CENTRALE-HIT:x,y)
    if ([k isEqualToString:@"CENTRALE-RICEVUTO"] || [k isEqualToString:@"CENTRALE-FUORI"] || [k hasPrefix:@"CENTRALE-HIT:"]) {
        for (UIView *h in @[self.view, self.view.window ?: self.view]) {
            if ([k hasPrefix:@"CENTRALE-HIT:"]) {
                NSArray *xy = [[k substringFromIndex:13] componentsSeparatedByString:@","]; if (xy.count < 2) return;
                UIView *hit = [h hitTest:[h convertPoint:CGPointMake([xy[0] doubleValue], [xy[1] doubleValue]) fromView:self.view] withEvent:nil];
                SFLog(@"CENTRALE-HIT %@ (%@,%@) -> %@ %@", h == self.view ? @"vista" : @"finestra", xy[0], xy[1], NSStringFromClass(hit.class), hit.accessibilityIdentifier ?: @"");
                continue;
            }
            if ([k isEqualToString:@"CENTRALE-FUORI"]) { SFCentraleTapOutside(h); continue; }
            for (UIView *v in h.subviews) if (v.tag == SF_CENTRALE_TAG) for (UIView *b in v.subviews)
                if ([b isKindOfClass:[UIButton class]] && [b.accessibilityIdentifier isEqualToString:@"CENTRALE-RICEVUTO"]) [(UIButton *)b sendActionsForControlEvents:UIControlEventTouchUpInside];
        }
        return;
    }
    if ([k isEqualToString:@"CENTRALE-NO"]) { SFCentraleBanner(self.view, @"Non centralizzare il paziente — trasporto al PS più vicino, ricontattare se peggiora"); [_sound rxChime]; return; }
    if ([k hasPrefix:@"PLUG-"]) {                                                     // prese di qualsiasi layout (anche spento)
        UIButton *b = [self findButton:k in:(_alt && !_alt.hidden) ? _alt : self.view];
        if (b) [b sendActionsForControlEvents:UIControlEventTouchUpInside]; else SFLog(@"tap %@: presa non trovata", k);
        return;
    }
    BOOL icu = !_alt || _alt.hidden;
    if ([k hasPrefix:@"ALLARMI-"] && icu) { [self openMenu:[[k substringFromIndex:8] lowercaseString]]; return; }
    if ([k isEqualToString:@"ZERO"] && icu) { [self menuZero]; return; }
    if ([k isEqualToString:@"TREND"] && icu) { [self toggleTrend]; return; }
    if ([k hasPrefix:@"T-"] && _trendView) { [_trendView tap:k]; return; }
    if ([k isEqualToString:@"DEFIB-CHIUDI"]) { if (_drawerOpen) [self toggleDrawer]; return; }
    // ALLARMI (05/12): prova dei suoni del profilo del layout (SUONO-ALTA / -MEDIA / -BASSA per 12 s, SUONO-PROFILO = nel registro)
    if ([k hasPrefix:@"SUONO-"]) {
        NSString *w = [k substringFromIndex:6];
        if ([w isEqualToString:@"PROFILO"]) { SFLog(@"SELFTEST NOTA profilo sonoro: %@ (motore: %@)", SFSoundProfileDescribe(_snap.layout), [_sound profileKey]); return; }
        gSFAlarmPreview = [w isEqualToString:@"ALTA"] ? SFAlarmSoundHigh : [w isEqualToString:@"BASSA"] ? SFAlarmSoundLow : SFAlarmSoundMedium;
        _volAlarmPreviewUntil = CACurrentMediaTime() + 12.0; return;
    }
    if (_alt && !_alt.hidden && [_alt respondsToSelector:@selector(debugTap:)] && [_alt debugTap:k]) return;
    if (_alt && !_alt.hidden && [_alt respondsToSelector:@selector(tapKey:)]) {
        NSDictionary *keys = [_alt valueForKey:@"_keys"];
        if (!keys[k]) { SFLog(@"tap %@: tasto non trovato. Tasti: %@", k, [[keys.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "]); return; }
        ((BOOL (*)(id, SEL, NSString *))[_alt methodForSelector:@selector(tapKey:)])(_alt, @selector(tapKey:), k);
        return;
    }
    if ([k isEqualToString:@"DEFIB"]) { [self toggleDrawer]; return; }
    if ([k isEqualToString:@"SILENZIA"]) { [_muteButton sendActionsForControlEvents:UIControlEventTouchUpInside]; return; }
    if ([k isEqualToString:@"NIBP"]) { [_nibpButton sendActionsForControlEvents:UIControlEventTouchUpInside]; return; }
    if (!_drawerOpen) [self toggleDrawer];
    [_drawer tapNamed:k];
}

- (void)toggleDrawer {
    _drawerOpen = !_drawerOpen;
    CGFloat H = MIN(self.view.bounds.size.width, self.view.bounds.size.height);
    CGRect f = _drawer.frame;
    [_drawerTab setTitle:_drawerOpen ? @"DEFIB  \u25BC\uFE0E" : @"DEFIB  \u25B2\uFE0E" forState:UIControlStateNormal];
    _drawer.active = _drawerOpen;                      // in chiusura: nessun tocco arriva più ai pulsanti del cassetto
    _drawer.userInteractionEnabled = _drawerOpen;
    SFLog(@"cassetto %@ (modo %ld, piastre %d, carica %ld)", _drawerOpen ? @"aperto" : @"chiuso",
          (long)_snap.defib.mode, (int)_snap.padsConnected, (long)_snap.defib.charge);
    if (_drawerOpen) {
        [_drawer resetTraceAt:CACurrentMediaTime()];
        [_drawer updateWithSnapshot:_snap];
        _drawer.hidden = NO;
        f.origin.y = H; _drawer.frame = f; f.origin.y = _drawerY;
        [UIView animateWithDuration:0.25 animations:^{ self->_drawer.frame = f; }];
    } else {
        f.origin.y = H;
        [UIView animateWithDuration:0.25 animations:^{ self->_drawer.frame = f; }
                         completion:^(BOOL done) { if (!self->_drawerOpen) self->_drawer.hidden = YES; }];
    }
}

// Volumi per canale (salvati): bip ECG, bip SpO2, allarmi, suoni del monitor, istruzioni vocali
- (void)showVolumes {
    _infoPanel.hidden = YES;
    [self closeMonitorMenu];
    [_volPanel removeFromSuperview];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height, pw = 580, ph = 64 + SFVolCount * 56 + 60;
    _volPanel = [[UIView alloc] initWithFrame:CGRectMake((W - pw) / 2, (H - ph) / 2, pw, ph)];
    _volPanel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.97];
    _volPanel.layer.borderColor = SL_GREY.CGColor; _volPanel.layer.borderWidth = 1; _volPanel.layer.cornerRadius = 8;
    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(20, 12, pw - 40, 28)];
    t.text = @"Volumi  (relativi al volume generale; salvati)"; t.textColor = SL_WHITE; t.font = [UIFont boldSystemFontOfSize:19];
    [_volPanel addSubview:t];
    for (NSInteger c = 0; c < SFVolCount; c++) {
        CGFloat y = 56 + c * 56;
        UILabel *n = [[UILabel alloc] initWithFrame:CGRectMake(20, y, 230, 40)];
        n.text = [SoundEngine nameForChannel:(SFVolChannel)c]; n.textColor = SL_WHITE; n.font = [UIFont systemFontOfSize:15];
        n.numberOfLines = 2; n.adjustsFontSizeToFitWidth = YES; n.minimumScaleFactor = 0.7;
        [_volPanel addSubview:n];
        UISlider *sl = [[UISlider alloc] initWithFrame:CGRectMake(256, y + 4, 230, 32)];
        sl.minimumValue = 0; sl.maximumValue = 1; sl.value = (float)[_sound gainFor:(SFVolChannel)c]; sl.tag = c;
        sl.minimumTrackTintColor = SL_CYAN;
        [sl addTarget:self action:@selector(volChanged:) forControlEvents:UIControlEventValueChanged];
        [sl addTarget:self action:@selector(volPreview:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
        [_volPanel addSubview:sl];
        UILabel *pct = [[UILabel alloc] initWithFrame:CGRectMake(496, y, 64, 40)];
        pct.tag = 100 + c; pct.textColor = SL_CYAN; pct.font = [UIFont boldSystemFontOfSize:17]; pct.textAlignment = NSTextAlignmentRight;
        pct.text = [NSString stringWithFormat:@"%ld%%", (long)lround(sl.value * 100)];
        [_volPanel addSubview:pct];
    }
    UIButton *close = [self button:@"Chiudi" frame:CGRectMake(pw - 150, ph - 52, 130, 40) color:SL_GREY action:@selector(hideVolumes)];
    [close removeFromSuperview]; [_volPanel addSubview:close];
    [self.view addSubview:_volPanel];
}
- (void)hideVolumes { [_volPanel removeFromSuperview]; _volPanel = nil; }
- (void)volChanged:(UISlider *)sl {
    [_sound setGain:sl.value forChannel:(SFVolChannel)sl.tag];
    ((UILabel *)[_volPanel viewWithTag:100 + sl.tag]).text = [NSString stringWithFormat:@"%ld%%", (long)lround(sl.value * 100)];
}
- (void)volPreview:(UISlider *)sl {                            // prova del suono al rilascio del cursore
    switch ((SFVolChannel)sl.tag) {
        case SFVolBeepECG: [_sound beepWithFrequency:880 fromECG:YES]; break;
        case SFVolBeepSpO2: [_sound beepWithFrequency:880 fromECG:NO]; break;
        case SFVolAlarm: {
            gSFAlarmPreview = SFAlarmSoundMedium; _volAlarmPreviewUntil = CACurrentMediaTime() + 2.5;   // un ciclo intero della melodia
            break;
        }
        case SFVolMonitor: [_sound valveStep]; break;
        case SFVolVoice: {
            static AVSpeechSynthesizer *sp; if (!sp) sp = [AVSpeechSynthesizer new];
            AVSpeechUtterance *u = [AVSpeechUtterance speechUtteranceWithString:@"Prova istruzioni vocali."];
            u.voice = [AVSpeechSynthesisVoice voiceWithLanguage:@"it-IT"];
            u.volume = (float)(MAX(0.3, _sound.volume) * [_sound gainFor:SFVolVoice]);
            [sp speakUtterance:u];
            break;
        }
        default: break;
    }
}

// ANDROID (menu ☰ 21/11): «Informazioni e collegamenti» dal menu apre sempre (non chiude)
- (void)showInfo { if (_infoPanel.hidden) [self toggleInfo]; else { [_connect showMain]; [self.view bringSubviewToFront:_infoPanel]; } }
- (void)toggleInfo {
    _infoPanel.hidden = !_infoPanel.hidden;
    if (!_infoPanel.hidden) [self refreshNetwork];
    [_connect showMain];
    if (!_infoPanel.hidden) { _infoShownAt = CACurrentMediaTime(); [self updateInfoText]; [self.view bringSubviewToFront:_infoPanel]; }
}

@end
