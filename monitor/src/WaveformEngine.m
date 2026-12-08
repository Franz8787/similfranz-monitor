// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/WaveformEngine.kt (cuore Android) — back-port 04/12/2026
// (il Kotlin era la traduzione di questo file; qui si riporta tutto ciò che è cresciuto: commenti ANDROID (…))
#import "WaveformEngine.h"
#import "SimulationState.h"
#import "SFRhythmOnset.h"
#import "SFEcgMorphology.h"
#import "SFEcg12.h"
#include <math.h>
#include <float.h>

#define SL_MAX_BEATS 16
#define SL_HIST 128          // ANDROID (12 derivazioni 22/11): storico dei battiti (carta 12D, 10 s)
#define SL_LOOKAHEAD 0.35    // s: serve per disegnare l'onda P prima del QRS
#define SL_MAX_BREATHS 128
#define SL_MAX_PHASES 8

// SLMorph
enum { SLMorphNarrow = 0, SLMorphWide, SLMorphPEA, SLMorphPaced,
       // ANDROID (transizioni ritmo 22/11): battiti del preludio
       SLMorphPVC, SLMorphPoly, SLMorphEscape, SLMorphPAC, SLMorphPOnly, SLMorphWidened,
       SLMorphSVT };   // 05/12: TPSV (QRS stretto senza P sinusale + P retrograda)

// ritmi come codici interi (niente confronti di stringhe per campione)
enum { RSinus = 0, RSinusTachy, RSinusBrady, RAF, RVT, RVTPulse, RVF, RAsys, RPEA, RSVT, RFlutter, RTdP, ROther };   // 05/12: + TPSV, flutter, torsione
static int RCode(NSString *r) {
    if (!r) return ROther;
    if ([r isEqualToString:SLRhythmSinus]) return RSinus;
    if ([r isEqualToString:SLRhythmSinusTachycardia]) return RSinusTachy;
    if ([r isEqualToString:SLRhythmSinusBradycardia]) return RSinusBrady;
    if ([r isEqualToString:SLRhythmAtrialFibrillation]) return RAF;
    if ([r isEqualToString:SLRhythmVentricularTachy]) return RVT;
    if ([r isEqualToString:SLRhythmVentricularTachyPulse]) return RVTPulse;
    if ([r isEqualToString:SLRhythmVentricularFib]) return RVF;
    if ([r isEqualToString:SLRhythmAsystole]) return RAsys;
    if ([r isEqualToString:SLRhythmPEA]) return RPEA;
    if ([r isEqualToString:SLRhythmSVT]) return RSVT;
    if ([r isEqualToString:SLRhythmAtrialFlutter]) return RFlutter;
    if ([r isEqualToString:SLRhythmTorsades]) return RTdP;
    return ROther;
}
static NSString *RName(int c) {
    switch (c) {
        case RSinus: return SLRhythmSinus; case RSinusTachy: return SLRhythmSinusTachycardia; case RSinusBrady: return SLRhythmSinusBradycardia;
        case RAF: return SLRhythmAtrialFibrillation; case RVT: return SLRhythmVentricularTachy; case RVTPulse: return SLRhythmVentricularTachyPulse;
        case RVF: return SLRhythmVentricularFib; case RAsys: return SLRhythmAsystole; case RPEA: return SLRhythmPEA;
        case RSVT: return SLRhythmSVT; case RFlutter: return SLRhythmAtrialFlutter; case RTdP: return SLRhythmTorsades;
        default: return SLRhythmSinus;
    }
}
// blocchi AV
enum { AVNone = 0, AVFirst, AVMobitz1, AVMobitz2, AV2to1, AVHigh, AVThird };
static int AVCode(NSString *a) {
    if ([a isEqualToString:@"first"]) return AVFirst;
    if ([a isEqualToString:@"mobitz1"]) return AVMobitz1;
    if ([a isEqualToString:@"mobitz2"]) return AVMobitz2;
    if ([a isEqualToString:@"2to1"]) return AV2to1;
    if ([a isEqualToString:@"high_grade"]) return AVHigh;
    if ([a isEqualToString:@"third"]) return AVThird;
    return AVNone;
}
enum { ElNone = 0, ElRA, ElLA, ElLL, ElV };

// Un battito (STRUCT C: coda e storico sono buffer circolari di struct, nessuna allocazione)
typedef struct {
    double t;          // istante del picco R
    double rr;         // intervallo rispetto al battito precedente (s)
    int morph;
    BOOL hasP;
    BOOL perfused;     // genera polso periferico (pleth/ART)
    // ANDROID (transizioni ritmo 22/11): battiti del preludio: ampiezza, allargamento 0..1, asse (±)
    double amp, widen, pol;
    // ANDROID (12 derivazioni 22/11): PR del battito (blocchi AV; -1 = quello della morfologia) e numero progressivo (alternanza)
    double pr;
    int seq;
    // ANDROID (sincronia polso 22/11): sistole del battito, fissata quando il battito entra nella coda (addBeat) e poi
    // condivisa da ECG, ART, pleth e bip: sv = gittata relativa 0..1 (0 = nessuna sistole efficace: deficit di polso),
    // pep = periodo di pre-eiezione dal picco R (s), mrr = RR medio del momento (forma dell'onda)
    double sv, pep, mrr;
} SLBeat;
static inline BOOL BQrs(const SLBeat *b) { return b->morph != SLMorphPOnly; }
static inline SLBeat MkBeat(double t, double rr, int morph, BOOL hasP, BOOL perfused) {
    SLBeat b = { t, rr, morph, hasP, perfused, 1.0, 0.0, 1.0, -1.0, 0, 0.0, 0.09, 0.8 };
    return b;
}

// Battito efficace "corrente": tau dal piede dell'onda, intervallo fino al piede successivo
typedef struct { double tau, rrNext, amp, mrr, onset; } SLPulse;

// ANDROID (12 derivazioni 22/11): fattori per derivazione indipendente [I, II, V1, V2, V3, V4, V5, V6] dei battiti di origine
// ventricolare (II = 1 e V5 = valore di prima: tracciato del monitor invariato) e degli sfondi
static const double K_WIDE[8] = {-0.30, 1.0, 0.80, 0.60, 0.20, -0.40, -0.90, -0.90};
static const double K_PACED[8] = {0.60, 1.0, -0.90, -1.00, -0.80, -0.60, -0.85, -0.70};
static const double K_PEA[8] = {0.60, 1.0, -0.50, -0.30, 0.40, 0.90, 1.15, 0.90};
static const double K_PVC[8] = {0.40, 1.0, -0.80, -1.00, -0.70, -0.60, -0.90, -0.80};
static const double K_ESC[8] = {0.20, 1.0, 0.70, 0.50, 0.10, -0.40, -0.85, -0.80};
static const double K_PACP[8] = {0.60, 1.0, 0.60, 0.60, 0.65, 0.70, 0.75, 0.70};
static const double DRIFT_PH[8] = {0.4, 0.0, 2.1, 2.5, 2.9, 0.8, 1.3, 1.7};
static const double VF_II[8] = {0.45, 1.0, 0.20, 0.30, 0.40, 0.30, 0.0, 0.25};
static const double VF_V[8] = {0.25, 0.0, 0.90, 1.10, 1.00, 1.00, 1.0, 0.70};
static const double AF_K[8] = {0.35, 1.0, 1.40, 1.00, 0.70, 0.55, 0.5, 0.40};
static const double ART_K[8] = {0.65, 1.0, 0.75, 0.85, 0.90, 0.90, 0.80, 0.70};   // artefatti (RCP, movimento, contatto)
// 05/12 aritmie nuove. Onde F del flutter tipico (antiorario): dente di sega NEGATIVO in II, III, aVF (I quasi piatta: III ≈ II),
// onde POSITIVE e distinte in V1, poco visibili in V5-V6. P retrograda della TPSV da rientro nodale: negativa in II/III/aVF
// (pseudo-S), positiva in V1 (pseudo-r'), ~60-70 ms dopo l'inizio del QRS. Fonti: ADENOSINA_TPSV_FLUTTER.md.
static const double FL_K[8] = {0.12, 1.0, -0.85, -0.55, -0.25, 0.15, 0.30, 0.35};
static const double RETRO_K[8] = {0.25, -1.0, 0.95, 0.55, 0.15, -0.20, -0.40, -0.45};
#define FL_FR 0.26          // s: intervallo onda F (nadir) -> picco R dei battiti condotti (costante nel flutter)
#define FL_NADIR 0.78       // fase del nadir dell'onda F nel ciclo

// ANDROID (sincronia polso 22/11): tempi di transito dal QRS (oltre al PEP del battito) e durata della salita sistolica
// (piede -> picco). Ritardi risultanti: ART radiale piede ~160-210 ms e picco ~260-310 ms dopo R; pleth al dito piede
// ~265-320 ms e picco ~425-480 ms (pulse transit time; letteratura: PEP 60-110 ms, PTT dito 250-350 ms al piede).
#define ART_TRANSIT 0.085
#define PLETH_TRANSIT 0.19
#define ART_UP 0.10
#define PLETH_UP 0.16

static inline double gauss(double x, double mu, double sigma) {
    double z = (x - mu) / sigma;
    return exp(-0.5 * z * z);
}

// MARK: - forme (funzioni C pure)

// Extrasistole ventricolare: QRS largo (~140 ms) senza P, T ampia discordante; pol = asse (foco diverso = segno/ampiezza)
static double ecgPvc(double tau, SLLead lead, double pol) {
    double s = (lead == SLLeadV ? -0.9 : 1.0) * pol;
    double v = 1.35 * gauss(tau, 0.000, 0.036) - 0.45 * gauss(tau, 0.075, 0.034);
    v += -0.42 * gauss(tau, 0.30, 0.07);
    return s * v;
}
// Scappamento idioventricolare: QRS molto largo (160-220 ms), lento, T larga discordante
static double ecgEscape(double tau, double rr, SLLead lead, double widen) {
    double s = lead == SLLeadV ? -0.85 : 1.0;
    double wf = 1.0 + 0.6 * MAX(0.0, MIN(1.0, widen));
    double v = 0.95 * gauss(tau, 0.0, 0.05 * wf) - 0.35 * gauss(tau, 0.11 * wf, 0.05 * wf);
    v += -0.30 * gauss(tau, MIN(0.42, rr * 0.3) + 0.05 * wf, 0.09);
    return s * v;
}
// ANDROID (audit 26/11, codice non usato): tolte ecgPac, ecgP, ecgWidened (abbozzi mai collegati); ecgNarrow ora è nel modello
// a 12 derivazioni (SFEcg12: II e V5 sono ESATTAMENTE il complesso di prima)

