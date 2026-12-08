// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-state/src/main/kotlin/it/simulafranz/core/SFRhythmOnset.kt (cuore Android) — back-port 04/12/2026
// Il piano si costruisce una volta per cambio di ritmo (non per campione): qui le allocazioni vanno bene. I battiti finiscono in
// un array C dentro il piano (SLOnsetBeat è una struct) perché il motore li legge sul thread di disegno.
#import "SFRhythmOnset.h"
#import "SimulationState.h"
#import "SFRandom.h"
#include <math.h>

static inline NSInteger SFOnRound(double d) { return (NSInteger)(d < 0 ? -floor(-d + 0.5) : floor(d + 0.5)); }   // = SLLround

// MARK: - fasi, azioni, piano

@implementation SLOnsetPhase
- (instancetype)initWithAt:(double)at name:(NSString *)name label:(NSString *)label native:(BOOL)native bg:(NSInteger)bg {
    if ((self = [super init])) { _at = at; _name = [name copy]; _label = [label copy]; _native = native; _bg = bg; }
    return self;
}
@end

@implementation SLOnsetAction
- (instancetype)initWithAt:(double)at key:(NSString *)key to:(NSInteger)to dur:(double)dur {
    if ((self = [super init])) { _at = at; _key = [key copy]; _to = to; _dur = dur; }
    return self;
}
@end

#define SL_ONSET_MAX_PHASES 8
@implementation SLOnsetPlan {
    NSData *_beatData;
    double _phAt[SL_ONSET_MAX_PHASES]; NSInteger _phBg[SL_ONSET_MAX_PHASES]; BOOL _phNative[SL_ONSET_MAX_PHASES]; NSInteger _phN;
}
- (instancetype)initWithId:(NSInteger)id_ from:(NSString *)from to:(NSString *)to variant:(NSString *)variant text:(NSString *)text
                  duration:(double)duration anchor:(BOOL)anchor phases:(NSArray<SLOnsetPhase *> *)phases
                     beats:(const SLOnsetBeat *)beats beatCount:(NSInteger)beatCount actions:(NSArray<SLOnsetAction *> *)actions
                 vfAmpFrom:(double)vfAmpFrom vfAmpTo:(double)vfAmpTo vfFreqFrom:(double)vfFreqFrom vfFreqTo:(double)vfFreqTo
               roscHrStart:(NSInteger)roscHrStart {
    if ((self = [super init])) {
        _id_ = id_; _from = [from copy]; _to = [to copy]; _variant = [variant copy]; _text = [text copy]; _duration = duration; _anchor = anchor;
        _phases = [phases copy] ?: @[]; _actions = [actions copy] ?: @[];
        _beatData = [NSData dataWithBytes:beats length:(NSUInteger)MAX(0, beatCount) * sizeof(SLOnsetBeat)];
        _beatCount = MAX(0, beatCount);
        _vfAmpFrom = vfAmpFrom; _vfAmpTo = vfAmpTo; _vfFreqFrom = vfFreqFrom; _vfFreqTo = vfFreqTo; _roscHrStart = roscHrStart;
        _phN = MIN((NSInteger)_phases.count, SL_ONSET_MAX_PHASES);
        for (NSInteger i = 0; i < _phN; i++) { SLOnsetPhase *p = _phases[i]; _phAt[i] = p.at; _phBg[i] = p.bg; _phNative[i] = p.native; }
    }
    return self;
}
- (const SLOnsetBeat *)beats { return (const SLOnsetBeat *)_beatData.bytes; }
- (NSInteger)phaseIndexAt:(double)off {
    NSInteger k = 0;
    for (NSInteger i = 0; i < _phN; i++) if (off >= _phAt[i]) k = i;
    return k;
}
- (SLOnsetPhase *)phaseAt:(double)off { return _phases.count ? _phases[(NSUInteger)[self phaseIndexAt:off]] : nil; }
- (NSInteger)phaseBgAt:(double)off { return _phN ? _phBg[[self phaseIndexAt:off]] : SLOnsetBgFrom; }
- (BOOL)phaseNativeAt:(double)off { return _phN ? _phNative[[self phaseIndexAt:off]] : NO; }
- (double)vfAmpAt:(double)off {
    if (_vfAmpFrom < 0) return -1.0;
    double x = MAX(0.0, MIN(1.0, off / _duration));
    return _vfAmpFrom * pow(_vfAmpTo / _vfAmpFrom, x);
}
- (double)vfFreqAt:(double)off {
    double x = MAX(0.0, MIN(1.0, off / _duration));
    return _vfFreqFrom + (_vfFreqTo - _vfFreqFrom) * x;
}
@end

NSString *SLVfAmplitudeClass(double mv) { return mv >= 0.5 ? @"coarse" : (mv >= 0.2 ? @"medium" : @"fine"); }

// MARK: - costruttore di sequenze (tiene il tempo e l'intervallo dal battito prima)

typedef struct { SLOnsetBeat *b; NSInteger n, cap; double t, last; BOOL perfused; } SLSeq;
static void SQInit(SLSeq *q, BOOL perfused) { q->n = 0; q->cap = 32; q->b = malloc(sizeof(SLOnsetBeat) * (size_t)q->cap); q->t = 0.0; q->last = -1.0; q->perfused = perfused; }
static void SQFree(SLSeq *q) { free(q->b); q->b = NULL; }
static void SQPush(SLSeq *q, SLOnsetBeat x) {
    if (q->n >= q->cap) { q->cap *= 2; q->b = realloc(q->b, sizeof(SLOnsetBeat) * (size_t)q->cap); }
    q->b[q->n++] = x;
}
static void SQAddFull(SLSeq *q, double at, NSInteger kind, BOOL perf, double amp, double widen, double pol, BOOL hasP) {
    double rr = q->last < 0 ? 1.0 : MAX(0.15, at - q->last);
    SLOnsetBeat x = { at, kind, rr, perf, amp, widen, pol, hasP };
    SQPush(q, x); q->last = at; q->t = at;
}
// add(at, kind) con i valori di serie (perf = quello della sequenza, amp 1, widen 0, pol 1, hasP true)
#define ADD(q, at, kind) SQAddFull(q, at, kind, (q)->perfused, 1.0, 0.0, 1.0, YES)
// onda P non condotta: non conta come battito (rr resta quello del QRS)
static void SQP(SLSeq *q, double at) { SLOnsetBeat x = { at, SLBeatPOnly, 1.0, NO, 1.0, 0.0, 1.0, YES }; SQPush(q, x); }
// sortedBy { it.at } (stabile)
static void SQSort(SLSeq *q) {
    for (NSInteger i = 1; i < q->n; i++) {
        SLOnsetBeat x = q->b[i]; NSInteger j = i - 1;
        while (j >= 0 && q->b[j].at > x.at) { q->b[j + 1] = q->b[j]; j--; }
        q->b[j + 1] = x;
    }
}

static double R(SFRandom *rnd, double lo, double hi) { return lo + (hi - lo) * SFRandomNextDouble(rnd); }

static SLOnsetPhase *PH(double at, NSString *name, NSString *label, BOOL native, NSInteger bg) {
    return [[SLOnsetPhase alloc] initWithAt:at name:name label:label native:native bg:bg];
}
static SLOnsetAction *ACT(double at, NSString *key, NSInteger to, double dur) { return [[SLOnsetAction alloc] initWithAt:at key:key to:to dur:dur]; }

static SLOnsetPlan *PLAN(NSInteger id_, NSString *from, NSString *to, NSString *variant, NSString *text, double duration, BOOL anchor,
                         NSArray *phases, SLSeq *q, NSArray *actions, double vfAmpFrom, double vfAmpTo, double vfFreqFrom, double vfFreqTo, NSInteger roscHrStart) {
    SLOnsetPlan *p = [[SLOnsetPlan alloc] initWithId:id_ from:from to:to variant:variant text:text duration:duration anchor:anchor phases:phases
                                               beats:q ? q->b : NULL beatCount:q ? q->n : 0 actions:actions
                                           vfAmpFrom:vfAmpFrom vfAmpTo:vfAmpTo vfFreqFrom:vfFreqFrom vfFreqTo:vfFreqTo roscHrStart:roscHrStart];
    if (q) SQFree(q);
    return p;
}
#define PLAN0(id_, from, to, variant, text, duration, anchor, phases, q, actions) \
    PLAN(id_, from, to, variant, text, duration, anchor, phases, q, actions, -1.0, -1.0, 1.0, 1.0, 0)

