// similFranz Controller — PDF di una simulazione salvata («verbale di simulazione»): A4, margini 2 cm, disegnato in vettoriale
// con UIGraphicsBeginPDFContextToFile (testo vero, selezionabile; nessuna cattura delle viste dell'app). Portato da CtlStoriaPdf.kt.
// Sfondo bianco, inchiostro scuro, colori solo come accenti. Due passate: la prima conta le pagine («Pagina N di M»).
// Si chiama da una coda in secondo piano (il disegno di testo UIKit in un contesto PDF è ammesso fuori dal main thread).
#import "CtlStoriaPdf.h"
#import "CtlTrend.h"
#import "CtlDebriefView.h"
#import <UIKit/UIKit.h>

#define PW 595.0
#define PH 842.0
#define MG 56.7
#define TOPY MG
#define BOTTOMY (PH - MG)
#define CW (PW - 2 * MG)

static UIColor *Hex(unsigned v) { return [UIColor colorWithRed:((v >> 16) & 255) / 255.0 green:((v >> 8) & 255) / 255.0 blue:(v & 255) / 255.0 alpha:1]; }
#define INK Hex(0x1E2328)
#define INK2 Hex(0x5B6570)
#define INK3 Hex(0x8A939D)
#define LINEC Hex(0xD6DBE1)
#define HEADC Hex(0xEEF2F6)
#define ZEBRA Hex(0xF7F9FB)
#define BOXC Hex(0xF4F6F9)
#define ACCENT Hex(0x1F6FB2)
#define ACCENT2 Hex(0x0FA3A3)
#define PGREEN Hex(0x2E7D32)
#define PAMBER Hex(0xE0A100)
#define PRED Hex(0xC62828)

typedef NS_ENUM(NSInteger, PFace) { PReg, PBold, PItal };
static UIFont *Font(CGFloat s, PFace f) { return f == PBold ? [UIFont boldSystemFontOfSize:s] : (f == PItal ? [UIFont italicSystemFontOfSize:s] : [UIFont systemFontOfSize:s]); }
static NSDictionary *Att(CGFloat size, UIColor *c, PFace f, NSTextAlignment al) {
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new]; ps.alignment = al; ps.lineHeightMultiple = 1.12; ps.lineBreakMode = NSLineBreakByWordWrapping;
    return @{NSFontAttributeName: Font(size, f), NSForegroundColorAttributeName: c, NSParagraphStyleAttributeName: ps};
}
static CGFloat TextH(NSString *t, NSDictionary *a, CGFloat w) {
    return ceil([t boundingRectWithSize:CGSizeMake(MAX(1, w), 10000) options:NSStringDrawingUsesLineFragmentOrigin attributes:a context:nil].size.height);
}
static void Draw(NSString *t, NSDictionary *a, CGFloat x, CGFloat y, CGFloat w) {
    [t drawWithRect:CGRectMake(x, y, MAX(1, w), 10000) options:NSStringDrawingUsesLineFragmentOrigin attributes:a context:nil];
}
static void DrawAt(NSString *t, CGFloat size, UIColor *c, PFace f, CGFloat x, CGFloat baseline) {
    UIFont *ft = Font(size, f);
    [t drawAtPoint:CGPointMake(x, baseline - ft.ascender) withAttributes:@{NSFontAttributeName: ft, NSForegroundColorAttributeName: c}];
}
static CGFloat Measure(NSString *t, CGFloat size, PFace f) { return [t sizeWithAttributes:@{NSFontAttributeName: Font(size, f)}].width; }
static void Fill(UIColor *c, CGRect r) { [c setFill]; UIRectFill(r); }