// PEA: complessi più larghi (~120 ms) e di ampiezza ridotta, T ampia e smussata
static double ecgPEA(double tau, double rr, SLLead lead) {
    double k = lead == SLLeadII ? 1.0 : 1.15;
    double v = 0.04 * gauss(tau, -0.17, 0.03);
    v += 0.72 * gauss(tau, 0.000, 0.026);
    v += -0.28 * gauss(tau, 0.065, 0.030);
    v += 0.20 * gauss(tau, MIN(0.36, rr * 0.45), 0.075);
    return k * v;
}
// Compressione toracica: artefatto ampio e lento sull'ECG (forma asimmetrica)
static double cprArtifact(double ph) { return 0.85 * gauss(ph, 0.18, 0.07) - 0.30 * gauss(ph, 0.45, 0.10); }
// ANDROID (EtCO2 RCP 22/11): oscillazione da compressione sul capnogramma (0..1): picco breve a ogni compressione
// (gas spinto fuori), ritorno durante il rilasciamento
static double capnoCompression(double ph) {
    if (ph < 0.25) return 0.5 - 0.5 * cos(M_PI * ph / 0.25);
    if (ph < 0.60) return 0.5 + 0.5 * cos(M_PI * (ph - 0.25) / 0.35);
    return 0.0;
}
// Onda di pressione generata dalla compressione (0..1)
static double cprPulse(double ph) {
    if (ph < 0.12) return 0.5 * (1 - cos(M_PI * ph / 0.12));
    return exp(-(ph - 0.12) / 0.16);
}
// Complesso stimolato (cattura elettrica): QRS largo ~160 ms e T ampia discordante
static double ecgPaced(double tau, double rr, SLLead lead) {
    double s = lead == SLLeadV ? -0.85 : 1.0;
    // ANDROID (difetti clinici 22/11, EF-01): il QRS stimolato SEGUE lo spike (a tau = -0,03): prima della stimolazione
    // nessuna deflessione, salita rapida dopo lo spike (prima la gaussiana partiva ~70 ms PRIMA dello spike)
    double w;
    if (tau <= -0.03) w = 0.0; else if (tau >= 0.0) w = 1.0; else { double x = (tau + 0.03) / 0.03; w = x * x * (3 - 2 * x); }
    double v = (1.30 * gauss(tau, 0.000, 0.040) - 0.50 * gauss(tau, 0.090, 0.045)) * w;
    v += -0.45 * gauss(tau, MIN(0.32, rr * 0.5), 0.085);
    return s * v;
}
static double ecgWide(double tau, double rr, SLLead lead) {
    // QRS largo (~160 ms) e T discordante, tipico TV monomorfa; polarità opposta in V
    double s = lead == SLLeadII ? 1.0 : -0.9;
    double v = 0.0;
    v +=  1.25 * gauss(tau, 0.000, 0.040);
    v += -0.55 * gauss(tau, 0.090, 0.040);
    v += -0.35 * gauss(tau, MIN(0.22, rr * 0.55), 0.06);
    return s * v;
}
// artefatto da movimento: oscillazioni lente della linea di base + raffiche irregolari più rapide (deterministico nel tempo)
static double motionArtifact(double t, NSInteger level) {
    if (level <= 0) return 0.0;
    double env = 0.5 + 0.5 * sin(2 * M_PI * 0.23 * t + 0.7); env *= env;            // raffiche che vanno e vengono
    double slow = 0.55 * sin(2 * M_PI * 0.61 * t) + 0.35 * sin(2 * M_PI * 1.37 * t + 1.1);
    double fast = 0.40 * sin(2 * M_PI * 3.9 * t + 0.4) + 0.30 * sin(2 * M_PI * 7.7 * t + 2.0) + 0.20 * sin(2 * M_PI * 11.3 * t + 0.9);
    return (level == 2 ? 1.1 : 0.35) * (slow + (0.4 + env) * fast);
}
// artefatto da contatto (operatore che tocca/scuote): sbalzi rapidi e ampi della linea di base con spike irregolari
static double touchArtifact(double t) {
    double jolt = 0.9 * sin(2 * M_PI * 2.3 * t) + 0.6 * sin(2 * M_PI * 5.1 * t + 0.8);
    double spikes = pow(MAX(0.0, sin(2 * M_PI * 3.3 * t + 1.7)), 12) * 2.2 - pow(MAX(0.0, sin(2 * M_PI * 2.7 * t + 0.3)), 14) * 1.8;
    return jolt + spikes + 0.35 * sin(2 * M_PI * 13.0 * t);
}
// ANDROID (sincronia polso 22/11): onda di polso nell'intervallo fino al piede successivo. La SALITA dura sempre uguale
// (il picco resta a distanza costante dal QRS a qualsiasi FC; solo se l'intervallo è cortissimo si accorcia); la
// discesa diastolica si comprime con l'RR medio e una correzione lineare porta a 0 esatto al piede successivo.
static inline double fitX(double a, double u, double up, double k) { return a < u ? a * up / u : up + (a - u) / k; }
static double fitPulse(double (*shape)(double), double up, double tau, double rr, double mrr) {
    if (tau < 0 || tau >= rr) return 0.0;
    double k = MIN(1.0, MAX(0.25, mrr) / 0.9);
    double u = MIN(up, 0.6 * rr);
    return MAX(0.0, shape(fitX(tau, u, up, k)) - shape(fitX(rr, u, up, k)) * (tau / rr));
}
static double plethPulse(double tau) {
    if (tau < 0) return 0.0;
    double up = PLETH_UP;
    if (tau < up) return 0.5 * (1 - cos(M_PI * tau / up));
    double d = tau - up;
    return exp(-d / 0.30) * 0.85 + 0.15 * exp(-d / 0.9) + 0.12 * gauss(d, 0.23, 0.035) * exp(-d / 0.5);
}
static double artPulse(double tau) {
    // 0..~1: salita rapida, spalla sistolica, incisura dicrota, decadimento diastolico
    if (tau < 0) return 0.0;
    double up = ART_UP;
    if (tau < up) return 0.5 * (1 - cos(M_PI * tau / up));
    double d = tau - up;
    double v = 0.78 * exp(-d / 0.17) + 0.22 * exp(-d / 0.55);
    v -= 0.11 * gauss(d, 0.21, 0.014);          // incisura
    v += 0.07 * gauss(d, 0.255, 0.035);         // onda dicrota
    return v;
}
static inline double bump(double x, double a, double b) { if (x < a || x > b) return 0.0; double y = sin(M_PI * (x - a) / (b - a)); return y * y; }

// linea dell'asistolia: nessun QRS, ma linea di base che ondeggia lentamente e irregolarmente
static double asystoleBaseline(double t, BOOL v5) {
    double ph = v5 ? 1.7 : 0.0;
    double wander = 0.11 * sin(2 * M_PI * 0.33 * t + ph + 0.8 * sin(2 * M_PI * 0.07 * t)) +
                    0.07 * sin(2 * M_PI * 0.71 * t + 0.4 + ph * 0.5) +
                    0.04 * sin(2 * M_PI * 1.27 * t + 1.3 + ph) * (0.6 + 0.4 * sin(2 * M_PI * 0.19 * t));
    double ripple = 0.012 * sin(2 * M_PI * 3.1 * t + ph) * (0.5 + 0.5 * sin(2 * M_PI * 0.23 * t));
    return (v5 ? 0.8 : 1.0) * (wander + ripple);
}

// MARK: - SLEcg12Capture

@implementation SLEcg12Capture
- (instancetype)initWithFs:(NSInteger)fs seconds:(double)seconds leads:(NSArray<NSData *> *)leads paceAt:(NSArray<NSNumber *> *)paceAt hr:(NSInteger)hr
                  measures:(SLEcgMeasures *)measures reading:(SLEcgReading *)reading electrodes:(BOOL)electrodes rhythm:(NSString *)rhythm
                     morph:(SLEcgMorph *)morph {
    if ((self = [super init])) {
        _fs = fs; _seconds = seconds; _leads = [leads copy]; _paceAt = [paceAt copy]; _hr = hr; _measures = measures; _reading = reading;
        _electrodes = electrodes; _rhythm = [rhythm copy]; _morph = morph;
        _sampleCount = leads.count ? (NSInteger)(leads[0].length / sizeof(float)) : 0;
    }
    return self;
}
- (const float *)lead:(NSInteger)l { return (l >= 0 && l < (NSInteger)_leads.count) ? (const float *)_leads[(NSUInteger)l].bytes : NULL; }
@end

// MARK: - WaveformEngine

@implementation WaveformEngine {
    int _rhythm;                                  // codice del ritmo
    double _hr, _rr, _etco2, _sys, _dia;
    BOOL _pulse, _signalValid;
    BOOL _peaNarrow;                              // ANDROID (EF-03)
    BOOL _weakSig;                                // ANDROID (perfusione 22/11): segnale SpO2 troppo debole
    double _perfusion;                            // 0.1..1: ampiezza pletismografica in funzione della PA
    BOOL _cpr;                                    // compressioni toraciche in corso
    NSInteger _motion;                            // movimenti del paziente: 0 no, 1 lievi, 2 marcati
    BOOL _touch;                                  // operatore che tocca il paziente
    double _cprStart;
    BOOL _ecgOn, _spo2On, _etco2On, _artOn;
    BOOL _padsOn, _artOccl, _spo2Occl;
    // pacing transcutaneo e shock
    BOOL _paceActive, _paceCapture, _paceMech;
    double _paceRate, _paceOut;
    BOOL _paceFalse;                              // ANDROID (funzioni 21/11): falsa cattura impostata
    double _nextPace, _lastBeatT;
    double _paces[16]; int _paceCount, _paceHead;
    double _shockAt;
    BOOL _searching;                              // SpO2 in ricerca (sonda appena messa)

    SLBeat _beats[SL_MAX_BEATS];
    int _beatCount, _beatHead;
    double _nextBeat;
    BOOL _started;

    double _breathStart, _breathPeriod;
    BOOL _breathStarted;
    BOOL _ventManual;
    // ANDROID (EtCO2 RCP 22/11): insufflazioni (copiate in array C), picco di ognuna, oscillazioni, frequenza delle compressioni
    double _breathT[SL_MAX_BREATHS], _breathC[SL_MAX_BREATHS]; int _breathN, _breathCN;
    NSArray *_breathTimesRef, *_breathCo2Ref;   // ultimi array copiati (confronto di identità; tenuti vivi: niente indirizzi riusati)
    double _co2Osc;
    double _cprPeriod, _cprPeriodNew;
    // ANDROID (ART RCP 22/11): pressione arteriosa in arresto
    double _artBase, _artBaseTarget, _artBaseTau, _artBaseAt;
    double _artAmp; BOOL _artFrozen;
    // ANDROID (sincronia polso 22/11): pressione dell'arresto (ultimo valore senza polso) e ritorno del polso
    double _artArrestV, _roscP0, _roscAt, _roscOn;
    // ANDROID (sincronia polso 22/11, EF-19): PA e perfusione usate dalle CURVE (costante ~0,8 s)
    double _sysC, _diaC, _perfC, _bpT;
    double _artLastV, _artLastT, _artBlendD, _artBlendAt;
    // ANDROID (audit 26/11, BUG-B2): perdita del polso sul pleth
    double _plLossAt, _plLastV, _plLastT, _plBlendD, _plBlendAt;

    unsigned int _seed;

    // ANDROID (transizioni ritmo 22/11): preludio del cambio di ritmo (copiato in array C)
    SLOnsetPlan *_plan;
    const SLOnsetBeat *_planBeats; NSInteger _planBeatCount;
    double _planDur; int _planFrom, _planTo;
    double _phAt[SL_MAX_PHASES]; NSInteger _phBg[SL_MAX_PHASES]; BOOL _phNative[SL_MAX_PHASES]; int _phN;
    double _planVfFrom, _planVfTo;
    double _planBase, _planDelta; NSInteger _planIdx; BOOL _planCoreDone;
    double _lastT;                                // istante più avanti già chiesto
    // ANDROID (ampiezza FV 22/11)
    double _vfAmp;
    double _vfK, _vfKOld, _vfTc, _vfTau0;

    // ANDROID (12 derivazioni 22/11): morfologia dell'ECG e blocchi AV come disturbo di CONDUZIONE
    SLEcgMorph *_morphNow;
    SLEcgModel *_model; const SLEcgModelC *_mc;
    int _avMode; double _atrial; BOOL _escJunc;
    double _avNextP; int _avIdx, _avN, _avSeq; double _avNextV;
    double _lastQrsT; int _beatSeq;
    BOOL _paceCaptureNow, _avActiveNow;
    SLBeat _hist[SL_HIST]; int _histCount, _histHead;
    double _paceHist[64]; int _paceHistCount, _paceHistHead;
    // cambi di ritmo recenti (istante, ritmo): la carta 12D ridisegna gli ultimi 10 s con il ritmo di allora
    double _rhT[8]; int _rhR[8]; int _rhN, _rhHead;
    SLBeat *_capBeats; int _capN; BOOL _capOn;   // durante la cattura 12D: battiti dello storico al posto dell'anello

    // ANDROID (funzioni mancanti 22/11) — linea arteriosa (IN-03/OP-04), PVC (IN-13), PPV (OP-05), elettrodi (IN-10)
    NSInteger _lnDamp; double _lnOffset; BOOL _lnOccl; double _lnZeroUntil, _lnFlushAt;
    BOOL _cvpOn; double _cvpMean; int _cvpWave; BOOL _cvpNoZero;   // cvpWave: 0 normal, 1 large_v, 2 tamponade
    BOOL _ventMech; double _ventStartE, _ppvE;
    int _elOff; NSInteger _ecgNoiseE; BOOL _limbRevE, _afibNow;
    // 05/12 aritmie nuove: fase delle onde F (cicli; continua ai cambi di frequenza), conduzione (0 = variabile), giro della torsione
    double _flRate, _flRateOld, _flPh0, _flTc; int _flK, _flVarI; int _tdpN;
    // filtro del 2° ordine del trasduttore (stato: le query sono a tempi non decrescenti)
    double _fY, _fV, _fT, _fU, _occlMean, _occlT;
}

- (instancetype)initWithSeed:(unsigned int)seed {
    if ((self = [super init])) {
        _seed = seed ? seed : 1;
        _rhythm = RSinus; _hr = 80; _rr = 16; _etco2 = 35; _sys = 120; _dia = 80;
        _pulse = YES; _signalValid = YES; _perfusion = 0.0;
        _ecgOn = _spo2On = _etco2On = _artOn = YES;
        _cprPeriod = _cprPeriodNew = 60.0 / 110.0;
        _artBaseTau = 1.0;
        _artArrestV = -1; _roscP0 = -1; _roscOn = -1;
        _sysC = _diaC = _perfC = -1; _artLastV = -1;
        _plLossAt = -1; _plLastV = -1; _plBlendAt = -1;
        _vfAmp = 1.0; _vfK = _vfKOld = 1.0;
        _morphNow = [SLEcgMorph NORMAL]; _model = [SFEcg12 model:_morphNow]; _mc = _model.c;
        _avMode = AVNone; _atrial = 80; _avNextP = -1; _avN = 4; _avNextV = -1;
        _cvpMean = 6.0; _fT = -1; _occlMean = -1; _occlT = -1;
        _capBeats = calloc(SL_HIST, sizeof(SLBeat));
        _flRate = _flRateOld = 5.0; _flK = 2;                 // 05/12: 300/min, 2:1
    }
    return self;
}
- (instancetype)init { return [self initWithSeed:12345]; }
- (void)dealloc { free(_capBeats); }

