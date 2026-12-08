// similFranz Controller — regia, pannello centrale: parametri (cursori semplici dell'iPad), ritmi con insorgenza e ampiezza della
// FV, morfologia ECG, terapia elettrica e regia DAE, malfunzionamenti del dispositivo, esito delle scariche, monitor e allarmi,
// Sala in diretta. Portato da CtlViewController.kt (Android), 0.4.0.
#import "CtlVCPrivate.h"
#import "CtlDrugsPanel.h"
#import "CtlEcgMorph.h"
#import "CtlSala.h"
#import "CtlMancanti.h"
#import "CtlSound.h"

#pragma mark - Malfunzionamenti: testi

static NSArray<NSString *> *FaultKinds(void) {
    return @[@"battery_low", @"battery_replace", @"battery_dead", @"pads_expired", @"pads_damaged", @"pads_unplugged", @"pads_poor_contact",
             @"maintenance", @"service_required", @"temperature", @"charge_fault", @"shock_button_stuck", @"memory_full"];
}
static NSString *FaultName(NSString *k) {
    return @{@"battery_low": @"Batteria quasi scarica", @"battery_replace": @"Batteria da sostituire (critica)", @"battery_dead": @"Batteria esaurita o assente",
             @"pads_expired": @"Placche scadute", @"pads_damaged": @"Placche danneggiate / confezione aperta", @"pads_unplugged": @"Cavo delle placche staccato dal dispositivo",
             @"pads_poor_contact": @"Contatto scarso / impedenza alta", @"maintenance": @"Autotest fallito (non critico)", @"service_required": @"Guasto: chiamare l'assistenza",
             @"temperature": @"Temperatura fuori intervallo", @"charge_fault": @"Errore di carica/scarica interno", @"shock_button_stuck": @"Tasto di scarica bloccato",
             @"memory_full": @"Memoria piena"}[k] ?: k;
}
static NSString *FaultFixTitle(NSString *k) {
    if ([k hasPrefix:@"battery_"]) return @"Batteria sostituita";
    if ([k isEqualToString:@"pads_expired"] || [k isEqualToString:@"pads_damaged"]) return @"Placche sostituite";
    return @{@"pads_unplugged": @"Cavo ricollegato", @"pads_poor_contact": @"Placche riapplicate", @"temperature": @"Spostato in ambiente idoneo", @"memory_full": @"Dati scaricati"}[k] ?: @"Assistenza eseguita";
}
static NSString *FaultVoice(NSString *key) {
    return @{@"svc": @"Unità guasta. Richiedere assistenza. Continuare la RCP.", @"battery_low": @"Batteria scarica.", @"battery_replace": @"Sostituire la batteria.",
             @"pads_expired": @"Piastre scadute. Sostituire le piastre.", @"pads_damaged": @"Sostituire le piastre.", @"maintenance": @"Manutenzione necessaria. Continuare il soccorso.",
             @"shock_stuck": @"Rilasciare il pulsante di scarica."}[key] ?: @"";
}
static NSString *FaultScreen(NSString *layout, NSString *key) {
    if ([key isEqualToString:@"svc"]) return [layout isEqualToString:@"extrah"] ? @"GUASTO TERAPIA — ASSISTENZA" : ([layout isEqualToString:@"generic_icu"] ? @"DEFIBRILLATORE NON DISPONIBILE" : @"UNITÀ GUASTA — RICHIEDERE ASSISTENZA");
    if ([key isEqualToString:@"battery_low"]) return [layout isEqualToString:@"extrah"] ? @"BATTERIA BASSA" : @"BATTERIA SCARICA";
    if ([key isEqualToString:@"battery_replace"]) return [layout isEqualToString:@"extrah"] ? @"SOSTITUIRE BATTERIA" : @"SOSTITUIRE LA BATTERIA";
    return @{@"pads_expired": @"PIASTRE SCADUTE", @"pads_damaged": @"SOSTITUIRE LE PIASTRE", @"maintenance": @"MANUTENZIONE NECESSARIA",
             @"shock_stuck": @"RILASCIARE IL PULSANTE DI SCARICA", @"memory": @"MEMORIA PIENA", @"temperature": @"TEMPERATURA FUORI INTERVALLO"}[key] ?: @"";
}
static NSInteger FaultBeepS(NSString *layout, NSString *kind) {
    BOOL attention = [@[@"battery_low", @"battery_replace", @"pads_expired", @"pads_damaged", @"pads_unplugged", @"maintenance", @"shock_button_stuck"] containsObject:kind];
    if ([layout isEqualToString:@"dae"] || [layout isEqualToString:@"extrah"]) return [kind isEqualToString:@"service_required"] ? 15 : (attention ? 30 : 0);
    return 0;
}
static NSString *FaultHint(NSString *layout, NSString *kind) {
    BOOL dedicated = [layout isEqualToString:@"dae"];
    NSInteger b = FaultBeepS(layout, kind);
    NSString *beep = b == 15 ? @"bip doppio da spento; " : (b == 30 ? @"bip da spento; " : @"");
    NSString *(^said)(NSString *) = ^NSString *(NSString *key) {
        NSString *v = dedicated ? FaultVoice(key) : @"";
        if ([v hasSuffix:@"."]) v = [v substringToIndex:v.length - 1];
        return VCF(@"«%@»", v.length ? v : FaultScreen(layout, key));
    };
    NSDictionary *t = @{
        @"battery_low": VCF(@"all'accensione %@; 6 scariche, poi «da sostituire»", said(@"battery_low")),
        @"battery_replace": VCF(@"%@; 2 scariche, poi non scarica; dopo 3 min acceso si spegne", said(@"battery_replace")),
        @"battery_dead": @"nessuna spia né bip: il dispositivo non si accende",
        @"pads_expired": VCF(@"all'accensione %@; poi funziona del tutto", said(@"pads_expired")),
        @"pads_damaged": VCF(@"con le placche applicate %@: niente analisi né scarica", said(@"pads_damaged")),
        @"pads_unplugged": @"«Collegare il cavo»: niente analisi; conta anche da spento",
        @"pads_poor_contact": @"«Controllare le piastre»: niente analisi finché non le riapplicano",
        @"maintenance": VCF(@"%@: solo un avviso, funziona", said(@"maintenance")),
        @"service_required": VCF(@"«%@»: niente analisi né carica", FaultScreen(layout, @"svc")),
        @"temperature": @"solo la spia di attenzione (nessun bip, nessuna voce); funziona",
        @"charge_fault": @"analizza e carica, poi «Scarica non erogata» (errore interno)",
        @"shock_button_stuck": VCF(@"%@: la scarica non parte", said(@"shock_stuck")),
        @"memory_full": VCF(@"all'accensione «%@»: solo un avviso", FaultScreen(layout, @"memory")) };
    return [beep stringByAppendingString:t[kind] ?: @""];
}
static NSString *FaultReadinessWord(NSString *r, BOOL selfTest) {
    if (selfTest) return @"AUTOTEST";
    return @{@"ready": @"PRONTO", @"attention": @"ATTENZIONE", @"fault": @"GUASTO", @"dark": @"SPENTA"}[r] ?: r.uppercaseString;
}
static UIColor *FaultReadinessColor(NSString *r) { return @{@"ready": CTL_GREEN, @"attention": CTL_ORANGE, @"fault": CTL_RED}[r] ?: CTL_INK3; }
// che cosa vede il partecipante sul dispositivo spento, nel layout attivo
static NSString *FaultReadinessSeen(NSString *layout, NSString *r, BOOL selfTest) {
    if (selfTest) return [layout isEqualToString:@"dae"] ? @"finestrella «AUTOTEST» (spia gialla) per 3 s dopo la batteria nuova" : @"autotest breve (3 s) dopo la batteria nuova";
    NSString *s = nil;
    if ([layout isEqualToString:@"dae"]) s = @{@"ready": @"finestrella «PRONTO» con la spia verde", @"attention": @"finestrella «ATTENZIONE» con la spia ambra, bip periodico",
                                               @"fault": @"finestrella «GUASTO» con la spia rossa, bip doppio", @"dark": @"nessuna spia e nessun bip: sembra scarico"}[r];
    else if ([layout isEqualToString:@"extrah"]) s = @{@"ready": @"spia verde sopra il tasto ACCENSIONE", @"attention": @"spia ambra sopra ACCENSIONE, bip periodico",
                                                       @"fault": @"spia rossa sopra ACCENSIONE, bip doppio", @"dark": @"spia spenta e nessun bip: sembra scarico"}[r];
    else if ([layout isEqualToString:@"generic_icu"]) s = @"monitor da letto, nessuna spia: la batteria compare come allarme tecnico";
    return s ?: @"questo layout non ha ancora la spia da spento: i malfunzionamenti si vedono all'accensione e sulla terapia";
}
// valori rapidi dei pannelli (sotto il cursore); la PA ha le coppie sistolica/diastolica
static NSArray<NSNumber *> *QuickValues(NSString *k) {
    return @{@"spo2_percent": @[@75, @85, @90, @94, @98], @"respiratory_rate_rpm": @[@0, @8, @12, @16, @24, @32], @"etco2_mmhg": @[@10, @20, @35, @45, @60],
             @"temperature_c": @[@34, @35.5, @36.8, @38.5, @40], @"crt_s": @[@1, @2, @3, @4, @6]}[k] ?: @[];
}

@implementation CtlViewController (Editor)

- (void)addUpdater:(void (^)(void))u { [_updaters addObject:[u copy]]; }

#pragma mark - Pannello dei parametri

- (void)buildEditor {
    for (UIView *v in [_edBody.subviews copy]) [v removeFromSuperview];
    [_rows removeAllObjects]; [_rhythmBtn removeAllObjects]; _nibpInfo = nil;
    _onsetBand = nil; _onsetTitleL = nil; _onsetTextL = nil; _onsetBar = nil; _onsetSkipBtn = nil; _vfRow = nil; [_vfBtns removeAllObjects]; _vfInfo1 = nil; _vfInfo2 = nil; _vfInfo3 = nil;
    _condRow = nil; [_condBtns removeAllObjects];
    CGFloat W = _edBody.bounds.size.width;
    NSDictionary *titles = @{@"rhythm": @"Ritmo e frequenza", @"hr": @"Ritmo e frequenza", @"bp": @"Pressione arteriosa", @"spo2": @"Saturazione", @"resp": @"Respiro", @"exam": @"Esame clinico"};
    BOOL heart = [_sel isEqualToString:@"rhythm"] || [_sel isEqualToString:@"hr"];
    [_updaters removeAllObjects];
    _ecgPanel = nil; _ecgNavBtn = nil; _ecgNowL = nil; _ecgNormBtn = nil;
    if ([_sel isEqualToString:@"defib"] || [_sel isEqualToString:@"monitor"]) { [self buildSettings]; _edBuilt = [_sel copy]; return; }
    if ([_sel isEqualToString:@"sala"]) { [self buildSala]; _edBuilt = [_sel copy]; return; }
    if ([_sel isEqualToString:@"ecg"]) { [self buildEcg]; _edBuilt = [_sel copy]; return; }
    if ([_sel isEqualToString:@"drugs"]) { [self buildDrugs]; _edBuilt = [_sel copy]; return; }
    _edTitle.text = titles[_sel];
    BOOL dae = _daeMode.boolValue;
    // nella regia DAE niente regolazione fine della FC: solo i ritmi
    NSArray *keys = dae && heart ? @[] : VCTileParams(_sel);
    _edSub.text = [_sel isEqualToString:@"exam"] ? @"Temperatura e refill arrivano al valore senza transizione (in «Prepara» quando premi «Applica»). Il refill lo valuta il partecipante toccando il monitor, o lo fai valutare tu."
        : (heart && dae ? @"Regia DAE: scegli il ritmo; la frequenza la decide il ritmo. I ritmi di arresto partono sempre subito."
        : (heart ? VCF(@"«Subito»: la FC arriva al valore gradualmente in %ld s. I ritmi di arresto, e l'uscita da un arresto, cambiano di colpo. In «Prepara» il ritmo aspetta «Applica», ma i ritmi di arresto partono sempre subito: lo dice l'etichetta rossa SUBITO sul tasto. In arresto il numero grande della tessera è la sigla del ritmo; la FC impostata vale al ROSC. In FV sotto i ritmi c'è l'ampiezza della FV.", (long)kSubitoSec)
                 : VCF(@"Cursore, − e + (tenere premuto per scorrere) oppure un valore rapido. «Subito»: arriva al valore gradualmente in %ld s; «Prepara»: aspetta «Applica» (riquadro tratteggiato IN ATTESA). Durante una transizione la nota dice «adesso → arrivo».", (long)kSubitoSec)));
    CGFloat y = 0;
    CtlViewController *me = self;
    for (NSString *k in keys) {
        NSDictionary *d = VCPDef(k);
        CtlParamRow *r = [[CtlParamRow alloc] initWithFrame:CGRectMake(0, y, W, 108) title:d[@"title"] unit:d[@"unit"] color:VCPColor(k)
                                                        min:[d[@"min"] doubleValue] max:[d[@"max"] doubleValue] step:[d[@"step"] doubleValue] decimals:[d[@"dec"] integerValue]];
        r.accessibilityIdentifier = [@"row." stringByAppendingString:k];
        r.onChange = ^(double v, BOOL final) { [me param:k changed:v final:final]; };
        [_edBody addSubview:r]; _rows[k] = r;
        y += heart ? 112 : 114;
        NSArray *q = QuickValues(k);
        if (q.count) {
            CGFloat cw = (W - (q.count - 1) * 8) / q.count; NSUInteger i = 0;
            for (NSNumber *v in q) {
                // valore rapido = SCELTA: neutro con il numero nel colore del parametro; quello uguale al valore di adesso è tinto
                // con il bordo pieno (prima tutti tinti: sembravano tutti selezionati)
                UIColor *pc = VCPColor(k); double step = MAX([d[@"step"] doubleValue], 0.0001);
                CtlButton *b = [CtlButton buttonWithTitle:VCNum(v, [d[@"dec"] integerValue]) style:CtlButtonQuiet color:nil frame:CGRectMake(i * (cw + 8), y, cw, 44) target:nil action:NULL];
                b.titleLabel.font = CtlDigits(17, YES); b.maxLines = 1;
                b.accessibilityIdentifier = VCF(@"quick.%@.%@", k, v);
                b.onTap = ^{ [me.view endEditing:YES]; [me->_rows[k] debugSet:v.doubleValue]; };
                [_edBody addSubview:b]; i++;
                __weak CtlButton *wb = b;
                [self addUpdater:^{ CtlParamRow *r = me->_rows[k]; [me paintChoice:wb on:r && fabs(r.value - v.doubleValue) < step / 2 color:pc]; }];
            }
            y += 56;
        }
        if (heart) {      // la barra «Morfologia ECG» sotto la FC: una riga sola con la morfologia di adesso e «Modifica ›»
            [self ecgBarAt:y width:W]; y += 44;
        }
    }
    if ([_sel isEqualToString:@"bp"]) {
        NSArray *presets = @[@[@"Shock", @70, @40], @[@"Ipotesa", @90, @55], @[@"Normale", @120, @80], @[@"Ipertesa", @170, @100], @[@"Crisi", @220, @125]];
        CGFloat cw = (W - 4 * 8) / 5; NSUInteger i = 0;
        for (NSArray *p in presets) {
            CtlButton *b = [CtlButton buttonWithTitle:VCF(@"%@\n%@/%@", p[0], p[1], p[2]) style:CtlButtonQuiet color:nil frame:CGRectMake(i * (cw + 8), y, cw, 52) target:nil action:NULL];
            b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; b.accessibilityIdentifier = [@"bp." stringByAppendingString:p[0]];
            b.onTap = ^{ [me setBP:[p[1] integerValue] dia:[p[2] integerValue]]; };
            [_edBody addSubview:b]; i++;
            __weak CtlButton *wb = b;
            [self addUpdater:^{ CtlParamRow *rs = me->_rows[@"systolic_mmhg"], *rd = me->_rows[@"diastolic_mmhg"];
                [me paintChoice:wb on:rs && rd && lround(rs.value) == [p[1] integerValue] && lround(rd.value) == [p[2] integerValue] color:CTL_BP]; }];
        }
        y += 60;
        UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 64)]; box.backgroundColor = CTL_CARD2; box.layer.cornerRadius = 10; [_edBody addSubview:box];
        _nibpInfo = CtlLabel(CGRectMake(14, 0, W - 170, 64), @"", 13.5, NO, CTL_INK); _nibpInfo.numberOfLines = 3; [box addSubview:_nibpInfo];
        CtlButton *mb = [CtlButton buttonWithTitle:@"Misura ora" style:CtlButtonFilled color:CTL_TINT frame:CGRectMake(W - 146, 8, 134, 48) target:nil action:NULL];
        __weak CtlButton *wmb = mb; mb.onTap = ^{ [me measureNibp:wmb]; };
        mb.accessibilityIdentifier = @"bp.measure"; mb.maxLines = 1; [box addSubview:mb];
    }
    if (heart) {                 // ritmo e frequenza vanno insieme: sotto la FC la scelta del ritmo
        if (!keys.count) { [self ecgBarAt:0 width:W]; y = 44; }
        // 12 ritmi in due gruppi da 6 (3 colonne x 2 righe); sotto: fascia di insorgenza, poi ampiezza FV o conduzione del flutter
        CGFloat bw = (W - 16) / 3, bh = keys.count ? 46 : 52, top = y, lab = 17;      // 46 (05/12): con «SUBITO» / «IN ATTESA» il nome scende sotto l'etichetta
        // titoli dei gruppi 3 pt più su: le linguette SUBITO / IN ATTESA / IN ARRIVO (a cavallo del bordo dei tasti) non li coprono
        [_edBody addSubview:CtlLabel(CGRectMake(0, top - 3, W, 15), @"SINUSALI E SOPRAVENTRICOLARI", 11, YES, CTL_INK2)];
        [_edBody addSubview:CtlLabel(CGRectMake(0, top + lab + 2 * (bh + 6) - 3, W, 15), @"VENTRICOLARI E ARRESTO", 11, YES, CTL_INK2)];
        NSUInteger i = 0;
        for (NSString *r in VCRhythmOrder()) {
            NSUInteger row = i < 6 ? i / 3 : 2 + (i - 6) / 3, col = i % 3;
            CGFloat by = top + lab + row * (bh + 6) + (i >= 6 ? lab : 0);
            CtlButton *b = [CtlButton buttonWithTitle:CtlRhythmName(r) style:CtlButtonQuiet color:nil frame:CGRectMake(col * (bw + 8), by, bw, bh) target:self action:@selector(rhythmTapped:)];
            b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; b.maxLines = 2; b.minFont = 14; b.accessibilityIdentifier = [@"rhythm." stringByAppendingString:r];
            [_edBody addSubview:b]; _rhythmBtn[r] = b; i++;
        }
        CGFloat sy = top + 2 * lab + 4 * (bh + 6) + 2;
        [self buildOnsetBandY:sy bw:bw bh:bh width:W];
        // ampiezza della FV (con la FV attuale o in arrivo) e conduzione del flutter (con il flutter): mai insieme, stesso posto
        CGFloat vy = sy + bh + 6;
        [self buildVfRowY:vy width:W height:MIN(72, _edBody.bounds.size.height - vy)];
        [self buildCondRowY:vy width:W];
    }
    if ([_sel isEqualToString:@"exam"]) {      // il partecipante chiede il refill a voce: lo fai misurare tu
        UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 62)]; box.backgroundColor = CTL_CARD2; box.layer.cornerRadius = 10; [_edBody addSubview:box];
        [box addSubview:CtlLabel(CGRectMake(14, 8, W - 200, 22), @"Refill chiesto a voce?", 16, NO, CTL_INK)];
        UILabel *d = CtlLabel(CGRectMake(14, 30, W - 200, 28), @"Sul monitor parte la valutazione, dopo 3 s compare il tempo.", 11.5, NO, CTL_INK3); d.numberOfLines = 2; [box addSubview:d];
        CtlButton *b = [CtlButton buttonWithTitle:@"Fai valutare" style:CtlButtonFilled color:CTL_TEMP frame:CGRectMake(W - 176, 9, 164, 44) target:self action:@selector(assessCrt)];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(15)]; b.maxLines = 1; b.accessibilityIdentifier = @"exam.assess"; [box addSubview:b];
        y += 70;
    }
    if ([_sel isEqualToString:@"spo2"]) {      // qualità del segnale: quello che il saturimetro riesce a leggere
        NSArray *opts = @[@[@"Bassa perfusione / artefatti", @"«?» alternato al valore e onda disturbata, anche con pressione normale", @"spo2.lowperf"],
                          @[@"Segnale assente (sonda che non legge)", @"il monitor non mostra il valore anche con la sonda applicata", @"spo2.nosignal"]];
        for (NSArray *o in opts) {
            UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 62)]; box.backgroundColor = CTL_CARD2; box.layer.cornerRadius = 10; [_edBody addSubview:box];
            UILabel *t = CtlLabel(CGRectMake(14, 8, W - 90, 22), o[0], 16, NO, CTL_INK); t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.8; [box addSubview:t];
            UILabel *d = CtlLabel(CGRectMake(14, 30, W - 90, 28), o[1], 11.5, NO, CTL_INK3); d.numberOfLines = 2; [box addSubview:d];
            UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(W - 65, 15, 51, 31)]; sw.onTintColor = CTL_ORANGE; sw.accessibilityIdentifier = o[2];
            [sw addTarget:self action:@selector(spo2Option:) forControlEvents:UIControlEventValueChanged];
            [box addSubview:sw]; _sw[o[2]] = sw;
            y += 70;
        }
    }
    _edBuilt = [_sel copy];
}

