// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-state/src/main/kotlin/it/simulafranz/core/SFMonitorNumerics.kt (cuore Android) — back-port 04/12/2026
// STRUCT C: RateMeter (FC/PR) e tutte le finestre (SpO2, respiro, ART) sono buffer circolari C dentro l'oggetto.
#import "SFMonitorNumerics.h"
#import "SimulationState.h"
#include <math.h>


// FC / PR: battiti simulati dalla frequenza vera (fase integrata), intervalli degli ultimi battiti
typedef struct {
    double rr[8]; int n, head;
    double phase, lastBeat, lastUpd; NSInteger shown; NSInteger k;
} SFRateMeter;

static void RMReset(SFRateMeter *m, NSInteger v) { m->n = 0; m->head = 0; m->phase = 0.0; m->lastBeat = -1.0; m->lastUpd = -1e9; m->shown = v; }
static void RMPush(SFRateMeter *m, double x) { m->rr[(m->head + m->n) % 8] = x; if (m->n < 8) m->n++; else m->head = (m->head + 1) % 8; }
static double RMMean(SFRateMeter *m, int mm) { double s = 0.0; int c = MIN(mm, m->n); for (int i = 0; i < c; i++) s += m->rr[(m->head + m->n - 1 - i + 8) % 8]; return s / c; }
// irregular: FA (intervalli 0,75-1,25 deterministici)
static void RMAdvance(SFRateMeter *m, double now, double dt, NSInteger rate, BOOL irregular) {
    if (rate <= 0) { RMReset(m, -1); return; }                  // nessun QRS (FV, asistolia) / nessun polso: si riparte da capo
    m->phase += dt * rate / 60.0;
    while (m->phase >= 1.0) {
        m->phase -= 1.0;
        double tb = now - m->phase * 60.0 / rate;
        if (m->lastBeat > 0) {
            double x = tb - m->lastBeat;
            if (irregular) { m->k++; x *= 0.75 + 0.5 * fmod(m->k * 0.6180339887, 1.0); }
            RMPush(m, MAX(0.2, x));
        }
        m->lastBeat = tb;
        if (m->n >= 2 && tb - m->lastUpd >= 1.0) {
            int mm = rate < 40 ? 4 : 8;
            m->shown = MAX(1, SLLround(60.0 / RMMean(m, mm))); m->lastUpd = tb;
        }
    }
    if (m->shown < 0 && m->lastBeat > 0 && m->n >= 1) m->shown = MAX(1, SLLround(60.0 / RMMean(m, 1)));   // primi battiti dopo l'arresto
}

@implementation SFMonitorNumerics {
    double _cvpV, _cvpUpd, _temp2V;   // ANDROID (IN-13)
    double _last;
    SFRateMeter _hrM, _prM;
    // SpO2: campioni ogni 0,5 s (ultimi ~40 s)
    double _sp[80]; int _spN, _spHead; double _spAt, _spUpd;
    // respiro spontaneo: fase integrata
    double _brPhase, _brLast, _brRR[4]; NSInteger _brN;
    // ART: campioni ogni 0,5 s
    double _as[8], _ad[8]; int _aN, _aHead; double _aAt, _aUpd;
    double _tempV, _tempUpd;
}

- (instancetype)init {
    if ((self = [super init])) {
        _hr = _pr = _spo2 = _etco2 = _rr = _artS = _artD = _tempT = -1;
        _cvp = -1; _temp2T = -1; _cvpV = -1.0; _cvpUpd = -1e9; _temp2V = -1.0;
        _last = -1.0;
        RMReset(&_hrM, -1); RMReset(&_prM, -1);
        _spAt = -1.0; _spUpd = -1e9; _brLast = -1.0; _aAt = -1.0; _aUpd = -1e9; _tempV = -1.0; _tempUpd = -1e9;
    }
    return self;
}