// stesso generatore di sempre (aritmetica a 32 bit senza segno)
- (double)rand01 {
    _seed = _seed * 1103515245u + 12345u;
    return ((_seed >> 8) & 0xFFFFFF) / (double)0x1000000;
}
- (double)lastT { return _lastT; }

static inline double vfWarp(__unsafe_unretained WaveformEngine *e, double t);
static inline double flPhase(__unsafe_unretained WaveformEngine *e, double t);

// MARK: - aggiornamento dall'istantanea

- (void)setPlan:(SLOnsetPlan *)p {
    _plan = p;
    if (!p) { _planBeats = NULL; _planBeatCount = 0; _phN = 0; return; }
    _planBeats = p.beats; _planBeatCount = p.beatCount; _planDur = p.duration;
    _planFrom = RCode(p.from); _planTo = RCode(p.to);
    _planVfFrom = p.vfAmpFrom; _planVfTo = p.vfAmpTo;
    NSArray<SLOnsetPhase *> *ph = p.phases;
    _phN = (int)MIN((NSInteger)ph.count, SL_MAX_PHASES);
    for (int i = 0; i < _phN; i++) { SLOnsetPhase *x = ph[i]; _phAt[i] = x.at; _phBg[i] = x.bg; _phNative[i] = x.native; }
}
static inline int phaseIdx(__unsafe_unretained WaveformEngine *e, double off) {
    int k = 0;
    for (int i = 0; i < e->_phN; i++) if (off >= e->_phAt[i]) k = i;
    return k;
}

// Aggiorna i parametri (ritmo, FC, PA, FR, EtCO2, stato dei sensori...).
- (void)updateWithSnapshot:(SLSnapshot *)s {
    int rc = RCode(s.rhythm);
    if (rc != _rhythm) { _rhHead = (_rhHead + 1) % 8; _rhT[_rhHead] = _lastT; _rhR[_rhHead] = rc; if (_rhN < 8) _rhN++; }   // ANDROID (12 derivazioni 22/11)
    _rhythm = rc;
    double hrOld = _hr;
    _hr = (double)s.heartRate;
    // ANDROID (audit 26/11, BUG-A7): FC molto bassa poi alzata (es. 10 → 80): il prossimo QRS era programmato con il vecchio RR
    // (fino a 6 s di ECG piatto). Si anticipa alla nuova FC, solo il battito non ancora in coda (nextBeat sta sempre oltre
    // lastT + SL_LOOKAHEAD: niente di già disegnato si sposta, l'onda P ha il suo anticipo). Non durante preludi, blocchi AV e
    // stimolazione: lì i battiti li programma il piano, gli atri o il pacemaker.
    if (_started && _hr > hrOld && _hr >= 1.0 && _plan == nil && _avMode == AVNone && !_paceCapture) {
        double want = MAX(_lastT + SL_LOOKAHEAD, _lastBeatT + 60.0 / _hr);
        if (_nextBeat > want + 0.05) _nextBeat = want;
    }
    _rr = (double)s.respRate;
    _etco2 = (double)s.etco2;
    _sys = (double)s.systolic; _dia = (double)s.diastolic;
    if (s.cprActive && !_cpr) _cprStart = -1.0;   // il primo campione fissa l'inizio delle compressioni
    _cpr = s.cprActive;
    _ventManual = s.ventilationManual;
    NSArray *bt = s.breathTimes, *bc = s.breathCo2;
    if (bt != _breathTimesRef) {
        _breathTimesRef = bt;
        NSInteger n = (NSInteger)bt.count, from = MAX(0, n - SL_MAX_BREATHS);
        _breathN = (int)(n - from);
        for (NSInteger i = from; i < n; i++) _breathT[i - from] = [bt[(NSUInteger)i] doubleValue];
        _breathCo2Ref = nil;   // gli indici del picco seguono quelli dei tempi
    }
    if (bc != _breathCo2Ref) {
        _breathCo2Ref = bc;
        NSInteger n = (NSInteger)bt.count, from = MAX(0, n - SL_MAX_BREATHS);   // stesso spostamento dei tempi (liste parallele)
        _breathCN = 0;
        for (NSInteger i = from; i < (NSInteger)bc.count && i - from < SL_MAX_BREATHS; i++) { _breathC[i - from] = [bc[(NSUInteger)i] doubleValue]; _breathCN = (int)(i - from + 1); }
    }
    _co2Osc = s.co2CompressionAmp;                                          // ANDROID (EtCO2 RCP 22/11)
    _artBase = s.artCprBase; _artBaseTarget = s.artCprBaseTarget; _artBaseTau = MAX(0.1, s.artCprBaseTau);   // ANDROID (ART RCP 22/11)
    _artBaseAt = s.artCprBaseAt; _artAmp = s.artCprAmp; _artFrozen = s.artCprPaused;
    _cprPeriodNew = 60.0 / MAX(40.0, MIN(200.0, s.cprCompressionRate));
    _motion = s.patientMotion;
    _touch = s.operatorTouch;
    // ANDROID (perfusione 22/11): dalla PAM (cuore: perfusionFraction, smussata); prima dalla sola sistolica
    _perfusion = MAX(0.08, MIN(1.0, s.perfusionFraction)); _weakSig = s.spo2WeakSignal;
    if (_pulse && !s.pulsePresent) _plLossAt = _lastT; else if (s.pulsePresent) { _plLossAt = -1.0; _plBlendAt = -1.0; }   // ANDROID (audit 26/11, BUG-B2)
    _pulse = s.pulsePresent;
    _signalValid = s.spo2SignalValid;
    _ecgOn = s.ecgConnected; _spo2On = s.spo2Connected;
    _etco2On = s.etco2Connected; _artOn = s.artConnected; _artOccl = s.artCuffOccluded; _spo2Occl = s.spo2CuffOccluded;
    _padsOn = s.padsConnected;
    SLDefibInfo *d = s.defib;
    _paceActive = d.paceActive; _paceCapture = d.paceCapture; _paceMech = d.paceMechanical;
    _peaNarrow = s.peaNarrow;                                   // ANDROID (EF-03)
    _paceFalse = d.paceFalseCapture;   // ANDROID (funzioni 21/11)
    _paceRate = MAX(30.0, (double)d.paceRate); _paceOut = (double)d.paceOutput;
    _shockAt = d.lastShockAt;
    _searching = s.spo2Searching;
    if (s.spo2LowPerfusionFlag) _perfusion = MIN(_perfusion, 0.35);   // bassa perfusione impostata dall'istruttore (precedenza)
    // ANDROID (ampiezza FV 22/11)
    _vfAmp = MAX(0.0, s.vfAmplitudeMv);
    double k = MAX(0.5, MIN(1.6, s.vfFrequencyScale));
    if (fabs(k - _vfK) > 1e-3) { _vfTau0 = vfWarp(self, _lastT); _vfKOld = _vfK; _vfK = k; _vfTc = _lastT; }
    // ANDROID (12 derivazioni 22/11)
    SLEcgMorph *em = s.ecgMorph ?: [SLEcgMorph NORMAL];
    if (em != _morphNow && ![em isEqual:_morphNow]) { _morphNow = em; _model = [SFEcg12 model:_morphNow]; _mc = _model.c; }
    int am = s.avBlockActive ? AVCode(em.avBlock) : AVNone;
    if (am != _avMode) { _avMode = am; _avNextP = -1.0; _avNextV = -1.0; _avIdx = 0; _avN = [self avNextN]; }
    _atrial = (double)s.atrialRate; _escJunc = [em.escape isEqualToString:@"junctional"];
    _avActiveNow = s.avBlockActive; _paceCaptureNow = d.paceCapture;
    // ANDROID (transizioni ritmo 22/11)
    [self updatePlan:s];
    // ANDROID (funzioni mancanti 22/11): linea arteriosa, PVC, ventilatore (PPV), elettrodi
    _lnDamp = s.artDamping; _lnOffset = s.artOffset; _lnOccl = s.artOccluded; _lnZeroUntil = s.artZeroing ? s.artZeroingUntil : 0.0;
    _lnFlushAt = s.artFlushAt; _cvpOn = s.cvpConnected; _cvpMean = (double)s.cvp;
    _cvpWave = [s.cvpWave isEqualToString:@"large_v"] ? 1 : ([s.cvpWave isEqualToString:@"tamponade"] ? 2 : 0);
    _cvpNoZero = s.cvpNeedsZero;
    _ventMech = [s.ventMode isEqualToString:@"ventilator"] && !s.ventDisconnected; _ventStartE = s.ventStartAt; _ppvE = s.ppv;
    NSString *eo = s.ecgElectrodeOff;
    _elOff = !eo ? ElNone : ([eo isEqualToString:@"ra"] ? ElRA : ([eo isEqualToString:@"la"] ? ElLA : ([eo isEqualToString:@"ll"] ? ElLL : ([eo isEqualToString:@"v"] ? ElV : ElNone))));
    if (eo && _elOff == ElNone) _elOff = -1;   // valore sconosciuto: «staccato» ma nessuna derivazione piatta (come il Kotlin)
    _ecgNoiseE = s.ecgNoise; _limbRevE = s.limbReversal; _afibNow = rc == RAF || rc == RFlutter;
    // 05/12: flutter: frequenza delle onde F = FC ventricolare x conduzione (variabile: 300/min); fase continua al cambio
    NSString *fc = s.flutterConduction;
    _flK = [fc isEqualToString:@"3:1"] ? 3 : ([fc isEqualToString:@"4:1"] ? 4 : ([fc isEqualToString:@"variable"] ? 0 : 2));
    if (rc == RFlutter) {
        double a = _flK > 0 ? MAX(200.0, MIN(360.0, _hr * _flK)) : 300.0;
        if (fabs(a / 60.0 - _flRate) > 1e-3) { _flPh0 = flPhase(self, _lastT); _flRateOld = _flRate; _flRate = a / 60.0; _flTc = _lastT; }
    }
}

static inline double vfWarp(__unsafe_unretained WaveformEngine *e, double t) { return e->_vfTau0 + (t - e->_vfTc) * (t >= e->_vfTc ? e->_vfK : e->_vfKOld); }
// 05/12: fase delle onde F del flutter (in cicli)
static inline double flPhase(__unsafe_unretained WaveformEngine *e, double t) { return e->_flPh0 + (t - e->_flTc) * (t >= e->_flTc ? e->_flRate : e->_flRateOld); }
// istante di un QRS condotto agganciato all'onda F più vicina (intervallo F-R costante)
static inline double flSnap(__unsafe_unretained WaveformEngine *e, double t) {
    double c = flPhase(e, t - FL_FR) - FL_NADIR;
    return t + (round(c) - c) / MAX(1.0, e->_flRate);
}

// MARK: - ANDROID (funzioni mancanti 22/11) — linea arteriosa, PVC, PPV

/** fattore della variazione respiratoria dell'onda di polso: col ventilatore sale all'insufflazione e cala 1,5-3 s dopo (PPV),
 *  in respiro spontaneo la piccola variazione di prima */
static double respPulseMod(__unsafe_unretained WaveformEngine *e, double t, double k) {
    if (e->_ventMech && e->_rr > 0 && e->_ventStartE > 0) {
        double P = 60.0 / e->_rr, ti = MIN(1.4, 0.32 * P);
        double x = fmod(fmod(t - e->_ventStartE, P) + P, P) - (P - ti); if (x < 0) x += P;
        return 1.0 + k * e->_ppvE * (0.3 * bump(x, 0.0, 1.0) - 0.7 * bump(x, 1.5, 3.0));
    }
    return (e->_rr > 0 && k == 1.0) ? 0.97 + 0.03 * sin(2 * M_PI * e->_rr / 60.0 * t) : 1.0;
}