// scelta fra valori (valori rapidi, preset): neutra con il testo nel colore; quella attuale tinta con bordo pieno di 2 pt
- (void)paintChoice:(CtlButton *)b on:(BOOL)on color:(UIColor *)c {
    if (!b) return;
    [b setStyle:on ? CtlButtonTinted : CtlButtonQuiet color:on ? c : nil];
    [b setTitleColor:on ? [b inkColor] : CtlReadable(c, CTL_CARD2, 4.6) forState:UIControlStateNormal];      // testo colorato sempre ≥ 4,5:1 sul suo fondo
    b.layer.borderWidth = CtlLight ? (on ? 1.5 : 0) : (on ? 2 : 1);      // chiaro: solo la scelta ha il filo
    b.layer.borderColor = (on ? c : CTL_HAIR(0.08)).CGColor;
}

// «Morfologia ECG: normale · Modifica ›» (navigazione: contorno azzurro e «›»), IN ATTESA in «Prepara»
- (void)ecgBarAt:(CGFloat)by width:(CGFloat)W {
    // 05/12: tutta la larghezza (l'adenosina è solo nel pannello Farmaci, richiesta dell'utente)
    CtlButton *nb = [CtlButton buttonWithTitle:@"Morfologia ECG: normale  ·  Modifica ›" style:CtlButtonQuiet color:nil frame:CGRectMake(0, by, W, 38) target:nil action:NULL];
    nb.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; nb.maxLines = 1; nb.accessibilityIdentifier = @"ecg.open";
    nb.layer.borderColor = [CTL_TINT colorWithAlphaComponent:0.55].CGColor;
    CtlViewController *me = self;
    nb.onTap = ^{ me->_sel = @"ecg"; [me refresh]; };
    [_edBody addSubview:nb]; _ecgNavBtn = nb;
}

- (void)refreshEditor {
    if (![_sel isEqualToString:@"sala"] && _sala.videoOn) [_sala stopVideo];       // il video solo con il pannello a schermo (l'audio resta)
    [self styleSala];
    if (![_edBuilt isEqualToString:_sel]) [self buildEditor];
    if (_drugsPanel.superview == _edBody) [_drugsPanel refresh];
    for (void (^u)(void) in [_updaters copy]) u();
    [self refreshOutcome];
    // bracciale in misura sullo stesso braccio di SpO2 o arteria: il monitor perde il segnale, la regia lo dice
    NSDictionary *st = _m.state ?: @{};
    if (CtlTrue(st[@"spo2_cuff_occluded"]) && !_occlSaid) { _occlSaid = YES; [self flash:@"Bracciale sullo stesso braccio della SpO₂: segnale perso durante la misura"]; }
    else if (CtlTrue(st[@"art_cuff_occluded"]) && !_occlSaid) { _occlSaid = YES; [self flash:@"Bracciale sullo stesso braccio dell'arteria: curva smorzata durante la misura"]; }
    else if (!CtlTrue(st[@"spo2_cuff_occluded"]) && !CtlTrue(st[@"art_cuff_occluded"])) _occlSaid = NO;
    NSDictionary *tr = CtlDict(st[@"transitions"]) ?: @{};
    for (NSString *k in _rows) {
        NSDictionary *t = CtlDict(tr[k]);
        // la riga mostra (e − / + parte da) il valore di arrivo; la nota dice il valore di adesso
        NSNumber *p = _pending[k]; NSNumber *v = p ?: CtlNum(t[@"to"]) ?: [self valueFor:k];
        if (v) [_rows[k] showValue:v.doubleValue pending:p != nil];
        NSString *mn = [self monNote:k state:st ramp:t != nil];
        if (p) [_rows[k] setNote:VCF(@"in attesa · ora %@", VCNum([self valueFor:k], [VCPDef(k)[@"dec"] integerValue]))];
        else if (t) [_rows[k] setNote:[self rampNote:k transition:t mon:mn]];
        else [_rows[k] setNote:mn];
    }
    NSString *cur = CtlStr(st[@"rhythm"]);
    // senza polso la FC impostata vale al ROSC
    [_rows[@"heart_rate_bpm"] setTitle:st[@"pulse_present"] && !CtlTrue(st[@"pulse_present"]) ? @"FC al ROSC" : @"Frequenza cardiaca"];
    NSString *onsetTo = CtlStr(CtlDict(st[@"rhythm_onset"])[@"to"]);
    for (NSString *r in _rhythmBtn) {
        CtlButton *b = _rhythmBtn[r];
        BOOL on = [r isEqualToString:cur], pend = [r isEqualToString:_pendingRhythm] && !on, arr = [r isEqualToString:onsetTo];
        // il ritmo attuale è pieno nel colore del gruppo (verde con polso, rosso in arresto) con «●»; in «Prepara» i tasti che
        // partono comunque al tocco portano l'etichetta rossa SUBITO; in attesa IN ATTESA; il ritmo in arrivo IN ARRIVO
        BOOL immediate = _prepare && !on && !arr && (VCIsArrest(r) || VCIsArrest(cur));
        UIColor *arrC = VCIsArrest(r) ? CTL_RED : CTL_GREEN;
        [b setStyle:on ? CtlButtonChosen : CtlButtonQuiet color:on ? (VCIsArrest(r) ? CTL_RED : CTL_GREEN) : CTL_TINT];
        b.layer.borderWidth = on ? CTL_T(0, 1.5) : (immediate || pend || arr ? 2 : CTL_T(1, 0));
        b.layer.borderColor = (on && CtlLight ? [(VCIsArrest(r) ? CTL_RED : CTL_GREEN) colorWithAlphaComponent:0.7] : arr ? arrC : (immediate ? [CTL_RED colorWithAlphaComponent:0.85] : (pend ? CTL_YELLOW_FILL : CTL_HAIR(0.08)))).CGColor;
        NSString *tt = [(on ? @"● " : @"") stringByAppendingString:CtlRhythmName(r)];
        if (![[b titleForState:UIControlStateNormal] isEqualToString:tt]) [b setTitle:tt forState:UIControlStateNormal];
        if (_observing) [b setTag:nil fill:CTL_AMBER icon:@"lock"];
        else if (arr) [b setTag:@"IN ARRIVO" fill:arrC icon:nil];
        else if (immediate) [b setTag:@"SUBITO" fill:CTL_RED icon:nil];
        else if (pend) [b setTag:@"IN ATTESA" fill:CTL_YELLOW icon:nil];
        else [b setTag:nil fill:nil icon:nil];
    }
    [self refreshOnset:st current:cur];
    [self refreshCond:st current:cur];
    [self refreshAdeno:st];
    [self refreshEcg:st];
    if (_nibpInfo) {
        NSString *last = CtlNum(st[@"nibp_last_systolic_mmhg"]) ? VCF(@"%@/%@", VCDesc(st[@"nibp_last_systolic_mmhg"]), VCDesc(st[@"nibp_last_diastolic_mmhg"])) : @"nessuna";
        NSDictionary *stt = @{@"idle": @"", @"measuring": @" · misura in corso", @"complete": @"", @"error": @" · misura non riuscita"};
        _nibpInfo.text = VCF(@"Ultima NIBP a monitor: %@%@%@", last, stt[CtlStr(st[@"nibp_status"]) ?: @""] ?: @"",
                             CtlTrue(CtlDict(st[@"sensors"])[@"nibp"]) ? @"" : @"\nBracciale non applicato");
    }
}

#pragma mark - Righe di impostazione

// Righe dentro un elenco che scorre. Ogni riga registra un blocco che la tiene allineata allo stato del monitor (saltato per
// un attimo dopo un tocco, così il valore non "torna indietro" prima della risposta).
- (BOOL)justTouched:(NSString *)key { return CACurrentMediaTime() - _setTouched[key].doubleValue < 1.5; }
- (void)touched:(NSString *)key { _setTouched[key] = @(CACurrentMediaTime()); }
- (CGFloat)header:(NSString *)t in:(UIView *)v y:(CGFloat)y {
    UILabel *l = CtlLabel(CGRectMake(0, y + 6, v.bounds.size.width, 16), t, 11, YES, CTL_INK3); l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.8; [v addSubview:l];
    return y + 28;
}
// reserve = larghezza occupata a destra dai comandi della riga: il testo si ferma prima
- (UIView *)rowIn:(UIView *)v y:(CGFloat)y title:(NSString *)title sub:(NSString *)sub reserve:(CGFloat)reserve {
    CGFloat W = v.bounds.size.width;
    UIView *r = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 50)]; r.backgroundColor = CTL_CARD2; r.layer.cornerRadius = 10;
    UILabel *t = CtlLabel(CGRectMake(14, sub ? 6 : 0, W - 14 - reserve, sub ? 22 : 50), title, 15, NO, CTL_INK); t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.7; t.numberOfLines = sub ? 1 : 2; [r addSubview:t];
    if (sub) { UILabel *d = CtlLabel(CGRectMake(14, 27, W - 14 - reserve, 17), sub, 11, NO, CTL_INK3); d.adjustsFontSizeToFitWidth = YES; d.minimumScaleFactor = 0.7; [r addSubview:d]; }
    [v addSubview:r];
    return r;
}
// la funzione c'è sul monitor collegato? se no la riga è velata e non si tocca
- (void)veil:(UIView *)r avail:(BOOL (^)(void))avail {
    if (!avail) return;
    [self addUpdater:^{ BOOL ok = avail(); CGFloat a = ok ? 1 : 0.38; if (fabs(r.alpha - a) > 0.01) r.alpha = a; if (r.userInteractionEnabled != ok) r.userInteractionEnabled = ok; }];
}
// numero con − e +: get legge il valore dallo stato, set manda il comando
- (CGFloat)stepRow:(NSString *)title sub:(NSString *)sub key:(NSString *)key in:(UIView *)v y:(CGFloat)y step:(NSInteger)step min:(NSInteger)mn max:(NSInteger)mx unit:(NSString *)unit
               get:(id (^)(void))get set:(void (^)(NSInteger))set avail:(BOOL (^)(void))avail {
    UIView *r = [self rowIn:v y:y title:title sub:sub reserve:200]; CGFloat W = r.bounds.size.width; [self veil:r avail:avail];
    UILabel *vl = CtlLabel(CGRectMake(W - 150, 0, 96, 50), @"--", 18, YES, CTL_INK); vl.font = CtlDigits(18, YES); vl.textAlignment = NSTextAlignmentCenter; vl.adjustsFontSizeToFitWidth = YES; vl.minimumScaleFactor = 0.6; [r addSubview:vl];
    CtlViewController *me = self;
    __block NSInteger cur = 0;
    for (NSInteger dir = -1; dir <= 1; dir += 2) {
        CtlButton *b = [CtlButton buttonWithTitle:dir < 0 ? @"−" : @"+" style:CtlButtonQuiet color:nil frame:CGRectMake(dir < 0 ? W - 196 : W - 52, 4, 44, 42) target:nil action:NULL];
        b.backgroundColor = CTL_CARD; b.titleLabel.font = [UIFont systemFontOfSize:CtlFS(24)]; b.maxLines = 1; b.accessibilityIdentifier = VCF(@"set.%@.%@", key, dir < 0 ? @"meno" : @"piu");
        NSInteger dd = dir;
        b.onTap = ^{ NSInteger n = MAX(mn, MIN(mx, cur + dd * step)); if (n != cur) { cur = n; [me touched:key]; vl.text = VCF(@"%ld%@", (long)n, unit); set(n); } };
        [r addSubview:b];
    }
    [self addUpdater:^{ if (![me justTouched:key]) { id n = get(); if ([n isKindOfClass:[NSNumber class]]) { cur = [n integerValue]; NSString *t = VCF(@"%ld%@", (long)cur, unit); if (![vl.text isEqualToString:t]) vl.text = t; } } }];
    return y + 56;
}
- (CGFloat)switchRow:(NSString *)title sub:(NSString *)sub key:(NSString *)key in:(UIView *)v y:(CGFloat)y color:(UIColor *)color
                 get:(BOOL (^)(void))get set:(void (^)(BOOL))set avail:(BOOL (^)(void))avail {
    UIView *r = [self rowIn:v y:y title:title sub:sub reserve:80]; CGFloat W = r.bounds.size.width; [self veil:r avail:avail];
    UISwitch *s = [[UISwitch alloc] initWithFrame:CGRectMake(W - 65, 9, 51, 31)]; s.onTintColor = color ?: CTL_TINT; s.accessibilityIdentifier = [@"set." stringByAppendingString:key];
    [r addSubview:s];
    CtlViewController *me = self; __weak UISwitch *ws = s;
    CtlButton *proxy = [CtlButton buttonWithTitle:@"" style:CtlButtonQuiet color:nil frame:CGRectZero target:nil action:NULL]; proxy.hidden = YES; [r addSubview:proxy];
    proxy.onTap = ^{ [me touched:key]; set(ws.isOn); };
    [s addTarget:proxy action:@selector(sendTap) forControlEvents:UIControlEventValueChanged];
    [self addUpdater:^{ if (![me justTouched:key]) { BOOL on = get(); if (ws.isOn != on) [ws setOn:on animated:YES]; } }];
    return y + 56;
}
- (CGFloat)segRow:(NSString *)title key:(NSString *)key items:(NSArray<NSString *> *)items in:(UIView *)v y:(CGFloat)y0
              get:(NSInteger (^)(void))get set:(void (^)(NSInteger))set avail:(BOOL (^)(void))avail {
    CGFloat y = y0, W = v.bounds.size.width;
    if (title) { UILabel *tl = CtlLabel(CGRectMake(0, y, W, 20), title, 14, NO, CTL_INK); [v addSubview:tl]; [self veil:tl avail:avail]; y += 24; }
    UISegmentedControl *sg = [[UISegmentedControl alloc] initWithItems:items]; sg.frame = CGRectMake(0, y, W, 46); sg.tintColor = CTL_TINT; sg.accessibilityIdentifier = [@"set." stringByAppendingString:key];
    [sg setTitleTextAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:CtlFS(13)]} forState:UIControlStateNormal];      // 05/12: corpo e altezza dei tasti
    [v addSubview:sg]; [self veil:sg avail:avail];
    CtlViewController *me = self; __weak UISegmentedControl *wsg = sg;
    CtlButton *proxy = [CtlButton buttonWithTitle:@"" style:CtlButtonQuiet color:nil frame:CGRectZero target:nil action:NULL]; proxy.hidden = YES; [v addSubview:proxy];
    proxy.onTap = ^{ [me touched:key]; if (wsg.selectedSegmentIndex >= 0) set(wsg.selectedSegmentIndex); };
    [sg addTarget:proxy action:@selector(sendTap) forControlEvents:UIControlEventValueChanged];
    [self addUpdater:^{ if (![me justTouched:key]) { NSInteger i = get(); if (wsg.selectedSegmentIndex != i) wsg.selectedSegmentIndex = i; } }];
    return y + 56;
}
// riga con un tasto che apre la scelta di un ritmo (dopo la scarica, dopo la cardioversione)
- (CGFloat)rhythmPickRow:(NSString *)title ident:(NSString *)ident key:(NSString *)key in:(UIView *)v y:(CGFloat)y cfg:(NSDictionary *(^)(void))cfg setCfg:(void (^)(NSString *, id))setCfg {
    UIView *r = [self rowIn:v y:y title:title sub:nil reserve:184];
    CtlButton *rb = [CtlButton buttonWithTitle:@"--" style:CtlButtonTinted color:CTL_TINT frame:CGRectMake(r.bounds.size.width - 180, 5, 172, 40) target:nil action:NULL];
    rb.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; rb.maxLines = 2; rb.minFont = 11; rb.accessibilityIdentifier = ident; [r addSubview:rb];
    CtlViewController *me = self;
    rb.onTap = ^{ [me pickRhythm:VCF(@"%@ efficace", title) done:^(NSString *rh) { setCfg(key, rh); }]; };
    __weak CtlButton *wrb = rb;
    [self addUpdater:^{ NSString *t = CtlRhythmName(CtlStr(cfg()[key])); if (![[wrb titleForState:UIControlStateNormal] isEqualToString:t]) [wrb setTitle:t forState:UIControlStateNormal]; }];
    return y + 56;
}

#pragma mark - Regia DAE e Terapia elettrica

