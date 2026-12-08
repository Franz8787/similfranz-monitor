// similFranz Controller — regia: costruzione, aggiornamento, tessere, sonde, dispositivi, barra di regia, collegamento, avvisi.
// 0.4.0 (04/12/2026): stesse schermate, menu e funzioni del controller Android (CtlViewController.kt); i parametri restano
// con i cursori semplici dell'iPad (CtlParamRow). Le altre parti: CtlVCEditor.m, CtlVCRegia.m (vedi CtlVCPrivate.h).
#import "CtlVCPrivate.h"
#import "CtlPairingView.h"
#import "CtlDrugsPanel.h"
#import "CtlSplashView.h"
#import "CtlDebriefView.h"
#import "CtlCprPanel.h"
#import "CtlMancanti.h"
#import "CtlSala.h"
#import "CtlSound.h"
#import "CtlStoria.h"
#import "CtlEcgMorph.h"
#import "CtlPdfViewer.h"
#import "SFLog.h"
#import "CtlTx12.h"

// 05/12 trasmissione 12D: scheda nel pannello Ritmo, responso, istantanee congelate (stato fuori dal file condiviso CtlVCPrivate.h)
@interface CtlViewController () {
    UIView *_tx12Card; long long _tx12CardPulsed; UILabel *_tx12L1, *_tx12L2; CtlButton *_tx12An, *_tx12Rp, *_tx12X;
    NSMutableDictionary<NSNumber *, NSDictionary *> *_tx12Snaps; CtlTx12Report *_tx12Rep; NSDictionary *_tx12Demo;
}
@end

#pragma mark - Tabelle

const NSInteger kSubitoSec = 20;
NSString *const kNotStartedText = @"Prima di «Avvia» non si registra niente e il piano di debriefing non si apre: premi «Avvia»";
NSArray<NSNumber *> *VCPrepDurations(void) { return @[@10, @30, @60, @120]; }

// parametri regolabili: chiave API, titolo, unità, min, max, passo, decimali, comando "subito" (se non è una rampa)
NSDictionary *VCPDef(NSString *key) {
    static NSDictionary *t; static dispatch_once_t once;
    dispatch_once(&once, ^{
        t = @{
          @"heart_rate_bpm":       @[@"Frequenza cardiaca", @"bpm", @0, @250, @1, @0, @""],
          @"spo2_percent":         @[@"SpO₂", @"%", @0, @100, @1, @0, @""],
          @"systolic_mmhg":        @[@"Sistolica", @"mmHg", @40, @260, @1, @0, @""],
          @"diastolic_mmhg":       @[@"Diastolica", @"mmHg", @20, @160, @1, @0, @""],
          @"respiratory_rate_rpm": @[@"Frequenza respiratoria", @"atti/min", @0, @50, @1, @0, @""],
          @"etco2_mmhg":           @[@"EtCO₂", @"mmHg", @0, @100, @1, @0, @""],
          @"temperature_c":        @[@"Temperatura", @"°C", @25, @43, @0.1, @1, @"set_temperature"],
          @"crt_s":                @[@"Refill capillare", @"s", @0.5, @8, @0.5, @1, @"set_crt"],
        };
    });
    NSArray *a = t[key];
    return @{@"title": a[0], @"unit": a[1], @"min": a[2], @"max": a[3], @"step": a[4], @"dec": a[5], @"now": a[6]};
}
UIColor *VCPColor(NSString *key) {
    if ([key hasPrefix:@"heart"]) return CTL_HR;
    if ([key hasPrefix:@"spo2"]) return CTL_SPO2;
    if ([key hasSuffix:@"olic_mmhg"]) return CTL_BP;
    if ([key hasPrefix:@"temp"] || [key hasPrefix:@"crt"]) return CTL_TEMP;
    return CTL_CO2;
}
NSArray<NSString *> *VCRhythmOrder(void) { return @[@"sinus", @"sinus_tachycardia", @"sinus_bradycardia", @"afib", @"svt", @"atrial_flutter", @"vt_pulse", @"vt", @"vf", @"asystole", @"pea", @"torsades"]; }
NSString *VCKindName(NSString *k) { return @{@"web": @"web app", @"ipad": @"iPad", @"ipod": @"iPod", @"android": @"tablet"}[k ?: @""] ?: @"controller"; }
NSString *CtlRhythmName(NSString *r) {
    if (![r isKindOfClass:[NSString class]]) return @"--";
    return @{@"sinus": @"Sinusale", @"sinus_tachycardia": @"Tachicardia sinusale", @"sinus_bradycardia": @"Bradicardia sinusale",
             @"afib": @"Fibrillazione atriale", @"vt_pulse": @"TV con polso", @"vt": @"TV senza polso", @"vf": @"Fibrillazione ventricolare",
             @"asystole": @"Asistolia", @"pea": @"PEA", @"svt": @"TPSV", @"atrial_flutter": @"Flutter atriale", @"torsades": @"Torsione di punta"}[r] ?: r;
}
// la TV CON POLSO non è un arresto: segue «Prepara» e la transizione
BOOL VCIsArrest(id r) { return [r isKindOfClass:[NSString class]] && [@[@"vt", @"vf", @"asystole", @"pea", @"torsades"] containsObject:r]; }
// layout del monitor che sono un DAE: «dae» e ogni layout di tipo «aed» del catalogo del monitor
static BOOL VCIsDaeLayout(id l, NSDictionary *st) {
    if ([l isEqual:@"dae"]) return YES;
    for (id x in CtlArr(st[@"layouts"]) ?: @[]) { NSDictionary *d = CtlDict(x); if ([d[@"id"] isEqual:l] && [d[@"kind"] isEqual:@"aed"]) return YES; }
    return NO;
}
NSArray<NSString *> *VCTileOrder(void) { return @[@"hr", @"bp", @"spo2", @"resp", @"exam", @"defib", @"drugs"]; }
// larghezza delle tessere (05/12, tessera FARMACI): con tutte e sette ritmo/FC, PA, temperatura e terapia elettrica restano
// larghe come prima (le loro righe «monitor: …» sono le più lunghe); SpO₂ (valore e riga corti), FR · EtCO₂ e FARMACI si
// dividono il resto. Regia DAE (due tessere): parti uguali.
static CGFloat VCTileWidth(NSString *k, NSArray *keys) {
    CGFloat avail = CTL_W - 16 - (keys.count - 1) * 8;
    if (keys.count < 7) return avail / keys.count;
    NSDictionary *w = @{@"spo2": @86, @"resp": @134, @"drugs": @100};
    return w[k] ? [w[k] doubleValue] : (avail - 86 - 134 - 100) / 4;
}
NSArray<NSString *> *VCTileParams(NSString *tile) {
    return @{@"rhythm": @[@"heart_rate_bpm"], @"hr": @[@"heart_rate_bpm"], @"bp": @[@"systolic_mmhg", @"diastolic_mmhg"], @"spo2": @[@"spo2_percent"],
             @"resp": @[@"respiratory_rate_rpm", @"etco2_mmhg"], @"exam": @[@"temperature_c", @"crt_s"]}[tile ?: @""] ?: @[];
}
// nome corto e icona per la griglia delle sonde
static NSArray<NSString *> *SensorShort(NSString *k) {
    return @{@"ecg": @[@"Elettrodi", @"ecg"], @"pads": @[@"Placche", @"pads"], @"spo2": @[@"SpO₂", @"finger"], @"nibp": @[@"Bracciale", @"cuff"],
             @"art": @[@"Arteria", @"artline"], @"etco2": @[@"Capno", @"co2"], @"temp": @[@"Temp", @"thermo"]}[k] ?: @[k, @"plus"];
}
NSString *VCScenPhase(NSDictionary *st) {
    if (!st) return @"running";
    NSString *p = CtlStr(st[@"scenario_phase"]); if (p) return p;
    return CtlTrue(st[@"scenario_ended"]) ? @"ended" : ([st[@"simulation_running"] isEqual:@NO] ? @"paused" : @"running");
}
static NSArray<NSArray *> *Sensors(void) {      // chiave API, nome, colore
    return @[@[@"ecg", @"Elettrodi ECG", CTL_HR], @[@"pads", @"Placche defibrillatore", CTL_HR], @[@"spo2", @"Sonda SpO₂", CTL_SPO2],
             @[@"nibp", @"Bracciale NIBP", CTL_BP], @[@"art", @"Linea arteriosa", CTL_BP], @[@"etco2", @"Capnografia", CTL_CO2],
             @[@"temp", @"Sonda temperatura", CTL_TEMP]];
}
// stati pronti (gli stessi della web app): nome, transizione, ritmo, parametri, valori immediati
NSArray<NSDictionary *> *VCPresetStates(void) {
#define ST(n_, d_, r_, hr, s, d, sp, rr, et, crt) @{@"n": n_, @"d": @(d_), @"r": r_, @"p": @{@"heart_rate_bpm": @(hr), @"systolic_mmhg": @(s), @"diastolic_mmhg": @(d), @"spo2_percent": @(sp), @"respiratory_rate_rpm": @(rr), @"etco2_mmhg": @(et)}, @"now": @{@"crt_s": @(crt)}}
    NSMutableDictionary *sano = [ST(@"Sano", 10, @"sinus", 80, 120, 80, 98, 14, 38, 2) mutableCopy];
    sano[@"now"] = @{@"crt_s": @2, @"temperature_c": @36.8};      // «Sano» riporta anche la temperatura al valore normale
    return @[ sano,
              ST(@"Ipoteso", 30, @"sinus", 105, 90, 55, 95, 20, 32, 3),
              ST(@"Shock", 60, @"sinus_tachycardia", 135, 75, 45, 90, 28, 25, 5),
              ST(@"Insufficienza respiratoria", 60, @"sinus_tachycardia", 120, 135, 85, 82, 32, 55, 2),
              ST(@"Bradicardia instabile", 30, @"sinus_bradycardia", 38, 80, 50, 91, 10, 30, 4),
              ST(@"TV con polso", 10, @"vt_pulse", 180, 85, 55, 92, 22, 30, 3),
              @{@"n": @"Arresto in FV", @"d": @0, @"r": @"vf", @"p": @{}, @"now": @{}},
              ST(@"Post-ROSC", 30, @"sinus_tachycardia", 110, 95, 60, 94, 12, 40, 3) ];
#undef ST
}
NSString *VCDur(NSInteger s) { return s <= 0 ? @"subito" : (s < 60 ? VCF(@"%ld s", (long)s) : (s % 60 ? VCF(@"%ld min %ld s", (long)s / 60, (long)s % 60) : VCF(@"%ld min", (long)s / 60))); }
NSString *VCClock(NSInteger s) { return VCF(@"%02ld:%02ld", (long)(s / 60), (long)(s % 60)); }
NSString *VCNum(id v, NSInteger dec) {
    if (![v isKindOfClass:[NSNumber class]]) return @"--";
    return dec > 0 ? [VCF(@"%.*f", (int)dec, [v doubleValue]) stringByReplacingOccurrencesOfString:@"." withString:@","] : VCF(@"%ld", (long)lround([v doubleValue]));
}
NSString *VCDesc(id v) { return v && v != [NSNull null] ? [v description] : @"--"; }
// riassunto leggibile di un blocco di parametri (stato o fase)
NSString *CtlDescribeBlock(NSString *rhythm, NSDictionary *params, NSDictionary *extra) {
    NSMutableArray *a = [NSMutableArray array];
    if ([rhythm isKindOfClass:[NSString class]] && rhythm.length) [a addObject:CtlRhythmName(rhythm)];
    params = CtlDict(params); extra = CtlDict(extra);
    id s = params[@"systolic_mmhg"], d = params[@"diastolic_mmhg"];
    if (params[@"heart_rate_bpm"]) [a addObject:VCF(@"FC %@", params[@"heart_rate_bpm"])];
    if (s && d) [a addObject:VCF(@"PA %@/%@", s, d)];
    else { if (s) [a addObject:VCF(@"PAs %@", s)]; if (d) [a addObject:VCF(@"PAd %@", d)]; }
    if (params[@"spo2_percent"]) [a addObject:VCF(@"SpO₂ %@", params[@"spo2_percent"])];
    if (params[@"respiratory_rate_rpm"]) [a addObject:VCF(@"FR %@", params[@"respiratory_rate_rpm"])];
    if (params[@"etco2_mmhg"]) [a addObject:VCF(@"EtCO₂ %@", params[@"etco2_mmhg"])];
    if (extra[@"temperature_c"]) [a addObject:VCF(@"Temp %@", VCNum(extra[@"temperature_c"], 1))];
    if (extra[@"crt_s"]) [a addObject:VCF(@"Refill %@ s", VCNum(extra[@"crt_s"], 1))];
    if (extra[@"ecg_morphology"]) [a addObject:VCF(@"ECG %@", CtlEcgShortOf(extra[@"ecg_morphology"]))];
    return a.count ? [a componentsJoinedByString:@" · "] : @"nessun cambiamento";
}
// nome leggibile dei comandi nuovi del cuore, per il messaggio «monitor vecchio»
static NSString *NewFeatureName(NSString *c) {
    return @{@"set_pads_type": @"placche pediatriche", @"set_pads_cable": @"cavo delle placche", @"set_aed_child_mode": @"modalità bambino",
             @"vehicle_motion": @"ambulanza in movimento", @"set_technical_alarm": @"allarmi tecnici", @"undo_auto_action": @"annulla l'avanzamento automatico",
             @"set_pads_contact": @"contatto delle placche", @"set_cpr_quality": @"qualità della RCP", @"set_device_fault": @"malfunzionamenti del dispositivo",
             @"clear_device_faults": @"dispositivo a posto", @"set_device_fault_beep": @"bip da spento",
             @"set_tablet_volume": @"volume del tablet monitor"}[c] ?: [c stringByReplacingOccurrencesOfString:@"_" withString:@" "];
}
// qualità della RCP secondo ERC (stessi colori del piano di debriefing)
static UIColor *VCPauseColor(double s) { return s <= 5 ? CTL_GREEN : (s <= 10 ? CTL_YELLOW : CTL_RED); }
static UIColor *VCCcfColor(double p) { return p >= 60 ? CTL_GREEN : CTL_RED; }   // IRC/ERC 2025: CCF almeno 60 %
static UIColor *VCWorst(UIColor *a, UIColor *b) {
    if ([a isEqual:CTL_RED] || [b isEqual:CTL_RED]) return CTL_RED;
    return ([a isEqual:CTL_YELLOW] || [b isEqual:CTL_YELLOW]) ? CTL_YELLOW : CTL_GREEN;
}

#pragma mark - Tessera di una sonda

@implementation CtlSensorTile {
    UIColor *_color; NSString *_icon; NSNumber *_shown; BOOL _armed, _tall; CGFloat _ty;
    UIImageView *_iconView; UILabel *_nameL, *_stateL;
}
- (instancetype)initWithFrame:(CGRect)f key:(NSString *)key name:(NSString *)name icon:(NSString *)icon color:(UIColor *)color {
    if ((self = [super initWithFrame:f])) {
        _key = [key copy]; _icon = icon; _color = color;
        _tall = f.size.height >= 54;      // tessera alta: icona e nome sopra, stato sotto a tutta larghezza
        _ty = (f.size.height - 38) / 2 + 1;
        _iconView = [[UIImageView alloc] initWithFrame:_tall ? CGRectMake(8, f.size.height / 2 - 24, 28, 28) : CGRectMake(8, (f.size.height - 28) / 2, 28, 28)];
        _nameL = CtlLabel(_tall ? CGRectMake(42, f.size.height / 2 - 24, f.size.width - 48, 28) : CGRectMake(44, _ty, f.size.width - 50, 20), name, _tall ? 15 : 14, YES, CTL_INK);
        _stateL = CtlLabel(_tall ? CGRectMake(11, f.size.height / 2 + 7, f.size.width - 17, 16) : CGRectMake(44, _ty + 20, f.size.width - 50, 16), @"", _tall ? 12 : 11, YES, CTL_INK2);
        self.layer.cornerRadius = 10;
        for (UIView *v in @[_iconView, _nameL, _stateL]) { v.userInteractionEnabled = NO; [self addSubview:v]; }
        _nameL.adjustsFontSizeToFitWidth = YES; _nameL.minimumScaleFactor = 0.8;
        [self show:NO];
    }
    return self;
}
- (void)setArmed:(BOOL)a {
    if (_armed == a) return;
    _armed = a;
    if (a) {
        self.backgroundColor = [CTL_ORANGE colorWithAlphaComponent:0.22]; self.layer.borderWidth = 2; self.layer.borderColor = CTL_ORANGE.CGColor;
        _stateL.text = @"di nuovo: stacca"; _stateL.textColor = CTL_ORANGE;
    } else { _shown = nil; [self show:_isOn]; }
}
- (void)show:(BOOL)on {
    _isOn = on;
    if ((_shown && _shown.boolValue == on) || _armed) return;
    _shown = @(on);
    self.backgroundColor = on ? [_color colorWithAlphaComponent:0.20] : CTL_CARD2;
    self.layer.borderWidth = CtlLight && !on ? 0 : 1.5; self.layer.borderColor = (on ? _color : CTL_LINE).CGColor;
    // icone Health Icons (CC0, healthicons.org) come su Android: PNG 96×96 usate come maschera e colorate
    UIImage *hi = [[UIImage imageNamed:[@"ic_sonda_" stringByAppendingString:_key]] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    if (hi) { _iconView.contentMode = UIViewContentModeScaleAspectFit; _iconView.tintColor = on ? _color : CTL_INK3; _iconView.image = hi; }
    else _iconView.image = CtlIcon(_icon, 26, on ? _color : CTL_INK3);
    _nameL.textColor = on ? CTL_INK : CTL_INK2;
    // stato anche come forma (● / ○), non solo come colore
    _stateL.text = on ? @"● attaccata" : @"○ staccata"; _stateL.textColor = on ? _color : CTL_INK2;
}
- (void)reserve:(CGFloat)w {
    CGFloat W = self.frame.size.width, H = self.frame.size.height;
    // tessera alta: il nome resta intero, il tasto del lato sta sulla riga dello stato
    if (_tall) { _nameL.frame = CGRectMake(42, H / 2 - 24, W - 46, 28); _stateL.frame = CGRectMake(11, H / 2 + 7, W - 15 - w, 16); }
    else { _nameL.frame = CGRectMake(44, _ty, W - 50 - w, 20); _stateL.frame = CGRectMake(44, _ty + 20, W - 50 - w, 16); }
    _stateL.adjustsFontSizeToFitWidth = YES; _stateL.minimumScaleFactor = 0.8;
}
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; self.alpha = h ? 0.6 : 1; }
@end

#pragma mark -

@implementation CtlViewController

- (instancetype)initWithModel:(CtlModel *)model {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _m = model; _sel = @"hr"; _open = -1; _prepSec = 30; _flashKind = @"ok"; _obsWho = @"";
        _tiles = [NSMutableDictionary dictionary]; _tileValue = [NSMutableDictionary dictionary]; _tileSub = [NSMutableDictionary dictionary];
        _tileCap = [NSMutableDictionary dictionary]; _tileCapText = [NSMutableDictionary dictionary]; _tileLine = [NSMutableDictionary dictionary];
        _tileDash = [NSMutableDictionary dictionary]; _tileArrow = [NSMutableDictionary dictionary];
        _custom = [NSMutableArray array]; _updaters = [NSMutableArray array]; _setTouched = [NSMutableDictionary dictionary];
        _siteBtn = [NSMutableDictionary dictionary]; _quickCount = [NSMutableDictionary dictionary];
        _rows = [NSMutableDictionary dictionary]; _rhythmBtn = [NSMutableDictionary dictionary]; _sensorArmed = [NSMutableDictionary dictionary];
        _onsetSeg = [NSMutableArray array]; _vfBtns = [NSMutableDictionary dictionary]; _rhyTapAt = [NSMutableDictionary dictionary];
        _monChangedAt = [NSMutableDictionary dictionary]; _monLastVal = [NSMutableDictionary dictionary]; _ecgTapAt = [NSMutableDictionary dictionary]; _condBtns = [NSMutableDictionary dictionary];
        _sw = [NSMutableDictionary dictionary]; _swTouched = [NSMutableDictionary dictionary]; _sensorTile = [NSMutableDictionary dictionary];
        _pending = [NSMutableDictionary dictionary]; _origFrame = [NSMutableDictionary dictionary]; _faultLocal = [NSMutableDictionary dictionary];
        _trSeen = [NSMutableDictionary dictionary];
        _sigAt = -100; _sigShown = -1; _layoutAskedAt = -100; _cprTapAt = -100; _lastShockSeen = -1;
        _autoSeqSeen = -1; _autoUndone = -1; _undoInFlight = -1; _tx12Dismissed = -1; _tx12Flashed = -1;
        _loadedAt = CACurrentMediaTime();
        for (id o in [[NSUserDefaults standardUserDefaults] arrayForKey:@"sf_states"] ?: @[]) if ([o isKindOfClass:[NSDictionary class]]) [_custom addObject:o];
        _sala = [[CtlSala alloc] initWithModel:model];
    }
    return self;
}

- (instancetype)initWithModel:(CtlModel *)model from:(CtlViewController *)o {
    if ((self = [self initWithModel:model])) {
        _noSplash = YES;
        _sel = o->_sel; _open = o->_open; _prepare = o->_prepare; _prepSec = o->_prepSec;
        [_pending addEntriesFromDictionary:o->_pending]; _pendingRhythm = o->_pendingRhythm; _pendingMorph = o->_pendingMorph;
        _onsetImmediate = o->_onsetImmediate; _lastState = o->_lastState; _quickSession = o->_quickSession;
        [_quickCount addEntriesFromDictionary:o->_quickCount]; _obsForce = o->_obsForce; _faultsOpen = o->_faultsOpen; _faultsMore = o->_faultsMore;
        _tx12Dismissed = o->_tx12Dismissed; _tx12Flashed = o->_tx12Flashed; _autoSeqSeen = o->_autoSeqSeen; _autoUndone = o->_autoUndone;
        _lastShockSeen = o->_lastShockSeen; _endReopenTried = YES; _wasMine = o->_wasMine; _sigForced = o->_sigForced;
        _sala = o->_sala;                                   // la diretta della Sala continua
    }
    return self;
}
- (void)retire {
    _retired = YES; [_tickTimer invalidate]; _tickTimer = nil; [_rampTimer invalidate]; _rampTimer = nil;
    [_cprPanel retire];
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (void)afterDelay:(double)s run:(void (^)(void))b { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), b); }