static id NN(id v) { return v == [NSNull null] ? nil : v; }
static NSInteger Num(id v) { v = NN(v); return ([v isKindOfClass:[NSNumber class]] || [v isKindOfClass:[NSString class]]) ? [v integerValue] : 0; }
static NSString *Obj(id v) {
    v = NN(v); if (!v) return @"";
    if ([v isKindOfClass:[NSNumber class]]) { double d = [v doubleValue]; return d == floor(d) ? [NSString stringWithFormat:@"%lld", (long long)d] : [v description]; }
    return [v description];
}
static NSString *Str(id v) { v = NN(v); NSString *s = [v isKindOfClass:[NSString class]] ? v : nil; return [[s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length] ? s : nil; }
static NSDictionary *Dict(id v) { return [v isKindOfClass:[NSDictionary class]] ? v : nil; }
static NSArray *Arr(id v) { return [v isKindOfClass:[NSArray class]] ? v : @[]; }
static NSString *MMSS(NSInteger s) { return [NSString stringWithFormat:@"%02ld:%02ld", (long)(s / 60), (long)(s % 60)]; }
static NSString *Span(id v) { v = NN(v); if (![v isKindOfClass:[NSNumber class]]) return @"—"; NSInteger s = [v integerValue]; return s < 60 ? [NSString stringWithFormat:@"%ld s", (long)s] : [NSString stringWithFormat:@"%ld min %02ld s", (long)s / 60, (long)s % 60]; }
static NSString *Wall(id v) {
    v = NN(v); if (![v isKindOfClass:[NSNumber class]] || [v doubleValue] <= 0) return @"—";
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"HH:mm:ss"; return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:[v doubleValue]]];
}
static UIColor *KindColor(NSString *k) {
    NSDictionary *m = @{@"phase": ACCENT, @"patient": INK2, @"monitor": ACCENT2, @"electric": Hex(0xD35400), @"timer": INK3, @"action": PGREEN,
                        @"drug": Hex(0x6A1B9A), @"plus": PGREEN, @"minus": PRED, @"note": Hex(0xB28704), @"alarm": PRED};
    return m[k ?: @""] ?: INK2;
}
static UIColor *PauseColor(double s) { return s <= 5 ? PGREEN : (s <= 10 ? PAMBER : PRED); }
static UIColor *CcfColor(double p) { return p >= 60 ? PGREEN : PRED; }  // IRC/ERC 2025: almeno 60 %, da massimizzare
static BOOL IsFault(NSDictionary *d) {
    NSString *t = [(Str(d[@"text"]) ?: @"") lowercaseString];
    return [t hasPrefix:@"malfunzionamento simulato"] || [t containsString:@"(malfunzionamento simulato)"] || [t containsString:@"batteria esaurita"];
}

// colonna e cella di tabella
@interface PCol : NSObject
@property (nonatomic, copy) NSString *title; @property (nonatomic) CGFloat frac; @property (nonatomic) NSTextAlignment align;
@end
@implementation PCol @end
static PCol *Col(NSString *t, CGFloat f) { PCol *c = [PCol new]; c.title = t; c.frac = f; c.align = NSTextAlignmentLeft; return c; }
@interface PCell : NSObject
@property (nonatomic, copy) NSString *text; @property (nonatomic) BOOL bold, small, italic; @property (nonatomic, strong) UIColor *color, *dot;
@property (nonatomic, copy) NSString *mark;      // 05/12: segno di stato dei tempi critici (forma, vedi CtlCritMarkDraw) al posto del pallino
@end
@implementation PCell @end
static PCell *Cell(NSString *t, BOOL bold, UIColor *color, UIColor *dot, BOOL small) {
    PCell *c = [PCell new]; c.text = t ?: @""; c.bold = bold; c.color = color ?: INK; c.dot = dot; c.small = small; return c;
}