// mmHg: pressione arteriosa letta dal trasduttore (zero, lavaggio, smorzamento, livello, occlusione)
- (double)artAt:(NSTimeInterval)t {
    double raw = [self artTrueAt:t];
    if (!_artOn || _artOccl) { _fT = -1.0; _occlMean = -1.0; return raw; }
    if (t < _lnZeroUntil) { _fT = -1.0; return 0.15 * sin(2 * M_PI * 0.7 * t); }          // azzeramento: aperto all'aria
    double u = raw;
    if (_lnOccl) {                                                                        // non pulsatile: la media, piatta
        if (_occlMean < 0 || t - _occlT > 2 || t < _occlT) _occlMean = raw;
        _occlMean += (raw - _occlMean) * MIN(1.0, MAX(0.0, t - _occlT) / 2.5); _occlT = t;
        u = _occlMean + 0.3 * sin(2 * M_PI * 0.2 * t);
    } else _occlMean = -1.0;
    BOOL inFlush = _lnFlushAt > 0 && t >= _lnFlushAt && t < _lnFlushAt + 4.0;
    if (inFlush && t < _lnFlushAt + 1.2) u = 300.0;                                        // sacca a 300 mmHg: onda quadra
    u += _lnOffset;
    if (_lnDamp == 0 && !inFlush) { _fT = t; _fY = u; _fV = 0.0; _fU = u; return u; }
    // ANDROID (audit 26/11, PERF-F10): niente oggetti a ogni sottocampione dell'ART
    double fn = _lnDamp == 1 ? 3.5 : (_lnDamp == 2 ? 11.0 : 18.0), z = _lnDamp == 1 ? 1.4 : (_lnDamp == 2 ? 0.12 : 0.35);
    if (_fT < 0 || t < _fT || t - _fT > 0.5) { _fT = t; _fY = u; _fV = 0.0; _fU = u; return u; }
    double w = 2 * M_PI * fn;
    int n = MAX(1, (int)((t - _fT) / 0.002));
    double h = (t - _fT) / n;
    for (int i = 1; i <= n; i++) {
        double ui = _fU + (u - _fU) * i / n;
        double a = w * w * (ui - _fY) - 2 * z * w * _fV;
        _fV += a * h; _fY += _fV * h;
    }
    _fT = t; _fU = u;
    return _fY;
}

// mmHg: pressione venosa centrale (onde a, c, v; discese x, y), dalla media impostata e dai battiti dell'ECG
- (double)cvpAt:(NSTimeInterval)t {
    [self scheduleUntil:t];
    if (!_cvpOn) return 0.0;
    if (t < _lnZeroUntil) return 0.1 * sin(2 * M_PI * 0.7 * t);
    double v = _cvpMean + _lnOffset;
    // respiro: in spontaneo cala in inspirazione, col ventilatore sale all'insufflazione
    if (_ventMech) v += 1.2 * (respPulseMod(self, t, 1.0 / MAX(0.05, _ppvE)) - 1.0);
    else if (_rr > 0) v += 0.9 * sin(2 * M_PI * _rr / 60.0 * t);
    if (!_pulse) { if (_cpr) v += 6.0 * cprPulse([self cprPhaseAt:t]); return v; }
    double amp = 1.6 + 0.08 * _cvpMean;
    double kv = _cvpWave == 1 ? 3.0 : 1.0;
    double ky = _cvpWave == 2 ? 0.15 : 1.0;
    double kx = _cvpWave == 2 ? 1.6 : 1.0;
    for (int i = 0; i < _beatCount; i++) {
        const SLBeat *b = &_beats[(_beatHead + i) % SL_MAX_BEATS];
        if (!BQrs(b)) continue;
        double tau = t - b->t;
        if (tau < -0.3 || tau > 1.2) continue;
        double w = 0.0;
        if (b->hasP && !_afibNow) w += 0.9 * gauss(tau, -0.06, 0.045);                 // a: contrazione atriale
        w += 0.45 * gauss(tau, 0.07, 0.03);                                            // c: chiusura della tricuspide
        w -= 0.55 * kx * gauss(tau, 0.20, 0.06);                                       // discesa x
        w += 0.75 * kv * gauss(tau, 0.40, 0.07);                                       // v: riempimento atriale
        w -= 0.55 * ky * gauss(tau, 0.56, 0.07);                                       // discesa y
        v += amp * w;
    }
    return v;
}

// MARK: - ANDROID (transizioni ritmo 22/11) — preludio

- (void)updatePlan:(SLSnapshot *)s {
    SLOnsetPlan *p = s.rhythmOnset;
    SLOnsetPlan *cur = _plan;
    if (p) {
        if (!cur || cur.id_ != p.id_) {
            if (cur) [self dropBeatsAfter:_lastT + 0.2];              // preludio interrotto e sostituito
            [self setPlan:p]; _planIdx = 0; _planCoreDone = NO;
            double b = s.rhythmOnsetStartAt;
            if (p.anchor) {
                // aggancio al prossimo battito del ritmo di partenza non ancora a schermo: il piano lo sostituisce
                double cand = -1.0;
                for (int i = 0; i < _beatCount; i++) { double bt = [self beatAt:i]->t; if (bt > _lastT + 0.2) { cand = bt; break; } }
                if (cand < 0) cand = MAX(_nextBeat, _lastT + 0.2);
                b = MAX(b, cand);
                [self dropBeatsAfter:b - 0.001]; _nextBeat = MAX(_nextBeat, b);
            }
            _planDelta = b - s.rhythmOnsetStartAt;
        }
        _planBase = s.rhythmOnsetStartAt + _planDelta;
    } else if (cur && !_planCoreDone) {
        // il cuore ha finito: se il ritmo è quello di arrivo si completa il piano (pochi decimi di secondo), altrimenti
        // è stato interrotto (scarica, reset, ritmo diverso): si toglie subito
        if (_rhythm == _planTo) _planCoreDone = YES;
        else { [self dropBeatsAfter:_lastT + 0.2]; [self setPlan:nil]; }
    }
}

- (void)dropBeatsAfter:(double)t {
    while (_beatCount > 0 && [self beatAt:_beatCount - 1]->t > t) _beatCount--;
    while (_histCount > 0 && _hist[(_histHead + _histCount - 1) % SL_HIST].t > t) _histCount--;          // ANDROID (12 derivazioni 22/11)
    _lastQrsT = 0.0; for (int i = 0; i < _beatCount; i++) if (BQrs([self beatAt:i])) _lastQrsT = [self beatAt:i]->t;
    _avNextP = -1.0; _avNextV = -1.0;
    _lastBeatT = _beatCount > 0 ? [self beatAt:_beatCount - 1]->t : 0.0;
    if (_nextBeat > t + 0.001) _nextBeat = MAX(t, _lastBeatT + 0.25);
}

static inline double planEnd(__unsafe_unretained WaveformEngine *e) { return e->_plan ? e->_planBase + e->_planDur : 0.0; }
static inline BOOL inPlan(__unsafe_unretained WaveformEngine *e, double t) { return e->_plan && t >= e->_planBase && t < e->_planBase + e->_planDur; }

// ritmo da disegnare all'istante t: durante il preludio quello di partenza, dopo la fine quello di arrivo
static inline int rhythmAt(__unsafe_unretained WaveformEngine *e, double t) {
    if (!e->_plan) return e->_rhythm;
    return t >= e->_planBase + e->_planDur ? e->_planTo : (t >= e->_planBase ? e->_planFrom : e->_rhythm);
}

// i battiti propri del ritmo di partenza sono soppressi nelle fasi del piano che non li vogliono: primo istante permesso
- (double)nativeAllowedFrom:(double)tb {
    if (!_plan) return tb;
    if (tb < _planBase || tb >= _planBase + _planDur) return tb;
    double off = tb - _planBase;
    if (_phN == 0 || _phNative[phaseIdx(self, off)]) return tb;
    for (int i = 0; i < _phN; i++) if (_phAt[i] > off && _phNative[i]) return _planBase + _phAt[i];
    return _planBase + _planDur;
}

static int morphOfKind(NSInteger k) {
    switch (k) {
        case SLBeatSinus: case SLBeatNarrow: return SLMorphNarrow;
        case SLBeatPAC: return SLMorphPAC;
        case SLBeatPVC: return SLMorphPVC;
        case SLBeatVT: return SLMorphWide;
        case SLBeatPolyVT: return SLMorphPoly;
        case SLBeatEscape: return SLMorphEscape;
        case SLBeatPOnly: return SLMorphPOnly;
        case SLBeatWidened: return SLMorphWidened;
        case SLBeatPEA: return SLMorphPEA;
        case SLBeatSVT: return SLMorphSVT;                                   // 05/12
        default: return SLMorphNarrow;
    }
}

// MARK: - Programmazione battiti

- (double)nextIntervalForRhythm:(int)r {
    double base = 60.0 / MAX(_hr, 1.0);
    if (r == RAF) return base * (0.6 + 0.8 * [self rand01]);
    if (r == RVT) return base * (0.98 + 0.04 * [self rand01]);
    if (r == RSVT) return base * (0.995 + 0.01 * [self rand01]);           // 05/12: rientro: molto regolare
    if (r == RTdP) return base * (0.88 + 0.24 * [self rand01]);            // 05/12: torsione: un po' irregolare
    return base * (0.97 + 0.06 * [self rand01]);
}

- (SLBeat *)beatAt:(int)i { return &_beats[(_beatHead + i) % SL_MAX_BEATS]; }

- (void)addBeat:(SLBeat)b {
    if (BQrs(&b)) [self systoleOf:&b];                                // ANDROID (sincronia polso 22/11)
    // ANDROID (12 derivazioni 22/11): numero progressivo (alternanza elettrica), ultimo QRS, storico per la carta 12D
    if (BQrs(&b)) { _beatSeq++; b.seq = _beatSeq; }
    int idx = (_beatHead + _beatCount) % SL_MAX_BEATS;
    if (_beatCount == SL_MAX_BEATS) { _beatHead = (_beatHead + 1) % SL_MAX_BEATS; _beatCount--; idx = (_beatHead + _beatCount) % SL_MAX_BEATS; }
    _beats[idx] = b;
    _beatCount++;
    _lastBeatT = b.t;
    if (BQrs(&b)) _lastQrsT = b.t;
    [self histPush:b];
}
// ANDROID (sincronia polso 22/11): sistole meccanica del QRS appena programmato. Il riempimento dipende dall'intervallo dal
// QRS PRECEDENTE (Frank-Starling): con un RR come quello medio la gittata è piena (l'onda raggiunge la PA impostata), con un
// battito precoce (extrasistole, FA con RR corto) è piccola e sotto ~35% del RR medio (o sotto ~0,16 s assoluti) la valvola
// aortica non si apre: QRS senza onda di polso (deficit). Mai oltre il valore impostato. Il periodo di pre-eiezione (PEP,
// dal picco R all'apertura aortica) si accorcia un po' in tachicardia (~105 ms a 60/min, ~75 ms a 140/min), è più lungo
// nei battiti ventricolari/stimolati (attivazione asincrona) e in quelli poco riempiti.
- (void)systoleOf:(SLBeat *)b {
    double mrr = 60.0 / MAX(_paceCapture ? _paceRate : _hr, 1.0);
    double prev = (_lastQrsT > 0 && b->t > _lastQrsT) ? b->t - _lastQrsT : mrr;
    double rel = prev / mrr;
    double sv = !b->perfused ? 0.0 : MIN(1.0, MAX(0.0, (rel - 0.35) / 0.65)) * MIN(1.0, MAX(0.0, (prev - 0.16) / 0.08));
    if (sv < 0.12) sv = 0.0;
    BOOL ventr = b->morph == SLMorphWide || b->morph == SLMorphPVC || b->morph == SLMorphPoly || b->morph == SLMorphEscape ||
                 b->morph == SLMorphPaced || b->morph == SLMorphPEA;
    b->sv = sv; b->mrr = mrr;
    b->pep = MIN(0.14, MAX(0.07, MIN(0.12, 0.06 + 0.04 * MIN(prev, 1.5))) + (ventr ? 0.02 : 0.0) + 0.02 * (1.0 - sv));
}
- (void)histPush:(SLBeat)b {
    if (_histCount == SL_HIST) { _histHead = (_histHead + 1) % SL_HIST; _histCount--; }
    _hist[(_histHead + _histCount) % SL_HIST] = b; _histCount++;
}
// ANDROID (12 derivazioni 22/11): inserimento in ordine di tempo (onde P del BAV 3° durante la stimolazione con cattura)
- (void)insertBeatSorted:(SLBeat)b {
    if (_beatCount == SL_MAX_BEATS) { _beatHead = (_beatHead + 1) % SL_MAX_BEATS; _beatCount--; }
    int i = _beatCount;
    _beats[(_beatHead + i) % SL_MAX_BEATS] = b; _beatCount++;
    while (i > 0 && [self beatAt:i - 1]->t > b.t) { int k0 = (_beatHead + i - 1) % SL_MAX_BEATS, k1 = (_beatHead + i) % SL_MAX_BEATS; SLBeat x = _beats[k0]; _beats[k0] = _beats[k1]; _beats[k1] = x; i--; }
    if (_histCount == SL_HIST) { _histHead = (_histHead + 1) % SL_HIST; _histCount--; }
    int j = _histCount;
    _hist[(_histHead + j) % SL_HIST] = b; _histCount++;
    while (j > 0 && _hist[(_histHead + j - 1) % SL_HIST].t > b.t) { int k0 = (_histHead + j - 1) % SL_HIST, k1 = (_histHead + j) % SL_HIST; SLBeat x = _hist[k0]; _hist[k0] = _hist[k1]; _hist[k1] = x; j--; }
    _lastBeatT = MAX(_lastBeatT, b.t);
}

