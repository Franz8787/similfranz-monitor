// 05/12 — aritmie nuove (TPSV, flutter atriale, torsione di punta) ed «Effetto adenosina» nel cuore.
// Categoria di SimulationState (ivar in SimulationState+Private.h). Progetto e fonti: INVENTARIO_porting/ADENOSINA_TPSV_FLUTTER.md.
// Il farmaco NON cambia il ritmo da solo: dopo il tempo di circolo avvia un «piano» (SLOnsetPlan, come i preludi) che il motore
// disegna battito per battito (pausa con onde P/F/f, ripresa); un comando di ritmo, una scarica o il reset lo interrompono.
#import "SimulationState+Private.h"
#import "SFRhythmOnset.h"

@implementation SimulationState (Aritmie)

- (NSInteger)flutterRatioNow {
    if ([flutterCond isEqualToString:@"3:1"]) return 3;
    if ([flutterCond isEqualToString:@"4:1"]) return 4;
    if ([flutterCond isEqualToString:@"variable"]) return 0;
    return 2;
}

- (void)adenosineReset {
    adenoGiven = 0.0; adenoAt = 0.0; adenoEnd = 0.0; adenoDose = 0;
    adenoOutcome = nil; adenoResolved = nil; adenoText = nil; adenoRhythm = nil;
}

static BOOL SLIsAdenoPlan(SLOnsetPlan *p) { return p != nil && [p.variant hasPrefix:@"adenosine"]; }

// {"dose_mg": 6|12, "outcome": "auto"|"convert"|"recur"|"slow_only"}: bolo e.v. rapido periferico con lavaggio
- (void)adenosineCommand:(id)value {
    if (![value isKindOfClass:[NSDictionary class]]) SLFail(@"drug_adenosine: value must be an object {dose_mg, outcome}");
    NSDictionary *v = value;
    NSNumber *d = SLNum(v[@"dose_mg"]);
    if (!d || !(d.doubleValue == 6 || d.doubleValue == 12)) SLFail(@"drug_adenosine: dose_mg must be 6 or 12");
    id o = v[@"outcome"]; if (o == nil || o == [NSNull null]) o = @"auto";
    if (!(SLEq(o, @"auto") || SLEq(o, @"convert") || SLEq(o, @"recur") || SLEq(o, @"slow_only")))
        SLFail(@"drug_adenosine: outcome must be \"auto\", \"convert\", \"recur\" or \"slow_only\"");
    double now = [self simNow];
    // una dose nuova durante l'effetto di quella prima: il piano in corso si chiude e si riparte dal tempo di circolo
    if (SLIsAdenoPlan(onset)) [self cancelOnset];
    NSInteger dose = d.integerValue;
    // tempo di circolo braccio-cuore dopo il bolo con lavaggio: effetto dopo ~10-20 s (con 12 mg un po' prima: la
    // concentrazione efficace si raggiunge prima). Approssimazione: 6 mg 13-19 s, 12 mg 11-17 s.
    double delay = dose >= 12 ? 11.0 + 6.0 * SFRandomNextDouble(&random) : 13.0 + 6.0 * SFRandomNextDouble(&random);
    adenoGiven = now; adenoAt = now + delay; adenoEnd = 0.0; adenoDose = dose;
    adenoOutcome = [o copy]; adenoResolved = nil; adenoRhythm = rhythm;
    adenoText = @"Bolo in circolo: effetto atteso tra pochi secondi";
    NSDictionary *on = @{ @"auto": @"esito automatico", @"convert": @"esito: converte", @"recur": @"esito: recidiva", @"slow_only": @"esito: solo rallentamento" };
    [self stEvent:@"drug" text:[NSString stringWithFormat:@"Adenosina %ld mg e.v. in bolo rapido (%@)", (long)dose, on[o]] tag:@"adenosine"];
}