@interface PDoc : NSObject
@property (nonatomic) NSInteger total, n; @property (nonatomic) CGFloat y;
@property (nonatomic, copy) NSString *title, *gen;
@end
@implementation PDoc
- (void)newPage {
    UIGraphicsBeginPDFPageWithInfo(CGRectMake(0, 0, PW, PH), nil);
    _n++;
    // intestazione discreta: marchio a sinistra, titolo a destra, sottile riga di colore
    DrawAt(@"similFranz", 7.5, ACCENT, PBold, MG, 36);
    DrawAt(@"  ·  Storia Sim", 7.5, INK2, PReg, MG + Measure(@"similFranz", 7.5, PBold), 36);
    NSString *t = _title;
    while (t.length > 4 && Measure(t, 7.5, PReg) > CW * 0.42) t = [[[t substringToIndex:t.length - 2] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] stringByAppendingString:@"…"];
    DrawAt(t, 7.5, INK2, PReg, PW - MG - Measure(t, 7.5, PReg), 36);
    Fill(ACCENT, CGRectMake(MG, 42, PW - 2 * MG, 0.8)); Fill(ACCENT2, CGRectMake(MG, 42, 46, 0.8));
    // piè di pagina: data di generazione, «Pagina N di M»
    Fill(LINEC, CGRectMake(MG, PH - 42, PW - 2 * MG, 0.4));
    DrawAt(_gen, 7, INK3, PReg, MG, PH - 30);
    NSString *pn = _total > 0 ? [NSString stringWithFormat:@"Pagina %ld di %ld", (long)_n, (long)_total] : [NSString stringWithFormat:@"Pagina %ld", (long)_n];
    DrawAt(pn, 7, INK3, PReg, PW - MG - Measure(pn, 7, PReg), PH - 30);
    _y = TOPY;
}
- (BOOL)ensure:(CGFloat)h { if (_y + h > BOTTOMY) { [self newPage]; return YES; } return NO; }
- (void)heading:(NSString *)t sub:(NSString *)sub {
    [self ensure:100];      // titolo + intestazione della tabella + almeno una riga: mai un titolo solo in fondo alla pagina
    _y += _y <= TOPY + 1 ? 4 : 18;
    Fill(ACCENT, CGRectMake(MG, _y + 1, 3, 13));
    DrawAt(t, 12.5, INK, PBold, MG + 10, _y + 12.5);
    if (sub) DrawAt(sub, 8, INK2, PReg, PW - MG - Measure(sub, 8, PReg), _y + 12.5);
    _y += 20;
}
- (void)para:(NSString *)t size:(CGFloat)size color:(UIColor *)c face:(PFace)f x:(CGFloat)x w:(CGFloat)w {
    NSDictionary *a = Att(size, c, f, NSTextAlignmentLeft);
    CGFloat h = TextH(t, a, w); [self ensure:h]; Draw(t, a, x, _y, w); _y += h + 4;
}
- (void)para:(NSString *)t size:(CGFloat)size color:(UIColor *)c face:(PFace)f { [self para:t size:size color:c face:f x:MG w:CW]; }
- (void)tableHeader:(NSArray<PCol *> *)cols {
    CGFloat padX = 5, h = 0;
    for (PCol *c in cols) h = MAX(h, TextH([c.title uppercaseString], Att(7, INK2, PBold, c.align), c.frac * CW - 2 * padX));
    h += 10;
    Fill(HEADC, CGRectMake(MG, _y, CW, h));
    CGFloat x = MG;
    for (PCol *c in cols) { Draw([c.title uppercaseString], Att(7, INK2, PBold, c.align), x + padX, _y + 5, c.frac * CW - 2 * padX); x += c.frac * CW; }
    _y += h;
}
- (void)table:(NSArray<PCol *> *)cols rows:(NSArray<NSArray<PCell *> *> *)rows zebra:(BOOL)zebra {
    CGFloat padX = 5, padY = 4;
    [self ensure:60]; [self tableHeader:cols];
    NSInteger i = 0;
    for (NSArray<PCell *> *r in rows) {
        CGFloat h = 0; NSMutableArray *atts = [NSMutableArray array];
        for (NSUInteger j = 0; j < r.count && j < cols.count; j++) {
            PCell *c = r[j];
            NSDictionary *a = Att(c.small ? 7.3 : 8.6, c.color, c.bold ? PBold : (c.italic ? PItal : PReg), cols[j].align);
            [atts addObject:a];
            h = MAX(h, TextH(c.text, a, cols[j].frac * CW - 2 * padX - (c.mark ? 13 : (c.dot ? 9 : 0))));
        }
        h += 2 * padY;
        if (_y + h > BOTTOMY) { [self newPage]; [self tableHeader:cols]; }
        if (zebra && i % 2 == 1) Fill(ZEBRA, CGRectMake(MG, _y, CW, h));
        CGFloat x = MG;
        for (NSUInteger j = 0; j < atts.count; j++) {
            PCell *c = r[j]; CGFloat tx = x + padX;
            if (c.mark) { CtlCritMarkDraw(c.mark, CGRectMake(tx, _y + padY + 0.6, 9, 9), YES); tx += 13; }
            else if (c.dot) { [c.dot setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(tx + 0.2, _y + padY + 2.4, 5.6, 5.6)] fill]; tx += 9; }
            Draw(c.text, atts[j], tx, _y + padY, cols[j].frac * CW - 2 * padX - (c.mark ? 13 : (c.dot ? 9 : 0)));
            x += cols[j].frac * CW;
        }
        Fill(LINEC, CGRectMake(MG, _y + h - 0.4, CW, 0.4));
        _y += h; i++;
    }
    _y += 6;
}
@end