// pannello «DAE» della regia DAE: accensione, malfunzionamenti, qualità della RCP, problemi durante l'uso (movimento, placche),
// paziente pediatrico, quando la scarica converte, ciclo del DAE
- (CGFloat)buildDaeRegia:(UIView *)v0 y:(CGFloat)y0 df:(NSDictionary *(^)(void))df cfg:(NSDictionary *(^)(void))cfg setCfg:(void (^)(NSString *, id))setCfg tail:(UIView **)tailOut {
    CtlViewController *me = self; CtlModel *m = _m; CGFloat y = y0; UIView *v = v0; CGFloat W = v0.bounds.size.width;
    _edTitle.text = @"DAE";
    _edSub.text = @"Sul monitor c'è un DAE: da qui fai capitare i problemi tipici e decidi quando la scarica converte il ritmo.";
    // 05/12 (richiesta dell'utente): niente secondo tasto di accensione, il DAE si accende dalla colonna a destra
    y = [self faultSection:v y:y];
    y = [self cprQualityRows:v y:y];
    y = [self header:@"PROBLEMI DURANTE L'USO" in:v y:y];
    CGFloat bw = (W - 8) / 2;
    NSArray *touches = @[@[@"Tocco del paziente · 3 s", @3], @[@"Movimento · 10 s", @10]];
    for (NSUInteger i = 0; i < 2; i++) {
        CtlButton *b = [CtlButton buttonWithTitle:touches[i][0] style:CtlButtonTinted color:CTL_ORANGE frame:CGRectMake(i * (bw + 8), y, bw, 46) target:nil action:NULL];
        NSInteger sec = [touches[i][1] integerValue];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; b.maxLines = 2; b.accessibilityIdentifier = VCF(@"dae.touch.%ld", (long)sec); [b setIcon:@"tap" above:NO];
        b.onTap = ^{ [m command:@"patient_touch" value:@(sec)]; [me flash:VCF(@"Movimento del paziente per %ld s: il DAE interrompe l'analisi", (long)sec)]; };
        [v addSubview:b];
    }
    y += 52;
    UILabel *note = CtlLabel(CGRectMake(0, y, W, 30), @"Durante l'analisi: «Movimento rilevato». Anche la RCP in corso disturba l'analisi.", 11.5, NO, CTL_INK3);
    note.numberOfLines = 2; [v addSubview:note];
    y += 34;
    y = [self switchRow:@"Ambulanza in movimento" sub:@"artefatti con qualsiasi ritmo; il DAE ferma analisi e carica" key:@"vehicle_motion" in:v y:y color:CTL_ORANGE
                    get:^BOOL { return CtlTrue(m.state[@"vehicle_motion"]); } set:^(BOOL on) { [m command:@"vehicle_motion" value:@((BOOL)on)]; }
                  avail:^BOOL { return m.state[@"vehicle_motion"] != nil; }];
    y = [self switchRow:@"Placche con contatto scarso" sub:@"«Controllare le piastre»: niente analisi finché non le sistemi" key:@"pads_poor" in:v y:y color:CTL_ORANGE
                    get:^BOOL { return CtlTrue(df()[@"pads_poor_contact"]); } set:^(BOOL on) { [m command:@"set_pads_contact" value:on ? @"poor" : @"good"]; } avail:nil];
    y = [self switchRow:@"Placche collegate" sub:@"spento = placche tolte dal paziente: «Applicare le piastre»" key:@"pads_on" in:v y:y color:nil
                    get:^BOOL { return CtlTrue(df()[@"pads_applied"] ?: df()[@"pads_connected"]); }
                    set:^(BOOL on) { [m command:@"set_sensor" value:@{@"sensor": @"pads", @"connected": @((BOOL)on)}]; } avail:nil];
    y = [self switchRow:@"Cavo delle placche collegato" sub:@"spento = placche sul paziente ma cavo staccato: «Collegare il cavo»" key:@"pads_cable" in:v y:y color:CTL_ORANGE
                    get:^BOOL { return ![df()[@"pads_cable"] isEqual:@"disconnected"]; } set:^(BOOL on) { [m command:@"set_pads_cable" value:on ? @"connected" : @"disconnected"]; }
                  avail:^BOOL { return df()[@"pads_cable"] != nil; }];
    // paziente pediatrico: placche pediatriche o tasto Bambino del DAE (energia pediatrica)
    y = [self header:@"PAZIENTE PEDIATRICO" in:v y:y];
    y = [self segRow:nil key:@"pads_type" items:@[@"Placche per adulti", @"Placche pediatriche"] in:v y:y
                 get:^NSInteger { return [df()[@"pads_type"] isEqual:@"pediatric"] ? 1 : 0; } set:^(NSInteger i) { [m command:@"set_pads_type" value:i == 1 ? @"pediatric" : @"adult"]; }
               avail:^BOOL { return df()[@"pads_type"] != nil; }];
    y = [self switchRow:@"Modalità bambino del DAE" sub:@"come il tasto pediatrico del dispositivo" key:@"aed_child" in:v y:y color:nil
                    get:^BOOL { return CtlTrue(df()[@"aed_child_mode"]); } set:^(BOOL on) { [m command:@"set_aed_child_mode" value:@((BOOL)on)]; }
                  avail:^BOOL { return df()[@"aed_child_mode"] != nil; }];
    y = [self stepRow:@"Energia pediatrica" sub:@"con placche pediatriche o modalità bambino" key:@"aed_ped_energy_j" in:v y:y step:10 min:10 max:200 unit:@" J"
                  get:^id { return cfg()[@"aed_ped_energy_j"]; } set:^(NSInteger n) { setCfg(@"aed_ped_energy_j", @(n)); } avail:^BOOL { return cfg()[@"aed_ped_energy_j"] != nil; }];
    y = [self header:@"QUANDO LA SCARICA CONVERTE" in:v y:y];
    y = [self segRow:nil key:@"outcome_mode" items:@[@"Decido io dopo ogni scarica", @"Regole automatiche"] in:v y:y
                 get:^NSInteger { return [cfg()[@"outcome_mode"] isEqual:@"auto"] ? 1 : 0; } set:^(NSInteger i) { setCfg(@"outcome_mode", i ? @"auto" : @"instructor"); } avail:nil];
    y = [self stepRow:@"Scariche per convertire" sub:@"FV e TV senza polso · 0 = mai" key:@"shocks_to_convert" in:v y:y step:1 min:0 max:9 unit:@""
                  get:^id { return cfg()[@"shocks_to_convert"]; } set:^(NSInteger n) { setCfg(@"shocks_to_convert", @(n)); } avail:nil];
    y = [self rhythmPickRow:@"Ritmo dopo la scarica" ident:@"dae.post_shock_rhythm" key:@"post_shock_rhythm" in:v y:y cfg:cfg setCfg:setCfg];
    // sequenza degli esiti, solo con «Regole automatiche»; il resto del pannello scorre sotto (nella «coda»)
    v = [self seqFold:v y:y df:df cfg:cfg setCfg:setCfg]; y = 0;
    y = [self header:@"CICLO DEL DAE" in:v y:y];
    y = [self stepRow:@"RCP fra le analisi" sub:nil key:@"aed_cpr_s" in:v y:y step:30 min:30 max:300 unit:@" s"
                  get:^id { return cfg()[@"aed_cpr_s"]; } set:^(NSInteger n) { setCfg(@"aed_cpr_s", @(n)); } avail:nil];
    y = [self switchRow:@"Istruzioni vocali" sub:nil key:@"voice_prompts" in:v y:y color:nil get:^BOOL { return CtlTrue(cfg()[@"voice_prompts"]); }
                    set:^(BOOL on) { setCfg(@"voice_prompts", @((BOOL)on)); } avail:nil];
    y = [self realismRow:v y:y cfg:cfg setCfg:setCfg];
    *tailOut = v;
    return y;
}
// qualità della RCP (anche fuori dal DAE: i dispositivi con feedback la commentano)
- (CGFloat)cprQualityRows:(UIView *)v y:(CGFloat)y {
    CtlModel *m = _m;
    y = [self header:@"QUALITÀ DELLA RCP (guardi e scegli)" in:v y:y];
    y = [self segRow:@"Frequenza" key:@"cpr_rate" items:@[@"Lenta", @"Corretta", @"Veloce"] in:v y:y
                 get:^NSInteger { id q = m.state[@"cpr_rate_quality"]; return [q isEqual:@"slow"] ? 0 : ([q isEqual:@"fast"] ? 2 : 1); }
                 set:^(NSInteger i) { [m command:@"set_cpr_quality" value:@{@"rate": @[@"slow", @"ok", @"fast"][i]}]; } avail:nil];
    y = [self segRow:@"Profondità" key:@"cpr_depth" items:@[@"Superficiale", @"Corretta", @"Troppo profonda"] in:v y:y
                 get:^NSInteger { id q = m.state[@"cpr_depth_quality"]; return [q isEqual:@"shallow"] ? 0 : ([q isEqual:@"deep"] ? 2 : 1); }
                 set:^(NSInteger i) { [m command:@"set_cpr_quality" value:@{@"depth": @[@"shallow", @"ok", @"deep"][i]}]; } avail:nil];
    return y;
}
- (CGFloat)realismRow:(UIView *)v y:(CGFloat)y cfg:(NSDictionary *(^)(void))cfg setCfg:(void (^)(NSString *, id))setCfg {
    return [self switchRow:@"Comportamento fedele al dispositivo" sub:@"es. in DAE: «Premere ANALIZZA» ogni 20 s; spento = come prima" key:@"device_realism" in:v y:y color:nil
                       get:^BOOL { return CtlTrue(cfg()[@"device_realism"]); } set:^(BOOL on) { setCfg(@"device_realism", @((BOOL)on)); }
                     avail:^BOOL { return cfg()[@"device_realism"] != nil; }];
}

#pragma mark - Malfunzionamenti del dispositivo (sezione chiusa di serie, usabile anche a dispositivo spento)

- (NSArray<NSString *> *)faultList { NSMutableArray *a = [NSMutableArray array]; for (id x in CtlArr(_m.state[@"device_faults"]) ?: @[]) [a addObject:[x description]]; return a; }
- (BOOL)faultOn:(NSString *)kind { NSString *k = [@"fault." stringByAppendingString:kind]; return [self justTouched:k] ? _faultLocal[kind].boolValue : [[self faultList] containsObject:kind]; }
- (BOOL)faultSupported:(NSString *)kind { NSArray *l = CtlArr(_m.state[@"device_faults_supported"]); return !l || [l containsObject:kind]; }
- (BOOL)faultsAvail { return _m.state[@"device_faults"] != nil; }
- (NSString *)faultLayout { return CtlStr(_m.state[@"layout"]) ?: @""; }
// si ricostruisce il pannello (sezione aperta / chiusa) restando dove si era nello scorrimento
- (void)rebuildKeepingScroll {
    UIScrollView *sc = nil; for (UIView *v in _edBody.subviews) if ([v isKindOfClass:[UIScrollView class]]) sc = (UIScrollView *)v;
    CGFloat off = sc.contentOffset.y;
    _edBuilt = nil; [self refresh];
    sc = nil; for (UIView *v in _edBody.subviews) if ([v isKindOfClass:[UIScrollView class]]) sc = (UIScrollView *)v;
    if (sc) [sc setContentOffset:CGPointMake(0, MAX(0, MIN(off, sc.contentSize.height - sc.bounds.size.height))) animated:NO];
}
- (CGFloat)faultFoldRow:(UIView *)v y:(CGFloat)y title:(NSString *)title ident:(NSString *)ident open:(BOOL)open sub:(NSString *(^)(void))sub color:(UIColor *(^)(void))color tap:(void (^)(void))tap {
    CGFloat W = v.bounds.size.width;
    CtlButton *row = [CtlButton buttonWithTitle:@"" style:CtlButtonQuiet color:nil frame:CGRectMake(0, y, W, 54) target:nil action:NULL];
    row.backgroundColor = CTL_CARD2; row.layer.cornerRadius = 10; row.layer.borderWidth = 0; row.accessibilityIdentifier = ident; row.onTap = tap;
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 10, 4, 34)]; bar.layer.cornerRadius = 2; bar.userInteractionEnabled = NO; [row addSubview:bar];
    UILabel *t = CtlLabel(CGRectMake(14, 6, W - 14 - 48, 22), title, 15, YES, CTL_INK); t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.8; t.userInteractionEnabled = NO; [row addSubview:t];
    UILabel *d = CtlLabel(CGRectMake(14, 29, W - 14 - 48, 17), @"", 11, NO, CTL_INK3); d.adjustsFontSizeToFitWidth = YES; d.minimumScaleFactor = 0.7; d.userInteractionEnabled = NO; [row addSubview:d];
    UILabel *ch = CtlLabel(CGRectMake(W - 42, 0, 30, 54), open ? @"▾" : @"▸", 18, YES, CTL_INK2); ch.textAlignment = NSTextAlignmentCenter; ch.userInteractionEnabled = NO; [row addSubview:ch];
    [v addSubview:row];
    [self addUpdater:^{ NSString *s = sub(); if (![d.text isEqualToString:s]) d.text = s; bar.backgroundColor = color(); }];
    return y + 60;
}
- (CGFloat)faultSection:(UIView *)v y:(CGFloat)y0 {
    CtlViewController *me = self; CtlModel *m = _m; CGFloat W = v.bounds.size.width;
    CGFloat y = [self header:@"MALFUNZIONAMENTI (anche a dispositivo spento)" in:v y:y0];
    NSString *(^readiness)(void) = ^NSString * { return CtlStr(m.state[@"device_readiness"]) ?: @"ready"; };
    y = [self faultFoldRow:v y:y title:@"Malfunzionamenti del dispositivo" ident:@"faults.fold" open:_faultsOpen sub:^NSString * {
        if (![me faultsAvail]) return @"Questo monitor non li ha ancora: aggiorna similFranz Monitor";
        NSArray *l = [me faultList];
        NSString *sp = [@"spia: " stringByAppendingString:FaultReadinessWord(readiness(), CtlTrue(m.state[@"device_self_test"])).lowercaseString];
        if (!l.count) return VCF(@"nessuno · %@%@", sp, me->_faultsOpen ? @"" : @" · tocca per aprire");
        NSMutableArray *n = [NSMutableArray array]; for (NSString *k in l) [n addObject:FaultName(k)];
        return VCF(@"%lu %@: %@ · %@", (unsigned long)l.count, l.count == 1 ? @"attivo" : @"attivi", [n componentsJoinedByString:@", "], sp);
    } color:^UIColor * { return [me faultList].count ? FaultReadinessColor(readiness()) : CTL_GREEN; } tap:^{
        if ([me faultsAvail] || me->_faultsOpen) { me->_faultsOpen = !me->_faultsOpen; [me rebuildKeepingScroll]; }
        else [me flash:@"Questo monitor non ha ancora i malfunzionamenti simulati: aggiorna similFranz Monitor"];
    }];
    if (!_faultsOpen) return y;
    NSUInteger first = v.subviews.count;
    // spia replicata e che cosa vede il partecipante nel layout attivo
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 86)]; box.backgroundColor = CTL_CARD2; box.layer.cornerRadius = 10; box.accessibilityIdentifier = @"faults.status"; [v addSubview:box];
    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(14, 12, 16, 16)]; dot.layer.cornerRadius = 8; [box addSubview:dot];
    UILabel *l1 = CtlLabel(CGRectMake(38, 6, W - 52, 26), @"", 15, YES, CTL_INK); l1.adjustsFontSizeToFitWidth = YES; l1.minimumScaleFactor = 0.75; [box addSubview:l1];
    UILabel *l2 = CtlLabel(CGRectMake(14, 33, W - 28, 30), @"", 11.5, NO, CTL_INK2); l2.numberOfLines = 2; l2.adjustsFontSizeToFitWidth = YES; l2.minimumScaleFactor = 0.85; [box addSubview:l2];
    UILabel *l3 = CtlLabel(CGRectMake(14, 64, W - 28, 16), @"", 11, NO, CTL_INK3); l3.adjustsFontSizeToFitWidth = YES; l3.minimumScaleFactor = 0.75; [box addSubview:l3];
    [self addUpdater:^{
        NSDictionary *st = m.state ?: @{}; NSString *r = readiness(); BOOL test = CtlTrue(st[@"device_self_test"]);
        UIColor *c = test ? CTL_YELLOW : FaultReadinessColor(r);
        dot.backgroundColor = c; l1.textColor = c;
        BOOL on = [[me monitorOn] isEqual:@YES];
        NSString *t1 = VCF(@"Spia: %@  ·  dispositivo %@", FaultReadinessWord(r, test), on ? @"acceso" : @"spento");
        if (![l1.text isEqualToString:t1]) l1.text = t1;
        NSString *t2 = [(on ? @"Da spento il partecipante vedrebbe: " : @"Il partecipante vede: ") stringByAppendingString:FaultReadinessSeen([me faultLayout], r, test)];
        if (![l2.text isEqualToString:t2]) l2.text = t2;
        NSInteger bi = [st[@"fault_beep_interval_s"] integerValue]; NSNumber *sh = CtlNum(st[@"battery_shocks_left"]);
        NSMutableArray *parts = [NSMutableArray array];
        [parts addObject:bi > 0 ? VCF(@"Bip adesso: %@ogni %ld s", CtlTrue(st[@"fault_beep_double"]) ? @"doppio, " : @"", (long)bi) : @"Bip adesso: nessuno"];
        if (sh) [parts addObject:VCF(@"Batteria simulata: %ld %@", (long)sh.integerValue, sh.integerValue == 1 ? @"scarica rimasta" : @"scariche rimaste")];
        NSString *t3 = [parts componentsJoinedByString:@"  ·  "];
        if (![l3.text isEqualToString:t3]) l3.text = t3;
    }];
    y += 92;
    y = [self switchRow:@"Bip da spento" sub:@"con un malfunzionamento: bip ogni 30 s (guasto grave: doppio ogni 15 s)" key:@"fault_beep" in:v y:y color:nil
                    get:^BOOL { return ![m.state[@"device_fault_beep"] isEqual:@NO]; } set:^(BOOL on) { [m command:@"set_device_fault_beep" value:@((BOOL)on)]; } avail:nil];
    y = [self header:@"BATTERIA (una alla volta)" in:v y:y];
    for (NSString *k in @[@"battery_low", @"battery_replace", @"battery_dead"]) y = [self faultRow:v y:y kind:k];
    y = [self header:@"PLACCHE" in:v y:y];
    for (NSString *k in @[@"pads_expired", @"pads_damaged", @"pads_unplugged", @"pads_poor_contact"]) y = [self faultRow:v y:y kind:k];
    y = [self header:@"DISPOSITIVO E AMBIENTE" in:v y:y];
    for (NSString *k in @[@"maintenance", @"service_required", @"temperature"]) y = [self faultRow:v y:y kind:k];
    y += 4;
    NSArray *adv = @[@"charge_fault", @"shock_button_stuck", @"memory_full"];
    y = [self faultFoldRow:v y:y title:@"Altri (avanzati)" ident:@"faults.more" open:_faultsMore sub:^NSString * {
        NSMutableArray *on = [NSMutableArray array]; for (NSString *k in adv) if ([[me faultList] containsObject:k]) [on addObject:FaultName(k)];
        return on.count ? [@"attivo: " stringByAppendingString:[on componentsJoinedByString:@", "]] : @"errore di carica, tasto di scarica bloccato, memoria piena";
    } color:^UIColor * { for (NSString *k in adv) if ([[me faultList] containsObject:k]) return CTL_ORANGE; return CTL_INK3; }
                       tap:^{ me->_faultsMore = !me->_faultsMore; [me rebuildKeepingScroll]; }];
    if (_faultsMore) for (NSString *k in adv) y = [self faultRow:v y:y kind:k];
    // «Dispositivo a posto» = clear_device_faults (risolve tutto, anche cavo e contatto), con conferma a due tocchi
    CtlButton *ok = [CtlButton buttonWithTitle:@"Dispositivo a posto (risolve tutto)" style:CtlButtonTinted color:CTL_GREEN frame:CGRectMake(0, y + 2, W, 46) target:nil action:NULL];
    ok.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; ok.maxLines = 1; ok.accessibilityIdentifier = @"faults.clear"; [v addSubview:ok];
    ok.onTap = ^{
        if (CACurrentMediaTime() < me->_faultClearArmed) {
            me->_faultClearArmed = 0;
            for (NSString *k in FaultKinds()) { me->_faultLocal[k] = @NO; [me touched:[@"fault." stringByAppendingString:k]]; }
            [m command:@"clear_device_faults" value:nil done:^(BOOL done, NSString *e) { if (done) [me flash:@"Dispositivo a posto: nessun malfunzionamento"]; }];
        } else { me->_faultClearArmed = CACurrentMediaTime() + 3; [me afterDelay:3.1 run:^{ [me refresh]; }]; }
        [me refresh];
    };
    __weak CtlButton *wok = ok;
    [self addUpdater:^{
        BOOL armed = CACurrentMediaTime() < me->_faultClearArmed, any = [me faultList].count > 0;
        NSString *t = armed ? @"Tocca di nuovo: risolve tutti i malfunzionamenti" : (any ? @"Dispositivo a posto (risolve tutto)" : @"Dispositivo a posto");
        if (![[wok titleForState:UIControlStateNormal] isEqualToString:t]) [wok setTitle:t forState:UIControlStateNormal];
        [wok setStyle:armed ? CtlButtonFilled : CtlButtonTinted color:CTL_GREEN];
        if (wok.enabled != any) wok.enabled = any;
    }];
    y += 56;
    // monitor senza malfunzionamenti (vecchio): sezione velata (le righe dei singoli hanno il loro velo)
    NSArray *sub = [v.subviews subarrayWithRange:NSMakeRange(first, v.subviews.count - first)];
    for (UIView *x in sub) if (![x.accessibilityIdentifier hasPrefix:@"fault.row."]) [self veil:x avail:^BOOL { return [me faultsAvail]; }];
    return y;
}
// una riga per tipo: nome, che cosa succede nel layout attivo; spento = interruttore, attivo = pulsante con l'azione reale
- (CGFloat)faultRow:(UIView *)v y:(CGFloat)y kind:(NSString *)kind {
    CtlViewController *me = self; CtlModel *m = _m; CGFloat W = v.bounds.size.width;
    UIView *r = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 74)]; r.backgroundColor = CTL_CARD2; r.layer.cornerRadius = 10; r.accessibilityIdentifier = [@"fault.row." stringByAppendingString:kind];
    CGFloat tw = W - 14 - 84;
    UILabel *t = CtlLabel(CGRectMake(14, 5, tw, 22), FaultName(kind), 15, NO, CTL_INK); t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.7; [r addSubview:t];
    UILabel *d = CtlLabel(CGRectMake(14, 27, tw, 42), @"", 11, NO, CTL_INK3); d.numberOfLines = 3; d.adjustsFontSizeToFitWidth = YES; d.minimumScaleFactor = 0.8; [r addSubview:d];
    BOOL grave = [kind isEqualToString:@"service_required"] || [kind isEqualToString:@"battery_dead"];
    UISwitch *s = [[UISwitch alloc] initWithFrame:CGRectMake(W - 65, 21, 51, 31)]; s.onTintColor = grave ? CTL_RED : CTL_ORANGE; s.accessibilityIdentifier = [@"fault." stringByAppendingString:kind]; [r addSubview:s];
    CtlButton *fx = [CtlButton buttonWithTitle:FaultFixTitle(kind) style:CtlButtonFilled color:CTL_GREEN frame:CGRectMake(W - 164, 15, 154, 44) target:nil action:NULL];
    fx.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; fx.maxLines = 2; fx.minFont = 11; fx.accessibilityIdentifier = [@"fault.fix." stringByAppendingString:kind]; fx.hidden = YES; [r addSubview:fx];
    void (^send)(BOOL) = ^(BOOL on) {
        me->_faultLocal[kind] = @(on); [me touched:[@"fault." stringByAppendingString:kind]];
        [m command:@"set_device_fault" value:@{@"kind": kind, @"on": @((BOOL)on)} done:^(BOOL done, NSString *e) {
            if (done) [me flash:on ? [@"Malfunzionamento simulato attivato: " stringByAppendingString:FaultName(kind)] : VCF(@"%@: %@ risolto", FaultFixTitle(kind), FaultName(kind))];
        }];
        [me refresh];
    };
    __weak UISwitch *ws = s;
    CtlButton *proxy = [CtlButton buttonWithTitle:@"" style:CtlButtonQuiet color:nil frame:CGRectZero target:nil action:NULL]; proxy.hidden = YES; [r addSubview:proxy];
    proxy.onTap = ^{ send(ws.isOn); };
    [s addTarget:proxy action:@selector(sendTap) forControlEvents:UIControlEventValueChanged];
    fx.onTap = ^{ send(NO); };
    [v addSubview:r];
    __weak CtlButton *wfx = fx; __weak UIView *wr = r;
    [self addUpdater:^{
        BOOL on = [me faultOn:kind], sup = [me faultSupported:kind]; NSString *lay = [me faultLayout];
        if (ws.hidden != on) ws.hidden = on;
        if (wfx.hidden == on) wfx.hidden = !on;
        if (!on && ws.isOn && ![me justTouched:[@"fault." stringByAppendingString:kind]]) [ws setOn:NO animated:NO];
        NSString *txt = !sup ? ([lay isEqualToString:@"generic_icu"] ? @"non si applica al monitor da letto (sempre in rete)" : @"non rilevato da questo dispositivo") : FaultHint(lay, kind);
        if (![d.text isEqualToString:txt]) d.text = txt;
        CGFloat dw = W - 14 - (on ? 172 : 84);
        if (fabs(d.frame.size.width - dw) > 0.5) { d.frame = CGRectMake(14, 27, dw, 42); t.frame = CGRectMake(14, 5, dw, 22); }
        d.textColor = on ? CTL_INK2 : CTL_INK3;
        t.font = on ? [UIFont boldSystemFontOfSize:CtlFS(15)] : [UIFont systemFontOfSize:CtlFS(15)];
        t.textColor = on ? (grave ? CTL_RED : CTL_ORANGE) : CTL_INK;
        BOOL en = [me faultsAvail] && (sup || on);
        CGFloat a = en ? 1 : 0.38; if (fabs(wr.alpha - a) > 0.01) wr.alpha = a;
        if (wr.userInteractionEnabled != en) wr.userInteractionEnabled = en;
    }];
    return y + 80;
}