// a ogni tick: all'arrivo al cuore parte il piano dell'effetto; lo stato si chiude ~60 s dopo la fine
- (void)adenosineTick:(double)now {
    if (adenoGiven <= 0) return;
    if (!adenoResolved && now >= adenoAt) {
        if (onset != nil && !SLIsAdenoPlan(onset)) {
            // un altro passaggio di ritmo in corso: si aspetta che finisca (al massimo 15 s, poi l'effetto è perso)
            if (now - adenoAt < 15.0) return;
            adenoResolved = @"no_effect"; adenoText = @"Effetto perso (cambio di ritmo in corso)"; adenoEnd = now;
            [self stEvent:@"patient" text:@"Adenosina: effetto perso (cambio di ritmo in corso)" tag:@"adenosine_effect"];
            revision++; return;
        }
        onsetSeq++;
        NSInteger k = [self flutterRatioNow];
        NSInteger atrial = [rhythm isEqualToString:SLRhythmAtrialFlutter] ? (k > 0 ? hr * k : 300) : 0;
        NSString *res = nil;
        SLOnsetPlan *p = [SFRhythmOnset adenosine:onsetSeq from:rhythm hr:hr atrial:atrial dose:adenoDose outcome:adenoOutcome resolved:&res];
        adenoResolved = res ?: @"no_effect"; adenoRhythm = rhythm;
        if (p) {
            onset = p; onsetStart = now; onsetActIdx = 0; onsetPhaseIdx = 0; onsetDeferred = nil;
            onsetPre = @{ @"heart_rate_bpm": @(hr), @"systolic_mmhg": @(sys), @"diastolic_mmhg": @(dia) };
            onsetBaselineSet = NO;
            adenoText = p.text; adenoEnd = now + p.duration + 60.0 / MAX(30, hr);
            [self stEvent:@"patient" text:[@"Adenosina: " stringByAppendingString:p.text] tag:@"adenosine_effect"];
        } else {
            adenoText = [NSString stringWithFormat:@"Nessun effetto sul ritmo (%@)", SLRhythmName(rhythm)]; adenoEnd = now + 3.0;
            [self stEvent:@"patient" text:[@"Adenosina: " stringByAppendingString:adenoText] tag:@"adenosine_effect"];
        }
        revision++;
    }
    if (adenoResolved && adenoEnd > 0 && now > adenoEnd + 60.0) { [self adenosineReset]; revision++; }
}

// FC dei QRS del piano dell'adenosina (0 = nessun piano: vale la FC impostata) e secondi dall'ultimo QRS (allarmi)
- (NSInteger)adenosineQrsRate:(double)now pause:(double *)pauseS {
    if (pauseS) *pauseS = 0.0;
    SLOnsetPlan *p = onset;
    if (!SLIsAdenoPlan(p)) return 0;
    double off = now - onsetStart;
    const SLOnsetBeat *b = p.beats; NSInteger n = p.beatCount;
    double last = -1.0, prev = -1.0;
    for (NSInteger i = 0; i < n; i++) {
        if (b[i].kind == SLBeatPOnly) continue;
        if (b[i].at > off) break;
        prev = last; last = b[i].at;
    }
    if (last < 0) return 0;
    double rrq = prev >= 0 ? last - prev : 60.0 / MAX(1, hr);
    double gap = off - last;
    if (gap > MAX(rrq * 1.2, rrq + 0.3)) {
        if (pauseS) *pauseS = gap;
        return MAX(1, SLLround(60.0 / gap));
    }
    return MAX(1, SLLround(60.0 / MAX(0.2, rrq)));
}

// stato per regia e controller (nil = nessuna adenosina recente). «cue» = cosa riferisce/mostra il paziente: lo recita
// l'istruttore o il paziente simulato (sul monitor non compare nulla)
- (NSDictionary *)adenosineState:(double)now {
    if (adenoGiven <= 0) return nil;
    NSString *phase = !adenoResolved ? @"circulating" : (now < adenoEnd ? @"effect" : @"done");
    NSString *cue;
    if ([phase isEqualToString:@"circulating"]) cue = @"Bolo appena dato: tra pochi secondi vampata al volto, oppressione al petto, fiato corto, a volte senso di morte imminente.";
    else if ([phase isEqualToString:@"effect"]) cue = adenoDose >= 12 ? @"ADESSO: «mi sento morire», forte oppressione toracica e fame d'aria, volto arrossato. Dura 20-40 s."
                                                                   : @"ADESSO: vampata al volto, oppressione al petto e respiro corto. Dura 20-40 s.";
    else cue = @"I sintomi passano in meno di un minuto: il paziente si sente meglio (o di nuovo il cardiopalmo, se la TPSV è ripartita).";
    id nul = [NSNull null];
    return @{ @"phase": phase, @"dose_mg": @(adenoDose), @"outcome": adenoOutcome ?: @"auto", @"outcome_resolved": adenoResolved ?: nul,
              @"since_s": @(SLLround(MAX(0.0, now - adenoGiven))), @"effect_in_s": @(SLLround(MAX(0.0, adenoAt - now))),
              @"remaining_s": @(SLLround(MAX(0.0, (adenoEnd > 0 ? adenoEnd : adenoAt) - now))),
              @"rhythm": adenoRhythm ?: nul, @"text": adenoText ?: @"", @"cue": cue };
}

- (BOOL)terminateTorsadesTo:(NSString *)to {
    @synchronized (self) {
        if (![rhythm isEqualToString:SLRhythmTorsades] || ![to isKindOfClass:[NSString class]] || ![[SimulationState supportedRhythms] containsObject:to]) return NO;
        [self setRhythmCommand:to auto:YES];
        revision++;
        return YES;
    }
}

@end