static NSArray<NSArray<PCell *> *> *KVRows(NSArray *pairs) {      // [@[voce, valore, colore?], …]
    NSMutableArray *o = [NSMutableArray array];
    for (NSArray *p in pairs) [o addObject:@[Cell(p[0], YES, nil, nil, NO), Cell(p[1], NO, p.count > 2 ? p[2] : nil, nil, NO)]];
    return o;
}

static void Render(PDoc *d, NSDictionary *rec) {
    [d newPage];
    NSString *title = Str(rec[@"title"]) ?: @"Simulazione";
    // --- titolo ---
    NSDictionary *ta = Att(21, INK, PBold, NSTextAlignmentLeft);
    CGFloat th = TextH(title, ta, CW); Draw(title, ta, MG, d.y, CW); d.y += th + 4;
    DrawAt(@"Verbale di simulazione sanitaria · SIMULAZIONE, NON PER USO CLINICO", 9.5, INK2, PReg, MG, d.y + 9); d.y += 22;

    // --- blocco dati: 3 colonne × 2 righe ---
    NSDictionary *end = Dict(rec[@"end"]);
    NSArray *cells = @[@[@"Data e ora", Str(rec[@"date_text"]) ?: @"—"], @[@"Durata", MMSS(Num(rec[@"duration_s"]))],
        @[@"Fine scenario", end ? [NSString stringWithFormat:@"%@ · %@", MMSS(Num(end[@"t"])), Wall(end[@"w"])] : @"—"],
        @[@"Monitor", Str(rec[@"monitor"]) ?: @"—"], @[@"Layout", Str(rec[@"layout_name"]) ?: Str(rec[@"layout"]) ?: @"—"], @[@"Salvato da", Str(rec[@"saved_by"]) ?: @"—"]];
    CGFloat bw = CW / 3; NSDictionary *va = Att(10, INK, PBold, NSTextAlignmentLeft);
    CGFloat rowsH[2];
    for (int r = 0; r < 2; r++) { CGFloat mx = 0; for (int k = 0; k < 3; k++) mx = MAX(mx, TextH(cells[r * 3 + k][1], va, bw - 20)); rowsH[r] = 10 + 10 + mx + 9; }
    CGFloat bh = rowsH[0] + rowsH[1];
    [BOXC setFill]; [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(MG, d.y, CW, bh) cornerRadius:4] fill];
    Fill(LINEC, CGRectMake(MG + 10, d.y + rowsH[0] - 0.25, CW - 20, 0.5));
    CGFloat yy = d.y;
    for (int r = 0; r < 2; r++) {
        for (int k = 0; k < 3; k++) {
            NSArray *c = cells[r * 3 + k]; CGFloat x = MG + k * bw + 10;
            DrawAt([c[0] uppercaseString], 6.8, INK2, PBold, x, yy + 16);
            Draw(c[1], va, x, yy + 21, bw - 20);
        }
        yy += rowsH[r];
    }
    d.y += bh + 4;

    // --- squadra ---
    NSArray *team = Arr(rec[@"team"]);
    [d heading:@"Squadra ed esito" sub:team.count ? (team.count == 1 ? @"1 partecipante" : [NSString stringWithFormat:@"%lu partecipanti", (unsigned long)team.count]) : nil];
    if (!team.count) [d para:@"Nessun partecipante registrato." size:9 color:INK2 face:PItal];
    else {
        NSMutableArray *rows = [NSMutableArray array];
        for (NSDictionary *p0 in team) { NSDictionary *p = Dict(p0) ?: @{};
            [rows addObject:@[Cell(Str(p[@"name"]) ?: @"—", YES, nil, nil, NO), Cell(Str(p[@"role"]) ?: @"—", NO, INK2, nil, NO),
                              Cell(Str(p[@"achieved"]) ?: @"—", NO, nil, nil, NO), Cell(Str(p[@"reinforce"]) ?: @"—", NO, nil, nil, NO)]]; }
        [d table:@[Col(@"Nome", 0.19), Col(@"Ruolo", 0.17), Col(@"Obiettivi raggiunti", 0.32), Col(@"Da rinforzare", 0.32)] rows:rows zebra:YES];
    }

    // --- riepilogo ---
    NSDictionary *s = Dict(rec[@"summary"]) ?: @{};
    BOOL arrest = NN(s[@"arrest_at_s"]) != nil;
    NSArray *shocks = Arr(s[@"shocks"]), *drugs = Arr(s[@"drugs"]);
    NSString *fromA = arrest ? @" dall'arresto" : @"";
    NSString *(^sp)(NSString *) = ^NSString *(NSString *k) { return [NN(s[k]) isKindOfClass:[NSNumber class]] ? [Span(s[k]) stringByAppendingString:fromA] : @"—"; };
    NSMutableArray *sh = [NSMutableArray array]; for (NSDictionary *x in shocks) [sh addObject:[NSString stringWithFormat:@"%@ J a %@", Obj(Dict(x)[@"energy_j"]), MMSS(Num(Dict(x)[@"t"]))]];
    NSMutableArray *dr = [NSMutableArray array]; for (NSDictionary *x in drugs) [dr addObject:[NSString stringWithFormat:@"%@ %@", MMSS(Num(Dict(x)[@"t"])), Obj(Dict(x)[@"text"])]];
    [d heading:@"Riepilogo" sub:nil];
    [d table:@[Col(@"Voce", 0.34), Col(@"Valore", 0.66)] rows:KVRows(@[
        @[@"Durata dello scenario", [NSString stringWithFormat:@"%@ · %@ voci nel registro", MMSS(Num(NN(s[@"duration_s"]) ?: rec[@"duration_s"])), Obj(NN(s[@"entries"]) ?: @0)]],
        @[@"Arresto cardiaco", arrest ? [NSString stringWithFormat:@"al minuto %@ di scenario", MMSS(Num(s[@"arrest_at_s"]))] : @"non registrato", arrest ? PRED : INK2],
        @[@"Riconoscimento", sp(@"to_recognition_s")], @[@"Prime compressioni", sp(@"to_cpr_s")],
        @[@"Prima scarica", sp(@"to_first_shock_s")], @[@"ROSC", sp(@"to_rosc_s")],
        @[@"Scariche erogate", sh.count ? [NSString stringWithFormat:@"%lu  —  %@", (unsigned long)sh.count, [sh componentsJoinedByString:@"  ·  "]] : @"nessuna"],
        @[@"Farmaci", dr.count ? [NSString stringWithFormat:@"%lu  —  %@", (unsigned long)dr.count, [dr componentsJoinedByString:@"  ·  "]] : @"nessuno"],
        @[@"Segnati dall'istruttore", [NSString stringWithFormat:@"%@ punti di forza · %@ da discutere", Obj(NN(s[@"plus"]) ?: @0), Obj(NN(s[@"minus"]) ?: @0)]]]) zebra:YES];

    // --- metriche RCP ---
    NSDictionary *cpr = Dict(rec[@"cpr"]);
    NSArray *cs = Arr(cpr[@"shocks"]);
    NSNumber *ccf = [NN(cpr[@"ccf_percent"]) isKindOfClass:[NSNumber class]] ? cpr[@"ccf_percent"] : nil;
    [d heading:@"Metriche RCP" sub:nil];
    if (!cpr || (!ccf && !cs.count)) [d para:@"Nessuna metrica RCP registrata (nessun arresto cardiaco durante lo scenario)." size:9 color:INK2 face:PItal];
    else {
        [d ensure:20];
        if (ccf) { [CcfColor(ccf.doubleValue) setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(MG + 0.8, d.y + 2.8, 6.4, 6.4)] fill]; }
        NSString *t = !ccf ? @"Frazione di compressione: — (arresto troppo breve)"
            : [NSString stringWithFormat:@"Frazione di compressione %ld %%   ·   arresto %@   ·   compressioni %@", lround(ccf.doubleValue), Span(cpr[@"arrest_s"]), Span(cpr[@"cpr_s"])];
        [d para:t size:10 color:INK face:PBold x:MG + 12 w:CW - 12]; d.y += 2;
        if (cs.count) {
            NSMutableArray *rows = [NSMutableArray array]; NSInteger i = 0;
            for (NSDictionary *x0 in cs) { NSDictionary *x = Dict(x0) ?: @{};
                NSNumber *pre = [NN(x[@"pre_s"]) isKindOfClass:[NSNumber class]] ? x[@"pre_s"] : nil, *post = [NN(x[@"post_s"]) isKindOfClass:[NSNumber class]] ? x[@"post_s"] : nil;
                NSString *ritmo = [x[@"pulse"] isEqual:@YES] ? ([x[@"sync"] isEqual:@YES] ? @"con polso (SYNC)" : @"con polso (senza SYNC)") : @"senza polso";
                [rows addObject:@[Cell(Obj(NN(x[@"n"]) ?: @(i + 1)), YES, nil, nil, NO), Cell(MMSS(Num(x[@"t"])), NO, nil, nil, NO), Cell([NSString stringWithFormat:@"%@ J", Obj(x[@"energy_j"])], NO, nil, nil, NO),
                    Cell(pre ? [NSString stringWithFormat:@"%ld s", lround(pre.doubleValue)] : @"—", NO, nil, pre ? PauseColor(pre.doubleValue) : nil, NO),
                    Cell(post ? [NSString stringWithFormat:@"%ld s", lround(post.doubleValue)] : @"—", NO, nil, post ? PauseColor(post.doubleValue) : nil, NO),
                    Cell(ritmo, NO, INK2, nil, NO)]];
                i++; }
            [d table:@[Col(@"N.", 0.07), Col(@"Tempo", 0.11), Col(@"Energia", 0.12), Col(@"Pausa pre-scarica", 0.18), Col(@"Pausa post-scarica", 0.18), Col(@"Ritmo", 0.34)] rows:rows zebra:YES];
        }
        [d para:@"Indicatori secondo le linee guida ERC — pause: verde ≤ 5 s, giallo ≤ 10 s, rosso oltre; frazione di compressione: verde ≥ 60 % (da massimizzare), rosso sotto." size:7.3 color:INK3 face:PReg];
    }

    // --- 05/12: tempi critici IRC 2025 (summary.critical del monitor), una tabella per episodio d'arresto ---
    NSDictionary *crit = Dict(s[@"critical"]);
    NSArray *ceps = Arr(crit[@"episodes"]);
    if (ceps.count) {
        [d heading:@"Tempi critici (IRC 2025)" sub:ceps.count > 1 ? [NSString stringWithFormat:@"%lu episodi di arresto", (unsigned long)ceps.count] : nil];
        for (NSDictionary *ep0 in ceps) {
            NSDictionary *ep = Dict(ep0); if (!ep) continue;
            NSString *head = [NSString stringWithFormat:@"%@Arresto a %@ (%@) → %@", ceps.count > 1 ? [NSString stringWithFormat:@"Episodio %@ · ", Obj(ep[@"n"])] : @"", MMSS(Num(ep[@"arrest_at_s"])), Str(ep[@"rhythm"]) ?: @"?",
                              [ep[@"rosc"] isEqual:@YES] ? [@"ROSC a " stringByAppendingString:MMSS(Num(ep[@"end_at_s"]))] : [NSString stringWithFormat:@"nessun ROSC registrato (fino a %@)", MMSS(Num(ep[@"end_at_s"]))]];
            [d ensure:80]; [d para:head size:9.5 color:INK face:PBold];
            NSMutableArray *rows = [NSMutableArray array]; NSString *g = nil;
            for (NSDictionary *r0 in Arr(ep[@"rows"])) {
                NSDictionary *r = Dict(r0); if (!r) continue;
                if (![Str(r[@"g"]) isEqualToString:g]) { g = Str(r[@"g"]); [rows addObject:@[Cell([g ?: @"" uppercaseString], YES, ACCENT, nil, YES), Cell(@"", NO, nil, nil, YES), Cell(@"", NO, nil, nil, YES), Cell(@"", NO, nil, nil, YES)]]; }
                NSString *st = Str(r[@"status"]) ?: @"none";
                NSString *name = Str(r[@"name"]) ?: @"", *note = Str(r[@"note"]), *tg = Str(r[@"target"]) ?: @"—", *src = Str(r[@"src"]);
                PCell *mk = Cell(CtlCritStatusText(r), YES, CtlCritColor(st, YES), nil, NO); mk.mark = st;
                [rows addObject:@[Cell(note ? [NSString stringWithFormat:@"%@\n%@", name, note] : name, NO, nil, nil, NO), Cell(Str(r[@"value"]) ?: @"—", YES, nil, nil, NO),
                                  Cell(src ? [NSString stringWithFormat:@"%@\n%@", tg, src] : tg, NO, INK2, nil, NO), mk]];
            }
            NSArray *cols = @[Col(@"Tempo / misura", 0.38), Col(@"Misurato", 0.15), Col(@"Obiettivo IRC 2025", 0.27), Col(@"Stato", 0.20)];
            ((PCol *)cols[1]).align = NSTextAlignmentRight;
            [d table:cols rows:rows zebra:NO];
        }
        [d para:[NSString stringWithFormat:@"Fonte: %@. %@", Str(crit[@"source"]) ?: @"IRC 2025", Str(crit[@"rule"]) ?: @""] size:7.3 color:INK3 face:PReg];
    }

    // --- allarmi ---
    NSDictionary *al = Dict(s[@"alarms"]);
    [d heading:@"Allarmi" sub:nil];
    if (!al) [d para:@"Il monitor di questa simulazione non registrava gli allarmi." size:9 color:INK2 face:PItal];
    else {
        [d para:CtlAlarmSummaryText(al) size:9.5 color:INK face:PBold];
        NSArray *items = Arr(al[@"items"]);
        if (items.count) {
            NSMutableArray *rows = [NSMutableArray array];
            for (NSDictionary *x0 in items) { NSDictionary *x = Dict(x0) ?: @{}; NSInteger lv = Num(x[@"lvl"]);
                [rows addObject:@[Cell(MMSS(Num(x[@"t"])), YES, nil, nil, NO), Cell(lv == 3 ? @"ALTA" : (lv == 2 ? @"MEDIA" : @"tecnica"), lv >= 2, lv == 3 ? PRED : (lv == 2 ? PAMBER : INK2), nil, NO),
                    Cell(Obj(x[@"alarm"]), NO, nil, nil, NO), Cell([NN(x[@"dur_s"]) isKindOfClass:[NSNumber class]] ? Span(x[@"dur_s"]) : @"in corso", NO, nil, nil, NO),
                    Cell([NN(x[@"mute_s"]) isKindOfClass:[NSNumber class]] ? [NSString stringWithFormat:@"%ld s", (long)Num(x[@"mute_s"])] : @"—", NO, INK2, nil, NO)]]; }
            [d table:@[Col(@"Inizio", 0.10), Col(@"Priorità", 0.12), Col(@"Allarme", 0.48), Col(@"Durata", 0.14), Col(@"Silenziato dopo", 0.16)] rows:rows zebra:YES];
        }
    }
    // --- trend (passo 1 min) ---
    NSArray *tr = Arr(rec[@"trend"]);
    [d heading:@"Trend dei parametri" sub:tr.count ? [NSString stringWithFormat:@"%lu righe, una al minuto", (unsigned long)tr.count] : nil];
    if (!tr.count) [d para:@"Trend non registrato (monitor senza trend o simulazione senza «Avvia»)." size:9 color:INK2 face:PItal];
    else {
        CGFloat fr[9] = {0.09, 0.08, 0.08, 0.20, 0.18, 0.08, 0.09, 0.10, 0.10};
        NSMutableArray *cols = [NSMutableArray array]; NSArray *names = CtlTrendCols();
        for (NSUInteger i = 0; i < names.count && i < 9; i++) [cols addObject:Col(names[i], fr[i])];
        NSMutableArray *rows = [NSMutableArray array];
        for (NSString *l in CtlTrendTableText(tr)) { NSMutableArray *r = [NSMutableArray array]; NSInteger i = 0; for (NSString *t in [l componentsSeparatedByString:@"\t"]) [r addObject:Cell(t, i++ == 0, nil, nil, NO)]; [rows addObject:r]; }
        [d table:cols rows:rows zebra:YES];
        [d para:@"Numeri come li mostrava il monitor ai partecipanti (— = non mostrato). NIBP senza parentesi = misura nuova in quel minuto." size:7.3 color:INK3 face:PReg];
    }

    // --- cronologia ---
    NSMutableArray *entries = [NSMutableArray array]; for (id e in Arr(rec[@"entries"])) if (Dict(e)) [entries addObject:e];
    if (end) {
        BOOL has = NO;
        for (NSDictionary *e in entries) {
            NSString *tx = [(Str(e[@"text"]) ?: @"") lowercaseString];
            if (Num(e[@"t"]) >= Num(end[@"t"]) - 3 && ([e[@"tag"] isEqual:@"scenario_end"] || [tx containsString:@"scenario terminato"] || [tx containsString:@"fine scenario"])) { has = YES; break; }
        }
        if (!has) [entries addObject:@{@"t": NN(end[@"t"]) ?: @0, @"wall": NN(end[@"w"]) ?: @0, @"k": @"phase", @"text": @"Fine scenario", @"_end": @YES}];
    }
    NSArray *keyKinds = @[@"phase", @"action", @"drug", @"plus", @"minus", @"note"], *keyTags = @[@"arrest", @"rosc", @"shock", @"monitor_on"];
    NSMutableArray *key = [NSMutableArray array];
    for (NSDictionary *e in entries) if ([keyKinds containsObject:Str(e[@"k"]) ?: @""] || [keyTags containsObject:Str(e[@"tag"]) ?: @""] || IsFault(e) || [e[@"_end"] isEqual:@YES]) [key addObject:e];
    NSArray *cols = @[Col(@"Tempo", 0.09), Col(@"Ora", 0.11), Col(@"Categoria", 0.17), Col(@"Evento", 0.63)];
    NSArray *(^rowsOf)(NSArray *) = ^NSArray *(NSArray *l) {
        NSMutableArray *o = [NSMutableArray array];
        for (NSDictionary *e in l) {
            NSString *k = Str(e[@"k"]), *by = Str(e[@"by"]);
            BOOL strong = IsFault(e) || [k isEqual:@"plus"] || [k isEqual:@"minus"] || [e[@"tag"] isEqual:@"shock"] || [e[@"tag"] isEqual:@"arrest"] || [e[@"tag"] isEqual:@"rosc"] || [e[@"_end"] isEqual:@YES];
            NSString *txt = [Obj(e[@"text"]) stringByAppendingString:(by.length && ![by isEqualToString:@"istruttore"]) ? [@"  — " stringByAppendingString:by] : @""];
            [o addObject:@[Cell(MMSS(Num(e[@"t"])), YES, nil, nil, NO), Cell(Wall(e[@"wall"]), NO, INK2, nil, NO), Cell(CtlLogKindName(k), YES, KindColor(k), KindColor(k), YES),
                           Cell(txt, strong, [k isEqual:@"timer"] ? INK2 : INK, nil, NO)]];
        }
        return o;
    };
    [d heading:@"Cronologia — punti chiave" sub:[NSString stringWithFormat:@"%lu voci", (unsigned long)key.count]];
    if (!key.count) [d para:@"Nessuna voce." size:9 color:INK2 face:PItal]; else [d table:cols rows:rowsOf(key) zebra:YES];
    [d heading:@"Cronologia completa" sub:[NSString stringWithFormat:@"%lu voci", (unsigned long)entries.count]];
    if (!entries.count) [d para:@"Il registro di questa simulazione è vuoto." size:9 color:INK2 face:PItal]; else [d table:cols rows:rowsOf(entries) zebra:YES];
    [d para:@"Tempo = tempo di scenario (le pause non contano). Ora = orologio del dispositivo che ha salvato la simulazione." size:7.3 color:INK3 face:PReg];
}