#pragma mark - Sequenza degli esiti (solo con «Regole automatiche»)

// Per ogni scarica (1, 2, 3…) «resta», «converte» o un ritmo; dopo l'ultima vale l'ultima. Quando è nascosta, il resto del
// pannello (la «coda» restituita) sale al suo posto. La scarica che tocca adesso è evidenziata.
- (UIView *)seqFold:(UIView *)v y:(CGFloat)y df:(NSDictionary *(^)(void))df cfg:(NSDictionary *(^)(void))cfg setCfg:(void (^)(NSString *, id))setCfg {
    CtlViewController *me = self; CGFloat W = v.bounds.size.width;
    NSInteger nChip = 8, cols = 4; CGFloat cw = (W - 28 - (cols - 1) * 8) / cols;
    CGFloat boxH = 54 + 2 * 46 + 46;
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, boxH)]; box.backgroundColor = CTL_CARD2; box.layer.cornerRadius = 10; box.accessibilityIdentifier = @"seq.box";
    [box addSubview:CtlLabel(CGRectMake(14, 6, W - 28, 22), @"Esito di ogni scarica (sequenza)", 15, NO, CTL_INK)];
    UILabel *sub = CtlLabel(CGRectMake(14, 28, W - 28, 17), @"", 11, NO, CTL_INK3); sub.adjustsFontSizeToFitWidth = YES; sub.minimumScaleFactor = 0.7; [box addSubview:sub];
    UILabel *emptyL = CtlLabel(CGRectMake(14, 54, W - 28, 40), @"Nessuna sequenza: vale «Scariche per convertire». Tocca «+ scarica» per scegliere scarica per scarica.", 12, NO, CTL_INK2);
    emptyL.numberOfLines = 2; emptyL.adjustsFontSizeToFitWidth = YES; emptyL.minimumScaleFactor = 0.85; [box addSubview:emptyL];
    NSArray *(^seq)(void) = ^NSArray * {
        if ([me justTouched:@"seq"] && me->_seqLocal) return me->_seqLocal;
        NSMutableArray *a = [NSMutableArray array]; for (id x in CtlArr(cfg()[@"outcome_sequence"]) ?: @[]) [a addObject:[x description]]; return a;
    };
    void (^send)(NSArray *) = ^(NSArray *l) { me->_seqLocal = l; [me touched:@"seq"]; setCfg(@"outcome_sequence", l); [me refresh]; };
    NSMutableArray<CtlButton *> *chips = [NSMutableArray array];
    for (NSInteger i = 0; i < nChip; i++) {
        CtlButton *c = [CtlButton buttonWithTitle:@"" style:CtlButtonTinted color:CTL_TINT frame:CGRectMake(14 + (i % cols) * (cw + 8), 54 + (i / cols) * 46, cw, 40) target:nil action:NULL];
        c.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(12)]; c.maxLines = 2; c.minFont = 10; c.accessibilityIdentifier = VCF(@"seq.%ld", (long)i);
        c.onTap = ^{ [me pickOutcome:i + 1 done:^(NSString *o) { NSMutableArray *l = [seq() mutableCopy]; if (i < (NSInteger)l.count) { l[i] = o; send(l); } }]; };
        [box addSubview:c]; [chips addObject:c];
    }
    CGFloat bw = (W - 28 - 16) / 3, by = 54 + 2 * 46;
    CtlButton *add = [CtlButton buttonWithTitle:@"+ scarica" style:CtlButtonQuiet color:nil frame:CGRectMake(14, by, bw, 38) target:nil action:NULL];
    CtlButton *del = [CtlButton buttonWithTitle:@"− ultima" style:CtlButtonQuiet color:nil frame:CGRectMake(14 + bw + 8, by, bw, 38) target:nil action:NULL];
    CtlButton *clr = [CtlButton buttonWithTitle:@"Togli la sequenza" style:CtlButtonQuiet color:nil frame:CGRectMake(14 + 2 * (bw + 8), by, bw, 38) target:nil action:NULL];
    NSArray *ids = @[@"seq.add", @"seq.del", @"seq.clear"]; NSUInteger k = 0;
    for (CtlButton *b in @[add, del, clr]) { b.backgroundColor = CTL_CARD; b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; b.maxLines = 2; b.minFont = 11; b.accessibilityIdentifier = ids[k++]; [box addSubview:b]; }
    add.onTap = ^{ NSMutableArray *l = [seq() mutableCopy]; if ((NSInteger)l.count < nChip) { [l addObject:l.lastObject ?: @"stay"]; send(l); } };
    del.onTap = ^{ NSMutableArray *l = [seq() mutableCopy]; if (l.count) { [l removeLastObject]; send(l); } };
    clr.onTap = ^{ send(@[]); };
    [v addSubview:box];
    [self veil:box avail:^BOOL { return df()[@"outcome_sequence_index"] != nil; }];
    UIView *tail = [[UIView alloc] initWithFrame:CGRectMake(0, y + boxH + 6, W, 10)]; [v addSubview:tail];
    _foldTail = tail;
    __weak UIView *wbox = box;
    [self addUpdater:^{
        BOOL autoM = [cfg()[@"outcome_mode"] isEqual:@"auto"];
        NSArray *l = seq(); NSInteger used = [df()[@"outcome_sequence_index"] integerValue];
        sub.text = !l.count ? @"Sostituisce «Scariche per convertire» per FV e TV senza polso"
                            : VCF(@"Scarica %ld è la prossima · dopo l'ultima vale l'ultima · cambiarla riparte dalla 1", (long)MIN(used, (NSInteger)l.count - 1) + 1);
        emptyL.hidden = l.count > 0;
        for (NSInteger i = 0; i < nChip; i++) {
            CtlButton *c = chips[i]; c.hidden = i >= (NSInteger)l.count;
            if (c.hidden) continue;
            NSString *o = l[i];
            NSString *t = VCF(@"%ld · %@", (long)i + 1, [o isEqualToString:@"convert"] ? @"converte" : ([o isEqualToString:@"stay"] ? @"resta" : (@{@"vf": @"FV", @"afib": @"FA", @"vt": @"TV senza polso", @"vt_pulse": @"TV con polso"}[o] ?: CtlRhythmName(o))));
            if (![[c titleForState:UIControlStateNormal] isEqualToString:t]) [c setTitle:t forState:UIControlStateNormal];
            BOOL nextOne = i == MIN(used, (NSInteger)l.count - 1);
            [c setStyle:nextOne ? CtlButtonFilled : CtlButtonTinted color:[o isEqualToString:@"convert"] ? CTL_GREEN : ([o isEqualToString:@"stay"] ? CTL_ORANGE : CTL_TINT)];
            c.alpha = i < used && !nextOne ? 0.5 : 1;
        }
        add.enabled = (NSInteger)l.count < nChip; del.enabled = l.count > 0; clr.enabled = l.count > 0;
        if (wbox.hidden == autoM) wbox.hidden = !autoM;
        [me relayoutFold];
    }];
    return tail;
}
// la «coda» del pannello sta sotto il riquadro della sequenza, oppure al suo posto se è nascosto
- (void)relayoutFold {
    UIView *tail = _foldTail, *v = tail.superview; if (!tail || !v) return;
    UIView *box = nil; for (UIView *x in v.subviews) if ([x.accessibilityIdentifier isEqualToString:@"seq.box"]) box = x;
    if (!box) return;
    CGFloat ty = box.frame.origin.y + (box.hidden ? 0 : box.frame.size.height + 6);
    if (fabs(tail.frame.origin.y - ty) > 0.5) {
        tail.frame = CGRectMake(0, ty, tail.frame.size.width, tail.frame.size.height);
        CGFloat h = ty + tail.frame.size.height + 4;
        v.frame = CGRectMake(0, 0, v.frame.size.width, h);
        if ([v.superview isKindOfClass:[UIScrollView class]]) ((UIScrollView *)v.superview).contentSize = CGSizeMake(v.superview.bounds.size.width, h);
    }
}
- (void)pickOutcome:(NSInteger)n done:(void (^)(NSString *))done {
    CtlSheet *a = [CtlSheet actions:VCF(@"Scarica %ld: che cosa succede?", (long)n) message:nil];
    [a addTitle:@"Resta nel ritmo" style:CtlSheetNormal handler:^{ done(@"stay"); }];
    [a addTitle:@"Converte (ritmo dopo la scarica efficace)" style:CtlSheetNormal handler:^{ done(@"convert"); }];
    for (NSString *r in @[@"sinus", @"sinus_tachycardia", @"sinus_bradycardia", @"afib", @"vf", @"vt", @"asystole", @"pea"])
        [a addTitle:[@"Passa a: " stringByAppendingString:CtlRhythmName(r)] style:CtlSheetNormal handler:^{ done(r); }];
    a.cancelTitle = @"Annulla";
    [a present];
}
- (void)pickRhythm:(NSString *)title done:(void (^)(NSString *))done {
    CtlSheet *a = [CtlSheet actions:title message:nil];
    for (NSString *r in @[@"sinus", @"sinus_tachycardia", @"sinus_bradycardia", @"afib", @"asystole", @"pea"])
        [a addTitle:CtlRhythmName(r) style:CtlSheetNormal handler:^{ done(r); }];
    a.cancelTitle = @"Annulla";
    [a present];
}

#pragma mark - Pannelli a impostazioni: Terapia elettrica / DAE, Monitor e allarmi

