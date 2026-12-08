// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/SFEcg12.kt (cuore Android) — back-port 04/12/2026
#import "SFEcg12.h"
#import "SimulationState.h"
#include <math.h>

NSArray<NSString *> *SL12LeadNames(void) {
    static NSArray *a; static dispatch_once_t o;
    dispatch_once(&o, ^{ a = @[@"I", @"II", @"III", @"aVR", @"aVL", @"aVF", @"V1", @"V2", @"V3", @"V4", @"V5", @"V6"]; });
    return a;
}

static inline double g(double x, double mu, double s) { double z = (x - mu) / s; return exp(-0.5 * z * z); }
static inline double sm(double x) { return x <= 0 ? 0.0 : (x >= 1 ? 1.0 : x * x * (3 - 2 * x)); }
static inline NSInteger JRound(double x) { return (NSInteger)floor(x + 0.5); }   // Math.round di Java
static inline double Deg(double r) { return r * 180.0 / M_PI; }

// MARK: - SLLeadTpl (funzioni C sulla struct)
static void TInit(SLLeadTpl *p) { memset(p, 0, sizeof(*p)); p->pSig = 0.025; p->tPos = 0.62; p->tSig = 0.11; }
static void TAdd(SLLeadTpl *p, double a, double mu, double s) { if (p->nq >= 10) return; p->q[3 * p->nq] = a; p->q[3 * p->nq + 1] = mu; p->q[3 * p->nq + 2] = s; p->nq++; }
static void TClearQrs(SLLeadTpl *p) { p->nq = 0; }
static void TScalePos(SLLeadTpl *p, double k) { for (int i = 0; i < p->nq; i++) if (p->q[3 * i] > 0.25) p->q[3 * i] *= k; }
static void TScaleNeg(SLLeadTpl *p, double k) { for (int i = 0; i < p->nq; i++) if (p->q[3 * i] < -0.25) p->q[3 * i] *= k; }
static void TScaleAll(SLLeadTpl *p, double k) { for (int i = 0; i < p->nq; i++) p->q[3 * i] *= k; }

// centro della P rispetto al picco R: di serie quello del monitor di prima; con un PR fisso (o del battito) dal PR
static inline double PCenter(const SLEcgModelC *m, double rr, double pr) {
    double p = pr > 0 ? pr : m->prFixed;
    if (p <= 0) return -0.16 * MIN(1.0, sqrt(rr)) + (m->qrsOn * m->qrsK + 0.042);     // QRS che inizia prima/dopo: PR invariato
    return m->qrsOn * m->qrsK + 0.05 - p;
}
static inline double QtOf(const SLEcgModelC *m, double rr) { return 0.40 * sqrt(MIN(MAX(rr, 0.25), 2.0)) * m->qtK; }

double SLEcgModelInd(const SLEcgModelC *m, int i, double tau, double rr, BOOL hasP, double pr, double qa, BOOL pOnly) {
    const SLLeadTpl *p = &m->t[i];
    double v = 0.0;
    if (pOnly) return p->pA * g(tau, 0.0, p->pSig) + p->pA2 * g(tau, 0.035, 0.018);
    if (hasP && (p->pA != 0.0 || p->pA2 != 0.0)) {
        double pc = PCenter(m, rr, pr);
        v += p->pA * g(tau, pc, p->pSig);
        if (p->pA2 != 0.0) v += p->pA2 * g(tau, pc + 0.035, 0.018);
        if (p->prSeg != 0.0) { double a = pc + 0.04, b = m->qrsOn * m->qrsK; if (b > a) v += p->prSeg * sm((tau - a) / 0.02) * (1 - sm((tau - b + 0.01) / 0.012)); }
    }
    for (int k = 0; k < p->nq; k++) v += p->q[3 * k] * qa * g(tau, p->q[3 * k + 1] * m->qrsK, p->q[3 * k + 2] * m->qrsK);
    if (p->delta != 0.0) { double on = m->qrsOn * m->qrsK; v += p->delta * qa * sm((tau - on) / 0.045) * (1 - sm((tau + 0.004) / 0.035)); }
    double qt = QtOf(m, rr);
    double tp = p->tPos * qt;
    if (p->stJ != 0.0 || p->stT != 0.0) {
        double j = m->jPt * m->qrsK, te = tp + 2.2 * p->tSig * qt;
        double rise = sm((tau - j + 0.014) / 0.022);
        if (rise > 0) {
            double b;
            if (tau <= j) b = p->stJ;
            else if (tau < tp) { double x = (tau - j) / MAX(0.02, tp - j); b = p->stJ + (p->stT - p->stJ) * x + p->stCvx * sin(M_PI * x); }
            else b = p->stT * (1 - sm((tau - tp) / MAX(0.02, te - tp)));
            v += rise * b;
        }
    }
    if (p->jWave != 0.0) v += p->jWave * g(tau, m->jPt * m->qrsK + 0.006, 0.016);
    v += p->tA * g(tau, tp, p->tSig * qt);
    if (p->uA != 0.0) v += p->uA * g(tau, tp + 2.2 * p->tSig * qt + 0.07, 0.045);
    return v;
}