BOOL CtlStoriaPdfWrite(NSDictionary *rec, NSString *path) {
    @autoreleasepool {
        NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"dd/MM/yyyy 'alle' HH:mm"; f.locale = [NSLocale localeWithLocaleIdentifier:@"it_IT"];
        NSString *gen = [NSString stringWithFormat:@"Generato il %@ con similFranz Controller", [f stringFromDate:[NSDate date]]];
        NSString *title = Str(rec[@"title"]) ?: @"Simulazione";
        NSDictionary *info = @{(NSString *)kCGPDFContextTitle: title, (NSString *)kCGPDFContextCreator: @"similFranz Controller"};
        // prima passata: conta le pagine (in memoria, poi buttata)
        NSMutableData *scratch = [NSMutableData data];
        UIGraphicsBeginPDFContextToData(scratch, CGRectMake(0, 0, PW, PH), info);
        PDoc *p1 = [PDoc new]; p1.title = title; p1.gen = gen; Render(p1, rec);
        UIGraphicsEndPDFContext();
        scratch = nil;
        if (!UIGraphicsBeginPDFContextToFile(path, CGRectMake(0, 0, PW, PH), info)) return NO;
        PDoc *d = [PDoc new]; d.total = p1.n; d.title = title; d.gen = gen; Render(d, rec);
        UIGraphicsEndPDFContext();
        return [[NSFileManager defaultManager] fileExistsAtPath:path];
    }
}