- (void)buildSettings {
    for (UIView *x in [_edBody.subviews copy]) [x removeFromSuperview];
    [_rows removeAllObjects]; [_rhythmBtn removeAllObjects]; _nibpInfo = nil;
    CtlScrollView *sc = [[CtlScrollView alloc] initWithFrame:_edBody.bounds]; sc.indicatorStyle = CTL_SCROLL_IND; [_edBody addSubview:sc];
    UIView *v0 = [[UIView alloc] initWithFrame:CGRectMake(0, 0, _edBody.bounds.size.width - 6, 10)]; [sc addSubview:v0];
    UIView *v = v0;
    _foldTail = nil;
    CtlViewController *me = self; CtlModel *m = _m; CGFloat y = 0, VW = v0.bounds.size.width;
    NSDictionary *(^df)(void) = ^NSDictionary * { return CtlDict(m.state[@"defib"]) ?: @{}; };
    NSDictionary *(^cfg)(void) = ^NSDictionary * { return CtlDict(df()[@"config"]) ?: @{}; };
    void (^setCfg)(NSString *, id) = ^(NSString *k, id value) { [m command:@"set_defib_config" value:@{k: value ?: [NSNull null]}]; };
    if ([_sel isEqualToString:@"defib"]) {
        _edTitle.text = @"Terapia elettrica";
        _edSub.text = @"La usano i partecipanti sul monitor. Da qui puoi accendere il loro dispositivo e cambiare modo; sotto, che cosa succede dopo le scariche e con il pacing.";
        // stato dal vivo
        UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, y, VW, 62)]; box.backgroundColor = CTL_CARD2; box.layer.cornerRadius = 10; [v addSubview:box];
        UILabel *live = CtlLabel(CGRectMake(12, 0, VW - 24, 62), @"", 12.5, NO, CTL_INK); live.numberOfLines = 4; live.adjustsFontSizeToFitWidth = YES; live.minimumScaleFactor = 0.8; [box addSubview:live];
        [self addUpdater:^{
            NSDictionary *d = df(), *pc = CtlDict(d[@"pacer"]);
            NSString *md = @{@"off": @"non attiva", @"aed": @"modo DAE", @"manual": @"modo manuale", @"pacer": @"modo pacer"}[CtlStr(d[@"mode"]) ?: @""] ?: @"--";
            NSString *pws = [[me monitorOn] isEqual:@NO] ? @"dispositivo spento · " : @"";
            NSString *pads = [d[@"pads_cable"] isEqual:@"disconnected"] ? @" · CAVO PLACCHE STACCATO" : (!CtlTrue(d[@"pads_connected"]) ? @" · placche non applicate"
                           : (CtlTrue(d[@"pads_poor_contact"]) ? @" · placche: CONTATTO SCARSO" : @" · placche applicate"));
            NSString *ped = [d[@"pads_type"] isEqual:@"pediatric"] || CtlTrue(d[@"aed_child_mode"]) ? VCF(@" · pediatrico %@ J", VCDesc(d[@"aed_effective_energy_j"])) : @"";
            NSString *t = VCF(@"Adesso: %@%@ · %@ J · %@ scariche%@%@%@", pws, md, VCDesc(d[@"energy_j"]), VCDesc(d[@"shock_count"] ?: @0), pads, ped,
                              CtlTrue(pc[@"running"]) ? VCF(@"\nPacing %@ ppm, %@ mA%@", VCDesc(pc[@"rate_ppm"]), VCDesc(pc[@"output_ma"]), CtlTrue(pc[@"capture"]) ? @" — cattura" : @" — senza cattura") : @"");
            NSString *dm = CtlStr(d[@"message"]);
            if (dm.length) t = [t stringByAppendingFormat:@"\n«%@»", dm];
            if (![live.text isEqualToString:t]) live.text = t;
        }];
        y += 70;
        if (_daeMode.boolValue) { UIView *tail = nil; y = [self buildDaeRegia:v y:y df:df cfg:cfg setCfg:setCfg tail:&tail]; if (tail) v = tail; }
        else {
            // accensione a distanza e modi rapidi (comandi set_device_power e defib_mode)
            // 05/12 (richiesta dell'utente): l'accensione è solo in cima alla colonna destra (niente doppione qui)
            y = [self header:@"MODO DEL DISPOSITIVO DEL PARTECIPANTE" in:v y:y];
            NSArray *modes = @[@[@"off", @"Monitoraggio"], @[@"aed", @"DAE"], @[@"manual", @"Manuale"], @[@"pacer", @"Pacer"]];
            CGFloat mw = (VW - 3 * 8) / 4; NSUInteger mi = 0;
            for (NSArray *mo in modes) {
                CtlButton *b = [CtlButton buttonWithTitle:mo[1] style:CtlButtonQuiet color:nil frame:CGRectMake(mi * (mw + 8), y, mw, 44) target:nil action:NULL];
                b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; b.maxLines = 1; b.minFont = 11; b.accessibilityIdentifier = [@"defib.mode." stringByAppendingString:mo[0]];
                NSString *md = mo[0];
                b.onTap = ^{ [me setDefibMode:md]; }; [v addSubview:b];
                __weak CtlButton *wb = b;
                [self addUpdater:^{ BOOL on = [(CtlStr(df()[@"mode"]) ?: @"off") isEqualToString:md]; [wb setStyle:on ? CtlButtonChosen : CtlButtonQuiet color:[md isEqualToString:@"off"] ? CTL_TINT : CTL_ORANGE]; }];
                mi++;
            }
            y += 50;
            UILabel *hint = CtlLabel(CGRectMake(0, y, VW, 30), @"Monitoraggio = terapia elettrica non attiva. A dispositivo spento, DAE, Manuale e Pacer prima lo accendono.", 11.5, NO, CTL_INK3);
            hint.numberOfLines = 2; [v addSubview:hint];
            y += 34;
            y = [self faultSection:v y:y];
            y = [self header:@"ESITO DELLE SCARICHE" in:v y:y];
            y = [self segRow:nil key:@"outcome_mode" items:@[@"Decido io dopo ogni scarica", @"Regole automatiche"] in:v y:y
                         get:^NSInteger { return [cfg()[@"outcome_mode"] isEqual:@"auto"] ? 1 : 0; } set:^(NSInteger i) { setCfg(@"outcome_mode", i ? @"auto" : @"instructor"); } avail:nil];
            y = [self stepRow:@"Scariche per convertire" sub:@"FV / TV senza polso · 0 = mai" key:@"shocks_to_convert" in:v y:y step:1 min:0 max:9 unit:@""
                          get:^id { return cfg()[@"shocks_to_convert"]; } set:^(NSInteger n) { setCfg(@"shocks_to_convert", @(n)); } avail:nil];
            y = [self stepRow:@"Energia minima efficace" sub:@"sotto, la scarica non conta" key:@"min_energy_j" in:v y:y step:10 min:10 max:360 unit:@" J"
                          get:^id { return cfg()[@"min_energy_j"]; } set:^(NSInteger n) { setCfg(@"min_energy_j", @(n)); } avail:nil];
            y = [self rhythmPickRow:@"Ritmo dopo la scarica" ident:@"set.post_shock_rhythm" key:@"post_shock_rhythm" in:v y:y cfg:cfg setCfg:setCfg];
            y = [self switchRow:@"Scarica non sincronizzata → FV" sub:@"su un ritmo con polso (R su T): l'errore ha una conseguenza" key:@"unsync_shock_vf" in:v y:y color:CTL_ORANGE
                            get:^BOOL { return CtlTrue(cfg()[@"unsync_shock_vf"]); } set:^(BOOL on) { setCfg(@"unsync_shock_vf", @((BOOL)on)); } avail:nil];
            v = [self seqFold:v y:y df:df cfg:cfg setCfg:setCfg]; y = 0;
            y = [self header:@"CARDIOVERSIONE E AVANZAMENTI AUTOMATICI" in:v y:y];
            // sync_off_after_shock = nome «positivo» di sync_stays_on: al monitor vecchio si manda la chiave vecchia
            y = [self switchRow:@"La SYNC si spegne dopo la scarica" sub:@"come nella maggior parte dei dispositivi reali" key:@"sync_off" in:v y:y color:nil
                            get:^BOOL { return !CtlTrue(cfg()[@"sync_stays_on"]); }
                            set:^(BOOL on) { if (cfg()[@"device_realism"]) setCfg(@"sync_off_after_shock", @((BOOL)on)); else setCfg(@"sync_stays_on", @((BOOL)!on)); } avail:nil];
            y = [self switchRow:@"Avanzamenti automatici annullabili" sub:@"cardioversione efficace → ritmo qui sotto senza aspettarti; «Annulla» per 5 s" key:@"auto_advance" in:v y:y color:CTL_ORANGE
                            get:^BOOL { return CtlTrue(cfg()[@"auto_advance"]); } set:^(BOOL on) { setCfg(@"auto_advance", @((BOOL)on)); } avail:^BOOL { return cfg()[@"auto_advance"] != nil; }];
            y = [self rhythmPickRow:@"Ritmo dopo la cardioversione" ident:@"set.cv_post_rhythm" key:@"cv_post_rhythm" in:v y:y cfg:cfg setCfg:setCfg];
            y = [self header:@"PACING" in:v y:y];
            y = [self stepRow:@"Soglia di cattura" sub:@"sotto, il pacing non cattura" key:@"capture_threshold_ma" in:v y:y step:5 min:0 max:200 unit:@" mA"
                          get:^id { return cfg()[@"capture_threshold_ma"]; } set:^(NSInteger n) { setCfg(@"capture_threshold_ma", @(n)); } avail:nil];
            y = [self switchRow:@"La cattura è possibile" sub:nil key:@"capture_possible" in:v y:y color:nil get:^BOOL { return CtlTrue(cfg()[@"capture_possible"]); }
                            set:^(BOOL on) { setCfg(@"capture_possible", @((BOOL)on)); } avail:nil];
            y = [self switchRow:@"La cattura genera polso e pressione" sub:@"spento: cattura solo elettrica" key:@"mechanical_capture" in:v y:y color:nil
                            get:^BOOL { return CtlTrue(cfg()[@"mechanical_capture"]); } set:^(BOOL on) { setCfg(@"mechanical_capture", @((BOOL)on)); } avail:nil];
            y = [self switchRow:@"Falsa cattura" sub:@"spike visibili ma nessuna cattura, anche sopra soglia" key:@"false_capture" in:v y:y color:CTL_ORANGE
                            get:^BOOL { return CtlTrue(cfg()[@"false_capture"]); } set:^(BOOL on) { setCfg(@"false_capture", @((BOOL)on)); } avail:^BOOL { return cfg()[@"false_capture"] != nil; }];
            y = [self header:@"DAE" in:v y:y];
            y = [self stepRow:@"RCP fra le analisi" sub:nil key:@"aed_cpr_s" in:v y:y step:30 min:30 max:300 unit:@" s"
                          get:^id { return cfg()[@"aed_cpr_s"]; } set:^(NSInteger n) { setCfg(@"aed_cpr_s", @(n)); } avail:nil];
            y = [self switchRow:@"Istruzioni vocali" sub:nil key:@"voice_prompts" in:v y:y color:nil get:^BOOL { return CtlTrue(cfg()[@"voice_prompts"]); }
                            set:^(BOOL on) { setCfg(@"voice_prompts", @((BOOL)on)); } avail:nil];
            y = [self cprQualityRows:v y:y];
            y = [self header:@"DISPOSITIVO" in:v y:y];
            y = [self realismRow:v y:y cfg:cfg setCfg:setCfg];
        }
    } else {
        _edTitle.text = @"Monitor, allarmi e paziente";
        _edSub.text = @"Audio del monitor e del tablet, funzioni avanzate, movimenti del paziente, allarmi tecnici, NIBP automatica e limiti di allarme.";
        // i volumi in cima al pannello
        y = [self header:@"AUDIO DEL MONITOR" in:v y:y];
        y = [self stepRow:@"Volume generale" sub:nil key:@"volume" in:v y:y step:10 min:0 max:100 unit:@"%"
                      get:^id { return m.state[@"volume_percent"]; } set:^(NSInteger n) { [m command:@"set_volume" value:@(n)]; } avail:nil];
        // volume di SISTEMA del tablet monitor (i tasti fisici sono dentro il guscio); 15 scatti ≈ 7 % l'uno
        if ([CtlNum(m.state[@"tablet_volume_percent"]) integerValue] >= 0 && m.state[@"tablet_volume_percent"])
            y = [self stepRow:@"Volume del tablet monitor" sub:nil key:@"tablet_volume" in:v y:y step:7 min:0 max:100 unit:@"%"
                          get:^id { return m.state[@"tablet_volume_percent"]; } set:^(NSInteger n) { [m command:@"set_tablet_volume" value:@(n)]; } avail:nil];
        y = [self switchRow:@"Bip a ogni battito" sub:nil key:@"qrs_beep" in:v y:y color:nil get:^BOOL { return CtlTrue(m.state[@"qrs_beep_enabled"]); }
                        set:^(BOOL on) { [m command:@"set_qrs_beep" value:@((BOOL)on)]; } avail:nil];
        // le quattro schede del pannello delle funzioni avanzate (facoltative)
        y = [self header:@"FUNZIONI AVANZATE (facoltative)" in:v y:y];
        {
            NSArray *names = @[@"Trend", @"Linee e ventilazione", @"Limiti e ritardi", @"Distrattori ed esami"]; CGFloat bw = (VW - 8) / 2;
            for (NSUInteger i = 0; i < names.count; i++) {
                CtlButton *b = [CtlButton buttonWithTitle:[names[i] stringByAppendingString:@" ›"] style:CtlButtonTinted color:CTL_TINT frame:CGRectMake((i % 2) * (bw + 8), y + (i / 2) * 52, bw, 46) target:nil action:NULL];
                NSInteger tab = i;
                b.onTap = ^{ [me->_fxPanel openIn:me.view tab:tab]; [me refresh]; };
                b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; b.maxLines = 2; b.accessibilityIdentifier = VCF(@"set.fx.%lu", (unsigned long)i); [v addSubview:b];
            }
            y += 106;
        }
        y = [self header:@"MOVIMENTI DEL PAZIENTE (solo con un ritmo con polso)" in:v y:y];
        y = [self segRow:nil key:@"motion" items:@[@"Fermo", @"Lievi", @"Marcati"] in:v y:y
                     get:^NSInteger { NSUInteger i = [@[@"off", @"light", @"strong"] indexOfObject:CtlStr(m.state[@"patient_motion"]) ?: @"off"]; return i == NSNotFound ? 0 : (NSInteger)i; }
                     set:^(NSInteger i) { [m command:@"set_patient_motion" value:@[@"off", @"light", @"strong"][i]]; } avail:nil];
        y = [self switchRow:@"Fisiologia automatica" sub:@"in arresto SpO₂, FR ed EtCO₂ scendono da soli" key:@"auto_physiology" in:v y:y color:nil
                        get:^BOOL { return CtlTrue(m.state[@"auto_physiology"]); } set:^(BOOL on) { [m command:@"set_auto_physiology" value:@((BOOL)on)]; } avail:nil];
        y = [self switchRow:@"Ambulanza in movimento" sub:@"artefatti ECG e SpO₂ con qualsiasi ritmo" key:@"vehicle_motion" in:v y:y color:CTL_ORANGE
                        get:^BOOL { return CtlTrue(m.state[@"vehicle_motion"]); } set:^(BOOL on) { [m command:@"vehicle_motion" value:@((BOOL)on)]; }
                      avail:^BOOL { return m.state[@"vehicle_motion"] != nil; }];
        // allarmi tecnici come distrattori: la sonda resta attaccata; tolto l'allarme il segnale torna da solo
        y = [self header:@"ALLARMI TECNICI (distrattori: la sonda resta attaccata)" in:v y:y];
        BOOL (^techOk)(void) = ^BOOL { return m.state[@"technical_alarms"] != nil; };
        BOOL (^techOn)(NSString *) = ^BOOL(NSString *k) {
            for (id x in CtlArr(m.state[@"technical_alarms"]) ?: @[]) if ([CtlDict(x)[@"kind"] isEqual:k] || [x isEqual:k]) return YES;
            return NO;
        };
        NSArray *techs = @[@[@"ecg_leads_off", @"Elettrodi ECG scollegati", @"ECG tratteggiato, FC «---»"], @[@"spo2_probe_off", @"Sonda SpO₂ scollegata", @"niente SpO₂ né pletismografia"],
                           @[@"nibp_cuff_error", @"Errore del bracciale NIBP", @"le misure finiscono in errore"], @[@"etco2_occlusion", @"Linea CO₂ occlusa", @"capnografia piatta, «---»"],
                           @[@"low_battery", @"Batteria scarica", @"solo il messaggio del monitor"]];
        for (NSArray *t in techs) {
            NSString *kk = t[0];
            y = [self switchRow:t[1] sub:t[2] key:[@"tech." stringByAppendingString:kk] in:v y:y color:CTL_ORANGE get:^BOOL { return techOn(kk); }
                            set:^(BOOL on) { [m command:@"set_technical_alarm" value:@{@"kind": kk, @"on": @((BOOL)on)}]; } avail:techOk];
        }
        // QUESTO CONTROLLER: il suono della scarica (al posto della vibrazione, che l'iPad non ha)
        y = [self header:@"QUESTO CONTROLLER" in:v y:y];
        y = [self switchRow:@"Suono della scarica" sub:@"«cia-clack» a ogni scarica e cardioversione del monitor" key:@"shock_sound" in:v y:y color:nil
                        get:^BOOL { NSUserDefaults *u = [NSUserDefaults standardUserDefaults]; return ![u objectForKey:@"sf_shock_sound"] || [u boolForKey:@"sf_shock_sound"]; }
                        set:^(BOOL on) { [[NSUserDefaults standardUserDefaults] setBool:on forKey:@"sf_shock_sound"]; if (on) [CtlSound shock]; } avail:nil];
        y = [self header:@"NIBP AUTOMATICA (minuti fra le misure)" in:v y:y];
        NSArray *iv = @[@0, @1, @2, @3, @5, @10, @15];
        y = [self segRow:nil key:@"nibp_interval" items:@[@"No", @"1", @"2", @"3", @"5", @"10", @"15"] in:v y:y
                     get:^NSInteger { NSUInteger i = [iv indexOfObject:@([m.state[@"nibp_interval_min"] integerValue])]; return i == NSNotFound ? UISegmentedControlNoSegment : (NSInteger)i; }
                     set:^(NSInteger i) { [m command:@"set_nibp_interval" value:iv[i]]; } avail:nil];
        y = [self header:@"LIMITI DI ALLARME" in:v y:y];
        NSArray *lim = @[@[@"hr_high", @"FC alta", @5, @" bpm"], @[@"hr_low", @"FC bassa", @5, @" bpm"], @[@"spo2_low", @"SpO₂ bassa", @1, @"%"],
                         @[@"sys_high", @"Sistolica alta", @5, @" mmHg"], @[@"sys_low", @"Sistolica bassa", @5, @" mmHg"],
                         @[@"rr_high", @"FR alta", @1, @"/min"], @[@"rr_low", @"FR bassa", @1, @"/min"], @[@"etco2_high", @"EtCO₂ alta", @1, @" mmHg"], @[@"etco2_low", @"EtCO₂ bassa", @1, @" mmHg"]];
        for (NSArray *l in lim) {
            NSString *k = l[0];
            y = [self stepRow:l[1] sub:nil key:k in:v y:y step:[l[2] integerValue] min:1 max:300 unit:l[3]
                          get:^id { return CtlDict(m.state[@"alarm_limits"])[k]; } set:^(NSInteger n) { [m command:@"set_alarm_limits" value:@{k: @(n)}]; } avail:nil];
        }
        CtlButton *rs = [CtlButton buttonWithTitle:@"Ripristina i limiti predefiniti" style:CtlButtonQuiet color:nil frame:CGRectMake(0, y + 2, VW, 44) target:nil action:NULL];
        rs.backgroundColor = CTL_CARD2; rs.titleLabel.font = [UIFont systemFontOfSize:CtlFS(14)]; rs.maxLines = 1; rs.accessibilityIdentifier = @"set.limits.reset";
        rs.onTap = ^{ [m command:@"reset_alarm_limits" value:nil]; [me flash:@"Limiti di allarme ripristinati"]; };
        [v addSubview:rs]; y += 52;
    }
    // con la sequenza degli esiti y è l'altezza della «coda»; relayoutFold la mette al posto giusto
    UIView *tl = _foldTail;
    if (tl) { tl.frame = CGRectMake(0, tl.frame.origin.y, tl.frame.size.width, y); y = tl.frame.origin.y + y; tl.frame = CGRectMake(0, -1, tl.frame.size.width, tl.frame.size.height); }
    v0.frame = CGRectMake(0, 0, v0.bounds.size.width, y + 4);
    sc.contentSize = CGSizeMake(sc.bounds.size.width, y + 4);
    if (tl) [self relayoutFold];
}

#pragma mark - Esito delle scariche («Decido io»)

