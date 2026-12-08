// similFranz Monitor — modulo FARMACI nel cuore (05/12/2026). Categoria di SimulationState: collega SFDrugs (modello puro)
// allo stato. Regole (INVENTARIO_porting/FARMACI.md):
//  - i farmaci SOMMANO scostamenti ai valori dell'istruttore SOLO nell'istantanea (numeri, curve, allarmi, NIBP, perfusione):
//    le ivar hr/sys/dia/spo2/rr/etco2 restano quelle impostate e lo stato le espone come prima (heart_rate_bpm…);
//  - tempo clinico (simNow): in pausa fermo, alla ripresa shiftClinicalTimes sposta anche i farmaci (drugsShift:);
//  - i numeri a schermo passano dalla media del monitor (SFMonitorNumerics): nessun salto;
//  - ogni somministrazione è una voce «drug» del registro (stessi testi letti dai tempi critici: «Adrenalina 1 mg…»,
//    «Amiodarone 300/150 mg…»); interruzioni, conversioni e ri-sedazione sono voci «patient».
// Il modello si crea alla prima somministrazione: senza farmaci lo stato e l'istantanea sono identici a prima (parità Android).
#import "SimulationState+Private.h"
#import "SimulationState+Drugs.h"
#import "SFDrugs.h"
#import "SFEcgMorphology.h"
#import "SFFunzioni2211.h"
#import <objc/runtime.h>

static char kSFDrugsKey;

@implementation SimulationState (Drugs)

