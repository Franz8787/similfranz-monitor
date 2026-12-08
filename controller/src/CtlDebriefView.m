// similFranz Controller — "Piano di debriefing". Portato da CtlDebriefView.kt (Android), che era a sua volta il porting di
// questo file: si aggiungono «Squadra ed esito» (Storia Sim), metriche RCP, allarmi, trend, fine scenario, orari corretti,
// debriefing scollegato (istantanea di fine) e simulazioni salvate (sola lettura, PDF, eliminazione).
#import "CtlDebriefView.h"
#import "CtlModel.h"
#import "CtlUI.h"
#import "CtlStoria.h"
#import "CtlTrend.h"
#import "CtlSheet.h"
#import "CtlPdfViewer.h"
#import <QuartzCore/QuartzCore.h>

NSString *CtlLogKindName(NSString *k) {
    return @{@"phase": @"SCENARIO", @"patient": @"PAZIENTE", @"monitor": @"MONITOR", @"electric": @"ELETTRICA", @"timer": @"TIMER", @"action": @"AZIONE",
             @"drug": @"FARMACO", @"plus": @"PUNTO DI FORZA", @"minus": @"DA DISCUTERE", @"note": @"NOTA", @"alarm": @"ALLARME"}[k ?: @""] ?: @"NOTA";
}
UIColor *CtlLogKindColor(NSString *k) {
    return @{@"phase": CTL_TINT, @"patient": CTL_INK2, @"monitor": CTL_SPO2, @"electric": CTL_ORANGE, @"timer": CTL_INK3, @"action": CTL_GREEN,
             @"drug": CTL_TEMP, @"plus": CTL_GREEN, @"minus": CTL_RED, @"note": CTL_YELLOW, @"alarm": CTL_RED}[k ?: @""] ?: CTL_INK2;
}
// 05/12: tempi critici IRC 2025 — segni di stato (vedi CtlDebriefView.h)
UIColor *CtlCritColor(NSString *st, BOOL print) {
    if ([st isEqual:@"ok"]) return print ? [UIColor colorWithRed:0.18 green:0.49 blue:0.20 alpha:1] : CTL_GREEN;
    if ([st isEqual:@"out"]) return print ? [UIColor colorWithRed:0.78 green:0.16 blue:0.16 alpha:1] : CTL_RED;
    if ([st isEqual:@"discuss"] || [st isEqual:@"verify"]) return print ? [UIColor colorWithRed:0.80 green:0.55 blue:0.0 alpha:1] : CTL_AMBER;
    return print ? [UIColor colorWithRed:0.42 green:0.46 blue:0.52 alpha:1] : CTL_INK3;
}
NSString *CtlCritStatusText(NSDictionary *row) {
    NSString *t = [row[@"status_text"] isKindOfClass:[NSString class]] ? row[@"status_text"] : nil;
    return t ?: (@{@"ok": @"ok", @"out": @"fuori obiettivo", @"discuss": @"da discutere", @"verify": @"da verificare", @"none": @"non rilevato", @"info": @"dato"}[row[@"status"] ?: @""] ?: @"—");
}
void CtlCritMarkDraw(NSString *st, CGRect r, BOOL print) {
    UIColor *c = CtlCritColor(st, print), *ink = print || CtlLight ? CTL_ON_DARK : CTL_ON_LIGHT;      // nel chiaro i colori dei criteri sono scuri: testo bianco
    CGFloat w = r.size.width, x = r.origin.x, y = r.origin.y, lw = MAX(1.2, w * 0.13);
    UIBezierPath *p;
    if ([st isEqual:@"ok"]) {
        [c setFill]; [[UIBezierPath bezierPathWithOvalInRect:r] fill];
        p = [UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(x + w * 0.27, y + w * 0.53)]; [p addLineToPoint:CGPointMake(x + w * 0.44, y + w * 0.70)]; [p addLineToPoint:CGPointMake(x + w * 0.74, y + w * 0.33)];
        p.lineWidth = lw; p.lineCapStyle = kCGLineCapRound; p.lineJoinStyle = kCGLineJoinRound; [ink setStroke]; [p stroke];
    } else if ([st isEqual:@"out"]) {
        [c setFill]; [[UIBezierPath bezierPathWithRoundedRect:CGRectInset(r, w * 0.04, w * 0.04) cornerRadius:w * 0.14] fill];
        p = [UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(x + w * 0.31, y + w * 0.31)]; [p addLineToPoint:CGPointMake(x + w * 0.69, y + w * 0.69)];
        [p moveToPoint:CGPointMake(x + w * 0.69, y + w * 0.31)]; [p addLineToPoint:CGPointMake(x + w * 0.31, y + w * 0.69)];
        p.lineWidth = lw; p.lineCapStyle = kCGLineCapRound; [ink setStroke]; [p stroke];
    } else if ([st isEqual:@"discuss"] || [st isEqual:@"verify"]) {
        p = [UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(x + w / 2, y)]; [p addLineToPoint:CGPointMake(x + w, y + w / 2)]; [p addLineToPoint:CGPointMake(x + w / 2, y + w)]; [p addLineToPoint:CGPointMake(x, y + w / 2)]; [p closePath];
        [c setFill]; [p fill];
        UIFont *f = [UIFont boldSystemFontOfSize:w * 0.58]; NSString *q = @"?";
        CGSize sz = [q sizeWithAttributes:@{NSFontAttributeName: f}];
        [q drawAtPoint:CGPointMake(x + (w - sz.width) / 2, y + (w - sz.height) / 2) withAttributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: ink}];
    } else if ([st isEqual:@"info"]) {
        p = [UIBezierPath bezierPathWithRect:CGRectInset(r, w * 0.2, w * 0.2)]; p.lineWidth = MAX(1, w * 0.08); [c setStroke]; [p stroke];
        [c setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x + w * 0.42, y + w * 0.42, w * 0.16, w * 0.16)] fill];
    } else {
        p = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(r, w * 0.08, w * 0.08)]; p.lineWidth = MAX(1, w * 0.09); [c setStroke]; [p stroke];
        p = [UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(x + w * 0.3, y + w / 2)]; [p addLineToPoint:CGPointMake(x + w * 0.7, y + w / 2)]; p.lineWidth = MAX(1, w * 0.1); [p stroke];
    }
}
@interface CtlCritMark : UIView
@property (nonatomic, copy) NSString *status;
@end
@implementation CtlCritMark
- (void)drawRect:(CGRect)rect { CtlCritMarkDraw(self.status, self.bounds, NO); }
@end

// colori delle metriche RCP secondo ERC. Pausa (pre o post scarica): verde ≤ 5 s, giallo ≤ 10 s, rosso oltre.
// Frazione di compressione (IRC/ERC 2025: almeno 60 %, da massimizzare): verde ≥ 60 %, rosso sotto.
static UIColor *PauseColor(double s) { return s <= 5 ? CTL_GREEN : (s <= 10 ? CTL_YELLOW : CTL_RED); }
static UIColor *CcfColor(double p) { return p >= 60 ? CTL_GREEN : CTL_RED; }
static NSArray<NSString *> *Roles(void) { return @[@"Medico", @"Infermiere", @"OTAS"]; }      // solo tre ruoli (decisione dell'utente)

static id NN(id v) { return v == [NSNull null] ? nil : v; }
static NSInteger DInt(id v) { v = NN(v); return ([v isKindOfClass:[NSNumber class]] || [v isKindOfClass:[NSString class]]) ? [v integerValue] : 0; }
static NSString *DObj(id v) {
    v = NN(v); if (!v) return @"";
    if ([v isKindOfClass:[NSNumber class]]) { double d = [v doubleValue]; return d == floor(d) ? [NSString stringWithFormat:@"%lld", (long long)d] : [v description]; }
    return [v description];
}
static NSString *DStr(id v) { v = NN(v); return [v isKindOfClass:[NSString class]] ? v : nil; }
static NSArray *DArr(id v) { v = NN(v); return [v isKindOfClass:[NSArray class]] ? v : nil; }
static NSDictionary *DDict(id v) { v = NN(v); return [v isKindOfClass:[NSDictionary class]] ? v : nil; }
static NSNumber *DNum(id v) { v = NN(v); return [v isKindOfClass:[NSNumber class]] ? v : nil; }
static BOOL Blank(NSString *s) { return [[s ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length] == 0; }
static NSString *MMSS(NSInteger s) { return [NSString stringWithFormat:@"%02ld:%02ld", (long)(s / 60), (long)(s % 60)]; }
static NSString *Span(id v) {          // durata leggibile: "12 s", "1 min 05 s"
    v = NN(v); if (![v isKindOfClass:[NSNumber class]]) return @"—";
    NSInteger s = [v integerValue];
    return s < 60 ? [NSString stringWithFormat:@"%ld s", (long)s] : [NSString stringWithFormat:@"%ld min %02ld s", (long)s / 60, (long)s % 60];
}
static NSString *WallText(NSNumber *epoch) {
    if (!epoch || epoch.doubleValue <= 0) return @"";
    static NSDateFormatter *f; static dispatch_once_t once;
    dispatch_once(&once, ^{ f = [NSDateFormatter new]; f.dateFormat = @"HH:mm:ss"; });
    return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:epoch.doubleValue]];
}
// voce del registro scritta dal cuore per un malfunzionamento simulato
static BOOL IsFaultEntry(NSDictionary *d) {
    NSString *t = [(DStr(d[@"text"]) ?: @"") lowercaseString];
    return [t hasPrefix:@"malfunzionamento simulato"] || [t containsString:@"(malfunzionamento simulato)"] || [t containsString:@"batteria esaurita"];
}
static NSString *ScenPhase(NSDictionary *st) {
    if (!st) return @"running";
    if (DStr(st[@"scenario_phase"])) return st[@"scenario_phase"];
    return [st[@"scenario_ended"] isEqual:@YES] ? @"ended" : ([st[@"simulation_running"] isEqual:@NO] ? @"paused" : @"running");
}
static NSString *ClockHint(CtlModel *m) {
    if (!m.controllerClockWrong) return @"";
    return [NSString stringWithFormat:@"L'ora di questo iPad sembra sbagliata (anno %ld): imposta data e ora (Impostazioni › Generali › Data e ora)",
            (long)[[NSCalendar currentCalendar] component:NSCalendarUnitYear fromDate:[NSDate date]]];
}
static NSString *SessLine(NSDictionary *m, double off) {      // off = scarto dell'orologio del monitor
    static NSDateFormatter *f; static dispatch_once_t once;
    dispatch_once(&once, ^{ f = [NSDateFormatter new]; f.dateFormat = @"d MMM HH:mm"; f.locale = [NSLocale localeWithLocaleIdentifier:@"it_IT"]; });
    NSString *t = DStr(m[@"title"]) ?: @""; if (t.length > 26) t = [[t substringToIndex:25] stringByAppendingString:@"…"];
    return [NSString stringWithFormat:@"%@ · %@ · %@", [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:[DNum(m[@"w"]) doubleValue] + off]], t, MMSS(DInt(m[@"duration_s"]))];
}

