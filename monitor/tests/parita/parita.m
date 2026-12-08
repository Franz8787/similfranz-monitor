// Banco di PARITÀ iPad/Android (05/12): stessi comandi (scenari.json) -> tracce, da confrontare con quelle del cuore Kotlin
// (core-tests Parita.kt, SF_PARITA=...). Uso: tests/parita/esegui.sh (compila, esegue i due cuori, confronta, aggiorna il
// riferimento riferimento_android.txt.gz). scripts/test-mac.sh esegue `parita --verifica` (confronto + verifiche fisiologiche).
#import <Foundation/Foundation.h>
#import "SimulationState.h"
#import "WaveformEngine.h"
#include <zlib.h>

static NSTimeInterval gT = 1000.0;
static NSString *F3(double x) { return [NSString stringWithFormat:@"%.3f", x]; }

// Esegue uno scenario sul cuore ObjC e ritorna la traccia (righe C/N/B/P/L, più E con curves = le curve ogni 20 ms)
static NSString *RunScenario(NSDictionary *sc, BOOL curves) {
    double dur = [sc[@"duration"] doubleValue];
    gT = 1000.0;
    SimulationState *s = [[SimulationState alloc] initWithDeviceId:@"monitor-01"];
    s.clock = ^NSTimeInterval { return gT; };
    WaveformEngine *eng = [[WaveformEngine alloc] initWithSeed:12345];
    NSMutableString *out = [NSMutableString string];
    NSString *err = nil;
    for (NSDictionary *c in sc[@"pre"]) { err = nil; if (![s applyCommand:c error:&err]) [out appendFormat:@"ERR pre %@\n", err]; }
    NSArray *cmds = sc[@"cmds"]; NSUInteger ci = 0;
    NSUInteger lastRev = NSUIntegerMax;
    const double t0 = 1000.0, frame = 1.0 / 30;
    double tS = t0, nextN = t0, lastBeat = -1, lastPerf = -1, t = t0;
    [s tickAtTime:t];
    while (t <= t0 + dur + 1e-9) {
        gT = t;
        while (ci < cmds.count && [cmds[ci][@"at"] doubleValue] + t0 <= t + 1e-9) {
            NSDictionary *c = cmds[ci];
            if (c[@"rwave"]) [s defibRWaveAt:t + [c[@"rwave"] doubleValue]];
            else {
                NSDictionary *cmd = c[@"cmd"]; id v = cmd[@"value"];
                err = nil; BOOL ok = [s applyCommand:cmd error:&err];
                [out appendFormat:@"C %@ %@ %@ -> %@\n", F3(t - t0), cmd[@"command"],
                 [v isKindOfClass:[NSString class]] ? v : (v == nil ? @"-" : @"obj"), ok ? @"ok" : err];
            }
            ci++;
        }
        [s tickAtTime:t];
        SLSnapshot *snap = [s snapshot];
        if (snap.revision != lastRev) { lastRev = snap.revision; [eng updateWithSnapshot:snap]; }
        while (tS <= t + 1e-9) {
            double e = [eng ecgAt:tS lead:SLLeadII], p = [eng plethAt:tS], a = [eng artAt:tS], k = [eng capnoAt:tS];
            if (curves && llround((tS - t0) * 1000) % 20 == 0) [out appendFormat:@"E %@ %@ %@ %.1f %.1f\n", F3(tS - t0), F3(e), F3(p), a, k];
            double b = [eng lastBeatAtOrBefore:tS]; if (b > 0 && b != lastBeat) { lastBeat = b; [out appendFormat:@"B %@\n", F3(b - t0)]; }
            double pb = [eng lastPerfusedBeatAtOrBefore:tS]; if (pb > 0 && pb != lastPerf) { lastPerf = pb; [out appendFormat:@"P %@\n", F3(pb - t0)]; }
            tS = t0 + round((tS - t0) * 1000 + 4) / 1000.0;
        }
        if (t >= nextN - 1e-9) {
            nextN += 0.5;
            NSDictionary *d = [s stateDictionary];
            id o = d[@"rhythm_onset"]; if (![o isKindOfClass:[NSDictionary class]]) o = nil;
            [out appendFormat:@"N %@ %@ %@/%@ hr=%ld sys=%ld/%ld mon=%ld/%ld/%ld/%ld/%ld/%ld/%ld pulse=%@ disp=%ld rev=%lu\n", F3(t - t0), snap.rhythm,
             o[@"variant"] ?: @"-", o[@"phase"] ?: @"-", (long)snap.heartRate, (long)snap.systolic, (long)snap.diastolic,
             (long)snap.monHeartRate, (long)snap.monPulseRate, (long)snap.monSpo2, (long)snap.monEtco2, (long)snap.monRespRate,
             (long)snap.monArtSystolic, (long)snap.monArtDiastolic, snap.pulsePresent ? @"true" : @"false", (long)snap.monDisplayedHeartRate,
             (unsigned long)snap.revision];
        }
        t = t0 + round((t - t0 + frame) * 1e6) / 1e6;
    }
    NSArray *ev = [s stateDictionary][@"defib"][@"events"];
    for (NSDictionary *x in ev) [out appendFormat:@"L %@\n", x[@"text"]];
    return out;
}

