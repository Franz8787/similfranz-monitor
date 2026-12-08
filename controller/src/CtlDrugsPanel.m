// similFranz Controller — pannello «Farmaci» (vedi CtlDrugsPanel.h). Riprogettato il 05/12 su richiesta dell'utente:
// tutti i farmaci a vista in una griglia (un tocco sceglie), sotto le dosi come chip con l'unità (la dose standard già
// scelta), poi UN tasto «Somministra <farmaco> <dose>» (titola solo un'infusione già in corso); via e risposta del paziente
// solo quando sono una scelta vera. Sotto, i farmaci in corso in righe di una linea (nome e dose, barra della fase, tempo,
// «✕ Interrompi»); il tocco della riga apre il dettaglio con i segni attesi per l'istruttore.
// Griglia di 8 pt, testi >= 10 pt; scelta = rilievo, la scelta attuale tinta con «●».
#import "CtlDrugsPanel.h"
#import "CtlModel.h"
#import "CtlUI.h"
#import "CtlSheet.h"

#define DF(...) [NSString stringWithFormat:__VA_ARGS__]
static NSString *const kAdeno = @"adenosina";      // non è nel catalogo del cuore: comando drug_adenosine (dose 6/12 mg, esito)

static NSString *DClock(double s) { long v = lround(MAX(0, s)); return DF(@"%ld:%02ld", v / 60, v % 60); }
static NSString *DStr(id v) { if ([v isKindOfClass:[NSString class]]) return v; if ([v isKindOfClass:[NSNumber class]]) return [v stringValue]; return nil; }
static NSString *DNum(id v) { return DStr(v) ?: @"?"; }
// colore della fase: latenza grigio, salita ambra, massimo/regime verde, calo viola, interrotto grigio chiaro
static UIColor *DPhaseColor(NSString *ph, BOOL stopped) {
    if (stopped || [ph isEqualToString:@"cancelled"]) return CTL_INK3;
    if ([ph isEqualToString:@"rising"] || [ph isEqualToString:@"circulating"]) return CTL_AMBER;
    if ([ph isEqualToString:@"peak"] || [ph isEqualToString:@"steady"]) return CTL_GREEN;
    if ([ph isEqualToString:@"effect"]) return CTL_RED;
    if ([ph isEqualToString:@"falling"] || [ph isEqualToString:@"offset"]) return CTL_TEMP;
    return CTL_INK2;
}
// griglia: gruppi (colore = parametro su cui agiscono) e tessere (una tessera può raccogliere più voci del catalogo)
static NSArray<NSDictionary *> *DGroups(void) {
    return @[@{@"name": @"RITMO E ARRESTO", @"color": CTL_HR, @"tiles": @[@[kAdeno], @[@"atropina"], @[@"amiodarone"], @[@"metoprololo"], @[@"magnesio"], @[@"adrenalina"]]},
             @{@"name": @"CIRCOLO", @"color": CTL_BP, @"tiles": @[@[@"liquidi"], @[@"noradrenalina"], @[@"adrenalina_inf"], @[@"nitroglicerina", @"nitroglicerina_inf"]]},
             @{@"name": @"RESPIRO E COSCIENZA", @"color": CTL_CO2, @"tiles": @[@[@"morfina"], @[@"fentanyl"], @[@"midazolam"], @[@"propofol"], @[@"naloxone"]]}];
}
static NSString *DTileName(NSString *first, NSDictionary *def) {
    NSDictionary *o = @{kAdeno: @"Adenosina", @"magnesio": @"Magnesio", @"liquidi": @"Liquidi", @"adrenalina_inf": @"Adrenalina inf.", @"nitroglicerina": @"Nitroglicerina"};
    return o[first] ?: CtlStr(def[@"name"]) ?: first;
}

@interface CtlDrugRow : UIControl
@property (nonatomic, strong) UILabel *name, *phase, *time;
@property (nonatomic, strong) UIView *track, *fill;
@property (nonatomic, strong) CtlButton *stop;
@property (nonatomic, copy) NSDictionary *item;          // voce di drugs.active (o dell'adenosina) per il dettaglio
@end
@implementation CtlDrugRow
@end

@implementation CtlDrugsPanel {
    __weak CtlModel *_m;
    NSArray<NSDictionary *> *_catalog; NSInteger _catStatus; BOOL _loading; double _lastTry; NSString *_catFor;
    NSArray<NSArray *> *_tiles;                   // [ids, nome, colore]
    NSInteger _tile;                              // tessera scelta (-1 nessuna)
    NSString *_drug, *_dose, *_route, *_resp;     // voce del catalogo e scelte
    UIView *_compose, *_grid, *_doseRow, *_missBox, *_sep;
    CtlButton *_giveBtn, *_respBtn, *_missBtn;
    NSMutableArray<CtlButton *> *_tileBtns, *_doseBtns, *_routeBtns;
    UILabel *_hint, *_head, *_effL, *_empty, *_missText;
    UIScrollView *_list; NSMutableArray<CtlDrugRow *> *_rows; NSString *_rowSig;
    double _giveAt;
}

+ (NSInteger)activeCount:(NSDictionary *)state {
    NSInteger n = 0;
    for (id a in CtlArr(CtlDict(state[@"drugs"])[@"active"]) ?: @[]) if (!CtlTrue(CtlDict(a)[@"stopped"])) n++;
    return n;
}
+ (NSString *)effectText:(NSDictionary *)effect {
    NSMutableArray *p = [NSMutableArray array];
    NSArray *keys = @[@"hr", @"sys", @"dia", @"rr", @"etco2", @"spo2"], *names = @[@"FC", @"PAs", @"PAd", @"FR", @"EtCO₂", @"SpO₂"];
    for (NSUInteger i = 0; i < keys.count; i++) {
        long v = lround([CtlNum(effect[keys[i]]) doubleValue]);
        if (v) [p addObject:DF(@"%@ %@%ld", names[i], v > 0 ? @"+" : @"−", labs(v))];      // spazio unificatore: a capo solo fra i parametri
    }
    return p.count ? [p componentsJoinedByString:@" · "] : nil;
}