#pragma mark - Cella della cronologia

@interface CtlDebriefCell : UITableViewCell
@property (nonatomic, strong) UILabel *time, *wall, *kind, *body, *pre, *post;
@end
@implementation CtlDebriefCell
- (instancetype)initWithStyle:(UITableViewCellStyle)st reuseIdentifier:(NSString *)rid {
    if ((self = [super initWithStyle:st reuseIdentifier:rid])) {
        self.backgroundColor = [UIColor clearColor]; self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.userInteractionEnabled = NO;       // sola lettura: il tocco va all'elenco, che scorre
        self.separatorInset = UIEdgeInsetsZero; self.layoutMargins = UIEdgeInsetsZero; self.preservesSuperviewLayoutMargins = NO;
        // sotto il timer di scenario l'orario (hh:mm:ss); a destra le pause pre/post delle righe RCP
        _time = CtlLabel(CGRectMake(16, 3, 66, 22), @"", 17, YES, CTL_INK); _time.font = CtlDigits(17, YES); [self.contentView addSubview:_time];
        _wall = CtlLabel(CGRectMake(16, 25, 66, 16), @"", 11, NO, CTL_INK3); _wall.font = CtlDigits(11, NO); [self.contentView addSubview:_wall];
        CGFloat bx = CTL_W - 32 - 24 - 2 * 112 - 8;
        _pre = CtlLabel(CGRectMake(bx, 9, 112, 28), @"", 14, YES, CTL_INK); _pre.textAlignment = NSTextAlignmentCenter; _pre.layer.cornerRadius = 6; _pre.layer.borderWidth = 1.5; _pre.clipsToBounds = YES; [self.contentView addSubview:_pre];
        _post = CtlLabel(CGRectMake(bx + 120, 9, 112, 28), @"", 14, YES, CTL_INK); _post.textAlignment = NSTextAlignmentCenter; _post.layer.cornerRadius = 6; _post.layer.borderWidth = 1.5; _post.clipsToBounds = YES; [self.contentView addSubview:_post];
        _kind = CtlLabel(CGRectMake(88, 12, 128, 20), @"", 10.5, YES, CTL_INK); _kind.textAlignment = NSTextAlignmentCenter; _kind.layer.cornerRadius = 5; _kind.layer.borderWidth = 1; [self.contentView addSubview:_kind];
        _body = CtlLabel(CGRectMake(230, 0, CTL_W - 32 - 230 - 24, 44), @"", 16, NO, CTL_INK); _body.numberOfLines = 2; [self.contentView addSubview:_body];
    }
    return self;
}
@end

#pragma mark - Campo di testo (Squadra ed esito)

@interface CtlDebField : UITextField <UITextFieldDelegate>
@property (nonatomic) NSInteger maxLen;
@property (nonatomic, copy) void (^changed)(NSString *t);
@end
@implementation CtlDebField
- (CGRect)textRectForBounds:(CGRect)b { return CGRectInset(b, 10, 0); }
- (CGRect)editingRectForBounds:(CGRect)b { return CGRectInset(b, 10, 0); }
- (CGRect)placeholderRectForBounds:(CGRect)b { return CGRectInset(b, 10, 0); }
- (BOOL)textField:(UITextField *)tf shouldChangeCharactersInRange:(NSRange)r replacementString:(NSString *)s {
    return self.maxLen <= 0 || (NSInteger)(tf.text.length - r.length + s.length) <= self.maxLen;
}
- (BOOL)textFieldShouldReturn:(UITextField *)tf { [tf resignFirstResponder]; return YES; }
- (void)edited { if (self.changed) self.changed(self.text ?: @""); }
@end

#pragma mark -

@interface CtlDebriefView () <UITableViewDataSource, UITableViewDelegate>
@end

