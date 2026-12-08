// Portato da core-tests/.../TestsPolso2211.kt (cuore Android) — back-port 04/12/2026
// ANDROID (sincronia polso 22/11): sincronia QRS -> onda arteriosa (ART) e pletismografica (pleth).
// Strumento di misura + test: 30+ minuti di simulazione (accelerata) con rampe di FC, FA, extrasistoli (preludi), pausa,
// blocchi AV e arresto. Per ogni battito: ritardo R -> inizio / picco dell'onda ART e pleth, onde senza QRS («fantasma»),
// QRS efficaci senza onda, deficit di polso. Le onde si riconoscono SULLE CURVE campionate (come le vede chi guarda il
// monitor), i QRS dagli istanti del motore (lastBeatAtOrBefore).
// Strumento di sviluppo (SF_POLSO / polsoStampa, tabella per finestre): non portato, facoltativo.
#import "Support.h"
#import "WaveformEngine.h"
#import "SFSweep.h"

#define FS 250.0
#define DT (1.0 / FS)

// un'onda riconosciuta sulla curva: istante del piede (inizio) e del picco, ampiezza
typedef struct { double on, pk, amp; } Onda;
// QRS registrato: istante, RR medio dalla FC impostata in quel momento, ritmo con polso sì/no, segmento dello script
typedef struct { double t, meanRR; BOOL pulse; int seg; BOOL drawn; double prev; } Qrs;

// riconoscimento delle onde: picco = massimo entro ±0,15 s con prominenza (rispetto al minimo dei 0,35 s prima) >= thr;
// piede = ultimo campione prima del picco entro il 3% dell'ampiezza dal minimo
static void Onde(const double *v, int n, double t0, double thr, NSMutableData *out) {
    int w = (int)(0.15 * FS), back = (int)(0.35 * FS);
    int i = back;
    while (i < n - w) {
        double x = v[i]; BOOL isMax = YES;
        for (int j = i - w; j <= i + w; j++) if (v[j] > x || (v[j] == x && j < i)) { isMax = NO; break; }
        if (isMax) {
            double mn = x; int kMin = i;
            for (int j = i - back; j <= i; j++) if (v[j] < mn) { mn = v[j]; kMin = j; }
            double a = x - mn;
            if (a >= thr) {
                int foot = kMin;
                for (int j = kMin; j <= i; j++) if (v[j] <= mn + 0.03 * a) foot = j;
                Onda o = {t0 + foot * DT, t0 + i * DT, a}; [out appendBytes:&o length:sizeof o];
                i += w; continue;
            }
        }
        i++;
    }
}

@interface PolsoMisure : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *dOn, *dPk, *ampPrecoci, *relX, *relY;
@property (nonatomic) int fantasma, doppie, mancanti, deficit, precoci, arrestoOnde;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSMutableArray<NSNumber *> *> *perFinestra;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableArray<NSNumber *> *> *sinusPk;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *segOnde, *segQrs;
@property (nonatomic) double ampNorm, precociAmpMax;
@end
@implementation PolsoMisure
- (instancetype)init {
    if ((self = [super init])) {
        _dOn = [NSMutableArray array]; _dPk = [NSMutableArray array]; _ampPrecoci = [NSMutableArray array]; _relX = [NSMutableArray array]; _relY = [NSMutableArray array];
        _perFinestra = [NSMutableDictionary dictionary]; _sinusPk = [NSMutableDictionary dictionary]; _segOnde = [NSMutableDictionary dictionary]; _segQrs = [NSMutableDictionary dictionary];
        _ampNorm = 1.0;
    }
    return self;
}
static double Avg(NSArray<NSNumber *> *l) { if (!l.count) return NAN; double s = 0; for (NSNumber *x in l) s += x.doubleValue; return s / l.count; }
- (double)mean:(NSArray<NSNumber *> *)l { return Avg(l); }
- (double)pct:(NSArray<NSNumber *> *)l p:(double)p {
    if (!l.count) return NAN; NSArray *s = [l sortedArrayUsingSelector:@selector(compare:)];
    return [s[MIN(s.count - 1, (NSUInteger)(p * s.count))] doubleValue];
}
- (double)derivaSinusale {
    double mx = -INFINITY, mn = INFINITY; int k = 0;
    for (NSArray *g in _sinusPk.allValues) if (g.count > 20) { double a = Avg(g); mx = MAX(mx, a); mn = MIN(mn, a); k++; }
    return k < 2 ? 0.0 : mx - mn;
}
- (double)deriva {
    double mx = -INFINITY, mn = INFINITY; int k = 0;
    for (NSArray *g in _perFinestra.allValues) if (g.count > 20) { double a = Avg(g); mx = MAX(mx, a); mn = MIN(mn, a); k++; }
    return k == 0 ? 0.0 : mx - mn;
}
// correlazione (Pearson) tra RR precedente e ampiezza nelle onde con rel in [lo, hi]
- (double)corrAmp:(double)lo hi:(double)hi {
    NSMutableArray *xs = [NSMutableArray array], *ys = [NSMutableArray array];
    for (NSUInteger i = 0; i < _relX.count; i++) { double x = _relX[i].doubleValue; if (x >= lo && x <= hi) { [xs addObject:_relX[i]]; [ys addObject:_relY[i]]; } }
    if (xs.count < 10) return 0.0;
    double mx = Avg(xs), my = Avg(ys), sxy = 0, sxx = 0, syy = 0;
    for (NSUInteger i = 0; i < xs.count; i++) { double x = [xs[i] doubleValue] - mx, y = [ys[i] doubleValue] - my; sxy += x * y; sxx += x * x; syy += y * y; }
    return (sxx <= 0 || syy <= 0) ? 0.0 : sxy / sqrt(sxx * syy);
}
@end