// String.hashCode() di Java (UTF-16, a 32 bit con segno)
static int32_t SLJavaHash(NSString *s) {
    uint32_t h = 0; NSUInteger n = s.length;
    for (NSUInteger i = 0; i < n; i++) h = 31u * h + (uint32_t)[s characterAtIndex:i];
    return (int32_t)h;
}

@implementation SFRhythmOnset

+ (BOOL)isSinusFamily:(NSString *)r {
    return [r isEqualToString:SLRhythmSinus] || [r isEqualToString:SLRhythmSinusTachycardia] || [r isEqualToString:SLRhythmSinusBradycardia];
}
static BOOL isVT(NSString *r) { return [r isEqualToString:SLRhythmVentricularTachy] || [r isEqualToString:SLRhythmVentricularTachyPulse]; }

static BOOL isSVT(NSString *r) { return [r isEqualToString:SLRhythmSVT]; }
static BOOL isFlutter(NSString *r) { return [r isEqualToString:SLRhythmAtrialFlutter]; }
static BOOL isTdP(NSString *r) { return [r isEqualToString:SLRhythmTorsades]; }

static NSInteger nativeKind(NSString *from) {
    if (isSVT(from)) return SLBeatSVT;                                            // 05/12
    if (isFlutter(from)) return SLBeatNarrow;
    if (isTdP(from)) return SLBeatPolyVT;
    if ([from isEqualToString:SLRhythmAtrialFibrillation]) return SLBeatNarrow;
    if (isVT(from)) return SLBeatVT;
    if ([from isEqualToString:SLRhythmPEA]) return SLBeatPEA;
    return SLBeatSinus;
}

// MARK: - 05/12 aritmie nuove: TPSV, flutter atriale, torsione di punta (fonti: ADENOSINA_TPSV_FLUTTER.md)

// torsione di punta: l'asse ruota attorno alla linea di base (~12 complessi per giro), il complesso non si annulla mai del tutto
static double TdPPol(NSInteger n) {
    double c = cos(2 * M_PI * n / 12.0 + 0.35 * sin(n * 0.37));
    return c >= 0 ? MAX(0.22, c) : MIN(-0.22, c);
}
static void ADDTdP(SLSeq *q, double at, NSInteger n) { double p = TdPPol(n); SQAddFull(q, at, SLBeatPolyVT, NO, 1.15, 0.0, p, YES); }

// TPSV da rientro nodale (forma comune lenta-veloce): un'extrasistole atriale condotta con PR lungo (via lenta) la avvia di colpo
static SLOnsetPlan *sinusToSvt(NSInteger id_, NSString *from, double rr0, SFRandom *rnd) {
    SLSeq qq; SLSeq *q = &qq; SQInit(q, YES);
    ADD(q, 0.0, SLBeatSinus);
    if (rr0 < 1.0) ADD(q, rr0, SLBeatSinus);
    double cl = 60.0 / R(rnd, 170, 190);
    NSString *variant = @"pac_then_svt", *text = @"Extrasistole atriale con PR lungo: la TPSV parte di colpo";
    if (SFRandomNextDouble(rnd) >= 0.6) {
        variant = @"pac_pac_then_svt";
        ADD(q, q->t + rr0 * 0.62, SLBeatPAC);
        ADD(q, q->t + rr0 * 1.10, SLBeatSinus);
        text = @"Un'extrasistole atriale isolata, poi un'altra con PR lungo avvia la TPSV";
    }
    double pac = q->t + rr0 * R(rnd, 0.55, 0.65);
    ADD(q, pac, SLBeatPAC);
    ADD(q, pac + cl * 1.15, SLBeatSVT);                                          // primo ciclo un po' più lungo (via lenta)
    for (int k = 0; k < 3; k++) ADD(q, q->t + cl, SLBeatSVT);
    NSArray *ph = @[PH(0.0, @"ectopy", @"Extrasistole atriale", NO, SLOnsetBgFrom),
                    PH(pac + 0.05, @"svt_start", @"Inizio della TPSV", NO, SLOnsetBgFrom)];
    return PLAN0(id_, from, SLRhythmSVT, variant, text, q->t + cl * 0.95, YES, ph, q, @[]);
}

// flutter atriale da ritmo sinusale: extrasistoli atriali (spesso a salve), poi il macrorientro atriale
static SLOnsetPlan *sinusToFlutter(NSInteger id_, NSString *from, double rr0, SFRandom *rnd) {
    SLSeq qq; SLSeq *q = &qq; SQInit(q, YES);
    ADD(q, 0.0, SLBeatSinus);
    if (rr0 < 1.0) ADD(q, rr0, SLBeatSinus);
    ADD(q, q->t + rr0 * 0.60, SLBeatPAC);
    ADD(q, q->t + rr0 * 1.08, SLBeatSinus);
    int n = 1 + SFRandomNextInt(rnd, 2);
    for (int k = 0; k < n; k++) SQAddFull(q, q->t + (k == 0 ? rr0 * 0.55 : R(rnd, 0.34, 0.42)), SLBeatPAC, q->perfused, 0.95, 0.0, 1.0, YES);
    NSArray *ph = @[PH(0.0, @"ectopy", @"Extrasistoli atriali", NO, SLOnsetBgFrom),
                    PH(q->t - 0.05, @"flutter_start", @"Inizio del flutter", NO, SLOnsetBgFrom)];
    return PLAN0(id_, from, SLRhythmAtrialFlutter, @"pac_then_flutter", @"Extrasistoli atriali, poi il flutter atriale", q->t + 0.40, YES, ph, q, @[]);
}

// torsione di punta da un ritmo con polso: sequenza corto-lungo-corto (extrasistole, pausa compensatoria, battito con QT
// lungo, extrasistole sulla T) che innesca la TV polimorfa con l'asse che ruota
static SLOnsetPlan *pulsedToTdP(NSInteger id_, NSString *from, double rr0, SFRandom *rnd) {
    NSInteger nk = nativeKind(from); SLSeq qq; SLSeq *q = &qq; SQInit(q, YES);
    ADD(q, 0.0, nk);
    ADD(q, rr0, nk);
    SQAddFull(q, q->t + MAX(0.40, rr0 * 0.6), SLBeatPVC, q->perfused, 1.0, 0.0, 1.0, YES);       // corto
    ADD(q, q->t + MAX(1.0, rr0 * 1.6), nk);                                                     // lungo (pausa)
    double qt = 0.50 * sqrt(MIN(MAX(q->t - q->b[q->n - 2].at, 0.5), 2.0));                      // QT lungo dopo la pausa
    double trig = q->t + qt * R(rnd, 0.85, 0.95);
    ADDTdP(q, trig, 0);                                                                         // corto: R su T
    double cl = 60.0 / R(rnd, 215, 240);
    for (int k = 1; k < 5; k++) ADDTdP(q, q->t + cl * R(rnd, 0.92, 1.08), k);
    NSArray *ph = @[PH(0.0, @"short_long", @"Extrasistole e pausa (corto-lungo)", NO, SLOnsetBgFrom),
                    PH(trig - 0.05, @"tdp_start", @"R su T: inizia la torsione di punta", NO, SLOnsetBgFrom)];
    return PLAN0(id_, from, SLRhythmTorsades, @"short_long_short", @"Sequenza corto-lungo-corto: extrasistole, pausa, R su T, torsione di punta",
                 q->t + cl * 0.95, YES, ph, q, @[]);
}