// dopo una scarica il monitor aspetta l'istruttore: la domanda compare sopra il pannello centrale finché non si risponde (o il
// monitor la chiude da solo dopo 10 s). È legata al numero della scarica: una scarica nuova la chiude o la rifà.
- (void)refreshOutcome {
    NSDictionary *d = CtlDict(_m.state[@"defib"]) ?: @{};
    BOOL pending = CtlTrue(d[@"outcome_pending"]);
    NSString *from = CtlStr(d[@"outcome_from"]);
    NSInteger shockN = [(d[@"outcome_shock"] ?: d[@"shock_count"]) integerValue];
    NSString *sig = pending ? VCF(@"%ld|%@", (long)shockN, VCDesc(from)) : nil;
    NSInteger left = [d[@"outcome_remaining_s"] integerValue];
    _outcomeLeft.text = left > 0 ? VCF(@"Senza scelta fra %ld s resta in %@", (long)left, CtlRhythmName(from).lowercaseString) : @"";
    if ((sig == nil && _outcomeSig == nil) || [sig isEqualToString:_outcomeSig]) return;
    NSInteger prevShock = _outcome ? _outcomeShock : 0;
    _outcomeSig = sig;
    [_outcome removeFromSuperview]; _outcome = nil;
    [_outcomeSheet dismiss]; _outcomeSheet = nil;
    if (!pending) {
        _outcomeShock = 0;
        NSInteger nowShocks = [d[@"shock_count"] integerValue];
        if (prevShock > 0 && nowShocks > prevShock) [self flash:VCF(@"Scarica n. %ld: la domanda sull'esito della scarica n. %ld si è chiusa da sola", (long)nowShocks, (long)prevShock) sec:6];
        return;
    }
    _outcomeShock = shockN;
    BOOL renewed = prevShock > 0 && prevShock != shockN;
    CGFloat W = _center.bounds.size.width;
    UIView *oc = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, renewed ? 296 : 270)]; _outcome = oc;
    oc.backgroundColor = CTL_WARN_BG2; oc.layer.cornerRadius = 12; oc.layer.borderWidth = 2; oc.layer.borderColor = CTL_YELLOW.CGColor;
    BOOL sync = CtlTrue(d[@"outcome_sync"]); NSInteger joule = [d[@"outcome_energy_j"] integerValue];
    UILabel *tt = CtlLabel(CGRectMake(20, 12, W - 40, 26), sync ? @"Cardioversione erogata: che cosa succede adesso?" : @"Scarica erogata: che cosa succede adesso?", 19, YES, CTL_INK);
    tt.adjustsFontSizeToFitWidth = YES; tt.minimumScaleFactor = 0.8; [oc addSubview:tt];
    UILabel *sub = CtlLabel(CGRectMake(20, 38, W - 40, 20), VCF(@"%@ n. %@%@ · il paziente è ancora in %@", sync ? @"Sincronizzata" : @"Scarica", VCDesc(d[@"outcome_shock"] ?: d[@"shock_count"]),
                                                              joule > 0 ? VCF(@" · %ld J", (long)joule) : @"", CtlRhythmName(from).lowercaseString), 13, NO, CTL_WARN_INK2);
    sub.adjustsFontSizeToFitWidth = YES; sub.minimumScaleFactor = 0.8; [oc addSubview:sub];
    CGFloat top = renewed ? 26 : 0;
    UILabel *lf = CtlLabel(CGRectMake(20, 62 + top, W - 40, 22), @"", 14, YES, CTL_YELLOW);
    lf.accessibilityIdentifier = @"outcome.countdown"; [oc addSubview:lf]; _outcomeLeft = lf;
    if (left > 0) lf.text = VCF(@"Senza scelta fra %ld s resta in %@", (long)left, CtlRhythmName(from).lowercaseString);
    if (renewed) {
        UILabel *nb = CtlLabel(CGRectMake(20, 60, W - 40, 20), VCF(@"Domanda aggiornata alla scarica n. %ld: quella della scarica n. %ld non vale più", (long)shockN, (long)prevShock), 13, YES, CTL_YELLOW);
        nb.adjustsFontSizeToFitWidth = YES; nb.minimumScaleFactor = 0.75; nb.accessibilityIdentifier = @"outcome.renewed"; [oc addSubview:nb];
    }
    // le scelte più frequenti a un tocco; «Altro ritmo…» apre tutti i ritmi. «(ROSC)» solo se la scarica parte da un arresto
    NSString *rosc = VCIsArrest(from) ? @" (ROSC)" : @"";
    NSArray *opts = @[@[@"stay", VCF(@"Resta in %@", CtlRhythmName(from).lowercaseString)], @[@"sinus", [@"Sinusale" stringByAppendingString:rosc]],
                      @[@"sinus_tachycardia", [@"Tachicardia sinusale" stringByAppendingString:rosc]], @[@"vf", @"Fibrillazione ventricolare"], @[@"asystole", @"Asistolia"],
                      @[@"pea", @"PEA"], @[@"other", @"Altro ritmo…"]];
    CGFloat bw = (W - 40 - 2 * 8) / 3; NSUInteger i = 0; CtlModel *m = _m; CtlViewController *me = self;
    for (NSArray *o in opts) {
        NSString *key = o[0];
        CtlButton *b = [CtlButton buttonWithTitle:o[1] style:i == 0 ? CtlButtonQuiet : CtlButtonFilled color:[key hasPrefix:@"sinus"] ? CTL_GREEN : CTL_TINT
                                            frame:CGRectMake(20 + (i % 3) * (bw + 8), 90 + top + (i / 3) * 58, bw, 50) target:nil action:NULL];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; b.minFont = 11; b.accessibilityIdentifier = [@"outcome." stringByAppendingString:key];
        // dopo il tocco la domanda si blocca finché il monitor risponde (niente doppio esito)
        if ([key isEqualToString:@"other"]) { b.onTap = ^{ [me outcomeOther:oc shock:shockN]; }; b.frame = CGRectMake(20, 90 + top + 2 * 58, W - 40, 50); }
        else b.onTap = ^{
            if (me->_outcome != oc) return;
            oc.userInteractionEnabled = NO; oc.alpha = 0.6;
            [m command:@"defib_outcome" value:key extra:@{@"shock": @(shockN)} done:^(BOOL ok, NSString *e) { if (!ok && me->_outcome == oc) { oc.userInteractionEnabled = YES; oc.alpha = 1; } }];
        };
        [oc addSubview:b]; i++;
    }
    [_center addSubview:oc];
    [self placeOutcome];
}
// in sola osservazione l'etichetta «ANNOTI · comanda …» copre il titolo della domanda: la domanda scende
- (void)placeOutcome {
    if (!_outcome) return;
    CGFloat oy = _observing ? 30 : 0;
    if (fabs(_outcome.frame.origin.y - oy) > 0.5) _outcome.frame = CGRectMake(0, oy, _outcome.frame.size.width, _outcome.frame.size.height);
}
- (void)outcomeOther:(UIView *)oc shock:(NSInteger)shockN {
    CtlSheet *a = [CtlSheet actions:VCF(@"Dopo la scarica n. %ld il paziente passa a", (long)shockN) message:nil];
    CtlModel *m = _m; CtlViewController *me = self;
    _outcomeSheet = a;
    __weak CtlSheet *wa = a;
    for (NSString *r in VCRhythmOrder())
        [a addTitle:CtlRhythmName(r) style:CtlSheetNormal handler:^{
            if (me->_outcomeSheet == wa) me->_outcomeSheet = nil;
            if (!oc.userInteractionEnabled || me->_outcome != oc) return;
            oc.userInteractionEnabled = NO; oc.alpha = 0.6;
            [m command:@"defib_outcome" value:r extra:@{@"shock": @(shockN)} done:^(BOOL ok, NSString *e) { if (!ok && me->_outcome == oc) { oc.userInteractionEnabled = YES; oc.alpha = 1; } }];
        }];
    a.cancelTitle = @"Annulla";
    [a present];
}

#pragma mark - Sala in diretta

- (void)openMonitorPanel { _sel = @"monitor"; [self refresh]; }
- (void)openSala { _sel = [_sel isEqualToString:@"sala"] ? @"hr" : @"sala"; if ([_sel isEqualToString:@"sala"]) [_sala retryVideo]; [self refresh]; }
// «Farmaci» (05/12): pannello in un file suo (CtlDrugsPanel), aperto dalla tessera FARMACI; qui solo l'aggancio alla regia
- (void)buildDrugs {
    for (UIView *x in [_edBody.subviews copy]) [x removeFromSuperview];
    [_rows removeAllObjects]; [_rhythmBtn removeAllObjects]; _nibpInfo = nil;
    if (!_drugsPanel) {
        CtlViewController *me = self;
        _drugsPanel = [[CtlDrugsPanel alloc] initWithFrame:_edBody.bounds model:_m];
        _drugsPanel.observing = ^BOOL { return me->_observing; };
        _drugsPanel.send = ^(CtlButton *b, NSString *name, id value, NSDictionary *extra, NSString *ok) { [me send:b name:name value:value critical:YES ok:ok extra:extra then:nil]; };
    }
    _edTitle.text = @"Farmaci";
    _edSub.text = _drugsPanel.helpText;
    [_edBody addSubview:_drugsPanel];
    [_drugsPanel refresh];
}
- (void)styleSala {
    BOOL on = [_sel isEqualToString:@"sala"], ear = _sala.audioOn;
    NSString *t = on ? @"Sala\naperta" : (ear ? @"Sala\naudio" : @"Sala ›");
    if (![[_salaBtn titleForState:UIControlStateNormal] isEqualToString:t]) [_salaBtn setTitle:t forState:UIControlStateNormal];
    [_salaBtn setStyle:on ? CtlButtonChosen : (ear ? CtlButtonTinted : CtlButtonQuiet) color:ear || on ? CTL_GREEN : nil];
}
- (void)buildSala {
    for (UIView *x in [_edBody.subviews copy]) [x removeFromSuperview];
    [_rows removeAllObjects]; [_rhythmBtn removeAllObjects]; _nibpInfo = nil;
    CGFloat W = _edBody.bounds.size.width;
    _edTitle.text = @"Sala in diretta";
    _edSub.text = @"Fotocamera frontale e microfono del monitor, solo in diretta: niente viene registrato né salvato. Sul monitor intanto compare «● IN DIRETTA». Serve la stessa rete Wi-Fi per i due tablet.";
    CGFloat BH = 300;
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, BH)]; box.backgroundColor = CTL_VIDEO_BG; box.layer.cornerRadius = 10; box.clipsToBounds = YES;
    box.accessibilityIdentifier = @"sala.video"; [_edBody addSubview:box];
    UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(0, (BH - W * 3 / 4) / 2, W, W * 3 / 4)]; [box addSubview:iv];
    UILabel *wait = CtlLabel(CGRectMake(20, BH / 2 - 40, W - 40, 60), @"", 14, YES, CTL_INK2); wait.textAlignment = NSTextAlignmentCenter; wait.numberOfLines = 3; [box addSubview:wait];
    UILabel *stats = CtlLabel(CGRectMake(8, 8, 280, 20), @"", 11.5, YES, CTL_VIDEO_INK); stats.backgroundColor = [CTL_VIDEO_BG colorWithAlphaComponent:0.55];
    stats.layer.cornerRadius = 5; stats.clipsToBounds = YES; stats.textAlignment = NSTextAlignmentCenter; stats.font = CtlDigits(11.5, YES); stats.adjustsFontSizeToFitWidth = YES; stats.minimumScaleFactor = 0.8; [box addSubview:stats];
    CtlSala *sala = _sala; CtlViewController *me = self;
    CtlButton *rb = [CtlButton buttonWithTitle:@"Riprova" style:CtlButtonTinted color:CTL_GREEN frame:CGRectMake((W - 160) / 2, BH / 2 + 30, 160, 44) target:nil action:NULL];
    rb.onTap = ^{ [sala retryVideo]; [me refresh]; };
    rb.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; rb.maxLines = 1; rb.accessibilityIdentifier = @"sala.retry"; rb.hidden = YES; [box addSubview:rb];
    CGFloat y = BH + 10;
    CtlButton *ab = [CtlButton buttonWithTitle:@"Audio spento" style:CtlButtonQuiet color:nil frame:CGRectMake(0, y, 150, 46) target:nil action:NULL];
    ab.onTap = ^{ [sala setAudio:!sala.audioOn]; [me refresh]; };
    ab.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; ab.maxLines = 1; ab.accessibilityIdentifier = @"sala.audio"; [ab setIcon:@"speaker.2" above:NO]; [_edBody addSubview:ab];
    UILabel *vl = CtlLabel(CGRectMake(162, y - 2, 120, 16), @"", 10.5, YES, CTL_INK3); [_edBody addSubview:vl];
    UISlider *sl = [[UISlider alloc] initWithFrame:CGRectMake(162, y + 12, 120, 34)]; sl.minimumValue = 0; sl.maximumValue = 1; sl.value = sala.volume;
    sl.minimumTrackTintColor = CTL_GREEN; sl.accessibilityIdentifier = @"sala.volume";
    [sl addTarget:self action:@selector(salaVolume:) forControlEvents:UIControlEventValueChanged];
    sl.tag = 41; vl.tag = 42; [_edBody addSubview:sl];
    CtlButton *qb = [CtlButton buttonWithTitle:@"" style:CtlButtonQuiet color:nil frame:CGRectMake(W - 140, y, 140, 46) target:nil action:NULL];
    qb.onTap = ^{ sala.lowQuality = !sala.lowQuality; [sala retryVideo]; [sala restartVideo]; [me refresh]; };
    qb.titleLabel.font = [UIFont systemFontOfSize:CtlFS(12.5)]; qb.maxLines = 2; qb.minFont = 11; qb.accessibilityIdentifier = @"sala.quality"; [_edBody addSubview:qb];
    CGFloat y2 = y + 58;
    UIView *meterBg = [[UIView alloc] initWithFrame:CGRectMake(0, y2 + 6, 150, 8)]; meterBg.backgroundColor = CTL_CARD2; meterBg.layer.cornerRadius = 4; [_edBody addSubview:meterBg];
    UIView *meter = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 8)]; meter.backgroundColor = CTL_GREEN; meter.layer.cornerRadius = 4; [meterBg addSubview:meter];
    UILabel *al = CtlLabel(CGRectMake(162, y2 - 2, W - 162 - 156, 24), @"", 11, NO, CTL_INK3); al.numberOfLines = 2; al.adjustsFontSizeToFitWidth = YES; al.minimumScaleFactor = 0.75; [_edBody addSubview:al];
    CtlButton *cb = [CtlButton buttonWithTitle:@"Chiudi la sala" style:CtlButtonTinted color:CTL_RED frame:CGRectMake(W - 146, y2 - 6, 146, 40) target:nil action:NULL];
    cb.onTap = ^{ [sala stopAll]; me->_sel = @"hr"; [me refresh]; };
    cb.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; cb.maxLines = 1; cb.accessibilityIdentifier = @"sala.close"; [_edBody addSubview:cb];
    sala.onFrame = ^(UIImage *img) {
        CGFloat r = img.size.width / MAX(1, img.size.height);
        CGFloat w = MIN(W, BH * r), h = w / r;
        iv.frame = CGRectMake((W - w) / 2, (BH - h) / 2, w, h);
        iv.image = img;
        if (!wait.hidden) wait.hidden = YES;
    };
    sala.onChange = ^{ if ([me->_sel isEqualToString:@"sala"]) for (void (^u)(void) in [me->_updaters copy]) u(); [me styleSala]; };
    sala.onClosed = ^(NSString *why) { [me flash:why]; [me refresh]; };
    vl.text = VCF(@"VOLUME %ld %%", lround(sala.volume * 100));
    CtlModel *m = _m;
    [self addUpdater:^{
        // con un errore del video niente riapertura automatica: «Riprova»
        if ([me->_sel isEqualToString:@"sala"] && !sala.videoOn && !sala.videoError && m.stage == CtlStageReady) [sala startVideo];
        NSString *err = sala.videoError;
        rb.hidden = !err || sala.videoOn;
        wait.hidden = !err && !sala.videoWaiting;
        wait.text = err ?: (sala.videoWaiting ? @"Collegamento alla fotocamera del monitor…" : @"");
        if (err || sala.videoWaiting) iv.image = nil;
        stats.hidden = !sala.videoOn || sala.videoWaiting;
        stats.text = VCF(@"%.0f fps · ritardo ≈ %@ · %.0f kB/s%@", sala.fps, sala.delayMs >= 0 ? VCF(@"%lld ms", sala.delayMs) : @"--", sala.kbps, sala.lowQuality ? @" · 320" : @"");
        [ab setTitle:sala.audioOn ? @"Audio acceso" : @"Audio spento" forState:UIControlStateNormal];
        [ab setStyle:sala.audioOn ? CtlButtonChosen : CtlButtonQuiet color:sala.audioOn ? CTL_GREEN : nil];
        [qb setTitle:sala.lowQuality ? @"Qualità: bassa\n(rete debole)" : @"Qualità: normale\n(tocca per ridurre)" forState:UIControlStateNormal];
        meter.frame = CGRectMake(0, 0, 150 * (sala.audioOn ? MIN(1, sala.audioLevel) : 0), 8);
        al.text = sala.audioError ?: (!sala.audioOn ? @"Audio spento: tocca per ascoltare la sala" : (sala.audioWaiting ? @"Collegamento al microfono…"
                  : VCF(@"audio %.0f kB/s · in coda %lld ms", sala.audioKbps, sala.audioBufMs)));
        al.textColor = sala.audioError ? CTL_ORANGE : CTL_INK3;
    }];
}
- (void)salaVolume:(UISlider *)sl { [_sala setVolume:sl.value]; ((UILabel *)[_edBody viewWithTag:42]).text = VCF(@"VOLUME %ld %%", lround(_sala.volume * 100)); }

- (void)assessCrt { CtlViewController *me = self; [_m command:@"assess_crt" value:nil done:^(BOOL ok, NSString *e) { if (ok) [me flash:@"Refill: valutazione in corso sul monitor"]; }]; }
- (void)spo2Option:(UISwitch *)s {
    _swTouched[s.accessibilityIdentifier ?: @""] = @(CACurrentMediaTime());
    if ([s.accessibilityIdentifier isEqualToString:@"spo2.lowperf"]) [_m command:@"set_spo2_low_perfusion" value:@((BOOL)s.isOn)];
    else [_m command:@"set_spo2_signal_valid" value:@((BOOL)!s.isOn)];
}

#pragma mark - Insorgenza e ampiezza della FV