- (NSString *)helpText {
    return @"Tocca un farmaco, controlla la dose (quella standard è già scelta) e tocca «Somministra». Il farmaco parte subito, anche "
            "in «Prepara»: l'effetto arriva sui valori del monitor nel tempo (latenza, salita, massimo, calo) e si somma ai valori che "
            "imposti tu; i cursori non cambiano. «Risposta» (dove c'è) decide come reagisce il paziente. Un'infusione già in corso si "
            "titola: scegli la nuova dose e tocca «Titola». Nell'elenco «In corso» tocca una riga per i segni attesi (sono per te, non "
            "vanno sul monitor); «✕ Interrompi» ferma un bolo (l'effetto sfuma in circa 20 s) o un'infusione (si esaurisce con la sua "
            "emivita). Senza polso i farmaci non hanno effetto emodinamico: contano per il registro e i tempi critici.";
}

- (instancetype)initWithFrame:(CGRect)frame model:(CtlModel *)model {
    if (!(self = [super initWithFrame:frame])) return nil;
    _m = model; _tile = -1;
    _tileBtns = [NSMutableArray array]; _doseBtns = [NSMutableArray array]; _routeBtns = [NSMutableArray array]; _rows = [NSMutableArray array];
    CGFloat W = frame.size.width, H = frame.size.height;
    __weak CtlDrugsPanel *me = self;
    _compose = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 300)]; [self addSubview:_compose];
    // legenda dei gruppi: il colore è quello del parametro su cui agiscono
    CGFloat lx = 0;
    for (NSDictionary *g in DGroups()) {
        UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(lx, 3, 8, 8)]; dot.backgroundColor = g[@"color"]; dot.layer.cornerRadius = 4; [_compose addSubview:dot];
        UILabel *l = CtlLabel(CGRectMake(lx + 12, 0, 160, 14), g[@"name"], 11, YES, CTL_INK2); [l sizeToFit]; l.frame = CGRectMake(lx + 12, 0, ceil(l.bounds.size.width), 14); [_compose addSubview:l];
        lx += 12 + l.bounds.size.width + 16;
    }
    _grid = [[UIView alloc] initWithFrame:CGRectMake(0, 20, W, 4 * 40 + 3 * 6)]; [_compose addSubview:_grid];
    _doseRow = [[UIView alloc] initWithFrame:CGRectMake(0, 204, W, 44)]; [_compose addSubview:_doseRow];
    _hint = CtlLabel(CGRectMake(0, 204, W, 96), @"Tocca un farmaco: la dose standard è già scelta,\npoi «Somministra».", 15, NO, CTL_INK3);
    _hint.numberOfLines = 2; _hint.textAlignment = NSTextAlignmentCenter; [_compose addSubview:_hint];
    _respBtn = [CtlButton buttonWithTitle:@"" style:CtlButtonQuiet color:nil frame:CGRectMake(0, 256, 140, 44) target:nil action:NULL];
    _respBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; _respBtn.maxLines = 2; _respBtn.minFont = 11; _respBtn.accessibilityIdentifier = @"drug.resp";
    _respBtn.layer.borderColor = [CTL_TINT colorWithAlphaComponent:0.55].CGColor;
    _respBtn.onTap = ^{ [me pickResponse]; };
    [_compose addSubview:_respBtn];
    _giveBtn = [CtlButton buttonWithTitle:@"Somministra" style:CtlButtonFilled color:CTL_TINT frame:CGRectMake(0, 256, W, 44) target:nil action:NULL];
    _giveBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(16)]; _giveBtn.maxLines = 2; _giveBtn.minFont = 12; _giveBtn.accessibilityIdentifier = @"drug.give";
    __weak CtlButton *wg = _giveBtn; _giveBtn.onTap = ^{ [me give:wg]; };
    [_compose addSubview:_giveBtn];
    // farmaci in corso: intestazione con l'effetto totale, poi righe di una linea
    _sep = [[UIView alloc] initWithFrame:CGRectMake(0, 304, W, 1)];      // 05/12: corpo alto 466 (barra di stato in cima)
    _sep.backgroundColor = CTL_LINE; [self addSubview:_sep];
    _head = CtlLabel(CGRectMake(0, 305, 140, 28), @"IN CORSO", 11, YES, CTL_INK2); _head.numberOfLines = 2; _head.accessibilityIdentifier = @"drug.head"; [self addSubview:_head];
    _effL = CtlLabel(CGRectMake(140, 305, W - 140, 28), @"", 13, YES, CTL_INK); _effL.textAlignment = NSTextAlignmentRight; _effL.numberOfLines = 2;
    _effL.adjustsFontSizeToFitWidth = YES; _effL.minimumScaleFactor = 0.9; _effL.accessibilityIdentifier = @"drug.effect"; [self addSubview:_effL];
    // tre righe a pagina: con più di tre farmaci si scorre a pagine intere (nessuna riga tagliata a metà)
    _list = [[CtlScrollView alloc] initWithFrame:CGRectMake(0, H - 132, W, 132)]; _list.alwaysBounceVertical = NO; _list.pagingEnabled = YES; _list.accessibilityIdentifier = @"drug.list"; [self addSubview:_list];
    _empty = CtlLabel(CGRectMake(0, 352, W, 40), @"Nessun farmaco in corso.", 13, NO, CTL_INK3); _empty.textAlignment = NSTextAlignmentCenter; [self addSubview:_empty];
    // monitor senza modulo Farmaci (404) o catalogo non letto
    _missBox = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 180)]; _missBox.backgroundColor = CTL_CARD2; _missBox.layer.cornerRadius = 10; _missBox.hidden = YES;
    _missBox.accessibilityIdentifier = @"drug.missing"; [self addSubview:_missBox];
    _missText = CtlLabel(CGRectMake(16, 16, W - 32, 88), @"", 16, YES, CTL_INK); _missText.numberOfLines = 3; _missText.textAlignment = NSTextAlignmentCenter; [_missBox addSubview:_missText];
    _missBtn = [CtlButton buttonWithTitle:@"Riprova" style:CtlButtonQuiet color:nil frame:CGRectMake((W - 160) / 2, 116, 160, 48) target:nil action:NULL];
    _missBtn.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(15)]; _missBtn.maxLines = 1; _missBtn.accessibilityIdentifier = @"drug.retry";
    _missBtn.onTap = ^{ [me reloadCatalog]; };
    [_missBox addSubview:_missBtn];
    return self;
}