// la torsione degenera in FV: il ciclo si accorcia e i complessi si fanno più piccoli e disorganizzati
static SLOnsetPlan *tdpToVf(NSInteger id_, double rr0, SFRandom *rnd) {
    SLSeq qq; SLSeq *q = &qq; SQInit(q, NO);
    ADDTdP(q, 0.0, 0);
    double cl = MIN(rr0, 0.28); int n = 8 + SFRandomNextInt(rnd, 5);
    for (int k = 1; k <= n; k++) { cl = MAX(0.19, cl * 0.95);
        SQAddFull(q, q->t + cl, SLBeatPolyVT, NO, MAX(0.45, 1.1 - 0.06 * k), 0.0, TdPPol(k * 2), YES); }
    NSArray *ph = @[PH(0.0, @"tdp_fast", @"La torsione accelera e si disorganizza", NO, SLOnsetBgFrom)];
    return PLAN0(id_, SLRhythmTorsades, SLRhythmVentricularFib, @"tdp_to_vf", @"La torsione di punta accelera e degenera in FV", q->t + cl * 0.6, YES, ph, q, @[]);
}

// fine di TPSV, flutter o torsione: l'ultimo complesso, una pausa (recupero del seno), poi il ritmo nuovo
static SLOnsetPlan *terminationNew(NSInteger id_, NSString *from, NSString *to, SFRandom *rnd) {
    SLSeq qq; SLSeq *q = &qq; SQInit(q, !isTdP(from));
    if (isTdP(from)) ADDTdP(q, 0.0, 0); else ADD(q, 0.0, nativeKind(from));
    double pause = isFlutter(from) ? R(rnd, 1.3, 2.4) : (isSVT(from) ? R(rnd, 1.0, 2.0) : R(rnd, 1.0, 1.8));
    NSString *text = isSVT(from) ? @"La TPSV si interrompe di colpo: breve pausa, poi il ritmo nuovo"
                   : (isFlutter(from) ? @"Il flutter si interrompe: pausa di recupero del seno, poi il ritmo nuovo"
                                      : @"La torsione di punta si esaurisce: breve pausa, poi il ritmo nuovo");
    NSArray *ph = @[PH(0.1, @"post_conversion_pause", @"Pausa dopo la fine dell'aritmia", NO, SLOnsetBgBase)];
    return PLAN0(id_, from, to, isTdP(from) ? @"torsades_end" : @"termination", text, pause, YES, ph, q, @[]);
}

static SLOnsetPlan *newRhythmsPlan(NSInteger id_, NSString *from, NSString *to, double rr0, SFRandom *rnd) {
    BOOL pulseFrom = [SimulationState rhythmHasPulse:from];
    BOOL sinusF = [SFRhythmOnset isSinusFamily:from];
    if (isSVT(to) && sinusF) return sinusToSvt(id_, from, rr0, rnd);
    if (isFlutter(to) && sinusF) return sinusToFlutter(id_, from, rr0, rnd);
    if (isTdP(to) && pulseFrom) return pulsedToTdP(id_, from, rr0, rnd);
    if (isTdP(from)) {
        if ([to isEqualToString:SLRhythmVentricularFib]) return tdpToVf(id_, rr0, rnd);
        if ([to isEqualToString:SLRhythmAsystole]) return nil;               // gestita da slowingToAsystole più sotto
        if ([SimulationState rhythmHasPulse:to]) return terminationNew(id_, from, to, rnd);
        return nil;
    }
    if ((isSVT(from) || isFlutter(from)) && ([SFRhythmOnset isSinusFamily:to])) return terminationNew(id_, from, to, rnd);
    return nil;
}


+ (SLOnsetPlan *)build:(NSInteger)id_ from:(NSString *)from to:(NSString *)to hr:(NSInteger)hr sys:(NSInteger)sys dia:(NSInteger)dia
                 vfAmp:(double)vfAmp auto:(BOOL)auto_ {
    return [self build:id_ from:from to:to hr:hr sys:sys dia:dia vfAmp:vfAmp auto:auto_ avBlock:@"none" atrial:0];
}

// ANDROID (12 derivazioni 22/11): avBlock/atrial = blocco AV impostato (morfologia ECG) e frequenza atriale: con un BAV avanzato
// l'asistolia arriva per blocco (P che continuano), con il BAV 3° per cedimento dello scappamento
+ (SLOnsetPlan *)build:(NSInteger)id_ from:(NSString *)from to:(NSString *)to hr:(NSInteger)hr sys:(NSInteger)sys dia:(NSInteger)dia
                 vfAmp:(double)vfAmp auto:(BOOL)auto_ avBlock:(NSString *)avBlock atrial:(NSInteger)atrial {
    if (!from || !to || [from isEqualToString:to]) return nil;
    if (!avBlock) avBlock = @"none";
    // seme mescolato (splitmix64): numeri progressivi vicini danno varianti davvero diverse (aritmetica a 64 bit come il Kotlin)
    uint64_t z = (uint64_t)(int64_t)id_ * (uint64_t)(-0x61c8864680b583ebLL) + (uint64_t)(int64_t)SLJavaHash(from) * 0x632BE59BD9B4E019ULL
               + (uint64_t)(int64_t)SLJavaHash(to);
    z = (z ^ (z >> 30)) * (uint64_t)(-0x40a7b892e31b1a47LL); z = (z ^ (z >> 27)) * (uint64_t)(-0x6b2fb644ecceee15LL); z = z ^ (z >> 31);
    SFRandom rnd; SFRandomSeed(&rnd, (int64_t)z);
    BOOL pulseFrom = [SimulationState rhythmHasPulse:from];
    double rr0 = 60.0 / MAX(35, MIN(170, hr > 0 ? hr : 80));
    // --- 05/12 aritmie nuove (prima delle regole generiche: la torsione è «senza polso» ma finisce da sola) ---
    SLOnsetPlan *nw = newRhythmsPlan(id_, from, to, rr0, &rnd);
    if (nw) return nw;
    // --- FV ---
    if ([to isEqualToString:SLRhythmVentricularFib] && isVT(from)) return vtToVf(id_, from, rr0, &rnd);
    if ([to isEqualToString:SLRhythmVentricularFib] && pulseFrom) return pulsedToVf(id_, from, rr0, &rnd);
    // --- TV (con o senza polso) da un ritmo con polso non ventricolare ---
    if (isVT(to) && pulseFrom && !isVT(from)) return pulsedToVt(id_, from, to, hr, rr0, &rnd);
    // --- FA da un ritmo sinusale ---
    if ([to isEqualToString:SLRhythmAtrialFibrillation] && [self isSinusFamily:from]) return sinusToAf(id_, from, rr0, &rnd);
    // --- asistolia ---
    if ([to isEqualToString:SLRhythmAsystole] && [from isEqualToString:SLRhythmVentricularFib]) return vfToAsystole(id_, vfAmp, &rnd);
    if ([to isEqualToString:SLRhythmAsystole] && isVT(from)) return slowingToAsystole(id_, from, rr0, &rnd, SLBeatVT);
    if ([to isEqualToString:SLRhythmAsystole] && isTdP(from)) return slowingToAsystole(id_, from, rr0, &rnd, SLBeatPolyVT);   // 05/12
    if ([to isEqualToString:SLRhythmAsystole] && [from isEqualToString:SLRhythmPEA]) return slowingToAsystole(id_, from, rr0, &rnd, SLBeatPEA);
    if ([to isEqualToString:SLRhythmAsystole] && pulseFrom && [avBlock isEqualToString:@"third"]) return escapeFailure(id_, from, hr, sys, dia, atrial, &rnd, auto_);
    if ([to isEqualToString:SLRhythmAsystole] && pulseFrom)
        return pulsedToAsystole(id_, from, hr, sys, dia, rr0, &rnd, auto_, [@[@"mobitz2", @"2to1", @"high_grade"] containsObject:avBlock]);
    // --- PEA da un ritmo con polso non ventricolare ---
    if ([to isEqualToString:SLRhythmPEA] && pulseFrom && !isVT(from)) return pulsedToPea(id_, from, hr, sys, dia, rr0, &rnd, auto_);
    // --- ROSC: da un ritmo senza polso a sinusale / FA ---
    if (([self isSinusFamily:to] || [to isEqualToString:SLRhythmAtrialFibrillation]) && !pulseFrom) return rosc(id_, from, to, hr, rr0, &rnd);
    // --- fine di una tachiaritmia con polso: pausa e poi il ritmo nuovo ---
    if ([self isSinusFamily:to] && ([from isEqualToString:SLRhythmAtrialFibrillation] || [from isEqualToString:SLRhythmVentricularTachyPulse]))
        return termination(id_, from, to, rr0, &rnd);
    return nil;
}