@implementation CtlDebriefView {
    CtlModel *_m; NSDictionary *_archive;
    UITableView *_table; UIView *_tiles, *_card; UISegmentedControl *_filter; UILabel *_empty, *_err, *_clockHint;
    NSArray<NSDictionary *> *_rows; CtlButton *_clear, *_sessBtn, *_pdfBtn; NSTimeInterval _clearArmed; NSUInteger _shown;
    NSString *_sig; NSInteger _viewSession; NSArray<NSDictionary *> *_pastEntries; NSDictionary *_pastSummary;      // 0 = sessione corrente (dal vivo)
    NSString *_pendingNotice;
    CtlScrollView *_teamScroll; CtlDebField *_titleField; UILabel *_titleHint, *_dateL;
    NSMutableArray<UITextField *> *_teamFields; NSInteger _removeArmed; double _removeUntil;
    CtlTrendGraph *_trendG; CtlScrollView *_trendT; UIView *_trendH; NSArray *_trendLive; double _trendLiveAt;
    CGFloat _kbTop;
    CtlScrollView *_critScroll; NSDictionary *_critShown;      // 05/12: segmento «Tempi critici»
}
- (instancetype)initWithModel:(CtlModel *)model { return [self initWithModel:model record:nil]; }
- (instancetype)initWithModel:(CtlModel *)model record:(NSDictionary *)archive {
    if ((self = [super initWithNibName:nil bundle:nil])) { _m = model; _archive = [archive copy]; _teamFields = [NSMutableArray array]; _removeArmed = -1; _trendLiveAt = -100; _kbTop = CTL_H; }
    return self;
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (CtlStoria *)st { return _m.storia; }
// aperto da FINE SCENARIO i dati vengono dall'istantanea di fine: il piano resta completo anche con l'iPad scollegato
- (NSDictionary *)snap { return (_fromEnd && !_archive && _viewSession == 0) ? _m.endSnap : nil; }
- (BOOL)offline { return !_archive && _m.stage != CtlStageReady; }
- (void)notice:(NSString *)t { if (self.isViewLoaded) { _err.text = t ?: @""; _err.textColor = CTL_YELLOW; } else _pendingNotice = [t copy]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = CTL_BG;
    CGFloat W = CTL_W;
    __weak CtlDebriefView *me = self;
    CtlButton *close = [CtlButton buttonWithTitle:@"Chiudi" style:CtlButtonQuiet color:nil frame:CGRectMake(16, 12, 110, 40) target:self action:@selector(close)];
    close.maxLines = 1; close.accessibilityIdentifier = @"deb.close"; [self.view addSubview:close];
    [self.view addSubview:CtlLabel(CGRectMake(142, 12, 230, 40), @"Piano di debriefing", 24, YES, CTL_INK)];
    // quale simulazione si sta guardando: quella in corso oppure una precedente
    _sessBtn = [CtlButton buttonWithTitle:@"Sessione" style:CtlButtonTinted color:CTL_TINT frame:CGRectMake(384, 12, W - 384 - 16 - 210 - 24, 40) target:self action:@selector(pickSession)];
    _sessBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; _sessBtn.maxLines = 1; _sessBtn.accessibilityIdentifier = @"deb.session"; [self.view addSubview:_sessBtn];
    _sessBtn.hidden = _archive != nil;
    _err = CtlLabel(CGRectMake(142, 44, W - 142 - 16 - 210 - 24, 18), @"", 12, YES, CTL_RED); _err.adjustsFontSizeToFitWidth = YES; _err.minimumScaleFactor = 0.8; [self.view addSubview:_err];
    // sotto, discreto, l'orologio dell'iPad sbagliato (gli orari delle voci verrebbero da lì)
    _clockHint = CtlLabel(CGRectMake(142, 44, W - 142 - 16 - 210 - 24, 18), @"", 11, NO, CTL_YELLOW); _clockHint.adjustsFontSizeToFitWidth = YES; _clockHint.minimumScaleFactor = 0.75;
    _clockHint.accessibilityIdentifier = @"deb.clockhint"; [self.view addSubview:_clockHint];
    _clear = [CtlButton buttonWithTitle:@"Svuota il registro" style:CtlButtonTinted color:CTL_RED frame:CGRectMake(W - 16 - 210, 12, 210, 40) target:self action:@selector(clearLog)];
    _clear.titleLabel.font = [UIFont systemFontOfSize:CtlFS(14)]; _clear.maxLines = 1; _clear.accessibilityIdentifier = @"deb.clear"; [_clear setIcon:@"trash" above:NO]; [self.view addSubview:_clear];
    // simulazione salvata: titolo e dati al posto della sessione; «Apri il PDF» ed «Elimina» (due tocchi) al posto di «Svuota il registro»
    if (_archive) {
        _clear.frame = CGRectMake(W - 16 - 130, 12, 130, 40); [_clear setTitle:@"Elimina" forState:UIControlStateNormal]; _clear.accessibilityIdentifier = @"deb.delete";
        _pdfBtn = [CtlButton buttonWithTitle:@"Apri il PDF" style:CtlButtonFilled color:CTL_TINT frame:CGRectMake(W - 16 - 130 - 10 - 160, 12, 160, 40) target:nil action:nil];
        _pdfBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; _pdfBtn.maxLines = 1; _pdfBtn.accessibilityIdentifier = @"deb.pdf"; [_pdfBtn setIcon:@"doc" above:NO];
        _pdfBtn.onTap = ^{ [me openPdf]; }; [self.view addSubview:_pdfBtn];
        CGFloat aw = W - 384 - 16 - 130 - 10 - 160 - 16;
        UILabel *t = CtlLabel(CGRectMake(384, 8, aw, 26), DStr(_archive[@"title"]) ?: @"Simulazione", 19, YES, CTL_INK); t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.7;
        t.accessibilityIdentifier = @"deb.archtitle"; [self.view addSubview:t];
        NSUInteger nTeam = DArr(_archive[@"team"]).count;
        UILabel *sub = CtlLabel(CGRectMake(384, 33, aw, 16), [NSString stringWithFormat:@"Storia Sim · %@ · durata %@ · %@", DStr(_archive[@"date_text"]) ?: @"", MMSS(DInt(_archive[@"duration_s"])),
            nTeam == 1 ? @"1 partecipante" : [NSString stringWithFormat:@"%lu partecipanti", (unsigned long)nTeam]], 12, NO, CTL_INK2);
        sub.adjustsFontSizeToFitWidth = YES; sub.minimumScaleFactor = 0.8; [self.view addSubview:sub];
        _err.frame = CGRectMake(142, 50, 230, 14); _clockHint.hidden = YES;
    }
    _tiles = [[UIView alloc] initWithFrame:CGRectMake(16, 64, W - 32, 196)]; [self.view addSubview:_tiles];
    // primo segmento «Squadra ed esito» (titolo, data e ora, partecipanti con ruolo ed esito)
    _filter = [[UISegmentedControl alloc] initWithItems:@[@"Squadra ed esito", @"Punti chiave", @"Partecipanti", @"Terapia elettrica", @"Farmaci", @"Istruttore", @"Debriefing", @"Tutto", @"Allarmi", @"Trend", @"Tempi critici"]];
    _filter.frame = CGRectMake(16, 270, W - 32, 34); _filter.tintColor = CTL_TINT;
    [_filter setTitleTextAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:CtlFS(11)]} forState:UIControlStateNormal];
    _filter.selectedSegmentIndex = _startAll ? 7 : (_archive ? 0 : 1); _filter.accessibilityIdentifier = @"deb.filter";
    [_filter addTarget:self action:@selector(filterChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_filter];
    _card = CtlCard(CGRectMake(16, 314, W - 32, CTL_H - 314 - 16)); _card.clipsToBounds = YES; [self.view addSubview:_card];
    _table = [[UITableView alloc] initWithFrame:_card.bounds style:UITableViewStylePlain];
    _table.backgroundColor = [UIColor clearColor]; _table.separatorColor = CTL_LINE; _table.rowHeight = 46; _table.dataSource = self; _table.delegate = self;
    _table.separatorInset = UIEdgeInsetsZero; _table.layoutMargins = UIEdgeInsetsZero; _table.cellLayoutMarginsFollowReadableWidth = NO;
    _table.indicatorStyle = CTL_SCROLL_IND; _table.accessibilityIdentifier = @"deb.table";
    [_table registerClass:[CtlDebriefCell class] forCellReuseIdentifier:@"c"];
    [_card addSubview:_table];
    // segmento «Trend»: grafico e tabella a passo 1 min (dal record, dall'istantanea di fine o dal vivo)
    _trendG = [[CtlTrendGraph alloc] initWithFrame:CGRectMake(12, 12, _card.bounds.size.width - 24, 250)]; _trendG.hidden = YES; [_card addSubview:_trendG];
    _trendT = [[CtlScrollView alloc] initWithFrame:CGRectMake(12, 290, _card.bounds.size.width - 24, _card.bounds.size.height - 302)]; _trendT.hidden = YES; _trendT.indicatorStyle = CTL_SCROLL_IND; [_card addSubview:_trendT];
    _trendH = [[UIView alloc] initWithFrame:CGRectMake(12, 268, _card.bounds.size.width - 24, 18)]; _trendH.hidden = YES; [_card addSubview:_trendH];
    _empty = CtlLabel(CGRectInset(_card.bounds, 40, 40), @"", 16, NO, CTL_INK3); _empty.numberOfLines = 0; _empty.textAlignment = NSTextAlignmentCenter; _empty.userInteractionEnabled = NO; [_card addSubview:_empty];
    _teamScroll = [[CtlScrollView alloc] initWithFrame:_card.bounds]; _teamScroll.indicatorStyle = CTL_SCROLL_IND; _teamScroll.hidden = YES;
    _teamScroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag; _teamScroll.accessibilityIdentifier = @"deb.team"; [_card addSubview:_teamScroll];
    _critScroll = [[CtlScrollView alloc] initWithFrame:_card.bounds]; _critScroll.indicatorStyle = CTL_SCROLL_IND; _critScroll.hidden = YES;
    _critScroll.accessibilityIdentifier = @"deb.crit"; [_card addSubview:_critScroll];
    if (_pendingNotice) [self notice:_pendingNotice];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(kbShow:) name:UIKeyboardWillShowNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(kbHide:) name:UIKeyboardWillHideNotification object:nil];
    [self reload];
}
- (void)filterChanged { [self endEditingAll]; [self reloadRows]; }

// aperto da FINE SCENARIO si sceglie se salvare; poi la regia azzera lo scenario
- (void)close {
    [self endEditingAll]; [self unlift];
    if (_archive || !_fromEnd) { [self dismissViewControllerAnimated:YES completion:nil]; return; }
    NSInteger n = 0;
    for (NSDictionary *p in self.st.team) if (!Blank(DStr(p[@"name"])) || !Blank(DStr(p[@"role"])) || !Blank(DStr(p[@"achieved"])) || !Blank(DStr(p[@"reinforce"]))) n++;
    // il testo dice che cosa succederà davvero. Senza monitor: salvataggio qui (PDF compreso) e azzeramento al rientro.
    NSString *ph = ScenPhase(_m.state);
    BOOL resumed = !self.offline && _m.state && ([ph isEqualToString:@"running"] || [ph isEqualToString:@"ready"]);
    NSString *tail = self.offline ? @"Il monitor ora non è raggiungibile: la simulazione si salva su questo iPad (PDF compreso) e il monitor si azzera da solo quando torni nella sala di simulazione."
        : (resumed ? @"Sul monitor la simulazione non è più «terminata» (ripresa o già azzerata): non verrà azzerata."
                   : @"Dopo «Salva in Storia Sim» o «Non salvare» lo scenario si azzera da solo: parametri, sonde, contatori e orologio tornano all'inizio e il monitor si spegne.");
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Chiudere il piano di debriefing?"
        message:[NSString stringWithFormat:@"«%@» · %@.\n\n%@", [self.st title], n == 1 ? @"1 partecipante" : [NSString stringWithFormat:@"%ld partecipanti", (long)n], tail]
        preferredStyle:UIAlertControllerStyleAlert];
    __weak CtlDebriefView *me = self;
    [a addAction:[UIAlertAction actionWithTitle:@"Resta nel debriefing" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Non salvare" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { [me finishEnd:NO]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Salva in Storia Sim" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [me finishEnd:YES]; }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)finishEnd:(BOOL)save {
    if (save) [self.st save:[self.st buildRecord] done:nil];          // prima dell'azzeramento: il registro della sessione è ancora questo
    [self.st clearDraft];
    void (^cb)(BOOL) = self.onEndChoice;
    [self dismissViewControllerAnimated:YES completion:^{ if (cb) cb(save); }];
}

#pragma mark - Simulazione salvata

- (void)openPdf {
    NSDictionary *a = _archive; if (!a) return;
    NSString *p = [self.st pdfPath:a];
    if (p) { [self presentViewController:[[CtlPdfViewer alloc] initWithPath:p] animated:YES completion:nil]; return; }
    [_pdfBtn setTitle:@"Creo il PDF…" forState:UIControlStateNormal];
    __weak CtlDebriefView *me = self;
    NSDictionary *rec = [self.st load:DStr(a[@"id"])] ?: a;
    [self.st makePdf:rec done:^(NSString *path) {
        CtlDebriefView *s = me; if (!s) return;
        [s->_pdfBtn setTitle:@"Apri il PDF" forState:UIControlStateNormal];
        if (path) [s presentViewController:[[CtlPdfViewer alloc] initWithPath:path] animated:YES completion:nil];
        else [s notice:s.st.status ?: @"PDF non creato"];
    }];
}
- (void)deleteArchived {
    NSString *ident = DStr(_archive[@"id"]); if (!ident) return;
    if (CACurrentMediaTime() < _clearArmed) {
        _clearArmed = 0;
        [self.st remove:ident];
        void (^cb)(void) = self.onDeleted;
        [self dismissViewControllerAnimated:YES completion:^{ if (cb) cb(); }];
        return;
    }
    _clearArmed = CACurrentMediaTime() + 4;
    [_clear setTitle:@"Tocca di nuovo" forState:UIControlStateNormal]; [_clear setStyle:CtlButtonFilled color:CTL_RED];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (CACurrentMediaTime() >= self->_clearArmed) { [self->_clear setTitle:@"Elimina" forState:UIControlStateNormal]; [self->_clear setStyle:CtlButtonTinted color:CTL_RED]; }
    });
}