#pragma mark - Catalogo

- (void)reloadCatalog { _catalog = nil; _catStatus = 0; _loading = NO; _lastTry = 0; [self loadCatalog]; [self refresh]; }
- (void)loadCatalog {
    if (_loading) return;
    _loading = YES; _lastTry = CACurrentMediaTime();
    NSString *forName = _m.monitorName ?: @"";
    __weak CtlDrugsPanel *me = self;
    [_m api:@"GET" path:@"/api/v1/drugs" body:nil done:^(NSInteger status, NSDictionary *b) {
        dispatch_async(dispatch_get_main_queue(), ^{ [me catalogStatus:status body:b monitor:forName]; });
    }];
}
- (void)catalogStatus:(NSInteger)status body:(NSDictionary *)b monitor:(NSString *)forName {
    _loading = NO; _catFor = forName;
    NSArray *d = CtlArr(CtlDict(b)[@"drugs"]);
    if (status == 200 && d.count) { _catalog = d; _catStatus = 200; [self buildGrid]; }
    else _catStatus = status == 404 ? 404 : (status == 0 ? 0 : -1);
    [self refresh];
}
- (NSDictionary *)def:(NSString *)drugId {
    if ([drugId isEqualToString:kAdeno])
        return @{@"id": kAdeno, @"name": @"Adenosina", @"kind": @"bolus", @"default_dose": @"6", @"default_response": @"auto",
                 @"doses": @[@{@"id": @"6", @"label": @"6 mg"}, @{@"id": @"12", @"label": @"12 mg"}], @"routes": @[@{@"id": @"ev", @"label": @"EV"}],
                 @"responses": @[@{@"id": @"auto", @"label": @"Automatico", @"hint": @"l'esito lo decide il ritmo"},
                                 @{@"id": @"convert", @"label": @"Converte", @"hint": @"TPSV: torna il ritmo sinusale"},
                                 @{@"id": @"recur", @"label": @"Recidiva", @"hint": @"TPSV: converte e riparte dopo qualche secondo"},
                                 @{@"id": @"slow_only", @"label": @"Solo rallentamento", @"hint": @"flutter e FA: la frequenza cala, il ritmo resta"}]};
    for (NSDictionary *d in _catalog) if ([CtlStr(d[@"id"]) isEqualToString:drugId]) return d;
    return nil;
}
- (NSString *)labelOf:(NSString *)iid in:(id)arr {
    for (id x in CtlArr(arr) ?: @[]) if ([DStr(CtlDict(x)[@"id"]) isEqualToString:iid]) return CtlStr(CtlDict(x)[@"label"]) ?: iid;
    return iid ?: @"";
}
// dose con l'unità (le infusioni la scrivono a parte nel catalogo); nella tessera con più voci il bolo porta la via (0,4 mg SL)
- (NSString *)doseText:(NSString *)dose drug:(NSString *)drugId {
    NSDictionary *d = [self def:drugId];
    NSString *l = [self labelOf:dose in:d[@"doses"]], *u = CtlStr(d[@"unit"]);
    NSString *t = u.length && ![l hasSuffix:u] ? DF(@"%@ %@", l, u) : l;
    if (_tile >= 0 && [_tiles[_tile][0] count] > 1 && ![CtlStr(d[@"kind"]) isEqualToString:@"infusion"])
        t = DF(@"%@ %@", t, [self labelOf:DStr(d[@"default_route"]) in:d[@"routes"]]);
    return t;
}
// testo della chip: numero sopra, unità o via sotto (le barre di «µg/kg/min» non vanno spezzate)
- (NSString *)chipText:(NSString *)dose drug:(NSString *)drugId {
    NSDictionary *d = [self def:drugId];
    NSString *l = [self labelOf:dose in:d[@"doses"]], *u = CtlStr(d[@"unit"]);
    if (u.length && ![l hasSuffix:u]) return DF(@"%@\n%@", l, u);
    if (_tile >= 0 && [_tiles[_tile][0] count] > 1 && ![CtlStr(d[@"kind"]) isEqualToString:@"infusion"])
    {   // «0,4 / mg SL»: numero sopra, unità e via sotto
        NSRange sp = [l rangeOfString:@" "]; NSString *rl = [self labelOf:DStr(d[@"default_route"]) in:d[@"routes"]];
        return sp.location != NSNotFound ? DF(@"%@\n%@ %@", [l substringToIndex:sp.location], [l substringFromIndex:sp.location + 1], rl) : DF(@"%@\n%@", l, rl);
    }
    return l;
}
- (NSDictionary *)runningInfusion:(NSString *)drugId {
    for (id x in CtlArr(CtlDict(_m.state[@"drugs"])[@"active"]) ?: @[]) {
        NSDictionary *a = CtlDict(x);
        if ([CtlStr(a[@"drug"]) isEqualToString:drugId] && [CtlStr(a[@"kind"]) isEqualToString:@"infusion"] && !CtlTrue(a[@"stopped"])) return a;
    }
    return nil;
}