- (void)settle:(SLSnapshot *)s {
    RMReset(&_hrM, s.heartRate); RMReset(&_prM, s.pulseRate);
    _hr = s.heartRate; _pr = s.pulseRate; _spo2 = s.spo2; _etco2 = s.etco2; _rr = s.respRate;
    _artS = s.artDisplayedSystolic; _artD = s.artDisplayedDiastolic; _tempT = s.temperatureTenths;
    _spN = 0; _spAt = -1.0; _spUpd = -1e9; _brPhase = 0.0; _brLast = -1.0; _brN = 0; _aN = 0; _aAt = -1.0; _aUpd = -1e9;
    _tempV = (double)s.temperatureTenths; _tempUpd = -1e9;
    _cvp = (s.cvpConnected && !s.cvpNeedsZero) ? MAX(0, SLLround(s.cvp + s.artOffset)) : -1; _cvpV = -1.0; _cvpUpd = -1e9;   // ANDROID (IN-13)
    _temp2T = s.temperature2Tenths; _temp2V = (double)s.temperature2Tenths;
}

- (void)pushSp:(double)v { _sp[(_spHead + _spN) % 80] = v; if (_spN < 80) _spN++; else _spHead = (_spHead + 1) % 80; }
- (void)pushA:(SLSnapshot *)s {
    int i = (_aHead + _aN) % 8;
    _as[i] = (double)s.artDisplayedSystolic; _ad[i] = (double)s.artDisplayedDiastolic;
    if (_aN < 8) _aN++; else _aHead = (_aHead + 1) % 8;
}