#pragma mark - Costruzione

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = CTL_BG;
    [UIDevice currentDevice].batteryMonitoringEnabled = YES;
    CGFloat CW = VCCW;
    [self buildStatusBar];
    [self buildTiles];
    [self buildLeft];
    _center = CtlCard(CGRectMake(VCCX, VCTOP, CW, VCCOLB - VCTOP)); [self.view addSubview:_center];
    _edTitle = CtlLabel(CGRectMake(20, 14, CW - 40 - 56, 28), @"", 22, YES, CTL_INK); [_center addSubview:_edTitle];
    // il testo d'aiuto del pannello sta dietro «i» (le regole importanti sono sui tasti)
    _edSub = CtlLabel(CGRectMake(20, 42, CW - 40, 32), @"", 12.5, NO, CTL_INK2); _edSub.numberOfLines = 2; _edSub.hidden = YES; [_center addSubview:_edSub];
    CtlViewController *me = self;
    _infoBtn = [CtlButton buttonWithTitle:@"" style:CtlButtonQuiet color:nil frame:CGRectMake(CW - 20 - 48, 8, 48, 40) target:nil action:NULL];
    _infoBtn.onTap = ^{ [me showEdInfo]; };
    [_infoBtn setIcon:@"info" above:NO]; _infoBtn.accessibilityIdentifier = @"ed.info"; [_center addSubview:_infoBtn];
    // «INSORGENZA [Realistica] [Di colpo]» nella riga del titolo del pannello Ritmo: vale per i prossimi cambi di ritmo
    {
        CGFloat right = CW - 20 - 48 - 8, w2 = 84, w1 = 96;
        // la didascalia sta sopra i due tasti: il titolo del pannello resta intero
        _onsetCap = CtlLabel(CGRectMake(right - w2 - 4 - w1, 2, w1 + 4 + w2, 13), @"INSORGENZA", 9.5, YES, CTL_INK2);
        _onsetCap.textAlignment = NSTextAlignmentCenter; _onsetCap.adjustsFontSizeToFitWidth = YES; _onsetCap.minimumScaleFactor = 0.8;
        _onsetCap.hidden = YES; [_center addSubview:_onsetCap];
        NSArray *vals = @[@"auto", @"immediate"];
        for (NSUInteger i = 0; i < 2; i++) {
            CGRect f = i == 0 ? CGRectMake(right - w2 - 4 - w1, 16, w1, 34) : CGRectMake(right - w2, 16, w2, 34);
            CtlButton *b = [CtlButton buttonWithTitle:i == 0 ? @"Realistica" : @"Di colpo" style:CtlButtonQuiet color:nil frame:f target:nil action:NULL];
            b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; b.maxLines = 1; b.accessibilityIdentifier = [@"onset." stringByAppendingString:vals[i]]; b.hidden = YES;
            BOOL imm = i == 1;
            b.onTap = ^{ [me onsetChosen:imm]; };
            [_center addSubview:b]; [_onsetSeg addObject:b];
        }
    }
    // corpo del pannello: dal titolo (52) fino alla striscia dei messaggi (44 + 8 in fondo): 466 con le carte da y 118 (prima 474)
    _edBody = [[UIView alloc] initWithFrame:CGRectMake(20, 52, CW - 40, VCCOLB - VCTOP - 52 - 52)]; [_center addSubview:_edBody];
    // striscia dei messaggi in fondo al pannello centrale: ✓ eseguito, ✕ non eseguito, i avviso, IN ATTESA tratteggiato
    _msgBox = [[UIView alloc] initWithFrame:CGRectMake(8, VCCOLB - VCTOP - 8 - 44, CW - 16, 44)]; _msgBox.layer.cornerRadius = 10; _msgBox.layer.borderWidth = 1;
    _msgBox.hidden = YES; _msgBox.accessibilityIdentifier = @"msg.strip"; [_center addSubview:_msgBox];
    _msgDash = [[CtlDashBox alloc] initWithFrame:_msgBox.bounds color:CTL_YELLOW_FILL]; _msgDash.hidden = YES; [_msgBox addSubview:_msgDash];
    _msgIcon = CtlLabel(CGRectMake(12, 0, 22, 44), @"", 18, YES, CTL_INK); _msgIcon.textAlignment = NSTextAlignmentCenter; [_msgBox addSubview:_msgIcon];
    _msg = CtlLabel(CGRectMake(40, 0, CW - 16 - 52, 44), @"", 14, YES, CTL_INK2); _msg.numberOfLines = 2; _msg.adjustsFontSizeToFitWidth = YES; _msg.minimumScaleFactor = 0.75;
    [_msgBox addSubview:_msg];
    // banner in alto nel pannello centrale: avanzamento automatico con «Annulla», monitor diventato DAE, 12D trasmesso
    _noticeBox = [[UIView alloc] initWithFrame:CGRectMake(8, 6, CW - 16, 72)]; _noticeBox.backgroundColor = CTL_WARN_BG; _noticeBox.layer.cornerRadius = 10;
    _noticeBox.layer.borderWidth = 1.5; _noticeBox.layer.borderColor = CTL_YELLOW_FILL.CGColor; _noticeBox.hidden = YES; _noticeBox.accessibilityIdentifier = @"notice";
    _noticeText = CtlLabel(CGRectMake(14, 0, CW - 16 - 14 - 186, 72), @"", 14, YES, CTL_WARN_INK); _noticeText.numberOfLines = 4;
    _noticeText.adjustsFontSizeToFitWidth = YES; _noticeText.minimumScaleFactor = 0.7; [_noticeBox addSubview:_noticeText];
    _noticeBtn = [CtlButton buttonWithTitle:@"Annulla" style:CtlButtonFilled color:CTL_YELLOW frame:CGRectMake(CW - 16 - 176, 12, 166, 48) target:nil action:NULL];
    _noticeBtn.onTap = ^{ [me noticeTapped]; };
    _noticeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; _noticeBtn.maxLines = 2; [_noticeBtn setTitleColor:CTL_ON_WARN forState:UIControlStateNormal];
    _noticeBtn.accessibilityIdentifier = @"notice.action"; [_noticeBox addSubview:_noticeBtn];
    [_center addSubview:_noticeBox];
    [self buildRight];
    [self buildBar];
    _pairing = [[CtlPairingView alloc] initWithFrame:CGRectMake(0, 0, CTL_W, CTL_H) model:_m];
    [self.view addSubview:_pairing];
    // pannelli che si aprono sopra la regia: «Come vedi l'RCP?» e «Funzioni avanzate»
    _cprPanel = [[CtlCprPanel alloc] initWithFrame:CGRectMake(0, 0, CTL_W, CTL_H) model:_m]; _cprPanel.hidden = YES;
    _cprPanel.observing = ^BOOL { return me->_observing; }; _cprPanel.obsWho = ^NSString * { return me->_obsWho; };
    _cprPanel.flash = ^(NSString *t) { [me flash:t]; };
    _fxPanel = [[CtlFxPanel alloc] initWithFrame:CGRectMake(0, 0, CTL_W, CTL_H) model:_m]; _fxPanel.hidden = YES;
    _fxPanel.observing = ^BOOL { return me->_observing; }; _fxPanel.obsWho = ^NSString * { return me->_obsWho; };
    _fxPanel.flash = ^(NSString *t) { [me flash:t]; };
    _m.onUpdate = ^{ [me refresh]; };
    // sola osservazione: i comandi non partono; un avviso breve, non bloccante
    _m.observing = ^BOOL { return me->_observing; };
    _m.onBlocked = ^{
        me->_obsBlockedAt = CACurrentMediaTime();
        if (CACurrentMediaTime() - me->_obsSaidAt > 1.5) { me->_obsSaidAt = CACurrentMediaTime(); [me flash:VCF(@"Comanda %@: tocca «Prendi il comando» per regolare", me->_obsWho) sec:4]; }
        [me refresh];
    };
    _m.onNotice = ^(NSString *t) {      // due avvisi di fila (azzerato + inviata) restano insieme
        NSString *old = me->_flash;
        [me flash:(old && CACurrentMediaTime() < me->_flashUntil - 4 && ![old isEqualToString:t]) ? VCF(@"%@ · %@", old, t) : t sec:12];
        [me refresh];
    };
    // il timer fa solo scadere scritte e tasti armati: se lo stato è appena arrivato non si ridisegna due volte
    _tickTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    [self refresh];
    if (!_noSplash) [self showSplash:NO];
}
// collegati, le letture dello stato arrivano ogni ~1,05 s e ridisegnano da sole: con la soglia a 0,9 s il timer rifaceva quasi
// sempre un secondo ridisegno completo subito dopo (≈2 al secondo invece di 1, misurato il 05/12); serve solo se le letture tardano
- (void)tick { if (CACurrentMediaTime() - _lastRefreshAt > (_m.stage == CtlStageReady ? 1.6 : 0.9)) [self refresh]; }

- (void)buildTiles {
    NSDictionary *caps = @{@"hr": @"RITMO · FC  bpm", @"bp": @"PA  mmHg", @"spo2": @"SpO₂  %", @"resp": @"FR · EtCO₂", @"exam": @"TEMP · REFILL", @"defib": @"TERAPIA ELETTRICA", @"drugs": @"FARMACI ATTIVI"};
    NSDictionary *cols = @{@"hr": CTL_HR, @"bp": CTL_BP, @"spo2": CTL_SPO2, @"resp": CTL_CO2, @"exam": CTL_TEMP, @"defib": CTL_ORANGE, @"drugs": CTL_INK};
    CGFloat x = 8;
    for (NSString *k in VCTileOrder()) {
        CGFloat w = VCTileWidth(k, VCTileOrder());
        UIControl *t = [[UIControl alloc] initWithFrame:CGRectMake(x, VCTILEY, w, VCTILEH)];
        t.backgroundColor = CTL_CARD; t.layer.cornerRadius = 12;
        if (CtlLight) {      // come le carte: ombra quasi impercettibile (percorso fisso: la tessera cambia misura solo con relayoutTile)
            t.layer.shadowColor = CTL_CARD_SHADOW.CGColor; t.layer.shadowOpacity = 0.07; t.layer.shadowRadius = 3; t.layer.shadowOffset = CGSizeMake(0, 1);
            t.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:t.bounds cornerRadius:12].CGPath;
        }
        t.accessibilityIdentifier = [@"tile." stringByAppendingString:k];
        [t addTarget:self action:@selector(tileTapped:) forControlEvents:UIControlEventTouchUpInside];
        UILabel *c = CtlLabel(CGRectMake(12, 7, w - 24, 14), caps[k], 10.5, YES, CTL_INK2); c.userInteractionEnabled = NO; [t addSubview:c];
        c.adjustsFontSizeToFitWidth = YES; c.minimumScaleFactor = 0.8; _tileCap[k] = c; _tileCapText[k] = caps[k];
        BOOL words = [k isEqualToString:@"defib"];
        UILabel *v = CtlLabel(CGRectMake(12, 24, [k isEqualToString:@"hr"] ? 60 : w - 24, 40), @"--", words ? 20 : 32, YES, cols[k]);
        v.font = words ? [UIFont boldSystemFontOfSize:CtlFS(20)] : CtlDigits(32, YES);
        v.adjustsFontSizeToFitWidth = YES; v.minimumScaleFactor = 0.5; v.numberOfLines = words ? 2 : 1; v.userInteractionEnabled = NO;
        [t addSubview:v];
        if ([k isEqualToString:@"hr"]) {      // accanto alla FC il nome del ritmo (due righe)
            UILabel *r = CtlLabel(CGRectMake(76, 24, w - 84, 40), @"--", 14, YES, CTL_INK); r.numberOfLines = 2;
            r.adjustsFontSizeToFitWidth = YES; r.minimumScaleFactor = 0.65; r.userInteractionEnabled = NO; [t addSubview:r]; _tileRhythm = r;
        }
        UILabel *s = CtlLabel(CGRectMake(12, 68, w - 24 - 14, 16), @"", 11, NO, CTL_INK2); s.adjustsFontSizeToFitWidth = YES; s.minimumScaleFactor = 0.7; s.userInteractionEnabled = NO; [t addSubview:s];
        [self extraTile:t key:k width:w];
        if ([k isEqualToString:@"hr"]) {      // sotto il ritmo la morfologia attiva («STEMI inf · BAV 1°»), solo se alterata
            UILabel *e = CtlLabel(CGRectMake(76, 46, w - 84, 18), @"", 11.5, YES, CTL_INK2); e.adjustsFontSizeToFitWidth = YES; e.minimumScaleFactor = 0.7;
            e.userInteractionEnabled = NO; e.hidden = YES; e.accessibilityIdentifier = @"tile.hr.ecg"; [t addSubview:e]; _tileEcg = e;
        }
        [self.view addSubview:t];
        _tiles[k] = t; _tileValue[k] = v; _tileSub[k] = s;
        x += w + 8;
    }
}
// la tessera è una scheda: «›» in basso a destra, linea azzurra se aperta, tratteggio giallo con modifiche in attesa, «→ arrivo»
- (void)extraTile:(UIControl *)t key:(NSString *)k width:(CGFloat)w {
    UILabel *ch = CtlLabel(CGRectMake(w - 22, 58, 14, 22), @"›", 20, YES, CTL_INK3); ch.userInteractionEnabled = NO; ch.textAlignment = NSTextAlignmentCenter; ch.tag = 31; [t addSubview:ch];
    UIView *ln = [[UIView alloc] initWithFrame:CGRectMake(12, 88, w - 24, 3)]; ln.backgroundColor = CTL_TINT; ln.layer.cornerRadius = 1.5; ln.hidden = YES; ln.userInteractionEnabled = NO; [t addSubview:ln]; _tileLine[k] = ln;
    CtlDashBox *d = [[CtlDashBox alloc] initWithFrame:CGRectMake(0, 0, w, VCTILEH) color:CTL_YELLOW_FILL]; d.radius = 12; d.hidden = YES; d.userInteractionEnabled = NO; [t addSubview:d]; _tileDash[k] = d;
    UILabel *a = CtlLabel(CGRectMake(w - 106, 62, 80, 16), @"", 12, YES, CTL_INK); a.textAlignment = NSTextAlignmentRight; a.userInteractionEnabled = NO; a.font = CtlDigits(12, YES);
    a.hidden = YES; [t addSubview:a]; _tileArrow[k] = a;
    t.layer.borderWidth = CTL_T(1, 0); t.layer.borderColor = CTL_LINE.CGColor;
}
- (void)relayoutTile:(NSString *)k width:(CGFloat)w {
    UIControl *t = _tiles[k];
    // tessera alta 84 (05/12, barra di stato in cima): didascalia 7, valore 21…59, riga sotto 62, linea 79
    _tileCap[k].frame = CGRectMake(12, 7, w - 24, 14);
    _tileValue[k].frame = CGRectMake(12, 21, [k isEqualToString:@"hr"] ? 60 : w - 24, 38);
    if ([k isEqualToString:@"hr"]) { _tileRhythm.frame = CGRectMake(76, 21, w - 84, 38); _tileEcg.frame = CGRectMake(76, 41, w - 84, 18); }
    _tileSub[k].frame = CGRectMake(12, 62, w - 24 - 14, 16);
    _tileLine[k].frame = CGRectMake(12, 79, w - 24, 3);
    _tileDash[k].frame = CGRectMake(0, 0, w, VCTILEH); [_tileDash[k] setNeedsDisplay];
    if (t.layer.shadowOpacity > 0) t.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, w, VCTILEH) cornerRadius:12].CGPath;
    _tileArrow[k].frame = CGRectMake(w - 106, 62, 80, 16);
    [t viewWithTag:31].frame = CGRectMake(w - 22, 58, 14, 22);
}

// «i» del pannello centrale: il testo d'aiuto
- (void)showEdInfo {
    NSString *t = _edSub.text ?: @"";
    if (!t.length) return;
    CtlSheet *a = [CtlSheet confirm:_edTitle.text ?: @"Aiuto" message:t];
    a.cancelTitle = @"Ho capito";
    [a present];
}

// sola osservazione: un piccolo lucchetto ambra nell'angolo dei comandi che cambiano il paziente (niente velo)
- (void)refreshLocks:(BOOL)busy {
    if (_lockShown && _lockShown.boolValue == busy && !busy) return;
    _lockShown = @(busy);
    NSMutableArray<CtlButton *> *list = [NSMutableArray arrayWithObjects:_cprBtn, _ventBtn, _nibpBtn, _muteBtn, _touchBtn, _powerBtn, nil];
    [list addObjectsFromArray:_rhythmBtn.allValues]; [list addObjectsFromArray:_vfBtns.allValues]; [list addObjectsFromArray:_condBtns.allValues];
    if (_onsetSkipBtn) [list addObject:_onsetSkipBtn];
    for (CtlButton *b in list) {
        if (busy) [b setTag:nil fill:CTL_AMBER icon:@"lock"];
        else if (![_rhythmBtn.allValues containsObject:b]) [b setTag:nil fill:nil icon:nil];
    }
}

// stato delle tessere: scheda aperta, modifiche preparate (tratteggio giallo), fuori limiti (bordo rosso, didascalia, valore che
// pulsa piano; silenziati = tratteggio rosso), temperatura e refill fuori norma, transizione in corso («→ 130»)
- (void)refreshTileStates:(NSDictionary *)st pulse:(BOOL)pulse {
    NSDictionary *L = CtlDict(st[@"alarm_limits"]) ?: @{};
    NSNumber *(^n)(NSString *) = ^NSNumber *(NSString *k) { return CtlNum(st[k]); };
    BOOL (^lt)(NSString *, NSString *) = ^BOOL(NSString *k, NSString *l) { NSNumber *v = n(k), *x = CtlNum(L[l]); return v && x && v.doubleValue < x.doubleValue; };
    BOOL (^gt)(NSString *, NSString *) = ^BOOL(NSString *k, NSString *l) { NSNumber *v = n(k), *x = CtlNum(L[l]); return v && x && v.doubleValue > x.doubleValue; };
    double temp = n(@"temperature_c") ? n(@"temperature_c").doubleValue : 37, crt = n(@"crt_s") ? n(@"crt_s").doubleValue : 0;
    NSDictionary *warn = @{
        @"hr": @((BOOL)((!pulse && st[@"pulse_present"]) || lt(@"heart_rate_bpm", @"hr_low") || gt(@"heart_rate_bpm", @"hr_high"))),
        @"bp": @((BOOL)(lt(@"systolic_mmhg", @"sys_low") || gt(@"systolic_mmhg", @"sys_high"))),
        @"spo2": @((BOOL)lt(@"spo2_percent", @"spo2_low")),
        @"resp": @((BOOL)(lt(@"respiratory_rate_rpm", @"rr_low") || gt(@"respiratory_rate_rpm", @"rr_high") || lt(@"etco2_mmhg", @"etco2_low") || gt(@"etco2_mmhg", @"etco2_high"))),
        @"exam": @((BOOL)(temp < 35 || temp > 38.5 || crt > 3)) };
    BOOL muted = [st[@"alarms_muted_remaining_s"] integerValue] > 0;
    NSDictionary *tr = CtlDict(st[@"transitions"]) ?: @{};
    _warnPhase = !_warnPhase;
    for (NSString *k in _tiles) {
        UIControl *t = _tiles[k];
        BOOL on = [k isEqualToString:_sel] || ([k isEqualToString:@"hr"] && ([_sel isEqualToString:@"rhythm"] || [_sel isEqualToString:@"ecg"]));
        BOOL pend = [k isEqualToString:@"hr"] && (_pendingRhythm || _pendingMorph);
        for (NSString *p in VCTileParams(k)) if (_pending[p]) pend = YES;
        BOOL w = [warn[k] boolValue];
        t.backgroundColor = on ? CTL_SELECTED : CTL_CARD;
        _tileLine[k].hidden = !on;
        t.layer.borderWidth = w && !muted ? 2 : CTL_T(1, 0);      // chiaro: tessera bianca con l'ombra delle carte, filo solo per l'allarme
        t.layer.borderColor = (w && !muted ? CTL_RED : CTL_LINE).CGColor;
        CtlDashBox *d = _tileDash[k];
        d.hidden = !(pend || (w && muted)); d.color = pend ? CTL_YELLOW_FILL : CTL_RED;
        UILabel *cap = _tileCap[k]; NSString *base = _tileCapText[k] ?: @"";
        NSString *ct = (w && ![k isEqualToString:@"hr"]) ? [base stringByAppendingString:[k isEqualToString:@"exam"] ? @" · FUORI NORMA" : @" · FUORI LIMITI"]
                     : (w && pulse ? [base stringByAppendingString:@" · FUORI LIMITI"] : base);
        if (w && ct.length > base.length) {      // tessera stretta (SpO₂): se «· FUORI LIMITI» non ci sta neanche rimpicciolito, nome senza unità + «· FUORI»
            CGFloat room = cap.bounds.size.width / cap.minimumScaleFactor;
            if ([ct sizeWithAttributes:@{NSFontAttributeName: cap.font}].width > room) {
                NSString *name = [[base componentsSeparatedByString:@" "] firstObject];
                ct = [name stringByAppendingString:@" · FUORI"];
                if ([ct sizeWithAttributes:@{NSFontAttributeName: cap.font}].width > room) ct = @"FUORI LIMITI";
            }
        }
        if (![cap.text isEqualToString:ct]) cap.text = ct;
        cap.textColor = w ? CTL_WARN_RED : CTL_INK2;
        UILabel *v = _tileValue[k];
        CGFloat a = w && _warnPhase ? 0.6 : 1;
        if (fabs(v.alpha - a) > 0.01) [UIView animateWithDuration:0.6 animations:^{ v.alpha = a; }];
        UILabel *arrow = _tileArrow[k];
        NSString *key = nil; for (NSString *p in VCTileParams(k)) if (tr[p]) { key = p; break; }
        id to = key ? CtlDict(tr[key])[@"to"] : nil;
        NSString *at = @"";
        if (to && !([k isEqualToString:@"hr"] && !pulse))
            at = [@"→ " stringByAppendingString:[k isEqualToString:@"bp"] ? VCF(@"%@/%@", VCDesc(CtlDict(tr[@"systolic_mmhg"])[@"to"] ?: st[@"systolic_mmhg"]), VCDesc(CtlDict(tr[@"diastolic_mmhg"])[@"to"] ?: st[@"diastolic_mmhg"])) : VCDesc(to)];
        arrow.hidden = at.length == 0; if (![arrow.text isEqualToString:at]) arrow.text = at;
        // durante una transizione la riga in basso è «→ arrivo» (intera); il valore del monitor torna alla fine
        UILabel *sl = _tileSub[k]; CGFloat sw = t.bounds.size.width - 24 - 14;
        if (fabs(sl.frame.size.width - sw) > 0.5) sl.frame = CGRectMake(12, 68, sw, 16);
        sl.hidden = at.length > 0;
        if (at.length && fabs(arrow.frame.size.width - sw) > 0.5) { arrow.frame = CGRectMake(12, 68, sw, 16); arrow.textAlignment = NSTextAlignmentLeft; }
        arrow.textColor = [k isEqualToString:@"hr"] ? CTL_HR : (v.textColor ?: CTL_INK);
    }
}