// FV da ritmo con polso (sinusale, FA): extrasistoli ventricolari, poi una precoce che cade sulla T (R su T) e innesca
// una TV che degenera in FV in pochi secondi (la più frequente), oppure la FV subito, oppure una salva polimorfa.
static SLOnsetPlan *pulsedToVf(NSInteger id_, NSString *from, double rr0, SFRandom *rnd) {
    NSInteger nk = nativeKind(from); SLSeq qq; SLSeq *q = &qq; SQInit(q, YES);
    double x = SFRandomNextDouble(rnd);
    NSString *variant = x < 0.45 ? @"vt_to_vf" : (x < 0.80 ? @"r_on_t" : @"polymorphic");
    ADD(q, 0.0, nk);
    NSString *text = @"";
    // extrasistoli che precedono (molto frequenti negli Holter): isolata o coppia, con pausa compensatoria
    double pre = SFRandomNextDouble(rnd);
    if (pre < 0.75) {
        double lastNat = q->t;
        double c = MAX(0.38, MIN(0.56, rr0 * 0.6));
        SQAddFull(q, lastNat + c, SLBeatPVC, q->perfused, 1.0, 0.0, 1.0, YES);
        NSString *desc = @"extrasistole ventricolare";
        if (pre < 0.25) { SQAddFull(q, q->t + 0.44, SLBeatPVC, q->perfused, 0.9, 0.0, -0.7, YES); desc = @"coppia di extrasistoli ventricolari"; }
        ADD(q, lastNat + 2 * rr0 + (pre < 0.25 ? 0.3 : 0.0), nk);       // pausa compensatoria
        ADD(q, q->t + rr0, nk);
        text = [desc stringByAppendingString:@", "];
    } else ADD(q, rr0, nk);
    // innesco: extrasistole con accoppiamento corto, sul tratto discendente dell'onda T (R su T)
    double qt = 0.40 * sqrt(MIN(MAX(rr0, 0.25), 2.0));
    SQAddFull(q, q->t + qt * R(rnd, 0.66, 0.78), SLBeatPVC, NO, 1.1, 0.0, 1.0, YES);
    double trig = q->t;
    NSMutableArray *ph = [NSMutableArray array];
    [ph addObject:PH(0.0, @"ectopy", @"Extrasistoli ventricolari", NO, SLOnsetBgFrom)];
    [ph addObject:PH(trig - 0.05, @"r_on_t", @"R su T", NO, SLOnsetBgFrom)];
    double end = trig + 0.20;
    if ([variant isEqualToString:@"vt_to_vf"]) {
        // TV rapida (~200-240/min) che accelera e diventa polimorfa: degenera in FV in 1,5-3 s
        int n = 6 + SFRandomNextInt(rnd, 5);
        double cl = R(rnd, 0.27, 0.30);
        for (int k = 0; k < n; k++) {
            SQAddFull(q, q->t + cl, k < n / 2 ? SLBeatVT : SLBeatPolyVT, NO,
                      k < n / 2 ? 1.0 : 0.6 + 0.4 * fabs(cos(k * 0.9)), 0.0, k < n / 2 ? 1.0 : cos(k * 0.9), YES);
            cl = MAX(0.20, cl * 0.95);
        }
        [ph addObject:PH(trig + 0.1, @"vt", @"TV che degenera in FV", NO, SLOnsetBgFrom)];
        end = q->t + cl * 0.6; text = [text stringByAppendingString:@"R su T, TV che degenera in FV"];
    } else if ([variant isEqualToString:@"polymorphic"]) {
        // salva polimorfa (asse che ruota, ~250/min) che diventa FV
        int n = 7 + SFRandomNextInt(rnd, 5);
        for (int k = 0; k < n; k++) { double a = M_PI * k / 5.0;
            SQAddFull(q, q->t + R(rnd, 0.22, 0.26), SLBeatPolyVT, NO, 0.45 + 0.65 * fabs(sin(a + 0.6)), 0.0, cos(a) >= 0 ? 1.0 : -1.0, YES); }
        [ph addObject:PH(trig + 0.1, @"polymorphic_vt", @"TV polimorfa che diventa FV", NO, SLOnsetBgFrom)];
        end = q->t + 0.15; text = [text stringByAppendingString:@"R su T, salva di TV polimorfa, FV"];
    } else text = [text stringByAppendingString:@"R su T, FV"];
    // replaceFirstChar { it.uppercase() }
    text = [[[text substringToIndex:1] uppercaseString] stringByAppendingString:[text substringFromIndex:1]];
    return PLAN0(id_, from, SLRhythmVentricularFib, variant, text, end, YES, ph, q, @[]);
}

// TV che degenera in FV: il ciclo si accorcia e i complessi cambiano forma (TV polimorfa) per 2-4 s
static SLOnsetPlan *vtToVf(NSInteger id_, NSString *from, double rr0, SFRandom *rnd) {
    SLSeq qq; SLSeq *q = &qq; SQInit(q, [from isEqualToString:SLRhythmVentricularTachyPulse]);
    ADD(q, 0.0, SLBeatVT);
    double cl = MIN(rr0, 0.36);
    int n = 7 + SFRandomNextInt(rnd, 5);
    for (int k = 0; k < n; k++) {
        cl = MAX(0.20, cl * 0.93);
        BOOL poly = k >= n / 2;
        SQAddFull(q, q->t + cl, poly ? SLBeatPolyVT : SLBeatVT, NO, poly ? 0.55 + 0.45 * fabs(cos(k * 1.1)) : 1.0, 0.0, poly ? cos(k * 1.1) : 1.0, YES);
    }
    NSArray *ph = @[PH(0.0, @"vt_accelerating", @"TV che accelera", NO, SLOnsetBgFrom),
                    PH(q->b[n / 2 + 1].at - 0.05, @"polymorphic_vt", @"TV polimorfa che degenera in FV", NO, SLOnsetBgFrom)];
    double dur = q->t + cl * 0.6;
    return PLAN0(id_, from, SLRhythmVentricularFib, @"vt_to_vf", @"TV che accelera e degenera in FV", dur, YES, ph, q, @[]);
}

// TV da ritmo con polso: extrasistole della stessa forma, poi la TV parte con un'extrasistole; oppure 1-2 salve di TV
// non sostenuta (3-5 battiti) prima di quella sostenuta.
static SLOnsetPlan *pulsedToVt(NSInteger id_, NSString *from, NSString *to, NSInteger hr, double rr0, SFRandom *rnd) {
    NSInteger nk = nativeKind(from); SLSeq qq; SLSeq *q = &qq; SQInit(q, YES);
    NSInteger hrT = hr >= 120 ? hr : ([to isEqualToString:SLRhythmVentricularTachy] ? 180 : 170);
    double cl = 60.0 / hrT;
    // in bradicardia le salve allungherebbero troppo il passaggio: solo l'extrasistole che avvia la TV
    NSString *variant = (SFRandomNextDouble(rnd) < 0.5 || rr0 > 0.9) ? @"pvc_then_vt" : @"nsvt_then_vt";
    ADD(q, 0.0, nk);
    NSMutableArray *ph = [NSMutableArray array];
    [ph addObject:PH(0.0, @"ectopy", @"Extrasistoli ventricolari", NO, SLOnsetBgFrom)];
    NSString *text;
    if ([variant isEqualToString:@"pvc_then_vt"]) {
        ADD(q, rr0, nk);
        double lastNat = q->t;
        ADD(q, lastNat + MAX(0.40, MIN(0.56, rr0 * 0.6)), SLBeatVT);
        ADD(q, lastNat + 2 * rr0, nk);
        ADD(q, q->t + rr0, nk);
        text = @"Extrasistole ventricolare, poi la TV parte con un'extrasistole";
    } else {
        ADD(q, rr0, nk);
        int salvos = 1 + SFRandomNextInt(rnd, 2);
        for (int sv = 0; sv < salvos; sv++) {
            int n = salvos == 2 ? 3 : 3 + SFRandomNextInt(rnd, 3);                // 3-5 battiti (3 se le salve sono due)
            ADD(q, q->t + MAX(0.38, rr0 * 0.55), SLBeatVT);
            for (int k = 1; k < n; k++) ADD(q, q->t + cl, SLBeatVT);
            ADD(q, q->t + rr0 * 1.35, nk);                                        // pausa dopo la salva
            if (sv == salvos - 1 || salvos == 1) ADD(q, q->t + rr0, nk);
        }
        text = salvos == 1 ? @"Salva di TV non sostenuta, poi TV sostenuta" : @"Due salve di TV non sostenuta, poi TV sostenuta";
    }
    double start = q->t + MAX(0.38, rr0 * 0.55);
    ADD(q, start, SLBeatVT);                                                      // l'extrasistole che avvia la TV sostenuta
    [ph addObject:PH(start - 0.05, @"vt_start", @"Inizio della TV", NO, SLOnsetBgFrom)];
    return PLAN0(id_, from, to, variant, text, start + cl * 0.95, YES, ph, q, @[]);
}