- (NSString *)onsetMode { return _onsetImmediate ? @"immediate" : @"auto"; }
// «adesso» durante una rampa calcolato fra una lettura e l'altra (il monitor fa una rampa lineare)
- (NSNumber *)liveValue:(NSString *)k transition:(NSDictionary *)t {
    NSNumber *v0 = [self valueFor:k]; if (!v0) return nil;
    NSDictionary *st = _m.state;
    if (st != _rampStateObj) { _rampStateObj = st; _rampStateAt = CACurrentMediaTime(); }
    NSNumber *re = CtlNum(t[@"remaining_exact_s"]), *to = CtlNum(t[@"to"]);
    if (!re || !to) return v0;
    if ([st[@"simulation_running"] isEqual:@NO]) return v0;
    double x = re.doubleValue <= 0 ? 1 : MIN(1, (CACurrentMediaTime() - _rampStateAt) / re.doubleValue);
    double f = pow(10, [VCPDef(k)[@"dec"] integerValue]);
    return @(round((v0.doubleValue + (to.doubleValue - v0.doubleValue) * x) * f) / f);
}
- (NSString *)rampNote:(NSString *)k transition:(NSDictionary *)t mon:(NSString *)mn {
    NSNumber *re = CtlNum(t[@"remaining_exact_s"]);
    id left = re && _rampStateObj == _m.state ? @((long)MAX(0, ceil(re.doubleValue - (CACurrentMediaTime() - _rampStateAt)))) : t[@"remaining_s"];
    NSString *now = VCNum([self liveValue:k transition:t], [VCPDef(k)[@"dec"] integerValue]);
    return !mn.length ? VCF(@"adesso %@ → arrivo %@ · ancora %@ s", now, VCDesc(t[@"to"]), VCDesc(left))
                      : VCF(@"adesso %@ → %@ · %@ s · %@", now, VCDesc(t[@"to"]), VCDesc(left), [mn stringByReplacingOccurrencesOfString:@"sul monitor ora: " withString:@"sul monitor "]);
}
// solo le note delle righe in rampa, 4 volte al secondo e solo se c'è una transizione
- (void)refreshRampNotes {
    NSDictionary *st = _m.state; if (!st || !_rows.count) return;
    NSDictionary *tr = CtlDict(st[@"transitions"]); if (!tr.count) return;
    for (NSString *k in _rows) {
        NSDictionary *t = CtlDict(tr[k]); if (!t || _pending[k]) continue;
        [_rows[k] setNote:[self rampNote:k transition:t mon:[self monNote:k state:st ramp:YES]]];
    }
}
// «sul monitor ora: N» solo se il numero a schermo è diverso dal valore impostato durante una rampa (o un preludio, o un cambio recente)
- (NSString *)monNote:(NSString *)k state:(NSDictionary *)st ramp:(BOOL)ramp {
    if (![k isEqualToString:@"heart_rate_bpm"] && ![k isEqualToString:@"spo2_percent"]) return @"";
    NSNumber *vn = CtlNum(st[k]); if (!vn) return @"";
    double v = vn.doubleValue, now = CACurrentMediaTime();
    if (_monLastVal[k] && _monLastVal[k].doubleValue != v) _monChangedAt[k] = @(now);
    _monLastVal[k] = @(v);
    NSNumber *mv = CtlNum(CtlDict(st[@"monitor_numerics"])[k]); if (!mv) return @"";
    if (fabs(mv.doubleValue - v) < ([k isEqualToString:@"heart_rate_bpm"] ? 2 : 1)) return @"";
    if (!(ramp || st[@"rhythm_onset"] || now - (_monChangedAt[k] ? _monChangedAt[k].doubleValue : -1e9) < 30)) return @"";
    return VCF(@"sul monitor ora: %ld", (long)mv.integerValue);
}
static NSString *MvText(double v) { return [VCF(@"%.2f", v) stringByReplacingOccurrencesOfString:@"." withString:@","]; }
static NSString *VfClassName(id c) { return @{@"coarse": @"grossolana", @"medium": @"media", @"fine": @"fine"}[CtlStr(c) ?: @""] ?: @""; }

// fascia «INSORGENZA IN CORSO · N s / fase → ritmo» con «Subito ora», a tutta larghezza sotto i ritmi
- (void)buildOnsetBandY:(CGFloat)y bw:(CGFloat)bw bh:(CGFloat)bh width:(CGFloat)W {
    CGFloat x = 0, w = W;
    UIView *band = [[UIView alloc] initWithFrame:CGRectMake(x, y, w, bh)]; band.layer.cornerRadius = 10; band.layer.borderWidth = 1.5; band.hidden = YES;
    band.accessibilityIdentifier = @"onset.band"; [_edBody addSubview:band];
    CGFloat tw = w - 12 - 96 - 8;
    UILabel *t = CtlLabel(CGRectMake(10, 3, tw, 16), @"", 11, YES, CTL_INK); t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.8; [band addSubview:t];
    UILabel *d = CtlLabel(CGRectMake(10, 18, tw, bh - 24), @"", 12, NO, CTL_INK); d.numberOfLines = 2; d.adjustsFontSizeToFitWidth = YES; d.minimumScaleFactor = 0.75; [band addSubview:d];
    UIView *track = [[UIView alloc] initWithFrame:CGRectMake(10, bh - 5, tw, 3)]; track.backgroundColor = CTL_HAIR(0.10); track.layer.cornerRadius = 1.5; [band addSubview:track];
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 3)]; bar.backgroundColor = CTL_INK2; bar.layer.cornerRadius = 1.5; [track addSubview:bar];
    CtlButton *sk = [CtlButton buttonWithTitle:@"Subito ora" style:CtlButtonQuiet color:nil frame:CGRectMake(w - 96 - 5, 4, 96, bh - 8) target:nil action:NULL];
    sk.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; sk.maxLines = 1; sk.accessibilityIdentifier = @"onset.skip";
    CtlViewController *me = self; __weak CtlButton *wsk = sk;
    sk.onTap = ^{ [me onsetSkip:wsk]; };
    [band addSubview:sk];
    _onsetBand = band; _onsetTitleL = t; _onsetTextL = d; _onsetBar = bar; _onsetSkipBtn = sk;
}
// riga «Grossolana · Fine · Automatica» + valore attuale e avviso del DAE sotto 0,1 mV
// 05/12 (rev. 3): tutto nei 66 pt sotto i ritmi, al posto della fascia di insorgenza (prima scendeva fin sopra la striscia dei
// messaggi e il testo restava schiacciato): segmenti alti 46 (corpo 13 grassetto) a sinistra, a destra il valore su due righe
// («FV 1,00 mV» / «grossolana») o, con la FV in arrivo, «Subito ora»; sotto, una riga intera: spiegazione, avviso del DAE o insorgenza
- (void)buildVfRowY:(CGFloat)y width:(CGFloat)W height:(CGFloat)H {
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 66)]; row.hidden = YES; row.accessibilityIdentifier = @"vf.row"; [_edBody addSubview:row];
    CGFloat rc = 100, bh = 46, bw = floor((W - rc - 10 - 12) / 3);
    NSArray *vals = @[@[@"coarse", @"Grossolana"], @[@"fine", @"Fine"], @[@"auto", @"Automatica"]];
    CtlViewController *me = self;
    for (NSUInteger i = 0; i < 3; i++) {
        CtlButton *b = [CtlButton buttonWithTitle:vals[i][1] style:CtlButtonQuiet color:nil frame:CGRectMake(i * (bw + 6), 0, bw, bh) target:nil action:NULL];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(13)]; b.maxLines = 1; b.minFont = 12; b.accessibilityIdentifier = [@"vf." stringByAppendingString:vals[i][0]];
        NSString *v = vals[i][0]; __weak CtlButton *wb = b;
        b.onTap = ^{ [me vfSet:wb value:v]; };
        [row addSubview:b]; _vfBtns[v] = b;
    }
    UILabel *l1 = CtlLabel(CGRectMake(W - rc, 5, rc, 18), @"", 13, YES, CTL_INK); l1.adjustsFontSizeToFitWidth = YES; l1.minimumScaleFactor = 0.85; [row addSubview:l1];
    UILabel *l3 = CtlLabel(CGRectMake(W - rc, 23, rc, 17), @"", 12, NO, CTL_INK2); l3.adjustsFontSizeToFitWidth = YES; l3.minimumScaleFactor = 0.85; [row addSubview:l3];
    UILabel *l2 = CtlLabel(CGRectMake(0, bh + 4, W, 16), @"", 12, NO, CTL_INK2); l2.adjustsFontSizeToFitWidth = YES; l2.minimumScaleFactor = 0.85; [row addSubview:l2];
    _vfRow = row; _vfInfo1 = l1; _vfInfo2 = l2; _vfInfo3 = l3;
}
#pragma mark - Flutter atriale (conduzione) ed effetto adenosina

static NSArray<NSArray *> *CondOptions(void) { return @[@[@"2:1", @"2:1"], @[@"3:1", @"3:1"], @[@"4:1", @"4:1"], @[@"variable", @"Variabile"]]; }
// «CONDUZIONE AV  2:1 3:1 4:1 Variabile»: una riga che compare quando il ritmo è il flutter (o sta arrivando); la scelta si può dare sempre
- (void)buildCondRowY:(CGFloat)y width:(CGFloat)W {
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 56)]; row.hidden = YES; row.accessibilityIdentifier = @"cond.row"; [_edBody addSubview:row];
    CtlViewController *me = self;
    UILabel *cap = CtlLabel(CGRectMake(0, 0, W, 15), @"CONDUZIONE AV DEL FLUTTER (quanti atriali per ogni QRS)", 11, YES, CTL_INK2); cap.adjustsFontSizeToFitWidth = YES; cap.minimumScaleFactor = 0.8; [row addSubview:cap];
    CGFloat bw = (W - 3 * 8) / 4;
    NSUInteger i = 0;
    for (NSArray *o in CondOptions()) {
        CtlButton *b = [CtlButton buttonWithTitle:o[1] style:CtlButtonQuiet color:nil frame:CGRectMake(i * (bw + 8), 18, bw, 34) target:nil action:NULL];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; b.maxLines = 1; b.accessibilityIdentifier = [@"cond." stringByAppendingString:o[0]];
        NSString *v = o[0]; __weak CtlButton *wb = b;
        b.onTap = ^{ [me condSet:wb value:v]; };
        [row addSubview:b]; _condBtns[v] = b; i++;
    }
    _condRow = row;
}
- (void)condSet:(CtlButton *)b value:(NSString *)v {
    double now = CACurrentMediaTime(); if (now - _condTapAt < 0.5) return;
    _condTapAt = now;
    NSString *nm = [v isEqualToString:@"variable"] ? @"variabile" : v;
    [self send:b name:@"set_flutter_conduction" value:v critical:NO ok:VCF(@"Eseguito dal monitor: conduzione del flutter %@", nm) extra:nil then:nil];
}
- (void)refreshCond:(NSDictionary *)st current:(NSString *)cur {
    if (!_condRow) return;
    NSString *to = CtlStr(CtlDict(st[@"rhythm_onset"])[@"to"]);
    BOOL fl = [cur isEqualToString:@"atrial_flutter"] || [to isEqualToString:@"atrial_flutter"];
    BOOL vf = ([cur isEqualToString:@"vf"] && CtlNum(st[@"vf_amplitude_mv"])) || [to isEqualToString:@"vf"];
    _condRow.hidden = !fl || vf;
    if (_condRow.hidden) return;
    // senza la fascia di insorgenza la riga sale al suo posto (prima restava sotto, con un vuoto sopra)
    CGFloat cy = _onsetBand && !_onsetBand.hidden ? CGRectGetMaxY(_onsetBand.frame) + 6 : (_onsetBand ? _onsetBand.frame.origin.y : _condRow.frame.origin.y);
    if (fabs(_condRow.frame.origin.y - cy) > 0.5) { CGRect f = _condRow.frame; f.origin.y = cy; _condRow.frame = f; }
    NSString *sel = CtlStr(st[@"flutter_conduction"]) ?: @"2:1";
    NSDictionary *names = @{@"2:1": @"2:1", @"3:1": @"3:1", @"4:1": @"4:1", @"variable": @"Variabile"};
    for (NSString *k in _condBtns) {
        CtlButton *b = _condBtns[k]; BOOL on = [k isEqualToString:sel];
        [b setStyle:on ? CtlButtonChosen : CtlButtonQuiet color:on ? CTL_TINT : nil];
        if (!on && !CtlLight) { b.layer.borderWidth = 1.5; b.layer.borderColor = CTL_HAIR(0.22).CGColor; }
        NSString *tt = [(on ? @"● " : @"") stringByAppendingString:names[k]];
        if (![[b titleForState:UIControlStateNormal] isEqualToString:tt]) [b setTitle:tt forState:UIControlStateNormal];
    }
}

// adenosina (ora solo nel pannello Farmaci): il cue arriva all'istruttore anche se non guarda i Farmaci, con un avviso quando
// inizia l'effetto (il cue NON va sul monitor)
- (void)refreshAdeno:(NSDictionary *)st {
    NSDictionary *ad = CtlDict(st[@"adenosine"]);
    NSString *ph = CtlStr(ad[@"phase"]), *cue = CtlStr(ad[@"cue"]);
    if ([ph isEqualToString:@"effect"] && cue.length && ![_adCueSaid isEqualToString:cue]) { _adCueSaid = cue; [self flashInfo:VCF(@"Adenosina, effetto: %@", cue) sec:8]; }
    if (!ad) _adCueSaid = nil;
}
- (void)refreshOnset:(NSDictionary *)st current:(NSString *)cur {
    BOOL heart = [_sel isEqualToString:@"rhythm"] || [_sel isEqualToString:@"hr"];
    // in sola osservazione al suo posto c'è l'etichetta «ANNOTI · comanda …»
    BOOL showSeg = heart && !_observing;
    _onsetCap.hidden = !showSeg;
    CGFloat titleW = _observing ? _roleTag.frame.origin.x - VCCX - 8 - 20 : (heart ? _onsetCap.frame.origin.x - 4 - 20 : VCCW - 40 - 56);
    if (fabs(_edTitle.frame.size.width - titleW) > 0.5) { _edTitle.frame = CGRectMake(20, 14, titleW, 28); _edTitle.adjustsFontSizeToFitWidth = YES; _edTitle.minimumScaleFactor = 0.75; }
    for (CtlButton *b in _onsetSeg) {
        b.hidden = !showSeg;
        BOOL imm = [b.accessibilityIdentifier isEqualToString:@"onset.immediate"], on = imm == _onsetImmediate;
        // scelta: quella scelta piena con «●» (azzurro = Realistica, ambra = Di colpo), l'altra a contorno
        [b setStyle:on ? CtlButtonChosen : CtlButtonQuiet color:on ? (imm ? CTL_AMBER : CTL_TINT) : nil];
        if (!on && !CtlLight) { b.layer.borderWidth = 1.5; b.layer.borderColor = CTL_HAIR(0.22).CGColor; }
        NSString *tt = [(on ? @"● " : @"") stringByAppendingString:imm ? @"Di colpo" : @"Realistica"];
        if (![[b titleForState:UIControlStateNormal] isEqualToString:tt]) [b setTitle:tt forState:UIControlStateNormal];
    }
    NSDictionary *o = CtlDict(st[@"rhythm_onset"]);
    NSString *to = CtlStr(o[@"to"]);
    // 05/12 (utente): con un layout solo DAE sul monitor niente riga dell'ampiezza (nessun tracciato a schermo): resta la
    // «Automatica» del monitor (grossolana, poi più fine senza RCP, fino a sotto 0,1 mV = il DAE non scarica)
    BOOL daeOnly = _daeMode.boolValue;
    BOOL vfIncoming = _vfRow && !daeOnly && [to isEqualToString:@"vf"] && ![cur isEqualToString:@"vf"];
    if (_onsetBand) {
        _onsetBand.hidden = o == nil || vfIncoming;      // FV in arrivo: l'insorgenza sta nella riga della FV (sotto)
        if (o) {
            UIColor *c = VCIsArrest(to) ? CTL_RED : CTL_GREEN;
            _onsetBand.backgroundColor = [c colorWithAlphaComponent:0.12]; _onsetBand.layer.borderColor = c.CGColor;
            _onsetTitleL.textColor = c;
            _onsetTitleL.text = VCF(@"INSORGENZA IN CORSO · %ld s", (long)ceil([o[@"remaining_s"] doubleValue]));
            NSString *sh = @{@"vf": @"FV", @"vt": @"TV senza polso", @"vt_pulse": @"TV con polso", @"afib": @"FA", @"pea": @"PEA", @"asystole": @"asistolia",
                             @"sinus": @"sinusale", @"sinus_tachycardia": @"tachicardia sinusale", @"sinus_bradycardia": @"bradicardia sinusale", @"svt": @"TPSV", @"atrial_flutter": @"flutter atriale", @"torsades": @"torsione di punta"}[to ?: @""] ?: CtlRhythmName(to);
            _onsetTextL.text = VCF(@"%@ → %@", VCDesc(o[@"phase_label"] ?: o[@"text"]), sh);
            double dur = [o[@"duration_s"] doubleValue], f = dur > 0 ? MIN(1, [o[@"elapsed_s"] doubleValue] / dur) : 0;
            _onsetBar.frame = CGRectMake(0, 0, _onsetBar.superview.bounds.size.width * f, 3);
        }
    }
    if (![to isEqualToString:@"vf"] && ![cur isEqualToString:@"vf"]) _vfPick = nil;
    // ampiezza della FV: con la FV attuale (valori del monitor) o in arrivo (la scelta vale all'arrivo)
    NSNumber *mv = CtlNum(st[@"vf_amplitude_mv"]);
    BOOL vfNow = [cur isEqualToString:@"vf"] && mv && !daeOnly, vfComing = [to isEqualToString:@"vf"] && !daeOnly;
    if (!_vfRow) return;
    _vfRow.hidden = !(vfNow || vfComing) || (o && !vfComing);      // dalla FV verso un altro ritmo: c'è la fascia, l'ampiezza non serve più
    if (_onsetSkipBtn) {            // «Subito ora»: nella colonna destra della riga della FV in arrivo, altrimenti nella fascia
        UIView *home = vfComing && !vfNow ? _vfRow : _onsetBand;
        if (_onsetSkipBtn.superview != home) {
            [home addSubview:_onsetSkipBtn];
            _onsetSkipBtn.frame = home == _vfRow ? CGRectMake(_vfRow.bounds.size.width - 100, 0, 100, 46)
                                                 : CGRectMake(_onsetBand.bounds.size.width - 96 - 5, 4, 96, _onsetBand.bounds.size.height - 8);
        }
    }
    if (_vfRow.hidden) return;
    CGRect rf = _vfRow.frame; rf.origin.y = _onsetBand ? _onsetBand.frame.origin.y : rf.origin.y;
    if (!CGRectEqualToRect(rf, _vfRow.frame)) _vfRow.frame = rf;
    NSString *selV = nil; NSNumber *shown = nil;
    _vfInfo1.hidden = _vfInfo3.hidden = !vfNow;
    if (vfNow) {
        double v = mv.doubleValue; shown = mv;
        selV = [st[@"vf_amplitude_mode"] isEqual:@"instructor"] ? (fabs(v - 1.0) < 0.005 ? @"coarse" : (fabs(v - 0.15) < 0.005 ? @"fine" : nil)) : @"auto";
        _vfInfo1.text = VCF(@"FV %@ mV", MvText(v));
        _vfInfo3.text = VfClassName(st[@"vf_amplitude_class"]);
    } else {
        selV = CtlStr(_vfPick) ?: @"auto"; shown = CtlNum(_vfPick);      // senza scelta all'arrivo: grossolana, poi automatica
    }
    BOOL low = shown && shown.doubleValue < 0.1;
    if (vfComing && !vfNow) {
        _vfInfo2.textColor = CTL_RED; _vfInfo2.font = [UIFont boldSystemFontOfSize:CtlFS(12)];
        NSString *ph = CtlStr(o[@"phase_label"]) ?: CtlStr(o[@"text"]);
        _vfInfo2.text = VCF(@"FV in arrivo tra %ld s%@%@", (long)ceil([o[@"remaining_s"] doubleValue]), ph.length ? @" · ora: " : @"", ph.length ? [ph lowercaseString] : @"");
        if (low) _vfInfo2.text = @"All'arrivo sotto 0,1 mV: il DAE non consiglierà la scarica";
    } else if (low) { _vfInfo2.text = @"Attenzione: sotto 0,1 mV il DAE non consiglierà la scarica"; _vfInfo2.textColor = CTL_RED; _vfInfo2.font = [UIFont boldSystemFontOfSize:CtlFS(12)]; }
    else {
        _vfInfo2.textColor = CTL_INK2; _vfInfo2.font = [UIFont systemFontOfSize:CtlFS(12)];
        _vfInfo2.text = [st[@"vf_amplitude_mode"] isEqual:@"instructor"] ? @"Ampiezza impostata da te, fino al cambio di ritmo" : @"Ampiezza automatica: si affina senza RCP";
    }
    NSDictionary *names = @{@"coarse": @"Grossolana", @"fine": @"Fine", @"auto": @"Automatica"};
    for (NSString *k in _vfBtns) {
        CtlButton *b = _vfBtns[k]; BOOL on = [k isEqualToString:selV];
        [b setStyle:on ? CtlButtonChosen : CtlButtonQuiet color:on ? CTL_TINT : nil];
        if (!on && !CtlLight) { b.layer.borderWidth = 1.5; b.layer.borderColor = CTL_HAIR(0.22).CGColor; }
        NSString *tt = [(on ? @"● " : @"") stringByAppendingString:names[k]];
        if (![[b titleForState:UIControlStateNormal] isEqualToString:tt]) [b setTitle:tt forState:UIControlStateNormal];
    }
}
// «Subito ora»: lo stesso comando di ritmo rimandato di colpo
- (void)onsetSkip:(CtlButton *)b {
    NSDictionary *o = CtlDict(_m.state[@"rhythm_onset"]); NSString *to = CtlStr(o[@"to"]); if (!to) return;
    double now = CACurrentMediaTime(); if (now - _onsetSkipAt < 0.9) return;
    _onsetSkipAt = now;
    NSString *name = @"set_rhythm"; id value = to; NSDictionary *extra = @{@"onset": @"immediate"};
    if ([_lastRhy[0] isEqual:@"transition"] && [CtlDict(_lastRhy[1])[@"rhythm"] isEqual:to]) {
        NSMutableDictionary *v = [CtlDict(_lastRhy[1]) mutableCopy]; v[@"onset"] = @"immediate";
        name = @"transition"; value = v; extra = nil;
    }
    id pick = [to isEqualToString:@"vf"] ? _vfPick : nil;
    CtlModel *m = _m;
    [self send:b name:name value:value critical:YES ok:VCF(@"Eseguito dal monitor: %@ subito (preludio saltato)", CtlRhythmName(to)) extra:extra then:^(BOOL ok) {
        if (ok && pick) [m command:@"set_vf_amplitude" value:pick];      // saltare il preludio cancella la scelta in attesa: si rimanda
    }];
}
- (void)vfSet:(CtlButton *)b value:(id)v {
    double now = CACurrentMediaTime(); if (now - _vfTapAt < 0.5) return;
    _vfTapAt = now;
    NSDictionary *st = _m.state;
    BOOL coming = ![st[@"rhythm"] isEqual:@"vf"] && [CtlDict(st[@"rhythm_onset"])[@"to"] isEqual:@"vf"];
    NSString *nm = @{@"coarse": @"grossolana", @"fine": @"fine", @"auto": @"automatica"}[CtlStr(v) ?: @""] ?: (CtlNum(v) ? [MvText([v doubleValue]) stringByAppendingString:@" mV"] : @"");
    CtlViewController *me = self;
    [self send:b name:@"set_vf_amplitude" value:v critical:NO ok:VCF(@"Eseguito dal monitor: ampiezza FV %@%@", nm, coming ? @" (all'arrivo della FV)" : @"") extra:nil then:^(BOOL ok) {
        if (ok && coming) { me->_vfPick = v; [me refresh]; }
    }];
}