- (void)buildLeft {
    // sopra le schede la carta «dispositivi»: controller, tablet monitor, volume del tablet monitor, segnale
    // 05/12: il box dei dispositivi è diventato la barra di stato in cima (buildStatusBar); le schede salgono a VCTOP
    _leftSeg = [[CtlTabs alloc] initWithFrame:CGRectMake(8, VCTOP, VCLW, 44) titles:@[@"Stati", @"Scenario", @"Registro", @"Storia Sim"]];
    NSInteger li = [[NSUserDefaults standardUserDefaults] integerForKey:@"sf_left"];
    _leftSeg.selectedSegmentIndex = li >= 0 && li < 4 ? li : 0;
    _leftSeg.accessibilityIdentifier = @"left.seg";
    [_leftSeg addTarget:self action:@selector(leftChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_leftSeg];
    UIView *card = CtlCard(CGRectMake(8, VCLEFTY, VCLW, VCLEFTH)); [self.view addSubview:card];
    _leftScroll = [[CtlScrollView alloc] initWithFrame:CGRectMake(0, 0, VCLW, VCLEFTH)];
    _leftScroll.indicatorStyle = CTL_SCROLL_IND;
    [card addSubview:_leftScroll];
    _leftFooter = [[UIView alloc] initWithFrame:CGRectMake(0, VCLEFTH, VCLW, 0)]; _leftFooter.backgroundColor = CTL_CARD;
    [card addSubview:_leftFooter];
    card.clipsToBounds = YES;
}

- (void)buildRight {
    // 05/12 (revisione 2, decisione dell'utente): dall'alto DISPOSITIVO DEI PARTECIPANTI (accensione, tasto largo), SONDE,
    // AZIONI RAPIDE, RIANIMAZIONE. «Layout» e «Sala» sono nel piè di pagina accanto a «Monitor». Lo spazio liberato va alle
    // tessere delle sonde (60 pt) e ai comandi dell'arresto. Griglia di 8 pt, carte con padding 12, bersagli >= 44 pt.
    CGFloat RW = VCRW, RX = VCRX, IW = RW - 24;
    CtlViewController *me = self;
    CGFloat cap = 14;
    // 1) dispositivo dei partecipanti
    CGFloat py0 = VCTOP, ph = 8 + cap + 2 + 52 + 12;
    UIView *pc = CtlCard(CGRectMake(RX, py0, RW, ph)); [self.view addSubview:pc];
    [pc addSubview:CtlLabel(CGRectMake(12, 8, IW, cap), @"DISPOSITIVO DEI PARTECIPANTI", 11, YES, CTL_INK2)];
    _powerBtn = [CtlButton buttonWithTitle:@"Accendi il dispositivo" style:CtlButtonTinted color:CTL_GREEN frame:CGRectMake(12, 8 + cap + 2, IW, 52) target:nil action:NULL];
    _powerBtn.onTap = ^{ [me powerTapped]; };
    _powerBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(16)]; _powerBtn.maxLines = 1; _powerBtn.accessibilityIdentifier = @"act.power"; [_powerBtn setIcon:@"power" above:NO]; [pc addSubview:_powerBtn];
    // 2) sonde
    CGFloat gw = (IW - 8) / 2, gg = 8, hy = 30, gh = 58;
    CGFloat sh = hy + 4 * gh + 3 * gg + 12, sy0 = py0 + ph + 8;
    UIView *s = CtlCard(CGRectMake(RX, sy0, RW, sh)); [self.view addSubview:s];
    [s addSubview:CtlLabel(CGRectMake(12, 8, IW, cap), @"SONDE SUL PAZIENTE", 11, YES, CTL_INK2)];
    NSUInteger i = 0;
    for (NSArray *d in Sensors()) {
        NSArray *sh2 = SensorShort(d[0]);
        CGRect f = CGRectMake(12 + (i % 2) * (gw + 8), hy + (i / 2) * (gh + gg), gw, gh);
        CtlSensorTile *t = [[CtlSensorTile alloc] initWithFrame:f key:d[0] name:sh2[0] icon:sh2[1] color:d[2]];
        t.accessibilityIdentifier = [@"sw." stringByAppendingString:d[0]];
        [t addTarget:self action:@selector(sensorTapped:) forControlEvents:UIControlEventTouchUpInside];
        [s addSubview:t]; _sensorTile[d[0]] = t;
        if ([@[@"spo2", @"nibp", @"art"] containsObject:d[0]]) {       // lato della sonda: tasto sulla riga dello stato, nome intero sopra
            [t reserve:46];
            CtlButton *sb = [CtlButton buttonWithTitle:@"dx" style:CtlButtonQuiet color:nil frame:CGRectMake(gw - 46, gh - 30, 42, 26) target:self action:@selector(siteTapped:)];
            sb.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; sb.maxLines = 1; sb.accessibilityIdentifier = [@"site." stringByAppendingString:d[0]]; sb.hidden = YES;
            sb.backgroundColor = CTL_T([UIColor colorWithWhite:0 alpha:0.30], CTL_CARD); sb.layer.cornerRadius = 8; sb.layer.borderWidth = 0;
            [t addSubview:sb]; _siteBtn[d[0]] = sb;
        }
        i++;
    }
    UILabel *hint = CtlLabel(CGRectMake(12 + gw + 8 + 6, hy + 3 * (gh + gg), gw - 12, gh), @"Tocca una sonda per attaccarla o staccarla", 11, NO, CTL_INK3);
    hint.numberOfLines = 0; hint.adjustsFontSizeToFitWidth = YES; hint.minimumScaleFactor = 0.85; [s addSubview:hint]; _sensorHint = hint;
    // 3) azioni rapide e 4) rianimazione: RCP e Ventila prendono il resto della colonna
    CGFloat ay = sy0 + sh + 8, AH = VCCOLB - ay;
    UIView *a = CtlCard(CGRectMake(RX, ay, RW, AH)); [self.view addSubview:a];
    __block CGFloat y = 8;
    void (^section)(NSString *) = ^(NSString *t) { [a addSubview:CtlLabel(CGRectMake(12, y, IW, cap), t, 11, YES, CTL_INK2)]; y += cap + 2; };
    CGFloat hQ = 48, hR = AH - 8 - 2 * (cap + 2) - hQ - 10 - 12;
    section(@"AZIONI RAPIDE");
    CGFloat qw = (IW - 16) / 3;
    _nibpBtn = [CtlButton buttonWithTitle:@"NIBP" style:CtlButtonQuiet color:nil frame:CGRectMake(12, y, qw, hQ) target:nil action:NULL];
    _nibpBtn.onTap = ^{ [me measureNibp:me->_nibpBtn]; };
    _muteBtn = [CtlButton buttonWithTitle:@"Silenzia" style:CtlButtonQuiet color:nil frame:CGRectMake(12 + qw + 8, y, qw, hQ) target:nil action:NULL];
    _muteBtn.onTap = ^{ [me toggleMute]; };
    _touchBtn = [CtlButton buttonWithTitle:@"Tocco" style:CtlButtonQuiet color:nil frame:CGRectMake(12 + 2 * (qw + 8), y, qw, hQ) target:nil action:NULL];
    _touchBtn.onTap = ^{ [me touchPatient]; };
    y += hQ + 10;
    section(@"RIANIMAZIONE");
    _cprBtn = [CtlButton buttonWithTitle:@"Avvia la RCP" style:CtlButtonQuiet color:nil frame:CGRectMake(12, y, (IW - 8) / 2, hR) target:nil action:NULL];
    _cprBtn.onTap = ^{ [me cprTapped]; };
    _ventBtn = [CtlButton buttonWithTitle:@"Ventila" style:CtlButtonQuiet color:nil frame:CGRectMake(12 + (IW - 8) / 2 + 8, y, (IW - 8) / 2, hR) target:nil action:NULL];
    _ventBtn.onTap = ^{ [me ventilate]; };
    NSArray *ids = @[@"act.cpr", @"act.vent", @"act.nibp", @"act.mute", @"act.touch"], *icons = @[@"cpr", @"lungs", @"gauge", @"bell", @"tap"];
    NSUInteger k = 0;
    for (CtlButton *b in @[_cprBtn, _ventBtn, _nibpBtn, _muteBtn, _touchBtn]) {
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(k < 2 ? 15 : 14)]; b.accessibilityIdentifier = ids[k]; [b setIcon:icons[k] above:YES]; k++; [a addSubview:b];
    }
    _muteBtn.minFont = 12;
}

// carta dei dispositivi: QUATTRO colonne uguali, titolo piccolo sopra e valore sotto: CONTROLLER (pila + %), MONITOR (pila + %
// del tablet monitor), VOLUME (altoparlante con onde + livello del tablet monitor, «Muto» a zero), SEGNALE (tacche + parola)
- (NSArray<UIView *> *)pileIn:(UIView *)parent x:(CGFloat)x y:(CGFloat)y {
    UIView *body = [[UIView alloc] initWithFrame:CGRectMake(x, y, 22, 12)]; body.layer.borderColor = CTL_INK2.CGColor; body.layer.borderWidth = 1.2; body.layer.cornerRadius = 3; [parent addSubview:body];
    UIView *tip = [[UIView alloc] initWithFrame:CGRectMake(x + 22.5, y + 3.5, 2, 5)]; tip.backgroundColor = CTL_INK2; [parent addSubview:tip];
    UIView *fill = [[UIView alloc] initWithFrame:CGRectMake(2, 2, 18, 8)]; fill.backgroundColor = CTL_GREEN; fill.layer.cornerRadius = 1.5; [body addSubview:fill];
    UIImageView *bolt = [[UIImageView alloc] initWithFrame:CGRectMake(5, -1, 12, 14)]; bolt.image = CtlIcon(@"bolt", 12, CTL_ON_BATT); bolt.contentMode = UIViewContentModeCenter; bolt.hidden = YES; [body addSubview:bolt];
    return @[body, fill, bolt];
}
// 05/12 (decisione dell'utente): barra di stato sottile in cima a tutta larghezza (al posto del box a sinistra). Un solo corpo
// (12 pt) per tutto, icone centrate sulla stessa riga: a sinistra il monitor collegato; a destra iPad (pila + %), Monitor
// (pila + %), Audio (altoparlante + %; tocco = «Allarmi, audio, movimenti»), Rete (tacche + parola), ora 24 h.
// Le caselle hanno larghezza fissa sul caso peggiore («100%», «Ottimo», «23:59»): niente salti e niente «…».
- (void)buildStatusBar {
    UIView *s = [[UIView alloc] initWithFrame:CGRectMake(0, 0, CTL_W, VCSTATH)]; s.backgroundColor = CTL_STATUSBAR; [self.view addSubview:s]; _statBar = s;
    UIView *hl = [[UIView alloc] initWithFrame:CGRectMake(0, VCSTATH - CTL_T(1, 0.5), CTL_W, CTL_T(1, 0.5))]; hl.backgroundColor = CTL_LINE; [s addSubview:hl];
    CGFloat cy = VCSTATH / 2;
    UILabel *(^lab)(NSString *, BOOL) = ^UILabel *(NSString *t, BOOL val) {
        UILabel *l = CtlLabel(CGRectZero, t, 12, val, val ? CTL_INK : CTL_INK2); if (val) l.font = CtlDigits(12, YES); [s addSubview:l]; return l; };
    CGFloat (^wOf)(NSString *, UILabel *) = ^CGFloat(NSString *t, UILabel *l) { return ceil([t sizeWithAttributes:@{NSFontAttributeName: l.font}].width) + 1; };
    // da destra verso sinistra
    __block CGFloat x = CTL_W - 12;
    void (^put)(UIView *, CGFloat, CGFloat) = ^(UIView *v, CGFloat w, CGFloat h) { x -= w; v.frame = CGRectMake(x, floor(cy - h / 2), w, h); };
    _wallClock = lab(@"", YES); put(_wallClock, wOf(@"23:59", _wallClock), 16); _wallClock.accessibilityIdentifier = @"dev.clock";
    x -= 22;
    _sigText = lab(@"—", YES); put(_sigText, wOf(@"Ottimo", _sigText), 16); x -= 5;
    NSMutableArray *bars = [NSMutableArray array]; x -= 19;
    for (int i = 0; i < 4; i++) { CGFloat h = 3 + 2.5 * i; UIView *b = [[UIView alloc] initWithFrame:CGRectMake(x + i * 5, cy + 5.5 - h, 3.5, h)]; b.layer.cornerRadius = 1; b.userInteractionEnabled = NO; [s addSubview:b]; [bars addObject:b]; }
    _sigBars = bars; x -= 6;
    UILabel *l4 = lab(@"Intensità collegamento", NO); put(l4, wOf(@"Intensità collegamento", l4), 16); x -= 22;   // nome chiesto dall'utente 05/12
    CGFloat audioR = x;
    _volText = lab(@"—", YES); put(_volText, wOf(@"100%", _volText), 16); x -= 3;
    _volIcon = [[UIImageView alloc] init]; _volIcon.userInteractionEnabled = NO; [s addSubview:_volIcon]; put(_volIcon, 16, 16); _volIcon.contentMode = UIViewContentModeScaleAspectFit; x -= 5;
    UILabel *l3 = lab(@"Audio", NO); put(l3, wOf(@"Audio", l3), 16);
    // il tocco su «Audio» apre «Allarmi, audio, movimenti» (in cima i due volumi); un secondo tocco torna indietro
    UIButton *volBtn = [[UIButton alloc] initWithFrame:CGRectMake(x - 8, 0, audioR - x + 16, VCSTATH)]; volBtn.accessibilityIdentifier = @"dev.volume";
    [volBtn addTarget:self action:@selector(volumeTapped) forControlEvents:UIControlEventTouchUpInside]; [s addSubview:volBtn];
    x -= 22;
    _monBatt = lab(@"—", YES); put(_monBatt, wOf(@"100%", _monBatt), 16); x -= 4;
    x -= 25; NSArray *p = [self pileIn:s x:x y:floor(cy - 6)]; _monBody = p[0]; _monFill = p[1]; _monBolt = p[2]; x -= 5;
    UILabel *l2 = lab(@"Monitor", NO); put(l2, wOf(@"Monitor", l2), 16); x -= 22;
    _batt = lab(@"—", YES); put(_batt, wOf(@"100%", _batt), 16); x -= 4;
    x -= 25; p = [self pileIn:s x:x y:floor(cy - 6)]; _battBody = p[0]; _battFill = p[1]; _battBolt = p[2]; x -= 5;
    UILabel *l1 = lab(@"Controller", NO); put(l1, wOf(@"Controller", l1), 16);
    // a sinistra: il monitor collegato
    // pallino disegnato (il carattere «●» non sta al centro della riga) e nome con lo stesso corpo e peso delle voci a destra
    _statDot = [[UIView alloc] initWithFrame:CGRectMake(12, cy - 3.5, 7, 7)]; _statDot.layer.cornerRadius = 3.5; _statDot.userInteractionEnabled = NO; [s addSubview:_statDot];
    _statName = lab(@"", NO); _statName.frame = CGRectMake(25, floor(cy - 8), x - 25 - 24, 16); _statName.accessibilityIdentifier = @"dev.name.text";
    UIButton *nb = [[UIButton alloc] initWithFrame:CGRectMake(0, 0, 300, VCSTATH)]; nb.accessibilityIdentifier = @"dev.name";       // tocco = menu del monitor
    [nb addTarget:self action:@selector(monitorMenu) forControlEvents:UIControlEventTouchUpInside]; [s addSubview:nb];
    [self tickWallClock];
}
// orologio reale (24 h): aggiornato al cambio del minuto, un solo risveglio al minuto (niente timer al secondo)
- (void)tickWallClock {
    static NSDateFormatter *f; if (!f) { f = [NSDateFormatter new]; f.dateFormat = @"HH:mm"; f.locale = [NSLocale localeWithLocaleIdentifier:@"it_IT"]; }
    NSDate *now = [NSDate date];
    NSString *t = [f stringFromDate:now];
    if (![_wallClock.text isEqualToString:t]) _wallClock.text = t;
    double sec = fmod([now timeIntervalSinceReferenceDate], 60.0);
    __weak CtlViewController *me = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((60.0 - sec + 0.05) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [me tickWallClock]; });
}
- (void)volumeTapped { if ([_sel isEqualToString:@"monitor"]) _sel = @"hr"; else [self openMonitorPanel]; [self refresh]; }

- (void)buildBar {
    CGFloat BW = CTL_W - 16;
    CtlViewController *me = self;
    _bar = CtlCard(CGRectMake(8, VCBARY, BW, VCBARH)); [self.view addSubview:_bar];
    // 05/12 (revisione 2, PROGETTO_LAYOUT_CONTROLLER.md § 4.6): progettata dallo stato più pieno (Prepara con N modifiche).
    // Tutti i tasti alti 48 a y 8. [timer 104][Avvia 96][FINE 104] | [Subito 92][Prepara 92][Durata 80] testo [Scarta 80][Applica 128] | [☰ 48]
    // il timer è un tasto vero («menu di regia ⋯»: azzera il timer, azzera lo scenario)
    UIView *clockCard = [[UIView alloc] initWithFrame:CGRectMake(8, 8, 104, 48)]; clockCard.backgroundColor = CTL_CARD2; clockCard.layer.cornerRadius = 10;
    clockCard.layer.borderWidth = CTL_T(1, 0); clockCard.layer.borderColor = CTL_HAIR(0.08).CGColor; clockCard.userInteractionEnabled = NO; [_bar addSubview:clockCard];
    _clock = CtlLabel(CGRectMake(18, 10, 86, 28), @"00:00", 27, YES, CTL_INK); _clock.font = CtlDigits(27, YES); [_bar addSubview:_clock];
    _clockSub = CtlLabel(CGRectMake(18, 38, 90, 13), @"TIMER · menu", 10, YES, CtlReadable(CTL_TINT, CTL_CARD2, 4.6)); [_bar addSubview:_clockSub];
    _clockBtn = [[UIControl alloc] initWithFrame:CGRectMake(4, 0, 112, VCBARH)]; _clockBtn.accessibilityIdentifier = @"bar.clock";
    [_clockBtn addTarget:self action:@selector(clockMenu) forControlEvents:UIControlEventTouchUpInside]; [_bar addSubview:_clockBtn];
    _pauseBtn = [CtlButton buttonWithTitle:@"Pausa" style:CtlButtonQuiet color:nil frame:CGRectMake(120, 8, 96, 48) target:nil action:NULL];
    _pauseBtn.onTap = ^{ [me togglePause]; };
    _pauseBtn.maxLines = 1; _pauseBtn.accessibilityIdentifier = @"bar.pause"; [_bar addSubview:_pauseBtn];
    // FINE SCENARIO (sempre con conferma); spento: «FINE SCENARIO / dopo Avvia» su due righe fisse
    _endBtn = [CtlButton buttonWithTitle:@"FINE\nSCENARIO" style:CtlButtonTinted color:CTL_RED frame:CGRectMake(224, 8, 104, 48) target:nil action:NULL];
    _endBtn.onTap = ^{ [me endTapped]; };
    _endBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; _endBtn.maxLines = 2; _endBtn.minFont = 12; _endBtn.accessibilityIdentifier = @"bar.end"; [_bar addSubview:_endBtn];
    [_endBtn setTitleColor:CtlReadable(CTL_RED, CtlLight ? CtlWash(CTL_RED, 0.12) : CtlOver(CTL_RED, 0.18, CTL_WARN_BAR), 4.6) forState:UIControlStateNormal];      // anche sul piè ambra delle modifiche in attesa
    for (NSNumber *x in @[@(338), @(942)]) {        // filetti fra i gruppi
        UIView *d = [[UIView alloc] initWithFrame:CGRectMake(x.doubleValue, 14, 1, 36)]; d.backgroundColor = CTL_LINE; d.userInteractionEnabled = NO; [_bar addSubview:d];
    }
    // due modi: «Subito» = parte subito e arriva al valore gradualmente; «Prepara» = le modifiche partono insieme con «Applica (N)»
    NSMutableArray *mb = [NSMutableArray array];
    NSArray *mt = @[@"Subito", @"Prepara"];
    for (NSUInteger i = 0; i < 2; i++) {
        CtlButton *b = [CtlButton buttonWithTitle:mt[i] style:CtlButtonQuiet color:nil frame:CGRectMake(348 + i * 98, 8, 92, 48) target:nil action:NULL];
        BOOL want = i == 1; b.onTap = ^{ [me modeChanged:want]; };
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(16)]; b.maxLines = 1; b.minFont = 16;
        b.accessibilityIdentifier = i == 0 ? @"bar.mode.now" : @"bar.mode.prep"; [_bar addSubview:b]; [mb addObject:b];
    }
    _modeBtns = mb;
    _durLabel = CtlLabel(CGRectZero, @"", 10, YES, CTL_INK2); _durLabel.hidden = YES; [_bar addSubview:_durLabel];     // (la durata la dice il suo tasto)
    // DURATA del passaggio in «Prepara»: un tasto solo («Durata / 30 s ›») che apre la scelta
    NSMutableArray *db = [NSMutableArray array];
    {
        CtlButton *b = [CtlButton buttonWithTitle:@"Durata\n30 s ›" style:CtlButtonQuiet color:nil frame:CGRectMake(546, 8, 80, 48) target:nil action:NULL];
        b.onTap = ^{ [me prepDurationMenu]; };
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; b.maxLines = 2; b.minFont = 13;
        b.accessibilityIdentifier = @"bar.dur"; [_bar addSubview:b]; [db addObject:b];
    }
    _durBtns = db;
    // spiegazione accanto ai modi: didascalia MAIUSCOLA + una riga (in Prepara con modifiche solo «IN ATTESA»: il riepilogo
    // intero è nella striscia tratteggiata del pannello centrale)
    _modeLabel = CtlLabel(CGRectMake(560, 11, 150, 13), @"", 10, YES, CTL_INK2); [_bar addSubview:_modeLabel];
    _pendLabel = CtlLabel(CGRectMake(560, 27, 150, 26), @"", 12, NO, CTL_INK2); _pendLabel.numberOfLines = 2; [_bar addSubview:_pendLabel];
    _phaseLine = CtlLabel(CGRectZero, @"", 11, YES, CTL_GREEN); _phaseLine.hidden = YES; [_bar addSubview:_phaseLine];
    // ☰ tondo: apre il menu del monitor (Layout, Allarmi/audio/movimenti, Trend, Sala, Scollega); lo stato del collegamento è
    // in alto a sinistra nella barra di stato (decisione dell'utente 05/12)
    _monBtn = [CtlButton buttonWithTitle:@"" style:CtlButtonQuiet color:nil frame:CGRectMake(BW - 8 - 48, 8, 48, 48) target:nil action:NULL];
    _monBtn.onTap = ^{ [me monitorMenu]; };
    _monBtn.layer.cornerRadius = 24; _monBtn.accessibilityIdentifier = @"bar.monitor"; _monBtn.accessibilityLabel = @"Menu del monitor";
    {
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(14, 15, 20, 18)]; iv.userInteractionEnabled = NO;
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(20, 18), NO, 0);
        [CTL_INK setFill]; for (int i = 0; i < 3; i++) [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(1, 2 + i * 6.5, 18, 2.4) cornerRadius:1.2] fill];
        iv.image = UIGraphicsGetImageFromCurrentImageContext(); UIGraphicsEndImageContext();
        [_monBtn addSubview:iv];
    }
    [_bar addSubview:_monBtn];
    _salaBtn = [CtlButton buttonWithTitle:@"Sala ›" style:CtlButtonQuiet color:nil frame:CGRectZero target:nil action:NULL];      // non a schermo: «Sala» è nel menu ☰
    _salaBtn.onTap = ^{ [me openSala]; }; _salaBtn.accessibilityIdentifier = @"act.sala";
    _layoutBtn = [CtlButton buttonWithTitle:@"Layout ›" style:CtlButtonQuiet color:nil frame:CGRectZero target:nil action:NULL];  // non a schermo: «Layout» è nel menu ☰
    _layoutBtn.onTap = ^{ [me layoutMenu]; }; _layoutBtn.accessibilityIdentifier = @"act.layout";
    // «Scarta (N)» a due tocchi, lontano da «Applica»; dopo lo scarto per 5 s diventa «Ripristina»
    _cancelBtn = [CtlButton buttonWithTitle:@"Scarta" style:CtlButtonQuiet color:nil frame:CGRectMake(718, 8, 80, 48) target:nil action:NULL];
    _cancelBtn.onTap = ^{ [me cancelTapped]; };
    _cancelBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; _cancelBtn.maxLines = 2; _cancelBtn.minFont = 13; _cancelBtn.accessibilityIdentifier = @"bar.cancel"; [_bar addSubview:_cancelBtn];
    // il grande tasto giallo: compare appena c'è qualcosa in attesa, con il numero delle modifiche
    _applyBtn = [CtlButton buttonWithTitle:@"Applica" style:CtlButtonFilled color:CTL_YELLOW frame:CGRectMake(806, 8, 128, 48) target:nil action:NULL];
    _applyBtn.onTap = ^{ [me applyPending]; };
    _applyBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(17)]; [_applyBtn setTitleColor:CTL_ON_WARN forState:UIControlStateNormal];
    _applyBtn.accessibilityIdentifier = @"bar.apply"; _applyBtn.maxLines = 1; _applyBtn.minFont = 17; [_bar addSubview:_applyBtn];
    // un altro controller sta comandando: al posto della barra di regia, con «Prendi il comando» (due tocchi)
    _busyBar = CtlCard(CGRectMake(8, VCBARY, BW, VCBARH)); _busyBar.backgroundColor = CTL_OBS_BG; _busyBar.hidden = YES;
    _busyBar.layer.borderWidth = 1; _busyBar.layer.borderColor = [CTL_AMBER colorWithAlphaComponent:0.6].CGColor;
    _busyText = CtlLabel(CGRectMake(18, 0, BW - 260, VCBARH), @"", 15, YES, CTL_OBS_INK); _busyText.numberOfLines = 2;
    _busyText.adjustsFontSizeToFitWidth = YES; _busyText.minimumScaleFactor = 0.8; [_busyBar addSubview:_busyText];
    CtlButton *take = [CtlButton buttonWithTitle:@"Prendi il comando" style:CtlButtonFilled color:CTL_ORANGE frame:CGRectMake(BW - 220, 8, 204, 48) target:nil action:NULL];
    take.onTap = ^{ [me takeControl]; };
    take.accessibilityIdentifier = @"busy.take"; take.maxLines = 1; [_busyBar addSubview:take]; _takeBtn = take;
    [self.view addSubview:_busyBar];
    // caduta del collegamento: la regia resta a schermo velata; in alto la fascia «Ricollegamento a … 8 s» o «NON ARRIVATI»
    _staleCover = [[UIView alloc] initWithFrame:CGRectMake(0, 0, CTL_W, VCBARY - 4)]; _staleCover.backgroundColor = CTL_SCRIM(0.38);
    _staleCover.userInteractionEnabled = NO; _staleCover.hidden = YES; [self.view addSubview:_staleCover];
    _linkBar = CtlCard(CGRectMake(8, VCTILEY, BW, VCTILEH)); _linkBar.hidden = YES; _linkBar.layer.borderWidth = 1.5;
    _linkText = CtlLabel(CGRectMake(18, 0, BW - 290, VCTILEH), @"", 15, YES, CTL_INK); _linkText.numberOfLines = 3;
    _linkText.adjustsFontSizeToFitWidth = YES; _linkText.minimumScaleFactor = 0.75; [_linkBar addSubview:_linkText];
    _linkBtn = [CtlButton buttonWithTitle:@"Scegli un altro monitor" style:CtlButtonQuiet color:nil frame:CGRectMake(BW - 260, 24, 244, 44) target:nil action:NULL];
    _linkBtn.onTap = ^{ [me linkAction]; };
    _linkBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; _linkBtn.maxLines = 1; _linkBtn.accessibilityIdentifier = @"link.action"; [_linkBar addSubview:_linkBtn];
    [self.view addSubview:_linkBar];
    // due facilitatori: etichetta del ruolo quando comanda un altro (in alto a destra del pannello centrale)
    _roleTag = CtlLabel(CGRectMake(VCCX + VCCW - 20 - 48 - 8 - 250, 118, 250, 24), @"", 12, YES, CTL_ON_FILL);
    _roleTag.backgroundColor = CTL_AMBER; if (CtlLight) { _roleTag.backgroundColor = CtlWash(CTL_AMBER, 0.14); _roleTag.textColor = CTL_WARN_INK; _roleTag.layer.borderWidth = 0.5; _roleTag.layer.borderColor = [CTL_AMBER colorWithAlphaComponent:0.45].CGColor; }      // chiaro: badge tenue
    _roleTag.textAlignment = NSTextAlignmentCenter; _roleTag.layer.cornerRadius = 6; _roleTag.clipsToBounds = YES;
    _roleTag.adjustsFontSizeToFitWidth = YES; _roleTag.minimumScaleFactor = 0.7; _roleTag.hidden = YES; _roleTag.userInteractionEnabled = NO;
    _roleTag.accessibilityIdentifier = @"obs.role"; [self.view addSubview:_roleTag];
    [self.view bringSubviewToFront:_busyBar];
}