// FA parossistica: extrasistoli atriali (vene polmonari), una salva atriale, poi la FA
static SLOnsetPlan *sinusToAf(NSInteger id_, NSString *from, double rr0, SFRandom *rnd) {
    SLSeq qq; SLSeq *q = &qq; SQInit(q, YES);
    ADD(q, 0.0, SLBeatSinus);
    if (rr0 < 1.0) ADD(q, rr0, SLBeatSinus);                                    // in bradicardia un battito in meno
    double x = SFRandomNextDouble(rnd);
    NSString *variant, *text;
    if (x < 0.5) {
        variant = @"pac_then_af";
        ADD(q, q->t + rr0 * 0.62, SLBeatPAC);
        ADD(q, q->t + rr0 * 1.08, SLBeatSinus);                                  // pausa non compensatoria
        ADD(q, q->t + rr0, SLBeatSinus);
        ADD(q, q->t + rr0 * 0.55, SLBeatPAC);
        text = @"Extrasistole atriale, poi un'altra precoce avvia la FA";
    } else {
        variant = @"atrial_salvo_then_af";
        ADD(q, q->t + rr0 * 0.58, SLBeatPAC);
        int n = 2 + SFRandomNextInt(rnd, 2);
        for (int k = 0; k < n; k++) SQAddFull(q, q->t + R(rnd, 0.32, 0.40), SLBeatPAC, q->perfused, 0.95, 0.0, 1.0, YES);
        text = @"Extrasistoli atriali a salve, poi la FA";
    }
    NSArray *ph = @[PH(0.0, @"ectopy", @"Extrasistoli atriali", NO, SLOnsetBgFrom),
                    PH(q->t - 0.05, @"af_start", @"Inizio della FA", NO, SLOnsetBgFrom)];
    double dur = q->t + 0.40;
    return PLAN0(id_, from, SLRhythmAtrialFibrillation, variant, text, dur, YES, ph, q, @[]);
}

// FV non trattata che si affina fino all'asistolia (nella realtà minuti: qui compresso in 8-10 s su richiesta)
static SLOnsetPlan *vfToAsystole(NSInteger id_, double vfAmp, SFRandom *rnd) {
    double d = R(rnd, 8.0, 10.0);
    double a0 = MAX(0.12, vfAmp > 0 ? vfAmp : 1.0);
    NSArray *ph = @[PH(0.0, @"vf_fine", @"La FV si affina", YES, SLOnsetBgFrom),
                    PH(d * 0.6, @"vf_very_fine", @"FV molto fine", YES, SLOnsetBgFrom)];
    return PLAN(id_, SLRhythmVentricularFib, SLRhythmAsystole, @"vf_fine_to_asystole", @"La FV si affina fino all'asistolia",
                d, NO, ph, NULL, @[], a0, 0.04, 1.0, 0.7, 0);
}

// TV o PEA che rallenta, si allarga e perde ampiezza (ritmo agonico) fino all'asistolia
static SLOnsetPlan *slowingToAsystole(NSInteger id_, NSString *from, double rr0, SFRandom *rnd, NSInteger kind) {
    SLSeq qq; SLSeq *q = &qq; SQInit(q, [SimulationState rhythmHasPulse:from]);
    ADD(q, 0.0, kind);
    double rr = MAX(rr0, 0.33); int k = 0;
    while (rr < 1.8 && k < 12) {
        rr *= R(rnd, 1.25, 1.40); k++;
        double w = MIN(1.0, k / 6.0);
        SQAddFull(q, q->t + rr, k < 3 ? kind : SLBeatEscape, NO, MAX(0.35, 1.0 - 0.08 * k), w, 1.0, YES);
    }
    NSArray *ph = @[PH(0.0, @"slowing", kind == SLBeatVT ? @"La TV rallenta e si allarga" : @"Complessi sempre più lenti e larghi", NO, SLOnsetBgFrom),
                    PH(q->b[MIN(3, q->n - 1)].at - 0.05, @"agonal", @"Ritmo agonico", NO, SLOnsetBgAsys)];
    NSString *text = kind == SLBeatVT ? @"La TV rallenta e si allarga (ritmo agonico), poi asistolia" : @"Complessi sempre più lenti e larghi (ritmo agonico), poi asistolia";
    double dur = q->t + 1.6;
    return PLAN0(id_, from, SLRhythmAsystole, @"agonal", text, dur, YES, ph, q, @[]);
}