#pragma mark - Squadra ed esito

// la tastiera copre la metà bassa: il piano sale finché il campo in uso resta sopra la tastiera
- (void)kbShow:(NSNotification *)n {
    CGRect r = [self.view.window convertRect:[n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue] toView:nil];
    _kbTop = CTL_H - MIN(r.size.height, r.size.width);
    for (UITextField *f in _teamFields) if (f.isFirstResponder) [self lift:f];
}
- (void)kbHide:(NSNotification *)n { _kbTop = CTL_H; [self unlift]; }
- (void)lift:(UIView *)v {
    CGFloat top = _kbTop < CTL_H ? _kbTop : 400;
    CGPoint p = [v convertPoint:CGPointMake(0, v.bounds.size.height) toView:self.view];
    CGFloat bottom = p.y + self.view.frame.origin.y;                       // in coordinate della finestra
    CGFloat up = MAX(0, bottom + 12 - top);
    CGRect f = self.view.frame;
    if (up > 0 && f.origin.y != -up) [UIView animateWithDuration:0.2 animations:^{ self.view.frame = CGRectMake(0, -up, f.size.width, f.size.height); }];
}
- (void)unlift { CGRect f = self.view.frame; if (f.origin.y != 0) [UIView animateWithDuration:0.2 animations:^{ self.view.frame = CGRectMake(0, 0, f.size.width, f.size.height); }]; }
- (void)endEditingAll { [self.view endEditing:YES]; }
- (BOOL)anyEditing { for (UITextField *f in _teamFields) if (f.isFirstResponder) return YES; return NO; }

- (CtlDebField *)field:(CGRect)f text:(NSString *)text placeholder:(NSString *)ph maxLen:(NSInteger)maxLen ident:(NSString *)ident changed:(void (^)(NSString *))changed {
    CtlDebField *t = [[CtlDebField alloc] initWithFrame:f];
    t.delegate = t; t.maxLen = maxLen; t.changed = changed;
    t.backgroundColor = CTL_CARD; t.textColor = CTL_INK; t.font = [UIFont systemFontOfSize:CtlFS(16)]; t.layer.cornerRadius = 8; t.tintColor = CTL_TINT;
    t.attributedPlaceholder = [[NSAttributedString alloc] initWithString:ph attributes:@{NSForegroundColorAttributeName: CTL_INK3}];
    t.autocapitalizationType = UITextAutocapitalizationTypeSentences; t.returnKeyType = UIReturnKeyDone; t.keyboardAppearance = CTL_KEYBOARD;
    t.text = text; t.accessibilityIdentifier = ident;
    [t addTarget:t action:@selector(edited) forControlEvents:UIControlEventEditingChanged];
    [t addTarget:self action:@selector(fieldBegan:) forControlEvents:UIControlEventEditingDidBegin];
    [_teamFields addObject:t];
    return t;
}
- (void)fieldBegan:(UITextField *)t { if (_kbTop < CTL_H) [self lift:t]; }

- (NSString *)dateNow { NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"dd/MM/yyyy HH:mm"; return [f stringFromDate:[NSDate date]]; }

- (void)buildTeam {
    CGFloat keep = _teamScroll.contentOffset.y;
    for (UIView *v in [_teamScroll.subviews copy]) [v removeFromSuperview];
    [_teamFields removeAllObjects]; _titleField = nil; _titleHint = nil; _dateL = nil;
    CGFloat CWc = _card.bounds.size.width;
    __weak CtlDebriefView *me = self;
    BOOL ro = _archive != nil;
    CtlStoria *st = self.st;
    // un tocco fuori dai campi chiude la tastiera e riporta giù il piano
    UIControl *bg = [[UIControl alloc] initWithFrame:CGRectMake(0, 0, CWc, 2000)]; [bg addTarget:self action:@selector(bgTapped) forControlEvents:UIControlEventTouchUpInside]; [_teamScroll addSubview:bg];
    CGFloat y = 14, dw = 300, fw = CWc - 32 - dw - 16;
    [_teamScroll addSubview:CtlLabel(CGRectMake(16, y, fw, 14), @"TITOLO DELLA SIMULAZIONE", 10.5, YES, CTL_INK2)];
    [_teamScroll addSubview:CtlLabel(CGRectMake(CWc - 16 - dw, y, dw, 14), @"DATA E ORA", 10.5, YES, CTL_INK2)];
    y += 18;
    if (ro) {
        UILabel *t = CtlLabel(CGRectMake(16, y, fw, 40), DStr(_archive[@"title"]) ?: @"", 22, YES, CTL_INK); t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.6; [_teamScroll addSubview:t];
    } else {
        CtlDebField *tf = [self field:CGRectMake(16, y, fw, 42) text:st.draftTitle ?: [st autoTitle] placeholder:@"Titolo della simulazione" maxLen:80 ident:@"deb.title" changed:^(NSString *tx) {
            CtlDebriefView *s = me; if (!s) return;
            NSString *t = [tx stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            st.draftTitle = (!t.length || [t isEqualToString:[st autoTitle]]) ? nil : tx; [st saveDraft];
            s->_titleHint.hidden = st.draftTitle != nil;
        }];
        tf.font = [UIFont boldSystemFontOfSize:CtlFS(19)]; [_teamScroll addSubview:tf]; _titleField = tf;
        UILabel *h = CtlLabel(CGRectMake(16, y + 44, fw, 16), @"Proposta automatica (scenario a fasi o ultimo stato attivato): toccala per cambiarla", 11, NO, CTL_INK3);
        h.hidden = st.draftTitle != nil; [_teamScroll addSubview:h]; _titleHint = h;
    }
    UILabel *dl = CtlLabel(CGRectMake(CWc - 16 - dw, y, dw, 26), ro ? (DStr(_archive[@"date_text"]) ?: @"") : [self dateNow], 20, YES, CTL_INK);
    dl.font = CtlDigits(20, YES); dl.accessibilityIdentifier = @"deb.date"; [_teamScroll addSubview:dl]; if (!ro) _dateL = dl;
    UILabel *ds = CtlLabel(CGRectMake(CWc - 16 - dw, y + 26, dw, 16), ro ? [@"salvata da " stringByAppendingString:DStr(_archive[@"saved_by"]) ?: @""]
                           : (_m.controllerClockWrong ? @"orologio di questo iPad (sembra sbagliato)" : @"orologio di questo iPad"), 11, NO, (!ro && _m.controllerClockWrong) ? CTL_YELLOW : CTL_INK3);
    ds.adjustsFontSizeToFitWidth = YES; ds.minimumScaleFactor = 0.8; [_teamScroll addSubview:ds];
    y += 72;
    NSArray *team = ro ? (DArr(_archive[@"team"]) ?: @[]) : st.team;
    [_teamScroll addSubview:CtlLabel(CGRectMake(16, y, CWc - 32, 16), [NSString stringWithFormat:@"SQUADRA ED ESITO · %@", team.count == 1 ? @"1 partecipante" : [NSString stringWithFormat:@"%lu partecipanti", (unsigned long)team.count]], 10.5, YES, CTL_INK2)];
    y += 22;
    CGFloat RW = CWc - 24, hw = (RW - 40 - 12 - 12) / 2;
    for (NSInteger i = 0; i < (NSInteger)team.count; i++) {
        NSDictionary *p = DDict(team[i]) ?: @{};
        UIView *row = [[UIView alloc] initWithFrame:CGRectMake(12, y, RW, 106)]; row.backgroundColor = CTL_CARD2; row.layer.cornerRadius = 10; [_teamScroll addSubview:row];
        UILabel *n = CtlLabel(CGRectMake(10, 8, 26, 38), [NSString stringWithFormat:@"%ld", (long)i + 1], 17, YES, CTL_INK2); n.textAlignment = NSTextAlignmentCenter; [row addSubview:n];
        NSString *name = DStr(p[@"name"]) ?: @"", *role = DStr(p[@"role"]) ?: @"", *ach = DStr(p[@"achieved"]) ?: @"", *rei = DStr(p[@"reinforce"]) ?: @"";
        if (ro) {
            UILabel *nl = CtlLabel(CGRectMake(40, 8, 330, 38), Blank(name) ? @"—" : name, 17, YES, CTL_INK); nl.adjustsFontSizeToFitWidth = YES; nl.minimumScaleFactor = 0.7; [row addSubview:nl];
            [row addSubview:CtlLabel(CGRectMake(380, 8, RW - 392, 38), Blank(role) ? @"ruolo non indicato" : role, 15, NO, Blank(role) ? CTL_INK3 : CTL_INK2)];
        } else {
            [row addSubview:[self field:CGRectMake(40, 8, 330, 38) text:name placeholder:@"Nome" maxLen:60 ident:[NSString stringWithFormat:@"team.name.%ld", (long)i]
                                changed:^(NSString *t) { [st setMember:i key:@"name" value:t]; }]];
            CtlButton *rb = [CtlButton buttonWithTitle:Blank(role) ? @"Scegli il ruolo" : role style:CtlButtonTinted color:CTL_TINT frame:CGRectMake(380, 8, 300, 38) target:nil action:nil];
            rb.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; rb.maxLines = 1; rb.accessibilityIdentifier = [NSString stringWithFormat:@"team.role.%ld", (long)i];
            rb.onTap = ^{ [me pickRole:i]; }; [row addSubview:rb];
            BOOL armed = _removeArmed == i && CACurrentMediaTime() < _removeUntil;
            CtlButton *del = [CtlButton buttonWithTitle:armed ? @"Tocca di nuovo" : @"Togli" style:armed ? CtlButtonFilled : CtlButtonQuiet color:CTL_RED frame:CGRectMake(RW - 12 - 150, 8, 150, 38) target:nil action:nil];
            del.titleLabel.font = [UIFont systemFontOfSize:CtlFS(14)]; del.maxLines = 1; del.accessibilityIdentifier = [NSString stringWithFormat:@"team.remove.%ld", (long)i];
            del.onTap = ^{ [me removeTapped:i]; }; [row addSubview:del];
        }
        [row addSubview:CtlLabel(CGRectMake(40, 52, hw, 14), @"OBIETTIVI RAGGIUNTI", 10, YES, CTL_GREEN)];
        [row addSubview:CtlLabel(CGRectMake(40 + hw + 12, 52, hw, 14), @"DA RINFORZARE", 10, YES, CTL_ORANGE)];
        CGFloat rh = 106;
        if (ro) {
            UILabel *a = CtlLabel(CGRectMake(40, 68, hw, 10), Blank(ach) ? @"—" : ach, 14, NO, CTL_INK); a.numberOfLines = 0;
            UILabel *b = CtlLabel(CGRectMake(40 + hw + 12, 68, hw, 10), Blank(rei) ? @"—" : rei, 14, NO, CTL_INK); b.numberOfLines = 0;
            CGFloat ha = [a sizeThatFits:CGSizeMake(hw, 600)].height, hb = [b sizeThatFits:CGSizeMake(hw, 600)].height;
            a.frame = CGRectMake(40, 68, hw, ha); b.frame = CGRectMake(40 + hw + 12, 68, hw, hb); [row addSubview:a]; [row addSubview:b];
            rh = 68 + MAX(MAX(ha, hb), 18) + 12;
            row.frame = CGRectMake(12, y, RW, rh);
        } else {
            [row addSubview:[self field:CGRectMake(40, 68, hw, 32) text:ach placeholder:@"che cosa ha fatto bene" maxLen:300 ident:[NSString stringWithFormat:@"team.ach.%ld", (long)i]
                                changed:^(NSString *t) { [st setMember:i key:@"achieved" value:t]; }]];
            [row addSubview:[self field:CGRectMake(40 + hw + 12, 68, hw, 32) text:rei placeholder:@"su che cosa lavorare" maxLen:300 ident:[NSString stringWithFormat:@"team.rei.%ld", (long)i]
                                changed:^(NSString *t) { [st setMember:i key:@"reinforce" value:t]; }]];
        }
        y += rh + 8;
    }
    if (ro && !team.count) { [_teamScroll addSubview:CtlLabel(CGRectMake(16, y, CWc - 32, 30), @"Nessun partecipante registrato.", 15, NO, CTL_INK3)]; y += 36; }
    if (!ro) {
        CtlButton *add = [CtlButton buttonWithTitle:@"Aggiungi un partecipante" style:CtlButtonTinted color:CTL_TINT frame:CGRectMake(12, y + 2, 300, 42) target:nil action:nil];
        add.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; add.maxLines = 1; [add setIcon:@"plus" above:NO]; add.accessibilityIdentifier = @"team.add";
        add.onTap = ^{ CtlDebriefView *s = me; if (!s) return; [s endEditingAll]; [st addMember]; [s buildTeam]; [s scrollTeamToEnd]; };
        [_teamScroll addSubview:add];
        UILabel *note = CtlLabel(CGRectMake(328, y + 2, CWc - 328 - 16, 42), @"Titolo e squadra restano su questo iPad come bozza (anche a scenario in corso) finché non li salvi in Storia Sim o li scarti, alla chiusura dopo FINE SCENARIO.", 11.5, NO, CTL_INK3);
        note.numberOfLines = 2; note.adjustsFontSizeToFitWidth = YES; note.minimumScaleFactor = 0.85; [_teamScroll addSubview:note];
        y += 52;
    }
    _teamScroll.contentSize = CGSizeMake(CWc, y + 12);
    CGFloat maxY = MAX(0, y + 12 - _teamScroll.bounds.size.height);
    _teamScroll.contentOffset = CGPointMake(0, MIN(keep, maxY));
}
- (void)bgTapped { [self endEditingAll]; [self unlift]; }
- (void)scrollTeamToEnd { CGFloat maxY = MAX(0, _teamScroll.contentSize.height - _teamScroll.bounds.size.height); [_teamScroll setContentOffset:CGPointMake(0, maxY) animated:NO]; }
- (void)removeTapped:(NSInteger)i {
    [self endEditingAll];
    if (_removeArmed == i && CACurrentMediaTime() < _removeUntil) { _removeArmed = -1; [self.st removeMember:i]; [self buildTeam]; return; }
    _removeArmed = i; _removeUntil = CACurrentMediaTime() + 3; [self buildTeam];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_removeArmed == i && CACurrentMediaTime() >= self->_removeUntil) { self->_removeArmed = -1; if (self->_filter.selectedSegmentIndex == 0 && ![self anyEditing]) [self buildTeam]; }
    });
}
- (void)pickRole:(NSInteger)i {
    [self endEditingAll];
    __weak CtlDebriefView *me = self;
    CtlStoria *st = self.st;
    CtlSheet *a = [CtlSheet actions:@"Ruolo nella squadra" message:nil];
    NSString *cur = i < (NSInteger)st.team.count ? DStr(st.team[i][@"role"]) : nil;
    for (NSString *r in Roles()) {
        CtlSheetItem *it = [CtlSheetItem itemWithTitle:r handler:^(CtlButton *b) { [st setMember:i key:@"role" value:r]; [me buildTeam]; }];
        it.selected = [r isEqualToString:cur]; it.selectedText = @"● Scelto";
        [a addItem:it];
    }
    [a addTitle:@"Nessun ruolo" style:CtlSheetNormal handler:^{ [st setMember:i key:@"role" value:@""]; [me buildTeam]; }];
    [a addTitle:@"Annulla" style:CtlSheetCancel handler:nil];
    [a present];
}

