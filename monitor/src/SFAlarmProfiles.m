// similFranz Monitor — profili sonori e di comportamento degli allarmi per layout. Vedi SFAlarmProfiles.h e
// INVENTARIO_porting/ALLARMI_REALISMO.md (fonti, cosa è verificato e cosa è approssimato).
#import "SFAlarmProfiles.h"
#include <math.h>
#include <string.h>

#pragma mark - Costruzione delle melodie

static void SFAdd(SFTonePattern *m, float t, float d, float f) {
    if (m->n >= SF_MAXPULSE) return;
    SFPulse p = {t, d, f, 1, 0}; m->p[m->n++] = p;
}
/** IEC 60601-1-8 (tab. 4 / fig. 2), priorità ALTA: raffica di 10 impulsi «3 + 2, pausa, 3 + 2». td = durata dell'impulso,
 *  x = intervallo fra impulsi, fra il 3° e il 4° 2x + td, fra il 5° e il 6° `mid`; f[10] = altezza di ogni impulso. */
static SFTonePattern SFIecHigh(const float f[10], float td, float x, float mid, float period) {
    SFTonePattern m = {0}; m.period = period;
    float t = 0;
    for (int i = 0; i < 10; i++) {
        SFAdd(&m, t, td, f[i]);
        float gap = (i == 2 || i == 7) ? 2 * x + td : (i == 4 ? mid : x);
        t += td + gap;
    }
    return m;
}
/** n impulsi uguali (durata td, intervallo gap) ripetuti ogni `period` s (once = una sola volta) */
static SFTonePattern SFBurst(int n, const float *f, float td, float gap, float period, int once) {
    SFTonePattern m = {0}; m.period = period; m.once = once;
    for (int i = 0; i < n; i++) SFAdd(&m, i * (td + gap), td, f[i]);
    return m;
}
static SFTonePattern SFSame(int n, float hz, float td, float gap, float period, int once) {
    float f[SF_MAXPULSE]; for (int i = 0; i < n && i < SF_MAXPULSE; i++) f[i] = hz;
    return SFBurst(n, f, td, gap, period, once);
}

#pragma mark - Profilo generico (IEC 60601-1-8): ICU, extraH, DAE, layout personalizzati

static SFSoundProfile SFGeneric(void) {
    SFSoundProfile p; memset(&p, 0, sizeof p);
    strncpy(p.key, "iec_generico", sizeof p.key - 1);
    // melodia «generale» della norma (tutti gli impulsi alla stessa altezza), stesse altezze di prima: 960 / 660 / 520 Hz
    float hi[10]; for (int i = 0; i < 10; i++) hi[i] = 960;
    p.high = SFIecHigh(hi, 0.15f, 0.10f, 0.45f, 8.0f);         // raffica di ~3,4 s ogni 8 s
    p.medium = SFSame(3, 660, 0.20f, 0.13f, 8.0f, 0);           // 3 impulsi ogni 8 s
    p.low = SFSame(2, 520, 0.22f, 0.18f, 16.0f, 0);             // 2 impulsi ogni 16 s (> 15 s come chiede la norma)
    // la norma chiede almeno 4 armoniche fra 300 e 4000 Hz: timbro pieno ma non stridulo
    float h[6] = {1, 0.45f, 0.38f, 0.22f, 0.16f, 0.08f}; memcpy(p.harm, h, sizeof h);
    p.edge = 0.015f; p.gain = 1.0f;
    p.qrsHz = 660; p.qrsSec = 0.075f; p.qrsHarm2 = 0; p.qrsHarm3 = 0;
    p.pitchFollowsSpO2 = 1; p.spo2Hz100 = 880; p.spo2SemisPerPoint = 0.4f; p.spo2MinHz = 330;   // ~1/3 di semitono per punto
    p.monitorAlarms = 1; p.pauseSec = 120; p.pauseBreak = SFPauseBreakLethal; p.cycleSec = 3; p.latchAudible = 0;
    return p;
}


SFSoundProfile SFSoundProfileForLayout(NSString *layout) {
    SFSoundProfile p = SFGeneric();
    if ([layout isEqualToString:@"dae"]) {
        // DAE: nessun allarme fisiologico (solo voce, metronomo e toni del DAE); bip del battito non usato
        strncpy(p.key, "iec_dae", sizeof p.key - 1); p.monitorAlarms = 0; p.cycleSec = 0;
    } else if ([layout isEqualToString:@"extrah"]) {
        strncpy(p.key, "iec_extrah", sizeof p.key - 1);
    }
    return p;
}