// Asistolia da ritmo con polso: bradicardia progressiva, poi depressione sinusale (più frequente negli Holter) oppure
// blocco AV avanzato con scappamenti idioventricolari e infine solo onde P (asistolia ventricolare); dalla FA: risposta
// ventricolare sempre più lenta. Il blocco AV qui è una versione semplice (P non condotte a frequenza fissa).
static SLOnsetPlan *pulsedToAsystole(NSInteger id_, NSString *from, NSInteger hr, NSInteger sys, NSInteger dia, double rr0, SFRandom *rnd, BOOL auto_, BOOL forceAv) {
    NSMutableArray *act = [NSMutableArray array], *ph = [NSMutableArray array]; SLSeq qq; SLSeq *q = &qq; SQInit(q, YES);
    BOOL af = [from isEqualToString:SLRhythmAtrialFibrillation];
    // ANDROID (12 derivazioni 22/11): con un BAV avanzato già presente l'asistolia arriva sempre per blocco
    NSString *variant = af ? @"af_slow_response" : (forceAv ? @"av_block" : (SFRandomNextDouble(rnd) < 0.6 ? @"sinus_arrest" : @"av_block"));
    NSString *text; double end;
    if ([variant isEqualToString:@"av_block"]) {
        // P sinusali che continuano; conduzione 2:1, poi 3:1, poi blocco completo con 2-3 scappamenti larghi, poi solo P
        double pp = MAX(0.6, MIN(1.0, rr0));
        double t = 0.0;
        ADD(q, 0.0, SLBeatSinus);
        for (int c = 0; c < 2; c++) { t += pp; SQP(q, t); t += pp; ADD(q, t, SLBeatSinus); }                    // 2:1
        [ph addObject:PH(0.0, @"av_block_2to1", @"Blocco AV 2:1", NO, SLOnsetBgFrom)];
        [act addObject:ACT(0.0, @"heart_rate_bpm", MAX(20, SFOnRound(30.0 / pp)), 2.0)];
        double t31 = t;
        { t += pp; SQP(q, t); t += pp; SQP(q, t); t += pp; ADD(q, t, SLBeatSinus); }                            // 3:1
        [ph addObject:PH(t31 + 0.1, @"av_block_3to1", @"Blocco AV avanzato 3:1", NO, SLOnsetBgFrom)];
        [act addObject:ACT(t31, @"heart_rate_bpm", MAX(20, SFOnRound(20.0 / pp)), 2.0)];
        double tc = t;
        [ph addObject:PH(tc + 0.1, @"complete_block", @"Blocco AV completo, scappamento idioventricolare", NO, SLOnsetBgFrom)];
        [act addObject:ACT(tc, @"heart_rate_bpm", 24, 3.0)];
        double nextEsc = tc + R(rnd, 2.2, 2.6); int escN = 2 + SFRandomNextInt(rnd, 2); int e = 0;
        double tp = t;
        double stop = tc + 2.6 * escN + 2.6;
        while (tp + pp < stop) {
            tp += pp;
            if (e < escN && nextEsc <= tp - 0.15) { SQAddFull(q, nextEsc, SLBeatEscape, q->perfused, 1.0 - 0.12 * e, 0.3 + 0.3 * e, 1.0, YES); e++; nextEsc += R(rnd, 2.5, 3.0); }
            SQP(q, tp);
        }
        [ph addObject:PH(q->last + 1.2, @"p_wave_asystole", @"Solo onde P (asistolia ventricolare)", NO, SLOnsetBgAsys)];
        end = tp + pp * 0.9;
        text = @"Blocco AV avanzato, scappamento idioventricolare, solo onde P, asistolia";
    } else {
        // 1) bradicardia progressiva (battiti del ritmo di partenza, FC in rampa)
        double t1 = R(rnd, 6.0, 8.0);
        [ph addObject:PH(0.0, @"bradycardia", af ? @"Risposta ventricolare sempre più lenta" : @"Bradicardia progressiva", YES, SLOnsetBgFrom)];
        [act addObject:ACT(0.0, @"heart_rate_bpm", MIN(hr, 38), t1)];
        // 2) pause sempre più lunghe; 1 scappamento; poi nulla
        [ph addObject:PH(t1, @"pauses", af ? @"Pause lunghe, scappamento" : @"Pause sinusali, scappamento", NO, SLOnsetBgFrom)];
        [act addObject:ACT(t1, @"heart_rate_bpm", 20, 5.0)];
        double t = t1 + 1.6;
        NSInteger nk = af ? SLBeatNarrow : SLBeatSinus;
        const double gs[2] = {1.9, 2.5};
        for (int i = 0; i < 2; i++) { ADD(q, t, nk); t += gs[i] * R(rnd, 0.95, 1.08); }
        if (SFRandomNextDouble(rnd) < 0.6) { SQAddFull(q, t, SLBeatNarrow, q->perfused, 1.0, 0.0, 1.0, NO); t += 3.0; }   // scappamento giunzionale
        SQAddFull(q, t, SLBeatEscape, q->perfused, 0.8, 0.6, 1.0, YES);                                                   // ultimo complesso largo
        [ph addObject:PH(t + 1.0, @"standstill", @"Nessun complesso", NO, af ? SLOnsetBgFrom : SLOnsetBgAsys)];
        end = t + 2.6;
        text = af ? @"Risposta ventricolare sempre più lenta, pause, scappamento, asistolia" : @"Bradicardia sinusale progressiva, pause sinusali, scappamento, asistolia";
    }
    if (auto_ && sys > 0) {        // la pressione cala con la frequenza
        [act addObject:ACT(0.0, @"systolic_mmhg", MIN(sys, 70), end * 0.6)];
        [act addObject:ACT(0.0, @"diastolic_mmhg", MIN(dia, 40), end * 0.6)];
        [act addObject:ACT(end * 0.6, @"systolic_mmhg", MIN(sys, 45), end * 0.4)];
        [act addObject:ACT(end * 0.6, @"diastolic_mmhg", MIN(dia, 25), end * 0.4)];
    }
    SQSort(q);
    return PLAN0(id_, from, SLRhythmAsystole, variant, text, end, [variant isEqualToString:@"av_block"], ph, q, act);
}

// ANDROID (12 derivazioni 22/11): BAV 3° -> asistolia: le onde P continuano alla frequenza atriale, lo scappamento rallenta,
// si allarga e cede (2-3 complessi sempre più lenti), poi solo onde P (asistolia ventricolare, «P-wave asystole»).
// Fonti: ERC 2021 ALS (asistolia con onde P: indicazione al pacing); ESC 2021 pacing (BAV 3° con scappamento instabile).
static SLOnsetPlan *escapeFailure(NSInteger id_, NSString *from, NSInteger hr, NSInteger sys, NSInteger dia, NSInteger atrial, SFRandom *rnd, BOOL auto_) {
    NSMutableArray *act = [NSMutableArray array], *ph = [NSMutableArray array]; SLSeq qq; SLSeq *q = &qq; SQInit(q, YES);
    double pp = 60.0 / MAX(50, MIN(150, atrial > 0 ? atrial : 80));
    double rrE = 60.0 / MAX(20, MIN(60, hr > 0 ? hr : 35));
    [ph addObject:PH(0.0, @"escape_slowing", @"Lo scappamento rallenta e si allarga", NO, SLOnsetBgFrom)];
    [act addObject:ACT(0.0, @"heart_rate_bpm", MAX(12, SFOnRound(60.0 / (rrE * 1.8))), 6.0)];
    double tv = 0.0; double esc[4]; int escN = 0;
    esc[escN++] = tv;
    for (int k = 1; k <= 3; k++) { rrE *= R(rnd, 1.25, 1.45); tv += rrE; esc[escN++] = tv; }
    double lastEsc = tv;
    [ph addObject:PH(lastEsc + 1.0, @"p_wave_asystole", @"Solo onde P (asistolia ventricolare)", NO, SLOnsetBgAsys)];
    double end = lastEsc + 3.2;
    // onde P e scappamenti in ordine di tempo (le P cadono dove capita: dissociazione AV)
    double tp = R(rnd, 0.1, pp); int e = 0;
    while (tp < end || e < escN) {
        if (e < escN && (esc[e] <= tp || tp >= end)) {
            SQAddFull(q, esc[e], SLBeatEscape, q->perfused, MAX(0.55, 1.0 - 0.12 * e), MIN(1.0, 0.3 + 0.25 * e), 1.0, NO); e++;
        } else { SQP(q, tp); tp += pp; }
    }
    if (auto_ && sys > 0) {
        [act addObject:ACT(0.0, @"systolic_mmhg", MIN(sys, 60), end * 0.7)];
        [act addObject:ACT(0.0, @"diastolic_mmhg", MIN(dia, 35), end * 0.7)];
    }
    SQSort(q);
    return PLAN0(id_, from, SLRhythmAsystole, @"escape_failure", @"Blocco AV completo: lo scappamento rallenta e cede, solo onde P, asistolia",
                 end, YES, ph, q, act);
}