// MARK: - ANDROID (12 derivazioni 22/11) — blocchi AV (conduzione)

// lunghezza del prossimo ciclo (onde P per ciclo; l'ultima non condotta nei Mobitz): sequenze fisse, varie ma ripetibili
- (int)avNextN {
    _avSeq++;
    static const int m1[8] = {4, 3, 5, 4, 4, 3, 5, 4}, m2[8] = {4, 5, 3, 4, 6, 4, 3, 5}, hg[6] = {3, 3, 4, 3, 2, 3};
    switch (_avMode) {
        case AVMobitz1: return m1[_avSeq % 8];
        case AVMobitz2: return m2[_avSeq % 8];
        case AV2to1: return 2;
        case AVHigh: return hg[_avSeq % 6];
        default: return 1;
    }
}

// Prossimo evento della conduzione AV (onda P non condotta, battito condotto con il suo PR, scappamento): NO = oltre il
// limite di programmazione. Le onde P marciano alla frequenza atriale indipendentemente dai QRS.
- (BOOL)avStep:(double)t {
    int r = _rhythm;
    double pp = 60.0 / MAX(20.0, MIN(200.0, _atrial));
    BOOL atria = r != RAF;
    if (_avNextP < 0 || _avNextP < _lastT - 2.0) { _avNextP = MAX(_lastT + 0.05, MAX(_lastBeatT + 0.30, _nextBeat - 0.20)); _avIdx = 0; }
    if (_avMode == AVThird || r == RAsys) {
        // dissociazione AV: P sempre non condotte; QRS di scappamento alla FC impostata (in asistolia nessuno)
        BOOL esc = _avMode == AVThird && r != RAsys && _hr >= 1.0;
        if (esc && (_avNextV < 0 || _avNextV < _lastT - 2.0)) _avNextV = MAX(_lastT + 0.3, _lastQrsT + 60.0 / MAX(_hr, 1.0));
        double tP = atria ? _avNextP : DBL_MAX;
        double tV = esc ? _avNextV : DBL_MAX;
        if (MIN(tP + 0.06, tV) > t + SL_LOOKAHEAD + 0.06) return NO;
        if (tP <= tV) {
            [self addBeat:MkBeat(tP, 1.0, SLMorphPOnly, NO, NO)];
            _avNextP = tP + pp * (0.985 + 0.03 * [self rand01]);
        } else {
            double tv = MAX(tV, _lastQrsT + 0.30);
            double rrv = tv - _lastQrsT;
            if (_escJunc) [self addBeat:MkBeat(tv, rrv, SLMorphNarrow, NO, _pulse)];
            else { SLBeat b = MkBeat(tv, rrv, SLMorphEscape, NO, _pulse); b.widen = 0.15; [self addBeat:b]; }
            _avNextV = tv + 60.0 / MAX(_hr, 1.0) * (0.98 + 0.04 * [self rand01]);
        }
    } else {
        BOOL conducts = YES; double pr = 0.17;
        switch (_avMode) {
            case AVFirst: pr = _mc->prFixed > 0 ? _mc->prFixed : 0.28; break;
            case AVMobitz1: conducts = _avIdx < _avN - 1; pr = 0.20 + 0.20 * (1 - pow(0.5, (double)_avIdx)); break;   // incrementi decrescenti
            case AVMobitz2: conducts = _avIdx < _avN - 1; break;                                                       // PR costante
            default: conducts = _avIdx == 0; break;                                                                     // 2:1, 3:1
        }
        if (_hr < 1.0) conducts = NO;
        pr = MIN(pr, 0.8 * pp);
        if (_avNextP - 0.10 - pr > t + SL_LOOKAHEAD) return NO;
        double tR = _avNextP + pr - 0.05 - _mc->qrsOn * _mc->qrsK;
        if (conducts && tR > _lastQrsT + 0.25) {
            SLBeat b = MkBeat(tR, _lastQrsT > 0 ? tR - _lastQrsT : 60.0 / MAX(_hr, 1.0), SLMorphNarrow, YES, _pulse); b.pr = pr;
            [self addBeat:b];
        } else [self addBeat:MkBeat(_avNextP, 1.0, SLMorphPOnly, NO, NO)];
        _avNextP += pp * (_avMode == AVFirst ? 0.97 + 0.06 * [self rand01] : 0.985 + 0.03 * [self rand01]);
        _avIdx++; if (_avIdx >= _avN) { _avIdx = 0; _avN = [self avNextN]; }
    }
    _nextBeat = MAX(_nextBeat, _lastBeatT + 0.25);
    return YES;
}

- (void)schedulePacerUntil:(double)t {
    if (!_paceActive) { _nextPace = 0; return; }
    if (_nextPace <= 0 || _nextPace < t - 1.0) _nextPace = t + 0.05;
    while (_nextPace <= t + SL_LOOKAHEAD) {
        _paces[(_paceHead + _paceCount) % 16] = _nextPace;
        if (_paceCount == 16) _paceHead = (_paceHead + 1) % 16; else _paceCount++;
        // ANDROID (12 derivazioni 22/11): storico degli spike per la carta 12D
        _paceHist[(_paceHistHead + _paceHistCount) % 64] = _nextPace;
        if (_paceHistCount == 64) _paceHistHead = (_paceHistHead + 1) % 64; else _paceHistCount++;
        double rr = 60.0 / _paceRate;
        // cattura: complesso largo subito dopo lo spike (non dentro il refrattario del battito precedente)
        // ANDROID (difetti clinici 22/11, EF-02): refrattarietà solo dopo un QRS (lastQrsT): le onde P non condotte del BAV 3°
        // (programmate in anticipo) non rendono refrattario il ventricolo; prima ~30% degli spike non catturavano a caso
        if (_paceCapture && _nextPace + 0.03 > _lastQrsT + 0.25) [self addBeat:MkBeat(_nextPace + 0.03, rr, SLMorphPaced, NO, _paceMech)];
        _nextPace += rr;
    }
}

- (void)scheduleUntil:(double)t {
    if (!_started) { _nextBeat = t; _started = YES; }
    if (t > _lastT) _lastT = t;                 // ANDROID (EF-12-01): anche durante la cattura (carta 12D, preludi, FV)
    [self schedulePacerUntil:t];
    if (_paceCapture) {                         // stimolazione efficace: il ritmo proprio è soppresso (overdrive)
        // ANDROID (12 derivazioni 22/11): nel BAV 3° gli atri continuano: le onde P marciano anche sotto la stimolazione
        if (_avMode == AVThird && _rhythm != RAF) {
            double pp = 60.0 / MAX(20.0, MIN(200.0, _atrial));
            if (_avNextP < 0 || _avNextP < t - 2.0) _avNextP = t + 0.1;
            while (_avNextP <= t + SL_LOOKAHEAD) { [self insertBeatSorted:MkBeat(_avNextP, 1.0, SLMorphPOnly, NO, NO)]; _avNextP += pp * (0.985 + 0.03 * [self rand01]); }
        }
        if (_nextBeat < t + SL_LOOKAHEAD + 0.3) _nextBeat = t + SL_LOOKAHEAD + 0.3;
        return;
    }
    if (_plan && _planCoreDone && t > planEnd(self) + 1.0) [self setPlan:nil];          // ANDROID (transizioni ritmo 22/11)
    if (_nextBeat < _lastBeatT + 0.25) _nextBeat = _lastBeatT + 0.25;
    while (YES) {
        // ANDROID (12 derivazioni 22/11): blocco AV attivo (fuori dai preludi): battiti programmati dagli atri
        if (_avMode != AVNone && !_plan && _rhythm < RSVT) { if ([self avStep:t]) continue; else break; }
        // ANDROID (transizioni ritmo 22/11): battiti del piano e del ritmo, in ordine di tempo
        BOOL pl = _plan != nil;
        double tp = (pl && _planIdx < _planBeatCount) ? _planBase + _planBeats[_planIdx].at : DBL_MAX;
        double na = [self nativeAllowedFrom:_nextBeat]; if (na > _nextBeat) _nextBeat = na;
        if (MIN(tp, _nextBeat) > t + SL_LOOKAHEAD) break;
        if (pl && tp <= _nextBeat) {
            SLOnsetBeat ob = _planBeats[_planIdx]; _planIdx++;
            if (tp < _lastBeatT - 1e-6) continue;                              // già passato (ripresa dopo una pausa)
            // 05/12: nel flutter i QRS del piano cadono sull'onda F più vicina (intervallo F-R costante)
            if (_planFrom == RFlutter && ob.kind != SLBeatPOnly) { double ts = flSnap(self, tp); if (ts > _lastQrsT + 0.2 && ts > _lastT + 0.05) tp = ts; }
            SLBeat b = MkBeat(tp, ob.rr, morphOfKind(ob.kind), ob.hasP && ob.kind != SLBeatNarrow && ob.kind != SLBeatSVT, ob.perfused && _pulse);
            b.amp = ob.amp; b.widen = ob.widen; b.pol = ob.pol;
            [self addBeat:b];
            if (_nextBeat < _lastBeatT + 0.25) _nextBeat = _lastBeatT + 0.25;
            continue;
        }
        int r = rhythmAt(self, _nextBeat);
        // 05/12 aritmie nuove: flutter (QRS agganciati alle onde F ogni k onde), TPSV (P retrograda), torsione (asse che ruota)
        if (r == RFlutter && _hr >= 1.0) {
            static const int kv[8] = {2, 4, 2, 3, 4, 2, 2, 4};
            int k = _flK > 0 ? _flK : kv[(_flVarI++) % 8];
            double tq = flSnap(self, MAX(_nextBeat, _lastQrsT + 0.25));
            while (tq < _lastQrsT + 0.25 || tq < _lastT + 0.02) tq += 1.0 / MAX(1.0, _flRate);
            SLBeat b = MkBeat(tq, _lastQrsT > 0 ? tq - _lastQrsT : k / MAX(1.0, _flRate), SLMorphNarrow, NO, _pulse);
            [self addBeat:b];
            _nextBeat = tq + k / MAX(1.0, _flRate);
            continue;
        }
        if ((r == RSVT || r == RTdP) && _hr >= 1.0) {
            double rr = [self nextIntervalForRhythm:r];
            SLBeat b = MkBeat(_nextBeat, rr, r == RSVT ? SLMorphSVT : SLMorphPoly, NO, _pulse);
            if (r == RTdP) { b.amp = 1.15; b.pol = [SFRhythmOnset torsadesPol:_tdpN++]; }
            [self addBeat:b];
            _nextBeat += rr;
            continue;
        }
        if (!(r == RVF || r == RAsys) && _hr >= 1.0) {
            double rr = [self nextIntervalForRhythm:r];
            BOOL vt = r == RVT || r == RVTPulse;
            // ANDROID (EF-03): PEA stretta (causa meccanica): stesso complesso stretto con P, un po' più piccolo
            SLBeat b = MkBeat(_nextBeat, rr, vt ? SLMorphWide : ((r == RPEA && !_peaNarrow) ? SLMorphPEA : SLMorphNarrow),
                              !(r == RAF || vt), _pulse);
            b.amp = (r == RPEA && _peaNarrow) ? 0.85 : 1.0;
            [self addBeat:b];
            _nextBeat += rr;
        } else {
            _nextBeat += 0.25;   // ritmi disorganizzati: nessun QRS
        }
    }
}

// MARK: - ECG

- (double)cprPhaseAt:(double)t {
    if (_cprStart < 0) _cprStart = t;
    // ANDROID (EtCO2 RCP 22/11): frequenza delle compressioni secondo la qualità scelta (110 corretta, 80 lenta, 140 veloce),
    // uguale per tutti gli artefatti (ECG, impedenza, pleth, ART, capnogramma); al cambio la fase resta continua
    if (_cprPeriodNew != _cprPeriod) {
        double ph = fmod(MAX(0.0, t - _cprStart), _cprPeriod) / _cprPeriod;
        _cprStart = t - ph * _cprPeriodNew; _cprPeriod = _cprPeriodNew;
    }
    return fmod(MAX(0.0, t - _cprStart), _cprPeriod) / _cprPeriod;
}