// Schermata di avvio (stesso stile del Monitor): la barra segue il caricamento vero e l'ultima fase aspetta
// il monitor già abbinato; se non risponde entro qualche secondo si passa alla scelta del monitor.
- (void)showSplash:(BOOL)staticOnly {
    [[self.view viewWithTag:7777] removeFromSuperview];
    CtlSplashView *sp = [[CtlSplashView alloc] initWithFrame:self.view.bounds version:CtlVersionShown()];
    sp.tag = 7777; [self.view addSubview:sp];
    if (staticOnly) { [sp makeStatic]; return; }
    CtlViewController *me = self; CtlModel *m = _m;
    __weak CtlViewController *wme = self;
    sp.readyToHide = ^BOOL {          // 05/12: niente pannelli che compaiono durante la dissolvenza
        CtlViewController *s = wme; if (!s) return YES;
        if (s->_m.stage != CtlStageReady) return YES;            // scelta del monitor / PIN: si mostra subito quella schermata
        if (!s->_m.state) return NO;                              // aspetta il primo stato del paziente
        [s refresh]; return YES;                                  // applicato (anche il cambio regia DAE) prima di dissolvere
    };
    BOOL paired = [[NSUserDefaults standardUserDefaults] stringForKey:@"sf_monitor"].length > 0;
    [sp runStages:@[
        @[@"Pannelli di regolazione", ^{ for (NSString *t in @[@"bp", @"spo2", @"resp", @"exam", @"defib", @"monitor", @"hr"]) { me->_sel = t; [me buildEditor]; } }],
        @[@"Stati e scenari", ^{ me->_leftSig = nil; [me refreshLeft]; }],
        @[@"Collegamento diretto", ^{ [m start]; }],
        @[paired ? @"Cerco il monitor abbinato" : @"Cerco i monitor vicini", [NSNull null],
          ^BOOL { return paired ? m.stage == CtlStageReady || m.stage == CtlStageNeedPin : m.link.monitors.count > 0; }, @(paired ? 7.0 : 3.0)],
    ] minStage:1.1 completion:nil];
}

#pragma mark - Messaggi

- (void)flash:(NSString *)t { [self flash:t sec:3]; }      // 05/12: gli avvisi spariscono da soli dopo 3 s
- (void)flash:(NSString *)t sec:(double)sec {
    // un comando appena bloccato (sola osservazione) non deve sembrare eseguito
    if (CACurrentMediaTime() - _obsBlockedAt < 0.5 && ![t hasPrefix:@"Comanda "]) return;
    // i messaggi che non sono una conferma (avvisi, istruzioni) sono «i» azzurri, non ✓ verdi
    BOOL info = NO;
    for (NSString *p in @[@"Comanda ", @"Tocca ", @"Il timer", @"Prima ", @"Azzeramento in sospeso", @"Bracciale sullo", @"Troppo tardi", @"Scarica n.", @"Monitor non", @"Scarico", @"Regia "])
        if ([t hasPrefix:p]) info = YES;
    _flashKind = info ? @"info" : @"ok";
    sec = MIN(sec, 6);          // 05/12: nessun avviso resta più di 6 s (di norma 3 s); gli errori del monitor restano 8 s
    _flash = [t copy]; _flashUntil = CACurrentMediaTime() + sec; [self refreshMsg];
    // sparisce da solo allo scadere anche se nel frattempo non arriva nessuno stato dal monitor
    __weak CtlViewController *ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((sec + 0.05) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [ws refreshMsg]; });
}
- (void)flashInfo:(NSString *)t sec:(double)sec { [self flash:t sec:sec]; _flashKind = @"info"; [self refreshMsg]; }

- (void)refreshMsg {
    NSString *lm = _m.lastMessage;
    if ([lm containsString:@"unknown command"] && [lm containsString:@"set_device_power"])
        lm = @"Questo monitor non si accende a distanza (versione vecchia): aggiorna similFranz Monitor, oppure accendilo dal suo tasto.";
    else if ([lm containsString:@"battery depleted"]) lm = @"Batteria simulata esaurita: il dispositivo non si accende. Tocca «Batteria sostituita» nei malfunzionamenti.";
    else if ([lm containsString:@"(simulated fault)"]) lm = @"Non eseguito per un malfunzionamento simulato attivo (vedi «Malfunzionamenti del dispositivo»)";
    else if ([lm containsString:@"nothing to undo"]) lm = @"Troppo tardi: i 5 s per annullare l'avanzamento automatico sono passati.";
    else if ([lm containsString:@"unknown command"]) {
        NSString *c = @"";
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"unknown command '([a-z_0-9]+)'" options:0 error:NULL];
        NSTextCheckingResult *r = [re firstMatchInString:lm options:0 range:NSMakeRange(0, lm.length)];
        if (r) c = [lm substringWithRange:[r rangeAtIndex:1]];
        lm = [c isEqualToString:@"end_scenario"] ? @"Il monitor non ha ancora la schermata «Scenario terminato» (versione vecchia): simulazione messa in pausa."
             : VCF(@"Questo monitor non conosce ancora «%@» (versione vecchia): aggiorna similFranz Monitor.", NewFeatureName(c));
    }
    // striscia a tre stati: ✕ rosso (non eseguito), ✓ verde (eseguito dal monitor), i azzurro (avviso); con modifiche
    // preparate e nessun messaggio, l'elenco IN ATTESA in un riquadro tratteggiato giallo. Un errore vecchio (8 s) non copre altro.
    NSString *kind = @"";
    NSInteger pc = [self pendingCount];
    if (lm.length && CACurrentMediaTime() - _m.lastMessageAt < 8) {
        _msg.text = lm; _msg.textColor = CTL_RED; kind = @"err";
        if (!_errTick) {        // sparisce da solo allo scadere degli 8 s
            _errTick = YES; __weak CtlViewController *ws = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((8.05 - (CACurrentMediaTime() - _m.lastMessageAt)) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                CtlViewController *me = ws; if (me) { me->_errTick = NO; [me refreshMsg]; } });
        }
    }
    else if (_flash && CACurrentMediaTime() < _flashUntil) { _msg.text = _flash; _msg.textColor = [_flashKind isEqualToString:@"info"] ? CTL_INFO_MSG : CTL_GREEN; kind = _flashKind; }
    else if (pc > 0) {
        _msg.text = VCF(@"IN ATTESA (%ld): %@ — partono insieme con «Applica» in %@", (long)pc, [self pendingSummary], VCDur(_prepSec));
        _msg.textColor = CTL_WARN_INK3; kind = @"pend";
    }
    else _msg.text = @"";
    if (_msgBox) {
        _msgBox.hidden = kind.length == 0;
        UIColor *c = [kind isEqualToString:@"err"] ? CTL_RED : ([kind isEqualToString:@"ok"] ? CTL_GREEN : ([kind isEqualToString:@"pend"] ? CTL_YELLOW : CTL_TINT));
        BOOL pend = [kind isEqualToString:@"pend"];
        // 05/12: fondo pieno (prima trasparente al 13 %: si vedeva sotto quello che c'era, es. la riga della FV)
        CGFloat cr = 0, cg = 0, cb = 0, ca = 0; [c getRed:&cr green:&cg blue:&cb alpha:&ca];
        CGFloat k0[4] = {0, 0, 0, 1}; [CTL_CARD getRed:&k0[0] green:&k0[1] blue:&k0[2] alpha:&k0[3]]; CGFloat mk = CTL_T(0.13, 0.08);      // carta tinta del colore del messaggio
        _msgBox.backgroundColor = pend ? CTL_WARN_MSG : CtlRGB(k0[0] + (cr - k0[0]) * mk, k0[1] + (cg - k0[1]) * mk, k0[2] + (cb - k0[2]) * mk);
        _msgBox.layer.borderColor = (pend ? [UIColor clearColor] : [c colorWithAlphaComponent:0.55]).CGColor;
        _msgDash.hidden = !pend;
        _msgIcon.text = [kind isEqualToString:@"err"] ? @"✕" : ([kind isEqualToString:@"ok"] ? @"✓" : ([kind isEqualToString:@"info"] ? @"i" : @""));
        _msgIcon.textColor = c;
        CGFloat mx = pend ? 14 : 40;
        if (fabs(_msg.frame.origin.x - mx) > 0.5) _msg.frame = CGRectMake(mx, 0, _msgBox.bounds.size.width - mx - 12, _msgBox.bounds.size.height);
        [_center bringSubviewToFront:_msgBox];
    }
    if (_cprPanel.isOpen) [_cprPanel setMsg:_msg.text color:_msg.textColor];        // la regia sotto è coperta
    if (_fxPanel.isOpen && _msg.text.length) [_fxPanel setMsg:_msg.text color:_msg.textColor];
}

- (NSNumber *)valueFor:(NSString *)key { return CtlNum(_m.state[key]); }
// base di − / +, cursori e pressione = valore di ARRIVO (modifica in attesa, poi bersaglio della transizione, poi valore attuale)
- (NSNumber *)targetFor:(NSString *)key {
    if (_pending[key]) return _pending[key];
    NSNumber *to = CtlNum(CtlDict(CtlDict(_m.state[@"transitions"])[key])[@"to"]);
    return to ?: [self valueFor:key];
}
- (NSNumber *)monitorOn { id v = _m.state[@"monitor_on"]; return [v isKindOfClass:[NSNumber class]] ? v : nil; }

// tacche del segnale: Multipeer non dà la potenza del segnale; si usano lo stato del collegamento e il tempo di risposta delle letture
- (NSInteger)signalBars {
    if (_m.stage != CtlStageReady) return 0;
    double r = _m.pollRtt;
    if (r <= 0) return 3;
    return r < 0.3 ? 4 : (r < 0.7 ? 3 : (r < 1.5 ? 2 : 1));
}

// Aggiornamento disponibile sul monitor: lo si propone una volta per versione
- (void)offerUpdate {
    NSString *v = _m.updateVersion;
    if (!v || [v isEqualToString:_updAsked] || self.presentedViewController || [CtlSheet current]) return;
    _updAsked = [v copy];
    CtlSheet *a = [CtlSheet confirm:VCF(@"Aggiornamento %@", v)
                            message:VCF(@"Il monitor ha la versione %@ di similFranz Controller. L'installazione richiede meno di un minuto: l'app si chiude e si riapre da sola.", v)];
    CtlViewController *me = self; CtlModel *m = _m;
    a.cancelTitle = @"Più tardi";
    [a addTitle:@"Installa ora" style:CtlSheetNormal handler:^{
        [me flash:@"Scarico l'aggiornamento dal monitor…"];
        [m installUpdate:^(NSString *err) { [me flash:err ? [@"Aggiornamento non riuscito: " stringByAppendingString:err] : @"Installazione in corso: l'app si riapre da sola"]; }];
    }];
    [a present];
}

#pragma mark - Aggiornamento

// misura del lavoro di refresh (verifica da Mac: typetest)
static NSInteger gRefN; static double gRefSum, gRefMax;
- (BOOL)typingOverlay {      // si scrive nel responso del 12D (o nell'avviso con il testo della risposta): la regia sotto è coperta
    if ([_tx12Rep noteField].isFirstResponder) return YES;
    UIViewController *p = self.presentedViewController;
    return [p isKindOfClass:[UIAlertController class]] && ((UIAlertController *)p).textFields.count > 0;
}
- (void)refresh {
    if (_retired) return;      // regia sostituita da un cambio di tema
    // 05/12: mentre si scrive l'indicazione della centrale la regia coperta si aggiorna al massimo ogni 2 s (prima a ogni stato,
    // 2-4 volte al secondo): le battute non aspettano il ridisegno di tutto il pannello. Alla chiusura torna subito normale.
    static double lastFull; static BOOL deferred;
    double now = CACurrentMediaTime();
    if (!CtlTypeOld && [self typingOverlay] && now - lastFull < 2.0) {
        if (!deferred) { deferred = YES; __weak CtlViewController *ws = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((2.05 - (now - lastFull)) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ deferred = NO; [ws refresh]; }); }
        return;
    }
    lastFull = now;
    double t0 = CACurrentMediaTime();
    [self refreshNow];
    double d = CACurrentMediaTime() - t0; gRefN++; gRefSum += d; gRefMax = MAX(gRefMax, d);
}
- (void)refreshNow {
    if (_retired) return;
    if (_m.updateVersion && _m.updateProgress < 0) [self offerUpdate];
    if (_m.updateProgress >= 0 && (NSInteger)(_m.updateProgress * 10) != _updPct) { _updPct = (NSInteger)(_m.updateProgress * 10); [self flash:VCF(@"Scarico l'aggiornamento dal monitor: %ld%%", (long)lround(_m.updateProgress * 100))]; }
    if (!self.isViewLoaded) return;
    _lastRefreshAt = CACurrentMediaTime();
    NSDictionary *st0 = _m.state;
    // a ogni scarica erogata dal monitor (defibrillazione o cardioversione) il «cia-clack»; niente per il pacing
    {
        NSNumber *n = CtlNum(CtlDict(st0[@"defib"])[@"shock_count"]);
        if (n) {
            BOOL on = ![[NSUserDefaults standardUserDefaults] objectForKey:@"sf_shock_sound"] || [[NSUserDefaults standardUserDefaults] boolForKey:@"sf_shock_sound"];
            if (_lastShockSeen >= 0 && n.integerValue > _lastShockSeen && on) [CtlSound shock];
            _lastShockSeen = n.integerValue;
        }
    }
    // durante un ricollegamento breve la regia resta; la schermata di scelta solo dopo
    BOOL ready = _m.stage == CtlStageReady || (_m.reconnecting && st0 != nil) || _forceRegia;
    _pairing.hidden = ready;
    // il piano di debriefing resta vivo anche senza monitor; dopo una chiusura dell'app con l'istantanea di fine ancora aperta
    // (né salvata né scartata) il piano si riapre da solo
    if (_debrief.presentingViewController) [_debrief reload];
    if (_m.endSnap && !_endReopenTried && !self.presentedViewController && self.view.window && ![self.view viewWithTag:7777] && CACurrentMediaTime() - _loadedAt > 1.5) { _endReopenTried = YES; [self openDebrief:YES]; }
    if (!ready) { [_pairing refresh]; [self.view bringSubviewToFront:_pairing]; UIView *sp = [self.view viewWithTag:7777]; if (sp) [self.view bringSubviewToFront:sp]; return; }
    NSDictionary *st = st0 ?: @{};
    {   // note delle rampe 4 volte al secondo, ma il timer gira solo mentre c'è una transizione (niente risvegli a vuoto)
        BOOL ramp = CtlDict(st[@"transitions"]).count > 0;
        if (ramp && !_rampTimer) _rampTimer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(refreshRampNotes) userInfo:nil repeats:YES];
        else if (!ramp && _rampTimer) { [_rampTimer invalidate]; _rampTimer = nil; }
    }
    NSDictionary *sens = CtlDict(st[@"sensors"]) ?: @{};
    [self applyDaeMode:VCIsDaeLayout(st[@"layout"], st)];

    // --- tessere: valore vero + che cosa vede il discente ---
    BOOL pulse = CtlTrue(st[@"pulse_present"]);
    NSString *rhy = CtlStr(st[@"rhythm"]);
    BOOL ecgOn = CtlTrue(sens[@"ecg"]) || CtlTrue(sens[@"pads"]);
    // in arresto il numero grande è la sigla del ritmo in rosso; la FC impostata resta leggibile come «al ROSC: 82»
    if (!pulse && st[@"pulse_present"]) {
        _tileValue[@"hr"].text = @{@"vf": @"FV", @"vt": @"TV", @"asystole": @"Asy", @"pea": @"PEA"}[rhy ?: @""] ?: @"—";
        _tileValue[@"hr"].textColor = CTL_RED;
        _tileSub[@"hr"].text = [@"SENZA POLSO · al ROSC: " stringByAppendingString:VCNum(st[@"heart_rate_bpm"], 0)];
    } else {
        _tileValue[@"hr"].text = VCNum(st[@"heart_rate_bpm"], 0);
        _tileValue[@"hr"].textColor = CTL_HR;
        _tileSub[@"hr"].text = [@"con polso · " stringByAppendingString:ecgOn ? [@"monitor " stringByAppendingString:VCNum(st[@"displayed_heart_rate_bpm"], 0)] : @"senza ECG"];
    }
    _tileRhythm.text = CtlRhythmName(rhy);
    {   // morfologia attiva sotto il ritmo; nei blocchi AV la FC è dei ventricoli, accanto gli atri
        CtlMorph *em = CtlEcgOf(st); BOOL on = !em.isNormal; CGFloat tw = _tiles[@"hr"].bounds.size.width;
        _tileEcg.hidden = !on;
        if (on) { NSString *t = CtlEcgShort(em, NO); if (![_tileEcg.text isEqualToString:t]) _tileEcg.text = t; }
        CGRect f = on ? CGRectMake(76, 22, tw - 84, 24) : CGRectMake(76, 24, tw - 84, 40);
        if (!CGRectEqualToRect(_tileRhythm.frame, f)) { _tileRhythm.frame = f; _tileRhythm.numberOfLines = on ? 1 : 2; }
        NSNumber *atr = CtlNum(st[@"atrial_rate_bpm"]);
        if (pulse && CtlTrue(st[@"av_block_active"]) && ![em.av isEqual:@"first"] && atr)
            _tileSub[@"hr"].text = VCF(@"con polso · atri %@ · %@", VCNum(atr, 0), ecgOn ? [@"monitor " stringByAppendingString:VCNum(st[@"displayed_heart_rate_bpm"], 0)] : @"senza ECG");
        // i partecipanti hanno aperto la carta a 12 derivazioni (la voce nel registro la scrive il monitor)
        NSDictionary *l12 = CtlDict(st[@"ecg12_last"]); long long seq = [CtlNum(l12[@"seq"]) longLongValue];
        if (_ecg12Seen && seq > _ecg12Seen.longLongValue) {
            NSString *fc = [l12[@"electrodes"] isEqual:@NO] ? @" (senza elettrodi: carta vuota)" : (CtlNum(l12[@"heart_rate_bpm"]) ? [@" · FC " stringByAppendingString:VCNum(l12[@"heart_rate_bpm"], 0)] : @"");
            NSString *ref = [[[CtlStr(l12[@"interpretation"]) ?: @"" componentsSeparatedByString:@";"].firstObject ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] copy];
            [self flashInfo:VCF(@"I partecipanti hanno acquisito il 12 derivazioni%@%@", fc, ref.length ? [@" · referto: " stringByAppendingString:ref] : @"") sec:8];
        }
        if (st0) _ecg12Seen = @(seq);
    }
    _tileRhythm.textColor = pulse ? CTL_INK : CTL_WARN_RED;
    _tileSub[@"hr"].textColor = pulse ? CTL_INK2 : CtlReadable(CTL_RED, CTL_CARD2, 4.6);
    _tileValue[@"bp"].text = VCF(@"%@/%@", VCNum(st[@"systolic_mmhg"], 0), VCNum(st[@"diastolic_mmhg"], 0));
    NSMutableArray *bp = [NSMutableArray array];
    if (CtlTrue(sens[@"art"])) [bp addObject:VCF(@"ART %@/%@", VCNum(st[@"art_displayed_systolic_mmhg"], 0), VCNum(st[@"art_displayed_diastolic_mmhg"], 0))];
    if (CtlNum(st[@"nibp_last_systolic_mmhg"])) [bp addObject:VCF(@"NIBP %@/%@", VCNum(st[@"nibp_last_systolic_mmhg"], 0), VCNum(st[@"nibp_last_diastolic_mmhg"], 0))];
    _tileSub[@"bp"].text = bp.count ? [@"monitor: " stringByAppendingString:[bp componentsJoinedByString:@" · "]] : @"monitor: --";
    _tileValue[@"spo2"].text = VCNum(st[@"spo2_percent"], 0);
    _tileSub[@"spo2"].text = [@"monitor: " stringByAppendingString:VCNum(st[@"spo2_displayed"], 0)];
    _tileValue[@"resp"].text = VCF(@"%@ · %@", VCNum(st[@"respiratory_rate_rpm"], 0), VCNum(st[@"etco2_mmhg"], 0));
    _tileSub[@"resp"].text = !CtlTrue(sens[@"etco2"]) ? @"monitor: senza CO₂"
        : (CtlTrue(st[@"ventilation_manual"]) ? VCF(@"a mano: FR %@ · EtCO₂ %@", VCNum(st[@"respiratory_rate_measured"], 0), VCNum(st[@"etco2_displayed"], 0))
                                             : [@"monitor: EtCO₂ " stringByAppendingString:VCNum(st[@"etco2_displayed"], 0)]);
    _tileValue[@"exam"].text = VCF(@"%@° · %@ s", VCNum(st[@"temperature_c"], 1), VCNum(st[@"crt_s"], 1));
    _tileSub[@"exam"].text = CtlTrue(sens[@"temp"]) ? @"monitor: temperatura visibile" : @"monitor: temp senza sonda";
    {   // farmaci (05/12): quanti in corso (numero grande) e l'effetto totale se è corto (il dettaglio è nel pannello)
        NSInteger nd = [CtlDrugsPanel activeCount:st];
        _tileValue[@"drugs"].text = VCF(@"%ld", (long)nd);
        _tileValue[@"drugs"].textColor = nd ? CTL_INK : CTL_INK3;
        NSString *ef = [CtlDrugsPanel effectText:CtlDict(CtlDict(st[@"drugs"])[@"effect"])];
        NSUInteger np = ef ? [ef componentsSeparatedByString:@" · "].count : 0;
        _tileSub[@"drugs"].text = !nd ? @"nessuno" : (np > 1 ? VCF(@"su %lu valori", (unsigned long)np) : (ef ?: @"effetto in arrivo"));
    }
    {   // terapia elettrica: che cosa stanno facendo i partecipanti
        NSDictionary *df = CtlDict(st[@"defib"]) ?: @{};
        NSString *md = CtlStr(df[@"mode"]) ?: @"off";
        NSString *ch = @{@"charging": @" · in carica", @"ready": @" · CARICO"}[CtlStr(df[@"charge"]) ?: @""] ?: @"";
        _tileValue[@"defib"].text = [md isEqualToString:@"off"] ? @"Non attiva" : ([md isEqualToString:@"aed"] ? @"DAE" : ([md isEqualToString:@"pacer"] ? @"Pacer" : VCF(@"Manuale %@ J", VCDesc(df[@"energy_j"]))));
        BOOL op = CtlTrue(df[@"outcome_pending"]);
        NSString *shocks = VCDesc(df[@"shock_count"] ?: @0);
        _tileSub[@"defib"].text = op ? @"ATTENDE LA TUA DECISIONE"
            : ([[self monitorOn] isEqual:@NO] ? VCF(@"dispositivo spento · %@ scariche", shocks) : VCF(@"%@ scariche%@", shocks, ch));
        _tileSub[@"defib"].textColor = op ? CTL_YELLOW : CTL_INK2;
        // durante l'arresto la tessera dice la qualità della RCP: «CCF 78 % · pre 6 s», colorata secondo ERC
        NSDictionary *cm = CtlDict(st[@"cpr_metrics"]); NSNumber *ccf = CtlNum(cm[@"ccf_percent"]);
        if (!op && !pulse && ccf) {
            NSNumber *pre = CtlNum(cm[@"last_pre_shock_s"]);
            _tileSub[@"defib"].text = VCF(@"%@ scariche · CCF %ld %%%@", shocks, lround(ccf.doubleValue), pre ? VCF(@" · pre %ld s", lround(pre.doubleValue)) : @"");
            _tileSub[@"defib"].textColor = VCWorst(VCCcfColor(ccf.doubleValue), pre ? VCPauseColor(pre.doubleValue) : CTL_GREEN);
        }
    }
    [self refreshTileStates:st pulse:pulse];

    [self refreshEditor];
    [self refreshLeft];

    // --- sonde (non si corregge l'interruttore appena toccato: il monitor risponde dopo un attimo) ---
    double now = CACurrentMediaTime();
    for (NSString *k in [_sw.allKeys copy]) {
        UISwitch *s = _sw[k];
        if (!s.window) { if ([k hasPrefix:@"spo2."] || [k hasPrefix:@"exam."]) [_sw removeObjectForKey:k]; continue; }
        if (now - _swTouched[k].doubleValue < 1.5) continue;
        BOOL on = [k isEqualToString:@"spo2.lowperf"] ? CtlTrue(st[@"spo2_low_perfusion_flag"])
                : ([k isEqualToString:@"spo2.nosignal"] ? !CtlTrue(st[@"spo2_signal_valid"]) : CtlTrue(sens[k]));
        if (s.isOn != on) [s setOn:on animated:YES];
    }
    for (NSString *k in _sensorTile) {
        CtlSensorTile *t = _sensorTile[k];
        if (now - _swTouched[k].doubleValue >= 1.5) [t show:CtlTrue(sens[k])];
        [t setArmed:now < _sensorArmed[k].doubleValue];
    }
    NSDictionary *sites = CtlDict(st[@"sensor_sites"]) ?: @{};
    for (NSString *k in _siteBtn) {
        CtlButton *sb = _siteBtn[k]; BOOL on = _sensorTile[k] ? _sensorTile[k].isOn : CtlTrue(sens[k]);
        if (sb.hidden == on) sb.hidden = !on;
        NSString *site = CtlStr(sites[k]) ?: @{@"spo2": @"finger_l2", @"nibp": @"upper_arm_r", @"art": @"radial_l"}[k] ?: @"";
        NSString *t = [site containsString:@"_r"] ? @"dx" : @"sx";
        if (![[sb titleForState:UIControlStateNormal] isEqualToString:t]) [sb setTitle:t forState:UIControlStateNormal];
    }
    BOOL cpr = CtlTrue(st[@"cpr_active"]);
    // «in corso» = verde pieno con ● (il tocco apre «Come vedi l'RCP?», non la ferma)
    [_cprBtn setStyle:cpr ? CtlButtonChosen : CtlButtonQuiet color:CTL_GREEN];
    NSString *ct = cpr ? @"● RCP IN CORSO" : @"Avvia la RCP";
    if (![[_cprBtn titleForState:UIControlStateNormal] isEqualToString:ct]) [_cprBtn setTitle:ct forState:UIControlStateNormal];
    if (_cprPanel.isOpen) [_cprPanel refresh];
    if (_fxPanel.isOpen) [_fxPanel refresh];
    NSInteger mute = [st[@"alarms_muted_remaining_s"] integerValue];
    // da silenziato il tasto dice lo STATO («SILENZIATI 17 s»); non silenziato dice l'azione
    [_muteBtn setStyle:mute > 0 ? CtlButtonChosen : CtlButtonQuiet color:CTL_AMBER];
    NSString *mt = mute > 0 ? VCF(@"SILENZIATI\n%ld s", (long)mute) : @"Silenzia";
    if (![[_muteBtn titleForState:UIControlStateNormal] isEqualToString:mt]) [_muteBtn setTitle:mt forState:UIControlStateNormal];
    if ((mute > 0) != _muteShown) { _muteShown = mute > 0; _muteBtn.maxLines = mute > 0 ? 2 : 1; [_muteBtn setIcon:mute > 0 ? nil : @"bell" above:YES]; }
    BOOL measuring = [st[@"nibp_status"] isEqual:@"measuring"];
    // ventilazioni: attive con l'RCP in corso o in apnea (il paziente non respira da solo)
    BOOL vm = CtlTrue(st[@"ventilation_manual"]); NSInteger br = [st[@"breaths_last_min"] integerValue];
    if (_ventBtn.enabled != vm) _ventBtn.enabled = vm;
    NSString *vt = !vm ? @"Ventila" : (br ? VCF(@"Ventila · %ld/min", (long)br) : @"Ventila");
    if (![[_ventBtn titleForState:UIControlStateNormal] isEqualToString:vt]) [_ventBtn setTitle:vt forState:UIControlStateNormal];
    [self refreshDevices:st];
    NSString *nt = measuring ? @"In misura" : @"NIBP";
    if (![[_nibpBtn titleForState:UIControlStateNormal] isEqualToString:nt]) [_nibpBtn setTitle:nt forState:UIControlStateNormal];
    _nibpBtn.enabled = !measuring;
    NSString *lt = VCF(@"Layout\n%@ ›", [self layoutName:st[@"layout"]]);
    if (![[_layoutBtn titleForState:UIControlStateNormal] isEqualToString:lt]) [_layoutBtn setTitle:lt forState:UIControlStateNormal];
    [self stylePower:_powerBtn];
    [self refreshDaeVoice:st];

    // --- regia ---
    [_m.storia noteScenario:_m.scenario];
    [self refreshBar:st];
    [self refreshRole];
    [self refreshNotice:st];
    [self refreshLink];
    [self refreshMsg];
}