// PEA da ritmo con polso. Tachicardico (FC >= 100 o tachicardia sinusale): ipovolemia / causa ostruttiva, la FC sale,
// la pressione e la differenziale crollano, l'onda pletismografica si rimpicciolisce, poi il polso sparisce con lo stesso
// ritmo. Altrimenti: ipossia / acidosi / iperkaliemia, bradicardia con QRS che si allarga e P che scompare.
static SLOnsetPlan *pulsedToPea(NSInteger id_, NSString *from, NSInteger hr, NSInteger sys, NSInteger dia, double rr0, SFRandom *rnd, BOOL auto_) {
    NSMutableArray *act = [NSMutableArray array];
    BOOL tachy = hr >= 100 || [from isEqualToString:SLRhythmSinusTachycardia];
    if (tachy) {
        double d = R(rnd, 10.0, 14.0);
        [act addObject:ACT(0.0, @"heart_rate_bpm", MIN(150, MAX(hr + 12, 115)), d)];
        if (auto_ && sys > 0) { [act addObject:ACT(0.0, @"systolic_mmhg", MIN(sys, 58), d)]; [act addObject:ACT(0.0, @"diastolic_mmhg", MIN(dia, 44), d)]; }
        NSArray *ph = @[PH(0.0, @"shock", @"Tachicardia e pressione che crolla", YES, SLOnsetBgFrom),
                        PH(d * 0.65, @"weak_pulse", @"Polso sempre più debole", YES, SLOnsetBgFrom)];
        return PLAN0(id_, from, SLRhythmPEA, @"hypovolemic_obstructive",
                     @"Tachicardia con pressione che crolla (ipovolemia / causa ostruttiva), poi PEA", d, NO, ph, NULL, act);
    }
    double d = R(rnd, 12.0, 15.0);
    SLSeq qq; SLSeq *q = &qq; SQInit(q, YES); BOOL af = [from isEqualToString:SLRhythmAtrialFibrillation];
    double rrEnd = 60.0 / 38;
    double t = 0.0;
    SQAddFull(q, 0.0, SLBeatWidened, q->perfused, 1.0, 0.0, 1.0, !af);
    while (YES) {
        double x = MIN(1.0, t / d);
        double rr = rr0 + (rrEnd - rr0) * x;
        if (t + rr > d - 0.3) break;
        t += rr;
        double w = MIN(1.0, t / d);
        SQAddFull(q, t, SLBeatWidened, w < 0.9, 1.0 - 0.3 * w, w, 1.0, !af && w < 0.55);
    }
    [act addObject:ACT(0.0, @"heart_rate_bpm", MIN(hr, 38), d)];
    if (auto_ && sys > 0) { [act addObject:ACT(0.0, @"systolic_mmhg", MIN(sys, 60), d)]; [act addObject:ACT(0.0, @"diastolic_mmhg", MIN(dia, 38), d)]; }
    NSArray *ph = @[PH(0.0, @"brady_widening", @"Bradicardia e QRS che si allarga", NO, SLOnsetBgFrom),
                    PH(d * 0.6, @"weak_pulse", @"Polso sempre più debole", NO, SLOnsetBgFrom)];
    return PLAN0(id_, from, SLRhythmPEA, @"hypoxic_metabolic",
                 @"Bradicardia con QRS che si allarga (ipossia / acidosi / iperkaliemia), poi PEA", t + rrEnd, YES, ph, q, act);
}

// ROSC: dopo la FV / TV pausa elettrica di 1,5-3 s, poi primi complessi lenti che accelerano; dall'asistolia prima
// compaiono le onde P; dalla PEA i complessi si restringono e il polso torna.
static SLOnsetPlan *rosc(NSInteger id_, NSString *from, NSString *to, NSInteger hr, double rr0, SFRandom *rnd) {
    SLSeq qq; SLSeq *q = &qq; SQInit(q, NO); NSMutableArray *ph = [NSMutableArray array];
    NSString *text; double end; NSInteger start = 0;
    if ([from isEqualToString:SLRhythmPEA]) {
        ADD(q, 0.0, SLBeatPEA);
        SQAddFull(q, rr0, SLBeatWidened, q->perfused, 1.0, 0.7, 1.0, NO);
        SQAddFull(q, q->t + rr0 * 0.95, SLBeatWidened, q->perfused, 1.0, 0.35, 1.0, YES);
        [ph addObject:PH(0.0, @"narrowing", @"I complessi si restringono", NO, SLOnsetBgFrom)];
        end = q->t + rr0 * 0.9; text = @"I complessi della PEA si restringono e il polso torna"; start = MAX(40, MIN(hr, 70));
    } else if ([from isEqualToString:SLRhythmAsystole]) {
        [ph addObject:PH(0.0, @"p_waves", @"Compaiono le onde P", NO, SLOnsetBgAsys)];
        SQP(q, 0.5); SQP(q, 1.5);
        SQAddFull(q, 2.5, SLBeatNarrow, q->perfused, 1.0, 0.0, 1.0, NO);
        ADD(q, q->t + 1.3, SLBeatSinus);
        [ph addObject:PH(2.4, @"first_beats", @"Primi complessi lenti", NO, SLOnsetBgBase)];
        end = q->t + 1.2; text = @"Compaiono onde P, poi primi complessi lenti che accelerano"; start = 48;
    } else {   // FV, TV senza polso
        double pause = R(rnd, 1.5, 3.0);
        [ph addObject:PH(0.0, @"electrical_pause", @"Pausa elettrica", NO, SLOnsetBgBase)];
        BOOL esc = SFRandomNextDouble(rnd) < 0.3;
        SQAddFull(q, pause, esc ? SLBeatEscape : SLBeatNarrow, q->perfused, 0.9, 0.4, 1.0, NO);
        SQAddFull(q, q->t + 1.35, SLBeatNarrow, q->perfused, 1.0, 0.0, 1.0, NO);
        ADD(q, q->t + 1.2, SLBeatSinus);
        [ph addObject:PH(pause - 0.05, @"first_beats", @"Primi complessi lenti", NO, SLOnsetBgBase)];
        end = q->t + 1.15; text = @"Pausa elettrica, poi primi complessi lenti che accelerano"; start = 50;
    }
    return PLAN(id_, from, to, @"rosc", text, end, [from isEqualToString:SLRhythmPEA] || isVT(from), ph, q, @[],
                -1.0, -1.0, 1.0, 1.0, [to isEqualToString:SLRhythmAtrialFibrillation] ? 0 : start);
}

// Fine di una FA o di una TV con polso: l'ultimo complesso, una pausa (recupero del nodo del seno), poi il ritmo nuovo
static SLOnsetPlan *termination(NSInteger id_, NSString *from, NSString *to, double rr0, SFRandom *rnd) {
    SLSeq qq; SLSeq *q = &qq; SQInit(q, YES);
    ADD(q, 0.0, nativeKind(from));
    double pause = [from isEqualToString:SLRhythmAtrialFibrillation] ? R(rnd, 1.3, 2.4) : R(rnd, 1.0, 1.6);
    NSArray *ph = @[PH(0.1, @"post_conversion_pause", @"Pausa dopo la conversione", NO, SLOnsetBgBase)];
    NSString *text = [from isEqualToString:SLRhythmAtrialFibrillation] ? @"La FA si interrompe: pausa di recupero del seno, poi ritmo sinusale" : @"La TV si interrompe: breve pausa, poi ritmo sinusale";
    return PLAN0(id_, from, to, @"termination", text, pause, YES, ph, q, @[]);
}


// MARK: - 05/12 «Effetto adenosina»
// Tempi (approssimazioni dichiarate, fonti in ADENOSINA_TPSV_FLUTTER.md): emivita < 10 s, effetto 10-30 s; la pausa
// ventricolare (blocco AV transitorio) dura qui 2,5-4,5 s con 6 mg e 4-7 s con 12 mg; il seno è depresso anche lui (onde P
// lente). Esito automatico della TPSV: conversione 56 % con 6 mg, 79 % con 12 mg (prima dose, studio di PS 2024), recidiva
// precoce ~10 % (approssimazione), altrimenti nessuna conversione (solo un rallentamento).

+ (double)torsadesPol:(NSInteger)n { return TdPPol(n); }