// respiro da impedenza toracica (dagli elettrodi ECG); movimenti, tocco e RCP la disturbano come l'ECG
- (double)respImpedanceAt:(NSTimeInterval)t rate:(NSInteger)rate {
    NSInteger rr = rate;
    if (!_ecgOn) return 0.0;
    // ANDROID (22/11, utente: «la sinusoide sembra artificiale»): forma del respiro spontaneo come sull'impedenza vera:
    // inspirazione attiva più breve (~38 % del ciclo, I:E ≈ 1:1,6) che sale arrotondata, espirazione passiva con discesa
    // esponenziale e pausa di fine espirazione; ampiezza e durata che variano un poco da un atto all'altro (deterministico)
    double v = 0.0;
    if (rr > 0) {
        double ph = rr / 60.0 * t, n = floor(ph), p = ph - n;
        double h = sin(n * 12.9898 + 4.1) * 43758.5453, r = h - floor(h);          // 0..1 per atto
        double ti = 0.34 + 0.08 * r;
        p = MIN(1.0, p * (0.97 + 0.06 * r));
        double shape;
        if (p < ti) shape = 0.5 - 0.5 * cos(M_PI * p / ti);
        else { double x = (p - ti) / (1 - ti); shape = (exp(-4.2 * x) - exp(-4.2)) / (1 - exp(-4.2)); }
        v = (2 * shape - 1) * (0.9 + 0.2 * r);
    }
    if (_cpr) v += 0.9 * cprArtifact([self cprPhaseAt:t]);                 // compressioni: grandi oscillazioni dell'impedenza
    if (_motion != 0) v += 1.1 * motionArtifact(t * 0.7 + 1.9, _motion);   // il paziente che si muove altera l'impedenza toracica
    if (_touch) v += 0.8 * touchArtifact(t * 0.6 + 0.5);
    return v;
}

// mV circa, 0 = linea di base
// ANDROID (IN-10): elettrodo singolo staccato (la derivazione che lo usa è piatta), disturbo (gel secco, 50 Hz, muscoli),
// inversione dei cavi delle braccia (II diventa III)
- (double)ecgAt:(NSTimeInterval)t lead:(SLLead)lead {
    if (lead == SLLeadPads || (_elOff == ElNone && _ecgNoiseE == 0 && !_limbRevE)) return [self ecgRawAt:t lead:lead];
    double v = [self ecgRawAt:t lead:lead];
    if (!_ecgOn) return v;
    if (_elOff != ElNone && ((lead == SLLeadII && (_elOff == ElRA || _elOff == ElLL)) || (lead == SLLeadV && _elOff == ElV))) return 0.0;
    if (_limbRevE && lead == SLLeadII) v -= [self rhythmEcgAt:t ind:0];
    if (_ecgNoiseE > 0) {
        double k = _ecgNoiseE >= 2 ? 2.2 : 1.0;
        v += k * (0.05 * sin(2 * M_PI * 50.0 * t) + 0.05 * sin(2 * M_PI * 37.3 * t) * sin(2 * M_PI * 91.7 * t + 0.4) +
                  0.03 * sin(2 * M_PI * 143.0 * t) * sin(2 * M_PI * 1.9 * t) + 0.12 * sin(2 * M_PI * 0.31 * t + 1.0));
    }
    return v;
}

- (double)ecgRawAt:(double)t lead:(SLLead)lead {
    [self scheduleUntil:t];
    BOOL pads = lead == SLLeadPads;
    if (pads ? !_padsOn : !_ecgOn) return 0.0;   // elettrodi / piastre staccati: linea piatta
    SLLead ml = pads ? SLLeadII : lead;           // le piastre (apice-sottoclaveare) vedono un'onda simile a II
    // ANDROID (12 derivazioni 22/11): II e V5 sono due delle 12 derivazioni del modello (indipendenti: 1 = II, 6 = V5)
    double v = [self rhythmEcgAt:t ind:(ml == SLLeadV ? 6 : 1)] * (pads ? 0.9 : 1.0);
    if (_cpr) v += cprArtifact([self cprPhaseAt:t]) * (lead == SLLeadV ? 0.8 : (pads ? 1.3 : 1.0));
    if (_motion != 0) v += motionArtifact(t + (lead == SLLeadV ? 0.37 : 0.0), _motion) * (pads ? 1.2 : 1.0);
    if (_touch) v += touchArtifact(t + (lead == SLLeadV ? 0.21 : 0.0)) * (pads ? 1.3 : 0.9);
    // pacing senza cattura: grande artefatto dopo lo spike, senza onda T ("falsa cattura")
    if (_paceActive && !_paceCapture && _paceFalse) {
        // ANDROID (funzioni 21/11): falsa cattura impostata (config false_capture). Sopra soglia ogni spike è seguito da
        // un artefatto grosso e largo che SEMBRA un QRS stimolato (deflessione ampia ~0,15 s, ritorno lento) ma
        // non ha l'onda T discordante e non c'è polso: il partecipante deve controllare il polso, non fidarsi dell'ECG.
        double k = 1.25 * (lead == SLLeadV ? -0.8 : 1.0) * (lead == SLLeadPads ? 1.15 : 1.0);
        for (int i = 0; i < _paceCount; i++) {
            double tau = t - _paces[(_paceHead + i) % 16];
            if (tau < 0 || tau > 0.45) continue;
            v += k * (1.0 * gauss(tau, 0.040, 0.026) + 0.45 * gauss(tau, 0.120, 0.050) - 0.12 * gauss(tau, 0.260, 0.060));
        }
    } else if (_paceActive && !_paceCapture && _paceOut >= 20) {
        double k = MIN(1.3, (_paceOut - 10) / 90.0) * (lead == SLLeadV ? -0.8 : 1.0);
        for (int i = 0; i < _paceCount; i++) {
            double tau = t - _paces[(_paceHead + i) % 16];
            if (tau < 0 || tau > 0.35) continue;
            v += k * (0.9 * gauss(tau, 0.035, 0.022) + 0.35 * gauss(tau, 0.10, 0.04));
        }
    }
    // shock: deflessione fuori scala e ritorno lento alla linea di base (~2-3 s)
    if (_shockAt > 0 && t >= _shockAt && t - _shockAt < 3.0) {
        double x = t - _shockAt;
        v += (lead == SLLeadV ? -1.0 : 1.0) * (x < 0.05 ? 4.0 : 3.2 * exp(-(x - 0.05) / 0.45));
    }
    return v;
}

// Marcatori nell'intervallo [t0, t1): spike del pacemaker e (se sync) onde R riconosciute.
- (SLMarker)markersFrom:(NSTimeInterval)t0 to:(NSTimeInterval)t1 sync:(BOOL)sync {
    SLMarker m = SLMarkerNone;
    for (int i = 0; i < _paceCount; i++) {
        double p = _paces[(_paceHead + i) % 16];
        if (p >= t0 && p < t1) { m |= SLMarkerPace; break; }
    }
    if (sync) for (int i = 0; i < _beatCount; i++) {
        const SLBeat *bb = [self beatAt:i]; if (!BQrs(bb)) continue;                  // ANDROID (transizioni ritmo 22/11): un'onda P non è un'onda R
        double b = bb->t;
        if (b >= t0 && b < t1) { m |= SLMarkerSync; break; }
    }
    return m;
}

static inline double qa(__unsafe_unretained WaveformEngine *e, const SLBeat *b) {
    double alt = e->_mc->alternans;
    return alt == 0.0 ? 1.0 : 1.0 + alt * (b->seq % 2 == 0 ? 1.0 : -1.0);
}

// ANDROID (transizioni ritmo 22/11): FORMA di un battito per derivazione (tipo di battito -> complesso). È il punto unico in
// cui il ritmo/conduzione (sequenza dei battiti) diventa morfologia.
// ANDROID (12 derivazioni 22/11): i battiti CONDOTTI seguono il modello a 12 derivazioni della morfologia impostata (SFEcg12);
// i battiti di origine ventricolare (TV, extrasistoli, scappamenti, stimolati, PEA) hanno la forma di prima scalata per
// derivazione (asse del focus): in II e V5 restano identici a prima.
static double beatShape(__unsafe_unretained WaveformEngine *e, const SLBeat *b, double tau, int i) {
    const SLEcgModelC *m = e->_mc;
    switch (b->morph) {
        case SLMorphWide: return ecgWide(tau, b->rr, SLLeadII) * K_WIDE[i];
        case SLMorphPaced: return ecgPaced(tau, b->rr, SLLeadII) * K_PACED[i];
        case SLMorphPEA: return ecgPEA(tau, b->rr, SLLeadII) * K_PEA[i];
        case SLMorphPVC: return b->amp * ecgPvc(tau, SLLeadII, b->pol) * K_PVC[i];
        case SLMorphPoly: return b->amp * b->pol * ecgWide(tau, b->rr, SLLeadII) * K_WIDE[i];
        case SLMorphEscape: return b->amp * ecgEscape(tau, b->rr, SLLeadII, b->widen) * K_ESC[i];
        case SLMorphPAC: return SLEcgModelInd(m, i, tau, b->rr, NO, -1.0, qa(e, b), NO) + K_PACP[i] * (0.10 * gauss(tau, -0.13, 0.018) - 0.025 * gauss(tau, -0.095, 0.015));
        case SLMorphPOnly: return SLEcgModelInd(m, i, tau, 1.0, NO, -1.0, 1.0, YES);
        case SLMorphWidened: return b->amp * SLEcgModelInd(m, i, tau / (1.0 + 2.6 * MAX(0.0, MIN(1.0, b->widen))), b->rr, b->hasP, -1.0, 1.0, NO);
        // 05/12: TPSV: complesso condotto senza P sinusale + P retrograda piccola subito dopo il QRS (RP < 70 ms)
        case SLMorphSVT: return SLEcgModelInd(m, i, tau, b->rr, NO, -1.0, qa(e, b), NO) + RETRO_K[i] * 0.075 * gauss(tau, 0.062, 0.016);
        default: return SLEcgModelInd(m, i, tau, b->rr, b->hasP, b->pr, qa(e, b), NO);
    }
}

// ANDROID (12 derivazioni 22/11): `i` = derivazione indipendente del modello (0 I, 1 II, 2..7 V1..V6; 1 = II e 6 = V5 del
// monitor). Finestra un po' più ampia (PR lunghi dei blocchi AV, QT lungo, onde U).
static double beatSumAt(__unsafe_unretained WaveformEngine *e, double t, int i) {
    double v = 0.0;
    if (e->_capOn) {
        for (int k = 0; k < e->_capN; k++) { const SLBeat *b = &e->_capBeats[k]; double tau = t - b->t; if (tau < -0.55 || tau > 1.05) continue; v += beatShape(e, b, tau, i); }
        return v;
    }
    for (int k = 0; k < e->_beatCount; k++) {
        const SLBeat *b = &e->_beats[(e->_beatHead + k) % SL_MAX_BEATS];
        double tau = t - b->t;
        if (tau < -0.55 || tau > 1.05) continue;
        v += beatShape(e, b, tau, i);
    }
    return v;
}

// ANDROID (12 derivazioni 22/11): fondo dell'ECG per derivazione indipendente (onde della FV, onde f della FA, linea
// dell'asistolia, deriva respiratoria). In II (i = 1) e V5 (i = 6) sono esattamente quelli di prima.
static inline double drift(__unsafe_unretained WaveformEngine *e, double t, int i) { return 0.02 * sin(2 * M_PI * MAX(e->_rr, 6.0) / 60.0 * t + DRIFT_PH[i]); }
static double asysAt(double t, int i) {
    if (i == 1) return asystoleBaseline(t, NO);
    if (i == 6) return asystoleBaseline(t, YES);
    if (i == 0) return 0.55 * asystoleBaseline(t + 2.3, NO);
    return (0.6 + 0.08 * i) * asystoleBaseline(t + 0.6 * i, YES);
}
static double vfAt(__unsafe_unretained WaveformEngine *e, double t, int i, double a) {
    double u = vfWarp(e, t);
    double env = 0.55 + 0.45 * sin(2 * M_PI * 0.23 * t + 0.7 * sin(2 * M_PI * 0.07 * t));
    double kII = VF_II[i], kV = VF_V[i];
    double v = 0.0;
    if (kII != 0.0) v += kII * (0.45 * sin(2 * M_PI * 4.7 * u + 1.3 * sin(2 * M_PI * 0.5 * t)) + 0.25 * sin(2 * M_PI * 6.3 * u + 0.4) + 0.15 * sin(2 * M_PI * 3.1 * u + 2.1));
    if (kV != 0.0) v += kV * (0.50 * sin(2 * M_PI * 5.2 * u + 0.8 + 1.1 * sin(2 * M_PI * 0.4 * t)) + 0.22 * sin(2 * M_PI * 3.7 * u + 1.7) + 0.12 * sin(2 * M_PI * 7.1 * u));
    return a * env * v;
}
// 05/12: onde F del flutter: discesa lenta, deflessione negativa rapida, risalita rapida (dente di sega), ~0,35 mV picco-picco in II
static double flAt(__unsafe_unretained WaveformEngine *e, double t, int i) {
    double x = flPhase(e, t); x -= floor(x);
    double g;
    if (x < 0.66) g = 0.50 - 1.00 * (x / 0.66);                                        // discesa lenta (quasi lineare)
    else if (x < FL_NADIR) { double u = (x - 0.66) / (FL_NADIR - 0.66); g = -0.50 - 0.50 * sin(0.5 * M_PI * u); }   // giù rapida
    else { double u = (x - FL_NADIR) / (1.0 - FL_NADIR); g = -1.0 + 1.50 * (0.5 - 0.5 * cos(M_PI * u)); }                // su rapida
    return 0.23 * FL_K[i] * g;
}
static double afAt(double t, int i) {
    if (i == 6) return 0.5 * (0.045 * sin(2 * M_PI * 5.7 * t + 0.9) + 0.03 * sin(2 * M_PI * 7.3 * t + 1.1) + 0.02 * sin(2 * M_PI * 4.3 * t + 2.0));
    return AF_K[i] * (0.045 * sin(2 * M_PI * 5.7 * t) + 0.03 * sin(2 * M_PI * 7.3 * t + 1.1) + 0.02 * sin(2 * M_PI * 4.3 * t + 2.0));
}