- (void)pickSession {
    CtlSheet *a = [CtlSheet actions:@"Sessioni registrate" message:@"Una sessione per ogni simulazione: si apre da sola quando avvii uno scenario o azzeri lo scenario."];
    __weak CtlDebriefView *me = self;
    double off = _m.clockOffset.doubleValue;
    for (NSDictionary *m in [_m.logSessions reverseObjectEnumerator]) {
        if (!DInt(m[@"entries"]) && ![m[@"current"] isEqual:@YES]) continue;
        NSInteger sid = DInt(m[@"id"]); BOOL cur = [m[@"current"] isEqual:@YES];
        CtlSheetItem *it = [CtlSheetItem itemWithTitle:[NSString stringWithFormat:@"%@%@", cur ? @"In corso · " : @"", SessLine(m, off)] handler:^(CtlButton *b) { [me show:cur ? 0 : sid]; }];
        it.selected = cur ? _viewSession == 0 : _viewSession == sid; it.selectedText = @"● Aperta";
        [a addItem:it];
    }
    [a addTitle:@"Chiudi questa sessione e aprine una nuova" style:CtlSheetNormal handler:^{ CtlDebriefView *s = me; if (s) { [s->_m newSession:nil]; [s show:0]; } }];
    [a addTitle:@"Annulla" style:CtlSheetCancel handler:nil];
    [a present];
}
- (void)show:(NSInteger)sid {
    _sig = nil; _viewSession = sid; _pastEntries = nil; _pastSummary = nil; _shown = 0;
    if (sid) { __weak CtlDebriefView *me = self; [_m loadSession:sid done:^(NSArray<NSDictionary *> *e, NSDictionary *sum) { CtlDebriefView *s = me; if (!s || s->_viewSession != sid) return; s->_pastEntries = e; s->_pastSummary = sum; [s reload]; }]; }
    [self reload];
}

- (void)clearLog {
    if (_archive) { [self deleteArchived]; return; }
    if (CACurrentMediaTime() < _clearArmed) {
        _clearArmed = 0;
        __weak CtlDebriefView *me = self;
        [_m logClear:^(BOOL ok, NSString *e) { CtlDebriefView *s = me; if (!s) return; s->_err.text = ok ? @"" : e; s->_err.textColor = CTL_RED; [s resetClear]; s->_sig = nil; [s reload]; }];
        return;
    }
    _clearArmed = CACurrentMediaTime() + 4;
    [_clear setTitle:@"Tocca di nuovo: svuota" forState:UIControlStateNormal]; [_clear setStyle:CtlButtonFilled color:CTL_RED];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (CACurrentMediaTime() >= self->_clearArmed) [self resetClear]; });
}
- (void)resetClear { [_clear setTitle:@"Svuota il registro" forState:UIControlStateNormal]; [_clear setStyle:CtlButtonTinted color:CTL_RED]; }

- (void)tile:(NSString *)caption value:(NSString *)value detail:(NSString *)detail color:(UIColor *)color frame:(CGRect)f {
    UIView *t = CtlCard(f);
    UILabel *c = CtlLabel(CGRectMake(12, 8, f.size.width - 24, 14), caption, 10.5, YES, CTL_INK2); c.adjustsFontSizeToFitWidth = YES; c.minimumScaleFactor = 0.75; [t addSubview:c];
    UILabel *v = CtlLabel(CGRectMake(12, 22, f.size.width - 24, 34), value, 28, YES, color); v.font = CtlDigits(28, YES); v.adjustsFontSizeToFitWidth = YES; v.minimumScaleFactor = 0.5; [t addSubview:v];
    UILabel *d = CtlLabel(CGRectMake(12, 58, f.size.width - 24, f.size.height - 62), detail, 11.5, NO, CTL_INK2); d.numberOfLines = 0; [t addSubview:d];
    [d sizeToFit]; d.frame = CGRectMake(12, 58, f.size.width - 24, MIN(d.frame.size.height, f.size.height - 62));
    t.clipsToBounds = YES;            // con molte scariche il dettaglio usciva dalla tessera
    [_tiles addSubview:t];
}