#pragma mark - Griglia e scelte

- (void)buildGrid {
    for (UIView *v in [_grid.subviews copy]) [v removeFromSuperview];
    [_tileBtns removeAllObjects];
    NSMutableArray *tiles = [NSMutableArray array]; NSMutableSet *used = [NSMutableSet setWithObject:kAdeno];
    for (NSDictionary *g in DGroups())
        for (NSArray *ids in g[@"tiles"]) {
            NSMutableArray *have = [NSMutableArray array];
            for (NSString *i in ids) if ([self def:i]) { [have addObject:i]; [used addObject:i]; }
            if (have.count) [tiles addObject:@[have, [DTileName(have.firstObject, [self def:have.firstObject]) stringByReplacingOccurrencesOfString:@" mg" withString:@"\u00a0mg"], g[@"color"]]];
        }
    for (NSDictionary *d in _catalog) {          // voci del catalogo nuove (monitor più recente): in coda
        NSString *i = CtlStr(d[@"id"]); if (!i || [used containsObject:i]) continue;
        [tiles addObject:@[@[i], CtlStr(d[@"name"]) ?: i, CTL_INK2]];
    }
    _tiles = tiles;
    CGFloat W = _grid.bounds.size.width; NSInteger cols = 4, rows = (tiles.count + cols - 1) / cols;
    CGFloat cw = (W - (cols - 1) * 8) / cols, th = rows > 4 ? floor((178.0 - (rows - 1) * 6) / rows) : 40;
    __weak CtlDrugsPanel *me = self;
    for (NSUInteger i = 0; i < tiles.count; i++) {
        NSArray *t = tiles[i];
        CtlButton *b = [CtlButton buttonWithTitle:t[1] style:CtlButtonQuiet color:nil frame:CGRectMake((i % cols) * (cw + 8), (i / cols) * (th + 6), cw, th) target:nil action:NULL];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; b.minFont = 11.5;
        // un nome che sta su una riga (anche rimpicciolito fino a 11.5) non va a capo («Adrenalina inf.»)
        b.padLeft = 6;      // il testo non tocca la striscia colorata
        b.maxLines = ceil([t[1] sizeWithAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:CtlFS(11.5)]}].width) <= cw - 22 ? 1 : 2;
        b.accessibilityIdentifier = [@"drug.tile." stringByAppendingString:[t[0] firstObject]];
        // striscia colorata a 6 dal bordo (non lo tocca)
        UIView *stripe = [[UIView alloc] initWithFrame:CGRectMake(6, 7, 4, th - 14)]; stripe.backgroundColor = t[2]; stripe.layer.cornerRadius = 2; stripe.userInteractionEnabled = NO; [b addSubview:stripe];
        NSInteger idx = (NSInteger)i;
        b.onTap = ^{ [me selectTile:idx]; [me refresh]; };
        [_grid addSubview:b]; [_tileBtns addObject:b];
    }
    if (_tile >= (NSInteger)tiles.count) _tile = -1;
}
- (void)selectTile:(NSInteger)i {
    if (i < 0 || i >= (NSInteger)_tiles.count) return;
    _tile = i;
    NSArray *ids = _tiles[i][0];
    // un'infusione in corso fra le voci della tessera: si parte da lei (dose in corso; la titolazione sceglie la nuova)
    NSDictionary *run = nil; for (NSString *x in ids) if ((run = [self runningInfusion:x])) break;
    _drug = nil;
    [self choose:run ? CtlStr(run[@"drug"]) : ids.firstObject dose:run ? DStr(run[@"dose"]) : nil];
    if (run) { _resp = DStr(run[@"response"]) ?: _resp; _route = DStr(run[@"route"]) ?: _route; }
    [self buildDoses];
}
- (void)choose:(NSString *)drugId dose:(NSString *)dose {
    NSDictionary *d = [self def:drugId]; if (!d) return;
    BOOL same = [drugId isEqualToString:_drug];
    _drug = drugId;
    _dose = dose ?: DStr(d[@"default_dose"]) ?: DStr(CtlDict(CtlArr(d[@"doses"]).firstObject)[@"id"]);
    if (!same) {
        _route = DStr(d[@"default_route"]) ?: DStr(CtlDict(CtlArr(d[@"routes"]).firstObject)[@"id"]);
        _resp = DStr(d[@"default_response"]) ?: DStr(CtlDict(CtlArr(d[@"responses"]).firstObject)[@"id"]);
    }
}
// chip delle dosi: tutte le voci della tessera (nitroglicerina: 0,4 mg SL e le dosi dell'infusione), con l'unità
- (void)buildDoses {
    for (UIView *v in [_doseRow.subviews copy]) [v removeFromSuperview];
    for (CtlButton *b in _routeBtns) [b removeFromSuperview];
    [_doseBtns removeAllObjects]; [_routeBtns removeAllObjects];
    if (_tile < 0) return;
    NSMutableArray *opts = [NSMutableArray array];
    for (NSString *x in _tiles[_tile][0])
        for (id y in CtlArr([self def:x][@"doses"]) ?: @[]) [opts addObject:@[x, DStr(CtlDict(y)[@"id"]) ?: @""]];
    CGFloat W = _doseRow.bounds.size.width, n = MAX(1, opts.count), cw = (W - (n - 1) * 8) / n;
    __weak CtlDrugsPanel *me = self;
    for (NSUInteger i = 0; i < opts.count; i++) {
        NSArray *o = opts[i];
        CtlButton *b = [CtlButton buttonWithTitle:[self chipText:o[1] drug:o[0]] style:CtlButtonQuiet color:nil frame:CGRectMake(i * (cw + 8), 0, cw, 44) target:nil action:NULL];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; b.maxLines = 2; b.minFont = 11.5;
        b.accessibilityIdentifier = DF(@"drug.dose.%@.%@", o[0], o[1]);
        b.onTap = ^{ CtlDrugsPanel *s = me; if (!s) return; [s choose:o[0] dose:o[1]]; [s buildRoutes]; [s refresh]; };
        [_doseRow addSubview:b]; [_doseBtns addObject:b];
    }
    [self buildRoutes];
}
// via: solo se è una scelta vera (naloxone EV / IM)
- (void)buildRoutes {
    for (CtlButton *b in _routeBtns) [b removeFromSuperview];
    [_routeBtns removeAllObjects];
    NSArray *routes = CtlArr([self def:_drug][@"routes"]) ?: @[];
    if (routes.count < 2) return;
    __weak CtlDrugsPanel *me = self;
    for (NSUInteger i = 0; i < routes.count; i++) {
        NSString *rid = DStr(CtlDict(routes[i])[@"id"]) ?: @"";
        CtlButton *b = [CtlButton buttonWithTitle:CtlStr(CtlDict(routes[i])[@"label"]) ?: rid style:CtlButtonQuiet color:nil frame:CGRectMake(i * 72, 256, 64, 44) target:nil action:NULL];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; b.maxLines = 1; b.minFont = 11; b.accessibilityIdentifier = [@"drug.route." stringByAppendingString:rid];
        b.onTap = ^{ CtlDrugsPanel *s = me; if (!s) return; s->_route = rid; [s refresh]; };
        [_compose addSubview:b]; [_routeBtns addObject:b];
    }
}
- (void)paint:(CtlButton *)b on:(BOOL)on title:(NSString *)t {
    NSString *tt = on ? [@"● " stringByAppendingString:t] : t;
    if (![[b titleForState:UIControlStateNormal] isEqualToString:tt]) [b setTitle:tt forState:UIControlStateNormal];
    [b setStyle:on ? CtlButtonTinted : CtlButtonQuiet color:on ? CTL_TINT : nil];
    b.layer.borderWidth = on ? CTL_T(2, 1.5) : CTL_T(1, 0);
    b.layer.borderColor = (on ? CTL_TINT : CTL_HAIR(0.08)).CGColor;
}
- (void)pickResponse {
    NSDictionary *d = [self def:_drug]; NSArray *rs = CtlArr(d[@"responses"]); if (rs.count < 2) return;
    BOOL ad = [_drug isEqualToString:kAdeno];
    CtlSheet *a = [CtlSheet actions:DF(@"%@: %@", CtlStr(d[@"name"]), ad ? @"esito" : @"risposta del paziente") message:nil];
    a.columns = 1; a.idPrefix = @"drugresp";
    __weak CtlDrugsPanel *me = self;
    for (id x in rs) {
        NSString *rid = DStr(CtlDict(x)[@"id"]);
        CtlSheetItem *it = [CtlSheetItem itemWithTitle:CtlStr(CtlDict(x)[@"label"]) ?: rid handler:^(CtlButton *b) { CtlDrugsPanel *s = me; if (!s) return; s->_resp = rid; [s refresh]; }];
        it.sub = CtlStr(CtlDict(x)[@"hint"]); it.ident = [@"drugresp." stringByAppendingString:rid];
        it.selected = [rid isEqualToString:_resp]; it.selectedText = @"● Scelta";
        [a addItem:it];
    }
    a.cancelTitle = @"Chiudi";
    [a present];
}
- (void)give:(CtlButton *)b {
    double now = CACurrentMediaTime(); if (now - _giveAt < 1.0) return;
    NSDictionary *d = [self def:_drug]; if (!d || !_dose) return;
    _giveAt = now;
    NSString *name = CtlStr(d[@"name"]) ?: _drug, *dt = [self doseText:_dose drug:_drug];
    if ([_drug isEqualToString:kAdeno]) {
        if (self.send) self.send(b, @"drug_adenosine", @{@"dose_mg": @([_dose integerValue]), @"outcome": _resp ?: @"auto"}, nil, DF(@"Eseguito dal monitor: adenosina %@", dt));
        return;
    }
    NSMutableDictionary *v = [@{@"drug": _drug, @"dose": _dose} mutableCopy];
    if (_route) v[@"route"] = _route;
    if (_resp) v[@"response"] = _resp;
    NSDictionary *run = [self runningInfusion:_drug];
    NSString *ok = run ? DF(@"Eseguito dal monitor: %@ %@ → %@", name, CtlStr(run[@"dose_label"]) ?: @"", dt)
                       : DF(@"Eseguito dal monitor: %@ %@ %@", name, dt, [self labelOf:_route in:d[@"routes"]]);
    if (self.send) self.send(b, @"give_drug", v, nil, ok);
}