double SFProfileBeepHz(const SFSoundProfile *p, NSInteger spo2, BOOL valid) {
    if (!valid || !p->pitchFollowsSpO2) return p->qrsHz;
    double s = MAX(0, MIN(100, spo2));
    double hz = p->spo2Hz100 * pow(2.0, -(100.0 - s) * p->spo2SemisPerPoint / 12.0);
    return MAX(p->spo2MinHz, hz);
}

static const SFTonePattern *SFPat(const SFSoundProfile *p, int level) {
    return level >= 3 ? &p->high : level == 2 ? &p->medium : level == 1 ? &p->low : NULL;
}
double SFProfileAlarmPeriod(const SFSoundProfile *p, int level) { const SFTonePattern *m = SFPat(p, level); return (m && m->n) ? m->period : 0; }

double SFProfileAlarmSample(const SFSoundProfile *p, int level, double t) {
    const SFTonePattern *m = SFPat(p, level);
    if (!m || m->n == 0 || m->period <= 0) return 0;
    if (m->once && t >= m->period) return 0;
    t = fmod(t, m->period);
    for (int i = 0; i < m->n; i++) {
        const SFPulse *u = &m->p[i];
        double x = t - u->t;
        if (x < 0 || x >= u->d) continue;
        double edge = MAX(0.002, MIN(p->edge, u->d * 0.3));
        double env = (m->n == 1 && u->d >= m->period) ? 1.0 : MIN(1.0, MIN(x, u->d - x) / edge);   // tono continuo: senza buchi
        double f = u->f2 > 0 ? u->f + (u->f2 - u->f) * (x / u->d) : u->f;
        double ph = 2 * M_PI * (u->f2 > 0 ? (u->f * x + 0.5 * (u->f2 - u->f) * x * x / u->d) : f * x);
        double s = 0, norm = 0;
        for (int k = 0; k < 6; k++) {
            if (p->harm[k] <= 0) continue;
            if (f * (k + 1) > 9500) break;                       // sotto Nyquist (22 050 Hz di campionamento)
            s += p->harm[k] * sin((k + 1) * ph); norm += p->harm[k];
        }
        return norm > 0 ? env * 0.42 * (u->amp > 0 ? u->amp : 1) * s / MAX(1.0, norm * 0.75) : 0;
    }
    return 0;
}

NSString *SFProfileCycledMessage(const SFSoundProfile *p, NSArray<NSString *> *messages, NSDictionary<NSString *, NSNumber *> *levels, double now) {
    if (!messages.count) return nil;
    NSInteger top = [levels[messages.firstObject] integerValue];
    NSMutableArray<NSString *> *same = [NSMutableArray array];
    for (NSString *m in messages) if ([levels[m] integerValue] == top) [same addObject:m];
    if (!same.count) [same addObject:messages.firstObject];
    NSUInteger idx = (p->cycleSec > 0 && same.count > 1) ? (NSUInteger)((long)floor(now / p->cycleSec) % (long)same.count) : 0;
    NSString *msg = same[idx];
    if (messages.count > 1) msg = [msg stringByAppendingFormat:@"  (+%lu)", (unsigned long)messages.count - 1];
    return msg;
}

static NSString *SFDescribePattern(const SFTonePattern *m) {
    if (!m->n) return @"—";
    NSMutableString *s = [NSMutableString stringWithFormat:@"%d impulsi", m->n];
    [s appendFormat:@" %.0f ms a %.0f Hz", m->p[0].d * 1000, m->p[0].f];
    float lo = m->p[0].f, hi = lo; for (int i = 1; i < m->n; i++) { lo = MIN(lo, m->p[i].f); hi = MAX(hi, m->p[i].f); }
    if (hi > lo) [s appendFormat:@" (%.0f–%.0f Hz)", lo, hi];
    [s appendString:m->once ? @", una volta" : [NSString stringWithFormat:@", ogni %.1f s", m->period]];
    return s;
}
NSString *SFSoundProfileDescribe(NSString *layout) {
    SFSoundProfile p = SFSoundProfileForLayout(layout);
    if (!p.monitorAlarms) return [NSString stringWithFormat:@"%s: DAE, nessun allarme fisiologico sonoro", p.key];
    return [NSString stringWithFormat:@"%s: alta %@; media %@; bassa %@; QRS %.0f Hz %.0f ms%@; pausa %.0f s; nuovo allarme in pausa %d; memorizzati sonori %d",
            p.key, SFDescribePattern(&p.high), SFDescribePattern(&p.medium), SFDescribePattern(&p.low), p.qrsHz, p.qrsSec * 1000,
            p.pitchFollowsSpO2 ? @" (tono con la SpO2)" : @"", p.pauseSec, p.pauseBreak, p.latchAudible];
}