- (SFDrugs *)drugsModel:(BOOL)create {
    SFDrugs *d = objc_getAssociatedObject(self, &kSFDrugsKey);
    if (!d && create) { d = [SFDrugs new]; objc_setAssociatedObject(self, &kSFDrugsKey, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return d;
}

- (SFDrugCtx)drugCtx {
    SFDrugCtx c;
    c.rhythm = rhythm; c.avBlock = ecgMorph.avBlock ?: @"none"; c.pulse = [self effectivePulse];
    c.hr = hr; c.sys = sys; c.dia = dia; c.rr = rr; c.etco2 = etco2; c.spo2 = spo2;
    return c;
}

- (BOOL)drugsActive { SFDrugs *d = [self drugsModel:NO]; return d && !d.isEmpty; }

// valori effettivi adesso (impostati + farmaci)
- (SFDrugFx)drugEffective {
    SFDrugCtx c = [self drugCtx];
    if (![self drugsActive]) return (SFDrugFx){c.hr, c.sys, c.dia, c.rr, c.etco2, c.spo2};
    return SFDrugEffective(c, [[self drugsModel:NO] effectAt:[self simNow] ctx:c]);
}
- (NSInteger)drugSys { return [self drugsActive] ? lround([self drugEffective].sys) : sys; }
- (NSInteger)drugDia { return [self drugsActive] ? lround([self drugEffective].dia) : dia; }

- (void)drugsApply:(SLSnapshot *)s {
    if (![self drugsActive]) return;
    SFDrugFx e = [self drugEffective];
    if (!s.defib.paceCapture) s.heartRate = lround(e.hr);
    s.systolic = lround(e.sys); s.diastolic = lround(e.dia); s.spo2 = lround(e.spo2);
    if (!s.ventilationManual) { s.respRate = lround(e.rr); s.etco2 = lround(e.etco2); }
}

- (void)drugsReset { [[self drugsModel:NO] clear]; }
- (void)drugsShift:(double)d { [[self drugsModel:NO] shift:d]; }

// HOOK-TORSADES: la torsione di punta è dell'agente dei ritmi (SimulationState+Aritmie.m, -terminateTorsadesTo: «ultimo
// complesso, breve pausa, ritmo nuovo»). Chiamata per nome: questo file compila anche senza quella categoria; se manca,
// ritmo sinusale con il preludio di serie. Ritmo d'arrivo dopo il magnesio: sinusale (scelta del modulo farmaci).
- (void)drugTerminateTorsades {
    SEL sel = NSSelectorFromString(@"terminateTorsadesTo:");
    if ([self respondsToSelector:sel]) { BOOL (*f)(id, SEL, NSString *) = (BOOL (*)(id, SEL, NSString *))[self methodForSelector:sel]; if (f(self, sel, SLRhythmSinus)) return; }
    if ([rhythm rangeOfString:@"torsad"].location != NSNotFound) [self setRhythmCommand:SLRhythmSinus auto:YES];
}

- (void)drugsTickAt:(double)now {
    if (![self drugsActive]) return;
    for (NSDictionary *ev in [[self drugsModel:NO] dueEventsAt:now ctx:[self drugCtx]]) {
        if ([ev[@"kind"] isEqualToString:@"convert"]) {
            if ([ev[@"to"] isEqualToString:@"torsades_end"]) [self drugTerminateTorsades];
            else [self setRhythmCommand:ev[@"to"] auto:YES];
        }
        [self stEvent:@"patient" text:ev[@"text"] tag:@"drug_effect" by:@"farmaci" extra:@{@"drug": ev[@"drug"] ?: @""}];
        revision++;
    }
}

// give_drug {"drug","dose","route","response"} (anche dentro "value") · stop_drug {"id"} oppure {"all": true}
- (BOOL)drugCommand:(NSString *)name cmd:(NSDictionary *)cmd {
    BOOL give = [name isEqualToString:@"give_drug"], stop = [name isEqualToString:@"stop_drug"];
    if (!give && !stop) return NO;
    NSDictionary *req = [cmd[@"value"] isKindOfClass:[NSDictionary class]] ? cmd[@"value"] : cmd;
    double now = [self simNow];
    if (give) {
        NSMutableDictionary *rq = [req mutableCopy]; [rq removeObjectForKey:@"source"];   // dall'API la fonte è sempre la regia
        [self drugGive:rq source:nil];
    } else {
        id v = req[@"id"] ?: ([cmd[@"value"] isKindOfClass:[NSNumber class]] ? cmd[@"value"] : nil);
        BOOL all = [req[@"all"] isEqual:@YES] || [v isEqual:@"all"];
        if (!all && ![v isKindOfClass:[NSNumber class]]) SLFail(@"stop_drug: \"id\" (number) or \"all\": true");
        NSArray *texts = [[self drugsModel:YES] stop:all ? -1 : [v integerValue] at:now];
        if (!texts.count && !all) SLFail(@"stop_drug: no active drug with this id");
        for (NSString *t in texts) [self stEvent:@"patient" text:t tag:@"drug_stop" by:([SLCommandSource current] ?: @"istruttore") extra:nil];
    }
    return YES;
}

// Somministrazione (controller/regia: source nil; tasto evento del dispositivo: @"monitor"). Stesso percorso, stesso effetto.
- (void)drugGive:(NSDictionary *)req source:(NSString *)source {
    double now = [self simNow];
    NSMutableDictionary *rq = [req mutableCopy]; if (source) rq[@"source"] = source;
    NSString *err = nil;
    NSDictionary *r = [[self drugsModel:YES] give:rq at:now ctx:[self drugCtx] error:&err];
    if (!r) SLFail(err ?: @"give_drug: invalid");
    NSString *by = [source isEqual:@"monitor"] ? @"partecipanti (monitor)" : ([SLCommandSource current] ?: @"istruttore");
    if ([r[@"duplicate"] boolValue]) {   // doppione: nessun effetto, nessuna dose; nel registro solo la fonte (voce «note», non «drug»)
        [self stEvent:@"note" text:r[@"text"] tag:@"drug_dup" by:by extra:@{@"drug": rq[@"drug"], @"drug_id": r[@"id"]}];
        return;
    }
    // adrenalina 1 mg in arresto: come la voce del menu rapido (modello EtCO2 / diastolica ART d'arresto)
    if ([rq[@"drug"] isEqual:@"adrenalina"] && ![SimulationState rhythmHasPulse:rhythm]) { [self co2Advance:now]; epiAt = now; }
    NSString *text = [source isEqual:@"monitor"] ? [r[@"text"] stringByAppendingString:@" · segnata a monitor"] : r[@"text"];
    if ([source isEqual:@"registro"] && [rq[@"log_text"] length]) text = rq[@"log_text"];   // voce rapida: il testo scelto dall'istruttore
    [self stEvent:@"drug" text:text tag:@"drug" by:by extra:@{@"drug": rq[@"drug"], @"drug_id": r[@"id"]}];
}

// 05/12 (decisione dell'utente): un evento farmaco segnato dai partecipanti con il tasto/menu evento GIÀ presente nel layout
// (alcuni dispositivi, alcuni dispositivi X, alcuni dispositivi…) vale come la somministrazione dal controller, con la dose standard. Nessun tasto nuovo nei layout.
// Riconosce il testo dell'evento: adrenalina/epinefrina → 1 mg; amiodarone → 300 mg la prima volta, 150 mg dopo;
// atropina → la dose del testo (0,5 o 1 mg). Gli altri eventi (lidocaina, ossigeno…) restano solo eventi del dispositivo.
- (void)drugFromDeviceEvent:(NSString *)text {
    NSString *l = [[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] lowercaseString];
    NSDictionary *rq = nil;
    if ([l hasPrefix:@"adrenalina"] || [l hasPrefix:@"epinefrina"]) rq = @{@"drug": @"adrenalina", @"dose": @"1"};
    else if ([l containsString:@"amiodarone"]) rq = @{@"drug": @"amiodarone", @"dose": [[self drugsModel:YES] givenCount:@"amiodarone"] > 0 ? @"150" : @"300"};
    else if ([l hasPrefix:@"atropina"]) rq = @{@"drug": @"atropina", @"dose": ([l containsString:@"0,5"] || [l containsString:@"0.5"]) ? @"0.5" : @"1"};
    if (!rq) return;
    @try { [self drugGive:rq source:@"monitor"]; } @catch (NSException *e) { /* evento del dispositivo: mai un errore per i partecipanti */ }
}

// 05/12 (decisione dell'utente): le voci rapide «farmaco» del registro (regia web, controller) passano dallo stesso percorso
// del pannello: effetto + registro + tempi critici, con il controllo dei doppioni. YES = farmaco riconosciuto e gestito.
- (BOOL)drugFromQuickLog:(NSString *)text by:(NSString *)by {
    NSString *l = [[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    NSDictionary *rq = nil;
    if ([l hasPrefix:@"adrenalina"] || [l hasPrefix:@"epinefrina"]) rq = @{@"drug": @"adrenalina", @"dose": @"1"};
    else if ([l containsString:@"amiodarone"]) {
        NSString *d = [l containsString:@"150"] ? @"150" : [l containsString:@"300"] ? @"300" : nil;
        @synchronized(self) { if (!d) d = [[self drugsModel:YES] givenCount:@"amiodarone"] > 0 ? @"150" : @"300"; }
        rq = @{@"drug": @"amiodarone", @"dose": d};
    }
    else if ([l hasPrefix:@"atropina"]) rq = @{@"drug": @"atropina", @"dose": ([l containsString:@"0,5"] || [l containsString:@"0.5"]) ? @"0.5" : @"1"};
    else if ([l hasPrefix:@"liquidi"] || [l hasPrefix:@"bolo di liquidi"]) rq = @{@"drug": @"liquidi", @"dose": [l containsString:@"250"] ? @"250" : @"500"};
    if (!rq) return NO;
    __block BOOL ok = YES;
    [SLCommandSource with:(by.length ? by : @"istruttore") f:^id {
        @synchronized(self) { @try { NSMutableDictionary *q = [rq mutableCopy]; q[@"log_text"] = text; [self drugGive:q source:@"registro"]; revision++; } @catch (NSException *e) { ok = NO; } }
        return nil;
    }];
    return ok;
}

- (NSDictionary *)drugsStateDict {
    SFDrugs *d = [self drugsModel:NO];
    if (!d) return nil;
    SFDrugCtx c = [self drugCtx];
    NSMutableDictionary *m = [[d stateAt:[self simNow] ctx:c] mutableCopy];
    SFDrugFx e = [self drugEffective];
    m[@"effective"] = @{@"hr": @(lround(e.hr)), @"sys": @(lround(e.sys)), @"dia": @(lround(e.dia)), @"rr": @(lround(e.rr)),
                        @"etco2": @(lround(e.etco2)), @"spo2": @(lround(e.spo2))};
    m[@"pulse"] = @(c.pulse);
    return m;
}

+ (NSArray<NSDictionary *> *)drugCatalog { return [SFDrugs catalog]; }

@end