@implementation SLEcgMeasures
- (instancetype)initWithPrMs:(NSNumber *)prMs qrsMs:(NSInteger)qrsMs qtMs:(NSInteger)qtMs qtcMs:(NSInteger)qtcMs axisP:(NSNumber *)axisP
                     axisQrs:(NSInteger)axisQrs axisT:(NSInteger)axisT {
    if ((self = [super init])) { _prMs = prMs; _qrsMs = qrsMs; _qtMs = qtMs; _qtcMs = qtcMs; _axisP = axisP; _axisQrs = axisQrs; _axisT = axisT; }
    return self;
}
@end

@implementation SLEcgReading
- (instancetype)initWithHeadline:(NSString *)headline lines:(NSArray<NSString *> *)lines {
    if ((self = [super init])) { _headline = [headline copy]; _lines = [lines copy] ?: @[]; }
    return self;
}
@end

@implementation SLEcgModel { SLEcgModelC _m; }
- (instancetype)initWithMorph:(SLEcgMorph *)morph model:(const SLEcgModelC *)model {
    if ((self = [super init])) { _morph = morph; _m = *model; }
    return self;
}
- (const SLEcgModelC *)c { return &_m; }
- (double)qrsK { return _m.qrsK; }
- (double)qtK { return _m.qtK; }
- (double)prFixed { return _m.prFixed; }
- (double)qrsOn { return _m.qrsOn; }
- (double)jPt { return _m.jPt; }
- (double)alternans { return _m.alternans; }
- (double)ind:(NSInteger)i tau:(double)tau rr:(double)rr hasP:(BOOL)hasP pr:(double)pr qa:(double)qa pOnly:(BOOL)pOnly {
    return SLEcgModelInd(&_m, (int)i, tau, rr, hasP, pr, qa, pOnly);
}
- (double)lead:(NSInteger)l tau:(double)tau rr:(double)rr hasP:(BOOL)hasP pr:(double)pr {
    NSInteger i = SL12ToInd(l);
    if (i >= 0) return SLEcgModelInd(&_m, (int)i, tau, rr, hasP, pr, 1.0, NO);
    double a = SLEcgModelInd(&_m, 0, tau, rr, hasP, pr, 1.0, NO), b = SLEcgModelInd(&_m, 1, tau, rr, hasP, pr, 1.0, NO);
    if (l == SL12III) return b - a;
    if (l == SL12aVR) return -(a + b) / 2;
    if (l == SL12aVL) return a - b / 2;
    return b - a / 2;
}
// asse del QRS dalle forze dei primi ~60 ms (come fanno gli algoritmi: il ritardo terminale del BBD non sposta l'asse)
static double Area(const SLLeadTpl *p) { double a = 0.0; for (int k = 0; k < p->nq; k++) if (p->q[3 * k + 1] < 0.045) a += p->q[3 * k] * p->q[3 * k + 2]; return a + p->delta * 0.03; }
- (SLEcgMeasures *)measures:(double)rr hasP:(BOOL)hasP pr:(double)pr {
    const SLLeadTpl *ii = &_m.t[1];
    double qt = QtOf(&_m, rr);
    double qtS = -_m.qrsOn * _m.qrsK + (ii->tPos + 2.2 * ii->tSig) * qt;
    double prS = _m.qrsOn * _m.qrsK - PCenter(&_m, rr, pr) + 0.05;
    double aI = Area(&_m.t[0]), aF = Area(&_m.t[1]) - aI / 2;
    double axQ = Deg(atan2(aF * 2 / sqrt(3.0), aI));
    double pI = _m.t[0].pA, pF = _m.t[1].pA - pI / 2;
    double tI = _m.t[0].tA * _m.t[0].tSig, tF = _m.t[1].tA * _m.t[1].tSig - tI / 2;
    return [[SLEcgMeasures alloc] initWithPrMs:(hasP && (pI != 0.0 || _m.t[1].pA != 0.0)) ? @((long)JRound(prS * 1000)) : nil
                                         qrsMs:JRound((_m.jPt - _m.qrsOn) * _m.qrsK * 1000) qtMs:JRound(qtS * 1000)
                                         qtcMs:JRound(qtS / sqrt(MAX(rr, 0.25)) * 1000)
                                         axisP:(hasP && fabs(pI) + fabs(pF) > 0.01) ? @((long)JRound(Deg(atan2(pF * 2 / sqrt(3.0), pI)))) : nil
                                       axisQrs:JRound(axQ) axisT:JRound(Deg(atan2(tF * 2 / sqrt(3.0), tI)))];
}
@end

@implementation SFEcg12