// riferimento Android (riferimento_android.txt.gz): blocchi «=== nome» seguiti dalle righe C/N/B/P/L del cuore Kotlin
static NSDictionary<NSString *, NSString *> *LoadReference(NSString *path) {
    gzFile f = gzopen(path.fileSystemRepresentation, "rb"); if (!f) return nil;
    NSMutableData *all = [NSMutableData data]; char buf[65536]; int n;
    while ((n = gzread(f, buf, sizeof buf)) > 0) [all appendBytes:buf length:(NSUInteger)n];
    gzclose(f);
    NSString *txt = [[NSString alloc] initWithData:all encoding:NSUTF8StringEncoding];
    NSMutableDictionary *r = [NSMutableDictionary dictionary]; NSString *cur = nil; NSMutableString *acc = nil;
    for (NSString *l in [txt componentsSeparatedByString:@"\n"]) {
        if ([l hasPrefix:@"=== "]) { if (cur) r[cur] = acc; cur = [l substringFromIndex:4]; acc = [NSMutableString string]; }
        else if (cur && l.length) [acc appendFormat:@"%@\n", l];
    }
    if (cur) r[cur] = acc;
    return r;
}

static int gOk = 0, gKo = 0;
#define VER(cond, ...) do { if (cond) gOk++; else { gKo++; printf("FAIL parita %s\n", [[NSString stringWithFormat:__VA_ARGS__] UTF8String]); } } while (0)

// righe N di una traccia: tempo, ritmo, variante/fase, FC a schermo, polso
typedef struct { double t; char rhythm[24]; char phase[48]; int disp; int pulse; int hr; } NRow;
static NSArray<NSValue *> *NRows(NSString *tr) {
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *l in [tr componentsSeparatedByString:@"\n"]) {
        if (![l hasPrefix:@"N "]) continue;
        NRow r = {0}; char pulse[8] = {0};
        sscanf(l.UTF8String, "N %lf %23s %47s hr=%d %*s %*s pulse=%7s disp=%d", &r.t, r.rhythm, r.phase, &r.hr, pulse, &r.disp);
        r.pulse = strcmp(pulse, "true") == 0;
        [a addObject:[NSValue valueWithBytes:&r objCType:@encode(NRow)]];
    }
    return a;
}
static NRow RowAt(NSArray<NSValue *> *a, NSUInteger i) { NRow r; [a[i] getValue:&r]; return r; }
static NSArray<NSNumber *> *Beats(NSString *tr, double from, double to) {
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *l in [tr componentsSeparatedByString:@"\n"]) if ([l hasPrefix:@"B "]) { double b = [[l substringFromIndex:2] doubleValue]; if (b >= from && b < to) [a addObject:@(b)]; }
    return a;
}