- (void)update:(double)now s:(SLSnapshot *)s hrTrue:(NSInteger)hrTrue irregular:(BOOL)irregular {
    if (_last < 0 || now - _last > 5.0 || now < _last) { [self settle:s]; RMReset(&_hrM, hrTrue > 0 ? hrTrue : -1); _hr = hrTrue; _last = now; return; }
    double dt = now - _last;
    if (dt <= 0) return;
    _last = now;
    // --- FC / PR ---
    RMAdvance(&_hrM, now, dt, hrTrue, irregular); _hr = _hrM.shown;
    RMAdvance(&_prM, now, dt, s.spo2Displayable ? s.pulseRate : 0, irregular); _pr = _prM.shown;
    // --- SpO2 (ritardo di circolazione + media) ---
    if (!s.spo2Displayable) { _spN = 0; _spAt = -1.0; _spo2 = s.spo2; }
    else {
        if (_spAt < 0) { _spAt = now; for (int i = 0; i < 40; i++) [self pushSp:(double)s.spo2]; _spo2 = s.spo2; }
        while (now - _spAt >= 0.5) { _spAt += 0.5; [self pushSp:(double)s.spo2]; }
        if (now - _spUpd >= 1.0) {
            _spUpd = now;
            // ANDROID (26/11, segnalazione utente): niente ritardo di circolazione sul numero (lo dà già la rampa dell'istruttore:
            // prima 10-15 s + media di 8 s = una desaturazione 100→40 arrivava a schermo con quasi 20 s di ritardo).
            // Resta una latenza tecnica minima e una media breve (3 s, come un saturimetro in modalità «veloce»).
            double delay = ((s.systolic >= 1 && s.systolic <= 79) || s.spo2LowPerfusionFlag) ? 2.0 : 1.0;
            // campioni tra (adesso - ritardo - 3 s) e (adesso - ritardo)
            int back0 = (int)(delay / 0.5), back1 = (int)((delay + 3.0) / 0.5);
            double sum = 0.0; int c = 0;
            for (int b = back0; b < back1; b++) { if (b >= _spN) break; sum += _sp[(_spHead + _spN - 1 - b + 80) % 80]; c++; }
            if (c == 0) { sum = _sp[_spHead % 80]; c = 1; }          // storia più corta del ritardo: il campione più vecchio
            _spo2 = MAX(0, MIN(100, SLLround(sum / c)));
        }
    }
    // --- respiro: EtCO2 e FR atto per atto (spontaneo); in ventilazione manuale li misura già il cuore ---
    if (s.ventilationManual || s.respRate <= 0) { _etco2 = s.etco2; _rr = s.respRate; _brPhase = 0.0; _brLast = -1.0; _brN = 0; }
    else {
        if (_etco2 < 0 || _rr <= 0) { _etco2 = s.etco2; _rr = s.respRate; }
        // un atto almeno ogni 7,5 s per la lettura (la FR che riparte da 0 dopo l'arresto non blocca il numero per 10 s)
        NSInteger br = MAX(8, s.respRate);
        _brPhase += dt * br / 60.0;
        while (_brPhase >= 1.0) {
            _brPhase -= 1.0;
            double tb = now - _brPhase * 60.0 / br;
            if (_brLast > 0) { _brRR[_brN % 4] = tb - _brLast; _brN++; }
            _brLast = tb;
            _etco2 = s.etco2;                                              // fine espirazione: il valore di questo atto
            if (s.respRate < 8) _rr = s.respRate;                           // bradipnea: il numero vero (gli atti sono rari)
            else if (_brN >= 2) { double sum = 0.0; NSInteger c = MIN(4, _brN); for (NSInteger i = 0; i < c; i++) sum += _brRR[i]; _rr = MAX(1, SLLround(60.0 / (sum / c))); }
        }
    }
    // --- ART ---
    if (s.artFlushing && _aAt >= 0) { _aAt = now; }   // ANDROID (IN-03): durante il lavaggio rapido i numeri restano quelli di prima
    else if (!s.artConnected || !s.pulsePresent || s.artCuffOccluded || s.artNoNumbers || s.artOccluded) { _aN = 0; _aAt = -1.0; _artS = s.artDisplayedSystolic; _artD = s.artDisplayedDiastolic; }
    else {
        if (_aAt < 0) { _aAt = now; _artS = s.artDisplayedSystolic; _artD = s.artDisplayedDiastolic; [self pushA:s]; }
        while (now - _aAt >= 0.5) { _aAt += 0.5; [self pushA:s]; }
        if (now - _aUpd >= 1.5) {
            _aUpd = now;
            // ANDROID (difetti clinici 22/11, CC-02): media dal buffer circolare a partire da aHead (prima leggeva dall'indice
            // 0 e al ROSC rimostrava per 2-4 s la PA di prima dell'arresto rimasta nel buffer)
            double ss = 0.0, dd = 0.0; for (int i = 0; i < _aN; i++) { int j = (_aHead + i) % 8; ss += _as[j]; dd += _ad[j]; }
            _artS = SLLround(ss / _aN); _artD = MIN(_artS - 1, SLLround(dd / _aN));
        }
    }
    // --- ANDROID (IN-13): PVC (media di ~4 s) e temperatura centrale ---
    if (!s.cvpConnected || s.cvpNeedsZero || s.artZeroing) { _cvpV = -1.0; _cvp = -1; }
    else {
        double target = s.cvp + s.artOffset;
        if (_cvpV < 0) _cvpV = target;
        _cvpV = target + (_cvpV - target) * exp(-dt / 3.0);
        if (now - _cvpUpd >= 2.0 || _cvp < 0) { _cvpUpd = now; _cvp = MAX(0, SLLround(_cvpV)); }
    }
    if (_temp2V < 0) _temp2V = (double)s.temperature2Tenths;
    _temp2V = s.temperature2Tenths + (_temp2V - s.temperature2Tenths) * exp(-dt / 20.0);
    if (now - _tempUpd >= 2.0 || _temp2T < 0) _temp2T = SLLround(_temp2V);
    // --- temperatura ---
    if (_tempV < 0) _tempV = (double)s.temperatureTenths;
    _tempV = s.temperatureTenths + (_tempV - s.temperatureTenths) * exp(-dt / 20.0);
    if (now - _tempUpd >= 2.0) { _tempUpd = now; _tempT = SLLround(_tempV); }
}
@end