// ST per territorio, mm (0,1 mV) nelle derivazioni indipendenti [I, II, V1, V2, V3, V4, V5, V6]; le altre 4 ne derivano.
// Fonti: Wagner GS et al., AHA/ACCF/HRS Recommendations part VI (Circulation 2009;119:e262); Thygesen K et al., Fourth
// Universal Definition of MI (Eur Heart J 2019;40:237); Byrne RA et al., ESC 2023 ACS (Eur Heart J 2023;44:3720);
// Zimetbaum PJ, Josephson ME, NEJM 2003;348:933 (localizzazione dell'occlusione); Birnbaum Y, NEJM 2003 (aVR).
static const double *STFor(NSString *st) {
    static const double inf[8] = {-0.7, 2.6, 0.0, -0.6, -0.4, 0.0, 0.3, 0.5};
    static const double infpost[8] = {-0.7, 2.6, -1.0, -2.0, -1.6, -0.6, 0.3, 0.6};
    static const double ant[8] = {1.0, -0.6, 1.5, 3.5, 3.5, 2.5, 1.2, 0.5};
    static const double lat[8] = {1.5, 0.2, -0.3, -0.5, 0.0, 0.5, 1.8, 2.0};
    static const double post[8] = {0.2, 0.3, -1.5, -2.5, -2.0, -0.8, 0.0, 0.3};
    static const double nst[8] = {-0.8, -1.2, 0.0, -0.5, -1.2, -2.0, -2.0, -1.5};
    static const double lm[8] = {-1.5, -2.0, 0.8, -0.5, -2.0, -3.0, -3.0, -2.5};
    static const double peri[8] = {1.0, 1.5, 0.0, 1.0, 1.5, 1.5, 1.5, 1.0};
    static const double dew[8] = {-0.5, -1.0, -0.5, -2.0, -2.5, -2.5, -1.5, -1.0};
    static const double wel[8] = {0.0, 0.0, 0.0, 0.5, 0.3, 0.0, 0.0, 0.0};
    if ([st isEqualToString:@"stemi_inferior"]) return inf;
    if ([st isEqualToString:@"stemi_inferoposterior"]) return infpost;
    if ([st isEqualToString:@"stemi_anterior"]) return ant;
    if ([st isEqualToString:@"stemi_lateral"]) return lat;
    if ([st isEqualToString:@"stemi_posterior"]) return post;
    if ([st isEqualToString:@"nstemi_depression"]) return nst;
    if ([st isEqualToString:@"left_main"]) return lm;
    if ([st isEqualToString:@"pericarditis"]) return peri;
    if ([st isEqualToString:@"de_winter"]) return dew;
    if ([st isEqualToString:@"wellens"]) return wel;
    return NULL;
}

static void Normal(SLLeadTpl *a) {
    for (int i = 0; i < SLInd; i++) TInit(&a[i]);
    // I
    a[0].pA = 0.07; TAdd(&a[0], -0.06, -0.026, 0.008); TAdd(&a[0], 0.60, -0.002, 0.010); TAdd(&a[0], -0.10, 0.026, 0.009); a[0].tA = 0.20;
    // II: ESATTAMENTE il complesso del monitor di prima (ecgNarrow, derivazione II)
    a[1].pA = 0.12; TAdd(&a[1], -0.10, -0.028, 0.008); TAdd(&a[1], 1.00, 0.000, 0.010); TAdd(&a[1], -0.25, 0.026, 0.009); a[1].tA = 0.28;
    // V1: P bifasica, rS, T piccola; lieve sopraslivellamento del punto J (normale in V1-V3)
    a[2].pA = 0.05; a[2].pA2 = -0.045; TAdd(&a[2], 0.22, -0.020, 0.009); TAdd(&a[2], -0.95, 0.012, 0.013); a[2].tA = 0.06; a[2].tSig = 0.12; a[2].stJ = 0.03; a[2].stT = 0.02;
    a[3].pA = 0.06; TAdd(&a[3], 0.38, -0.016, 0.010); TAdd(&a[3], -1.45, 0.014, 0.013); a[3].tA = 0.48; a[3].tSig = 0.12; a[3].stJ = 0.06; a[3].stT = 0.05;
    a[4].pA = 0.07; TAdd(&a[4], 0.70, -0.010, 0.010); TAdd(&a[4], -0.95, 0.018, 0.012); a[4].tA = 0.46; a[4].tSig = 0.12; a[4].stJ = 0.05; a[4].stT = 0.04;
    a[5].pA = 0.08; TAdd(&a[5], -0.03, -0.026, 0.007); TAdd(&a[5], 1.30, -0.003, 0.0105); TAdd(&a[5], -0.45, 0.022, 0.010); a[5].tA = 0.45; a[5].tSig = 0.12;
    // V5: ESATTAMENTE il complesso del monitor di prima (ecgNarrow, derivazione V)
    a[6].pA = 0.09; a[6].pSig = 0.024; TAdd(&a[6], -0.08, -0.024, 0.007); TAdd(&a[6], 1.45, 0.002, 0.0105); TAdd(&a[6], -0.18, 0.028, 0.008); a[6].tA = 0.40; a[6].tPos = 0.63; a[6].tSig = 0.12;
    a[7].pA = 0.08; TAdd(&a[7], -0.07, -0.024, 0.007); TAdd(&a[7], 1.15, 0.003, 0.0105); TAdd(&a[7], -0.10, 0.028, 0.008); a[7].tA = 0.30; a[7].tPos = 0.63; a[7].tSig = 0.12;
}