typedef struct { PolsoMisure *art, *pleth; int qrs; double beepScarto; int beep, ondePleth; } PolsoRisultato;

static void Add(NSMutableDictionary *d, id k, id v) { NSMutableArray *a = d[k]; if (!a) { a = [NSMutableArray array]; d[k] = a; } [a addObject:v]; }
static void Inc(NSMutableDictionary<NSString *, NSNumber *> *d, NSString *k) { d[k] = @([d[k] intValue] + 1); }

// onde per tratti continui (la pausa interrompe la curva)
static NSData *OndeTratti(const double *v, const BOOL *valid, int n, double t0, double thr) {
    NSMutableData *out = [NSMutableData data]; int a = 0;
    while (a < n) { if (!valid[a]) { a++; continue; } int b = a; while (b < n && valid[b]) b++; Onde(v + a, b - a, t0 + a * DT, thr, out); a = b; }
    return out;
}

/** Simulazione lunga: script a segmenti (secondi dall'inizio -> azione). dtQuery = 4 ms; in pausa il motore non viene interrogato. */
static PolsoRisultato PolsoSimula(double minuti, int seed) {
    SimulationState *s = NewState(); Sensor(s, @"art", YES); Sensor(s, @"etco2", YES);
    Cmd(s, @"set_bp", (@{@"systolic": @120, @"diastolic": @75}), NULL);
    Cmd(s, @"set_heart_rate", @70, NULL);
    WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:seed]; [e updateWithSnapshot:[s snapshot]];
    double T = minuti * 60.0, k = T / 1800.0;           // lo script si allunga/accorcia con la durata (riferimento 30 min)
    NSArray<NSString *> *segs = @[@"sinusale 70", @"rampa 70->140", @"rampa 140->50", @"FA 110 (preludio)", @"sinusale 80 (preludio)", @"pausa", @"ripresa",
                                  @"TV con polso (extrasistoli)", @"sinusale 75", @"BAV Mobitz I", @"BAV 3°", @"FV (arresto)", @"sinusale 90 (ROSC)", @"FA 130"];
    double ats[14] = {0, 240, 420, 600, 900, 1000, 1030, 1100, 1200, 1260, 1380, 1500, 1600, 1700};
    NSArray *acts = @[
        ^{ },
        ^{ Cmd(s, @"transition", (@{@"params": @{@"heart_rate_bpm": @140}, @"duration_s": @60}), NULL); },
        ^{ Cmd(s, @"transition", (@{@"params": @{@"heart_rate_bpm": @50}, @"duration_s": @90}), NULL); },
        ^{ Cmd(s, @"set_heart_rate", @110, NULL); Cmd(s, @"set_rhythm", @"afib", NULL); },
        ^{ Cmd(s, @"set_rhythm", @"sinus", NULL); Cmd(s, @"set_heart_rate", @80, NULL); },
        ^{ Cmd(s, @"set_simulation_running", @NO, NULL); },
        ^{ Cmd(s, @"set_simulation_running", @YES, NULL); },
        ^{ Cmd(s, @"set_rhythm", @"vt_pulse", NULL); },
        ^{ RhythmNow(s, @"sinus", NULL); Cmd(s, @"set_heart_rate", @75, NULL); },
        ^{ Cmd(s, @"set_ecg_morphology", @{@"av_block": @"mobitz1"}, NULL); },
        ^{ Cmd(s, @"set_ecg_morphology", @{@"av_block": @"third"}, NULL); },
        ^{ Cmd(s, @"set_ecg_morphology", @{@"av_block": @"none"}, NULL); Cmd(s, @"set_rhythm", @"vf", NULL); },
        ^{ RhythmNow(s, @"sinus", NULL); Cmd(s, @"set_heart_rate", @90, NULL); Cmd(s, @"set_bp", (@{@"systolic": @120, @"diastolic": @75}), NULL); },
        ^{ RhythmNow(s, @"afib", NULL); Cmd(s, @"set_heart_rate", @130, NULL); }];
    int n = (int)(T * FS);
    double *pl = calloc(n, sizeof(double)), *ar = calloc(n, sizeof(double)); BOOL *valid = calloc(n, sizeof(BOOL));
    NSMutableData *qd = [NSMutableData data]; NSMutableArray<NSNumber *> *segStart = [NSMutableArray array];
    int si = 0, seg = 0; BOOL paused = NO; double segAt = 0.0;
    double t0 = gNow, lastR = -1.0, lastBeep = -1.0; BOOL spDisp = YES;
    NSMutableArray<NSNumber *> *beepOn = [NSMutableArray array];
    for (int i = 0; i < n; i++) {
        double t = t0 + i * DT;
        while (si < 14 && t - t0 >= ats[si] * k) { ((void (^)(void))acts[si])(); seg = si; segAt = t; paused = [segs[si] isEqualToString:@"pausa"]; si++; [e updateWithSnapshot:[s snapshot]]; }
        if (i % 125 == 0) { gNow = t; [s tickAtTime:gNow]; SLSnapshot *sn0 = [s snapshot]; [e updateWithSnapshot:sn0]; spDisp = sn0.spo2Displayable; }
        if (paused) continue;
        [e ecgAt:t lead:SLLeadII]; pl[i] = [e plethAt:t]; ar[i] = [e artAt:t]; valid[i] = YES;
        double r = [e lastBeatAtOrBefore:t];
        if (r > lastR + 1e-6) {
            lastR = r; SLSnapshot *sn = [s snapshot];
            // QRS disegnato: non quelli recuperati «nel passato» alla ripresa dopo la pausa o prima del primo campione
            BOOL drawn = r >= t - 0.4 && i > 0 && valid[i - 1];
            [segStart addObject:@(segAt)];
            NSUInteger nq = qd.length / sizeof(Qrs);
            Qrs q = {r, 60.0 / MAX(1, sn.heartRate), sn.pulsePresent, seg, drawn, nq == 0 ? 9.0 : r - ((const Qrs *)qd.bytes)[nq - 1].t};
            [qd appendBytes:&q length:sizeof q];
        }
        double b = [e lastPulseArrivalAtOrBefore:t];   // bip del saturimetro: istante dell'arrivo del polso al dito
        if (b > lastBeep + 0.05 && spDisp) { lastBeep = b; [beepOn addObject:@(b)]; }   // come il monitor: bip SpO2 solo con la SpO2 misurabile
    }
    gNow = t0 + T;
    const Qrs *qrs = qd.bytes; int nq = (int)(qd.length / sizeof(Qrs));
    // ANDROID (difetti clinici 22/11, EM-05): al ROSC il saturimetro cerca il segnale per ~8 s (pleth piatto, poi riparte):
    // in quella finestra niente «QRS senza onda» né «fantasma» per il pleth
    double roscAt = -1.0; for (int j = 0; j < nq; j++) if (HASSTR(segs[qrs[j].seg], @"ROSC")) { roscAt = segStart[j].doubleValue; break; }
    NSMutableArray<PolsoMisure *> *res = [NSMutableArray array];
    for (int which = 0; which < 2; which++) {
        NSString *nm = which == 0 ? @"ART" : @"pleth"; const double *v = which == 0 ? ar : pl;
        double thr = which == 0 ? 4.0 : 0.04, lagMin = which == 0 ? 0.05 : 0.10, lagMax = which == 0 ? 0.45 : 0.60;
        PolsoMisure *m = [PolsoMisure new]; m.name = nm;
        NSData *wd = OndeTratti(v, valid, n, t0, thr); const Onda *w = wd.bytes; int nw = (int)(wd.length / sizeof(Onda));
        BOOL (^inRosc)(double) = ^BOOL(double t) { return which == 1 && roscAt > 0 && t >= roscAt && t < roscAt + 10.0; };
        NSMutableIndexSet *usate = [NSMutableIndexSet indexSet];
        for (int oi = 0; oi < nw; oi++) {
            Onda o = w[oi];
            // QRS associato: l'ultimo prima del piede con ritardo plausibile
            int best = -1;
            for (int j = 0; j < nq; j++) { double d = o.on - qrs[j].t; if (d >= lagMin && d <= lagMax) best = j; }
            if (best < 0 && inRosc(o.on)) continue;
            if (best < 0) { m.fantasma++; continue; }
            Qrs q = qrs[best];
            if (!q.pulse) { m.arrestoOnde++; continue; }
            if ([usate containsIndex:best]) { m.doppie++; continue; }
            [usate addIndex:best];
            [m.dOn addObject:@(o.on - q.t)]; [m.dPk addObject:@(o.pk - q.t)]; [m.relX addObject:@(q.prev / q.meanRR)]; [m.relY addObject:@(o.amp)];
            // battiti precoci lontani dai comandi (subito dopo un comando la FC del QRS è ancora quella di prima)
            if (q.prev / q.meanRR < 0.6 && q.t - segStart[best].doubleValue > 2.0) [m.ampPrecoci addObject:@(o.amp)];
            NSString *sg = segs[q.seg];
            Inc(m.segOnde, sg);
            if ([sg hasPrefix:@"sinusale"] && !HASSTR(sg, @"preludio") && !HASSTR(sg, @"ROSC")) Add(m.sinusPk, sg, @(o.pk - q.t));
            Add(m.perFinestra, @((int)((q.t - t0) / 300.0)), @(o.pk - q.t));
        }
        for (int j = 0; j < nq; j++) if (qrs[j].drawn && qrs[j].pulse) Inc(m.segQrs, segs[qrs[j].seg]);
        for (int j = 0; j < nq; j++) {
            Qrs q = qrs[j]; if (!q.pulse || [usate containsIndex:j] || !q.drawn || inRosc(q.t)) continue;
            int i0 = (int)((q.t - t0) * FS); if (i0 < 0 || i0 + 150 >= n || !valid[i0 + 150]) continue;
            double prev = j > 0 ? q.t - qrs[j - 1].t : 9.0;
            NSString *sg = segs[q.seg];
            if (prev < 0.6 * q.meanRR) m.deficit++;                  // battito precoce senza onda: deficit di polso (atteso)
            else if (prev >= 0.85 * q.meanRR && ![sg hasPrefix:@"FA"] && !HASSTR(sg, @"preludio")) m.mancanti++;
        }
        for (int j = 1; j < nq; j++) if (qrs[j].pulse && qrs[j].drawn && qrs[j].t - qrs[j - 1].t < 0.6 * qrs[j].meanRR) m.precoci++;
        NSMutableArray *normL = [NSMutableArray array];
        for (NSUInteger i = 0; i < m.relX.count; i++) { double x = m.relX[i].doubleValue; if (x >= 0.95 && x <= 1.6) [normL addObject:m.relY[i]]; }
        [normL sortUsingSelector:@selector(compare:)];
        double norm = normL.count ? [normL[normL.count / 2] doubleValue] : 1.0;
        double mxp = 0.0; for (NSNumber *x in m.ampPrecoci) mxp = MAX(mxp, x.doubleValue / norm);
        m.precociAmpMax = mxp; m.ampNorm = norm;
        [res addObject:m];
    }
    // bip del saturimetro: scarto tra il bip e il piede dell'onda pleth più vicina
    NSData *pwd = OndeTratti(pl, valid, n, t0, 0.04); const Onda *pw = pwd.bytes; int npw = (int)(pwd.length / sizeof(Onda));
    double sc = 0.0; int nb = 0;
    for (NSNumber *bn in beepOn) { double b = bn.doubleValue, d = 9.0; for (int i = 0; i < npw; i++) d = MIN(d, fabs(pw[i].on - b)); if (d < 1.0) { sc += d; nb++; } }
    // ANDROID (EM-05): le onde della ricerca SpO2 al ROSC (pleth che riparte, numero non ancora pronto: niente bip) non contano
    int pwN = 0, bN = 0;
    for (int i = 0; i < npw; i++) if (!(roscAt > 0 && pw[i].on >= roscAt && pw[i].on < roscAt + 10.0)) pwN++;
    for (NSNumber *bn in beepOn) { double b = bn.doubleValue; if (!(roscAt > 0 && b >= roscAt && b < roscAt + 10.0)) bN++; }
    free(pl); free(ar); free(valid);
    PolsoRisultato r = {res[0], res[1], nq, nb > 0 ? sc / nb : 9.0, bN, pwN};
    return r;
}