#pragma mark - Aggiornamento

- (void)refresh {
    NSString *mon = _m.monitorName ?: @"";
    if (_catFor && ![_catFor isEqualToString:mon]) { _catalog = nil; _catStatus = 0; _catFor = nil; _drug = nil; _tile = -1; }
    // catalogo: una volta; se non letto (collegamento) si riprova ogni 5 s, dopo un 404 solo con «Riprova»
    if (!_catalog && !_loading && _catStatus != 404 && CACurrentMediaTime() - _lastTry > 5) [self loadCatalog];
    BOOL missing = !_catalog;
    _missBox.hidden = !missing; _compose.hidden = missing;
    if (missing) {
        _missText.text = _catStatus == 404 ? @"Il monitor non ha ancora il modulo Farmaci: aggiornalo."
                       : (_catStatus == -1 ? @"Catalogo dei farmaci non letto: il monitor non ha risposto." : @"Leggo il catalogo dei farmaci dal monitor…");
        _missText.textColor = _catStatus == 404 ? CTL_AMBER : CTL_INK;
        _missBtn.hidden = _catStatus != 404 && _catStatus != -1;
    } else [self refreshCompose];
    [self refreshList:CtlDict((_m.state ?: @{})[@"drugs"]) hidden:missing];
}
- (void)refreshCompose {
    for (NSUInteger i = 0; i < _tileBtns.count; i++) {      // tessera scelta: tinta con il bordo (senza «●»: il nome resta su una riga)
        CtlButton *t = _tileBtns[i]; BOOL on = (NSInteger)i == _tile;
        [t setStyle:on ? CtlButtonTinted : CtlButtonQuiet color:on ? CTL_TINT : nil];
        t.layer.borderWidth = on ? CTL_T(2, 1.5) : CTL_T(1, 0); t.layer.borderColor = (on ? CTL_TINT : CTL_HAIR(0.08)).CGColor;
    }
    BOOL sel = _tile >= 0; NSDictionary *d = sel ? [self def:_drug] : nil;
    _hint.hidden = sel; _doseRow.hidden = !sel; _giveBtn.hidden = !sel;
    NSArray *rs = CtlArr(d[@"responses"]) ?: @[];
    BOOL hasResp = sel && rs.count > 1;
    _respBtn.hidden = !hasResp;
    if (!sel) return;
    // chip: la scelta attuale tinta con «●»
    for (CtlButton *b in _doseBtns) {
        NSString *rest = [b.accessibilityIdentifier substringFromIndex:10];          // «drug.dose.»
        NSRange r = [rest rangeOfString:@"."];
        NSString *x = [rest substringToIndex:r.location], *dose = [rest substringFromIndex:r.location + 1];
        [self paint:b on:[x isEqualToString:_drug] && [dose isEqualToString:_dose] title:[self chipText:dose drug:x]];
    }
    for (CtlButton *b in _routeBtns) { NSString *rid = [b.accessibilityIdentifier substringFromIndex:11]; [self paint:b on:[rid isEqualToString:_route] title:[self labelOf:rid in:d[@"routes"]]]; }
    CGFloat x = _routeBtns.count ? CGRectGetMaxX(_routeBtns.lastObject.frame) + 8 : 0;
    if (hasResp) {
        BOOL ad = [_drug isEqualToString:kAdeno];
        NSString *rt = DF(@"%@:\n%@ ›", ad ? @"Esito" : @"Risposta", [self labelOf:_resp in:rs]);
        if (![[_respBtn titleForState:UIControlStateNormal] isEqualToString:rt]) [_respBtn setTitle:rt forState:UIControlStateNormal];
        _respBtn.frame = CGRectMake(x, 256, 140, 44); x += 148;
    }
    _giveBtn.frame = CGRectMake(x, 256, self.bounds.size.width - x, 44);
    // tasto: «Somministra <farmaco> <dose>»; con l'infusione dello stesso farmaco già in corso «Titola … a <dose>»
    NSString *name = CtlStr(d[@"name"]) ?: _drug, *dt = [self doseText:_dose drug:_drug];
    NSDictionary *run = [self runningInfusion:_drug];
    BOOL same = run && [DStr(run[@"dose"]) isEqualToString:_dose];
    NSString *br = [dt containsString:@"/"] ? @"\n" : @" ";       // «µg/kg/min» intera sulla seconda riga
    NSString *gt = run ? (same ? DF(@"%@ già a%@%@", name, br, dt) : DF(@"Titola %@%@a %@", name, br, dt)) : DF(@"Somministra %@%@%@", name, br, dt);
    if (![[_giveBtn titleForState:UIControlStateNormal] isEqualToString:gt]) [_giveBtn setTitle:gt forState:UIControlStateNormal];
    _giveBtn.enabled = !same;
    [_giveBtn setStyle:same ? CtlButtonQuiet : CtlButtonFilled color:same ? nil : CTL_TINT];
    BOOL obs = self.observing && self.observing();
    if (obs) [_giveBtn setTag:nil fill:CTL_AMBER icon:@"lock"]; else [_giveBtn setTag:nil fill:nil icon:nil];
}
- (void)refreshList:(NSDictionary *)drugs hidden:(BOOL)hidden {
    NSMutableArray *items = [NSMutableArray array];
    // adenosina in circolo o in effetto (comando a parte): una riga come gli altri, senza «Interrompi»
    NSDictionary *ad = CtlDict(_m.state[@"adenosine"]); NSString *aph = CtlStr(ad[@"phase"]);
    if ([aph isEqualToString:@"circulating"] || [aph isEqualToString:@"effect"]) [items addObject:@{@"adeno": ad}];
    for (id x in CtlArr(drugs[@"active"]) ?: @[]) if (CtlDict(x)) [items addObject:x];
    _list.hidden = hidden; _head.hidden = hidden; _effL.hidden = hidden; _sep.hidden = hidden;
    _empty.hidden = hidden || items.count > 0;
    if (hidden) return;
    _head.text = items.count ? DF(@"IN CORSO · %lu%@\nEFFETTO TOTALE", (unsigned long)items.count, items.count > 3 ? @" · SCORRI" : @"") : @"IN CORSO";
    NSString *eff = [CtlDrugsPanel effectText:CtlDict(drugs[@"effect"])];
    BOOL noPulse = drugs[@"pulse"] && !CtlTrue(drugs[@"pulse"]);
    _effL.text = noPulse && items.count ? @"senza polso: nessun effetto emodinamico" : (eff ?: (items.count ? @"ancora nessuno" : @""));
    _effL.textColor = noPulse ? CTL_AMBER : (eff ? CTL_INK : CTL_INK3);
    // righe: ricostruite solo quando cambia l'elenco, poi aggiornate al loro posto
    NSMutableArray *ids = [NSMutableArray array];
    for (NSDictionary *a in items) [ids addObject:a[@"adeno"] ? @"ad" : (DStr(a[@"id"]) ?: @"x")];
    NSString *sig = [ids componentsJoinedByString:@","];
    CGFloat W = _list.bounds.size.width, rh = 40, gap = 4;
    if (![sig isEqualToString:_rowSig]) {
        _rowSig = sig;
        for (CtlDrugRow *r in _rows) [r removeFromSuperview];
        [_rows removeAllObjects];
        for (NSUInteger i = 0; i < items.count; i++) { CtlDrugRow *r = [self rowAt:i * (rh + gap) width:W height:rh ident:ids[i]]; [_list addSubview:r]; [_rows addObject:r]; }
        _list.contentSize = CGSizeMake(W, ceil(items.count / 3.0) * 3 * (rh + gap));
        if (items.count > 3) [_list flashScrollIndicators];
    }
    BOOL obs = self.observing && self.observing();
    for (NSUInteger i = 0; i < items.count && i < _rows.count; i++) {
        NSDictionary *a = items[i]; CtlDrugRow *r = _rows[i]; r.item = a;
        NSString *nm, *pl, *tm; double f; BOOL stopped = NO; UIColor *pc;
        if (a[@"adeno"]) {
            NSDictionary *x = a[@"adeno"]; BOOL eff = [CtlStr(x[@"phase"]) isEqualToString:@"effect"];
            nm = DF(@"Adenosina %@ mg ›", DNum(x[@"dose_mg"]));
            pl = eff ? @"EFFETTO" : @"In circolo"; pc = DPhaseColor(eff ? @"effect" : @"circulating", NO);
            f = eff ? 1 : 0.5; tm = DF(@"%lds", lround([(eff ? x[@"remaining_s"] : x[@"effect_in_s"]) doubleValue]));
            r.stop.hidden = YES;
        } else {
            stopped = CtlTrue(a[@"stopped"]); NSString *ph = CtlStr(a[@"phase"]) ?: @"";
            pc = DPhaseColor(ph, stopped);
            NSString *dl = [CtlStr(a[@"dose_label"]) ?: @"" stringByReplacingOccurrencesOfString:@" " withString:@"\u00a0"];
            nm = DF(@"%@%@%@\u00a0›", CtlStr(a[@"name"]) ?: @"", [dl containsString:@"/"] ? @"\n" : @" ", dl);      // «µg/kg/min» intera sotto il nome
            // 05/12: fonte (evento farmaco segnato a monitor dai partecipanti; doppione monitor/regia contato una volta)
            NSString *src = [CtlStr(a[@"source"]) isEqualToString:@"monitor"] ? @"dal monitor" : [CtlStr(a[@"also"]) containsString:@"monitor"] ? @"anche dal monitor" : nil;
            if (src && ![dl containsString:@"/"]) nm = DF(@"%@\n%@", nm, src);
            pl = stopped ? @"Interrotto" : (CtlStr(a[@"phase_label"]) ?: ph);
            NSNumber *pr = CtlNum(a[@"progress"]);
            f = pr ? pr.doubleValue : [CtlNum(a[@"level"]) doubleValue];
            tm = DClock([CtlNum(a[@"elapsed_s"]) doubleValue]);
            r.stop.hidden = NO; r.stop.enabled = !stopped; r.stop.alpha = stopped ? 0.4 : 1;
            if (obs && !stopped) [r.stop setTag:nil fill:CTL_AMBER icon:@"lock"]; else [r.stop setTag:nil fill:nil icon:nil];
        }
        f = MAX(0, MIN(1, f));
        if (![r.name.text isEqualToString:nm]) r.name.text = nm;
        r.phase.text = pl; r.time.text = tm;
        r.fill.frame = CGRectMake(0, 0, MAX(f > 0 ? 6 : 0, r.track.bounds.size.width * f), r.track.bounds.size.height);
        r.fill.backgroundColor = [pc colorWithAlphaComponent:0.45];
        r.track.layer.borderColor = [pc colorWithAlphaComponent:0.8].CGColor;
    }
}
// riga: [nome dose ›] [barra con la fase] [tempo] [✕ Interrompi]; il tocco della riga apre il dettaglio
- (CtlDrugRow *)rowAt:(CGFloat)y width:(CGFloat)W height:(CGFloat)h ident:(NSString *)iid {
    CtlDrugRow *r = [[CtlDrugRow alloc] initWithFrame:CGRectMake(0, y, W, h)];
    r.backgroundColor = CTL_CARD2; r.layer.cornerRadius = 8; r.accessibilityIdentifier = [@"drug.row." stringByAppendingString:iid];
    CGFloat bw = 108, tx = W - bw - 4 - 40, px = 164, pw = tx - px - 6;
    r.name = CtlLabel(CGRectMake(10, 0, px - 16, h), @"", 14, YES, CTL_INK); r.name.numberOfLines = 2; r.name.adjustsFontSizeToFitWidth = YES; r.name.minimumScaleFactor = 0.82; r.name.userInteractionEnabled = NO; [r addSubview:r.name];
    r.track = [[UIView alloc] initWithFrame:CGRectMake(px, (h - 26) / 2, pw, 26)]; r.track.backgroundColor = CTL_HAIR(0.06);
    r.track.layer.cornerRadius = 6; r.track.layer.borderWidth = 1; r.track.clipsToBounds = YES; r.track.userInteractionEnabled = NO; [r addSubview:r.track];
    r.fill = [[UIView alloc] initWithFrame:CGRectZero]; [r.track addSubview:r.fill];
    r.phase = CtlLabel(CGRectMake(px + 4, (h - 26) / 2, pw - 8, 26), @"", 12.5, YES, CTL_INK); r.phase.textAlignment = NSTextAlignmentCenter;
    r.phase.adjustsFontSizeToFitWidth = YES; r.phase.minimumScaleFactor = 0.9; r.phase.userInteractionEnabled = NO; r.phase.accessibilityIdentifier = [@"drug.phase." stringByAppendingString:iid]; [r addSubview:r.phase];
    r.time = CtlLabel(CGRectMake(tx, 0, 40, h), @"", 13, YES, CTL_INK2); r.time.font = CtlDigits(13, YES); r.time.textAlignment = NSTextAlignmentRight; r.time.userInteractionEnabled = NO; [r addSubview:r.time];
    CtlButton *s = [CtlButton buttonWithTitle:@"✕ Interrompi" style:CtlButtonQuiet color:nil frame:CGRectMake(W - bw, 0, bw, h) target:nil action:NULL];
    s.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; s.maxLines = 1; s.minFont = 11.5; s.accessibilityIdentifier = [@"drug.stop." stringByAppendingString:iid];
    [s setTitleColor:CTL_WARN_RED forState:UIControlStateNormal];
    __weak CtlDrugsPanel *me = self; __weak CtlButton *ws = s; __weak CtlDrugRow *wr = r;
    s.onTap = ^{ CtlDrugsPanel *p = me; if (!p || !p.send) return; NSNumber *n = CtlNum(wr.item[@"id"]); if (!n) return;
        p.send(ws, @"stop_drug", nil, @{@"id": n}, DF(@"Eseguito dal monitor: %@ interrotto", CtlStr(wr.item[@"name"]) ?: @"farmaco")); };
    [r addSubview:s]; r.stop = s;
    [r addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
    return r;
}
// dettaglio di una riga: fase, tempi, risposta, effetto e segni attesi (per l'istruttore, non vanno sul monitor)
- (void)rowTapped:(CtlDrugRow *)r {
    NSDictionary *a = r.item; if (!a) return;
    NSString *title, *msg;
    if (a[@"adeno"]) {
        NSDictionary *x = a[@"adeno"];
        title = DF(@"Adenosina %@ mg", DNum(x[@"dose_mg"]));
        msg = DF(@"%@%@", CtlStr(x[@"text"]) ?: @"", CtlStr(x[@"cue"]).length ? DF(@"\n\nDa recitare (non va sul monitor): %@", x[@"cue"]) : @"");
    } else {
        title = DF(@"%@ %@ %@", CtlStr(a[@"name"]) ?: @"", CtlStr(a[@"dose_label"]) ?: @"", CtlStr(a[@"route_label"]) ?: @"");
        NSMutableArray *l = [NSMutableArray array];
        BOOL st = CtlTrue(a[@"stopped"]);
        NSString *ph = st ? @"interrotto, l'effetto si esaurisce" : (CtlStr(a[@"phase_label"]) ?: @"");
        NSNumber *nx = CtlNum(a[@"next_s"]);
        [l addObject:DF(@"Fase: %@%@ · da %@", ph, nx && !st ? DF(@" · prossima fase fra %@", DClock(nx.doubleValue)) : @"", DClock([CtlNum(a[@"elapsed_s"]) doubleValue]))];
        if ([CtlStr(a[@"source"]) isEqualToString:@"monitor"]) [l addObject:CtlStr(a[@"also"]) ? @"Fonte: segnato a monitor dai partecipanti e anche dalla regia (contato una volta)" : @"Fonte: segnato a monitor dai partecipanti"];
        else if ([CtlStr(a[@"also"]) containsString:@"monitor"]) [l addObject:@"Fonte: regia, segnato anche a monitor (contato una volta)"];
        if (CtlStr(a[@"response_label"])) [l addObject:DF(@"Risposta del paziente: %@", a[@"response_label"])];
        [l addObject:DF(@"Effetto adesso: %@", [CtlDrugsPanel effectText:CtlDict(a[@"effect"])] ?: @"nessuno")];
        if (CtlStr(a[@"cue"]).length) [l addObject:DF(@"\nSegni attesi (per te, non vanno sul monitor): %@", a[@"cue"])];
        msg = [l componentsJoinedByString:@"\n"];
    }
    CtlSheet *s = [CtlSheet actions:title message:msg];
    s.cancelTitle = @"Chiudi"; s.idPrefix = @"drugdet";
    [s present];
}
@end