// Verifiche fisiologiche (valgono per il cuore iPad e per quello Android): il preludio parte davvero, il polso resta fino
// all'arrivo, ci sono battiti nel preludio, il ROSC passa per la pausa elettrica e i primi complessi lenti, i numeri a schermo
// non saltano a caso.
static void PhysioChecks(NSString *name, NSString *tr) {
    NSArray<NSValue *> *rows = NRows(tr);
    if (!rows.count) { VER(NO, @"%@: nessuna riga di stato", name); return; }
    BOOL arrestTo = [name hasSuffix:@"_vf"] || [name hasSuffix:@"_vt"];
    BOOL viaOnset = ([name hasPrefix:@"set_sinus_"] || [name hasPrefix:@"tr_sinus_"]) && ![name containsString:@"dur10"];
    if (viaOnset && arrestTo) {
        // dal comando (5 s) all'arrivo: preludio con fase, polso presente, almeno 2 battiti; arrivo entro 7 s
        double tArr = -1; BOOL phaseSeen = NO, pulseOk = YES;
        for (NSUInteger i = 0; i < rows.count; i++) {
            NRow r = RowAt(rows, i); if (r.t < 5.0) continue;
            if (strcmp(r.rhythm, "sinus") == 0) { if (strcmp(r.phase, "-/-") != 0) phaseSeen = YES; if (!r.pulse) pulseOk = NO; }
            else { tArr = r.t; break; }
        }
        VER(phaseSeen && pulseOk && tArr > 6.0 && tArr <= 12.6, @"%@: preludio visibile con polso fino all'arrivo (arrivo a %.2f s)", name, tArr);
        VER(tArr > 0 && Beats(tr, 5.0, tArr).count >= 2, @"%@: battiti disegnati durante il preludio", name);
    }
    if ([name hasPrefix:@"outcome_vf_sinus"] || [name isEqualToString:@"auto_vf_convert"]) {
        BOOL pause = NO, first = NO; double tArr = -1; int hr0 = 0;
        for (NSUInteger i = 0; i < rows.count; i++) {
            NRow r = RowAt(rows, i);
            if (strstr(r.phase, "electrical_pause")) pause = YES;
            if (strstr(r.phase, "first_beats")) first = YES;
            if (tArr < 0 && strncmp(r.rhythm, "sinus", 5) == 0) { tArr = r.t; hr0 = r.hr; }
        }
        VER(pause && first && tArr > 0 && hr0 <= 60, @"%@: ROSC con pausa elettrica, primi complessi e FC che parte bassa (%d)", name, hr0);
        if (tArr > 0) { NRow last = RowAt(rows, rows.count - 1); VER(last.hr > hr0 + 15, @"%@: FC in rampa dopo il ROSC (%d -> %d)", name, hr0, last.hr); }
    }
    // numeri a schermo: con lo stesso ritmo e il polso, la FC mostrata cambia al massimo di 20/min ogni mezzo secondo nelle
    // rampe fra ritmi sinusali (FC del preludio e del ROSC comprese)
    if ([name containsString:@"sinus_tachycardia"] && [name hasPrefix:@"set_"]) {
        int mx = 0;
        for (NSUInteger i = 1; i < rows.count; i++) { NRow a = RowAt(rows, i - 1), b = RowAt(rows, i); if (a.disp > 0 && b.disp > 0) mx = MAX(mx, abs(b.disp - a.disp)); }
        VER(mx <= 20, @"%@: FC a schermo senza salti (max %d/min in 0,5 s)", name, mx);
    }
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        // parita --verifica scenari.json riferimento_android.txt.gz : confronto col riferimento Android + verifiche fisiologiche
        if (argc == 4 && strcmp(argv[1], "--verifica") == 0) {
            NSArray *scen = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@(argv[2])] options:0 error:nil];
            NSDictionary *ref = LoadReference(@(argv[3]));
            VER(scen.count > 0 && ref.count == scen.count, @"scenari %lu, riferimento %lu", (unsigned long)scen.count, (unsigned long)ref.count);
            for (NSDictionary *sc in scen) @autoreleasepool {
                NSString *name = sc[@"name"]; NSString *tr = RunScenario(sc, NO);
                NSArray *a = [ref[name] componentsSeparatedByString:@"\n"], *b = [tr componentsSeparatedByString:@"\n"];
                NSUInteger k = 0; while (k < a.count && k < b.count && [a[k] isEqualToString:b[k]]) k++;
                VER(k == a.count && k == b.count, @"%@: diverso dal cuore Android alla riga %lu\n    Android: %@\n    iPad:    %@", name, (unsigned long)k,
                    k < a.count ? a[k] : @"<fine>", k < b.count ? b[k] : @"<fine>");
                PhysioChecks(name, tr);
            }
            printf("PARITA iPad/Android: %d ok, %d falliti\n", gOk, gKo);
            return gKo ? 1 : 0;
        }
        if (argc < 3) { fprintf(stderr, "uso: parita scenari.json cartella | parita --verifica scenari.json riferimento.txt.gz\n"); return 2; }
        NSString *outDir = @(argv[2]);
        [[NSFileManager defaultManager] createDirectoryAtPath:outDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSArray *scen = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@(argv[1])] options:0 error:nil];
        for (NSDictionary *sc in scen) @autoreleasepool {
            NSString *tr = RunScenario(sc, YES);
            [tr writeToFile:[outDir stringByAppendingPathComponent:[sc[@"name"] stringByAppendingString:@".txt"]] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }
        printf("parita: %lu scenari in %s\n", (unsigned long)scen.count, argv[2]);
    }
    return 0;
}