+ (SLEcgModel *)model:(SLEcgMorph *)m {
    static NSMutableDictionary<SLEcgMorph *, SLEcgModel *> *cache;
    static dispatch_once_t o; dispatch_once(&o, ^{ cache = [NSMutableDictionary dictionary]; });
    if (!m) m = [SLEcgMorph NORMAL];
    @synchronized(cache) {
        SLEcgModel *r = cache[m];
        if (!r) { r = [self build:m]; cache[m] = r; }
        return r;
    }
}

+ (SLEcgModel *)build:(SLEcgMorph *)m {
    SLEcgModelC mc; SLLeadTpl *t = mc.t;
    Normal(t);
    double qrsK = 1.0, qtK = 1.0, prFixed = -1.0, qrsOn = -0.042, jPt = 0.046, alt = 0.0;
    if ([m.avBlock isEqualToString:@"first"]) prFixed = (m.prMs > 0 ? m.prMs : 280) / 1000.0;
    NSString *bbb = m.bbb;

    // --- emiblocco anteriore sinistro (asse −45/−60°, qR in I e aVL, rS in II, III, aVF; Elizari MV, Circulation 2007) ---
    if ([bbb isEqualToString:@"lafb"] || [bbb isEqualToString:@"rbbb_lafb"]) {
        TClearQrs(&t[0]); TAdd(&t[0], -0.10, -0.026, 0.008); TAdd(&t[0], 0.80, -0.002, 0.010); TAdd(&t[0], -0.05, 0.026, 0.009);
        TClearQrs(&t[1]); TAdd(&t[1], 0.30, -0.022, 0.009); TAdd(&t[1], -0.58, 0.010, 0.012);
        t[1].tA = 0.18; t[0].tA = 0.22;
    }
    // --- blocco di branca destro (QRS ≥ 120 ms, rSR' in V1-V2, S larga in I, aVL, V5-V6, T secondarie negative in V1-V3;
    //     Surawicz B et al., AHA/ACCF/HRS part III, Circulation 2009;119:e235) ---
    if ([bbb isEqualToString:@"rbbb"] || [bbb isEqualToString:@"rbbb_lafb"]) {
        static const double term[8] = {-0.28, -0.12, 0.80, 0.55, 0.20, -0.20, -0.28, -0.30};
        for (int i = 0; i < SLInd; i++) TAdd(&t[i], term[i], 0.062, 0.019);
        t[2].q[3 * 1] = -0.50; t[2].q[3 * 1 + 1] = 0.008; t[2].q[3 * 1 + 2] = 0.011;
        TScaleNeg(&t[3], 0.65);
        t[2].tA = -0.22; t[3].tA = -0.16; t[4].tA = 0.10;
        t[2].stJ = -0.04; t[2].stT = -0.06; t[3].stJ = -0.03; t[3].stT = -0.05; t[4].stJ = 0.0; t[4].stT = 0.0;
        jPt = 0.095;
    }
    // --- blocco di branca sinistro (QRS ≥ 130-140 ms, niente q settale in I/V5/V6, R larga e intaccata in I, aVL, V5-V6,
    //     QS/rS profonde in V1-V3, ST-T secondarie discordanti; Strauss DG, Am J Cardiol 2011; Surawicz 2009) ---
    if ([bbb isEqualToString:@"lbbb"]) {
        static const double q[8][6] = {{0.62, -0.022, 0.019, 0.80, 0.036, 0.021}, {0.36, -0.022, 0.019, 0.42, 0.036, 0.021},
            {0.10, -0.034, 0.008, -1.50, 0.018, 0.028}, {0.15, -0.032, 0.008, -2.10, 0.020, 0.029},
            {0.20, -0.030, 0.009, -1.70, 0.024, 0.028}, {0.45, -0.018, 0.016, -0.90, 0.040, 0.022},
            {0.85, -0.020, 0.019, 1.00, 0.036, 0.021}, {0.80, -0.020, 0.019, 0.95, 0.036, 0.021}};
        static const double tw[8] = {-0.25, -0.10, 0.35, 0.50, 0.45, 0.15, -0.30, -0.28};
        static const double sj[8] = {-0.06, -0.02, 0.15, 0.25, 0.20, 0.05, -0.10, -0.10};
        static const double stt[8] = {-0.10, -0.04, 0.12, 0.20, 0.15, 0.04, -0.14, -0.14};
        for (int i = 0; i < SLInd; i++) {
            TClearQrs(&t[i]); TAdd(&t[i], q[i][0], q[i][1], q[i][2]); TAdd(&t[i], q[i][3], q[i][4], q[i][5]);
            t[i].tA = tw[i]; t[i].stJ = sj[i]; t[i].stT = stt[i];
        }
        qrsOn = -0.058; jPt = 0.096;
    }
    // --- preeccitazione (WPW, via accessoria laterale sinistra, la più frequente): PR < 120 ms, onda delta, QRS > 110 ms,
    //     R dominante in V1, delta negativa in I/aVL (pseudo-onda Q); ESC 2019 SVT (Brugada J, Eur Heart J 2020;41:655) ---
    if ([m has:@"wpw"]) {
        static const double d[8] = {-0.12, 0.22, 0.30, 0.35, 0.32, 0.30, 0.25, 0.20};
        for (int i = 0; i < SLInd; i++) t[i].delta = d[i];
        TAdd(&t[2], 0.40, -0.006, 0.011); TScaleNeg(&t[2], 0.55); TScaleNeg(&t[3], 0.75);
        t[0].tA = -0.04;
        prFixed = 0.10; qrsOn = -0.085;
    }
    // --- ipertrofia ventricolare sinistra (Sokolow-Lyon SV1 + RV5/V6 ≥ 3,5 mV; Cornell; strain: ST discendente e T
    //     asimmetriche negative in I, aVL, V5-V6; Hancock EW et al., AHA/ACCF/HRS part V, Circulation 2009;119:e251) ---
    if ([m has:@"lvh"]) {
        TScaleNeg(&t[2], 1.8); TScaleNeg(&t[3], 1.7); TScaleNeg(&t[4], 1.5);
        TScalePos(&t[5], 1.3); TScalePos(&t[6], 1.65); TScalePos(&t[7], 1.75); TScalePos(&t[0], 1.5); TScalePos(&t[1], 1.1);
        qrsK *= 1.1;
        if (![bbb isEqualToString:@"lbbb"]) {
            t[6].stJ = -0.07; t[6].stT = -0.15; t[6].tA = -0.28; t[7].stJ = -0.07; t[7].stT = -0.14; t[7].tA = -0.24;
            t[0].stJ = -0.04; t[0].stT = -0.08; t[0].tA = -0.15; t[1].tA *= 0.4;
            t[2].stJ += 0.08; t[2].stT += 0.08; t[2].tA += 0.15; t[3].stJ += 0.08; t[3].stT += 0.06;
        }
    }
    // --- embolia polmonare: S1Q3T3, T negative V1-V4, ritardo destro (r' in V1); Konstantinides SV et al., ESC 2019 PE;
    //     Shopp JD et al., Ann Emerg Med 2015 (inversione T anteriore) ---
    if ([m has:@"pe"]) {
        t[0].q[0] = 0.06; TAdd(&t[0], -0.25, 0.034, 0.012); t[0].tA = 0.25; t[1].tA = 0.12;
        if ([bbb isEqualToString:@"none"] || [bbb isEqualToString:@"lafb"]) TAdd(&t[2], 0.22, 0.045, 0.012);
        t[2].tA = -0.15; t[3].tA = -0.25; t[4].tA = -0.18; t[5].tA = -0.08;
    }
    // --- Brugada tipo 1: ST a tenda (coved) ≥ 2 mm in V1-V2 che scende in una T negativa; Antzelevitch C et al., J-wave
    //     syndromes expert consensus, Heart Rhythm 2016;13:e295 ---
    if ([m has:@"brugada"]) {
        TScaleNeg(&t[2], 0.5); t[2].stJ = 0.30; t[2].stT = 0.02; t[2].jWave = 0.12; t[2].tA = -0.20;
        t[3].stJ = 0.25; t[3].stT = 0.02; t[3].jWave = 0.10; t[3].tA = -0.12;
        t[4].stJ = 0.06; t[4].stT = 0.04;
    }
    // --- ipotermia: onda J di Osborn, intervalli allungati; Mattu A et al., Am J Emerg Med 2002;20:314 ---
    if ([m has:@"hypothermia"]) {
        static const double j[8] = {0.10, 0.20, 0.02, 0.08, 0.15, 0.25, 0.25, 0.20};
        for (int i = 0; i < SLInd; i++) t[i].jWave += j[i];
        qtK *= 1.15; qrsK *= 1.1; if (prFixed < 0) prFixed = 0.22;
    }

    // --- ST per territorio (con T iperacute e lieve perdita di R nei sopraslivellamenti) ---
    const double *stArr = STFor(m.st);
    if (stArr) {
        // scala: st_mm = mm nella derivazione più alterata fra le 12
        double maxAbs = 0; for (int l = 0; l < 12; l++) maxAbs = MAX(maxAbs, fabs(SL12FromInd(stArr, l)));
        double k = (m.stMm > 0 && maxAbs > 0) ? m.stMm / maxAbs : 1.0;
        NSString *st = m.st;
        for (int i = 0; i < SLInd; i++) {
            double e = stArr[i] * 0.1 * k;
            SLLeadTpl *p = &t[i];
            if ([st isEqualToString:@"pericarditis"]) { p->stJ += 0.8 * e; p->stT += e; }                                  // concavo, senza speculari
            else if ([st isEqualToString:@"de_winter"]) { p->stJ += e; if (i >= 3 && i <= 5) p->tA += 0.45 * k; else if (i >= 2) p->tA += 0.2 * k; }  // ST ascendente, T alte
            else if ([st isEqualToString:@"wellens"]) { p->stJ += e; p->stT += 0.5 * e; }
            else {
                if (e > 0) { p->stJ += e; p->stT += 0.9 * e; p->stCvx += 0.25 * e; p->tA += 0.6 * e; TScalePos(p, MAX(0.7, 1 - 0.9 * e)); }
                else { p->stJ += e; p->stT += e; p->tA += 0.35 * e; }                                                       // orizzontale, T più piatte
            }
        }
        if ([st isEqualToString:@"pericarditis"]) {
            static const double pr[8] = {-0.03, -0.08, 0.02, -0.05, -0.05, -0.05, -0.05, -0.04};   // PR sottoslivellato (in aVR sopra)
            for (int i = 0; i < SLInd; i++) t[i].prSeg = pr[i] * k;
        }
        if ([st isEqualToString:@"stemi_posterior"] || [st isEqualToString:@"stemi_inferoposterior"]) {
            // perdita delle forze posteriori: R alta e larga in V1-V2, T positive alte (immagine speculare di Q e ST posteriori)
            TAdd(&t[2], 0.60, 0.002, 0.013); TScaleNeg(&t[2], 0.45); TAdd(&t[3], 0.70, 0.002, 0.013); TScaleNeg(&t[3], 0.6);
            t[2].tA = 0.25; t[3].tA = 0.55; t[4].tA = 0.50;
        }
        if ([st isEqualToString:@"wellens"]) {
            // tipo B (75%): T negative profonde e simmetriche in V2-V3 (anche V1, V4), R conservata, ST isoelettrico
            t[2].tA = -0.15; t[3].tA = -0.55; t[4].tA = -0.50; t[5].tA = -0.30; t[6].tA = 0.05;
            for (int i = 2; i <= 5; i++) t[i].tSig = 0.09;
        }
    }

    // --- elettroliti e QT ---
    if ([m has:@"hyperkalemia"]) {
        // K ~6,5-7,5: T alte, strette e appuntite, P più piccole, PR e QRS un po' più lunghi (Mattu A, Am J Emerg Med 2000;18:721;
        // Littmann L, Gibbs MA, J Electrocardiol 2018 per l'iperkaliemia in emergenza)
        for (int i = 0; i < SLInd; i++) { SLLeadTpl *p = &t[i]; p->tA = p->tA > 0 ? p->tA * 2.4 + 0.05 : p->tA * 1.3; p->tSig *= 0.55; p->tPos *= 0.93; p->pA *= 0.5; p->pA2 *= 0.5; }
        qrsK *= 1.15; if (prFixed < 0) prFixed = 0.20; else prFixed += 0.03;
    }
    if ([m has:@"hyperkalemia_severe"]) {
        // K > 8: P assenti, QRS molto largo che si fonde con la T (verso l'onda sinusoidale), bradicardia
        for (int i = 0; i < SLInd; i++) { SLLeadTpl *p = &t[i]; p->tA = p->tA > 0 ? p->tA * 1.8 + 0.10 : p->tA * 1.2 - 0.05; p->tSig *= 0.9; p->pA = 0.0; p->pA2 = 0.0; TScaleAll(p, 0.8); p->stJ *= 0.5; p->stT *= 0.5; }
        qrsK *= 2.1;
    }
    if ([m has:@"hypokalemia"]) {
        // T appiattite, ST lievemente sottoslivellato, onde U evidenti (V2-V3), QU lungo (Diercks DB et al., J Emerg Med 2004)
        for (int i = 0; i < SLInd; i++) {
            SLLeadTpl *p = &t[i];
            double t0 = p->tA;
            p->uA = (i == 3 || i == 4) ? 0.22 : MAX(0.04, 0.35 * fabs(t0));
            if (t0 > 0.1) { p->tA = t0 * 0.3; p->stJ -= 0.05; p->stT -= 0.06; }
        }
    }
    if ([m has:@"long_qt"]) { qtK *= 1.38; for (int i = 0; i < SLInd; i++) t[i].tSig *= 1.15; }      // QTc ~520 ms (Schwartz PJ, ESC 2022 VA)
    if ([m has:@"low_voltage"]) { for (int i = 0; i < SLInd; i++) { SLLeadTpl *p = &t[i]; TScaleAll(p, 0.33); p->delta *= 0.33; p->tA *= 0.5; p->pA *= 0.8; p->pA2 *= 0.8; } alt = 0.22; }
    mc.qrsK = qrsK; mc.qtK = qtK; mc.prFixed = prFixed; mc.qrsOn = qrsOn; mc.jPt = jPt; mc.alternans = alt;
    return [[SLEcgModel alloc] initWithMorph:m model:&mc];
}