#pragma mark - Morfologia ECG

// com'è la morfologia dopo «Applica» (in «Subito» è quella di adesso)
- (id)effMorph { return CtlEcgMerge(CtlEcgOf(_m.state), _pendingMorph); }
// pannello «Morfologia ECG»: «‹ Ritmi», com'è adesso + «ECG normale», poi i gruppi in una vista che scorre
- (void)buildEcg {
    for (UIView *x in [_edBody.subviews copy]) [x removeFromSuperview];
    [_rows removeAllObjects]; [_rhythmBtn removeAllObjects]; _nibpInfo = nil;
    _edTitle.text = @"Morfologia ECG";
    _edSub.text = @"La morfologia dell'ECG è separata dal ritmo: resta quando il ritmo cambia e si vede sul tracciato (II) e sulla carta a 12 derivazioni. Con «Subito» parte subito, senza transizione; in «Prepara» aspetta «Applica» e parte insieme agli altri cambi. Nei blocchi AV la FC impostata è quella dei ventricoli: gli atri vanno per conto loro. Le combinazioni che il monitor non accetta sono spente, con il motivo sotto.";
    CtlScrollView *sc = [[CtlScrollView alloc] initWithFrame:_edBody.bounds]; sc.indicatorStyle = CTL_SCROLL_IND; [_edBody addSubview:sc];
    CGFloat W = _edBody.bounds.size.width - 6;
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 10)]; [sc addSubview:v];
    CtlViewController *me = self; CtlModel *m = _m;
    CGFloat y = 0;
    CtlButton *back = [CtlButton buttonWithTitle:@"‹ Ritmi" style:CtlButtonQuiet color:nil frame:CGRectMake(0, y, 92, 52) target:nil action:NULL];
    back.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(15)]; back.maxLines = 1; back.accessibilityIdentifier = @"ecg.back"; back.onTap = ^{ me->_sel = @"hr"; [me refresh]; };
    [v addSubview:back];
    UILabel *nl = CtlLabel(CGRectMake(102, y, W - 102 - 136, 52), @"", 13, YES, CTL_INK); nl.numberOfLines = 3; nl.adjustsFontSizeToFitWidth = YES; nl.minimumScaleFactor = 0.7;
    nl.accessibilityIdentifier = @"ecg.now"; [v addSubview:nl]; _ecgNowL = nl;
    CtlButton *nb = [CtlButton buttonWithTitle:@"ECG normale" style:CtlButtonQuiet color:nil frame:CGRectMake(W - 128, y, 128, 52) target:nil action:NULL];
    nb.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(14)]; nb.maxLines = 1; nb.accessibilityIdentifier = @"ecg.normal";
    __weak CtlButton *wnb = nb;
    nb.onTap = ^{ if (((CtlMorph *)[me effMorph]).isNormal) [me flashInfo:@"L'ECG è già normale (il ritmo non cambia)" sec:4]; else [me morphPick:@"normal" key:@"normal" button:wnb]; };
    [v addSubview:nb]; _ecgNormBtn = nb;
    y += 64;
    CtlEcgPanel *pn = [[CtlEcgPanel alloc] initWithView:v width:W now:^CtlMorph * { return CtlEcgOf(m.state); } eff:^CtlMorph * { return [me effMorph]; }
                                                   pick:^(id part, NSString *key, CtlButton *b) { [me morphPick:part key:key button:b]; } showInterp:YES onInterp:^(BOOL on) {
        [m command:@"set_ecg_morphology" value:@{@"interpretation": @((BOOL)on)} done:^(BOOL ok, NSString *e) {
            if (ok) [me flash:[@"Eseguito dal monitor: interpretazione automatica sul 12D " stringByAppendingString:on ? @"attiva" : @"spenta"]]; [me refresh];
        }];
    }];
    y = [pn build:y];
    _ecgPanel = pn;
    v.frame = CGRectMake(0, 0, W, y + 8); sc.contentSize = CGSizeMake(sc.bounds.size.width, y + 8);
}
// una scelta: con «Subito» set_ecg_morphology (campi parziali), con «Prepara» nel pacchetto di «Applica»
- (void)morphPick:(id)part key:(NSString *)key button:(CtlButton *)b {
    double now = CACurrentMediaTime(); if (now - _ecgTapAt[key].doubleValue < 0.8) return;
    _ecgTapAt[key] = @(now);
    if (_prepare) {
        id p;
        if ([part isEqual:@"normal"]) p = @"normal";
        else {
            NSMutableDictionary *base = [_pendingMorph isEqual:@"normal"] ? [@{@"st": @"none", @"st_mm": [NSNull null], @"bbb": @"none", @"av_block": @"none", @"extra": @[]} mutableCopy]
                                                                         : [CtlDict(_pendingMorph) ?: @{} mutableCopy];
            [base addEntriesFromDictionary:CtlDict(part) ?: @{}];
            p = base;
        }
        _pendingMorph = p;
        if ([CtlEcgPayload([self effMorph]) isEqual:CtlEcgPayload(CtlEcgOf(_m.state))]) _pendingMorph = nil;      // uguale a com'è adesso: niente in attesa
        [self refresh]; return;
    }
    if (!_observing) [b fbSending];
    CtlViewController *me = self;
    [_m command:@"set_ecg_morphology" value:part done:^(BOOL ok, NSString *e) {
        if (ok) { [b fbDone:YES]; [me flash:[@"Eseguito dal monitor: ECG " stringByAppendingString:VCDesc(CtlDict(me->_m.state[@"ecg_morphology"])[@"label"] ?: @"")]]; }
        else if (e) { [b fbDone:NO]; [me flash:[@"Morfologia non applicata: " stringByAppendingString:CtlEcgErrIt(e)]]; }
        else [b fbClear];
        [me refresh];
    }];
}
- (void)refreshEcg:(NSDictionary *)st {
    if (_ecgNavBtn) {
        CtlMorph *em = CtlEcgOf(st);
        NSString *t = VCF(@"Morfologia ECG: %@  ·  Modifica ›", em.isNormal && !_pendingMorph ? @"normale" : (_pendingMorph ? [@"→ " stringByAppendingString:CtlEcgShort([self effMorph], YES)] : CtlEcgShort(em, YES)));
        if (![[_ecgNavBtn titleForState:UIControlStateNormal] isEqualToString:t]) [_ecgNavBtn setTitle:t forState:UIControlStateNormal];
        if (_pendingMorph) [_ecgNavBtn setTag:@"IN ATTESA" fill:CTL_YELLOW icon:nil]; else [_ecgNavBtn setTag:nil fill:nil icon:nil];
    }
    [_ecgPanel refresh:_observing];
    if (_ecgNowL) {
        NSString *lab = VCDesc(CtlDict(st[@"ecg_morphology"])[@"label"] ?: @"normale");
        NSString *t = [@"Adesso: " stringByAppendingString:lab];
        if (_pendingMorph) t = [t stringByAppendingFormat:@"\nIN ATTESA → %@", [_pendingMorph isEqual:@"normal"] ? @"normale" : CtlEcgShort([self effMorph], YES)];
        if (![_ecgNowL.text isEqualToString:t]) _ecgNowL.text = t;
        _ecgNowL.textColor = _pendingMorph ? CTL_YELLOW : CTL_INK;
    }
    if (_observing) [_ecgNormBtn setTag:nil fill:CTL_AMBER icon:@"lock"]; else [_ecgNormBtn setTag:nil fill:nil icon:nil];
}

#pragma mark - Ritmi e parametri

- (void)rhythmTapped:(CtlButton *)b {
    NSString *r = [b.accessibilityIdentifier substringFromIndex:7];
    NSString *cur = CtlStr(_m.state[@"rhythm"]);
    // il ritmo già in arrivo non riparte da capo; doppio tocco sullo stesso ritmo = uno (0,8 s)
    NSDictionary *ro = CtlDict(_m.state[@"rhythm_onset"]);
    if ([ro[@"to"] isEqual:r]) { [self flashInfo:VCF(@"%@ è già in arrivo (%ld s): «Subito ora» la fa partire adesso", CtlRhythmName(r), (long)ceil([ro[@"remaining_s"] doubleValue])) sec:4]; return; }
    double tNow = CACurrentMediaTime();
    if (tNow - _rhyTapAt[r].doubleValue < 0.8) return;
    _rhyTapAt[r] = @(tNow);
    // in «Prepara» il ritmo aspetta «Applica», TRANNE i ritmi di arresto e l'uscita da un arresto (ROSC): partono sempre subito
    if (_prepare && !VCIsArrest(r) && !VCIsArrest(cur)) { _pendingRhythm = [r isEqualToString:cur] ? nil : r; [self refresh]; return; }
    _pendingRhythm = nil;
    NSString *name = CtlRhythmName(r), *om = [self onsetMode], *how = _onsetImmediate ? @" (di colpo)" : @"";
    if (VCIsArrest(r) || VCIsArrest(cur)) {
        NSDictionary *ex = @{@"onset": om};
        _lastRhy = @[@"set_rhythm", r, ex];
        // 05/12: con l'insorgenza realistica il ritmo non c'è ancora: il ✓ dice «ricevuto, in arrivo» (prima «Eseguito», poco chiaro)
        NSString *okT = _onsetImmediate ? VCF(@"Eseguito dal monitor: ritmo %@%@", name, how) : VCF(@"Ricevuto dal monitor: %@ in arrivo, insorgenza realistica", name);
        [self send:b name:@"set_rhythm" value:r critical:YES ok:okT extra:ex then:nil];
    } else {
        NSDictionary *v = @{@"rhythm": r, @"duration_s": @(kSubitoSec), @"onset": om};
        _lastRhy = @[@"transition", v];
        [self send:b name:@"transition" value:v critical:YES ok:_onsetImmediate ? VCF(@"Eseguito dal monitor: ritmo %@%@ (FC in %ld s)", name, how, (long)kSubitoSec)
                                                                                          : VCF(@"Ricevuto dal monitor: %@ in arrivo, insorgenza realistica", name) extra:nil then:nil];
    }
    [self refresh];
}
// manda un comando partito da un tasto: «…» sul tasto, poi ✓ (con il messaggio verde, se c'è) o ✕
- (void)send:(CtlButton *)b name:(NSString *)name value:(id)value critical:(BOOL)critical ok:(NSString *)okText extra:(NSDictionary *)extra then:(void (^)(BOOL))then {
    CtlViewController *me = self;
    if (!_observing) [b fbSending];
    [_m command:name value:value extra:extra done:^(BOOL ok, NSString *e) {
        if (ok) { [b fbDone:YES]; if (okText) [me flash:okText]; }
        else if (e) [b fbDone:NO]; else [b fbClear];
        if (then) then(ok);
    }];
}
- (void)param:(NSString *)k changed:(double)v final:(BOOL)final {
    if (!final) return;
    NSString *now = VCPDef(k)[@"now"];
    if (now.length) {
        // temperatura e refill: anche loro nel pacchetto di «Prepara»; il monitor non ha una rampa per questi due
        if (_prepare) { double f = pow(10, [VCPDef(k)[@"dec"] integerValue]); _pending[k] = @(round(v * f) / f); [self refresh]; }
        else [_m command:now value:@(v)];
        return;
    }
    NSInteger iv = lround(v);
    if ([k isEqualToString:@"systolic_mmhg"] || [k isEqualToString:@"diastolic_mmhg"]) {      // la diastolica resta sotto la sistolica
        NSInteger s = [k hasPrefix:@"sys"] ? iv : [[self targetFor:@"systolic_mmhg"] integerValue];
        NSInteger d = [k hasPrefix:@"dia"] ? iv : [[self targetFor:@"diastolic_mmhg"] integerValue];
        if (d >= s) { if ([k hasPrefix:@"sys"]) d = MAX(20, s - 10); else s = d + 10; }
        [self setBP:s dia:d]; return;
    }
    if (!_prepare) [_m command:@"transition" value:@{@"params": @{k: @(iv)}, @"duration_s": @(kSubitoSec)}];
    else _pending[k] = @(iv);
    [self refresh];
}
- (void)setBP:(NSInteger)s dia:(NSInteger)d {
    if (!_prepare) [_m command:@"transition" value:@{@"params": @{@"systolic_mmhg": @(s), @"diastolic_mmhg": @(d)}, @"duration_s": @(kSubitoSec)}];
    else { _pending[@"systolic_mmhg"] = @(s); _pending[@"diastolic_mmhg"] = @(d); }
    [self refresh];
}
- (void)measureNibp:(CtlButton *)b {
    CtlViewController *me = self;
    if (!_observing) [b fbSending];
    [_m startNibp:^(BOOL ok, NSString *e) { if (ok) { [b fbDone:YES]; [me flash:@"Eseguito dal monitor: misura NIBP partita"]; } else if (e) [b fbDone:NO]; else [b fbClear]; }];
}

#pragma mark - Dispositivo del partecipante

// conferma leggera: il primo tocco arma il tasto per 3 s («Tocca di nuovo per accendere»), il secondo accende
- (void)powerTapped {
    if ([[self monitorOn] isEqual:@YES]) return;
    CtlViewController *me = self;
    if (CACurrentMediaTime() < _powerArmed) { _powerArmed = 0; [self powerOn:nil]; [self refresh]; return; }
    _powerArmed = CACurrentMediaTime() + 3; [self refresh];
    [self afterDelay:3.1 run:^{ [me refresh]; }];
}
// stessa cosa del tasto di accensione del layout attivo, come se l'avesse premuto il partecipante (parte in monitoraggio)
- (void)powerOn:(void (^)(void))then {
    CtlViewController *me = self;
    [_m command:@"set_device_power" value:@YES done:^(BOOL ok, NSString *e) { if (ok) [me flash:@"Dispositivo del partecipante acceso dall'istruttore"]; if (then) then(); }];
}
- (void)stylePower:(CtlButton *)b {
    if (!b) return;
    NSNumber *on = [self monitorOn]; BOOL isOn = [on isEqual:@YES], armed = CACurrentMediaTime() < _powerArmed;
    // acceso = STATO, non un tasto spento: fondo verde tenue, «● ACCESO» in verde (prima: grigio su grigio, sembrava disabilitato)
    NSString *t = isOn ? ([_m.state[@"monitor_on_by"] isEqual:@"istruttore"] ? @"● ACCESO dall'istruttore" : @"● ACCESO")
                       : (armed ? @"Tocca di nuovo per accendere" : @"Accendi il dispositivo");
    if (![[b titleForState:UIControlStateNormal] isEqualToString:t]) [b setTitle:t forState:UIControlStateNormal];
    [b setStyle:armed && !isOn ? CtlButtonFilled : CtlButtonTinted color:armed ? CTL_ORANGE : CTL_GREEN];
    [b setTitleColor:CTL_GREEN forState:UIControlStateDisabled];
    [b setIcon:isOn ? nil : @"power" above:NO];
    if (b.enabled != !isOn) b.enabled = !isOn;
}
// tasti rapidi DAE / Manuale / Pacer / Monitoraggio (defib_mode). A dispositivo spento prima lo si accende.
- (void)setDefibMode:(NSString *)md {
    NSDictionary *names = @{@"off": @"monitoraggio (terapia elettrica non attiva)", @"aed": @"DAE", @"manual": @"manuale", @"pacer": @"pacer"};
    CtlViewController *me = self; CtlModel *m = _m;
    void (^send)(void) = ^{ [m command:@"defib_mode" value:md done:^(BOOL ok, NSString *e) { if (ok) [me flash:[@"Terapia elettrica: " stringByAppendingString:names[md] ?: md]]; }]; };
    if (![md isEqualToString:@"off"] && [[self monitorOn] isEqual:@NO]) [self powerOn:send]; else send();
}
@end

// il «proxy» degli interruttori: un CtlButton nascosto che riceve il cambio e chiama onTap
@implementation CtlButton (VCProxy)
- (void)sendTap { if (self.onTap) self.onTap(); }
@end