void testPolso2211(void) {
    // --- 32 minuti: rampe di FC, FA, preludi con extrasistoli, pausa, BAV, arresto, ROSC ---
    PolsoRisultato r = PolsoSimula(32.0, 7);
    PolsoMisure *a = r.art, *p = r.pleth;
    CHECK(a.dOn.count > 2500 && p.dOn.count > 2500, @"onde riconosciute: ART %lu, pleth %lu (QRS %d)", (unsigned long)a.dOn.count, (unsigned long)p.dOn.count, r.qrs);
    CHECK([a pct:a.dOn p:0.02] >= 0.150 && [a pct:a.dOn p:0.98] <= 0.250, @"ART: R -> piede %.0f-%.0f ms (atteso 150-250)", [a pct:a.dOn p:0.02] * 1000, [a pct:a.dOn p:0.98] * 1000);
    CHECK([a pct:a.dPk p:0.02] >= 0.250 && [a pct:a.dPk p:0.98] <= 0.350, @"ART: R -> picco %.0f-%.0f ms (atteso 250-350)", [a pct:a.dPk p:0.02] * 1000, [a pct:a.dPk p:0.98] * 1000);
    CHECK([p pct:p.dOn p:0.02] >= 0.250 && [p pct:p.dOn p:0.98] <= 0.350, @"pleth: R -> piede %.0f-%.0f ms (atteso 250-350)", [p pct:p.dOn p:0.02] * 1000, [p pct:p.dOn p:0.98] * 1000);
    CHECK([p pct:p.dPk p:0.02] >= 0.400 && [p pct:p.dPk p:0.98] <= 0.600, @"pleth: R -> picco %.0f-%.0f ms (atteso 400-600)", [p pct:p.dPk p:0.02] * 1000, [p pct:p.dPk p:0.98] * 1000);
    CHECK([a mean:a.dPk] < [p mean:p.dPk] - 0.1, @"il polso arriva prima alla radiale (ART) che al dito (pleth)");
    for (PolsoMisure *m in @[a, p]) {
        CHECK([m derivaSinusale] < 0.010, @"%@: nessuna deriva nel tempo (R -> picco nei tratti sinusali a minuti diversi: scarto %.0f ms)", m.name, [m derivaSinusale] * 1000);
        CHECK([m deriva] < 0.040, @"%@: R -> picco per finestre di 5 min entro 40 ms (solo l'effetto della FC sul PEP): %.0f ms", m.name, [m deriva] * 1000);
        CHECK(m.fantasma == 0 && m.doppie == 0, @"%@: nessuna onda senza QRS (%d) né due onde per un QRS (%d)", m.name, m.fantasma, m.doppie);
        CHECK(m.mancanti == 0, @"%@: ogni QRS efficace ha la sua onda (%d senza)", m.name, m.mancanti);
        int so = [m.segOnde[@"BAV 3°"] intValue], sq = m.segQrs[@"BAV 3°"] ? [m.segQrs[@"BAV 3°"] intValue] : -1;
        CHECK(m.arrestoOnde == 0 && so == sq, @"%@: niente onde in arresto (%d); BAV 3°: un'onda per QRS di scappamento (%d / %d)", m.name, m.arrestoOnde, so, sq);
        CHECK(m.precoci >= 5 && m.deficit >= 2 && m.precociAmpMax < 0.6, @"%@: deficit di polso nei battiti precoci: %d precoci, %d senza onda, onde <= %.0f%% della normale", m.name, m.precoci, m.deficit, m.precociAmpMax * 100);
        CHECK([m corrAmp:0.5 hi:1.5] > 0.5, @"%@: in FA l'ampiezza segue l'RR precedente (r = %.2f)", m.name, [m corrAmp:0.5 hi:1.5]);
    }
    CHECK(r.beepScarto < 0.030 && abs(r.beep - r.ondePleth) <= 3, @"bip SpO2 sull'arrivo dell'onda al dito: scarto %.0f ms, %d bip / %d onde", r.beepScarto * 1000, r.beep, r.ondePleth);

    // --- arresto: nessuna onda di polso (TV senza polso, FV, PEA, asistolia) ---
    for (NSString *rh in @[@"vt", @"vf", @"pea", @"asystole"]) {
        SimulationState *s = NewState(); Sensor(s, @"art", YES); WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:5]; RhythmNow(s, rh, NULL); gNow += 30; [s tickAtTime:gNow]; [e updateWithSnapshot:[s snapshot]];
        double pmx = 0.0, amn = 999.0, amx = 0.0, t = gNow;
        while (t < gNow + 8) { [e ecgAt:t lead:SLLeadII]; pmx = MAX(pmx, [e plethAt:t]); double v = [e artAt:t]; amn = MIN(amn, v); amx = MAX(amx, v); t += 0.004; }
        CHECK(pmx < 0.01 && amx - amn < 4 && [e lastPulseArrivalAtOrBefore:t] < 0, @"%@: pleth piatta (%.3f), ART senza onde (%.1f mmHg), nessun bip del saturimetro", rh, pmx, amx - amn);
    }

    // --- ROSC: la pressione sale dalla prima sistole efficace, non a scatto ---
    {
        SimulationState *s = NewState(); Sensor(s, @"art", YES); Cmd(s, @"set_bp", (@{@"systolic": @120, @"diastolic": @75}), NULL); WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:9];
        RhythmNow(s, @"vf", NULL); gNow += 30; [s tickAtTime:gNow]; [e updateWithSnapshot:[s snapshot]];
        double t = gNow; while (t < gNow + 3) { [e ecgAt:t lead:SLLeadII]; [e artAt:t]; t += 0.004; }
        RhythmNow(s, @"sinus", NULL); Cmd(s, @"set_heart_rate", @80, NULL); Cmd(s, @"set_bp", (@{@"systolic": @120, @"diastolic": @75}), NULL); [e updateWithSnapshot:[s snapshot]];
        double maxStep = 0.0, prev = [e artAt:t], t1 = t, first = -1.0;
        while (t < t1 + 4) { [e ecgAt:t lead:SLLeadII]; double v = [e artAt:t]; maxStep = MAX(maxStep, fabs(v - prev)); if (first < 0 && v > prev + 0.5) first = t; prev = v; t += 0.004; }
        double r1 = [e lastBeatAtOrBefore:first];
        CHECK(maxStep < 8 && first > 0 && r1 > 0 && IN(first - r1, 0.15, 0.25), @"ROSC: nessun gradino (max %.1f mmHg in 4 ms), la pressione sale %.0f ms dopo il primo QRS", maxStep, (first - r1) * 1000);
    }

    // --- EF-19: la curva ART è continua (nessun gradino) nei preludi verso l'asistolia, nelle rampe della PA e all'arresto ---
    {
        double worst = 0.0; NSString *where = @"";
        for (int k = 0; k < 8; k++) {
            SimulationState *s = NewState(); Sensor(s, @"art", YES); WaveformEngine *e = [[WaveformEngine alloc] initWithSeed:11 + k];
            Cmd(s, @"set_bp", (@{@"systolic": @120, @"diastolic": @75}), NULL); [e updateWithSnapshot:[s snapshot]];
            double t = gNow, t0 = gNow; int n = 0; double v1 = NAN, v2 = NAN, v3 = NAN;
            double cmdAt = t0 + 6.0; BOOL sent = NO;
            while (t < t0 + 40.0) {
                if (!sent && t >= cmdAt) {
                    sent = YES;
                    if (k < 6) Cmd(s, @"set_rhythm", @"asystole", NULL);                  // preludi diversi (blocchi, pause, scappamenti)
                    else if (k == 6) Cmd(s, @"transition", (@{@"params": @{@"systolic_mmhg": @70, @"diastolic_mmhg": @40}, @"duration_s": @20}), NULL);
                    else Cmd(s, @"set_rhythm", @"vf", NULL);                              // arresto improvviso (preludio della FV)
                    [e updateWithSnapshot:[s snapshot]];
                }
                if (n % 125 == 0) { gNow = t; [s tickAtTime:gNow]; [e updateWithSnapshot:[s snapshot]]; }
                [e ecgAt:t lead:SLLeadII]; double v = [e artAt:t];
                // gradino = differenza isolata: un campione salta molto più dei vicini (le pendenze e gli spigoli dell'onda no)
                if (!isnan(v3)) { double sp = fabs(v1 - v2) - MAX(fabs(v2 - v3), fabs(v - v1)); if (sp > worst) { worst = sp; where = F(@"prova %d a %.2f s: %.2f mmHg", k, t - t0, sp); } }
                v3 = v2; v2 = v1; v1 = v; t += 0.004; n++;
            }
            gNow = t;
        }
        CHECK(worst < 0.8, @"ART continua nei preludi verso l'asistolia, nelle rampe della PA e all'arresto (salto massimo in 4 ms: %@)", where);
    }

    // --- tracciati: colonna di ogni istante ancorata al tempo (stessa per tracce con la stessa velocità e larghezza) ---
    {
        NSInteger w = 1100; double sp = 90.0;
        SFSweep *a1 = [[SFSweep alloc] initWithSpeed:sp], *b1 = [[SFSweep alloc] initWithSpeed:sp], *c1 = [[SFSweep alloc] initWithSpeed:sp];
        [a1 reset:1000.0]; [b1 reset:1003.7];                                // traccia creata dopo (cambio di layout)
        BOOL ok = YES; double t = 1004.0;
        while (t < 1200.0) {
            [a1 advance:t];
            BOOL hidden = t > 1100 && t < 1106;                              // vista nascosta / ferma per 6 s (nessun disegno)
            if (!hidden) [b1 advance:t];
            if (t > 1050 && t < 1050.02) [b1 reset:t];                       // cambio di derivazione: solo l'ECG si azzera
            if (t > 1106) { if (c1.lastPix == SFSweepNoPix) [c1 reset:t]; [c1 advance:t]; }   // traccia nuova (cambio di layout)
            if (!hidden && [a1 column:w] != [b1 column:w]) ok = NO;
            if (c1.lastPix != SFSweepNoPix && [c1 column:w] != [a1 column:w]) ok = NO;
            t += 0.016;
        }
        CHECK(ok, @"tracciati con la stessa velocità: cursore alla stessa colonna dopo cambio di layout, cambio di derivazione e pausa");
        SFSweep *e1 = [[SFSweep alloc] initWithSpeed:25.0 * 4], *e2 = [[SFSweep alloc] initWithSpeed:12.5 * 4];          // 25 e 12,5 mm/s
        [e1 reset:500.0]; [e2 reset:500.0]; BOOL okT = YES; t = 500.0;
        while (t < 800.0) { [e1 advance:t]; [e2 advance:t]; if (fabs((e1.lastPix + 1) / e1.speed - (e2.lastPix + 1) / e2.speed) > 1.0 / e2.speed + 1e-9) okT = NO; t += 0.0167; }
        CHECK(okT, @"velocità diverse (25 e 12,5 mm/s): l'ultimo campione di entrambe è lo stesso istante (entro un pixel)");
    }
}