// carta dei dispositivi
- (void)refreshDevices:(NSDictionary *)st {
    // collegamento (a sinistra nella barra di stato, decisione dell'utente 05/12): verde collegato, ambra ricollegamento,
    // rosso non collegato, grigio solo osservazione. Il tocco apre il menu del monitor.
    NSString *nm = [_m.monitorName stringByReplacingOccurrencesOfString:@"similFranz " withString:@""];
    BOOL linked = nm.length && _m.state && _m.link.state == SFLinkConnected;
    NSString *ntx; UIColor *nc;
    if (_m.reconnecting) { ntx = VCF(@"● %@ · ricollegamento…", nm ?: @"Monitor"); nc = CTL_AMBER; }
    else if (!linked) { ntx = nm.length ? VCF(@"● %@ · non collegato", nm) : @"● non collegato"; nc = CTL_RED; }
    else if (_observing) { ntx = VCF(@"● %@ · solo osservazione", nm); nc = CTL_INK3; }
    else { ntx = VCF(@"● %@", nm); nc = CTL_GREEN; }
    if ([ntx hasPrefix:@"● "]) ntx = [ntx substringFromIndex:2];
    if (![_statName.text isEqualToString:ntx]) _statName.text = ntx;
    _statName.textColor = nc; _statDot.backgroundColor = nc;
    UIDevice *dev = [UIDevice currentDevice];
    double lvl = dev.batteryLevel; BOOL chg = dev.batteryState == UIDeviceBatteryStateCharging || dev.batteryState == UIDeviceBatteryStateFull;
    NSString *bt = lvl < 0 ? @"—" : VCF(@"%ld%%", lround(lvl * 100));
    _battBolt.hidden = !chg;
    if (![_batt.text isEqualToString:bt]) _batt.text = bt;
    UIColor *bc = lvl >= 0 && lvl < 0.2 && !chg ? CTL_RED : (lvl >= 0 && lvl < 0.4 && !chg ? CTL_ORANGE : CTL_GREEN);
    _battFill.backgroundColor = bc; _batt.textColor = bc == CTL_GREEN || [bc isEqual:CTL_GREEN] ? CTL_INK : bc;
    _battFill.frame = CGRectMake(2, 2, 18 * MAX(0.08, lvl < 0 ? 1.0 : lvl), 8);
    // batteria del tablet monitor (la dice il monitor)
    NSDictionary *mtab = _m.monitorTablet; NSNumber *mbn = CtlNum(mtab[@"battery"]); BOOL mc = CtlTrue(mtab[@"charging"]);
    NSInteger mb = mbn.integerValue;
    NSString *mtx = mbn ? VCF(@"%ld%%", (long)mb) : @"—";
    _monBolt.hidden = !(mc && mbn);
    if (![_monBatt.text isEqualToString:mtx]) _monBatt.text = mtx;
    UIColor *mcol = !mbn ? CTL_INK3 : (mb < 20 && !mc ? CTL_RED : (mb < 40 && !mc ? CTL_ORANGE : CTL_GREEN));
    _monFill.backgroundColor = mbn ? mcol : CTL_HAIR(0.15);
    _monBatt.textColor = [mcol isEqual:CTL_GREEN] ? CTL_INK : mcol;
    _monFill.frame = CGRectMake(2, 2, 18 * MAX(0.08, mbn ? mb / 100.0 : 1.0), 8);
    // volume del TABLET monitor: dallo stato (cambia subito al comando), il campo "tablet" di riserva; «Muto» se è a zero il
    // volume del tablet o il volume generale dell'app monitor
    NSNumber *sv = CtlNum(st[@"tablet_volume_percent"]);
    NSNumber *mv = !mtab && !sv ? nil : (sv && sv.integerValue >= 0 ? sv : CtlNum(mtab[@"volume"]));
    NSNumber *appVol = CtlNum(st[@"volume_percent"]);
    BOOL muto = mv && (mv.integerValue == 0 || (appVol && appVol.integerValue == 0));
    NSString *vtx = !mv ? @"—" : (muto ? @"Muto" : VCF(@"%ld%%", (long)mv.integerValue));
    if (![_volText.text isEqualToString:vtx]) _volText.text = vtx;
    UIColor *vcol = !mv ? CTL_INK3 : (muto ? CTL_RED : (mv.integerValue < 30 ? CTL_ORANGE : CTL_GREEN));
    _volText.textColor = [vcol isEqual:CTL_GREEN] ? CTL_INK : vcol;
    // altoparlante barrato se muto, altrimenti con 0, 1 o 2 onde secondo il livello (ridisegnato solo quando cambia)
    NSString *vname = !mv ? @"speaker.0" : (muto ? @"speaker.slash" : (mv.integerValue < 34 ? @"speaker.0" : (mv.integerValue < 67 ? @"speaker.1" : @"speaker.2")));
    NSString *vkey = [vname stringByAppendingString:!mv ? @"?" : ([vcol isEqual:CTL_GREEN] ? @"n" : ([vcol isEqual:CTL_ORANGE] ? @"o" : @"r"))];
    if (![vkey isEqualToString:_volKey]) { _volKey = vkey; _volIcon.image = CtlIcon(vname, 20, !mv ? CTL_INK3 : ([vcol isEqual:CTL_GREEN] ? CTL_INK2 : vcol)); }
    // tacche del collegamento, rilette ogni 2 s
    if (CACurrentMediaTime() - _sigAt > 2) {
        _sigAt = CACurrentMediaTime();
        NSInteger n = _sigForced ? _sigForced.integerValue : [self signalBars];
        BOOL slow = _m.linkSlow && n >= 3;
        NSInteger key = n * 2 + (slow ? 1 : 0);
        if (key != _sigShown) {
            _sigShown = key;
            UIColor *on = n >= 3 && !slow ? CTL_GREEN : (n >= 2 ? CTL_ORANGE : CTL_RED);
            for (NSUInteger i = 0; i < _sigBars.count; i++) _sigBars[i].backgroundColor = (NSInteger)i < n ? on : CTL_HAIR(0.15);
            _sigText.text = n == 0 ? @"—" : (slow ? @"Lento" : (n >= 4 ? @"Ottimo" : (n == 3 ? @"Buono" : (n == 2 ? @"Limite" : @"Debole"))));
            _sigText.textColor = n == 0 ? CTL_INK3 : ([on isEqual:CTL_GREEN] ? CTL_INK : on);
        }
    }
}

// barra di regia: PRONTO / in corso / in pausa, Subito/Prepara, modifiche in attesa, fase dello scenario, monitor
- (void)refreshBar:(NSDictionary *)st {
    BOOL running = CtlTrue(st[@"simulation_running"]);
    BOOL scReady = [VCScenPhase(st) isEqualToString:@"ready"];
    _clock.text = VCClock([st[@"scenario_time_s"] integerValue]);
    _clock.textColor = scReady ? CTL_INK2 : (running ? CTL_INK : CTL_AMBER);
    BOOL resetWait = _m.resetPending != nil;
    NSString *pk = [(scReady ? @"ready" : (running ? @"run" : @"pause")) stringByAppendingString:resetWait ? @"|rp" : @""];
    if (![pk isEqualToString:_phaseKey] || !_pauseInit) {
        _pauseInit = YES; _phaseKey = pk;
        [_pauseBtn setTitle:scReady ? @"Avvia" : (running ? @"Pausa" : @"Riprendi") forState:UIControlStateNormal];
        // «Avvia» e «Riprendi» verdi pieni con testo scuro; la pausa la dice il timer ambra con «IN PAUSA»
        [_pauseBtn setStyle:scReady ? CtlButtonFilled : (running ? CtlButtonQuiet : CtlButtonFilled) color:CTL_GREEN];
        [_pauseBtn setIcon:running && !scReady ? @"pause" : @"play" above:NO];
        _clockSub.text = resetWait ? @"DA AZZERARE" : (scReady ? @"PRONTO" : (running ? @"TIMER · menu" : @"IN PAUSA · menu"));
        _clockSub.textColor = CtlReadable(resetWait ? CTL_AMBER : (scReady ? CTL_GREEN : (running ? CTL_TINT : CTL_AMBER)), CTL_CARD2, 4.6);
        // FINE SCENARIO spento resta leggibile e dice perché («dopo Avvia»)
        _endBtn.enabled = !scReady;
        [_endBtn setTitle:scReady ? @"FINE\ndopo Avvia" : @"FINE\nSCENARIO" forState:UIControlStateNormal];      // due righe: «FINE SCENARIO» su una non sta in 104
        _pauseBtn.alpha = resetWait ? 0.45 : 1;
    }
    NSInteger n = [self pendingCount];
    [self styleChoices];
    for (CtlButton *b in _durBtns) b.hidden = !_prepare;
    _durLabel.hidden = !_prepare;
    _applyBtn.hidden = n == 0;
    BOOL canRestore = n == 0 && _hasDiscarded && CACurrentMediaTime() < _discardedUntil;
    _cancelBtn.hidden = n == 0 && !canRestore;
    BOOL cArmed = n > 0 && CACurrentMediaTime() < _cancelArmed;
    NSString *cnt = canRestore ? VCF(@"Ripristina (%lu)", (unsigned long)(_discarded.count + (_discardedRhythm ? 1 : 0) + (_discardedMorph ? 1 : 0)))
                  : (cArmed ? @"Conferma\nscarta" : VCF(@"Scarta (%ld)", (long)n));
    if (![[_cancelBtn titleForState:UIControlStateNormal] isEqualToString:cnt]) [_cancelBtn setTitle:cnt forState:UIControlStateNormal];
    [_cancelBtn setStyle:cArmed ? CtlButtonFilled : (canRestore ? CtlButtonTinted : CtlButtonQuiet) color:cArmed ? CTL_ORANGE : CTL_TINT];
    _bar.backgroundColor = n ? CTL_WARN_BAR : CTL_CARD;
    _bar.layer.borderWidth = n ? 1.5 : 1; _bar.layer.borderColor = (n ? CTL_YELLOW_FILL : CTL_LINE).CGColor;
    CGFloat px = [self layoutBarGroup:n];
    NSDictionary *run = _m.scenario; BOOL scenOn = CtlTrue(run[@"active"]);
    NSString *nextName = CtlStr(run[@"next_name"]);
    NSString *nextText = nextName ? [@"Prossima fase: " stringByAppendingString:nextName] : @"Ultima fase dello scenario";
    NSString *cap, *txt;
    if (n) {
        cap = @"In attesa"; txt = @"";          // il riepilogo intero è nella striscia tratteggiata del pannello centrale
        NSString *at = VCF(@"Applica (%ld)", (long)n);
        if (![[_applyBtn titleForState:UIControlStateNormal] isEqualToString:at]) [_applyBtn setTitle:at forState:UIControlStateNormal];
    } else if (scenOn) {
        cap = VCF(@"Scenario · fase %ld di %@", (long)[run[@"phase"] integerValue] + 1, VCDesc(run[@"phases"]));
        txt = VCF(@"%@ › poi: %@", VCDesc(run[@"phase_name"]), nextName ?: @"fine");
    } else if (_lastState) { cap = @"Ultimo stato attivato"; txt = _lastState; }
    else if (_prepare) { cap = @"Prepara"; txt = @"cambia i parametri, poi «Applica»"; }
    else { cap = @"Applica le modifiche · subito"; txt = VCF(@"arrivano al valore in %ld s", (long)kSubitoSec); }
    (void)nextText;
    cap = [cap uppercaseString];
    if (![_modeLabel.text isEqualToString:cap]) _modeLabel.text = cap;
    if (![_pendLabel.text isEqualToString:txt]) _pendLabel.text = txt;
    _modeLabel.textColor = n ? CtlReadable(CTL_YELLOW, CTL_WARN_BAR, 4.6) : (scenOn ? CTL_GREEN : CTL_INK2);
    _pendLabel.textColor = scenOn ? CTL_INK : CTL_INK2;
    CGFloat right = (n || !_cancelBtn.hidden ? _cancelBtn.frame.origin.x : 942) - 12;
    CGFloat pw = MAX(0, right - px);
    _modeLabel.hidden = pw < 50; _pendLabel.hidden = pw < 80 || !txt.length;
    CGRect cf = CGRectMake(px, txt.length ? 11 : 25, pw, 13); if (!CGRectEqualToRect(_modeLabel.frame, cf)) _modeLabel.frame = cf;
    CGRect pf = CGRectMake(px, 26, pw, 28); if (!CGRectEqualToRect(_pendLabel.frame, pf)) _pendLabel.frame = pf;
}

// Subito/Prepara (con DURATA accanto in «Prepara») sta al centro della barra quando c'è posto; restituisce dove comincia la scritta
- (CGFloat)layoutBarGroup:(NSInteger)n {
    // posizioni fisse (PROGETTO § 4.6): i modi non cambiano larghezza; «Durata» compare in Prepara; «Scarta» e «Applica» a destra
    void (^put)(UIView *, CGRect) = ^(UIView *v, CGRect f) { if (!CGRectEqualToRect(v.frame, f)) v.frame = f; };
    for (NSUInteger i = 0; i < _modeBtns.count; i++) put(_modeBtns[i], CGRectMake(348 + i * 98, 8, 92, 48));
    for (CtlButton *b in _durBtns) put(b, CGRectMake(546, 8, 80, 48));
    put(_cancelBtn, CGRectMake(718, 8, 80, 48));
    put(_applyBtn, CGRectMake(806, 8, 128, 48));
    return _prepare ? 546 + 80 + 12 : 348 + 98 + 92 + 12;
}
- (void)prepDurationMenu {
    CtlSheet *a = [CtlSheet actions:@"Durata del passaggio" message:@"In «Prepara» le modifiche partono insieme con «Applica» e arrivano al valore in questo tempo."];
    a.idPrefix = @"dur";
    NSArray *dt = @[@"10 s", @"30 s", @"1 min", @"2 min"];
    CtlViewController *me = self;
    for (NSUInteger i = 0; i < dt.count; i++) {
        NSInteger sec = [VCPrepDurations()[i] integerValue];
        CtlSheetItem *it = [CtlSheetItem itemWithTitle:dt[i] handler:^(CtlButton *b) { me->_prepSec = sec; me->_choiceKey = nil; [me refresh]; }];
        it.ident = VCF(@"dur.%lu", (unsigned long)i); it.selected = sec == _prepSec; it.selectedText = @"● Scelta";
        [a addItem:it];
    }
    a.cancelTitle = @"Annulla";
    [a present];
}

// aspetto dei tasti di scelta: scelto = PIENO (Subito blu, Prepara e durata gialli), gli altri con il bordo colorato
- (void)styleChoices {
    NSInteger di = [VCPrepDurations() indexOfObject:@(_prepSec)];
    NSString *key = VCF(@"%d/%ld", _prepare, (long)di);
    if ([key isEqualToString:_choiceKey]) return;
    _choiceKey = key;
    UIColor *dark = CTL_ON_WARN;
    void (^paint)(CtlButton *, BOOL, UIColor *, BOOL) = ^(CtlButton *b, BOOL on, UIColor *c, BOOL darkInk) {
        [b setStyle:on ? CtlButtonChosen : CtlButtonQuiet color:c];
        [b setTitleColor:on ? (darkInk ? dark : CTL_ON_DARK) : CTL_INK forState:UIControlStateNormal];
        b.layer.borderWidth = CtlLight ? (on ? 1.5 : 0) : (on ? 0 : 1.5);
        b.layer.borderColor = [([c isEqual:CTL_YELLOW] ? CTL_YELLOW_FILL : c) colorWithAlphaComponent:0.8].CGColor;
    };
    paint(_modeBtns[0], !_prepare, CTL_TINT, NO);
    paint(_modeBtns[1], _prepare, CTL_YELLOW, YES);
    // durata: tasto di navigazione (apre la scelta) con il bordo giallo di «Prepara» e il valore scelto
    NSArray *dt = @[@"10 s", @"30 s", @"1 min", @"2 min"];
    CtlButton *db = _durBtns.firstObject;
    [db setTitle:VCF(@"Durata\n%@ ›", di != NSNotFound ? dt[di] : @"—") forState:UIControlStateNormal];
    paint(db, NO, CTL_YELLOW, YES);
}