// ANDROID (12 derivazioni 22/11): ritmo a un istante passato (carta 12D)
static int rhythmPast(__unsafe_unretained WaveformEngine *e, double t) {
    int r = e->_rhythm;
    for (int k = 0; k < e->_rhN; k++) { int i = (e->_rhHead - k + 8) % 8; if (e->_rhT[i] > t) r = e->_rhR[(i + 7) % 8]; else break; }
    return r;
}

- (double)rhythmEcgAt:(double)t ind:(int)i {
    // ANDROID (transizioni ritmo 22/11): ritmo e sfondo dell'istante t (durante il preludio: quelli della fase)
    int rhythm = (_capOn && !_plan) ? rhythmPast(self, t) : rhythmAt(self, t);
    BOOL ip = inPlan(self, t);
    if (ip && _phN > 0) {
        int k = phaseIdx(self, t - _planBase);
        NSInteger bg = _phBg[k];
        if (bg == SLOnsetBgBase) return beatSumAt(self, t, i) + drift(self, t, i);
        if (bg == SLOnsetBgAsys) {
            // la linea dell'asistolia entra in 1,5 s (niente gradino rispetto alla deriva di prima)
            double w = (_phAt[k] <= 0 && _planFrom == RAsys) ? 1.0 : MAX(0.0, MIN(1.0, (t - _planBase - _phAt[k]) / 1.5));
            return w * asysAt(t, i) + (1 - w) * drift(self, t, i) + beatSumAt(self, t, i);
        }
    }
    if (rhythm == RVF) {
        // ANDROID (ampiezza FV 22/11): stessa forma di prima (picco-picco tipico ~1 mV) scalata all'ampiezza della FV e con la
        // frequenza dominante del momento (tempo deformato u); nel preludio FV -> asistolia l'ampiezza la decide il piano
        double a = _vfAmp;
        if (_plan && _planVfFrom > 0 && ip) { double x = MAX(0.0, MIN(1.0, (t - _planBase) / _planDur)); a = _planVfFrom * pow(_planVfTo / _planVfFrom, x); }
        return vfAt(self, t, i, a);
    }
    if (rhythm == RAsys) {
        // Asistolia reale: nessun QRS, ma linea di base che ondeggia lentamente e irregolarmente
        // (respiro agonico/movimenti, deriva degli elettrodi) con piccole irregolarità.
        return asysAt(t, i) + beatSumAt(self, t, i);   // + eventuali battiti stimolati (e onde P dei blocchi AV avanzati)
    }
    double v = beatSumAt(self, t, i);
    if (rhythm == RAF) v += afAt(t, i);       // in V5 le onde f sono poco evidenti
    else if (rhythm == RFlutter) v += flAt(self, t, i);   // 05/12
    v += drift(self, t, i);   // deriva respiratoria
    return v;
}

// MARK: - ANDROID (12 derivazioni 22/11) — carta a 12 derivazioni

- (SLEcg12Capture *)capture12 { return [self capture12:10.0 fs:250 tEnd:_lastT]; }

- (SLEcg12Capture *)capture12:(double)seconds fs:(NSInteger)fs tEnd:(double)tEnd {
    NSInteger n = MAX(1, (NSInteger)(seconds * fs)); double t0 = tEnd - seconds;
    NSMutableArray<NSMutableData *> *outD = [NSMutableArray arrayWithCapacity:12];
    float *out[12];
    for (int l = 0; l < 12; l++) { NSMutableData *d = [NSMutableData dataWithLength:(NSUInteger)n * sizeof(float)]; [outD addObject:d]; out[l] = (float *)d.mutableBytes; }
    _capN = 0;
    for (int k = 0; k < _histCount; k++) { const SLBeat *b = &_hist[(_histHead + k) % SL_HIST]; if (b->t > t0 - 1.1 && b->t < tEnd + 0.6) _capBeats[_capN++] = *b; }
    double v[SLInd];
    _capOn = YES;
    @try {
        for (NSInteger k = 0; k < n; k++) {
            double t = t0 + (double)k / fs;
            for (int i = 0; i < SLInd; i++) {
                if (!_ecgOn) { v[i] = 0.0; continue; }
                double x = [self rhythmEcgAt:t ind:i];
                BOOL pre = i >= 2;
                if (_cpr && _cprStart >= 0) x += cprArtifact(fmod(MAX(0.0, t - _cprStart), _cprPeriod) / _cprPeriod) * ART_K[i];
                if (_motion != 0) x += motionArtifact(t + 0.062 * i, _motion) * ART_K[i];
                if (_touch) x += touchArtifact(t + 0.035 * i) * 0.9 * ART_K[i];
                if (_shockAt > 0 && t >= _shockAt && t - _shockAt < 3.0) { double y = t - _shockAt; x += (pre ? -1.0 : 1.0) * (y < 0.05 ? 4.0 : 3.2 * exp(-(y - 0.05) / 0.45)); }
                v[i] = x;
            }
            for (int l = 0; l < 12; l++) out[l][k] = (float)SL12FromInd(v, l);
        }
    } @finally { _capOn = NO; }
    NSMutableArray<NSNumber *> *pz = [NSMutableArray array];
    for (int k = 0; k < _paceHistCount; k++) { double p = _paceHist[(_paceHistHead + k) % 64]; if (p >= t0 && p < tEnd) [pz addObject:@(p - t0)]; }
    // FC dagli R-R dei QRS sulla carta (come la stampa del dispositivo)
    int qn = 0; double qFirst = 0, qLast = 0;
    for (int k = 0; k < _capN; k++) { const SLBeat *b = &_capBeats[k]; if (BQrs(b) && b->t >= t0 && b->t <= tEnd) { if (qn == 0) qFirst = b->t; qLast = b->t; qn++; } }
    int rhy = _rhythm;
    NSInteger hrShown;
    if (!_ecgOn) hrShown = -1;
    else if (_paceCaptureNow) hrShown = (NSInteger)_paceRate;
    else if (rhy == RVF) hrShown = -1;
    else if (rhy == RAsys) hrShown = 0;
    else if (qn >= 2) hrShown = (NSInteger)floor(60.0 * (qn - 1) / (qLast - qFirst) + 0.5);   // Math.round
    else hrShown = (NSInteger)_hr;
    // ANDROID (EF-03): la PEA stretta si legge come il ritmo che si vede (il polso non lo vede nessun ECG)
    int rhyR = (rhy == RPEA && _peaNarrow) ? (_hr >= 100 ? RSinusTachy : (_hr < 60 ? RSinusBrady : RSinus)) : rhy;
    BOOL sinusF = rhyR == RSinus || rhyR == RSinusTachy || rhyR == RSinusBrady;
    BOOL conducted = _ecgOn && !_paceCaptureNow && (sinusF || rhy == RAF || rhy == RSVT || rhy == RFlutter) && !(_avMode == AVThird && !_escJunc);
    SLEcgMeasures *meas = nil;
    if (conducted && hrShown > 0) {
        double rrM = 60.0 / MAX(20, hrShown);
        double prB = _avMode == AVMobitz1 ? 0.20 : ((_avMode == AVMobitz2 || _avMode == AV2to1 || _avMode == AVHigh) ? 0.17 : -1.0);
        meas = [_model measures:rrM hasP:sinusF && _avMode != AVThird && ![_morphNow has:@"hyperkalemia_severe"] pr:prB];
    }
    SLEcgReading *reading = [SFEcg12 interpret:_morphNow rhythm:RName(rhyR) hr:hrShown > 0 ? hrShown : (NSInteger)_hr atrial:(NSInteger)_atrial
                                      avActive:_avActiveNow paced:_paceCaptureNow meas:meas];
    return [[SLEcg12Capture alloc] initWithFs:fs seconds:seconds leads:outD paceAt:pz hr:hrShown measures:meas reading:reading
                                   electrodes:_ecgOn rhythm:RName(rhy) morph:_morphNow];
}

// Tempo dell'ultimo complesso QRS <= t, -1 se nessuno.
- (NSTimeInterval)lastBeatAtOrBefore:(NSTimeInterval)t {
    double last = -1;
    for (int i = 0; i < _beatCount; i++) { const SLBeat *b = [self beatAt:i]; if (BQrs(b) && b->t <= t) last = b->t; }
    return last;
}
// Tempo dell'ultimo battito PERFUSO <= t, -1 se nessuno.
// ANDROID (sincronia polso 22/11): perfuso = con sistole efficace (sv > 0, la stessa che genera le onde di polso)
- (NSTimeInterval)lastPerfusedBeatAtOrBefore:(NSTimeInterval)t {
    double last = -1;
    for (int i = 0; i < _beatCount; i++) { const SLBeat *b = [self beatAt:i]; if (BQrs(b) && b->perfused && b->sv > 0.0 && b->t <= t) last = b->t; }
    return last;
}

// MARK: - Onde di polso (pletismografia / ART)

// ANDROID (sincronia polso 22/11): onde di polso ANCORATE AGLI ISTANTI DEI QRS EFFICACI della coda dei battiti (la stessa
// dell'ECG e del bip): piede dell'onda = picco R + PEP del battito + tempo di transito al sito (radiale ~85 ms, dito
// ~190 ms). Onda "corrente" = quella dell'ultimo battito efficace con il piede <= t; dura fino al piede del battito
// efficace successivo: un QRS senza sistole efficace non genera un'onda (deficit di polso).
// Battito sconosciuto oltre l'orizzonte di programmazione: il piede successivo è stimato dall'orizzonte.
- (BOOL)pulseAt:(double)t transit:(double)transit out:(SLPulse *)out {
    int found = -1; double on = 0.0;
    for (int i = 0; i < _beatCount; i++) {
        const SLBeat *b = [self beatAt:i];
        if (!BQrs(b) || b->sv <= 0.0) continue;                   // onda P o QRS senza sistole efficace: nessuna onda
        double o = b->t + b->pep + transit;
        if (o <= t) { found = i; on = o; } else break;
    }
    if (found < 0) return NO;
    const SLBeat *b = [self beatAt:found];
    double next = -1.0;
    for (int i = found + 1; i < _beatCount; i++) { const SLBeat *x = [self beatAt:i]; if (BQrs(x) && x->sv > 0.0) { next = x->t + x->pep + transit; break; } }
    if (next < 0) next = MAX(t, _lastT) + SL_LOOKAHEAD + 0.07 + transit;   // il prossimo QRS efficace non è ancora programmato
    out->tau = t - on; out->rrNext = MAX(0.2, next - on); out->amp = b->sv; out->mrr = b->mrr; out->onset = on;
    return YES;
}

// Arrivo dell'onda pletismografica al dito (piede) dell'ultimo battito efficace <= t: istante del bip del saturimetro. -1 se nessuno.
- (NSTimeInterval)lastPulseArrivalAtOrBefore:(NSTimeInterval)t {
    if (!_pulse) return -1.0;
    double last = -1.0;
    for (int i = 0; i < _beatCount; i++) {
        const SLBeat *b = [self beatAt:i];
        if (!BQrs(b) || b->sv <= 0.0) continue;
        double o = b->t + b->pep + PLETH_TRANSIT;
        if (o <= t) last = o;
    }
    return last;
}

// ANDROID (sincronia polso 22/11, EF-19): PA e perfusione delle curve che seguono l'istantanea in modo continuo (~0,8 s)
- (void)smoothBp:(double)t {
    if (_sysC < 0 || t - _bpT > 5.0 || t < _bpT - 5.0) { _sysC = _sys; _diaC = _dia; _perfC = _perfusion; _bpT = t; return; }
    double dt = t - _bpT; if (dt <= 0) return;
    double a = 1.0 - exp(-dt / 0.8);
    _sysC += (_sys - _sysC) * a; _diaC += (_dia - _diaC) * a; _perfC += (_perfusion - _perfC) * a; _bpT = t;
}