- (NSInteger)cprSig {
    NSDictionary *cm = DDict(_m.state[@"cpr_metrics"]); if (!cm) return 0;
    NSNumber *ccf = DNum(cm[@"ccf_percent"]);
    return (NSInteger)[DArr(cm[@"shocks"]) hash] * 31 + (ccf ? lround(ccf.doubleValue) : -1);
}

- (NSDictionary *)summaryNow {
    NSDictionary *sn = self.snap;
    return (_archive ? DDict(_archive[@"summary"]) : (_viewSession ? _pastSummary : (sn ? DDict(sn[@"summary"]) : _m.logSummary))) ?: @{};
}
- (void)reload {
    if (!self.isViewLoaded) return;
    // si ricostruisce solo se è cambiato qualcosa (la regia chiama reload a ogni lettura dello stato)
    if (_dateL) { NSString *t = [self dateNow]; if (![_dateL.text isEqualToString:t]) _dateL.text = t; }
    if (_titleField && !self.st.draftTitle && !_titleField.isFirstResponder) { NSString *a = [self.st autoTitle]; if (![_titleField.text isEqualToString:a]) _titleField.text = a; }
    NSDictionary *sn = self.snap;
    NSString *sig = _archive ? @"A" : [NSString stringWithFormat:@"%ld|%@|%lu|%lu|%d|%ld|%lu|%@|%ld", (long)_viewSession, DObj(_m.log.lastObject[@"i"]), (unsigned long)_m.log.count,
        (unsigned long)_m.logSessions.count, _pastSummary != nil, (long)[self cprSig], (unsigned long)_m.endMark.hash,
        _m.clockOffset ? @(lround(_m.clockOffset.doubleValue)) : @"-", sn ? (long)_m.endSnapRev : -1L];
    // senza monitor una sola riga discreta (al posto dell'avviso sull'orologio)
    NSString *ch = _err.text.length ? @"" : ((_fromEnd && self.offline) ? @"Monitor non raggiungibile: il debriefing funziona lo stesso" : ClockHint(_m));
    if (![_clockHint.text isEqualToString:ch]) _clockHint.text = ch;
    if ([sig isEqualToString:_sig]) return;
    if (_table.isDragging || _table.isDecelerating) return;      // mai ricostruire sotto il dito
    _sig = sig;
    for (UIView *v in [_tiles.subviews copy]) [v removeFromSuperview];
    NSDictionary *s = [self summaryNow];
    double off = _m.clockOffset.doubleValue;
    NSString *st = @"Sessione in corso";
    for (NSDictionary *m in _m.logSessions) if (_viewSession ? DInt(m[@"id"]) == _viewSession : [m[@"current"] isEqual:@YES]) st = [NSString stringWithFormat:@"%@%@", _viewSession ? @"" : @"In corso · ", SessLine(m, off)];
    if (DDict(sn[@"session_info"])) st = [@"Terminata · " stringByAppendingString:SessLine(sn[@"session_info"], off)];
    if (!_archive && ![[_sessBtn titleForState:UIControlStateNormal] isEqualToString:st]) [_sessBtn setTitle:st forState:UIControlStateNormal];
    CGFloat W = _tiles.bounds.size.width, g = 8, w = (W - 5 * g) / 6, h1 = 94;
    BOOL arrest = NN(s[@"arrest_at_s"]) != nil;
    NSArray *shocks = DArr(s[@"shocks"]) ?: @[], *drugs = DArr(s[@"drugs"]) ?: @[];
    NSString *da = arrest ? @"dall'arresto" : @"";
    // prima riga: tempi delle azioni critiche (contati dall'arresto)
    NSArray *row1 = @[ @[@"DURATA", MMSS(DInt(s[@"duration_s"])), [NSString stringWithFormat:@"%@ voci nel registro", DObj(NN(s[@"entries"]) ?: @0)], CTL_INK],
        @[@"ARRESTO CARDIACO", arrest ? MMSS(DInt(s[@"arrest_at_s"])) : @"—", arrest ? @"minuto di scenario" : @"non registrato", arrest ? CTL_RED : CTL_INK3],
        @[@"RICONOSCIMENTO", Span(s[@"to_recognition_s"]), da, CTL_GREEN],
        @[@"PRIME COMPRESSIONI", Span(s[@"to_cpr_s"]), da, CTL_GREEN],
        @[@"PRIMA SCARICA", Span(s[@"to_first_shock_s"]), da, CTL_ORANGE],
        @[@"ROSC", Span(s[@"to_rosc_s"]), da, CTL_HR] ];
    for (NSUInteger i = 0; i < row1.count; i++) [self tile:row1[i][0] value:row1[i][1] detail:row1[i][2] color:row1[i][3] frame:CGRectMake(i * (w + g), 0, w, h1)];
    // seconda riga: scariche, farmaci, punti segnati, allarmi
    NSMutableArray *sh = [NSMutableArray array]; for (NSDictionary *x in shocks) [sh addObject:[NSString stringWithFormat:@"%@ J a %@", DObj(DDict(x)[@"energy_j"]), MMSS(DInt(DDict(x)[@"t"]))]];
    NSMutableArray *dr = [NSMutableArray array]; for (NSDictionary *x in drugs) [dr addObject:[NSString stringWithFormat:@"%@  %@", MMSS(DInt(DDict(x)[@"t"])), DObj(DDict(x)[@"text"])]];
    CGFloat y2 = h1 + g, h2 = _tiles.bounds.size.height - y2, w3 = (W - 3 * g) / 4;
    NSString *shText = !sh.count ? @"nessuna" : (sh.count > 2 ? [[[sh subarrayWithRange:NSMakeRange(0, 2)] componentsJoinedByString:@"  ·  "] stringByAppendingFormat:@"  ·  e altre %lu", (unsigned long)sh.count - 2] : [sh componentsJoinedByString:@"  ·  "]);
    [self tile:@"SCARICHE EROGATE" value:[NSString stringWithFormat:@"%lu", (unsigned long)shocks.count] detail:shText color:CTL_ORANGE frame:CGRectMake(0, y2, w3, h2)];
    [self tile:@"FARMACI" value:[NSString stringWithFormat:@"%lu", (unsigned long)drugs.count] detail:!dr.count ? @"nessuno" : (dr.count > 2 ? [[[dr subarrayWithRange:NSMakeRange(0, 2)] componentsJoinedByString:@"  ·  "] stringByAppendingFormat:@"  ·  e altri %lu", (unsigned long)dr.count - 2] : [dr componentsJoinedByString:@"  ·  "]) color:CTL_TEMP frame:CGRectMake(w3 + g, y2, w3, h2)];
    NSString *pl = DObj(NN(s[@"plus"]) ?: @0), *mi = DObj(NN(s[@"minus"]) ?: @0);
    [self tile:@"SEGNATI DALL'ISTRUTTORE" value:[NSString stringWithFormat:@"%@ · %@", pl, mi]
        detail:[NSString stringWithFormat:@"%@ punti di forza, %@ da discutere\n(filtro «Debriefing»)", pl, mi] color:CTL_INK frame:CGRectMake(2 * (w3 + g), y2, w3, h2)];
    // allarmi della sessione (registro del monitor)
    NSDictionary *al = DDict(s[@"alarms"]);
    if (!al) [self tile:@"ALLARMI" value:@"—" detail:@"monitor senza il registro degli allarmi" color:CTL_INK3 frame:CGRectMake(3 * (w3 + g), y2, w3, h2)];
    else [self tile:@"ALLARMI" value:[NSString stringWithFormat:@"%ld", (long)DInt(al[@"total"])] detail:[CtlAlarmSummaryText(al) stringByAppendingString:@" (filtro «Allarmi»)"]
              color:DInt(al[@"high"]) > 0 ? CTL_RED : CTL_INK frame:CGRectMake(3 * (w3 + g), y2, w3, h2)];
    [self reloadRows];
}

#pragma mark - Tempi critici (05/12)