// Un solo controller alla volta comanda; con un altro che comanda questo controller ANNOTA: i comandi non partono e il comando si
// prende solo con «Prendi il comando» (due tocchi). La regia resta dal vivo; la barra in basso diventa la fascia arancione.
- (void)refreshRole {
    NSDictionary *c = _m.controller ?: @{};
    BOOL other = CtlTrue(c[@"active"]) && !CtlTrue(c[@"mine"]);
    BOOL busy = other || _obsForce, mineNow = CtlTrue(c[@"mine"]);
    if (_obsForce && !other) _busyText.text = @"Comanda «Prova» (tablet, Wi-Fi): da qui osservi e annoti nel registro.";
    _busyBar.hidden = !busy; _bar.hidden = busy;
    _observing = busy; _obsWho = other ? VCF(@"«%@»", VCDesc(c[@"name"] ?: @"un altro controller")) : @"«Prova»";
    if (busy) [self.view bringSubviewToFront:_busyBar];
    [self placeOutcome];
    _roleTag.hidden = !busy;
    if (busy) {
        NSString *rt = VCF(@"ANNOTI · comanda %@", _obsWho);
        if (![_roleTag.text isEqualToString:rt]) {          // larga quanto il testo, accostata a «i»: il titolo del pannello resta intero
            _roleTag.text = rt;
            CGFloat w = MIN(250, ceil([rt sizeWithAttributes:@{NSFontAttributeName: _roleTag.font}].width) + 20);
            _roleTag.frame = CGRectMake(VCCX + VCCW - 20 - 48 - 8 - w, 118, w, 24);
        }
        [self.view bringSubviewToFront:_roleTag];
    }
    if (busy && _cprPanel.isOpen) { [self.view bringSubviewToFront:_cprPanel]; [self.view bringSubviewToFront:_busyBar]; }
    if (busy && _fxPanel.isOpen) { [self.view bringSubviewToFront:_fxPanel]; [self.view bringSubviewToFront:_busyBar]; }
    [self refreshLocks:busy];
    BOOL ta = CACurrentMediaTime() < _takeArmed;
    if (other) {
        NSString *who = VCF(@"«%@» (%@, %@)", VCDesc(c[@"name"] ?: @"un altro controller"), VCKindName(CtlStr(c[@"kind"])),
                            [c[@"transport"] isEqual:@"direct"] ? @"collegamento diretto" : @"Wi-Fi");
        _busyText.text = c[@"lost_to"] ? VCF(@"%@ ha preso il comando: da qui ora osservi e annoti nel registro.", who)
                                       : VCF(@"Comanda %@: da qui osservi e annoti nel registro.", who);
        NSString *tt = ta ? @"Tocca di nuovo" : (c[@"lost_to"] ? @"Riprendi il comando" : @"Prendi il comando");
        if (![[_takeBtn titleForState:UIControlStateNormal] isEqualToString:tt]) [_takeBtn setTitle:tt forState:UIControlStateNormal];
        [_takeBtn setStyle:ta ? CtlButtonFilled : CtlButtonTinted color:ta ? CTL_ORANGE : CTL_AMBER];
    }
    if (_wasMine && other && c[@"lost_to"]) [self flash:VCF(@"«%@» ha preso il comando", VCDesc(c[@"lost_to"]))];
    _wasMine = mineNow;
}

// fascia del collegamento (ricollegamento in corso / comandi non arrivati), in alto sopra le tessere
- (void)refreshLink {
    BOOL rec = _m.stage != CtlStageReady && _m.reconnecting;
    NSArray *lost = _m.lost;
    // la fascia rossa resta 20 s (o fino a «Ho visto»)
    if (lost.count && !rec && CACurrentMediaTime() - _m.lostAt > 20) { [_m clearLost]; return; }
    BOOL show = rec || lost.count;
    _staleCover.hidden = !rec;
    _linkBar.hidden = !show;
    if (show) { [self.view bringSubviewToFront:_staleCover]; [self.view bringSubviewToFront:_linkBar]; [self.view bringSubviewToFront:_bar.hidden ? _busyBar : _bar]; }
    if (!show) return;
    NSInteger q = _m.queued;
    NSString *mon = [_m.monitorName stringByReplacingOccurrencesOfString:@"similFranz " withString:@""] ?: @"monitor";
    NSString *pick = @"Scegli un altro monitor";
    if (rec && _m.awayOK) {
        // tablet in sala debriefing: niente conto dei secondi né toni d'allarme
        _linkText.text = VCF(@"%@\nMi ricollego da solo a %@%@", _m.resetPending ? @"Monitor non raggiungibile: azzeramento in sospeso, parte da solo al rientro nella sala di simulazione"
                                                                                  : @"Monitor non raggiungibile: il debriefing funziona lo stesso", mon,
                             _m.storia.unsentCount > 0 ? VCF(@" · %ld in Storia Sim da inviare", (long)_m.storia.unsentCount) : @"");
        _linkText.textColor = CTL_INK2;
        _linkBar.backgroundColor = CTL_CARD; _linkBar.layer.borderColor = CTL_LINE.CGColor;
        if (![[_linkBtn titleForState:UIControlStateNormal] isEqualToString:pick]) [_linkBtn setTitle:pick forState:UIControlStateNormal];
    } else if (rec) {
        NSInteger sec = (NSInteger)(CACurrentMediaTime() - _m.reconnectSince);
        _linkText.text = VCF(@"Ricollegamento a %@… %ld s%@\nPausa, timer e FINE SCENARIO in basso restano a disposizione", mon, (long)sec,
                             q > 0 ? VCF(@"\n%ld %@ in coda: partono appena il monitor risponde", (long)q, q == 1 ? @"comando" : @"comandi") : @"\nI valori qui sono quelli dell'ultima lettura");
        _linkText.textColor = CTL_YELLOW;
        _linkBar.backgroundColor = CTL_WARN_LINK; _linkBar.layer.borderColor = CTL_YELLOW_FILL.CGColor;
        if (![[_linkBtn titleForState:UIControlStateNormal] isEqualToString:pick]) [_linkBtn setTitle:pick forState:UIControlStateNormal];
    } else {
        _linkText.text = VCF(@"NON ARRIVATI al monitor: %@\nRifalli se servono ancora.", [lost componentsJoinedByString:@" · "]);
        _linkText.textColor = CTL_ERR_INK;
        _linkBar.backgroundColor = CTL_ERR_BG; _linkBar.layer.borderColor = CTL_RED.CGColor;
        if (![[_linkBtn titleForState:UIControlStateNormal] isEqualToString:@"Ho visto"]) [_linkBtn setTitle:@"Ho visto" forState:UIControlStateNormal];
    }
}
- (void)linkAction {
    if (_m.stage != CtlStageReady && _m.reconnecting) {
        CtlSheet *a = [CtlSheet confirm:@"Lasciare questo monitor?"
                                message:VCF(@"Il ricollegamento a %@ è in corso. Scegliendo un altro monitor i comandi in coda non partiranno.", _m.monitorName ?: @"monitor")];
        a.cancelTitle = @"Aspetta";
        CtlModel *m = _m;
        [a addTitle:@"Scegli un altro monitor" style:CtlSheetDestructive handler:^{ [m forgetMonitor]; }];
        [a present];
    } else [_m clearLost];
}

#pragma mark - Regia DAE

// con un layout DAE sul monitor la regia si riduce a ciò che un DAE vede e fa: ritmo e polso, terapia elettrica, placche, RCP,
// ventilazioni e tocco. I valori del paziente non cambiano: si nascondono solo i comandi. Il pannello non cambia sotto il dito:
// se il layout cambia sul monitor compare un avviso; la regia cambia al tocco dell'avviso o di una tessera.
- (void)keep:(UIView *)v { NSValue *k = [NSValue valueWithNonretainedObject:v]; if (!_origFrame[k]) _origFrame[k] = [NSValue valueWithCGRect:v.frame]; }
- (CGRect)orig:(UIView *)v { return [_origFrame[[NSValue valueWithNonretainedObject:v]] CGRectValue]; }
- (void)applyDaeMode:(BOOL)dae {
    // richiesta utente 05/12 (correzione di un malinteso del 04/12): con un DAE sul monitor la regia DAE si apre SUBITO e da
    // sola, senza conferma; tornando a un monitor completo torna da sola la regia completa.
    if (_daeMode && _daeMode.boolValue == dae) { _daePending = nil; return; }
    [self switchDaeMode:dae];
}
- (void)switchDaeMode:(BOOL)dae {
    _daePending = nil;
    _daeMode = @(dae);
    NSArray *keys = dae ? @[@"hr", @"defib"] : VCTileOrder();
    CGFloat x = 8;
    for (NSString *k in VCTileOrder()) {
        UIControl *t = _tiles[k]; t.hidden = ![keys containsObject:k];
        if (t.hidden) continue;
        CGFloat w = VCTileWidth(k, keys);
        t.frame = CGRectMake(x, VCTILEY, w, VCTILEH);
        [self relayoutTile:k width:w];
        x += w + 8;
    }
    _tileCapText[@"defib"] = dae ? @"DAE · ANALISI E SCARICHE" : @"TERAPIA ELETTRICA";
    _tileCap[@"defib"].text = _tileCapText[@"defib"];
    // sonde: solo le placche, in prima posizione
    for (NSString *k in _sensorTile) {
        CtlSensorTile *t = _sensorTile[k]; [self keep:t];
        t.hidden = dae && ![k isEqualToString:@"pads"];
    }
    [self keep:_sensorTile[@"ecg"]];
    _sensorTile[@"pads"].frame = dae ? [self orig:_sensorTile[@"ecg"]] : [self orig:_sensorTile[@"pads"]];
    [self keep:_sensorHint];
    _sensorHint.text = dae ? @"DAE: contano solo le placche. Tocca per collegarle o staccarle." : @"Tocca una sonda per attaccarla o staccarla";
    if (dae) { CGRect f = [self orig:_sensorTile[@"pads"]]; _sensorHint.frame = CGRectMake(f.origin.x + 6, f.origin.y, f.size.width - 12, f.size.height); }
    else _sensorHint.frame = [self orig:_sensorHint];
    // azioni rapide: niente NIBP né Silenzia; «Tocco» (artefatto durante l'analisi) prende tutta la riga
    [self keep:_touchBtn]; [self keep:_nibpBtn];
    _nibpBtn.hidden = dae; _muteBtn.hidden = dae;
    if (dae) { CGRect a = [self orig:_nibpBtn], b = [self orig:_touchBtn]; _touchBtn.frame = CGRectMake(a.origin.x, a.origin.y, CGRectGetMaxX(b) - a.origin.x, a.size.height); }
    else _touchBtn.frame = [self orig:_touchBtn];
    [_touchBtn setTitle:dae ? @"Tocco del paziente (artefatto)" : @"Tocco" forState:UIControlStateNormal];
    // 05/12 (revisione 2): nella regia DAE la colonna destra è: accensione · sonde (solo Placche, alta quanto serve) ·
    // Rianimazione (RCP e Ventila all'altezza normale; niente «Tocco», è nel pannello DAE) · VOCE DEL DAE (messaggio in corso
    // in evidenza e gli ultimi messaggi con l'ora) che chiude la colonna
    {
        UIView *sc = _sensorTile[@"pads"].superview, *ac = _cprBtn.superview;
        UILabel *rcap = nil, *qcap = nil;
        for (UIView *x in ac.subviews) if ([x isKindOfClass:[UILabel class]]) {
            if ([((UILabel *)x).text isEqualToString:@"RIANIMAZIONE"]) rcap = (UILabel *)x;
            if ([((UILabel *)x).text isEqualToString:@"AZIONI RAPIDE"]) qcap = (UILabel *)x;
        }
        for (UIView *x in @[sc, ac, _cprBtn, _ventBtn]) [self keep:x]; if (rcap) [self keep:rcap];
        _touchBtn.hidden = dae; qcap.hidden = dae;
        if (dae) {
            CGRect s0 = [self orig:sc], pf = [self orig:_sensorTile[@"ecg"]];
            sc.frame = CGRectMake(s0.origin.x, s0.origin.y, s0.size.width, CGRectGetMaxY(pf) + 12);
            CGRect c0 = [self orig:_cprBtn], v0 = [self orig:_ventBtn], r0 = rcap ? [self orig:rcap] : CGRectMake(12, 8, 240, 14);
            rcap.frame = CGRectMake(r0.origin.x, 8, r0.size.width, r0.size.height);
            _cprBtn.frame = CGRectMake(c0.origin.x, 8 + 16, c0.size.width, c0.size.height);
            _ventBtn.frame = CGRectMake(v0.origin.x, 8 + 16, v0.size.width, v0.size.height);
            CGFloat ay = CGRectGetMaxY(sc.frame) + 8; CGRect a0 = [self orig:ac];
            ac.frame = CGRectMake(a0.origin.x, ay, a0.size.width, 8 + 16 + c0.size.height + 12);
            CGFloat vy = CGRectGetMaxY(ac.frame) + 8;
            if (!_daeVoice) {
                _daeVoice = CtlCard(CGRectZero); [ac.superview insertSubview:_daeVoice aboveSubview:ac];      // sotto splash e fogli, accanto alle altre carte
                [_daeVoice addSubview:CtlLabel(CGRectMake(12, 8, VCRW - 24, 14), @"VOCE DEL DAE", 11, YES, CTL_INK2)];
                UIView *box = [[UIView alloc] initWithFrame:CGRectMake(12, 26, VCRW - 24, 64)]; box.backgroundColor = CTL_INFO_BG; box.layer.cornerRadius = 10;
                box.layer.borderWidth = 1.5; box.layer.borderColor = [CTL_TINT colorWithAlphaComponent:0.55].CGColor; box.tag = 41; [_daeVoice addSubview:box];
                _daeVoiceNow = CtlLabel(CGRectMake(10, 4, VCRW - 44, 56), @"", 15, YES, CTL_INK); _daeVoiceNow.numberOfLines = 3; _daeVoiceNow.accessibilityIdentifier = @"dae.voice.now"; [box addSubview:_daeVoiceNow];
                [_daeVoice addSubview:CtlLabel(CGRectMake(12, 98, VCRW - 24, 14), @"ULTIMI MESSAGGI", 11, YES, CTL_INK2)];
                _daeVoiceLog = CtlLabel(CGRectMake(12, 116, VCRW - 24, 100), @"", 12, NO, CTL_INK2); _daeVoiceLog.numberOfLines = 0; _daeVoiceLog.accessibilityIdentifier = @"dae.voice.log"; [_daeVoice addSubview:_daeVoiceLog];
            }
            _daeVoice.frame = CGRectMake(VCRX, vy, VCRW, VCCOLB - vy);
            _daeVoice.hidden = NO;
            _daeVoiceLog.text = nil; [self refreshDaeVoice:_m.state];      // testo e altezza dell'elenco, in alto nella carta
        } else {
            sc.frame = [self orig:sc]; ac.frame = [self orig:ac]; _cprBtn.frame = [self orig:_cprBtn]; _ventBtn.frame = [self orig:_ventBtn];
            if (rcap) rcap.frame = [self orig:rcap];
            _daeVoice.hidden = YES;
        }
    }
    // entrando nella regia DAE si apre il pannello «DAE»; uscendo, se si guardava il DAE si torna a ritmo e frequenza
    if (dae) _sel = @"defib"; else if ([_sel isEqualToString:@"defib"]) _sel = @"hr";
    _edBuilt = nil;
    [self flash:dae ? @"Regia DAE: sul monitor c'è un DAE" : @"Regia completa: sul monitor c'è un monitor"];
}

// voce del DAE: il monitor espone solo il messaggio in corso (defib.message); gli ultimi messaggi con l'ora li raccoglie il
// controller quando il messaggio cambia (si perdono se l'app si riapre)
- (void)refreshDaeVoice:(NSDictionary *)st {
    NSString *msg = CtlStr(CtlDict(st[@"defib"])[@"message"]) ?: @"";
    if (!_daeVoiceHist) _daeVoiceHist = [NSMutableArray array];
    if (msg.length && ![msg isEqualToString:_daeVoiceLast]) {
        static NSDateFormatter *f; if (!f) { f = [NSDateFormatter new]; f.dateFormat = @"HH:mm:ss"; }
        [_daeVoiceHist insertObject:@[[f stringFromDate:[NSDate date]], msg] atIndex:0];
        while (_daeVoiceHist.count > 5) [_daeVoiceHist removeLastObject];
    }
    _daeVoiceLast = msg;
    if (!_daeVoice || _daeVoice.hidden) return;
    NSString *now = msg.length ? VCF(@"«%@»", msg) : @"Nessun messaggio adesso";
    if (![_daeVoiceNow.text isEqualToString:now]) _daeVoiceNow.text = now;
    _daeVoiceNow.textColor = msg.length ? CTL_INK : CTL_INK3;
    NSMutableArray *l = [NSMutableArray array];
    for (NSUInteger i = msg.length ? 1 : 0; i < _daeVoiceHist.count && l.count < 4; i++) [l addObject:VCF(@"%@  %@", _daeVoiceHist[i][0], _daeVoiceHist[i][1])];
    NSString *lt = l.count ? [l componentsJoinedByString:@"\n"] : @"Nessun altro messaggio da quando è aperta la regia";
    if (![_daeVoiceLog.text isEqualToString:lt]) {         // testo in alto nella carta (non centrato in verticale)
        _daeVoiceLog.text = lt;
        CGFloat avail = _daeVoice.bounds.size.height - 116 - 10;
        CGSize z = [_daeVoiceLog sizeThatFits:CGSizeMake(VCRW - 24, CGFLOAT_MAX)];
        _daeVoiceLog.frame = CGRectMake(12, 116, VCRW - 24, MIN(avail, ceil(z.height)));
    }
}

#pragma mark - Tessere, sonde

- (void)tileTapped:(UIControl *)t {
    // 04/12: la regia DAE cambia SOLO dal tasto dell avviso, non toccando una tessera
    if (!t.hidden) _sel = [t.accessibilityIdentifier substringFromIndex:5];
    [self refresh];
}

// sede della sonda (lato destro/sinistro): conta, perché il bracciale sullo stesso braccio della SpO₂ la fa sparire
- (void)siteTapped:(CtlButton *)b {
    NSString *k = [b.accessibilityIdentifier substringFromIndex:5];
    NSDictionary *sites = CtlDict(_m.state[@"sensor_sites"]) ?: @{};
    NSDictionary *def = @{@"spo2": @"finger_l2", @"nibp": @"upper_arm_r", @"art": @"radial_l"};
    NSString *cur = CtlStr(sites[k]) ?: def[k] ?: @"";
    NSString *nw = [cur containsString:@"_r"] ? [cur stringByReplacingOccurrencesOfString:@"_r" withString:@"_l"] : [cur stringByReplacingOccurrencesOfString:@"_l" withString:@"_r"];
    _swTouched[k] = @(CACurrentMediaTime());
    // la sonda spostata va tolta e rimessa: il monitor riparte da capo, come nella realtà
    CtlModel *m = _m;
    [m command:@"set_sensor" value:@{@"sensor": k, @"connected": @NO} done:^(BOOL ok, NSString *e) {
        [m command:@"set_sensor" value:@{@"sensor": k, @"connected": @YES, @"site": nw}];
    }];
    [self flash:VCF(@"%@ spostata a %@", @{@"spo2": @"Sonda SpO₂", @"nibp": @"Bracciale", @"art": @"Linea arteriosa"}[k], [nw containsString:@"_r"] ? @"destra" : @"sinistra")];
}
- (void)sensorSet:(CtlSensorTile *)t on:(BOOL)on {
    NSString *k = t.key;
    _swTouched[k] = @(CACurrentMediaTime()); [t show:on];
    _siteBtn[k].hidden = !on;
    [_m command:@"set_sensor" value:@{@"sensor": k, @"connected": @((BOOL)on)}];
}

#pragma mark - Avvisi in alto (avanzamento automatico, regia DAE, 12D trasmesso)

- (void)refreshNotice:(NSDictionary *)st {
    double now = CACurrentMediaTime();
    NSDictionary *aa = CtlDict(st[@"auto_action"]);
    NSString *kind = nil, *text = @"", *btn = @"";
    // il numero dell'avanzamento vive nella memoria del monitor e riparte da 1: finito un avanzamento si dimentica
    if (!aa) { if (_undoInFlight < 0) { _autoSeqSeen = -1; _autoUndone = -1; } }
    else {
        long long seq = [CtlNum(aa[@"seq"]) longLongValue];
        double remS = [aa[@"remaining_s"] doubleValue];
        if (seq == _autoSeqSeen && _undoInFlight != seq && remS > _autoUntilLocal - now + 1.5) { _autoSeqSeen = -1; if (_autoUndone == seq) _autoUndone = -1; }
        if (seq != _autoSeqSeen) { _autoSeqSeen = seq; _autoUntilLocal = now + remS; }
        NSInteger rem = (NSInteger)ceil(_autoUntilLocal - now);
        if (rem > 0 && seq != _autoUndone) { kind = @"auto"; text = VCF(@"Automatico: %@", VCDesc(aa[@"text"])); btn = VCF(@"Annulla · %ld s", (long)rem); }
    }
    if (!kind && _daePending) {
        kind = @"dae";
        text = _daePending.boolValue ? VCF(@"Il monitor ora è un DAE (layout «%@»): apri la regia DAE.", [self layoutName:st[@"layout"]])
                                     : VCF(@"Sul monitor ora c'è «%@»: torna alla regia completa.", [self layoutName:st[@"layout"]]);
        btn = _daePending.boolValue ? @"Apri la regia DAE" : @"Regia completa";
    }
    // i partecipanti hanno trasmesso il 12 derivazioni dal monitor: l'istruttore fa da centrale e risponde
    // 05/12: nel pannello «Ritmo e frequenza» la scheda «ECG trasmesso» (Analizza ECG / Rispondi come centrale); sugli altri
    // pannelli l'avviso in alto con «Analizza ECG». Resta finché qualcuno risponde o la si chiude; una nuova trasmissione la sostituisce.
    NSDictionary *tx12 = [self tx12Pending];
    BOOL heartSel = [_sel isEqualToString:@"hr"] || [_sel isEqualToString:@"rhythm"];
    [self tx12CardShow:heartSel ? tx12 : nil];
    if (tx12) {
        long long i = [CtlNum(tx12[@"i"]) longLongValue];
        if (i != _tx12Flashed) { _tx12Flashed = i; (void)[self tx12Snap:tx12]; }      // istantanea congelata all'arrivo (monitor senza "snap")
    }
    if (!kind && tx12 && !heartSel) { kind = @"tx12"; text = [self tx12Text:tx12 state:st]; btn = @"Analizza ECG"; }
    _noticeKind = kind;
    _noticeBox.hidden = kind == nil;
    if (!kind) return;
    BOOL tx = [kind isEqualToString:@"tx12"];
    _noticeBox.backgroundColor = tx ? CTL_INFO_BG2 : CTL_WARN_BG;
    _noticeBox.layer.borderColor = (tx ? CTL_TINT : CTL_YELLOW_FILL).CGColor;
    _noticeText.textColor = tx ? CTL_INFO_INK : CTL_WARN_INK;
    [_noticeBtn setStyle:CtlButtonFilled color:tx ? CTL_TINT : CTL_YELLOW];
    [_noticeBtn setTitleColor:tx ? CTL_ON_DARK : CTL_ON_WARN forState:UIControlStateNormal];
    _noticeBox.frame = CGRectMake(8, _outcome ? 262 : 6, _center.bounds.size.width - 16, 72);
    if (![_noticeText.text isEqualToString:text]) _noticeText.text = text;
    if (![[_noticeBtn titleForState:UIControlStateNormal] isEqualToString:btn]) [_noticeBtn setTitle:btn forState:UIControlStateNormal];
    _noticeBtn.enabled = !([kind isEqualToString:@"auto"] && _undoInFlight == _autoSeqSeen);
    [_center bringSubviewToFront:_noticeBox];
    if ([kind isEqualToString:@"auto"]) { CtlViewController *me = self; [self afterDelay:0.5 run:^{ if ([me->_noticeKind isEqualToString:@"auto"]) [me refresh]; }]; }
}