// ANDROID (audit 26/11, BUG-B2): perdita del polso sul pleth. Prima la curva cadeva a 0 in un pixel e l'onda dei QRS già a
// schermo spariva; ora l'ultima sistole efficace arriva comunque al dito: si finisce l'onda in corso (e quella dei QRS già
// disegnati prima della perdita) e si raccorda a zero dal valore appena disegnato, come l'ART (arrestOut).
- (double)plethTailAt:(double)t {
    double v = 0.0;
    if (_plLossAt > 0) {
        int found = -1; double on = 0.0;
        for (int i = 0; i < _beatCount; i++) {
            const SLBeat *b = [self beatAt:i];
            if (b->t >= _plLossAt) break;
            if (!BQrs(b) || b->sv <= 0.0) continue;
            double o = b->t + b->pep + PLETH_TRANSIT;
            if (o <= t) { found = i; on = o; } else break;
        }
        if (found >= 0) {
            const SLBeat *b = [self beatAt:found];
            double next = -1.0;
            for (int i = found + 1; i < _beatCount; i++) { const SLBeat *x = [self beatAt:i]; if (x->t >= _plLossAt) break; if (BQrs(x) && x->sv > 0.0) { next = x->t + x->pep + PLETH_TRANSIT; break; } }
            double rrw = next > 0 ? MAX(0.2, next - on) : MAX(0.4, b->mrr);      // l'ultima onda finisce in un RR
            v = b->sv * fitPulse(plethPulse, PLETH_UP, t - on, rrw, b->mrr) * _perfC * (_weakSig ? 0.35 : 1.0) * 0.8;
        }
    }
    if (_plLastV >= 0) { if (t - _plLastT < 0.5) { _plBlendD = _plLastV - v; _plBlendAt = t; } _plLastV = -1.0; }   // solo se appena disegnata
    double x = t - _plBlendAt;
    if (_plBlendAt >= 0 && _plBlendD != 0.0 && x >= 0 && x < 4.0) v += _plBlendD * exp(-x / 0.35);
    return MAX(0.0, v);
}

- (double)arrestOut:(double)t v:(double)v {
    if (_artLastV >= 0) { if (t - _artLastT < 0.5) { _artBlendD = _artLastV - v; _artBlendAt = t; } _artLastV = -1.0; }   // solo se la curva era appena disegnata
    _artArrestV = v;
    double x = t - _artBlendAt;
    return (_artBlendD != 0.0 && x < 4.0) ? v + _artBlendD * exp(-x / 0.35) : v;
}

// MARK: - Pletismografia

- (double)plethAt:(NSTimeInterval)t {
    [self scheduleUntil:t];
    if (!_spo2On || _searching) return 0.0;      // sonda appena messa: ricerca del polso, nessuna onda
    if (_motion != 0) {                          // dito/mano che si muove: curva disturbata
        double base = [self plethCleanAt:t];
        return MAX(0.0, MIN(1.1, base * (_motion == 2 ? 0.5 : 0.8) + 0.45 * motionArtifact(t * 0.8 + 3.1, _motion) + (_motion == 2 ? 0.35 : 0.1)));
    }
    return [self plethCleanAt:t];
}

- (double)plethCleanAt:(double)t {
    if (_spo2Occl) return 0.02 + 0.01 * sin(2 * M_PI * 0.2 * t);   // bracciale chiuso a monte: il dito non è perfuso, linea piatta
    if (!_signalValid) return 0.35 + 0.25 * sin(2 * M_PI * 1.3 * t) * sin(2 * M_PI * 0.37 * t) + 0.15 * ([self rand01] - 0.5);
    if (!_pulse && _cpr) return 0.18 * cprPulse(fmod([self cprPhaseAt:t] + 0.85, 1.0));   // RCP: onde piccole dalle compressioni
    if (!_pulse) return [self plethTailAt:t];            // arresto senza RCP: linea piatta, dopo l'ultima onda (BUG-B2)
    SLPulse p;
    if (![self pulseAt:t transit:PLETH_TRANSIT out:&p]) return 0.0;     // nessun polso: linea piatta
    [self smoothBp:t];                                                  // ANDROID (sincronia polso 22/11, EF-19)
    double perfusion = _perfC;
    double v = p.amp * fitPulse(plethPulse, PLETH_UP, p.tau, p.rrNext, p.mrr) * perfusion;
    if (_ventMech) v *= respPulseMod(self, t - 0.1, 1.5);               // ANDROID (OP-05): il pleth «respira» col ventilatore
    if (_weakSig) v *= 0.35;                                            // ANDROID (perfusione): segnale quasi perso
    if (perfusion < 0.55) {
        // bassa perfusione: onda piccola ma REGOLARE (ANDROID AE-16: ampiezza battito per battito entro ±8%), rumore e deriva
        double bad = MIN(1.0, (0.55 - perfusion) / 0.43);               // 0..1
        v *= 0.92 + 0.08 * sin(2 * M_PI * 0.37 * t + 1.1 * sin(2 * M_PI * 0.11 * t));
        // rumore di fondo e deriva lenta, piccoli (ANDROID AE-16: prima confondevano l'ampiezza dei battiti)
        v += bad * (0.022 * sin(2 * M_PI * 0.45 * t) + 0.012 * sin(2 * M_PI * 3.3 * t) * sin(2 * M_PI * 0.7 * t) + 0.014 * ([self rand01] - 0.5));
    }
    _plLastV = v * 0.8; _plLastT = t;            // ANDROID (audit 26/11, BUG-B2): ultimo valore disegnato, per il raccordo
    return v * 0.8;      // nessun taglio: l'ampiezza la gestisce la scala automatica del tracciato
}

// MARK: - Pressione arteriosa cruenta

// mmHg (pressione «vera» all'arteria; artAt: aggiunge gli effetti della linea)
- (double)artTrueAt:(double)t {
    [self scheduleUntil:t];
    if (!_artOn) { _artLastV = -1.0; return 0.0; }                     // trasduttore staccato: 0 mmHg
    if (_artOccl) { _artLastV = -1.0; return 25 + 0.4 * sin(2 * M_PI * 0.2 * t); }   // bracciale chiuso a monte: pressione intrappolata, niente polso
    if (!_pulse) {
        // ANDROID (ART RCP 22/11): base (diastolica di rilasciamento con le compressioni, riempimento sistemico senza) che
        // evolve in modo continuo tra due istantanee; un'onda per compressione alla loro frequenza, ampiezza dalla qualità
        double base = _artBase <= 0 ? 20.0
                    : (_artFrozen ? _artBase : _artBaseTarget + (_artBase - _artBaseTarget) * exp(-MAX(0.0, t - _artBaseAt) / _artBaseTau));
        if (_cpr && _artAmp > 0) return [self arrestOut:t v:base + _artAmp * cprPulse([self cprPhaseAt:t])];
        // arresto: pressione di riempimento (~15 mmHg); in FV piccole oscillazioni da artefatto
        double v = base + 0.6 * sin(2 * M_PI * 0.25 * t);
        // ANDROID (ART RCP 22/11): tremolio della FV più piccolo e irregolare
        if (_rhythm == RVF) v += 0.45 * sin(2 * M_PI * 4.9 * t) + 0.3 * sin(2 * M_PI * 7.3 * t + 1.1);
        return [self arrestOut:t v:v];
    }
    [self smoothBp:t];                                                  // ANDROID (sincronia polso 22/11, EF-19)
    double sys = _sysC, dia = _diaC;
    if (_artArrestV >= 0) { _roscP0 = _artArrestV < dia ? _artArrestV : -1.0; _roscAt = t; _roscOn = -1.0; _artArrestV = -1.0; }   // ANDROID (sincronia polso 22/11)
    double pulse = 0.0;
    SLPulse p; BOOL hasP = [self pulseAt:t transit:ART_TRANSIT out:&p];
    if (hasP) pulse = p.amp * fitPulse(artPulse, ART_UP, p.tau, p.rrNext, p.mrr);
    // variazione respiratoria della pressione (PPV ~6%): l'onda "respira" con la ventilazione
    pulse *= respPulseMod(self, t, 1.0);                                // ANDROID (OP-05): col ventilatore PPV dalla volemia
    // ANDROID (sincronia polso 22/11): ritorno del polso (ROSC): la pressione resta quella dell'arresto fino alla prima
    // sistole efficace e la diastolica sale in pochi battiti (prima saltava subito alla diastolica, senza un QRS)
    if (_roscP0 >= 0) {
        if (!hasP || p.onset < _roscAt) return _roscP0;
        if (_roscOn < 0) _roscOn = p.onset;
        double x = (t - _roscOn) / 1.2;
        if (x > 6) _roscP0 = -1.0;
        else { double d0 = dia + (_roscP0 - dia) * exp(-x); double v = d0 + (sys - d0) * pulse; _artLastV = v; _artLastT = t; return v; }
    }
    double v = dia + (sys - dia) * pulse;
    _artLastV = v; _artLastT = t;
    return v;
}

// MARK: - Capnografia

// mmHg
- (double)capnoAt:(NSTimeInterval)t {
    if (_ventManual) {
        // un'onda per ogni insufflazione: ~1 s di insufflazione (niente CO2), poi l'espirazione con il plateau, poi zero.
        // ANDROID (EtCO2 RCP 22/11): ogni onda ha il suo picco (breathCo2); con le compressioni in corso piccole oscillazioni
        // alla loro frequenza: sulla linea di base (un po' di gas spinto fuori a ogni compressione) e sul plateau.
        // Niente allocazioni: cicli con indice su array C già pronti.
        if (!_etco2On) return 0.0;
        double osc = (_cpr && _co2Osc > 0) ? _co2Osc : 0.0;
        double bmp = osc > 0 ? capnoCompression([self cprPhaseAt:t]) : 0.0;
        double tb = -1.0, peak = _etco2;
        for (int i = 0; i < _breathN; i++) { double b = _breathT[i]; if (b <= t) { tb = b; peak = i < _breathCN ? _breathC[i] : _etco2; } }
        double dt = tb < 0 ? -1.0 : t - tb;
        if (dt < 0 || dt > 3.0 || peak <= 0) return osc * bmp;                 // tra un atto e l'altro: solo le oscillazioni
        if (dt < 1.0) return osc * bmp * MIN(1.0, 1.0 - dt);                   // insufflazione: gas fresco, oscillazioni smorzate
        double w;
        if (dt < 1.3) { double x = (dt - 1.0) / 0.3; w = peak * 0.85 * (0.5 - 0.5 * cos(M_PI * x)); }
        else if (dt < 2.7) { double x = (dt - 1.3) / 1.4; w = peak * (0.85 + 0.15 * x); }
        else { double x = (dt - 2.7) / 0.3; w = peak * (0.5 + 0.5 * cos(M_PI * x)); }
        // sul plateau l'oscillazione è più piccola rispetto al valore (gas alveolare uniforme) e mai sopra il picco reale
        return MAX(osc * bmp, w + ((dt >= 1.3 && dt < 2.7) ? osc * 0.6 * (bmp - 0.6) : 0.0));
    }
    if (!_etco2On || _rr < 1 || _etco2 <= 0) return 0.0;
    if (_ventMech && _ventStartE > 0) {                  // ANDROID (CC-04): atti del ventilatore regolari, in fase con la PPV
        _breathPeriod = 60.0 / _rr; _breathStart = _ventStartE + floor((t - _ventStartE) / _breathPeriod) * _breathPeriod; _breathStarted = YES;
    }
    if (!_breathStarted) { _breathStart = t; _breathPeriod = 60.0 / _rr; _breathStarted = YES; }
    while (t - _breathStart >= _breathPeriod) {
        _breathStart += _breathPeriod;
        _breathPeriod = 60.0 / MAX(_rr, 1.0);
    }
    // ANDROID (difetti clinici 22/11, OP-02): fasi con durate FISIOLOGICHE in secondi, quasi indipendenti dalla FR: fase I
    // (spazio morto) ~0,15 s, salita (fase II) ~0,25 s, discesa inspiratoria (fase 0) ~0,18 s, inspirazione al massimo 1,4 s;
    // nella bradipnea si allunga il PLATEAU (onda «a scatola» larga), con pendenza fissa ~1,5 mmHg/s.
    // A FR 16 la forma resta quella di prima (plateau ~44% del ciclo).
    double P = _breathPeriod, tt = t - _breathStart;
    double f1 = MIN(0.15, 0.08 * P), f2 = MIN(0.25, 0.10 * P), f0 = MIN(0.18, 0.06 * P), ti = MIN(1.4, 0.32 * P);
    double pl = MAX(0.05, P - ti - f1 - f2 - f0);
    double pS = MAX(_etco2 * 0.85, _etco2 - 1.5 * pl);              // inizio del plateau: sale fino all'EtCO2 a fine espirazione
    if (tt < f1) return 0.0;
    if (tt < f1 + f2) { double x = (tt - f1) / f2; return pS * (0.5 - 0.5 * cos(M_PI * x)); }
    if (tt < f1 + f2 + pl) { double x = (tt - f1 - f2) / pl; return pS + (_etco2 - pS) * x; }
    if (tt < f1 + f2 + pl + f0) { double x = (tt - f1 - f2 - pl) / f0; return _etco2 * (0.5 + 0.5 * cos(M_PI * x)); }
    return 0.0;
}

@end