// MARK: - interpretazione automatica (sobria, come i dispositivi; non sempre «la risposta giusta»: vedi ECG_12D.md)

+ (SLEcgReading *)interpret:(SLEcgMorph *)m rhythm:(NSString *)rhythm hr:(NSInteger)hr atrial:(NSInteger)atrial avActive:(BOOL)avActive
                      paced:(BOOL)paced meas:(SLEcgMeasures *)meas {
    NSMutableArray<NSString *> *l = [NSMutableArray array];
    if (!m.interpretation) return [[SLEcgReading alloc] initWithHeadline:nil lines:@[@"Interpretazione automatica non attiva"]];
    NSString *head = nil;
    if (paced) [l addObject:@"Ritmo da pacemaker (stimolazione ventricolare)"];
    else if ([rhythm isEqualToString:SLRhythmVentricularFib]) [l addObject:@"Fibrillazione ventricolare"];
    else if ([rhythm isEqualToString:SLRhythmAsystole]) [l addObject:avActive ? @"Asistolia ventricolare (solo onde P)" : @"Asistolia"];
    else if ([rhythm isEqualToString:SLRhythmVentricularTachy] || [rhythm isEqualToString:SLRhythmVentricularTachyPulse]) [l addObject:@"Tachicardia a complessi larghi (tachicardia ventricolare)"];
    else if ([rhythm isEqualToString:SLRhythmPEA]) [l addObject:@"Ritmo a complessi larghi"];
    // 05/12 aritmie nuove (interpretazione sobria, come i dispositivi)
    else if ([rhythm isEqualToString:SLRhythmTorsades]) [l addObject:@"Tachicardia ventricolare polimorfa (torsione di punta?)"];
    else if ([rhythm isEqualToString:SLRhythmSVT]) [l addObject:@"Tachicardia regolare a complessi stretti, onde P non visibili (TPSV?)"];
    else if ([rhythm isEqualToString:SLRhythmAtrialFlutter]) [l addObject:hr >= 130 && hr <= 170 ? @"Flutter atriale con conduzione 2:1"
        : (hr < 90 ? @"Flutter atriale con conduzione 4:1 o variabile" : @"Flutter atriale con conduzione variabile")];
    else if ([rhythm isEqualToString:SLRhythmAtrialFibrillation]) [l addObject:avActive ? @"Fibrillazione atriale con blocco AV completo e ritmo di scappamento"
        : (hr > 100 ? @"Fibrillazione atriale con risposta ventricolare rapida" : (hr < 60 ? @"Fibrillazione atriale con risposta ventricolare lenta" : @"Fibrillazione atriale"))];
    else {
        NSInteger a = avActive ? atrial : hr;
        if ([m has:@"hyperkalemia_severe"]) [l addObject:@"Ritmo regolare a QRS largo, onde P non visibili"];
        else [l addObject:a > 100 ? @"Tachicardia sinusale" : (a < 60 ? @"Bradicardia sinusale" : @"Ritmo sinusale")];
        if (avActive || [m.avBlock isEqualToString:@"first"]) {
            NSString *av = m.avBlock;
            if ([av isEqualToString:@"first"]) [l addObject:@"Blocco AV di 1° grado"];
            else if ([av isEqualToString:@"mobitz1"]) [l addObject:@"Blocco AV di 2° grado tipo Mobitz I (Wenckebach)"];
            else if ([av isEqualToString:@"mobitz2"]) [l addObject:@"Blocco AV di 2° grado tipo Mobitz II"];
            else if ([av isEqualToString:@"2to1"]) [l addObject:@"Blocco AV di 2° grado con conduzione 2:1"];
            else if ([av isEqualToString:@"high_grade"]) [l addObject:@"Blocco AV avanzato (conduzione 3:1)"];
            else if ([av isEqualToString:@"third"]) [l addObject:[@"Blocco AV completo (3° grado), " stringByAppendingString:[m.escape isEqualToString:@"junctional"] ? @"ritmo di scappamento giunzionale" : @"ritmo di scappamento ventricolare"]];
        }
    }
    BOOL sinusF = [rhythm isEqualToString:SLRhythmSinus] || [rhythm isEqualToString:SLRhythmSinusTachycardia] || [rhythm isEqualToString:SLRhythmSinusBradycardia];
    BOOL conducted = !paced && (sinusF || [rhythm isEqualToString:SLRhythmAtrialFibrillation] || [rhythm isEqualToString:SLRhythmSVT] ||
                                [rhythm isEqualToString:SLRhythmAtrialFlutter]) &&
                     !([m.avBlock isEqualToString:@"third"] && avActive && [m.escape isEqualToString:@"ventricular"]);
    if (conducted) {
        NSString *b = m.bbb;
        if ([b isEqualToString:@"rbbb"]) [l addObject:@"Blocco di branca destro completo"];
        else if ([b isEqualToString:@"lbbb"]) [l addObject:@"Blocco di branca sinistro completo"];
        else if ([b isEqualToString:@"lafb"]) [l addObject:@"Emiblocco anteriore sinistro"];
        else if ([b isEqualToString:@"rbbb_lafb"]) [l addObject:@"Blocco bifascicolare: blocco di branca destro + emiblocco anteriore sinistro"];
        if ([m has:@"wpw"]) [l addObject:@"Preeccitazione ventricolare (pattern WPW): PR corto, onda delta"];
        if ([m has:@"lvh"]) [l addObject:@"Ipertrofia ventricolare sinistra con alterazioni della ripolarizzazione"];
        if ([m has:@"low_voltage"]) [l addObject:@"Bassi voltaggi del QRS, alternanza elettrica"];
        if (meas && ![b isEqualToString:@"lafb"] && ![b isEqualToString:@"rbbb_lafb"]) {
            if (meas.axisQrs < -30 && meas.axisQrs > -90) [l addObject:@"Deviazione assiale sinistra"];
            else if (meas.axisQrs > 100 && meas.axisQrs <= 180) [l addObject:@"Deviazione assiale destra"];
        }
        NSString *st = m.st;
        if ([st isEqualToString:@"stemi_inferior"]) { head = @"*** STEMI ACUTO ***"; [l addObject:@"Sopraslivellamento ST in II, III, aVF; sottoslivellamento speculare in I, aVL"]; [l addObject:@"Infarto acuto inferiore"]; }
        else if ([st isEqualToString:@"stemi_inferoposterior"]) { head = @"*** STEMI ACUTO ***"; [l addObject:@"Sopraslivellamento ST in II, III, aVF; sottoslivellamento ST in V1-V3"]; [l addObject:@"Infarto acuto inferiore, probabile estensione posteriore"]; }
        else if ([st isEqualToString:@"stemi_anterior"]) { head = @"*** STEMI ACUTO ***"; [l addObject:@"Sopraslivellamento ST in V1-V5, I, aVL; sottoslivellamento speculare in II, III, aVF"]; [l addObject:@"Infarto acuto anteriore esteso"]; }
        else if ([st isEqualToString:@"stemi_lateral"]) { head = @"*** STEMI ACUTO ***"; [l addObject:@"Sopraslivellamento ST in I, aVL, V5, V6; sottoslivellamento speculare in III, aVF"]; [l addObject:@"Infarto acuto laterale"]; }
        // come molti algoritmi veri: il posteriore isolato e il de Winter NON sono segnalati come STEMI
        else if ([st isEqualToString:@"stemi_posterior"]) { [l addObject:@"Sottoslivellamento ST in V1-V3, onda R alta in V1-V2"]; [l addObject:@"Considerare ischemia anteriore"]; }
        else if ([st isEqualToString:@"de_winter"]) { [l addObject:@"Sottoslivellamento ST ascendente in V1-V6 con onde T alte; sopraslivellamento ST in aVR"]; [l addObject:@"Considerare ischemia anteriore"]; }
        else if ([st isEqualToString:@"nstemi_depression"]) { [l addObject:@"Sottoslivellamento ST orizzontale in V3-V6, I, II, aVF"]; [l addObject:@"Considerare ischemia subendocardica"]; }
        else if ([st isEqualToString:@"left_main"]) { [l addObject:@"Sottoslivellamento ST diffuso, sopraslivellamento ST in aVR"]; [l addObject:@"Considerare ischemia diffusa (tronco comune / multivasale)"]; }
        else if ([st isEqualToString:@"wellens"]) { [l addObject:@"Onde T negative profonde in V2-V3"]; [l addObject:@"Considerare ischemia anteriore"]; }
        else if ([st isEqualToString:@"pericarditis"]) { [l addObject:@"Sopraslivellamento ST diffuso, sottoslivellamento del tratto PR"]; [l addObject:@"Considerare pericardite acuta"]; }
        if ([m has:@"hyperkalemia"]) [l addObject:@"Onde T alte e appuntite: considerare iperkaliemia"];
        if ([m has:@"hyperkalemia_severe"]) [l addObject:@"QRS molto largo, onde P assenti, T appuntite: considerare iperkaliemia grave"];
        if ([m has:@"hypokalemia"]) [l addObject:@"Onde T appiattite, onde U evidenti: considerare ipokaliemia"];
        if ([m has:@"long_qt"] && meas) [l addObject:[NSString stringWithFormat:@"QT lungo (QTc %ld ms)", (long)meas.qtcMs]];
        if ([m has:@"brugada"]) [l addObject:@"Sopraslivellamento ST a tenda in V1-V2: pattern di Brugada tipo 1"];
        if ([m has:@"pe"]) [l addObject:@"Pattern S1Q3T3, onde T negative in V1-V4: considerare sovraccarico ventricolare destro"];
        if ([m has:@"hypothermia"]) [l addObject:@"Onde J (di Osborn), intervalli allungati: considerare ipotermia"];
    }
    BOOL normal = l.count == 1 && [l[0] isEqualToString:@"Ritmo sinusale"];
    [l addObject:normal ? @"ECG normale" : @"ECG anormale"];
    [l addObject:@"Referto non confermato"];
    return [[SLEcgReading alloc] initWithHeadline:head lines:l];
}
@end