+ (SLOnsetPlan *)adenosine:(NSInteger)id_ from:(NSString *)from hr:(NSInteger)hr atrial:(NSInteger)atrial dose:(NSInteger)dose
                   outcome:(NSString *)outcome resolved:(NSString **)resolved {
    SFRandom rnd; SFRandomSeed(&rnd, (int64_t)id_ * 7919 + dose * 104729 + (int64_t)SLJavaHash(from ?: @""));
    BOOL strong = dose >= 12;
    double rr = 60.0 / MAX(30, MIN(250, hr > 0 ? hr : 80));
    double block = strong ? R(&rnd, 4.0, 7.0) : R(&rnd, 2.5, 4.5);
    NSString *res = @"slow_only";
    SLSeq qq; SLSeq *q = &qq;
    if (isSVT(from)) {
        res = outcome ?: @"auto";
        if ([res isEqualToString:@"auto"]) {
            double x = SFRandomNextDouble(&rnd), conv = strong ? 0.79 : 0.56;
            res = x < conv ? @"convert" : (x < conv + 0.10 ? @"recur" : @"slow_only");
        }
        if (resolved) *resolved = res;
        SQInit(q, YES);
        ADD(q, 0.0, SLBeatSVT);
        if ([res isEqualToString:@"slow_only"]) {
            // nessuna conversione: il nodo AV rallenta per qualche battito, poi la TPSV riprende come prima
            double k[7] = {1.06, 1.14, 1.24, 1.30, 1.22, 1.12, 1.05};
            for (int i = 0; i < 7; i++) ADD(q, q->t + rr * k[i], SLBeatSVT);
            NSArray *ph = @[PH(0.0, @"adenosine_slowing", @"Adenosina: la TPSV rallenta per qualche battito", NO, SLOnsetBgFrom)];
            return PLAN0(id_, from, from, @"adenosine_svt_no_conversion", @"Nessuna conversione: la TPSV rallenta per qualche battito e riprende",
                         q->t + rr * 0.95, YES, ph, q, @[]);
        }
        // il nodo AV rallenta, poi il circuito si interrompe (l'ultimo complesso con la sua P retrograda)
        ADD(q, q->t + rr * 1.08, SLBeatSVT);
        ADD(q, q->t + rr * 1.22, SLBeatSVT);
        double stop = q->t, resume = stop + block;
        double pp = R(&rnd, 1.10, 1.45);                                          // seno depresso: 41-55/min
        for (double tp = stop + MAX(1.1, block * 0.45); tp < resume - 0.45; tp += pp) SQP(q, tp);   // P sinusali bloccate
        ADD(q, resume, SLBeatSinus);
        double e = SFRandomNextDouble(&rnd);
        if (e < 0.20) { ADD(q, q->t + pp * 0.60, SLBeatPAC); ADD(q, q->t + pp * 1.25, SLBeatSinus); }
        else if (e < 0.35) { SQAddFull(q, q->t + pp * 0.62, SLBeatPVC, YES, 1.0, 0.0, 1.0, YES); ADD(q, q->t + pp * 1.38, SLBeatSinus); }
        ADD(q, q->t + pp * 0.95, SLBeatSinus);
        ADD(q, q->t + pp * 0.90, SLBeatSinus);
        BOOL recur = [res isEqualToString:@"recur"];
        if (recur) {
            ADD(q, q->t + pp * 0.55, SLBeatPAC);                                  // una extrasistole atriale riaccende il rientro
            ADD(q, q->t + rr * 1.15, SLBeatSVT);
            for (int i = 0; i < 2; i++) ADD(q, q->t + rr, SLBeatSVT);
        }
        NSArray *ph = @[PH(0.0, @"adenosine_slowing", @"Adenosina: il nodo AV rallenta", NO, SLOnsetBgFrom),
                        PH(stop + 0.05, @"adenosine_block", @"Blocco AV transitorio: pausa", NO, SLOnsetBgBase),
                        PH(resume - 0.05, @"adenosine_recovery", recur ? @"Ritmo sinusale, poi la TPSV riparte" : @"Ritmo sinusale lento che accelera", NO, SLOnsetBgFrom)];
        NSString *text = recur ? @"La TPSV si interrompe (pausa), pochi battiti sinusali, poi un'extrasistole la fa ripartire"
                               : @"La TPSV si interrompe: pausa con onde P non condotte, poi ritmo sinusale lento che accelera";
        return PLAN(id_, from, recur ? from : SLRhythmSinus, recur ? @"adenosine_svt_recur" : @"adenosine_svt_convert", text,
                    q->t + (recur ? rr * 0.95 : pp * 0.9), YES, ph, q, @[], -1.0, -1.0, 1.0, 1.0, recur ? 0 : MAX(40, SFOnRound(60.0 / pp)));
    }
    if (resolved) *resolved = res;
    if (isFlutter(from)) {
        // il blocco AV smaschera le onde F (che continuano: le disegna il motore), poi conduzione 4:1-3:1 e di nuovo come prima.
        // I QRS del piano vengono agganciati dal motore alle onde F (intervallo F-R costante).
        double fc = 60.0 / MAX(200, MIN(360, atrial > 0 ? atrial : 300));
        SQInit(q, YES);
        ADD(q, 0.0, SLBeatNarrow);
        ADD(q, q->t + MAX(rr, 3 * fc), SLBeatNarrow);
        double stop = q->t;
        int nf = MAX(4, (int)lround(block / fc));
        ADD(q, stop + nf * fc, SLBeatNarrow);
        double resume = q->t;
        int ks[4] = {4, 4, 3, 3};
        for (int i = 0; i < 4; i++) ADD(q, q->t + ks[i] * fc, SLBeatNarrow);
        NSArray *ph = @[PH(0.0, @"adenosine_slowing", @"Adenosina: la conduzione AV rallenta", NO, SLOnsetBgFrom),
                        PH(stop + 0.05, @"adenosine_block", @"Blocco AV transitorio: solo onde F", NO, SLOnsetBgFrom),
                        PH(resume - 0.05, @"adenosine_recovery", @"Conduzione 4:1-3:1, poi come prima", NO, SLOnsetBgFrom)];
        return PLAN0(id_, from, from, @"adenosine_flutter", @"Blocco AV transitorio: si vedono le onde F a dente di sega, poi la conduzione riprende (il flutter non converte)",
                     q->t + rr * 0.95, YES, ph, q, @[]);
    }
    if ([from isEqualToString:SLRhythmAtrialFibrillation]) {
        SQInit(q, YES);
        ADD(q, 0.0, SLBeatNarrow);
        ADD(q, q->t + rr * R(&rnd, 1.1, 1.4), SLBeatNarrow);
        double stop = q->t;
        ADD(q, stop + block, SLBeatNarrow);
        double resume = q->t;
        for (int i = 0; i < 3; i++) ADD(q, q->t + R(&rnd, 0.9, 1.5), SLBeatNarrow);
        NSArray *ph = @[PH(0.0, @"adenosine_slowing", @"Adenosina: la risposta ventricolare rallenta", NO, SLOnsetBgFrom),
                        PH(stop + 0.05, @"adenosine_block", @"Blocco AV transitorio: solo onde f", NO, SLOnsetBgFrom),
                        PH(resume - 0.05, @"adenosine_recovery", @"Risposta lenta, poi come prima", NO, SLOnsetBgFrom)];
        return PLAN0(id_, from, from, @"adenosine_af", @"Blocco AV transitorio: pausa con le sole onde f della FA, poi la risposta ventricolare torna come prima",
                     q->t + rr * 0.95, YES, ph, q, @[]);
    }
    if ([self isSinusFamily:from]) {
        // il seno rallenta e il nodo AV blocca per poco: onde P non condotte, poi il ritmo di prima
        SQInit(q, YES);
        ADD(q, 0.0, SLBeatSinus);
        ADD(q, q->t + rr * 1.15, SLBeatSinus);
        ADD(q, q->t + rr * 1.35, SLBeatSinus);
        double stop = q->t, pp = MAX(rr * 1.5, 0.75);
        int np = strong ? 2 : 1; double tp = stop;
        for (int i = 0; i < np; i++) { tp += pp; SQP(q, tp); }
        ADD(q, tp + pp, SLBeatSinus);
        double resume = q->t;
        ADD(q, q->t + rr * 1.3, SLBeatSinus);
        ADD(q, q->t + rr * 1.15, SLBeatSinus);
        NSArray *ph = @[PH(0.0, @"adenosine_slowing", @"Adenosina: il seno rallenta", NO, SLOnsetBgFrom),
                        PH(stop + 0.05, @"adenosine_block", @"Blocco AV transitorio: onde P non condotte", NO, SLOnsetBgFrom),
                        PH(resume - 0.05, @"adenosine_recovery", @"Ritorno al ritmo di prima", NO, SLOnsetBgFrom)];
        return PLAN0(id_, from, from, @"adenosine_sinus", @"Rallentamento transitorio del seno con onde P non condotte, poi il ritmo di prima",
                     q->t + rr * 0.95, YES, ph, q, @[]);
    }
    if (resolved) *resolved = @"no_effect";
    return nil;
}
@end