// Una tabella per episodio d'arresto: tempo / misura (con la nota sotto), valore misurato, obiettivo IRC 2025 (con la fonte sotto),
// stato con forma + testo. Testi a capo, mai troncati. Si ricostruisce solo se i dati cambiano (lo scorrimento resta dov'è).
- (UILabel *)critLabel:(NSString *)t x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w size:(CGFloat)sz bold:(BOOL)b color:(UIColor *)c align:(NSTextAlignment)al {
    UILabel *l = CtlLabel(CGRectMake(x, y, w, 10), t ?: @"", sz, b, c); l.numberOfLines = 0; l.textAlignment = al; l.lineBreakMode = NSLineBreakByWordWrapping;
    CGFloat h = ceil([l sizeThatFits:CGSizeMake(w, 2000)].height); l.frame = CGRectMake(x, y, w, h); [_critScroll addSubview:l];
    return l;
}
- (void)buildCrit {
    NSDictionary *c = DDict([self summaryNow][@"critical"]);
    if (_critScroll.subviews.count && ((!c && !_critShown) || [c isEqual:_critShown])) return;
    _critShown = c;
    CGFloat keep = _critScroll.contentOffset.y;
    for (UIView *v in [_critScroll.subviews copy]) [v removeFromSuperview];
    CGFloat W = _card.bounds.size.width, L = 16, y = 14;
    // colonne: nome 37 %, misurato 15 %, obiettivo 27 %, stato il resto
    CGFloat cw = W - 2 * L, x1 = L, w1 = cw * 0.37 - 12, x2 = L + cw * 0.37, w2 = cw * 0.15 - 14, x3 = L + cw * 0.52, w3 = cw * 0.27 - 12, x4 = L + cw * 0.79, w4 = cw * 0.21;
    NSArray *eps = DArr(c[@"episodes"]) ?: @[];
    if (!c || !eps.count) {
        [self critLabel:!c ? @"Questo monitor non calcola i tempi critici: va aggiornato similFranz Monitor." : @"Nessun arresto cardiaco registrato in questa sessione: i tempi critici si calcolano dall'arresto (ritmo senza polso) al ROSC."
                      x:40 y:60 w:W - 80 size:16 bold:NO color:CTL_INK3 align:NSTextAlignmentCenter];
        _critScroll.contentSize = CGSizeMake(W, 200); return;
    }
    for (NSDictionary *ep0 in eps) {
        NSDictionary *ep = DDict(ep0); if (!ep) continue;
        NSString *head = [NSString stringWithFormat:@"%@Arresto a %@ (%@) → %@", eps.count > 1 ? [NSString stringWithFormat:@"Episodio %@ · ", DObj(ep[@"n"])] : @"", MMSS(DInt(ep[@"arrest_at_s"])), DStr(ep[@"rhythm"]) ?: @"?",
                          [ep[@"rosc"] isEqual:@YES] ? [@"ROSC a " stringByAppendingString:MMSS(DInt(ep[@"end_at_s"]))] : [NSString stringWithFormat:@"nessun ROSC registrato (fino a %@)", MMSS(DInt(ep[@"end_at_s"]))]];
        y += [self critLabel:head x:L y:y w:cw size:17 bold:YES color:CTL_INK align:NSTextAlignmentLeft].frame.size.height + 8;
        for (NSArray *h in @[@[@"TEMPO / MISURA", @(x1), @(w1), @(NSTextAlignmentLeft)], @[@"MISURATO", @(x2), @(w2), @(NSTextAlignmentRight)], @[@"OBIETTIVO IRC 2025", @(x3), @(w3), @(NSTextAlignmentLeft)], @[@"STATO", @(x4), @(w4), @(NSTextAlignmentLeft)]])
            [self critLabel:h[0] x:[h[1] doubleValue] y:y w:[h[2] doubleValue] size:10.5 bold:YES color:CTL_INK2 align:[h[3] integerValue]];
        y += 20;
        NSString *g = nil;
        for (NSDictionary *r0 in DArr(ep[@"rows"]) ?: @[]) {
            NSDictionary *r = DDict(r0); if (!r) continue;
            if (![DStr(r[@"g"]) isEqualToString:g]) {
                g = DStr(r[@"g"]);
                UIView *gb = [[UIView alloc] initWithFrame:CGRectMake(L - 6, y, cw + 12, 24)]; gb.backgroundColor = CTL_CARD2; gb.layer.cornerRadius = 5; [_critScroll addSubview:gb];
                [self critLabel:[g ?: @"" uppercaseString] x:L y:y + 5 w:cw size:11 bold:YES color:CTL_INK2 align:NSTextAlignmentLeft];
                y += 30;
            }
            NSString *st = DStr(r[@"status"]) ?: @"none";
            CGFloat top = y;
            UILabel *n = [self critLabel:DStr(r[@"name"]) x:x1 y:top w:w1 size:16 bold:NO color:CTL_INK align:NSTextAlignmentLeft];
            CGFloat hA = n.frame.size.height;
            if (DStr(r[@"note"])) hA += 2 + [self critLabel:r[@"note"] x:x1 y:top + hA + 2 w:w1 size:12 bold:NO color:CTL_INK3 align:NSTextAlignmentLeft].frame.size.height;
            UILabel *v = [self critLabel:DStr(r[@"value"]) ?: @"—" x:x2 y:top w:w2 size:17 bold:YES color:CTL_INK align:NSTextAlignmentRight];
            v.font = CtlDigits(17, YES); CGFloat hB = ceil([v sizeThatFits:CGSizeMake(w2, 2000)].height); v.frame = CGRectMake(x2, top, w2, hB);
            CGFloat hC = [self critLabel:DStr(r[@"target"]) ?: @"—" x:x3 y:top w:w3 size:15 bold:NO color:CTL_INK align:NSTextAlignmentLeft].frame.size.height;
            if (DStr(r[@"src"])) hC += 2 + [self critLabel:r[@"src"] x:x3 y:top + hC + 2 w:w3 size:11 bold:NO color:CTL_INK3 align:NSTextAlignmentLeft].frame.size.height;
            CtlCritMark *mk = [[CtlCritMark alloc] initWithFrame:CGRectMake(x4, top, 20, 20)]; mk.status = st; mk.backgroundColor = [UIColor clearColor]; mk.opaque = NO; [_critScroll addSubview:mk];
            UILabel *sl = [self critLabel:CtlCritStatusText(r) x:x4 + 28 y:top + 1 w:w4 - 28 size:15 bold:YES color:CtlCritColor(st, NO) align:NSTextAlignmentLeft];
            sl.accessibilityLabel = [NSString stringWithFormat:@"%@: %@, %@", DStr(r[@"name"]) ?: @"", DStr(r[@"value"]) ?: @"", CtlCritStatusText(r)];
            CGFloat rh = MAX(MAX(hA, hB), MAX(hC, MAX(22, sl.frame.size.height)));
            y = top + rh + 8;
            UIView *ln = [[UIView alloc] initWithFrame:CGRectMake(L, y - 4, cw, 1 / [UIScreen mainScreen].scale)]; ln.backgroundColor = CTL_LINE; [_critScroll addSubview:ln];
        }
        y += 14;
    }
    NSString *foot = [NSString stringWithFormat:@"Fonte: %@. %@", DStr(c[@"source"]) ?: @"IRC 2025", DStr(c[@"rule"]) ?: @""];
    y += [self critLabel:foot x:L y:y w:cw size:12 bold:NO color:CTL_INK3 align:NSTextAlignmentLeft].frame.size.height + 16;
    _critScroll.contentSize = CGSizeMake(W, y);
    _critScroll.contentOffset = CGPointMake(0, MIN(keep, MAX(0, y - _critScroll.bounds.size.height)));
}

#pragma mark - Trend

- (NSArray *)trendRows {
    if (_archive) return DArr(_archive[@"trend"]);
    if (_viewSession) return nil;
    return DArr(self.snap[@"trend"]) ?: _trendLive ?: _m.trendCache;
}
- (void)showTrend {
    if (!_archive && _viewSession == 0 && CACurrentMediaTime() - _trendLiveAt > 10) {
        _trendLiveAt = CACurrentMediaTime();
        __weak CtlDebriefView *me = self;
        [_m loadTrend60:^(NSArray<NSDictionary *> *r) { CtlDebriefView *s = me; if (s && r) { s->_trendLive = r; if (s->_filter.selectedSegmentIndex == 9) [s showTrend]; } }];
    }
    NSArray *rows = [self trendRows];
    _trendG.rows = rows ?: @[];
    for (UIView *v in [_trendT.subviews copy]) [v removeFromSuperview];
    for (UIView *v in [_trendH.subviews copy]) [v removeFromSuperview];
    _empty.hidden = rows.count > 0;
    _empty.text = _viewSession ? @"Il trend c'è solo per la simulazione in corso o salvata in Storia Sim." : @"Nessun trend: il monitor lo registra da «Avvia» (va aggiornato se non lo fa).";
    if (!rows.count) { _trendG.hidden = YES; return; }
    CGFloat W = _trendT.bounds.size.width; double fr[9] = {0.09, 0.07, 0.07, 0.19, 0.18, 0.07, 0.08, 0.08, 0.07};
    NSArray *cols = CtlTrendCols();
    CGFloat x = 0;
    for (NSUInteger i = 0; i < cols.count && i < 9; i++) { [_trendH addSubview:CtlLabel(CGRectMake(x, 0, fr[i] * W, 16), [cols[i] uppercaseString], 10.5, YES, CTL_INK2)]; x += fr[i] * W; }
    NSArray *lines = CtlTrendTableText(rows); x = 0; CGFloat h = 10;
    for (NSUInteger i = 0; i < cols.count && i < 9; i++) {
        NSMutableArray *col = [NSMutableArray array];
        for (NSString *l in lines) { NSArray *p = [l componentsSeparatedByString:@"\t"]; [col addObject:i < p.count ? p[i] : @""]; }
        UILabel *l = CtlLabel(CGRectMake(x, 0, fr[i] * W, 10), [col componentsJoinedByString:@"\n"], 13, i == 0, CTL_INK); l.font = CtlDigits(13, i == 0); l.numberOfLines = 0;
        [l sizeToFit]; l.frame = CGRectMake(x, 0, fr[i] * W, l.frame.size.height); h = MAX(h, l.frame.size.height); [_trendT addSubview:l]; x += fr[i] * W;
    }
    _trendT.contentSize = CGSizeMake(W, h + 8);
}

#pragma mark - Cronologia