// ultima trasmissione del registro ancora senza risposta: non chiusa qui, recente (15 min dalla voce più nuova del registro)
- (NSDictionary *)tx12Pending {
    if (_tx12Demo) return [CtlNum(_tx12Demo[@"i"]) longLongValue] == _tx12Dismissed ? nil : _tx12Demo;      // prova da Mac (tx12demo)
    // 05/12: anche prima di «Avvia» (il monitor scrive la trasmissione e la risposta pure in PRONTO, poi all'avvio le toglie)
    NSArray *log = _m.log;
    if (!log.count) return nil;
    NSDictionary *tx = nil;
    for (NSDictionary *d in log) { id tg = d[@"tag"]; if ([tg isEqual:@"ecg12_tx"]) tx = d; else if ([tg isEqual:@"ecg12_rx"]) tx = nil; }
    if (!tx) return nil;
    if ([CtlNum(tx[@"i"]) longLongValue] == _tx12Dismissed && tx[@"i"]) return nil;
    long long wl = [CtlNum(((NSDictionary *)log.lastObject)[@"w"]) longLongValue], wt = [CtlNum(tx[@"w"]) longLongValue];
    return wl - wt <= 900 ? tx : nil;
}
- (NSArray<NSString *> *)tx12Parts:(NSDictionary *)tx {
    NSString *t = CtlStr(tx[@"text"]) ?: @"";
    NSString *dest = @"Centrale Operativa";
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"trasmesso a (.+?) \\(" options:0 error:NULL];
    NSTextCheckingResult *r = [re firstMatchInString:t options:0 range:NSMakeRange(0, t.length)];
    if (r) dest = [t substringWithRange:[r rangeAtIndex:1]];
    NSString *det = @"";
    NSRange a = [t rangeOfString:@"("], b = [t rangeOfString:@")" options:NSBackwardsSearch];
    if (a.location != NSNotFound && b.location != NSNotFound && b.location > a.location) det = [[t substringWithRange:NSMakeRange(a.location + 1, b.location - a.location - 1)] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return @[dest, det];
}
- (NSString *)tx12Time:(NSDictionary *)tx {
    NSNumber *w = CtlNum(tx[@"w"]); if (!w) return @"--:--";
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"HH:mm";
    return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:w.doubleValue]];
}
- (NSString *)tx12Text:(NSDictionary *)tx state:(NSDictionary *)st {
    NSDictionary *fb = [self tx12Fallback:tx];
    NSMutableArray *a = [NSMutableArray array];
    if (fb[@"fc"]) [a addObject:fb[@"fc"]];
    if (CtlStr(fb[@"ecg"])) [a addObject:[@"ECG: " stringByAppendingString:fb[@"ecg"]]];
    return VCF(@"ECG 12D trasmesso alla centrale alle %@%@\n%@", [self tx12Time:tx],
               [self tx12Layout:tx].length ? [@" · " stringByAppendingString:[self tx12Layout:tx]] : @"", [a componentsJoinedByString:@" · "]);
}
// dati leggibili dal testo della voce («… (FC 72, interpretazione: …; ECG: …; 12D delle hh:mm)»), per i monitor senza istantanea
- (NSDictionary *)tx12Fallback:(NSDictionary *)tx {
    NSString *det = [self tx12Parts:tx][1];
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    NSString *fc = [[det componentsSeparatedByString:@","].firstObject stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (fc.length) d[@"fc"] = fc;
    if ([fc hasPrefix:@"FC "] && [[fc substringFromIndex:3] integerValue] > 0) d[@"hr"] = @([[fc substringFromIndex:3] integerValue]);
    if ([fc containsString:@"elettrodi non collegati"]) d[@"electrodes"] = @NO;
    NSRange ri = [det rangeOfString:@"interpretazione: "];
    if (ri.location != NSNotFound) d[@"interp"] = [[[det substringFromIndex:NSMaxRange(ri)] componentsSeparatedByString:@"; ECG:"].firstObject stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"ECG: ([^;]+)" options:0 error:NULL];
    NSTextCheckingResult *r = [re firstMatchInString:det options:0 range:NSMakeRange(0, det.length)];
    if (r) d[@"ecg"] = [[det substringWithRange:[r rangeAtIndex:1]] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    re = [NSRegularExpression regularExpressionWithPattern:@"12D delle ([0-9:]+)" options:0 error:NULL];
    r = [re firstMatchInString:det options:0 range:NSMakeRange(0, det.length)];
    if (r) d[@"acq"] = [det substringWithRange:[r rangeAtIndex:1]];
    return d;
}
- (NSString *)tx12Layout:(NSDictionary *)tx {
    NSString *l = CtlStr(CtlDict(tx[@"snap"])[@"layout"]) ?: CtlStr(_tx12Snaps[CtlNum(tx[@"i"]) ?: @(-1)][@"layout"]);
    return l.length ? [self layoutName:l] : @"";
}
// istantanea da analizzare: quella della trasmissione (monitor 05/12) o lo stato del monitor congelato quando è arrivata la voce
- (NSDictionary *)tx12Snap:(NSDictionary *)tx {
    NSDictionary *s = CtlDict(tx[@"snap"]); if (s) return s;
    NSNumber *k = CtlNum(tx[@"i"]) ?: @(-1);
    if (!_tx12Snaps) _tx12Snaps = [NSMutableDictionary dictionary];
    if (!_tx12Snaps[k]) {
        NSDictionary *st = _m.state ?: @{}; NSMutableDictionary *f = [NSMutableDictionary dictionary];
        for (NSString *x in @[@"rhythm", @"atrial_rate_bpm", @"flutter_conduction", @"ecg_morphology", @"layout", @"pulse_present"]) if (st[x] && st[x] != [NSNull null]) f[x] = st[x];
        id hr = st[@"displayed_heart_rate_bpm"]; if (CtlNum(hr)) f[@"heart_rate_bpm"] = hr; else if (CtlNum(st[@"heart_rate_bpm"])) f[@"heart_rate_bpm"] = st[@"heart_rate_bpm"];
        double age = [[NSDate date] timeIntervalSince1970] - [CtlNum(tx[@"w"]) doubleValue];
        f[@"_late"] = @(age > 90); f[@"_frozen"] = @YES;
        _tx12Snaps[k] = f;
    }
    return _tx12Snaps[k];
}
// scheda «ECG trasmesso» in fondo al pannello Ritmo (al posto della striscia dei messaggi; con un messaggio sale sopra)
- (void)tx12CardShow:(NSDictionary *)tx {
    if (!tx) { _tx12Card.hidden = YES; return; }
    // 05/12 (revisione 2): due righe di testo (titolo + dati in una riga) e sotto due tasti uguali (alti 40, una riga sola);
    // accento azzurro: striscia a sinistra e, all'arrivo di una trasmissione nuova, il bordo che pulsa tre volte (poi fermo)
    CGFloat W = _center.bounds.size.width - 16, H = 104;
    if (!_tx12Card) {
        CtlViewController *me = self;
        _tx12Card = [[UIView alloc] initWithFrame:CGRectMake(8, 0, W, H)]; _tx12Card.layer.cornerRadius = 12; _tx12Card.layer.borderWidth = 1.5;
        _tx12Card.backgroundColor = CTL_INFO_BG; _tx12Card.layer.borderColor = [CTL_TINT colorWithAlphaComponent:0.55].CGColor; _tx12Card.accessibilityIdentifier = @"tx12.card";
        _tx12Card.clipsToBounds = YES;
        UIView *acc = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 5, H)]; acc.backgroundColor = CTL_TINT; acc.userInteractionEnabled = NO; [_tx12Card addSubview:acc];
        UIImageView *ic = [[UIImageView alloc] initWithFrame:CGRectMake(18, 13, 22, 22)]; ic.image = CtlIcon(@"ecg", 22, CTL_TINT); [_tx12Card addSubview:ic];
        _tx12X = [CtlButton buttonWithTitle:@"✕" style:CtlButtonQuiet color:nil frame:CGRectMake(W - 8 - 40, 6, 40, 36) target:nil action:NULL];
        _tx12X.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(15)]; _tx12X.maxLines = 1; _tx12X.accessibilityIdentifier = @"tx12.dismiss";
        _tx12X.backgroundColor = [UIColor clearColor]; _tx12X.layer.borderWidth = 0; [_tx12X setTitleColor:CTL_INK2 forState:UIControlStateNormal];
        _tx12X.onTap = ^{ [me tx12Dismiss]; };
        CGFloat bw = floor((W - 18 - 12 - 8) / 2);
        _tx12An = [CtlButton buttonWithTitle:@"Analizza ECG" style:CtlButtonFilled color:CTL_TINT frame:CGRectMake(18, H - 12 - 40, bw, 40) target:nil action:NULL];
        _tx12Rp = [CtlButton buttonWithTitle:@"Rispondi come centrale" style:CtlButtonTinted color:CTL_TINT frame:CGRectMake(18 + bw + 8, H - 12 - 40, bw, 40) target:nil action:NULL];
        for (CtlButton *b in @[_tx12An, _tx12Rp]) { b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(15)]; b.maxLines = 1; b.minFont = 12; }
        _tx12An.accessibilityIdentifier = @"tx12.analyze"; _tx12An.onTap = ^{ [me tx12Analyze]; };
        _tx12Rp.accessibilityIdentifier = @"tx12.reply"; _tx12Rp.onTap = ^{ [me tx12Reply]; };
        _tx12L1 = CtlLabel(CGRectMake(48, 8, W - 48 - 56, 18), @"", 15, YES, CTL_INK); _tx12L1.adjustsFontSizeToFitWidth = YES; _tx12L1.minimumScaleFactor = 0.85;
        _tx12L2 = CtlLabel(CGRectMake(48, 27, W - 48 - 56, 17), @"", 13, NO, CTL_INFO_INK2); _tx12L2.adjustsFontSizeToFitWidth = YES; _tx12L2.minimumScaleFactor = 0.8;
        for (UIView *v in @[_tx12L1, _tx12L2, _tx12An, _tx12Rp, _tx12X]) [_tx12Card addSubview:v];
        [_center addSubview:_tx12Card];
    }
    NSDictionary *fb = [self tx12Fallback:tx]; NSString *lay = [self tx12Layout:tx];
    NSString *t1 = VCF(@"ECG 12 derivazioni trasmesso alle %@", [self tx12Time:tx]);
    NSString *t2 = [[@[lay.length ? lay : @"", fb[@"fc"] ?: @"", CtlStr(fb[@"ecg"]) ?: @""] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]] componentsJoinedByString:@"  ·  "];
    if (![_tx12L1.text isEqualToString:t1]) _tx12L1.text = t1;
    if (![_tx12L2.text isEqualToString:t2]) _tx12L2.text = t2;
    CGFloat slot = _center.bounds.size.height - 8 - H;
    CGRect f = CGRectMake(8, _msgBox.hidden ? slot : slot - 44 - 4, W, H);
    if (!CGRectEqualToRect(_tx12Card.frame, f)) _tx12Card.frame = f;
    long long i = [CtlNum(tx[@"i"]) longLongValue];
    if (_tx12CardPulsed != i + 1) {          // all'arrivo: il bordo pulsa tre volte (1,8 s in tutto), poi resta fermo
        _tx12CardPulsed = i + 1;
        CABasicAnimation *an = [CABasicAnimation animationWithKeyPath:@"borderColor"];
        an.fromValue = (id)[CTL_TINT colorWithAlphaComponent:0.55].CGColor; an.toValue = (id)CTL_INFO_PULSE.CGColor;
        an.duration = 0.3; an.autoreverses = YES; an.repeatCount = 3;
        [_tx12Card.layer addAnimation:an forKey:@"arrivo"];
    }
    _tx12Card.hidden = NO;
    [_center bringSubviewToFront:_tx12Card];
    if (!_msgBox.hidden) [_center bringSubviewToFront:_msgBox];
}
- (void)tx12Dismiss {
    NSDictionary *tx = [self tx12Pending]; if (!tx) return;
    _tx12Dismissed = [CtlNum(tx[@"i"]) longLongValue];
    [self flash:@"Avviso del 12D chiuso su questo controller (nessuna risposta nel registro)"]; [self refresh];
}
- (void)tx12Analyze {
    NSDictionary *tx = [self tx12Pending]; if (!tx) return;
    NSDictionary *fb = [self tx12Fallback:tx], *sn = [self tx12Snap:tx];
    NSString *lay = [self tx12Layout:tx];
    NSString *sub = VCF(@"12D delle %@%@ · trasmesso alla %@ alle %@", fb[@"acq"] ?: [self tx12Time:tx], lay.length ? [@" · " stringByAppendingString:lay] : @"", [self tx12Parts:tx][0], [self tx12Time:tx]);
    NSString *src = CtlDict(tx[@"snap"]) ? @"Dati: la carta trasmessa." : ([sn[@"_late"] boolValue] ? @"Dati: stato attuale del monitor (questo monitor non manda la carta con la trasmissione)."
                                                                                                    : @"Dati: stato del monitor all'arrivo della trasmissione (questo monitor non manda la carta).");
    NSString *nowL = CtlStr(CtlDict(sn[@"ecg_morphology"])[@"label"]);
    if (!CtlDict(tx[@"snap"]) && CtlStr(fb[@"ecg"]) && nowL && ![nowL isEqualToString:fb[@"ecg"]]) {
        // il monitor è già cambiato: la morfologia si ricostruisce dal testo della trasmissione
        NSMutableDictionary *m2 = [sn mutableCopy]; m2[@"ecg_morphology"] = CtlTx12MorphFromLabel(fb[@"ecg"]); sn = m2;
        src = [src stringByAppendingFormat:@" Morfologia letta dal testo della trasmissione («%@»): sul monitor ora c'è «%@».", fb[@"ecg"], nowL];
    }
    NSDictionary *a = CtlTx12Analyze(sn, fb);
    [_tx12Rep close];
    _tx12Rep = [[CtlTx12Report alloc] initWithAnalysis:a subtitle:sub source:src];
    CtlViewController *me = self; long long ti = [CtlNum(tx[@"i"]) longLongValue];
    _tx12Rep.onReply = ^(NSString *d, NSString *n) {
        NSDictionary *t = [me tx12Pending];
        if (!t || [CtlNum(t[@"i"]) longLongValue] != ti) { [me flash:@"La trasmissione ha già una risposta (o ne è arrivata una nuova): risposta non inviata"]; return; }
        [me tx12Send:t decision:d note:n];
    };
    _tx12Rep.onClose = ^{ me->_tx12Rep = nil; };
    [_tx12Rep openIn:self.view.window ?: self.view];      // sopra tutto (anche la barra della sola osservazione)
}
// la centrale decide la destinazione (centralizzare o no) e può aggiungere un'indicazione libera
- (void)tx12Reply {
    NSDictionary *tx = [self tx12Pending]; if (!tx) return;
    NSString *dest = [self tx12Parts:tx][0];
    CtlViewController *me = self;
    CtlSheet *a = [CtlSheet actions:@"Rispondi come centrale" message:VCF(@"12D trasmesso alle %@ → %@ · compare sul monitor e nel registro con il tuo nome", [self tx12Time:tx], dest)];
    [a addTitle:@"Analizza ECG prima di rispondere…" style:CtlSheetNormal handler:^{ [me afterDelay:0.3 run:^{ [me tx12Analyze]; }]; }];
    for (NSString *r in @[CtlTx12Yes, CtlTx12No]) [a addTitle:r style:CtlSheetNormal handler:^{ [me tx12Send:tx decision:r note:@""]; }];
    [a addTitle:@"Con un'indicazione per l'equipaggio…" style:CtlSheetNormal handler:^{ [me afterDelay:0.3 run:^{ [me tx12Free:tx]; }]; }];
    [a addTitle:@"Chiudi l'avviso senza rispondere" style:CtlSheetDestructive handler:^{ [me tx12Dismiss]; }];
    a.cancelTitle = @"Annulla";
    [a present];
}
- (void)tx12Free:(NSDictionary *)tx {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Risposta della centrale" message:@"Scrivi l'indicazione, poi scegli la decisione: compaiono insieme sul monitor e nel registro." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.autocapitalizationType = UITextAutocapitalizationTypeSentences; tf.placeholder = @"es. emodinamica allertata, ingresso diretto in sala";
        tf.autocorrectionType = UITextAutocorrectionTypeNo; tf.spellCheckingType = UITextSpellCheckingTypeNo; }];
    __weak UIAlertController *wa = a; CtlViewController *me = self;
    for (NSString *r in @[CtlTx12Yes, CtlTx12No])
        [a addAction:[UIAlertAction actionWithTitle:r style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            [me tx12Send:tx decision:r note:[wa.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] ?: @""];
        }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Annulla" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
// voce ecg12_rx: «Risposta della centrale al 12D (inviato a X alle hh:mm, risposta dopo N min): Decisione — indicazione».
// Il monitor mostra quello che segue «): »; la voce chiude l'avviso su tutte le regie; by = nome di questo controller.
- (void)tx12Send:(NSDictionary *)tx decision:(NSString *)d note:(NSString *)n {
    if (n.length > 140) n = [[n substringToIndex:139] stringByAppendingString:@"…"];
    NSString *reply = n.length ? VCF(@"%@ — %@", d, n) : d;
    long long dt = (long long)llround([[NSDate date] timeIntervalSince1970] - [CtlNum(tx[@"w"]) doubleValue]);
    NSString *after = dt >= 0 && dt < 6 * 3600 ? VCF(@", risposta dopo %@", dt >= 60 ? VCF(@"%lld min %02lld s", dt / 60, dt % 60) : VCF(@"%lld s", dt)) : @"";
    NSString *text = VCF(@"Risposta della centrale al 12D (inviato a %@ alle %@%@): %@", [self tx12Parts:tx][0], [self tx12Time:tx], after, reply);
    if (_tx12Demo) { SFLog(@"tx12 prova: %@", text); _tx12Dismissed = [CtlNum(tx[@"i"]) longLongValue]; [self flash:[@"Prova (nessun invio): " stringByAppendingString:reply]]; [self refresh]; return; }
    [self logQuick:@"note" text:text tag:@"ecg12_rx" key:[@"tx12:" stringByAppendingString:d]];      // 05/12: anche prima di «Avvia»
}
- (void)noticeTapped {
    if ([_noticeKind isEqualToString:@"tx12"]) { [self tx12Analyze]; return; }
    if ([_noticeKind isEqualToString:@"dae"]) { if (_daePending) [self switchDaeMode:_daePending.boolValue]; [self refresh]; return; }
    if (![_noticeKind isEqualToString:@"auto"]) return;
    long long seq = _autoSeqSeen; _noticeBtn.enabled = NO;
    if (_undoInFlight == seq || _autoUndone == seq) return;      // un solo «Annulla» per avanzamento
    _undoInFlight = seq;
    CtlViewController *me = self;
    [_m command:@"undo_auto_action" value:nil done:^(BOOL ok, NSString *e) {
        me->_undoInFlight = -1;
        if (ok) { me->_autoUndone = seq; [me flash:@"Annullato: il paziente torna com'era prima dell'esito"]; }
        else if ([e containsString:@"nothing to undo"] && me->_autoUndone != seq) { me->_autoUndone = seq; [me flash:@"Troppo tardi: i 5 s per annullare sono passati"]; }
        [me refresh];
    }];
}

// insorgenza: non manda comandi, vale per i prossimi cambi di ritmo
- (void)onsetChosen:(BOOL)immediate {
    if (_onsetImmediate != immediate) {
        _onsetImmediate = immediate;
        [self flashInfo:immediate ? @"Insorgenza di colpo: i prossimi cambi di ritmo partono subito, senza preludio"
                                  : @"Insorgenza realistica: i prossimi cambi di ritmo arrivano con il preludio fisiologico (2–18 s)" sec:4];
    }
    [self refresh];
}

#pragma mark - Verifica da Mac

static UIView *FindId(UIView *root, NSString *ident) {
    if ([root.accessibilityIdentifier isEqualToString:ident] && !root.hidden) return root;
    for (UIView *v in root.subviews) { if (v.hidden) continue; UIView *f = FindId(v, ident); if (f) return f; }
    return nil;
}
static void ListIds(UIView *root, NSMutableArray *out) {
    if (root.hidden) return;
    if (root.accessibilityIdentifier.length) [out addObject:root.accessibilityIdentifier];
    for (UIView *v in root.subviews) ListIds(v, out);
}

// Contrasto WCAG del testo (05/12, temi scuro e chiaro): colore del testo contro il fondo davvero sotto l'etichetta, cioè i fondi
// dell'etichetta e dei suoi contenitori composti con la loro trasparenza, più il fratello opaco più in alto che la copre (es. la
// scheda scelta). Soglia 4,5:1, oppure 3:1 per il testo grande (≥ 18 pt, o ≥ 14 pt in grassetto). Le etichette attenuate (tasti
// disattivati, alpha complessivo < 0,9) non contano, come prevede WCAG per i comandi inattivi.
static BOOL AuRGBA(UIColor *c, CGFloat v[4]) {
    if (!c) return NO;
    if ([c getRed:&v[0] green:&v[1] blue:&v[2] alpha:&v[3]]) return YES;
    CGFloat w; if ([c getWhite:&w alpha:&v[3]]) { v[0] = v[1] = v[2] = w; return YES; }
    return NO;
}
static double AuLum(const CGFloat c[3]) { double s = 0, k[3] = {0.2126, 0.7152, 0.0722}; for (int i = 0; i < 3; i++) { double x = c[i]; s += k[i] * (x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)); } return s; }
static UIColor *AuBG(UIView *v) {
    UIColor *bg = v.backgroundColor;
    if ((!bg || CGColorGetAlpha(bg.CGColor) < 0.01) && v.layer.backgroundColor) bg = [UIColor colorWithCGColor:v.layer.backgroundColor];
    return bg && CGColorGetAlpha(bg.CGColor) >= 0.01 ? bg : nil;
}
static double AuContrast(UILabel *l, CGFloat fgOut[3], CGFloat bgOut[3]) {
    UIColor *fc = l.textColor;
    if (l.attributedText.length) { UIColor *ac = [l.attributedText attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL]; if (ac) fc = ac; }
    CGFloat f[4]; if (!AuRGBA(fc, f)) return -1;
    // pila dei fondi dal basso (finestra) verso l'etichetta
    NSMutableArray<UIColor *> *stack = [NSMutableArray array];
    CGPoint c = CGPointMake(CGRectGetMidX(l.bounds), CGRectGetMidY(l.bounds));
    for (UIView *v = l; v; v = v.superview) {
        UIColor *bg = AuBG(v); if (bg) [stack insertObject:bg atIndex:0];
        UIView *sup = v.superview; if (!sup) break;
        NSUInteger idx = [sup.subviews indexOfObject:v];
        CGPoint pc = [l convertPoint:c toView:sup];
        for (NSInteger k = (NSInteger)idx - 1; k >= 0; k--) {          // fratello sotto, che copre il centro del testo
            UIView *sib = sup.subviews[k];
            if (sib.hidden || sib.alpha < 0.05 || !CGRectContainsPoint(sib.frame, pc)) continue;
            UIColor *sb = AuBG(sib); if (!sb) continue;
            [stack insertObject:sb atIndex:0]; break;
        }
    }
    CGFloat b[3] = {0, 0, 0};
    NSUInteger start = 0;
    for (NSInteger i = (NSInteger)stack.count - 1; i >= 0; i--) { CGFloat x[4]; if (AuRGBA(stack[i], x) && x[3] > 0.99) { start = i; break; } }
    for (NSUInteger i = start; i < stack.count; i++) { CGFloat x[4]; if (!AuRGBA(stack[i], x)) continue; for (int j = 0; j < 3; j++) b[j] = x[j] * x[3] + b[j] * (1 - x[3]); }
    CGFloat fg[3]; for (int j = 0; j < 3; j++) fg[j] = f[j] * f[3] + b[j] * (1 - f[3]);
    for (int j = 0; j < 3; j++) { fgOut[j] = fg[j]; bgOut[j] = b[j]; }
    double a = AuLum(fg), d = AuLum(b);
    return (MAX(a, d) + 0.05) / (MIN(a, d) + 0.05);
}
static CGFloat AuAlpha(UIView *v) { CGFloat a = 1; for (; v; v = v.superview) a *= v.alpha; return a; }
static void AuditContrast(UIView *root, NSString *owner, NSMutableArray<NSString *> *out, NSInteger *count) {
    if (root.hidden || root.alpha < 0.05) return;
    if (root.accessibilityIdentifier.length) owner = root.accessibilityIdentifier;
    if ([root isKindOfClass:[UILabel class]]) {
        UILabel *l = (UILabel *)root;
        if (l.text.length && l.bounds.size.width > 1 && l.tag != 4243 && AuAlpha(l) >= 0.9) {      // 4243 = testo su immagine: verificato a vista
            CGFloat fg[3], bg[3]; double cr = AuContrast(l, fg, bg);
            if (cr > 0) {
                (*count)++;
                BOOL bold = (l.font.fontDescriptor.symbolicTraits & UIFontDescriptorTraitBold) != 0;
                BOOL large = l.font.pointSize >= 18 || (bold && l.font.pointSize >= 14);
                double need = large ? 3.0 : 4.5;
                if (cr < need) [out addObject:VCF(@"CONTRASTO %.2f:1 < %.1f [%@] «%@» (%.1f pt%@) testo %02X%02X%02X su %02X%02X%02X", cr, need, owner ?: @"?",
                    [l.text stringByReplacingOccurrencesOfString:@"\n" withString:@" / "], l.font.pointSize, bold ? @" grassetto" : @"",
                    (int)lround(fg[0] * 255), (int)lround(fg[1] * 255), (int)lround(fg[2] * 255), (int)lround(bg[0] * 255), (int)lround(bg[1] * 255), (int)lround(bg[2] * 255))];
            }
        }
    }
    for (UIView *v in root.subviews) AuditContrast(v, owner, out, count);
}