- (NSArray<NSDictionary *> *)entries {
    if (_archive) return DArr(_archive[@"entries"]) ?: @[];
    if (_viewSession) return _pastEntries ?: @[];
    NSDictionary *sn = self.snap;
    if (sn) return DArr(sn[@"entries"]) ?: @[];
    return _m.log;
}
- (NSDictionary *)cprMetrics {
    if (_archive) return DDict(_archive[@"cpr"]);
    if (self.snap) return DDict(self.snap[@"cpr"]);
    return DDict(_m.state[@"cpr_metrics"]);
}
- (NSDictionary *)endInfo {
    if (_archive) return DDict(_archive[@"end"]);
    if (self.snap) return DDict(self.snap[@"end"]);
    NSDictionary *e = _m.endMark; if (!e) return nil;
    return DInt(e[@"session"]) != _m.logSession ? nil : e;
}
- (NSArray *)rcpRows {
    NSDictionary *cm = [self cprMetrics]; if (!cm) return @[];
    NSArray *shocks = DArr(cm[@"shocks"]) ?: @[];
    if (!NN(cm[@"ccf_percent"]) && !shocks.count) return @[];
    NSMutableArray *out = [NSMutableArray array];
    NSMutableDictionary *sum = [@{@"_rcp": @"sum"} mutableCopy];
    if (NN(cm[@"ccf_percent"])) sum[@"ccf"] = cm[@"ccf_percent"];
    if (NN(cm[@"arrest_s"])) sum[@"arrest_s"] = cm[@"arrest_s"];
    if (NN(cm[@"cpr_s"])) sum[@"cpr_s"] = cm[@"cpr_s"];
    [out addObject:sum];
    for (NSDictionary *x in shocks) if (DDict(x)) { NSMutableDictionary *y = [x mutableCopy]; y[@"_rcp"] = @"shock"; [out addObject:y]; }
    return out;
}
- (NSDictionary *)endRow {
    NSDictionary *e = [self endInfo]; if (!e) return nil;
    NSInteger t = DInt(e[@"t"]);
    // se il monitor ha già scritto la sua riga di fine (comando end_scenario), basta quella
    for (NSDictionary *d in [self entries]) {
        if ([d[@"tag"] isEqual:@"scenario_end"] && DInt(d[@"t"]) >= t - 3) return nil;
        NSString *tx = [(DStr(d[@"text"]) ?: @"") lowercaseString];
        if (([tx containsString:@"scenario terminato"] || [tx containsString:@"fine scenario"]) && DInt(d[@"t"]) >= t - 3) return nil;
    }
    return @{@"_end": @YES, @"t": @(t), @"wall": NN(e[@"w"]) ?: @0, @"k": @"phase", @"text": @"Fine scenario"};
}

- (void)reloadRows {
    // "Punti chiave": ciò che serve per discutere — fasi, arresto e ROSC, azioni osservate, scariche, farmaci, punti segnati.
    // Il resto (ogni parametro ritoccato, sonde, timer) resta sotto "Tutto" e negli altri filtri. Segmento 0 = «Squadra ed esito».
    NSInteger seg = _filter.selectedSegmentIndex;
    BOOL teamOn = seg == 0, trendOn = seg == 9, critOn = seg == 10;
    _critScroll.hidden = !critOn;
    if (critOn) { _teamScroll.hidden = YES; _table.hidden = YES; _empty.hidden = YES; _trendG.hidden = YES; _trendT.hidden = YES; _trendH.hidden = YES; [self unlift]; [self buildCrit]; return; }
    _trendG.hidden = !trendOn; _trendT.hidden = !trendOn; _trendH.hidden = !trendOn;
    if (trendOn) { _teamScroll.hidden = YES; _table.hidden = YES; [self showTrend]; return; }
    if (!teamOn && _teamScroll.hidden) { _table.hidden = NO; _empty.hidden = NO; }
    if (teamOn != !_teamScroll.hidden || (teamOn && !_teamScroll.subviews.count)) {
        _teamScroll.hidden = !teamOn; _table.hidden = teamOn; _empty.hidden = teamOn;
        if (teamOn) [self buildTeam]; else [self unlift];
    }
    if (teamOn) return;
    NSArray *sets = @[@[@"KEY"], @[@"monitor", @"electric", @"action"], @[@"electric"], @[@"drug"], @[@"patient", @"phase", @"timer"], @[@"plus", @"minus", @"note"], @[], @[@"alarm"]];
    NSArray *want = sets[MAX(0, MIN((NSInteger)sets.count - 1, seg - 1))];
    BOOL key = [want.firstObject isEqual:@"KEY"];
    NSArray *keyKinds = @[@"phase", @"action", @"drug", @"plus", @"minus", @"note"], *keyTags = @[@"arrest", @"rosc", @"shock", @"monitor_on"];
    NSMutableArray *a = [NSMutableArray array];
    for (NSDictionary *d in [self entries]) {
        if (!DDict(d)) continue;
        // anche i malfunzionamenti simulati (attivati / risolti dall'istruttore e i loro effetti) sono punti chiave
        BOOL ok = key ? ([keyKinds containsObject:DStr(d[@"k"]) ?: @""] || [keyTags containsObject:DStr(d[@"tag"]) ?: @""] || IsFaultEntry(d)) : (!want.count || [want containsObject:DStr(d[@"k"]) ?: @""]);
        if (ok) [a addObject:d];
    }
    // in testa le metriche RCP (frazione di compressione e una riga per scarica con le pause), in fondo «Fine scenario»
    if (_viewSession == 0 && (key || !want.count || [want containsObject:@"electric"])) [a insertObjects:[self rcpRows] atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, [self rcpRows].count)]];
    if (_viewSession == 0) { NSDictionary *er = [self endRow]; if (er) [a addObject:er]; }
    BOOL atEnd = _table.contentOffset.y >= _table.contentSize.height - _table.bounds.size.height - 60 || _rows.count == 0;
    _rows = a; [_table reloadData];
    _empty.text = a.count ? @"" : ((_m.logAvailable || _archive) ? @"Nessuna voce in questa vista." : @"Questo monitor non ha il registro: va aggiornato similFranz Monitor.");
    if (a.count && atEnd && a.count != _shown) [_table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:(NSInteger)a.count - 1 inSection:0] atScrollPosition:UITableViewScrollPositionBottom animated:NO];
    _shown = a.count;
}

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)_rows.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    CtlDebriefCell *c = [t dequeueReusableCellWithIdentifier:@"c" forIndexPath:ip];
    NSDictionary *d = _rows[ip.row]; UIColor *col = CtlLogKindColor(DStr(d[@"k"]));
    NSString *rcp = DStr(d[@"_rcp"]);
    BOOL isShock = [rcp isEqualToString:@"shock"];
    c.pre.hidden = !isShock; c.post.hidden = !isShock;
    c.body.frame = CGRectMake(230, 0, CTL_W - 32 - 230 - 24 - (isShock ? 2 * 112 + 16 : 0), 44);
    if (rcp) {
        c.kind.text = @"RCP"; c.kind.textColor = CTL_ORANGE; c.kind.layer.borderColor = CTL_ORANGE.CGColor;
        c.body.font = [UIFont boldSystemFontOfSize:CtlFS(16)];
        if ([rcp isEqualToString:@"sum"]) {
            NSNumber *ccf = DNum(d[@"ccf"]);
            c.time.text = @""; c.wall.text = @"";
            c.body.text = !ccf ? @"Frazione di compressione: — (arresto troppo breve)"
                : [NSString stringWithFormat:@"Frazione di compressione %ld %%  ·  arresto %@, compressioni %@", lround(ccf.doubleValue), Span(d[@"arrest_s"]), Span(d[@"cpr_s"])];
            c.body.textColor = ccf ? CcfColor(ccf.doubleValue) : CTL_INK2;
        } else {
            c.time.text = MMSS(DInt(d[@"t"])); c.wall.text = @"";
            BOOL pulse = [d[@"pulse"] isEqual:@YES];
            c.body.text = [NSString stringWithFormat:@"Scarica %@ · %@ J%@", DObj(d[@"n"]), DObj(d[@"energy_j"]),
                           pulse ? ([d[@"sync"] isEqual:@YES] ? @" · ritmo con polso (SYNC)" : @" · ritmo con polso (senza SYNC)") : @""];
            c.body.textColor = CTL_INK;
            NSArray *pairs = @[@[c.pre, @"pre_s", @"pre"], @[c.post, @"post_s", @"post"]];
            for (NSArray *p in pairs) {
                UILabel *lab = p[0]; NSNumber *v = DNum(d[p[1]]);
                lab.text = v ? [NSString stringWithFormat:@"%@ %ld s", p[2], lround(v.doubleValue)] : [NSString stringWithFormat:@"%@ —", p[2]];
                UIColor *lc = v ? PauseColor(v.doubleValue) : CTL_INK3;
                lab.textColor = lc; lab.layer.borderColor = lc.CGColor; lab.backgroundColor = [lc colorWithAlphaComponent:0.15];
            }
        }
        return c;
    }
    c.time.text = MMSS(DInt(d[@"t"]));
    NSNumber *wall = DNum(d[@"wall"]);
    c.wall.text = ([d[@"_end"] isEqual:@YES] || _archive || wall) ? WallText(wall) : WallText([_m wallOf:d[@"w"]]);
    c.kind.text = CtlLogKindName(DStr(d[@"k"])); c.kind.textColor = col; c.kind.layer.borderColor = col.CGColor;
    NSString *by = DStr(d[@"by"]); BOOL who = by.length && ![by isEqualToString:@"istruttore"];
    c.body.text = who ? [NSString stringWithFormat:@"%@   — %@", DObj(d[@"text"]), by] : DObj(d[@"text"]);
    BOOL strong = IsFaultEntry(d) || [d[@"k"] isEqual:@"plus"] || [d[@"k"] isEqual:@"minus"] || [d[@"tag"] isEqual:@"shock"] || [d[@"tag"] isEqual:@"arrest"] || [d[@"tag"] isEqual:@"rosc"] || [d[@"_end"] isEqual:@YES];
    c.body.font = strong ? [UIFont boldSystemFontOfSize:CtlFS(16)] : [UIFont systemFontOfSize:CtlFS(16)];
    c.body.textColor = [d[@"k"] isEqual:@"timer"] ? CTL_INK3 : CTL_INK;
    return c;
}
@end