// Controllo dei testi a schermo: troncati (puntini), parole spezzate a metà, righe con una o due lettere sole.
static void AuditText(UIView *root, NSString *owner, NSMutableArray<NSString *> *out, NSInteger *count) {
    if (root.hidden || root.alpha < 0.05) return;
    if (root.accessibilityIdentifier.length) owner = root.accessibilityIdentifier;
    if ([root isKindOfClass:[UILabel class]]) {
        UILabel *l = (UILabel *)root; NSString *t = l.text;
        if (t.length && l.bounds.size.width > 1 && l.tag != 4242) {      // 4242 = testo con più caratteri diversi (marchio): verificato a vista
            (*count)++;
            UIFont *f = l.font;
            if (l.adjustsFontSizeToFitWidth && l.numberOfLines == 1) f = [f fontWithSize:f.pointSize * (l.minimumScaleFactor > 0 ? l.minimumScaleFactor : 0.5)];
            NSTextStorage *ts = [[NSTextStorage alloc] initWithString:t attributes:@{NSFontAttributeName: f}];
            NSLayoutManager *lm = [NSLayoutManager new]; [ts addLayoutManager:lm];
            NSTextContainer *tc = [[NSTextContainer alloc] initWithSize:CGSizeMake(l.bounds.size.width + 0.5, CGFLOAT_MAX)]; tc.lineFragmentPadding = 0; [lm addTextContainer:tc];
            NSMutableArray<NSValue *> *lines = [NSMutableArray array];
            [lm enumerateLineFragmentsForGlyphRange:NSMakeRange(0, lm.numberOfGlyphs) usingBlock:^(CGRect r, CGRect used, NSTextContainer *c, NSRange gr, BOOL *stop) {
                [lines addObject:[NSValue valueWithRange:[lm characterRangeForGlyphRange:gr actualGlyphRange:NULL]]];
            }];
            CGFloat height = [lm usedRectForTextContainer:tc].size.height;
            NSString *problem = nil;
            NSInteger allowed = l.numberOfLines;
            if ((allowed > 0 && (NSInteger)lines.count > allowed) || height > l.bounds.size.height + 1) problem = @"TRONCATO";
            // anche una riga sola più larga dell'etichetta, o una parola che non ci sta intera
            if (!problem && allowed == 1 && [t sizeWithAttributes:@{NSFontAttributeName: f}].width > l.bounds.size.width + 0.5) problem = @"TRONCATO";
            for (NSString *w in problem ? @[] : [t componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]])
                if (w.length && [w sizeWithAttributes:@{NSFontAttributeName: f}].width > l.bounds.size.width + 0.5) { problem = @"PAROLA PIÙ LARGA DELL'ETICHETTA"; break; }
            NSCharacterSet *letters = [NSCharacterSet letterCharacterSet];
            for (NSUInteger i = 0; !problem && i < lines.count; i++) {
                NSRange r = lines[i].rangeValue;
                NSString *line = [[t substringWithRange:r] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if (lines.count > 1 && line.length > 0 && line.length <= 2 && [letters characterIsMember:[line characterAtIndex:0]]) problem = @"RIGA DI UNA-DUE LETTERE";
                if (i + 1 < lines.count && r.length && NSMaxRange(r) < t.length) {
                    unichar a = [t characterAtIndex:NSMaxRange(r) - 1], b = [t characterAtIndex:NSMaxRange(r)];
                    if ([letters characterIsMember:a] && [letters characterIsMember:b]) problem = @"PAROLA SPEZZATA";
                }
            }
            if (problem) [out addObject:VCF(@"%@ [%@] «%@» (%.0fx%.0f, %.1f pt)", problem, owner ?: @"?", [t stringByReplacingOccurrencesOfString:@"\n" withString:@" / "], l.bounds.size.width, l.bounds.size.height, l.font.pointSize)];
        }
    }
    // sovrapposizioni: due testi visibili fratelli che si coprono (area del testo davvero disegnato)
    NSMutableArray<UILabel *> *ls = [NSMutableArray array];
    for (UIView *v in root.subviews) if ([v isKindOfClass:[UILabel class]] && !v.hidden && v.alpha > 0.05 && ((UILabel *)v).text.length) [ls addObject:(UILabel *)v];
    for (NSUInteger i = 0; i < ls.count; i++) for (NSUInteger j = i + 1; j < ls.count; j++) {
        CGRect a = [ls[i] textRectForBounds:ls[i].bounds limitedToNumberOfLines:ls[i].numberOfLines], b = [ls[j] textRectForBounds:ls[j].bounds limitedToNumberOfLines:ls[j].numberOfLines];
        a = [ls[i] convertRect:a toView:root]; b = [ls[j] convertRect:b toView:root];
        CGRect x = CGRectIntersection(a, b);
        if (!CGRectIsNull(x) && x.size.width > 2 && x.size.height > 2)
            [out addObject:VCF(@"SOVRAPPOSTI [%@] «%@» / «%@»", owner ?: @"?", ls[i].text, ls[j].text)];
    }
    for (UIView *v in root.subviews) AuditText(v, owner, out, count);
}

- (void)debug:(NSString *)host query:(NSDictionary<NSString *, NSString *> *)q {
    if ([host isEqualToString:@"segnale"]) { _sigForced = q[@"n"] ? @([q[@"n"] integerValue]) : nil; _sigAt = -100; [self refresh]; return; }
    UIWindow *w = [UIApplication sharedApplication].keyWindow ?: self.view.window;      // anche con una schermata modale aperta
    UIViewController *top = self.presentedViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    UIView *root = [CtlSheet current].root ?: (top ? top.view : self.view);
    if ([host isEqualToString:@"shot"]) {
        UIGraphicsBeginImageContextWithOptions(w.bounds.size, YES, 1.0);
        [w drawViewHierarchyInRect:w.bounds afterScreenUpdates:YES];
        UIImage *img = UIGraphicsGetImageFromCurrentImageContext(); UIGraphicsEndImageContext();
        NSString *dir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"shots"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        [UIImagePNGRepresentation(img) writeToFile:[dir stringByAppendingFormat:@"/%@.png", q[@"name"] ?: @"shot"] atomically:YES];
        return;
    }
    if ([host isEqualToString:@"audit"]) {
        NSMutableArray *out = [NSMutableArray array]; NSInteger n = 0;
        AuditText(w, nil, out, &n);
        NSInteger nc = 0; AuditContrast(w, nil, out, &nc);
        SFLog(@"AUDIT %@ (%@): %ld testi, %ld contrasti, %lu problemi", q[@"name"] ?: @"", CtlLight ? @"chiaro" : @"scuro", (long)n, (long)nc, (unsigned long)out.count);
        for (NSString *o in out) SFLog(@"AUDIT   %@", o);
        return;
    }
    if ([host isEqualToString:@"splash"]) { if (q[@"off"]) [[self.view viewWithTag:7777] removeFromSuperview]; else [self showSplash:q[@"static"] != nil]; return; }
    if ([host isEqualToString:@"fitlog"]) { CtlFitLog = YES; _edBuilt = nil; [self refresh]; [self.view layoutIfNeeded]; CtlFitLog = NO; return; }
    // fake?v=<JSON> sovrappone valori allo stato del monitor (solo verifiche); fake?off toglie
    if ([host isEqualToString:@"fake"]) {
        id v = q[@"v"] ? [NSJSONSerialization JSONObjectWithData:[q[@"v"] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL] : nil;
        [_m applyDebugOverlay:q[@"off"] ? nil : CtlDict(v) ?: @{}]; return;
    }
    if ([host isEqualToString:@"theme"]) { CtlThemeSet([q[@"v"] isEqualToString:@"light"]); return; }      // theme?v=light|dark
    if ([host isEqualToString:@"thememenu"]) { [self themeMenu]; return; }
    if ([host isEqualToString:@"obs"]) { _obsForce = q[@"off"] == nil; [self refresh]; return; }      // sola osservazione finta
    if ([host isEqualToString:@"dae"]) { [_m applyDebugOverlay:@{@"layout": q[@"v"] ?: @"dae"}]; return; }
    // tx12demo[?v=<JSON dell'istantanea>][&t=testo della voce] finta trasmissione solo su questo controller (niente registro); tx12demo?off;
    // tx12an apre il responso; tx12reply?d=yes|no[&n=testo] risponde dal responso aperto
    if ([host isEqualToString:@"tx12demo"]) {
        if (q[@"off"]) { _tx12Demo = nil; [_tx12Rep close]; [self refresh]; return; }
        id v = q[@"v"] ? [NSJSONSerialization JSONObjectWithData:[q[@"v"] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL] : nil;
        NSMutableDictionary *d = [@{@"i": @(900000 + arc4random_uniform(90000)), @"w": @((long long)[[NSDate date] timeIntervalSince1970] - 75), @"tag": @"ecg12_tx",
            @"text": q[@"t"] ?: @"12 derivazioni trasmesso a Centrale Operativa (FC 78, interpretazione: *** STEMI ACUTO ***; ECG: STEMI inferiore; 12D delle 10:41)"} mutableCopy];
        if (CtlDict(v)) d[@"snap"] = v;
        _tx12Demo = d; _tx12Dismissed = -1; [self refresh]; return;
    }
    if ([host isEqualToString:@"tx12an"]) { [self tx12Analyze]; return; }
    // typetest?n=30: con il responso aperto, tastiera sul campo dell'indicazione e una lettera ogni 0,15 s; nel registro il tempo
    // di ogni battuta (inserimento + impaginazione) e il lavoro di refresh nel frattempo (numero, medio, massimo)
    if ([host isEqualToString:@"typetest"]) {
        UITextField *tf = [_tx12Rep noteField]; if (!tf) { SFLog(@"TYPETEST: responso non aperto"); return; }
        NSInteger n = q[@"n"] ? [q[@"n"] integerValue] : 30; NSString *name = q[@"name"] ?: @"";
        CtlTypeOld = q[@"old"] != nil;      // old=1: come prima (correzione automatica e refresh pieno)
        tf.autocorrectionType = CtlTypeOld ? UITextAutocorrectionTypeDefault : UITextAutocorrectionTypeNo;
        tf.spellCheckingType = CtlTypeOld ? UITextSpellCheckingTypeDefault : UITextSpellCheckingTypeNo;
        [tf becomeFirstResponder];
        CtlViewController *me = self;
        [self afterDelay:1.2 run:^{
            gRefN = 0; gRefSum = 0; gRefMax = 0;
            [me->_cprPanel debugMetro:@{@"lag": VCF(@"%.1f", n * 0.15 + 0.5), @"name": [@"typetest-" stringByAppendingString:name]}];
            __block NSInteger k = 0; __block double sum = 0, mx = 0; __block void (^step)(void); __block __weak void (^wstep)(void);
            step = ^{
                double t = CACurrentMediaTime();
                [tf insertText:@"a"]; [tf.window layoutIfNeeded]; [CATransaction flush];
                double d = CACurrentMediaTime() - t; sum += d; mx = MAX(mx, d);
                if (++k < n) { void (^s)(void) = wstep; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), s); }
                else {
                    SFLog(@"TYPETEST %@: %ld battute, media %.1f ms, max %.0f ms; refresh %ld volte, medio %.1f ms, max %.0f ms", name, (long)n, sum / n * 1000, mx * 1000,
                          (long)gRefN, gRefN ? gRefSum / gRefN * 1000 : 0, gRefMax * 1000);
                    tf.text = @""; [tf resignFirstResponder]; CtlTypeOld = NO;
                }
            };
            wstep = step; step();
        }];
        return;
    }
    if ([host isEqualToString:@"tx12reply"]) { [_tx12Rep debugReply:[q[@"d"] isEqualToString:@"no"] ? CtlTx12No : CtlTx12Yes note:q[@"n"] ?: @""]; return; }
    if ([host isEqualToString:@"logadd"]) { [self logQuick:q[@"k"] ?: @"note" text:q[@"t"] ?: @"prova" tag:q[@"tag"] key:q[@"t"] ?: @"prova"]; return; }
    if ([host isEqualToString:@"cmd"]) {        // comando qualsiasi al monitor: cmd?n=nome&v=<JSON del valore>
        id v = q[@"v"] ? [NSJSONSerialization JSONObjectWithData:[q[@"v"] dataUsingEncoding:NSUTF8StringEncoding] options:NSJSONReadingAllowFragments error:NULL] : nil;
        [_m command:q[@"n"] ?: @"" value:v]; return;
    }
    if ([host isEqualToString:@"forget"]) { [_m forgetMonitor]; return; }
    if ([host isEqualToString:@"cprpanel"]) { if (q[@"off"]) [_cprPanel close]; else [_cprPanel openIn:self.view]; return; }
    if ([host isEqualToString:@"metro"]) { [_cprPanel debugMetro:q]; return; }       // metronomo RCP: metro?open|off|rate=N|audio=1|taps=N|cont=1|send
    if ([host isEqualToString:@"fxpanel"]) {
        if (q[@"off"]) [_fxPanel close];
        else { if (q[@"tab"] || !_fxPanel.isOpen) [_fxPanel openIn:self.view tab:[q[@"tab"] integerValue]]; if (q[@"y"]) [_fxPanel scrollTo:[q[@"y"] doubleValue]]; [self refresh]; }
        return;
    }
    // storiasave = salva la sessione in Storia Sim (senza azzerare); storiaopen?i=N apre la N-esima salvata; storiapdf?i=N apre il
    // suo PDF; storiasync forza la sincronizzazione; debend apre il piano come dopo FINE SCENARIO (senza mandare end_scenario)
    if ([host isEqualToString:@"storiasave"]) {
        CtlViewController *me = self;
        [_m.storia save:[_m.storia buildRecord] done:^(NSDictionary *r) { SFLog(@"storia: salvata %@ pdf %@", r[@"id"], CtlDict(r[@"_local"])[@"pdf"]); me->_leftSig = nil; [me refresh]; }];
        return;
    }
    if ([host isEqualToString:@"storiaopen"]) { NSArray *l = [_m.storia list]; NSInteger i = [q[@"i"] integerValue]; if (i >= 0 && i < (NSInteger)l.count) [self openArchived:l[i]]; return; }
    if ([host isEqualToString:@"storiapdf"]) {
        NSArray *l = [_m.storia list]; NSInteger i = [q[@"i"] integerValue];
        if (i >= 0 && i < (NSInteger)l.count) {
            NSString *p = [_m.storia pdfPath:l[i]]; CtlViewController *me = self;
            if (p) [self openPdf:p]; else [_m.storia makePdf:l[i] done:^(NSString *path) { if (path) [me openPdf:path]; }];
        }
        return;
    }
    if ([host isEqualToString:@"storiasync"]) { [_m.storia sync:YES]; return; }
    if ([host isEqualToString:@"debend"]) { [self openDebrief:YES]; return; }
    // sala[?audio=1|0][&low=1|0][&off] apre/chiude il pannello «Sala»; salainfo scrive i contatori nel log
    if ([host isEqualToString:@"regia"]) { _forceRegia = q[@"off"] == nil; [self refresh]; return; }   // regia a schermo anche senza monitor (fotografie)
    if ([host isEqualToString:@"sala"]) {
        if (q[@"off"]) { [_sala stopAll]; _sel = @"hr"; [self refresh]; return; }
        if (q[@"low"]) { _sala.lowQuality = [q[@"low"] isEqualToString:@"1"]; [_sala restartVideo]; }
        _sel = @"sala"; [_sala retryVideo]; [self refresh];
        if (q[@"audio"]) [_sala setAudio:[q[@"audio"] isEqualToString:@"1"]];
        [self refresh]; return;
    }
    if ([host isEqualToString:@"sala"]) { [self openSala]; return; }          // come «Sala» nel menu del monitor (apre/chiude)
    if ([host isEqualToString:@"salainfo"]) {
        SFLog(@"sala: video %d %lld fotogrammi %.1f fps ritardo %lld ms · audio %d %lld byte livello %.2f · errori %@ / %@", _sala.videoOn, _sala.framesGot, _sala.fps, _sala.delayMs,
              _sala.audioOn, _sala.audioBytesGot, _sala.audioLevel, _sala.videoError, _sala.audioError);
        return;
    }
    if ([host isEqualToString:@"pairpreview"]) {      // schermata di associazione sopra la regia, solo per le fotografie
        [[self.view viewWithTag:7778] removeFromSuperview];
        if (!q[@"off"]) { CtlPairingView *pv = [[CtlPairingView alloc] initWithFrame:CGRectMake(0, 0, CTL_W, CTL_H) model:_m]; pv.tag = 7778; [self.view addSubview:pv]; [pv refresh]; }
        return;
    }
    if ([host isEqualToString:@"has"]) { id v = _m.state[q[@"k"] ?: @""]; SFLog(@"stato: %@ = %@", q[@"k"], v ? v : @"(assente)"); return; }
    if ([host isEqualToString:@"wallsend"]) { [_m sendWallClock:YES]; return; }
    if ([host isEqualToString:@"faults"]) { _faultsOpen = q[@"off"] == nil; _faultsMore = q[@"more"] != nil; [self rebuildKeepingScroll]; return; }
    if ([host isEqualToString:@"scroll"]) {
        for (UIView *v in _edBody.subviews) if ([v isKindOfClass:[UIScrollView class]]) [(UIScrollView *)v setContentOffset:CGPointMake(0, [q[@"y"] doubleValue]) animated:NO];
        for (UIView *v in _drugsPanel.subviews) if ([v isKindOfClass:[UIScrollView class]]) [(UIScrollView *)v setContentOffset:CGPointMake(0, [q[@"y"] doubleValue]) animated:NO];   // elenco dei farmaci in corso
        return;
    }
    if ([host isEqualToString:@"tree"]) {        // albero del corpo del pannello centrale (verifiche): classe, cornice, nascosto
        __block void (^walk)(UIView *, NSInteger); __block __weak void (^ww)(UIView *, NSInteger);
        walk = ^(UIView *v, NSInteger d) { SFLog(@"TREE %@%@ %@%@ a=%.2f %@", [@"" stringByPaddingToLength:d * 2 withString:@" " startingAtIndex:0], NSStringFromClass(v.class), NSStringFromCGRect(v.frame), v.hidden ? @" NASCOSTO" : @"", v.alpha, v.accessibilityIdentifier ?: @""); if (d < [q[@"d"] ?: @"3" integerValue]) for (UIView *x in v.subviews) ww(x, d + 1); };
        ww = walk; walk(_edBody.superview, 0); SFLog(@"TREE sel=%@ built=%@ dae=%@", _sel, _edBuilt, _daeMode); return;
    }
    if ([host isEqualToString:@"list"]) { NSMutableArray *a = [NSMutableArray array]; ListIds(root, a); SFLog(@"ID visibili: %@", [a componentsJoinedByString:@" "]); return; }
    if ([host isEqualToString:@"layout"]) { [_m command:@"set_layout" value:q[@"v"] ?: @"generic_icu"]; return; }
    if ([host isEqualToString:@"pin"]) { [_m submitPin:q[@"v"] ?: @""]; return; }
    if ([host isEqualToString:@"dismiss"] && [CtlSheet current]) { [[CtlSheet current] cancel]; return; }
    if ([host isEqualToString:@"dismiss"]) { [top.presentingViewController dismissViewControllerAnimated:NO completion:nil]; return; }
    UIView *v = q[@"id"] ? FindId(root, q[@"id"]) : nil;
    if (!v) { SFLog(@"debug %@: elemento \"%@\" non trovato", host, q[@"id"]); return; }
    // stesso controllo di un dito: l'elemento deve essere quello che riceve il tocco al suo centro
    CGPoint c = [v convertPoint:CGPointMake(CGRectGetMidX(v.bounds), CGRectGetMidY(v.bounds)) toView:v.window];
    UIView *hit = [v.window hitTest:c withEvent:nil];
    BOOL reach = hit == v || [hit isDescendantOfView:v];
    SFLog(@"debug %@ %@ %@", host, q[@"id"], reach ? @"ok" : VCF(@"COPERTO da %@ (%@)", NSStringFromClass(hit.class), hit.accessibilityIdentifier));
    if (!reach) return;
    if ([host isEqualToString:@"sw"] && [v isKindOfClass:[CtlSensorTile class]]) [self sensorSet:(CtlSensorTile *)v on:[q[@"on"] boolValue]];
    else if ([host isEqualToString:@"tap"] && [v isKindOfClass:[UIControl class]]) [(UIControl *)v sendActionsForControlEvents:UIControlEventTouchUpInside];
    else if ([host isEqualToString:@"seg"] && [v isKindOfClass:[CtlTabs class]]) { ((CtlTabs *)v).selectedSegmentIndex = [q[@"i"] integerValue]; [(UIControl *)v sendActionsForControlEvents:UIControlEventValueChanged]; }
    else if ([host isEqualToString:@"seg"] && [v isKindOfClass:[UISegmentedControl class]]) { ((UISegmentedControl *)v).selectedSegmentIndex = [q[@"i"] integerValue]; [(UIControl *)v sendActionsForControlEvents:UIControlEventValueChanged]; }
    else if ([host isEqualToString:@"sw"] && [v isKindOfClass:[UISwitch class]]) { [(UISwitch *)v setOn:[q[@"on"] boolValue] animated:YES]; [(UIControl *)v sendActionsForControlEvents:UIControlEventValueChanged]; }
    else if ([host isEqualToString:@"val"] && [v isKindOfClass:[CtlParamRow class]]) [(CtlParamRow *)v debugSet:[q[@"v"] doubleValue]];
    else if ([host isEqualToString:@"text"] && [v respondsToSelector:@selector(setText:)]) { [(UITextField *)v setText:q[@"v"] ?: @""]; if ([v isKindOfClass:[UIControl class]]) [(UIControl *)v sendActionsForControlEvents:UIControlEventEditingChanged]; }
}
@end
